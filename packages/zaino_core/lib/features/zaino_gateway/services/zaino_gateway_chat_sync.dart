import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:riverpod/riverpod.dart';

import 'package:zaino_core/database/chat_database_repository.dart';
import 'package:zaino_core/database/database_provider.dart';
import 'package:zaino_core/database/mappers/chat_blob_mapper.dart';
import 'package:zaino_core/features/direct_connections/services/direct_chat_storage.dart';
import 'package:zaino_core/features/direct_connections/services/direct_model_registry.dart';
import 'package:zaino_core/features/zaino_gateway/models/zaino_gateway_models.dart';
import 'package:zaino_core/features/chat/providers/attached_files_provider.dart';
import 'package:zaino_core/features/zaino_gateway/providers/zaino_gateway_providers.dart';
import 'package:zaino_core/features/zaino_gateway/services/zaino_gateway_profiles.dart';
import 'package:zaino_core/models/chat_message.dart';
import 'package:zaino_core/models/conversation.dart';
import 'package:zaino_core/providers/app_providers.dart';
import 'package:zaino_core/utils/debug_logger.dart';
import 'package:zaino_core/utils/persisted_message_content.dart';

/// Sync-state keys inside a chat row's `meta` JSON. The meta column is the
/// one place that survives a full rows rewrite without touching the blob,
/// which is exactly the property the merge below needs.
const String kGatewayPortalIdKey = 'gatewayPortalId';
const String kGatewaySyncedCountKey = 'gatewaySyncedCount';
const String kGatewayPortalProjectIdKey = 'gatewayPortalProjectId';
const String kGatewayPortalSettingsKey = 'gatewayPortalSettings';

/// The portal conversation id a local chat mirrors, from its meta JSON.
String? gatewayPortalIdFromMetaJson(String? metaJson) {
  final meta = decodeGatewaySyncMeta(metaJson);
  final value = meta[kGatewayPortalIdKey];
  return value is String && value.isNotEmpty ? value : null;
}

Map<String, dynamic> decodeGatewaySyncMeta(String? metaJson) {
  if (metaJson == null || metaJson.trim().isEmpty) {
    return const <String, dynamic>{};
  }
  try {
    final decoded = jsonDecode(metaJson);
    return decoded is Map
        ? decoded.map((key, value) => MapEntry(key.toString(), value))
        : const <String, dynamic>{};
  } catch (_) {
    return const <String, dynamic>{};
  }
}

final zainoGatewayChatSyncProvider = Provider<ZainoGatewayChatSync>(
  (ref) => ZainoGatewayChatSync(ref),
);

final RegExp _reasoningBlockPattern = RegExp(
  r'<details[^>]*type="reasoning"[^>]*>(.*?)</details>\s*',
  dotAll: true,
);

/// The reasoning deliberation inside a locally persisted message, if any.
/// Direct chats carry it as a collapsed details block in the content.
String? _reasoningOf(String persistedContent) {
  final match = _reasoningBlockPattern.firstMatch(persistedContent);
  final text = match?.group(1)?.trim();
  return (text == null || text.isEmpty) ? null : text;
}

/// Portal-bound content: persisted content with the reasoning block
/// lifted out (the portal stores reasoning in its own column).
String _portalContentOf(String persistedContent) {
  return persistedContent.replaceFirst(_reasoningBlockPattern, '').trim();
}

bool _isAppendable(ChatMessage message) {
  if (message.role != 'user' && message.role != 'assistant') return false;
  return _portalContentOf(persistedMessageContent(message)).isNotEmpty;
}

List<ChatMessage> _appendableMessages(Conversation conversation) => [
  for (final message in conversation.messages)
    if (_isAppendable(message)) message,
];

int _epochSec(DateTime time) => time.millisecondsSinceEpoch ~/ 1000;

/// Mirrors the signed-in gateway account's portal conversations into the
/// local direct store, and each completed local gateway turn back to the
/// portal — so a chat started on web appears on mobile and vice versa.
///
/// Semantics (v1, append-only):
///  - Portal-originated conversations (`id == portal id`) are replaced
///    wholesale from the portal rows on pull: the web is the truth.
///  - Mobile-originated conversations keep their local id; the portal id
///    and the count of already-mirrored appendable messages live in the
///    chat meta. Pull merges only the portal tail past that count (web
///    additions), then pushes the local tail past it. Edits/regenerations
///    of already-synced turns on either side are NOT merged in v1.
///  - Temporary chats and non-gateway direct chats never sync.
///
/// Inference is untouched: turns still stream over /v1 and meter there.
/// This service only moves stored rows.
final class ZainoGatewayChatSync {
  ZainoGatewayChatSync(this._ref);

