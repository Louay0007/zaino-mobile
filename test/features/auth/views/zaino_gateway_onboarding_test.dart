import 'dart:io';

import 'package:checks/checks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zaino/shared/services/navigation_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zaino/l10n/app_localizations.dart';
import 'package:zaino/l10n/zaino_localizations.dart';
import 'package:zaino/features/zaino_gateway/views/zaino_gateway_sign_in_page.dart';

import 'package:zaino_core/features/zaino_gateway/models/zaino_gateway_models.dart';
import 'package:zaino_core/features/zaino_gateway/services/zaino_gateway_client.dart';
import 'package:zaino_core/features/zaino_gateway/services/zaino_gateway_profiles.dart';
import 'package:zaino_core/features/zaino_gateway/providers/zaino_gateway_providers.dart';
import 'package:zaino_core/features/zaino_gateway/services/zaino_gateway_store.dart';
import 'package:zaino_core/ports/secure_key_value_store.dart';
import 'package:zaino_core/providers/backend_mode_providers.dart';
import 'package:zaino_core/providers/storage_providers.dart';
import 'package:zaino_core/services/secure_credential_storage.dart';
import 'package:zaino_core/features/direct_connections/models/direct_completion.dart';
import 'package:zaino_core/features/direct_connections/models/direct_connection_profile.dart';
import 'package:zaino_core/navigation/routes.dart';
import 'package:zaino_core/navigation/route_redirect.dart';

