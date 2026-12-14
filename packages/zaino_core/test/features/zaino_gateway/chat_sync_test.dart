import 'dart:convert';
import 'dart:typed_data';

import 'package:checks/checks.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:riverpod/riverpod.dart';
import 'package:test/test.dart';

import 'package:zaino_core/database/app_database.dart';
import 'package:zaino_core/database/chat_database_repository.dart';
import 'package:zaino_core/database/database_provider.dart';
import 'package:zaino_core/database/mappers/chat_blob_mapper.dart';
import 'package:zaino_core/features/direct_connections/services/direct_chat_storage.dart';
import 'package:zaino_core/features/direct_connections/services/direct_model_registry.dart';
import 'package:zaino_core/features/zaino_gateway/models/zaino_gateway_models.dart';
import 'package:zaino_core/features/zaino_gateway/providers/zaino_gateway_providers.dart';
import 'package:zaino_core/features/zaino_gateway/services/zaino_gateway_chat_sync.dart';
import 'package:zaino_core/features/zaino_gateway/services/zaino_gateway_client.dart';
import 'package:zaino_core/features/zaino_gateway/services/zaino_gateway_profiles.dart';
import 'package:zaino_core/features/zaino_gateway/services/zaino_gateway_store.dart';
import 'package:zaino_core/models/chat_message.dart';
import 'package:zaino_core/ports/secure_key_value_store.dart';
import 'package:zaino_core/providers/storage_providers.dart';
import 'package:zaino_core/services/secure_credential_storage.dart';

const _portalId = '11111111-1111-4111-8111-111111111111';
const _createdPortalId = '22222222-2222-4222-8222-222222222222';

final class _Recorded {
  const _Recorded(this.method, this.path, this.body);
  final String method;
  final String path;
  final Map<String, Object?>? body;
}