  final Ref _ref;
  bool _running = false;

  ChatDatabaseRepository get _repo => _ref.read(chatDatabaseRepositoryProvider);

  Future<void> pull() async {
    if (_running) return;
    _running = true;
    try {
      await _pull();
    } catch (error, stackTrace) {
      DebugLogger.error(
        'gateway chat pull failed',
        scope: 'gateway/chat-sync',
        error: error,
        stackTrace: stackTrace,
      );
    } finally {
      _running = false;
    }
  }

  Future<void> _pull() async {
    // Await the future, not .value: on cold start the stored account may
    // still be loading, and reading .value would silently skip the sync.
    final account = await _ref.read(zainoGatewayAccountProvider.future);
    if (account == null || account.apiKey.isEmpty) return;
    final client = _ref.read(zainoGatewayClientProvider);
    final dao = _repo.directLocalLocation.database.chatsDao;

    final portalList = await client.listPortalConversations(
      apiKey: account.apiKey,
    );

    // Projects first: shells below reference them by folder id.
    try {
      final projects = await client.listPortalProjects(apiKey: account.apiKey);
      for (final project in projects) {
        await _ensureLocalFolder(project);
      }
    } catch (_) {
      // Best-effort: conversations still sync without their projects.
    }

    // Index local chats by their mirrored portal id.
    final entries = await dao.getChatPage(limit: 200, offset: 0);
    final localByPortalId = <String, String>{};
    final syncedLocalIds = <String>{};
    for (final entry in entries) {
      final row = await dao.getChat(entry.id);
      if (row == null) continue;
      final portalId = gatewayPortalIdFromMetaJson(row.meta);
      if (portalId != null) {
        localByPortalId[portalId] = entry.id;
        syncedLocalIds.add(entry.id);
      } else if (_isGatewayRow(row.rawExtra)) {
        // Created before sync existed (or first turn not yet pushed):
        // the push pass below creates its portal copy.
        syncedLocalIds.add(entry.id);
      }
    }

    var changed = false;
    final seenPortalIds = <String>{};
    for (final portal in portalList) {
      if (portal.id.isEmpty) continue;
      seenPortalIds.add(portal.id);
      final localId = localByPortalId[portal.id] ?? portal.id;
      final localRow = await dao.getChat(localId);
      if (localRow == null) {
        final detail = await client.getPortalConversation(
          apiKey: account.apiKey,
          conversationId: portal.id,
        );
        await _insertFromPortal(detail);
        changed = true;
        continue;
      }
      changed |= await _mergeExisting(localRow, portal, account.apiKey);
    }

    // Web deletions: a portal-originated chat that vanished from the list
    // and has nothing unsynced locally goes away here too.
    for (final entry in entries) {
      final row = await dao.getChat(entry.id);
      final portalId = row == null
          ? null
          : gatewayPortalIdFromMetaJson(row.meta);
      if (portalId == null || portalId != entry.id) continue;
      if (seenPortalIds.contains(portalId)) continue;
      await dao.deleteLocalOnlyChat(entry.id);
      changed = true;
    }

    // Push anything the pull merged or a previous push missed.
    for (final id in syncedLocalIds) {
      await pushConversation(id);
    }
    // Mobile-originated chats created since the scan (first-turn creates)
    // push through the turn-completion hook; the next pull's scan finds
    // them via their stamped meta.

    if (changed) _ref.invalidate(conversationsProvider);
  }

