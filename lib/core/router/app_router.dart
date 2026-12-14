import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod/riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../shared/services/navigation_service.dart';

import 'package:zaino_core/services/performance_profiler.dart';
import 'package:zaino_core/utils/debug_logger.dart';

import '../../features/zaino_gateway/views/zaino_gateway_sign_in_page.dart';
import '../../features/chat/views/chat_page.dart';
import '../../features/navigation/views/folder_page.dart';
import '../../features/navigation/widgets/drawer_shell_page.dart';
import '../../features/navigation/views/splash_launcher_page.dart';
import '../../features/notes/views/notes_list_page.dart';
import '../../shared/widgets/adaptive_route_shell.dart';
import '../../shared/widgets/platform_ui/platform_ui.dart';
import '../../features/notes/views/note_editor_page.dart';
import '../../features/profile/views/about_page.dart';
import '../../features/profile/views/app_customization_page.dart';
import '../../features/profile/views/audio_settings_page.dart';
import '../../features/profile/views/voice_provider_settings_page.dart';
import '../../features/profile/views/personalization_page.dart';
import '../../features/profile/views/profile_page.dart';
import '../../features/notifications/views/notification_settings_page.dart';
import '../../features/workspace/workspace_navigation.dart';

import '../../features/zaino_gateway/views/zaino_scheduled_page.dart';

import '../../l10n/app_localizations.dart';

import 'package:zaino_core/navigation/route_redirect.dart';

// The redirect policy lives in zaino_core, where it is tested without
// Flutter. Re-exported for the router policy tests.
export 'package:zaino_core/navigation/route_redirect.dart'
    show
        incompleteHermesDestination,
        isDirectConnectionsLocation,
        isDirectOnlyAppLocation,
        isHermesOnlyAppLocation;

class RouterNotifier extends ChangeNotifier {
  RouterNotifier(this.ref) {
    _subscriptions = [
      for (final dependency in routeRedirectDependencies)
        ref.listen<Object?>(dependency, _onStateChanged),
    ];
  }

  final Ref ref;
  late final List<ProviderSubscription<dynamic>> _subscriptions;

  void _onStateChanged(dynamic previous, dynamic next) {
    // Debounce router refreshes to avoid thrashing on rapid state changes
    _scheduleRefresh();
  }

  Timer? _refreshDebounce;
  void _scheduleRefresh() {
    _refreshDebounce?.cancel();
    _refreshDebounce = Timer(const Duration(milliseconds: 50), () {
      notifyListeners();
    });
  }

  String? redirect(BuildContext context, GoRouterState state) {
    final location = state.uri.path.isEmpty ? Routes.splash : state.uri.path;
    return resolveRouteRedirect(location, ref.read);
  }

  @override
  void dispose() {
    _refreshDebounce?.cancel();
    for (final sub in _subscriptions) {
      sub.close();
    }
    super.dispose();
  }
}

final routerNotifierProvider = Provider<RouterNotifier>((ref) {
  final notifier = RouterNotifier(ref);
  ref.onDispose(notifier.dispose);
  return notifier;
});