/// A scripted portal: conversation list/detail reads and create/append
/// writes, with every request recorded for assertions.
final class _PortalAdapter implements HttpClientAdapter {
  final requests = <_Recorded>[];

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    Map<String, Object?>? body;
    if (requestStream != null) {
      final bytes = await requestStream.expand((e) => e).toList();
      if (bytes.isNotEmpty) {
        body = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      }
    }
    final uriPath = options.uri.path;
    requests.add(_Recorded(options.method, uriPath, body));
    final payload = _respond(options.method, uriPath);
    return ResponseBody.fromString(
      jsonEncode(payload),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  Object? _respond(String method, String path) {
    const base = '/api/chat/conversations';
    if (method == 'GET' && path == base) {
      return <String, Object?>{
        'conversations': [
          <String, Object?>{
            'id': _portalId,
            'title': 'Web chat',
            'model': 'smart',
            'lastMessageAt': '2026-12-13T10:00:00.000Z',
            'pinnedAt': null,
            'createdAt': '2026-12-13T09:00:00.000Z',
            'projectId': null,
          },
        ],
      };
    }
    if (method == 'GET' && path == '$base/$_portalId') {
      return <String, Object?>{
        'conversation': <String, Object?>{
          'id': _portalId,
          'title': 'Web chat',
          'model': 'smart',
          'settings': null,
          'temporary': false,
          'projectId': null,
        },
        'messages': [
          <String, Object?>{
            'id': 'm-user-1',
            'role': 'user',
            'content': 'hello from web',
            'reasoning': null,
            'model': null,
            'status': 'complete',
            'createdAt': '2026-12-13T09:00:01.000Z',
          },
          <String, Object?>{
            'id': 'm-asst-1',
            'role': 'assistant',
            'content': 'hi from web',
            'reasoning': 'thinking hard',
            'model': 'smart',
            'status': 'complete',
            'createdAt': '2026-12-13T09:00:05.000Z',
          },
        ],
      };
    }
    if (method == 'POST' && path == base) {
      return <String, Object?>{'id': _createdPortalId, 'title': 'Mobile chat'};
    }
    if (method == 'POST' && path == '$base/$_createdPortalId/messages') {
      return <String, Object?>{
        'ids': ['p-user', 'p-asst'],
      };
    }
    throw StateError('unexpected portal request: $method $path');
  }
}

void main() {
  group('ZainoGatewayChatSync', () {
    late AppDatabase db;
    late ChatDatabaseRepository repo;
    late _PortalAdapter adapter;
    late ProviderContainer container;
    late ZainoGatewayChatSync sync;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      repo = ChatDatabaseRepository(
        openWebUiDatabase: null,
        directLocalDatabase: db,
      );
      adapter = _PortalAdapter();
      final dio = Dio()..httpClientAdapter = adapter;
      final store = InMemorySecureKeyValueStore();
      await ZainoGatewayStore(storage: SecureCredentialStorage(instance: store))
          .saveAccount(const ZainoGatewayAccount(apiKey: 'zn-testkey123456'));
      container = ProviderContainer(
        overrides: [
          secureStorageProvider.overrideWithValue(store),
          zainoGatewayClientProvider.overrideWithValue(
            ZainoGatewayClient(
              endpoint: const ZainoGatewayEndpoint(),
              dio: dio,
            ),
          ),
          chatDatabaseRepositoryProvider.overrideWithValue(repo),
        ],
      );
      sync = container.read(zainoGatewayChatSyncProvider);
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    test('pull inserts a portal conversation with its turns', () async {
      await sync.pull();

      final located = await repo.loadConversation(
        _portalId,
        preferred: ChatStorageKind.directLocal,
      );
      check(located).isNotNull();
      final messages = located!.conversation.messages;
      check(messages).has((m) => m.length, 'length').equals(2);
      check(messages[0].content).equals('hello from web');
      check(messages[1].content).contains('hi from web');
      check(messages[1].content).contains('thinking hard');

      final row = await db.chatsDao.getChat(_portalId);
      check(gatewayPortalIdFromMetaJson(row!.meta)).equals(_portalId);
      final meta = decodeGatewaySyncMeta(row.meta);
      check(meta[kGatewaySyncedCountKey]).equals(2);
    });

    test('push creates the portal row and mirrors the turn', () async {
      final minted = DirectModelId.encode(kZainoGatewayProfileId, 'smart');
      final user = ChatMessage(
        id: 'local-user',
        role: 'user',
        content: 'book the table',
        timestamp: DateTime.utc(2026, 12, 13, 9),
      );
      final assistant = ChatMessage(
        id: 'local-asst',
        role: 'assistant',
        content: '<details type="reasoning">\npondering\n</details>\nThe table is booked.',
        timestamp: DateTime.utc(2026, 12, 13, 9, 0, 5),
        model: minted,
      );
      const chatId = 'direct-local:local-chat';
      final blob = directNewChatBlob(
        title: 'book the table',
        modelId: minted,
        messages: [user, assistant],
      );
      await repo.persistNewDirectChat(
        repo.directLocalLocation,
        ChatBlobMapper.blobToRows(
          chatId: chatId,
          blob: blob,
          title: 'book the table',
          createdAt: 1760000000,
          updatedAt: 1760000010,
        ),
      );

      await sync.pushConversation(chatId);

      final posts = adapter.requests.where((r) => r.method == 'POST').toList();
      check(posts).has((p) => p.length, 'length').equals(2);
      check(posts[0].path).endsWith('/api/chat/conversations');
      check(posts[0].body!['alias']).equals('smart');
      check(posts[1].path).endsWith('/messages');
      final sent = (posts[1].body!['messages'] as List)
          .cast<Map<String, dynamic>>();
      check(sent).has((m) => m.length, 'length').equals(2);
      check(sent[1]['reasoning']).equals('pondering');
      check(sent[1]['content']).equals('The table is booked.');

      final row = await db.chatsDao.getChat(chatId);
      check(gatewayPortalIdFromMetaJson(row!.meta)).equals(_createdPortalId);
      check(decodeGatewaySyncMeta(row.meta)[kGatewaySyncedCountKey]).equals(2);

      // A second push sends nothing new.
      adapter.requests.clear();
      await sync.pushConversation(chatId);
      check(adapter.requests).isEmpty();
    });

    test('non-gateway chats never push', () async {
      final minted = DirectModelId.encode('some-other-profile', 'llama');
      final user = ChatMessage(
        id: 'u1',
        role: 'user',
        content: 'hi',
        timestamp: DateTime.utc(2026, 12, 13, 9),
      );
      const chatId = 'direct-local:other';
      await repo.persistNewDirectChat(
        repo.directLocalLocation,
        ChatBlobMapper.blobToRows(
          chatId: chatId,
          blob: directNewChatBlob(
            title: 'hi',
            modelId: minted,
            messages: [user],
          ),
          title: 'hi',
          createdAt: 1760000000,
          updatedAt: 1760000000,
        ),
      );

      await sync.pushConversation(chatId);
      check(adapter.requests).isEmpty();
    });
  });

  test('portal detail parses conversation and messages', () {
    final detail = ZainoPortalConversationDetail.fromJson(<String, Object?>{
      'conversation': <String, Object?>{
        'id': _portalId,
        'title': 'Web chat',
        'model': 'smart',
      },
      'messages': <Object?>[
        <String, Object?>{
          'id': 'm1',
          'role': 'assistant',
          'content': 'hi',
          'reasoning': 'why',
          'createdAt': '2026-12-13T09:00:05.000Z',
        },
      ],
    });
    check(detail.conversation.title).equals('Web chat');
    check(detail.messages.single.reasoning).equals('why');
    check(detail.messages.single.createdAt).isNotNull();
  });
}
