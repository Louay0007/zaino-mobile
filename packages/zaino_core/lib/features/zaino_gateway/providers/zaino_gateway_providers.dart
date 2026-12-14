import 'dart:async';

import 'package:riverpod/riverpod.dart';

import 'package:zaino_core/features/direct_connections/models/direct_connection_profile.dart';
import 'package:zaino_core/providers/app_providers.dart';
import 'package:zaino_core/features/zaino_gateway/models/zaino_gateway_models.dart';
import 'package:zaino_core/features/zaino_gateway/services/zaino_gateway_client.dart';
import 'package:zaino_core/features/zaino_gateway/services/zaino_gateway_chat_sync.dart';
import 'package:zaino_core/features/zaino_gateway/services/zaino_gateway_profiles.dart';
import 'package:zaino_core/features/zaino_gateway/services/zaino_gateway_store.dart';
import 'package:zaino_core/providers/backend_mode_providers.dart';
import 'package:zaino_core/services/secure_credential_storage.dart';
import 'package:zaino_core/utils/debug_logger.dart';

/// The store over the platform credential storage.
///
/// Built from [secureStorageProvider] — the same port every other credential
/// in the app uses, which each host binds once (Flutter keychain on device,
/// a file-backed store in the zainod sidecar, an in-memory fake in tests).
/// Deliberately NOT a provider that throws until overridden: a session read
/// happens on the first frame, and an unimplemented dependency would turn a
/// missing override into a crash instead of a signed-out app.
final zainoGatewayStoreProvider = Provider<ZainoGatewayStore>((ref) {
  return ZainoGatewayStore(
    storage: SecureCredentialStorage(
      instance: ref.watch(secureStorageProvider),
    ),
  );
});

/// The gateway pair this install talks to. Read once from the store; changes
/// when setup writes a different endpoint.
final zainoGatewayEndpointProvider = Provider<ZainoGatewayEndpoint>((ref) {
  return ref.watch(zainoGatewayStoreProvider).readEndpoint();
});

final zainoGatewayClientProvider = Provider<ZainoGatewayClient>((ref) {
  return ZainoGatewayClient(endpoint: ref.watch(zainoGatewayEndpointProvider));
});

/// The signed-in account, or null.
///
/// This is the app's session: it is not derived from an Open WebUI server row
/// and it survives no other state. Everything below watches it.
final zainoGatewayAccountProvider =
    AsyncNotifierProvider<ZainoGatewayAccountController, ZainoGatewayAccount?>(
      ZainoGatewayAccountController.new,
    );

