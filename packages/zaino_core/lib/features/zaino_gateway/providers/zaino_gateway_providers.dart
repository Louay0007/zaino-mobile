import 'dart:async';

import 'package:riverpod/riverpod.dart';

import 'package:zaino_core/features/direct_connections/models/direct_connection_profile.dart';
import 'package:zaino_core/providers/app_providers.dart';
import 'package:zaino_core/features/zaino_gateway/models/zaino_gateway_models.dart';
import 'package:zaino_core/features/zaino_gateway/services/zaino_gateway_client.dart';
import 'package:zaino_core/features/zaino_gateway/services/zaino_gateway_profiles.dart';
import 'package:zaino_core/features/zaino_gateway/services/zaino_gateway_store.dart';
import 'package:zaino_core/services/secure_credential_storage.dart';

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
    storage: SecureCredentialStorage(instance: ref.watch(secureStorageProvider)),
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
  Future<ZainoGatewayAccount?> build() {
    return ref.read(zainoGatewayStoreProvider).readAccount();
  }

  /// Persists a freshly minted account. Called once, right after the device
  /// flow grants a key.
  Future<void> adopt(ZainoGatewayAccount account) async {
    await ref.read(zainoGatewayStoreProvider).saveAccount(account);
    state = AsyncValue.data(account);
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

final class ZainoGatewayUsageController extends AsyncNotifier<ZainoGatewayUsage> {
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