  Future<void> _insertFromPortal(ZainoPortalConversationDetail detail) async {
    final portal = detail.conversation;
    final messages = _mapPortalMessages(detail.messages, portal.model);
    final mintedId = _mintedId(portal.model);
    final blob = directNewChatBlob(
      title: portal.title,
      modelId: mintedId,
      messages: messages,
    );
    final rows = ChatBlobMapper.blobToRows(
      chatId: portal.id,
      blob: blob,
      title: portal.title,
      createdAt: _epochSec(portal.createdAt ?? DateTime.now()),
      updatedAt: _epochSec(portal.lastMessageAt ?? DateTime.now()),
    );
    await _repo.persistNewDirectChat(_repo.directLocalLocation, rows);
    await _writeSyncMeta(
      chatId: portal.id,
      portalId: portal.id,
      portalProjectId: detail.conversation.projectId,
      portalSettings: detail.conversation.settings,
      syncedCount: _appendableMessages(
        // Count only what the portal append route would accept.
        Conversation(
          id: portal.id,
          title: portal.title,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
          messages: messages,
        ),
      ).length,
    );
  }

  /// Merges one portal shell (and, when it moved, its new turns) into an
  /// existing local chat. Returns true when anything was written.
  Future<bool> _mergeExisting(
    dynamic row,
    ZainoPortalConversation portal,
    String apiKey,
  ) async {
    var changed = false;
    final dao = _repo.directLocalLocation.database.chatsDao;
    final lastMessageSec = portal.lastMessageAt == null
        ? row.updatedAt
        : _epochSec(portal.lastMessageAt!);
    final targetFolderId =
        portal.projectId ??
        (row.folderId != null && await _isPortalFolder(row.folderId as String)
            ? null
            : row.folderId as String?);
    if (row.title != portal.title ||
        row.pinned != (portal.pinnedAt != null) ||
        lastMessageSec != row.updatedAt ||
        targetFolderId != row.folderId) {
      await dao.updateLocalOnlyEnvelope(
        row.id as String,
        title: Value(portal.title),
        pinned: Value(portal.pinnedAt != null),
        folderId: Value(targetFolderId),
        updatedAt: Value(lastMessageSec),
      );
      changed = true;
    }
    // A web-side project assignment moves no message timestamps; catch it
    // from the shell alone so project instructions apply on the next turn.
    final shellMeta = decodeGatewaySyncMeta(row.meta as String?);
    if (portal.projectId != null &&
        shellMeta[kGatewayPortalProjectIdKey] != portal.projectId) {
      await _writeSyncMeta(
        chatId: row.id as String,
        portalId: portal.id,
        syncedCount: (shellMeta[kGatewaySyncedCountKey] as num?)?.toInt() ?? 0,
        portalProjectId: portal.projectId,
      );
      changed = true;
    }
    if (lastMessageSec <= (row.updatedAt as int)) return changed;

    final client = _ref.read(zainoGatewayClientProvider);
    final detail = await client.getPortalConversation(
      apiKey: apiKey,
      conversationId: portal.id,
    );
    final appendable = _appendablePortal(detail.messages);
    if (row.id == portal.id) {
      // Portal-originated: the web transcript is the truth.
      final messages = _mapPortalMessages(detail.messages, portal.model);
      await _rewriteMessages(row.id as String, messages);
      await _writeSyncMeta(
        chatId: row.id as String,
        portalId: portal.id,
        syncedCount: appendable.length,
        portalProjectId: detail.conversation.projectId,
        portalSettings: detail.conversation.settings,
      );
      return true;
    }
    // Mobile-originated: append only the web tail past the synced count.
    final meta = decodeGatewaySyncMeta(row.meta as String?);
    final synced = (meta[kGatewaySyncedCountKey] as num?)?.toInt() ?? 0;
    if (appendable.length <= synced) return changed;
    final tail = appendable.sublist(synced);
    final local = await _loadLocal(row.id as String);
    if (local == null) return changed;
    final mapped = _mapPortalMessages(tail, portal.model);
    final baseIndex = local.messages.length;
    await _repo.persistDirectMessages(
      _repo.directLocalLocation,
      chatId: row.id as String,
      messages: [
        for (var i = 0; i < mapped.length; i++)
          directMessageRow(
            chatId: row.id as String,
            message: mapped[i],
            parentId: i == 0 ? local.messages.lastOrNull?.id : mapped[i - 1].id,
            childrenIds: i + 1 < mapped.length ? [mapped[i + 1].id] : const [],
            orderIndex: baseIndex + i,
          ),
      ],
      currentMessageId: mapped.lastOrNull?.id,
      updatedAt: _epochSec(DateTime.now()),
    );
    await _writeSyncMeta(
      chatId: row.id as String,
      portalId: portal.id,
      syncedCount: synced + tail.length,
      portalProjectId: detail.conversation.projectId,
      portalSettings: detail.conversation.settings,
    );
    return true;
  }