final goRouterProvider = Provider<GoRouter>((ref) {
  final notifier = ref.watch(routerNotifierProvider);

  final appRoutes = <RouteBase>[
    GoRoute(
      path: Routes.splash,
      name: RouteNames.splash,
      pageBuilder: (context, state) => _buildNoTransitionPage(
        state: state,
        child: const SplashLauncherPage(),
      ),
    ),
    // ShellRoute keeps the drawer/sidebar mounted across page navigations
    // so it doesn't reload on tablets when switching between chat, channels,
    // and notes.
    ShellRoute(
      builder: (context, state, child) => DrawerShellPage(child: child),
      routes: [
        GoRoute(
          path: Routes.chat,
          name: RouteNames.chat,
          pageBuilder: (context, state) =>
              _buildNoTransitionPage(state: state, child: const ChatPage()),
        ),
        GoRoute(
          path: Routes.folder,
          name: RouteNames.folder,
          pageBuilder: (context, state) {
            final folderId = state.pathParameters['id']!;
            return _buildNoTransitionPage(
              state: state,
              child: FolderPage(key: ValueKey(folderId), folderId: folderId),
            );
          },
        ),
        GoRoute(
          path: Routes.noteEditor,
          name: RouteNames.noteEditor,
          pageBuilder: (context, state) {
            final noteId = state.pathParameters['id'];
            if (noteId == null || noteId.isEmpty) {
              return _buildNoTransitionPage(
                state: state,
                child: const NotesListPage(),
              );
            }
            return _buildNoTransitionPage(
              state: state,
              child: NoteEditorPage(key: ValueKey(noteId), noteId: noteId),
            );
          },
        ),
      ],
    ),
    // The backend chooser is gone: there is one backend. This route survives
    // only so a stale deep link or a saved location cannot 404; it forwards to
    // the gateway sign-in, which is the app's real entry point.
    GoRoute(
      path: Routes.zainoSignIn,
      name: RouteNames.zainoSignIn,
      pageBuilder: (context, state) => _buildPlatformPage(
        state: state,
        child: const ZainoGatewaySignInPage(),
      ),
    ),
    GoRoute(
      path: Routes.profile,
      name: RouteNames.profile,
      pageBuilder: (context, state) =>
          _buildPlatformPage(state: state, child: const ProfilePage()),
    ),
    GoRoute(
      path: Routes.personalization,
      name: RouteNames.personalization,
      pageBuilder: (context, state) =>
          _buildPlatformPage(state: state, child: const PersonalizationPage()),
    ),
    GoRoute(
      path: Routes.audioSettings,
      name: RouteNames.audioSettings,
      pageBuilder: (context, state) =>
          _buildPlatformPage(state: state, child: const AudioSettingsPage()),
    ),
    GoRoute(
      path: Routes.voiceProviderSettings,
      name: RouteNames.voiceProviderSettings,
      pageBuilder: (context, state) => _buildPlatformPage(
        state: state,
        child: const VoiceProviderSettingsPage(),
      ),
    ),
    GoRoute(
      path: Routes.appearanceSettings,
      name: RouteNames.appearanceSettings,
      pageBuilder: (context, state) => _buildPlatformPage(
        state: state,
        child: const AppCustomizationPage(
          section: AppCustomizationSection.appearance,
        ),
      ),
    ),
    GoRoute(
      path: Routes.chatSettings,
      name: RouteNames.chatSettings,
      pageBuilder: (context, state) => _buildPlatformPage(
        state: state,
        child: const AppCustomizationPage(
          section: AppCustomizationSection.chat,
        ),
      ),
    ),
    GoRoute(
      path: Routes.dataConnectionSettings,
      name: RouteNames.dataConnectionSettings,
      pageBuilder: (context, state) => _buildPlatformPage(
        state: state,
        child: const AppCustomizationPage(
          section: AppCustomizationSection.dataConnection,
        ),
      ),
    ),
    GoRoute(
      path: Routes.notificationSettings,
      name: RouteNames.notificationSettings,
      pageBuilder: (context, state) => _buildPlatformPage(
        state: state,
        child: const NotificationSettingsPage(),
      ),
    ),
    GoRoute(
      path: Routes.zainoScheduledTasks,
      name: RouteNames.zainoScheduledTasks,
      pageBuilder: (context, state) =>
          _buildPlatformPage(state: state, child: const ZainoScheduledPage()),
    ),
    // `new` is declared before `:id` so it is never read as a task id.
    GoRoute(
      path: Routes.about,
      name: RouteNames.about,
      pageBuilder: (context, state) =>
          _buildPlatformPage(state: state, child: const AboutPage()),
    ),
    GoRoute(
      path: Routes.notes,
      name: RouteNames.notes,
      pageBuilder: (context, state) =>
          _buildNoTransitionPage(state: state, child: const NotesListPage()),
    ),
  ];

  final router = GoRouter(
    navigatorKey: NavigationService.navigatorKey,
    initialLocation: Routes.splash,
    refreshListenable: notifier,
    redirect: notifier.redirect,
    routes: appRoutes,
    observers: [
      NavigationLoggingObserver(),
      if (PlatformUiCapabilities.usesNativeIOS26) CNTabBarRouteObserver(),
    ],
    errorBuilder: (context, state) {
      final l10n = AppLocalizations.of(context);
      final message =
          l10n?.routeNotFound(state.uri.path) ??
          'Route not found: ${state.uri.path}';
      return AdaptiveRouteShell(
        body: Center(child: Text(message, textAlign: TextAlign.center)),
      );
    },
  );

  NavigationService.attachRouter(router);
  return router;
});

class NavigationLoggingObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    final current = route.settings.name ?? route.settings.toString();
    final previous = previousRoute?.settings.name ?? previousRoute?.settings;
    DebugLogger.navigation('Pushed: $current (from ${previous ?? 'root'})');
    PerformanceProfiler.instance.instant(
      'route_push',
      scope: 'navigation',
      data: {'route': current, 'previous': previous?.toString() ?? 'root'},
    );
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    final current = route.settings.name ?? route.settings.toString();
    final previous = previousRoute?.settings.name ?? previousRoute?.settings;
    DebugLogger.navigation('Popped: $current');
    PerformanceProfiler.instance.instant(
      'route_pop',
      scope: 'navigation',
      data: {'route': current, 'revealed': previous?.toString() ?? 'root'},
    );
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    final current = newRoute?.settings.name ?? newRoute?.settings.toString();
    final previous = oldRoute?.settings.name ?? oldRoute?.settings.toString();
    PerformanceProfiler.instance.instant(
      'route_replace',
      scope: 'navigation',
      data: {'route': current ?? 'unknown', 'previous': previous ?? 'unknown'},
    );
  }
}

Page<void> _buildNoTransitionPage({
  required GoRouterState state,
  required Widget child,
}) {
  return NoTransitionPage<void>(
    key: state.pageKey,
    name: state.name,
    child: child,
  );
}

Page<void> _buildPlatformPage({
  required GoRouterState state,
  required Widget child,
  bool? noTransition,
}) {
  if (noTransition ?? usesNoTransitionForNativeSheet(state.extra)) {
    return _buildNoTransitionPage(state: state, child: child);
  }

  switch (defaultTargetPlatform) {
    case TargetPlatform.iOS:
    case TargetPlatform.macOS:
      return CupertinoPage<void>(
        key: state.pageKey,
        name: state.name,
        child: child,
      );
    default:
      return MaterialPage<void>(
        key: state.pageKey,
        name: state.name,
        child: child,
      );
  }
}

@visibleForTesting
bool usesNoTransitionForNativeSheet(Object? extra) =>
    extra is NativeSheetNavigationOrigin;

/// Only a Workspace collection is entered from native Settings. Resource
/// pages are pushed over it in Flutter and keep the native-sheet origin for
/// their back target, but need a real transition so the edge swipe pops them.
@visibleForTesting
bool usesNoTransitionForWorkspaceRoute(
  WorkspaceRouteMode mode,
  Object? extra,
) =>
    mode == WorkspaceRouteMode.collection &&
    usesNoTransitionForNativeSheet(extra);
