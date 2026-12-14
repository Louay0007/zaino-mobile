import 'package:checks/checks.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';

import 'package:zaino_core/auth/auth_state_manager.dart';
import 'package:zaino_core/features/auth/providers/unified_auth_providers.dart';
import 'package:zaino_core/features/direct_connections/models/direct_connection_profile.dart';
import 'package:zaino_core/features/direct_connections/providers/direct_connection_providers.dart';
import 'package:zaino_core/features/hermes/models/hermes_config.dart';
import 'package:zaino_core/features/hermes/providers/hermes_providers.dart';
import 'package:zaino_core/features/zaino_gateway/models/zaino_gateway_models.dart';
import 'package:zaino_core/features/zaino_gateway/providers/zaino_gateway_providers.dart';
import 'package:zaino_core/models/server_config.dart';
import 'package:zaino_core/navigation/route_redirect.dart';
import 'package:zaino_core/navigation/routes.dart';
import 'package:zaino_core/providers/app_providers.dart';
import 'package:zaino_core/providers/backend_mode_providers.dart';
import 'package:zaino_core/providers/chat_entry_readiness_providers.dart';

/// The signed-in gateway restriction in resolveRouteRedirect: with a real
/// gateway session (no debug override), only the Zaino surface renders;
/// every retained-platform destination redirects to chat.
void main() {
  const account = ZainoGatewayAccount(
    apiKey: 'zn-abcdefghijkl',
    email: 'max@zaino-ai.com',
  );

  ProviderRead fakeRead({required bool signedIn}) {
    return <T>(ProviderListenable<T> provider) {
      if (provider == reviewerModeProvider) return false as T;
      if (provider == activeServerProvider) {
        return const AsyncData<ServerConfig?>(null) as T;
      }
      if (provider == authNavigationStateProvider) {
        return AuthNavigationState.needsLogin as T;
      }
      if (provider == preferredBackendProvider) {
        return PreferredBackend.direct as T;
      }
      if (provider == hermesConfigProvider) {
        return const HermesConfig() as T;
      }
      if (provider == hermesSecretsLoadingProvider) return false as T;
      if (provider == effectiveDirectConnectionProfilesProvider) {
        return const AsyncData(<DirectConnectionProfile>[]) as T;
      }
      if (provider == accountlessPrimaryBackendUsableProvider) {
        return false as T;
      }
      if (provider == authStateManagerProvider) {
        return AsyncError<AuthState>(StateError('unused'), StackTrace.empty)
            as T;
      }
      if (provider == zainoGatewayAccountProvider) {
        return AsyncData(signedIn ? account : null) as T;
      }
      if (provider == zainoGatewaySignedInProvider) return signedIn as T;
      throw StateError('unhandled provider in fake read: $provider');
    };
  }

  group('signed-in gateway install', () {
    final read = fakeRead(signedIn: true);

    test('renders the Zaino surface', () {
      for (final location in <String>[
        Routes.chat,
        Routes.profile,
        Routes.personalization,
        Routes.audioSettings,
        Routes.voiceProviderSettings,
        Routes.appearanceSettings,
        Routes.chatSettings,
        Routes.dataConnectionSettings,
        Routes.notificationSettings,
        Routes.about,
        Routes.zainoScheduledTasks,
        Routes.notes,
        '/notes/n1',
        Routes.folderPath('f1'),
      ]) {
        check(resolveRouteRedirect(location, read)).isNull();
      }
    });

    test('redirects retained-platform destinations to chat', () {
      for (final location in <String>[
        Routes.splash,
        Routes.directConnections,
        Routes.directConnectionEditorPath('p1'),
        Routes.hermesSettings,
        Routes.hermesJobs,
        Routes.workspace,
        Routes.scheduledTasks,
        Routes.calendar,
        Routes.accounts,
        Routes.serverConnection,
        Routes.authentication,
        '/channel/abc',
        '/terminal',
      ]) {
        final redirect = resolveRouteRedirect(location, read);
        if (redirect != Routes.chat) {
          fail('expected chat redirect for $location, got $redirect');
        }
      }
    });
  });

  group('signed-out install', () {
    final read = fakeRead(signedIn: false);

    test('everything lands on gateway sign-in', () {
      check(resolveRouteRedirect(Routes.chat, read)).equals(Routes.zainoSignIn);
      check(resolveRouteRedirect(Routes.profile, read))
          .equals(Routes.zainoSignIn);
      check(resolveRouteRedirect(Routes.zainoSignIn, read)).isNull();
    });
  });
}
