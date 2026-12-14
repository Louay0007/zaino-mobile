import 'package:checks/checks.dart';
import 'package:zaino/core/services/native_sheet_bridge.dart';
import 'package:zaino/core/utils/native_sheet_utils.dart';
import 'package:zaino/features/navigation/widgets/sidebar_user_pill.dart'
    show nativeProfileSheetFieldsDiffer;
import 'package:zaino/l10n/app_localizations.dart';
import 'package:zaino_core/auth/openwebui_account_summaries.dart';
import 'package:zaino_core/features/direct_connections/models/direct_connection_profile.dart';
import 'package:zaino_core/features/hermes/models/hermes_config.dart';
import 'package:zaino_core/features/hermes/models/hermes_connection_profile.dart';
import 'package:zaino_core/models/account_metadata.dart';
import 'package:zaino_core/models/openwebui_registry.dart';
import 'package:zaino_core/providers/app_providers.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';

final _l10n = lookupAppLocalizations(const Locale('en'));

const _account = NativeProfileRootAccount(
  displayName: 'Ada',
  email: 'ada@example.com',
);

const _card = (title: 'Ada', subtitle: 'Home Lab +1');

const _everything = NativeProfileRootVisibility(
  showCalendar: true,
  canManageWorkspace: true,
  showScheduledTasks: true,
  showPersonalConnections: true,
  showChatDataControls: true,
);

final _home = OpenWebUiServer(
  id: 'home',
  name: 'Home Lab',
  endpoints: [OpenWebUiEndpoint(id: 'home-lan', url: 'http://10.0.0.2:3000')],
);

final _work = OpenWebUiServer(
  id: 'work',
  name: 'Work',
  endpoints: [OpenWebUiEndpoint(id: 'work-1', url: 'https://chat.work')],
);

OpenWebUiAccountEntry _entry(
  String id,
  OpenWebUiServer server, {
  required String name,
  String? email,
  String? profileImage,
  bool isActive = false,
  bool hasSession = true,
}) => OpenWebUiAccountEntry(
  account: OpenWebUiAccount(id: id, serverId: server.id),
  server: server,
  summary: OpenWebUiAccountSummary(
    name: name,
    email: email,
    profileImage: profileImage,
  ),
  isActive: isActive,
  hasSession: hasSession,
);

const _homeAgent = HermesConnectionProfile(
  id: 'hermes-home',
  name: 'Home agent',
  documentTrustPrincipalId: 'p-home',
  baseUrl: 'http://10.0.0.5:8642',
);

const _laptop = HermesConnectionProfile(
  id: 'hermes-laptop',
  name: 'Laptop',
  documentTrustPrincipalId: 'p-laptop',
  baseUrl: 'http://10.0.0.6:9119',
  mode: HermesBackendMode.desktopGateway,
);

List<List<String>> _ids(List<NativeSheetSectionConfig> sections) => [
  for (final section in sections) [for (final item in section.items) item.id],
];

NativeSheetItemConfig _item(
  List<NativeSheetSectionConfig> sections,
  String id,
) => sections
    .expand((section) => section.items)
    .singleWhere((item) => item.id == id);

List<NativeSheetSectionConfig> _root({
  NativeProfileRootAccount? account = _account,
  NativeProfileRootVisibility visibility = const NativeProfileRootVisibility(),
  int? otherAccountCount = 0,
}) => buildNativeProfileRootSections(
  _l10n,
  account: account,
  visibility: visibility,
  card: _card,
  otherAccountCount: otherAccountCount,
);