  /// Mirrors one local gateway conversation's unsynced tail to the portal,
  /// creating the portal row on first push. No-op for non-gateway,
  /// temporary, or already-synced chats.
  Future<void> pushConversation(String localId) async {
    try {
      await _pushConversation(localId);
    } catch (error, stackTrace) {
      DebugLogger.error(
        'gateway chat push failed',
        scope: 'gateway/chat-sync',
        error: error,
        stackTrace: stackTrace,
        data: {'conversationId': localId},
      );
    }
  }

  Future<void> _pushConversation(String localId) async {
    final account = await _ref.read(zainoGatewayAccountProvider.future);
    if (account == null || account.apiKey.isEmpty) return;
    if (isTemporaryChat(localId)) return;
    final conversation = await _loadLocal(localId);
    if (conversation == null) return;
    final decoded = DirectModelId.decode(conversation.model ?? '');
    if (decoded == null || decoded.profileId != kZainoGatewayProfileId) {
      return;
    }
    final dao = _repo.directLocalLocation.database.chatsDao;
    final row = await dao.getChat(localId);
    final meta = decodeGatewaySyncMeta(row?.meta);
    var portalId = meta[kGatewayPortalIdKey] as String?;
    var synced = (meta[kGatewaySyncedCountKey] as num?)?.toInt() ?? 0;
    final appendable = _appendableMessages(conversation);
    if (synced > appendable.length) synced = appendable.length;

    final client = _ref.read(zainoGatewayClientProvider);
    if (portalId == null || portalId.isEmpty) {
      final firstUser = appendable.where((m) => m.role == 'user').firstOrNull;
      final created = await client.createPortalConversation(
        apiKey: account.apiKey,
        alias: decoded.remoteModelId,
        firstMessage: (firstUser?.content ?? conversation.title).substring(
          0,
          (firstUser?.content ?? conversation.title).length.clamp(0, 4000),
        ),
      );
      portalId = created.id;
      synced = 0;
    }
    final messagePatches = <String, Map<String, Object?>>{};
    final tail = appendable.sublist(synced);
    if (tail.isNotEmpty) {
      final payloads = <Map<String, Object?>>[];
      for (final message in tail) {
        final payload = <String, Object?>{
          'role': message.role,
          'content': _portalContentOf(persistedMessageContent(message)),
          'reasoning': _reasoningOf(persistedMessageContent(message)),
          'model': message.role == 'assistant' ? decoded.remoteModelId : null,
          'status': message.error != null ? 'error' : 'complete',
        };
        if (message.role == 'user') {
          final attachmentIds = await _uploadAttachmentsFor(
            message,
            account.apiKey,
          );
          if (attachmentIds.isNotEmpty) {
            payload['attachmentIds'] = attachmentIds;
          }
        }
        payloads.add(payload);
      }
      final portalIds = await client.appendPortalMessages(
        apiKey: account.apiKey,
        conversationId: portalId,
        messages: payloads,
      );
      for (var i = 0; i < tail.length && i < portalIds.length; i++) {
        messagePatches[tail[i].id] = <String, Object?>{
          'portalMessageId': portalIds[i],
        };
      }
      synced += tail.length;
    }
    await _writeSyncMeta(
      chatId: localId,
      portalId: portalId,
      syncedCount: synced,
      messageMetaPatches: messagePatches,
    );
    _ref.invalidate(conversationsProvider);
  }

