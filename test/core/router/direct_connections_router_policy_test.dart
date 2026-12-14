import 'package:checks/checks.dart';
import 'package:zaino/core/router/app_router.dart';
import 'package:zaino/core/services/native_sheet_bridge.dart';
import 'package:zaino/core/utils/native_sheet_utils.dart';
import 'package:zaino/l10n/app_localizations.dart';
import 'package:zaino/shared/services/navigation_service.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('direct-primary route policy', () {
    test('allows chat and app-local settings without Open WebUI', () {
      for (final location in <String>[
        Routes.chat,
        Routes.profile,
        Routes.audioSettings,
        Routes.appearanceSettings,
        Routes.chatSettings,
        Routes.dataConnectionSettings,
        Routes.personalization,
        Routes.directConnections,
        Routes.directConnectionEditorPath('profile_1'),
        Routes.hermesSettings,
        Routes.hermesJobs,
        Routes.about,
      ]) {
        check(isDirectOnlyAppLocation(location)).isTrue();
      }
    });

    test('does not expose Open WebUI-only surfaces', () {
      for (final location in <String>[
        Routes.accountSettings,
        Routes.notificationSettings,
        Routes.notes,
        Routes.channel,
      ]) {
        check(isDirectOnlyAppLocation(location)).isFalse();
      }
    });

    test('recognizes list and editor paths as direct connection routes', () {
      check(isDirectConnectionsLocation(Routes.directConnections)).isTrue();
      check(
        isDirectConnectionsLocation(
          Routes.directConnectionEditorPath('profile with spaces'),
        ),
      ).isTrue();
      check(isDirectConnectionsLocation(Routes.profile)).isFalse();
    });

    test('editor path percent-encodes profile ids', () {
      check(Routes.directConnectionEditorPath('local profile'))
          .equals('/profile/direct-connections/local%20profile');
    });

    test('native-sheet entry dismisses without a second page transition', () {
      // The Accounts page is gateway-only now: the retained Open WebUI,
      // Hermes and Direct cards were removed with the connection chooser,
      // so there is no Direct row to find there. What still matters is the
      // navigation request the row would carry — it must open the page
      // without a second transition, because the sheet is already sliding
      // away underneath it.
      final request = directConnectionsNativeSheetNavigationRequest;

      check(request.routeName).equals(RouteNames.directConnections);
      check(usesNoTransitionForNativeSheet(request.extra)).isTrue();
    });

    test('the Accounts page lists only the Zaino connection', () {
      // The one row this build offers. Asserting the absence of the
      // retired cards is the point: a second backend here would promise
      // what routing refuses.
      final items = [
        for (final section in buildNativeAccountsDetail(
          lookupAppLocalizations(const Locale('en')),
          gatewayEmail: 'someone@example.com',
        ).sections)
          ...section.items,
      ];

      check(items).length.equals(1);
      check(items.single.id).equals('accounts-zaino');
      check(items.single.subtitle).equals('someone@example.com');
    });
  });
}