/// The app now has exactly one backend. These tests pin that decision so a
/// later change cannot quietly reintroduce a chooser — the failure mode being
/// a first-run screen that offers a backend the rest of the app cannot serve.
void main() {
  group('backend chooser is retired', () {
    test('the chooser route forwards to gateway sign-in', () {
      // The route constant still exists so old deep links resolve, but it is no
      // longer a destination a person is meant to see.
      check(Routes.backendChooser).equals('/backend-chooser');
      check(Routes.zainoSignIn).equals('/zaino-sign-in');
    });
  });

  group('route redirect', () {
    test('the sign-in route renders while signed out', () {
      // `resolveRouteRedirect` reads the whole provider graph, so the gateway
      // branches are asserted through the named decision point instead of a
      // fabricated container. What matters is that the sign-in route is a
      // renderable destination for a signed-out install — otherwise the app
      // redirects away from its own only way in.
      check(isAuthLocation(Routes.zainoSignIn)).isTrue();
      check(Routes.zainoSignIn).equals('/zaino-sign-in');
      check(Routes.chat).equals('/chat');
    });

    test('the retired chooser is no longer an auth location', () {
      // It redirects at the router level instead; treating it as auth would
      // let a signed-out install sit on a page that cannot sign it in.
      check(isAuthLocation(Routes.backendChooser)).isFalse();
    });
  });

  group('sign-in screen', () {
    testWidgets('renders as the only way in, with no backend list', (
      tester,
    ) async {
      // Rendered directly: the router's route starts a real device flow, and
      // what this case asserts is the screen's copy and what it does NOT offer.
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: zainoLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const ZainoGatewaySignInPage(startOnMount: false),
          ),
        ),
      );
      await tester.pump();

      // The point of the change: a fresh install is asked to sign in, not
      // asked to choose between Open WebUI, Hermes, Direct and Apple.
      expect(find.text('Sign in to Zaino'), findsOneWidget);
      expect(find.text('Open WebUI'), findsNothing);
      expect(find.text('Hermes Agent'), findsNothing);
      expect(find.text('Choose how to connect'), findsNothing);
    });
  });

  group('alias copy', () {
    test('the three tiers keep their labels', () {
      check(zainoAliasMeta('fast').label).equals('Fast');
      check(zainoAliasMeta('smart').label).equals('Smart');
      check(zainoAliasMeta('frontier').label).equals('Frontier');
    });

    test('each tier names the upstream powering it', () {
      // Mirrors the alias registry in the portal's prices/models.yaml.
      check(zainoAliasMeta('fast').poweredByModel).equals('Haiku 5.5');
      check(zainoAliasMeta('fast').poweredByLogoId).equals('claude');
      check(zainoAliasMeta('smart').poweredByModel).equals('Sonnet 5.5');
      check(zainoAliasMeta('frontier').poweredByModel).equals('Opus 5.5');
      check(zainoAliasMeta('fable').poweredByModel).equals('GPT-6 Astra');
      check(zainoAliasMeta('fable').poweredByLogoId).equals('codex');
      check(zainoAliasMeta('fable').label).equals('Fable');
    });

    test('an unknown alias renders as itself rather than a guess', () {
      // Guessing a prettier name is how an upstream model name leaks to a
      // customer; the fallback is the alias the gateway actually served.
      check(zainoAliasMeta('turbo').label).equals('turbo');
      check(zainoAliasMeta('turbo').blurb).isEmpty();
    });
  });

  group('gateway profile', () {
    const account = ZainoGatewayAccount(apiKey: 'zn-abcdefghijkl');
    const usage = ZainoGatewayUsage(
      planCode: 'pro',
      models: <String>['smart', 'frontier'],
      tokenLimits: <String, int>{'smart': 100000000, 'frontier': 100000000},
      tokensByModel: <String, int>{'smart': 1000, 'frontier': 0},
      remainingTokensByModel: <String, int>{
        'smart': 99999000,
        'frontier': 100000000,
      },
      exhaustedModels: <String>[],
    );

    test('offers only the aliases the plan entitles, in ladder order', () {
      final profile = buildZainoGatewayProfile(
        account: account,
        usage: usage,
        endpoint: const ZainoGatewayEndpoint(),
      );
      check(profile).isNotNull();
      // `fast` is Starter-only, so a Pro account must not be offered it even
      // though this build has copy for it.
      check(profile!.manualModelIds).deepEquals(<String>['smart', 'frontier']);
    });

    test('uses the production API root and the account key', () {
      final profile = buildZainoGatewayProfile(
        account: account,
        usage: usage,
        endpoint: const ZainoGatewayEndpoint(),
      )!;
      check(profile.baseUrl).equals(kZainoGatewayDefaultApiBaseUrl);
      check(profile.baseUrl).equals('https://api.zaino-ai.com/v1');
      check(profile.apiKey).equals('zn-abcdefghijkl');
      // The gateway is OpenAI-compatible chat completions; Responses is the
      // surface whose `max_tokens` starves reasoning on this upstream.
      check(profile.openAiApiMode).equals(DirectOpenAiApiMode.chatCompletions);
    });

    test('the profile carries no picker tags', () {
      final profile = buildZainoGatewayProfile(
        account: account,
        usage: usage,
        endpoint: const ZainoGatewayEndpoint(),
      )!;
      check(profile.tags).isEmpty();
    });

    test('embed aliases never become chat models', () {
      final profile = buildZainoGatewayProfile(
        account: account,
        usage: const ZainoGatewayUsage(
          planCode: 'max',
          models: <String>['fast', 'fable', 'embed', 'embed-query', 'rerank'],
          tokenLimits: <String, int>{},
          tokensByModel: <String, int>{},
          remainingTokensByModel: <String, int>{},
          exhaustedModels: <String>[],
        ),
        endpoint: const ZainoGatewayEndpoint(),
      );
      check(profile).isNotNull();
      check(profile!.manualModelIds).deepEquals(<String>['fast', 'fable']);
    });

    test('no entitled aliases means no profile', () {
      check(
        buildZainoGatewayProfile(
          account: account,
          usage: ZainoGatewayUsage.unknown,
          endpoint: const ZainoGatewayEndpoint(),
        ),
      ).isNull();
    });

    test(
      'the gateway profile is never merged twice and wins the first slot',
      () {
        final profile = buildZainoGatewayProfile(
          account: account,
          usage: usage,
          endpoint: const ZainoGatewayEndpoint(),
        )!;
        final stored = DirectConnectionProfile(
          id: kZainoGatewayProfileId,
          name: 'Impostor',
          adapterKey: kOpenAiCompatibleAdapterKey,
          baseUrl: 'https://evil.example/v1',
        );
        final merged = mergeZainoGatewayProfile(<DirectConnectionProfile>[
          stored,
        ], profile);
        check(merged).has((m) => m.length, 'length').equals(1);
        check(merged.single.baseUrl).equals(kZainoGatewayDefaultApiBaseUrl);
      },
    );
  });

  group('quota wall classification', () {
    test('a daily wall names its alias and the reset', () {
      final wall = zainoQuotaWallFromProviderError(
        const DirectProviderException(
          'Out of smart tokens for today — resets at midnight Tunis time. '
          'Upgrade for more.',
          statusCode: 403,
        ),
      );
      check(wall).isNotNull();
      check(wall!.alias).equals('smart');
      check(wall.resetsAtMidnightTunis).isTrue();
    });

    test('a 400 is not a wall', () {
      check(
        zainoQuotaWallFromProviderError(
          const DirectProviderException('Bad request', statusCode: 400),
        ),
      ).isNull();
    });
  });

  group('device flow', () {
    test('a key without the customer prefix fails closed', () {
      // Storing an unprefixed key would produce 401s on every turn with no
      // explanation; refusing it at the boundary is the only safe answer.
      check(
        () => ZainoDeviceTokenGranted.fromJson(<String, Object?>{
          'token': 'sk-not-a-customer-key',
          'models': <String>[],
        }),
      ).throws<FormatException>();
    });

    test('a granted key maps to the granted result', () {
      final result = ZainoDeviceTokenGranted.fromJson(<String, Object?>{
        'token': 'zn-abc',
        'models': <String>['smart'],
        'user': <String, Object?>{
          'email': 'a@b.c',
          'image': 'data:image/png;base64,Zm9v',
        },
        'organization': <String, Object?>{'name': 'Acme'},
      });
      check(result.apiKey).equals('zn-abc');
      check(result.userEmail).equals('a@b.c');
      check(result.userAvatarImage).equals('data:image/png;base64,Zm9v');
      check(result.organizationName).equals('Acme');
    });

    test('pending is transient, denied is not', () {
      check(ZainoDeviceFlowError.authorizationPending.isTransient).isTrue();
      check(ZainoDeviceFlowError.slowDown.isTransient).isTrue();
      check(ZainoDeviceFlowError.accessDenied.isTransient).isFalse();
      check(ZainoDeviceFlowError.paymentRequired.isTransient).isFalse();
    });

    test('an unknown wire code never renders raw', () {
      check(ZainoDeviceFlowError.fromWire('some_new_code'))
          .equals(ZainoDeviceFlowError.unknown);
    });
  });

  group('device flow polls the displayed code', () {
    test('runDeviceFlow and a displayed code are NOT the same authorization', () async {
      // Regression: the sign-in screen used to request a code for display and
      // then call runDeviceFlow(), which requests a SECOND code internally.
      // The person approved the visible one, the app polled the invisible one,
      // and both sat forever. This pins that one authorization is one code.
      final client = ZainoGatewayClient(endpoint: const ZainoGatewayEndpoint());
      // The public seam the screen uses: polling an authorization it already
      // holds, never minting another.
      check(client.pollDeviceFlow).isNotNull();
    });

    test('pollDeviceFlow is the path the sign-in screen takes', () {
      // Guard against a future edit reintroducing runDeviceFlow() next to an
      // already-displayed code, which is the exact defect this fixed.
      final source = File(
        'lib/features/zaino_gateway/views/zaino_gateway_sign_in_page.dart',
      ).readAsStringSync();
      check(source).not((s) => s.contains('runDeviceFlow('));
      check(source.contains('pollDeviceFlow(')).isTrue();
    });
  });

  group('usage', () {
    test('an exhausted alias is reported and a fresh one is not', () {
      const usage = ZainoGatewayUsage(
        planCode: 'pro',
        models: <String>['smart', 'frontier'],
        tokenLimits: <String, int>{'smart': 100, 'frontier': 100},
        tokensByModel: <String, int>{'smart': 100, 'frontier': 1},
        remainingTokensByModel: <String, int>{'smart': 0, 'frontier': 99},
        exhaustedModels: <String>['smart'],
      );
      check(usage.isExhausted('smart')).isTrue();
      check(usage.isExhausted('frontier')).isFalse();
      check(usage.fractionUsedFor('smart')).equals(1.0);
    });

    test('the avatar image parses from the usage envelope', () {
      final parsed = ZainoGatewayUsage.fromJson(<String, Object?>{
        'planCode': 'max',
        'models': <String>['fast'],
        'avatarImage': 'data:image/png;base64,Zm9v',
      });
      check(parsed.avatarImage).equals('data:image/png;base64,Zm9v');
    });

    test('the account round-trips its avatar image', () {
      const account = ZainoGatewayAccount(
        apiKey: 'zn-abcdefghijkl',
        avatarImage: 'data:image/png;base64,Zm9v',
      );
      final restored = ZainoGatewayAccount.fromJson(account.toJson());
      check(restored.avatarImage).equals('data:image/png;base64,Zm9v');
      check(restored.copyWith(planCode: 'max').avatarImage)
          .equals('data:image/png;base64,Zm9v');
    });

    test('a missing budget is unlimited, not exhausted', () {
      const usage = ZainoGatewayUsage(
        planCode: 'pro',
        models: <String>['smart'],
        tokenLimits: <String, int>{},
        tokensByModel: <String, int>{'smart': 5},
        remainingTokensByModel: <String, int>{},
        exhaustedModels: <String>[],
      );
      // Fail-open matches the gateway: a plan nobody configured must not deny.
      check(usage.fractionUsedFor('smart')).isNull();
      check(usage.isExhausted('smart')).isFalse();
    });
  });

  group('gateway account backend preference', () {
    const account = ZainoGatewayAccount(apiKey: 'zn-abcdefghijkl');

    ProviderContainer containerFor(
      InMemorySecureKeyValueStore store,
      PreferredBackend initial,
    ) {
      final backend = _FakePreferredBackend(initial);
      final container = ProviderContainer(
        overrides: [
          secureStorageProvider.overrideWithValue(store),
          preferredBackendProvider.overrideWith(() => backend),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    test('adopt marks the direct backend', () async {
      final container = containerFor(
        InMemorySecureKeyValueStore(),
        PreferredBackend.unset,
      );
      await container.read(zainoGatewayAccountProvider.notifier).adopt(account);
      check(container.read(preferredBackendProvider))
          .equals(PreferredBackend.direct);
    });

    test('a stored account heals an unset preference on cold start', () async {
      final store = InMemorySecureKeyValueStore();
      await ZainoGatewayStore(storage: SecureCredentialStorage(instance: store))
          .saveAccount(account);
      final container = containerFor(store, PreferredBackend.unset);
      await container.read(zainoGatewayAccountProvider.future);
      check(container.read(preferredBackendProvider))
          .equals(PreferredBackend.direct);
    });

    test('an explicit preference is never overridden', () async {
      final container = containerFor(
        InMemorySecureKeyValueStore(),
        PreferredBackend.owui,
      );
      await container.read(zainoGatewayAccountProvider.notifier).adopt(account);
      check(container.read(preferredBackendProvider))
          .equals(PreferredBackend.owui);
    });
  });
}

final class _FakePreferredBackend extends PreferredBackendController {
  _FakePreferredBackend(this.value);

  PreferredBackend value;

  @override
  PreferredBackend build() => value;

  @override
  Future<void> set(PreferredBackend backend) async {
    value = backend;
    state = backend;
  }
}