  /// Stores (or clears) the caller's rating on one mirrored message.
  /// Ensures the conversation is pushed first so the portal message id
  /// exists; returns false when the message has no portal copy (not a
  /// gateway chat, or the push failed) — the rating is simply not synced.
  Future<bool> setMessageFeedback({
    required String conversationId,
    required String localMessageId,
    required String? rating,
  }) async {
    try {
      final account = await _ref.read(zainoGatewayAccountProvider.future);
      if (account == null || account.apiKey.isEmpty) return false;
      final dao = _repo.directLocalLocation.database.chatsDao;
      var row = await dao.getChat(conversationId);
      var portalId = gatewayPortalIdFromMetaJson(row?.meta);
      if (portalId == null) {
        await _pushConversation(conversationId);
        row = await dao.getChat(conversationId);
        portalId = gatewayPortalIdFromMetaJson(row?.meta);
      }
      if (portalId == null) return false;
      final local = await _loadLocal(conversationId);
      final message = local?.messages
          .where((m) => m.id == localMessageId)
          .firstOrNull;
      if (message == null) return false;
      final portalMessageId =
          message.metadata?['portalMessageId'] as String? ??
          (conversationId == portalId ? localMessageId : null);
      if (portalMessageId == null || portalMessageId.isEmpty) return false;
      await _ref
          .read(zainoGatewayClientProvider)
          .setPortalMessageFeedback(
            apiKey: account.apiKey,
            messageId: portalMessageId,
            rating: rating,
          );
      final synced =
          (decodeGatewaySyncMeta(row?.meta)[kGatewaySyncedCountKey] as num?)
              ?.toInt() ??
          0;
      await _writeSyncMeta(
        chatId: conversationId,
        portalId: portalId,
        syncedCount: synced,
        messageMetaPatches: <String, Map<String, Object?>>{
          localMessageId: <String, Object?>{'feedback': rating},
        },
      );
      return true;
    } catch (error, stackTrace) {
      DebugLogger.error(
        'gateway feedback failed',
        scope: 'gateway/chat-sync',
        error: error,
        stackTrace: stackTrace,
        data: {'conversationId': conversationId},
      );
      return false;
    }
  }

  /// The portal id for a local conversation, pushing first if needed.
  Future<String?> ensurePortalConversationId(String localId) async {
    await _pushConversation(localId);
    final dao = _repo.directLocalLocation.database.chatsDao;
    final row = await dao.getChat(localId);
    return gatewayPortalIdFromMetaJson(row?.meta);
  }

  /// Moves a synced conversation to a portal project (null removes it).
  Future<void> setConversationProject(
    String localId,
    String? portalProjectId,
  ) async {
    try {
      final account = await _ref.read(zainoGatewayAccountProvider.future);
      if (account == null || account.apiKey.isEmpty) return;
      final portalId = await ensurePortalConversationId(localId);
      if (portalId == null) return;
      await _ref
          .read(zainoGatewayClientProvider)
          .setPortalConversationProject(
            apiKey: account.apiKey,
            conversationId: portalId,
            projectId: portalProjectId,
          );
    } catch (error, stackTrace) {
      DebugLogger.error(
        'gateway project assignment failed',
        scope: 'gateway/chat-sync',
        error: error,
        stackTrace: stackTrace,
        data: {'conversationId': localId},
      );
    }
  }

  Future<void> _ensureLocalFolder(ZainoPortalProject project) async {
    final foldersDao = _repo.directLocalLocation.database.foldersDao;
    final nowSec = _epochSec(DateTime.now());
    await foldersDao.upsertServerFolder(<String, dynamic>{
      'id': project.id,
      'name': project.name,
      'created_at': nowSec,
      'updated_at': nowSec,
      'meta': <String, dynamic>{kGatewayPortalProjectIdKey: project.id},
    });
  }

  Future<bool> _isPortalFolder(String folderId) async {
    final row = await _repo.directLocalLocation.database.foldersDao.getFolder(
      folderId,
    );
    if (row == null) return false;
    try {
      final decoded = jsonDecode(row.rawExtra);
      final meta = decoded is Map ? decoded['meta'] : null;
      return meta is Map && meta[kGatewayPortalProjectIdKey] != null;
    } catch (_) {
      return false;
    }
  }