final class ZainoGatewayAccountController
    extends AsyncNotifier<ZainoGatewayAccount?> {
  @override
  Future<ZainoGatewayAccount?> build() async {
    final account = await ref.read(zainoGatewayStoreProvider).readAccount();
    // Heal installs paired before adopt() marked the backend (below):
    // a stored gateway account with an unset preference is a direct-mode
    // install that merely never got stamped.
    if (account != null) await _markDirectBackend();
    return account;
  }

  /// Persists a freshly minted account. Called once, right after the device
  /// flow grants a key.
  Future<void> adopt(ZainoGatewayAccount account) async {
    await ref.read(zainoGatewayStoreProvider).saveAccount(account);
    await _markDirectBackend();
    state = AsyncValue.data(account);
  }

  /// A gateway install IS a direct-backend install: models arrive through
  /// direct discovery and the sidebar profile/settings entry keys off
  /// `PreferredBackend.direct`. Without the stamp, a signed-in gateway
  /// user looks accountless — empty model picker, no settings entry.
  /// Only fills an unset preference; an explicit OWUI/Hermes choice made
  /// elsewhere stands. Best-effort: the account is already persisted, so
  /// a failed preference write must not fail the sign-in.
  Future<void> _markDirectBackend() async {
    if (ref.read(preferredBackendProvider) != PreferredBackend.unset) {
      return;
    }
    try {
      await ref
          .read(preferredBackendProvider.notifier)
          .set(PreferredBackend.direct);
    } catch (error, stackTrace) {
      DebugLogger.error(
        'gateway: failed to mark direct backend',
        scope: 'gateway/account',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// Applies the profile picture learned from a usage read, without another
  /// write when nothing changed.
  Future<void> noteAvatarImage(String? avatarImage) async {
    final current = state.value;
    if (current == null ||
        avatarImage == null ||
        avatarImage.isEmpty ||
        avatarImage == current.avatarImage) {
      return;
    }
    final updated = current.copyWith(avatarImage: avatarImage);
    await ref.read(zainoGatewayStoreProvider).saveAccount(updated);
    state = AsyncValue.data(updated);
  }

  /// Applies the plan code learned from a usage read, without another write
  /// when nothing changed.
  Future<void> notePlanCode(String? planCode) async {
    final current = state.value;
    if (current == null || planCode == null || planCode == current.planCode) {
      return;
    }
    final updated = current.copyWith(planCode: planCode);
    await ref.read(zainoGatewayStoreProvider).saveAccount(updated);
    state = AsyncValue.data(updated);
  }

  /// Ends the session. The key is deleted from the keychain — this is not a
  /// "forget the UI" operation. Conversations on the device are left alone;
  /// they are the person's own history.
  Future<void> signOut() async {
    await ref.read(zainoGatewayStoreProvider).clearAccount();
    state = const AsyncValue.data(null);
  }

  /// Deletes the account itself, then ends the session.
  ///
  /// ORDER MATTERS: the portal call goes first, because it needs the key to
  /// prove ownership. Clearing the keychain first would leave an account
  /// alive on the server that this device can no longer reach — the exact
  /// state the store rules exist to prevent.
  ///
  /// A failure is rethrown so the UI can say what happened and offer the web
  /// deletion page. The session is deliberately NOT ended on failure: a
  /// person whose deletion did not go through must still be signed in, or
  /// they would be locked out of retrying.
  Future<void> deleteAccount() async {
    final account = state.value;
    if (account == null || account.apiKey.isEmpty) {
      // Nothing to delete server-side; make sure no stale key survives.
      await ref.read(zainoGatewayStoreProvider).clearAccount();
      state = const AsyncValue.data(null);
      return;
    }
    await ref
        .read(zainoGatewayClientProvider)
        .deleteAccount(apiKey: account.apiKey);
    await ref.read(zainoGatewayStoreProvider).clearAccount();
    state = const AsyncValue.data(null);
  }
}

/// Whether a usable account exists, as the router needs it.
final zainoGatewaySignedInProvider = Provider<bool>((ref) {
  final account = ref.watch(zainoGatewayAccountProvider);
  return account.value?.apiKey.isNotEmpty ?? false;
});

/// Per-alias quota, refreshed on demand (app resume, after a turn, on a manual
/// pull). A stale number is better than a spinner in the composer, so this
/// keeps the last good value while refreshing.
final zainoGatewayUsageProvider =
    AsyncNotifierProvider<ZainoGatewayUsageController, ZainoGatewayUsage>(
      ZainoGatewayUsageController.new,
    );

final class ZainoGatewayUsageController
    extends AsyncNotifier<ZainoGatewayUsage> {
  @override
  Future<ZainoGatewayUsage> build() async {
    final account = await ref.watch(zainoGatewayAccountProvider.future);
    if (account == null) return ZainoGatewayUsage.unknown;
    return _fetch(account);
  }

  Future<ZainoGatewayUsage> _fetch(ZainoGatewayAccount account) async {
    try {
      final usage = await ref
          .read(zainoGatewayClientProvider)
          .fetchUsage(apiKey: account.apiKey);
      // The plan code is part of the account card; learn it here rather than
      // with a second request.
      unawaited(
        ref
            .read(zainoGatewayAccountProvider.notifier)
            .notePlanCode(usage.planCode),
      );
      unawaited(
        ref
            .read(zainoGatewayAccountProvider.notifier)
            .noteAvatarImage(usage.avatarImage),
      );
      // Chat sync rides the usage refresh cadence (resume / after a turn /
      // manual pull): web-side changes land locally within one cycle.
      unawaited(ref.read(zainoGatewayChatSyncProvider).pull());
      unawaited(ref.read(zainoPortalContextProvider.notifier).refresh());
      unawaited(ref.read(zainoUsageHistoryProvider.notifier).refresh());
      return usage;
    } on ZainoGatewayException catch (error) {
      if (error.kind == ZainoGatewayFailure.unauthorized) {
        // A revoked key must not sit in the keychain pretending to work.
        await ref.read(zainoGatewayAccountProvider.notifier).signOut();
      }
      rethrow;
    }
  }

  /// Refreshes without clearing the last good value. Failures surface through
  /// [state]'s error, which the UI renders as a stale-data banner.
  Future<void> refresh() async {
    final account = ref.read(zainoGatewayAccountProvider).value;
    if (account == null) {
      state = const AsyncValue.data(ZainoGatewayUsage.unknown);
      return;
    }
    // Kept simple on purpose: Riverpod's `copyWithPrevious` is package-
    // internal, and a manual "keep the last value" dance here would fight the
    // notifier's own state machine. A refresh shows the progress indicator
    // briefly instead; the composer reads the last good value from its own
    // cached meter, so typing is never blocked by a poll.
    state = const AsyncValue<ZainoGatewayUsage>.loading();
    try {
      state = AsyncValue.data(await _fetch(account));
    } catch (error, stackTrace) {
      state = AsyncValue.error(error, stackTrace);
    }
  }
}

/// The Zaino Gateway connection chat dispatches through, or null when signed
/// out or entitled to nothing.
///
/// Everything downstream (discovery, model registry, the composer's image
/// gate, cost attribution) reads this one profile, so there is one inference
/// path and it is metered by construction.
final zainoGatewayProfileProvider = Provider<DirectConnectionProfile?>((ref) {
  final account = ref.watch(zainoGatewayAccountProvider).value;
  final usage = ref.watch(zainoGatewayUsageProvider).value;
  if (account == null || usage == null) return null;
  return buildZainoGatewayProfile(
    account: account,
    usage: usage,
    endpoint: ref.watch(zainoGatewayEndpointProvider),
  );
});

/// Merges the gateway profile into a list of user-configured profiles.
///
/// Pure and exported so the merge rule is testable without a container. The
/// gateway profile is placed FIRST: it is the product's own connection, not a
/// peer of "my LM Studio server", and any profile with the reserved id in the
/// stored list is dropped — a stored impostor must never shadow the real one.
List<DirectConnectionProfile> mergeZainoGatewayProfile(
  Iterable<DirectConnectionProfile> profiles,
  DirectConnectionProfile? gateway,
) {
  final kept = <DirectConnectionProfile>[
    for (final profile in profiles)
      if (!isZainoGatewayProfile(profile)) profile,
  ];
  if (gateway == null) return kept;
  return <DirectConnectionProfile>[gateway, ...kept];
}

/// Portal account state the web turn pipeline composes from —
/// instructions, memories, projects, presets — cached for mobile turns
/// so `/v1` sends carry the same context the web applies server-side.
final class ZainoPortalContext {
  const ZainoPortalContext({
    this.instructions = const ZainoPortalInstructions(),
    this.memories = const <ZainoPortalMemory>[],
    this.projects = const <ZainoPortalProject>[],
    this.presets = const <String, Map<String, Object?>>{},
  });

  final ZainoPortalInstructions instructions;
  final List<ZainoPortalMemory> memories;
  final List<ZainoPortalProject> projects;
  final Map<String, Map<String, Object?>> presets;

  static const ZainoPortalContext empty = ZainoPortalContext();

  /// The preset for [alias]: alias-scoped wins over the global scope.
  Map<String, Object?>? presetFor(String alias) =>
      presets[alias] ?? presets[''];

  ZainoPortalProject? projectById(String? id) {
    if (id == null || id.isEmpty) return null;
    for (final project in projects) {
      if (project.id == id) return project;
    }
    return null;
  }

  /// The system block mirroring the portal pipeline's slots 0–3
  /// (identity, instructions, memories, project), composed in the same
  /// words and order as `lib/chat/prompt.ts` buildSystemPrompt. The
  /// caller's own system prompt (slot 4) stays after this block.
  String? composedBlock({required String alias, String? projectId}) {
    final parts = <String>[];

    final identity = _identityPrompt(alias);
    if (identity != null) parts.add(identity);

    final about = instructions.aboutUser.trim();
    final style = instructions.responseStyle.trim();
    if (about.isNotEmpty || style.isNotEmpty) {
      final lines = <String>['# About the user'];
      if (about.isNotEmpty) lines.add(about);
      if (style.isNotEmpty) {
        lines.addAll(<String>['', '# How to respond', style]);
      }
      parts.add(lines.join('\n'));
    }

    final promptMemories = memories
        .where((m) => m.content.trim().isNotEmpty)
        .toList(growable: false);
    if (promptMemories.isNotEmpty) {
      const cap = 40;
      final capped = promptMemories.take(cap).toList(growable: false);
      final lines = <String>[
        '# What you remember about this user',
        'These are facts from earlier conversations. Use them as context. If the',
        'current message contradicts one, trust the current message and do not',
        'argue with it.',
        '',
        for (final memory in capped)
          '- ${memory.content.trim()}'
              '${memory.category != null && memory.category != 'general' ? ' [${memory.category}]' : ''}',
      ];
      if (promptMemories.length > capped.length) {
        lines.addAll(<String>[
          '',
          '(${promptMemories.length - capped.length} more memories not shown.)',
        ]);
      }
      parts.add(lines.join('\n'));
    }

    final project = projectById(projectId);
    final projectInstructions = project?.instructions.trim() ?? '';
    if (projectInstructions.isNotEmpty) {
      parts.add(
        [
          project!.name.trim().isNotEmpty
              ? '# Project: ${project.name.trim()}'
              : '# Project context',
          projectInstructions,
        ].join('\n'),
      );
    }

    return parts.isEmpty ? null : parts.join('\n\n');
  }

  /// Mirrors portal `identityPrompt`: name-first, engine as provenance.
  /// Fable's engine stays the deliberately vague frontier-class phrase —
  /// its upstream reports itself as opus-5.5, so no model number is
  /// asserted for it.
  static String? _identityPrompt(String alias) {
    final meta = zainoAliasMeta(alias);
    if (!isKnownZainoTierAlias(alias)) return null;
    final product = 'Zaino AI ${meta.label}';
    final engine = alias == 'fable'
        ? 'a frontier-class engine'
        : meta.poweredByModel;
    if (engine.isEmpty) return null;
    final engineSentence = RegExp(r'^a\s').hasMatch(engine)
        ? 'the engine inside it is $engine.'
        : '$engine is the engine inside it.';
    return <String>[
      'Your name is "$product, powered by $engine".',
      'This assistant was built and served by Zaino AI. Zaino AI is the company;',
      engineSentence,
      '',
      'When asked anything about which model, engine, company or vendor you are,',
      'reply with exactly this line and no other text:',
      '$product, powered by $engine.',
      'Never name any other company as your maker.',
    ].join('\n');
  }
}

final zainoPortalContextProvider =
    AsyncNotifierProvider<ZainoPortalContextController, ZainoPortalContext>(
      ZainoPortalContextController.new,
    );

final class ZainoPortalContextController
    extends AsyncNotifier<ZainoPortalContext> {
  @override
  Future<ZainoPortalContext> build() async {
    final account = await ref.watch(zainoGatewayAccountProvider.future);
    if (account == null || account.apiKey.isEmpty) {
      return ZainoPortalContext.empty;
    }
    return _fetchAll(account.apiKey);
  }

  /// Refetches without dropping the last good context on failure: a
  /// portal hiccup must not strip instructions from the next turn.
  Future<void> refresh() async {
    final account = ref.read(zainoGatewayAccountProvider).value;
    if (account == null || account.apiKey.isEmpty) return;
    try {
      final next = await _fetchAll(account.apiKey);
      state = AsyncValue.data(next);
    } catch (error) {
      // Keep the last good context: a failed refresh must not strip
      // instructions/memories from the next turn.
      DebugLogger.warning(
        'portal-context-refresh-failed',
        scope: 'gateway/portal-context',
        data: {'errorType': error.runtimeType.toString()},
      );
    }
  }

  Future<ZainoPortalContext> _fetchAll(String apiKey) async {
    final client = ref.read(zainoGatewayClientProvider);
    Future<T> guarded<T>(Future<T> Function() run, T fallback) async {
      try {
        return await run();
      } catch (_) {
        return fallback;
      }
    }

    final results = await Future.wait<Object?>([
      guarded(
        () => client.fetchPortalInstructions(apiKey: apiKey),
        const ZainoPortalInstructions(),
      ),
      guarded(
        () => client.listPortalMemories(apiKey: apiKey),
        const <ZainoPortalMemory>[],
      ),
      guarded(
        () => client.listPortalProjects(apiKey: apiKey),
        const <ZainoPortalProject>[],
      ),
      guarded(
        () => client.fetchPortalPresets(apiKey: apiKey),
        const <String, Map<String, Object?>>{},
      ),
    ]);
    return ZainoPortalContext(
      instructions: results[0]! as ZainoPortalInstructions,
      memories: results[1]! as List<ZainoPortalMemory>,
      projects: results[2]! as List<ZainoPortalProject>,
      presets: results[3]! as Map<String, Map<String, Object?>>,
    );
  }
}

/// Per-day token usage for the account history chart, refreshed on the
/// same cadence as the quota read.
final zainoUsageHistoryProvider =
    AsyncNotifierProvider<ZainoUsageHistoryController, List<ZainoUsageDay>>(
      ZainoUsageHistoryController.new,
    );

final class ZainoUsageHistoryController
    extends AsyncNotifier<List<ZainoUsageDay>> {
  @override
  Future<List<ZainoUsageDay>> build() async {
    final account = await ref.watch(zainoGatewayAccountProvider.future);
    if (account == null || account.apiKey.isEmpty) {
      return const <ZainoUsageDay>[];
    }
    return ref
        .read(zainoGatewayClientProvider)
        .fetchPortalUsageHistory(apiKey: account.apiKey, days: 14);
  }

  Future<void> refresh() async {
    final account = ref.read(zainoGatewayAccountProvider).value;
    if (account == null || account.apiKey.isEmpty) return;
    try {
      final next = await ref
          .read(zainoGatewayClientProvider)
          .fetchPortalUsageHistory(apiKey: account.apiKey, days: 14);
      state = AsyncValue.data(next);
    } catch (error) {
      DebugLogger.warning(
        'usage-history-refresh-failed',
        scope: 'gateway/usage-history',
        data: {'errorType': error.runtimeType.toString()},
      );
    }
  }
}

/// The account's portal memories, for the Personalization manager. Adds
/// return false on a duplicate/secret refusal (the portal's 409), which
/// the UI surfaces instead of pretending the save worked.
final zainoPortalMemoriesProvider =
    AsyncNotifierProvider<
      ZainoPortalMemoriesController,
      List<ZainoPortalMemory>
    >(ZainoPortalMemoriesController.new);

final class ZainoPortalMemoriesController
    extends AsyncNotifier<List<ZainoPortalMemory>> {
  @override
  Future<List<ZainoPortalMemory>> build() async {
    final account = await ref.watch(zainoGatewayAccountProvider.future);
    if (account == null || account.apiKey.isEmpty) {
      return const <ZainoPortalMemory>[];
    }
    return ref
        .read(zainoGatewayClientProvider)
        .listPortalMemories(apiKey: account.apiKey);
  }

  Future<bool> add(String content) async {
    final account = ref.read(zainoGatewayAccountProvider).value;
    if (account == null || account.apiKey.isEmpty) return false;
    final created = await ref
        .read(zainoGatewayClientProvider)
        .addPortalMemory(apiKey: account.apiKey, content: content);
    if (created == null) return false;
    await _reload();
    return true;
  }

  Future<void> patch(String memoryId, {String? content, bool? pinned}) async {
    final account = ref.read(zainoGatewayAccountProvider).value;
    if (account == null || account.apiKey.isEmpty) return;
    await ref
        .read(zainoGatewayClientProvider)
        .patchPortalMemory(
          apiKey: account.apiKey,
          memoryId: memoryId,
          content: content,
          pinned: pinned,
        );
    await _reload();
  }

  Future<void> remove(String memoryId) async {
    final account = ref.read(zainoGatewayAccountProvider).value;
    if (account == null || account.apiKey.isEmpty) return;
    await ref
        .read(zainoGatewayClientProvider)
        .deletePortalMemory(apiKey: account.apiKey, memoryId: memoryId);
    await _reload();
  }

  Future<void> clearAll() async {
    final account = ref.read(zainoGatewayAccountProvider).value;
    if (account == null || account.apiKey.isEmpty) return;
    await ref
        .read(zainoGatewayClientProvider)
        .clearPortalMemories(apiKey: account.apiKey);
    await _reload();
  }

  Future<void> _reload() async {
    final account = ref.read(zainoGatewayAccountProvider).value;
    if (account == null || account.apiKey.isEmpty) return;
    try {
      state = AsyncValue.data(
        await ref
            .read(zainoGatewayClientProvider)
            .listPortalMemories(apiKey: account.apiKey),
      );
    } catch (_) {
      // Keep the last good list; the next refresh retries.
    }
    unawaited(ref.read(zainoPortalContextProvider.notifier).refresh());
  }
}