void main() {
  group('native Settings root', () {
    test('groups rows in the Flutter Settings order', () {
      final sections = _root(visibility: _everything);

      expect(_ids(sections), [
        [nativeAccountsDetailId],
        [
          NativeSheetRoutes.profile,
          NativeSheetRoutes.notificationSettings,
          NativeSheetRoutes.aiMemory,
          NativeSheetRoutes.dataConnection,
        ],
        [
          NativeSheetRoutes.appearance,
          NativeSheetRoutes.chats,
          NativeSheetRoutes.voice,
        ],
        [NativeSheetRoutes.calendar, NativeSheetRoutes.workspace],
        [
          NativeSheetRoutes.scheduledTasks,
          NativeSheetRoutes.personalConnections,
          NativeSheetRoutes.chatDataControls,
        ],
        [NativeSheetRoutes.helpAbout],
        [nativeSignOutActionId],
        ['github-support'],
      ]);
      expect(sections[1].title, _l10n.accountSettingsTitle);
      final advanced = sections[4];
      expect(advanced.title, _l10n.advancedFeatures);
      expect(advanced.footer, _l10n.profileAdvancedFooter);
      expect(sections.last.title, _l10n.supportZaino);
    });

    test(
      'the account card leads to Accounts, with no Add account under it',
      () {
        final sections = _root();

        final card = _item(sections, nativeAccountsDetailId);
        expect(card.title, 'Ada');
        expect(card.subtitle, 'Home Lab +1');
        expect(card.usesProfileAvatar, isTrue);
        // Pushed inside the sheet, not a page behind it.
        expect(card.dismissOnSelect, isFalse);
        // This build signs in to the Zaino Gateway only: no second backend
        // is offered anywhere on the root.
        final allIds = _ids(sections).expand((ids) => ids).toList();
        expect(allIds, isNot(contains(nativeAccountAddActionId)));
      },
    );

    test('the accounts page is the one Zaino connection when signed in', () {
      final detail = buildNativeAccountsDetail(
        _l10n,
        gatewayEmail: 'max@zaino-ai.com',
        gatewayModelLabels: const ['Fast', 'Smart', 'Frontier', 'Fable'],
      );

      expect(detail.trailingActionId, isNull);
      expect(detail.sections, hasLength(1));
      final item = detail.sections.single.items.single;
      expect(item.title, 'Zaino AI');
      expect(item.subtitle, contains('max@zaino-ai.com'));
      expect(item.subtitle, contains('Fable'));
      expect(item.checked, isTrue);
      // No iconAsset fallback: the sheet template-renders asset icons,
      // which turns the full-color app icon into a solid square. The
      // rasterized Zaino mark (avatarBytes) is the only picture.
      expect(item.iconAsset, isNull);
    });

    test('Advanced rows use their own symbols and close the sheet', () {
      final sections = _root(visibility: _everything);

      final expected = {
        NativeSheetRoutes.scheduledTasks: 'clock.arrow.circlepath',
        NativeSheetRoutes.personalConnections: 'server.rack',
        NativeSheetRoutes.chatDataControls: 'externaldrive',
      };
      for (final MapEntry(:key, :value) in expected.entries) {
        final item = _item(sections, key);
        expect(item.sfSymbol, value, reason: key);
        expect(item.dismissOnSelect, isTrue, reason: key);
        expect(item.actionId, key, reason: key);
      }
    });

    test('the Advanced and places groups go with their last row', () {
      final sections = _root();

      expect(
        sections.map((section) => section.title),
        isNot(contains(_l10n.advancedFeatures)),
      );
      final ids = _ids(sections).expand((ids) => ids).toList();
      expect(ids, isNot(contains(NativeSheetRoutes.calendar)));
      expect(ids, isNot(contains(NativeSheetRoutes.workspace)));
      expect(ids, isNot(contains(NativeSheetRoutes.scheduledTasks)));
      // Only the account's and support titles remain as section headings.
      expect(
        sections.where((section) => section.title != null).map((s) => s.title),
        [_l10n.accountSettingsTitle, _l10n.supportZaino],
      );
    });

    test('with several accounts, Sign out leaves only the active one', () {
      final sections = _root(otherAccountCount: 1);

      final signOut = _ids(sections)
          .firstWhere((ids) => ids.contains(nativeAccountSignOutActionId));
      expect(signOut, [nativeAccountSignOutActionId]);
      expect(
        _item(sections, nativeAccountSignOutActionId).title,
        _l10n.signOut,
      );
    });

    // The sheet reads the saved accounts as it opens. When that read failed
    // or ran late, the row said "Sign out" while it signed out of every
    // account.
    test('with the other accounts unknown, signing out says it signs out '
        'of all of them', () {
      final sections = _root(otherAccountCount: null);

      check(_item(sections, nativeSignOutActionId).title)
          .equals(_l10n.accountsSignOutAll);
      final ids = _ids(sections).expand((ids) => ids);
      check(ids.contains(nativeAccountSignOutActionId)).isFalse();
    });

    test('with one account, signing out is what it always was', () {
      final sections = _root();

      final ids = _ids(sections).expand((ids) => ids).toList();
      expect(ids, isNot(contains(nativeAccountSignOutActionId)));
      expect(_item(sections, nativeSignOutActionId).title, _l10n.signOut);
    });

    // Next to a usable Hermes or Direct backend Settings stays open with no
    // Open WebUI account; the card still leads to all of them.
    test('without an Open WebUI account, its rows go and the card stays', () {
      final sections = _root(account: null);

      final ids = _ids(sections).expand((ids) => ids).toList();
      for (final id in [
        NativeSheetRoutes.profile,
        NativeSheetRoutes.notificationSettings,
        NativeSheetRoutes.aiMemory,
        NativeSheetRoutes.dataConnection,
        nativeSignOutActionId,
        // Accounts lists the connections now.
        NativeSheetRoutes.directConnections,
        NativeSheetRoutes.hermes,
        nativeConnectOpenWebUiActionId,
      ]) {
        expect(ids, isNot(contains(id)), reason: id);
      }
      expect(_ids(sections).first, [nativeAccountsDetailId]);
    });
  });

  group('native Accounts page', () {
    NativeSheetDetailConfig accountsPage({
      String? email = 'max@zaino-ai.com',
      List<String> models = const ['Fast', 'Smart', 'Frontier', 'Fable'],
    }) => buildNativeAccountsDetail(
      _l10n,
      gatewayEmail: email,
      gatewayModelLabels: models,
    );

    test('is the one Zaino connection, checked, with nothing to add', () {
      final page = accountsPage();

      expect(page.id, nativeAccountsDetailId);
      expect(page.title, _l10n.accountsTitle);
      expect(page.trailingActionId, isNull);
      expect(page.sections, hasLength(1));
      final item = page.sections.single.items.single;
      expect(item.id, 'accounts-zaino');
      expect(item.title, 'Zaino AI');
      expect(
        item.subtitle,
        'max@zaino-ai.com · Fast · Smart · Frontier · Fable',
      );
      expect(item.checked, isTrue);
      expect(item.kind, NativeSheetItemKind.info);
      expect(item.iconAsset, isNull);
    });

    test('without an email the subtitle is just the models', () {
      final page = accountsPage(email: null);

      expect(
        page.sections.single.items.single.subtitle,
        'Fast · Smart · Frontier · Fable',
      );
    });
  });

  test('About has version, company, licenses, support rows', () {
    final items = buildNativeAboutItems(_l10n);

    expect(items.map((item) => item.id), [
      'app-version',
      'company-name',
      NativeSheetRoutes.openSourceLicenses,
      'support-email',
    ]);
    final version = items.first;
    expect(version.subtitle, '1.0.0 (beta)');
    expect(version.dismissOnSelect, isFalse);
    final company = items[1];
    expect(company.title, 'Company name');
    expect(company.subtitle, 'Zaino AI Company');
    expect(company.dismissOnSelect, isFalse);
    final licenses = items[2];
    expect(licenses.dismissOnSelect, isTrue);
    expect(licenses.showsDisclosure, isTrue);
    final support = items.last;
    expect(support.subtitle, 'support@zaino-ai.com');
    expect(support.url, 'mailto:support@zaino-ai.com');
  });

  group('Webhook destinations row', () {
    test('counts the destinations', () {
      String? subtitle(int? count) =>
          buildNativeNotificationTargetsItem(_l10n, count: count).subtitle;

      expect(subtitle(0), 'None');
      expect(subtitle(1), '1 destination');
      expect(subtitle(3), '3 destinations');
      expect(subtitle(null), isNull);
    });

    test('explains destinations in its group footer', () {
      final section = buildNativeNotificationTargetsSection(_l10n, count: 2);

      expect(section.footer, _l10n.notificationTargetsDescription);
      final item = section.items.single;
      expect(item.sfSymbol, 'bell.and.waves.left.and.right');
      expect(item.dismissOnSelect, isTrue);
      expect(item.actionId, nativeNotificationTargetsActionId);
    });
  });

  test('profile page rows show the About text, or Not set', () {
    AccountMetadata profile(String? bio) => AccountMetadata(
      id: 'user-1',
      email: 'ada@example.com',
      name: 'Ada',
      role: 'user',
      isActive: true,
      bio: bio,
    );
    NativeSheetItemConfig row(AccountMetadata? profile, String id) => _item(
      buildNativeProfileDetailSections(
        _l10n,
        displayName: 'Ada',
        accountProfile: profile,
      ),
      id,
    );

    expect(row(profile(' Hello '), 'profile-name').subtitle, 'Ada · Hello');
    expect(row(profile(' Hello '), 'profile-about').subtitle, 'Hello');
    expect(row(profile(''), 'profile-name').subtitle, 'Ada');
    expect(row(null, 'profile-about').subtitle, _l10n.notSet);
  });

  test('a refreshed profile reaches the sheet only when an edited field '
      'changed', () {
    const shown = AccountMetadata(
      id: 'user-1',
      email: 'ada@example.com',
      name: 'Ada',
      role: 'user',
      isActive: true,
      bio: 'Hello',
      gender: 'female',
      dateOfBirth: '1990-01-01',
      profileImageUrl: '/avatar.png',
    );
    AccountMetadata copy({
      String? bio = 'Hello',
      String? gender = 'female',
      String? dateOfBirth = '1990-01-01',
      String? profileImageUrl = '/avatar.png',
      String timezone = 'UTC',
    }) => AccountMetadata(
      id: 'user-1',
      email: 'ada@example.com',
      name: 'Ada',
      role: 'user',
      isActive: true,
      bio: bio,
      gender: gender,
      dateOfBirth: dateOfBirth,
      profileImageUrl: profileImageUrl,
      timezone: timezone,
    );

    expect(nativeProfileSheetFieldsDiffer(shown, copy()), isFalse);
    expect(
      nativeProfileSheetFieldsDiffer(shown, copy(timezone: 'CET')),
      isFalse,
    );
    expect(nativeProfileSheetFieldsDiffer(shown, copy(bio: 'New')), isTrue);
    expect(nativeProfileSheetFieldsDiffer(shown, copy(gender: null)), isTrue);
    expect(
      nativeProfileSheetFieldsDiffer(shown, copy(dateOfBirth: '1991-01-01')),
      isTrue,
    );
    expect(
      nativeProfileSheetFieldsDiffer(shown, copy(profileImageUrl: '/new.png')),
      isTrue,
    );
  });
}