  /// Uploads a user turn's files to the portal store, best-effort: files
  /// whose tray state (or bytes) is gone mirror as text-only, exactly as
  /// before attachments synced. Returns portal attachment ids.
  Future<List<String>> _uploadAttachmentsFor(
    ChatMessage message,
    String apiKey,
  ) async {
    final wanted = <String>{
      ...?message.attachmentIds,
      for (final file in message.files ?? const <Map<String, dynamic>>[])
        if (file['id'] is String) file['id'] as String,
    };
    if (wanted.isEmpty) return const <String>[];
    final states = _ref.read(attachedFilesProvider);
    final byId = <String, FileUploadState>{
      for (final state in states)
        if (state.fileId != null) state.fileId!: state,
    };
    final ids = <String>[];
    for (final attachmentId in wanted) {
      if (ids.length >= 10) break;
      final state = byId[attachmentId];
      if (state == null) continue;
      try {
        final List<int> bytes;
        final dataUrl = state.base64DataUrl;
        if (dataUrl != null && dataUrl.contains(',')) {
          bytes = base64Decode(dataUrl.split(',').last);
        } else if (await state.file.exists()) {
          bytes = await state.file.readAsBytes();
        } else {
          continue;
        }
        if (bytes.isEmpty || bytes.length > 10 * 1024 * 1024) continue;
        ids.add(
          await _ref
              .read(zainoGatewayClientProvider)
              .uploadPortalAttachment(
                apiKey: apiKey,
                bytes: bytes,
                filename: state.fileName,
              ),
        );
      } catch (_) {
        // One refused file never blocks the turn mirror.
      }
    }
    return ids;
  }

  /// Reports one mirrored assistant message for review. Rides the
  /// feedback row (rating preserved, comment flagged) so it lands in the
  /// same moderation surface the web thumbs-up/down feed.
  Future<bool> reportMessage({
    required String conversationId,
    required String localMessageId,
  }) async {
    try {
      final account = await _ref.read(zainoGatewayAccountProvider.future);
      if (account == null || account.apiKey.isEmpty) return false;
      final dao = _repo.directLocalLocation.database.chatsDao;
      var row = await dao.getChat(conversationId);
      var portalId = gatewayPortalIdFromMetaJson(row?.meta);
      if (portalId == null) {
        await _pushConversation(conversationId);
        row = await dao.getChat(conversationId);
        portalId = gatewayPortalIdFromMetaJson(row?.meta);
      }
      if (portalId == null) return false;
      final local = await _loadLocal(conversationId);
      final message = local?.messages
          .where((m) => m.id == localMessageId)
          .firstOrNull;
      if (message == null) return false;
      final portalMessageId =
          message.metadata?['portalMessageId'] as String? ??
          (conversationId == portalId ? localMessageId : null);
      if (portalMessageId == null || portalMessageId.isEmpty) return false;
      final currentRating = message.metadata?['feedback'] as String?;
      await _ref
          .read(zainoGatewayClientProvider)
          .setPortalMessageFeedback(
            apiKey: account.apiKey,
            messageId: portalMessageId,
            rating: (currentRating == 'up' || currentRating == 'down')
                ? currentRating
                : null,
            comment: 'REPORT',
          );
      return true;
    } catch (error, stackTrace) {
      DebugLogger.error(
        'gateway report failed',
        scope: 'gateway/chat-sync',
        error: error,
        stackTrace: stackTrace,
        data: {'conversationId': conversationId},
      );
      return false;
    }
  }

  /// Archives the portal copy of a locally deleted conversation.
  Future<void> archivePortalConversation(String portalId) async {
    try {
      final account = await _ref.read(zainoGatewayAccountProvider.future);
      if (account == null || account.apiKey.isEmpty) return;
      await _ref
          .read(zainoGatewayClientProvider)
          .archivePortalConversation(
            apiKey: account.apiKey,
            conversationId: portalId,
          );
    } catch (error, stackTrace) {
      DebugLogger.error(
        'gateway chat archive failed',
        scope: 'gateway/chat-sync',
        error: error,
        stackTrace: stackTrace,
        data: {'portalId': portalId},
      );
    }
  }

  Future<Conversation?> _loadLocal(String chatId) async {
    final located = await _repo.loadConversation(
      chatId,
      preferred: ChatStorageKind.directLocal,
    );
    return located?.conversation;
  }

  Future<void> _rewriteMessages(
    String chatId,
    List<ChatMessage> messages,
  ) async {
    final local = await _loadLocal(chatId);
    if (local == null) return;
    final mintedId = _mintedId(null, fallback: local.model);
    final blob = directNewChatBlob(
      title: local.title,
      modelId: mintedId,
      messages: messages,
    );
    final rows = ChatBlobMapper.blobToRows(
      chatId: chatId,
      blob: blob,
      title: local.title,
      folderId: local.folderId,
      pinned: local.pinned,
      archived: local.archived,
      createdAt: _epochSec(local.createdAt),
      updatedAt: _epochSec(local.updatedAt),
    );
    final dao = _repo.directLocalLocation.database.chatsDao;
    final existingMeta = decodeGatewaySyncMeta(
      (await dao.getChat(chatId))?.meta,
    );
    await dao.upsertLocalOnlyChat(rows: rows, meta: existingMeta);
  }

  /// Persists sync state into the chat row's meta column by rewriting the
  /// chat rows from its current messages (direct chats are linear, so the
  /// blob rebuild is lossless for them).
  Future<void> _writeSyncMeta({
    required String chatId,
    required String portalId,
    required int syncedCount,
    String? portalProjectId,
    Map<String, Object?>? portalSettings,
    Map<String, Map<String, Object?>> messageMetaPatches =
        const <String, Map<String, Object?>>{},
  }) async {
    final local = await _loadLocal(chatId);
    if (local == null) return;
    final dao = _repo.directLocalLocation.database.chatsDao;
    final existingMeta = decodeGatewaySyncMeta(
      (await dao.getChat(chatId))?.meta,
    );
    final merged = <String, dynamic>{
      ...existingMeta,
      kGatewayPortalIdKey: portalId,
      kGatewaySyncedCountKey: syncedCount,
      kGatewayPortalProjectIdKey: ?portalProjectId,
      kGatewayPortalSettingsKey: ?portalSettings,
    };
    final mintedId = _mintedId(null, fallback: local.model);
    final patchedMessages = <ChatMessage>[
      for (final message in local.messages)
        if (messageMetaPatches[message.id] case final patch?)
          message.copyWith(
            metadata: <String, dynamic>{...?message.metadata, ...patch},
          )
        else
          message,
    ];
    final blob = directNewChatBlob(
      title: local.title,
      modelId: mintedId,
      messages: patchedMessages,
    );
    final rows = ChatBlobMapper.blobToRows(
      chatId: chatId,
      blob: blob,
      title: local.title,
      folderId: local.folderId,
      pinned: local.pinned,
      archived: local.archived,
      createdAt: _epochSec(local.createdAt),
      updatedAt: _epochSec(local.updatedAt),
    );
    await dao.upsertLocalOnlyChat(rows: rows, meta: merged);
  }

  /// Whether a stored chat row's blob models belong to the gateway profile.
  bool _isGatewayRow(String rawExtraJson) {
    try {
      final decoded = jsonDecode(rawExtraJson);
      final models = decoded is Map ? decoded['models'] : null;
      final first = models is List && models.isNotEmpty ? models.first : null;
      if (first is! String) return false;
      return DirectModelId.decode(first)?.profileId == kZainoGatewayProfileId;
    } catch (_) {
      return false;
    }
  }

  String _mintedId(String? alias, {String? fallback}) {
    if (fallback != null && fallback.isNotEmpty) return fallback;
    if (alias == null || alias.isEmpty) return alias ?? '';
    return DirectModelId.encode(kZainoGatewayProfileId, alias);
  }

  List<ZainoPortalMessage> _appendablePortal(
    List<ZainoPortalMessage> messages,
  ) => [
    for (final message in messages)
      if ((message.role == 'user' || message.role == 'assistant') &&
          message.content.trim().isNotEmpty)
        message,
  ];

  List<ChatMessage> _mapPortalMessages(
    List<ZainoPortalMessage> messages,
    String? alias,
  ) {
    final mintedId = _mintedId(alias);
    return <ChatMessage>[
      for (final message in messages)
        ChatMessage(
          id: message.id,
          role: message.role,
          content: [
            if (message.reasoning != null &&
                message.reasoning!.trim().isNotEmpty)
              '<details type="reasoning">\n${message.reasoning}\n</details>\n',
            message.content,
          ].join(),
          timestamp: message.createdAt ?? DateTime.now(),
          model: message.role == 'assistant' ? mintedId : null,
          files: message.role == 'user' && message.attachments.isNotEmpty
              ? <Map<String, dynamic>>[
                  for (final attachment in message.attachments)
                    <String, dynamic>{
                      'type': 'file',
                      'id': attachment['id']?.toString(),
                      'name': attachment['filename']?.toString() ?? 'file',
                      'filename': attachment['filename']?.toString(),
                      'kind': attachment['kind']?.toString(),
                      'source': 'portal',
                    },
                ]
              : null,
        ),
    ];
  }
}
