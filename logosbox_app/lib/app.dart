import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'services/live_engine.dart';

import 'services/app_state.dart';
import 'services/tab_scroll_to_top.dart';
import 'theme/logos_theme.dart';
import 'theme/logos_tokens.dart';
import 'widgets/cover_now_playing.dart';
import 'widgets/mini_player_dock.dart';
import 'widgets/whats_new_dialog.dart';
import 'widgets/app_guide_screen.dart';
import 'dart:async';

import 'data/models.dart';
import 'screens/church_guide_screen.dart';
import 'screens/home_screen.dart';
import 'screens/library_screen.dart';
import 'screens/live_alarm.dart';
import 'screens/live_screen.dart';
import 'screens/more_screen.dart';
import 'screens/notebook_lm_screen.dart';
import 'screens/playback_launcher.dart';
import 'screens/player_screen.dart';

class LogosBoxApp extends StatelessWidget {
  const LogosBoxApp({
    super.key,
    required this.appState,
  });

  final AppState appState;

  // 5.26.190: build light/dark ThemeData once instead of on every AppState tick.
  static final ThemeData _lightTheme = LogosTheme.build(Brightness.light);
  static final ThemeData _darkTheme = LogosTheme.build(Brightness.dark);

  @override
  Widget build(BuildContext context) {
    return AppStateScope(
      state: appState,
      child: ValueListenableBuilder<ThemeMode>(
        valueListenable: appState.themeModeListenable,
        builder: (context, themeMode, _) {
          return MaterialApp(
            title: '로고스온',
            debugShowCheckedModeBanner: false,
            theme: _lightTheme,
            darkTheme: _darkTheme,
            themeMode: themeMode,
            // 5.26.185: keep very large/small system font sizes from breaking layouts.
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: MediaQuery.textScalerOf(context)
                    .clamp(minScaleFactor: 0.9, maxScaleFactor: 1.35),
              ),
              child: _PipSurface(state: appState, child: child!),
            ),
            navigatorKey: logosonNavigatorKey,
            navigatorObservers: [logosonRouteObserver],
            home: const MainShell(),
          );
        },
      ),
    );
  }
}

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> with WidgetsBindingObserver {
  static const _deepLink = MethodChannel('logoson/deep-link');
  int _tab = 0;
  final TabScrollToTop _tabScroll = TabScrollToTop();
  // 5.26.195: one nested Navigator per tab so list/search sub-screens keep the
  // bottom tab bar and the mini player visible. Full playback stays on the root.
  final List<GlobalKey<NavigatorState>> _tabNavKeys =
      List<GlobalKey<NavigatorState>>.generate(4, (_) => GlobalKey<NavigatorState>());
  bool _bypassCoverScreen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // 5.26.202: foreground check for new 교우소식 · 교회 주보 posts.
      final alerts = AppStateScope.of(context).updates;
      unawaited(alerts.load().then((_) => alerts.checkNow()));
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final dialogContext = logosonNavigatorKey.currentContext;
      if (dialogContext != null) {
        unawaited(() async {
          // 5.26.202: the notification choice follows the update notice, never overlaps.
          await maybeShowWhatsNew(dialogContext);
          // 5.26.202: full app guide once for every user, after the update notice.
          if (dialogContext.mounted && await shouldShowAppGuide()) {
            if (dialogContext.mounted) {
              await showAppGuide(dialogContext, AppStateScope.of(dialogContext));
            }
          }
        }());
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      AppStateScope.of(context).onPipReturnedToApp =
          () => bringPlayerToTopAfterPip(AppStateScope.of(context));
      // 5.26.203: PiP `재생 종료` stops playback and closes the player screen.
      AppStateScope.of(context).onPipStopClosePlayer =
          () => closePlayerAfterPipStop();
    });
    _deepLink.setMethodCallHandler((call) async {
      if (call.method == 'route' && call.arguments is Map) {
        _applyRoute(Map<Object?, Object?>.from(call.arguments as Map));
      }
      return null;
    });
    unawaited(_consumeInitialRoute());
  }

  Future<void> _consumeInitialRoute() async {
    try {
      final raw = await _deepLink.invokeMethod<Object?>('consumePendingRoute');
      if (!mounted || raw is! Map) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _applyRoute(Map<Object?, Object?>.from(raw));
      });
    } on MissingPluginException {
      // Non-Android / widget tests.
    } on PlatformException {
      // Ignore transient startup channel errors.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      // Reload badges written by the background job, then check again.
      unawaited(AppStateScope.of(context).updates.checkNow());
    }
  }

  void _applyRoute(Map<Object?, Object?> route) {
    if (!mounted) return;
    final tab = route['tab']?.toString();
    switch (tab) {
      case 'home':
        setState(() => _tab = 0);
      case 'live':
        setState(() => _tab = 1);
      case 'library':
        setState(() => _tab = 2);
      case 'more':
        setState(() => _tab = 3);
    }
    final screen = route['screen']?.toString();
    if (screen == 'bulletins' || screen == 'news') {
      // 5.26.205: a notification for a single new post carries its seq, so the
      // article opens directly; back returns to the list.
      final seq = route['seq']?.toString().trim() ?? '';
      final title = route['title']?.toString() ?? '';
      final entry = seq.isEmpty
          ? null
          : GuideEntry(id: seq, title: title, date: '', url: '');
      _pushGuideFromNotification(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: _churchGuideRouteName),
          builder: (_) => ChurchGuideScreen(
            section: screen == 'news'
                ? ChurchGuideSection.news
                : ChurchGuideSection.bulletins,
            initialEntry: entry,
            returnToList: entry != null,
          ),
        ),
      );
    } else if (screen == 'schedules') {
      setState(() => _tab = 2);
      unawaited(manageLiveAlarm(context));
    } else if (screen == 'player') {
      _openPlayerRoute();
    } else if (screen == 'notebook') {
      setState(() => _tab = 3);
      _pushInActiveTab(
        MaterialPageRoute<void>(builder: (_) => const NotebookLmScreen()),
      );
    }
  }

  static const _churchGuideRouteName = 'church-guide-notification';

  /// 5.26.205: notification taps replace 교우소식 / 교회주보 screens opened by an
  /// earlier tap instead of stacking another copy on the same tab.
  void _pushGuideFromNotification(Route<void> route) {
    final tab = _tab;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final nav = _tabNavKeys[tab].currentState ?? Navigator.of(context);
      nav.popUntil(
        (r) => r.isFirst || r.settings.name != _churchGuideRouteName,
      );
      nav.push<void>(route);
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  /// 5.26.195: open deep-linked sub-screens inside the active tab's navigator.
  void _pushInActiveTab(Route<void> route) {
    final tab = _tab;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final nav = _tabNavKeys[tab].currentState ?? Navigator.of(context);
      nav.push<void>(route);
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  /// Notification tap for the playback session: show the current player, or the
  /// live tab when nothing is loaded (e.g. the process was restarted).
  void _openPlayerRoute() {
    final navigator = Navigator.of(context, rootNavigator: true);
    navigator.popUntil((route) => route.isFirst);
    if (!AppStateScope.of(context).playback.hasSession) {
      setState(() => _tab = 1);
      return;
    }
    // cover shows now playing
    if (!_bypassCoverScreen && isCoverScreenSize(MediaQuery.sizeOf(context))) return;
    unawaited(openCurrentPlayerScreen(context));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tabScroll.dispose();
    _deepLink.setMethodCallHandler(null);
    super.dispose();
  }

  void _selectTab(int idx) {
    if (_tab == idx) {
      // 5.26.195: re-tapping a tab that shows a sub-screen returns to its root.
      final nav = _tabNavKeys[idx].currentState;
      if (nav != null && nav.canPop()) {
        HapticFeedback.selectionClick();
        nav.popUntil((route) => route.isFirst);
        return;
      }
      // 5.26.186: re-tapping the active tab scrolls it back to the top.
      _tabScroll.request(idx);
      return;
    }
    HapticFeedback.selectionClick();
    setState(() => _tab = idx);
  }

  static const _tabs = [
    (
      label: '홈',
      icon: Icons.home_outlined,
      activeIcon: Icons.home_rounded,
      tooltip: '홈 탭',
    ),
    (
      label: '라이브',
      icon: Icons.sensors_outlined,
      activeIcon: Icons.sensors_rounded,
      tooltip: '라이브 탭',
    ),
    (
      label: '보관함',
      icon: Icons.video_library_outlined,
      activeIcon: Icons.video_library_rounded,
      tooltip: '보관함 탭',
    ),
    (
      label: '더보기',
      icon: Icons.grid_view_outlined,
      activeIcon: Icons.grid_view_rounded,
      tooltip: '더보기 탭',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    // 5.26.185: status/navigation bars follow the light/dark canvas.
    // The player keeps its own SystemUiOverlayStyle.light (player_screen.dart).
    final dark = Theme.of(context).brightness == Brightness.dark;
    final systemBars = SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
      statusBarBrightness: dark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: c.canvas,
      systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
      systemNavigationBarContrastEnforced: false,
    );
    final size = MediaQuery.sizeOf(context);
    final isWide = size.width >= 600;
    final isCompactCover = size.width <= 360 || size.height <= 440;
    final coverSize = isCoverScreenSize(size);
    if (!coverSize) _bypassCoverScreen = false; // leaving the cover resets the choice
    if (coverSize && !_bypassCoverScreen) {
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: systemBars,
        child: CoverNowPlayingScreen(
          onOpenFullApp: () => setState(() => _bypassCoverScreen = true),
        ),
      );
    }

    final roots = <Widget>[
      const HomeScreen(),
      const LiveScreen(),
      const _LibraryTabRoot(),
      const MoreScreen(),
    ];
    final body = _ActiveTabScope(
      tab: _tab,
      child: IndexedStack(
      index: _tab,
      children: [
        for (var i = 0; i < roots.length; i++)
          NavigatorPopHandler<void>(
            enabled: _tab == i,
            onPopWithResult: (_) => _tabNavKeys[i].currentState?.maybePop(),
            child: Navigator(
              key: _tabNavKeys[i],
              onGenerateRoute: (settings) => MaterialPageRoute<void>(
                settings: settings,
                builder: (_) => roots[i],
              ),
            ),
          ),
      ],
    ),
    );

    final Widget shell = isWide
        ? Scaffold(
        backgroundColor: c.canvas,
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: _tab,
              onDestinationSelected: _selectTab,
              labelType: NavigationRailLabelType.all,
              destinations: _tabs
                  .map(
                    (t) => NavigationRailDestination(
                      icon: Icon(t.icon),
                      selectedIcon: Icon(t.activeIcon),
                      label: Text(t.label),
                    ),
                  )
                  .toList(growable: false),
            ),
            VerticalDivider(width: 1, thickness: 1, color: c.separator),
            Expanded(
              child: Column(
                children: [
                  Expanded(child: body),
                  MiniPlayerDock(
                    onOpenPlayer: () => openCurrentPlayerScreen(context),
                  ),
                ],
              ),
            ),
          ],
        ),
      )
        : Scaffold(
      backgroundColor: c.canvas,
      body: Column(
        children: [
          Expanded(child: body),
          MiniPlayerDock(
            onOpenPlayer: () => openCurrentPlayerScreen(context),
          ),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: c.surface,
          border: Border(top: BorderSide(color: c.separator, width: 1)),
        ),
        child: _SlidingTabBar(
          selectedIndex: _tab,
          height: isCompactCover ? 58 : 68,
          onSelected: _selectTab,
          tabs: _tabs,
        ),
      ),
    );

    return TabScrollToTopScope(
      notifier: _tabScroll,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
      value: systemBars,
      child: PopScope<void>(
      canPop: _tab == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _tab != 0) {
          setState(() => _tab = 0);
        }
      },
      child: shell,
      ),
      ),
    );
  }
}

/// 5.26.199: bottom tab bar. The selected tab uses Material 3's own indicator,
/// which is always centered behind the icon (the earlier separate pill overlay
/// that sat off-center and clashed with the tap ripple). Tap splash and
/// highlight are disabled so no stray circle or shadow appears on press.
class _SlidingTabBar extends StatelessWidget {
  const _SlidingTabBar({
    required this.selectedIndex,
    required this.height,
    required this.onSelected,
    required this.tabs,
  });

  final int selectedIndex;
  final double height;
  final ValueChanged<int> onSelected;
  final List<({String label, IconData icon, IconData activeIcon, String tooltip})> tabs;

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final count = tabs.length;
    return SizedBox(
      height: height,
      child: Theme(
        data: Theme.of(context).copyWith(splashFactory: NoSplash.splashFactory),
        child: NavigationBar(
        key: const ValueKey('tab-sliding-pill'),
        height: height,
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        elevation: 0,
        indicatorColor: c.softRed,
        indicatorShape: const StadiumBorder(),
        overlayColor: const WidgetStatePropertyAll<Color>(Colors.transparent),
        selectedIndex: selectedIndex,
        onDestinationSelected: onSelected,
        destinations: [
          for (var i = 0; i < count; i++)
            NavigationDestination(
              icon: Icon(tabs[i].icon),
              selectedIcon: AnimatedScale(
                scale: selectedIndex == i ? 1.08 : 1.0,
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                child: Icon(tabs[i].activeIcon),
              ),
              label: tabs[i].label,
              tooltip: tabs[i].tooltip,
            ),
        ],
      ),
        ),
    );
  }
}

/// 5.26.195: nested tab Navigators build their root route once, so the
/// library tab reads the active tab from this scope instead of a frozen
/// constructor argument (recordings reload each time the tab is shown).
class _ActiveTabScope extends InheritedWidget {
  const _ActiveTabScope({required this.tab, required super.child});
  final int tab;

  @override
  bool updateShouldNotify(_ActiveTabScope oldWidget) => oldWidget.tab != tab;
}

class _LibraryTabRoot extends StatelessWidget {
  const _LibraryTabRoot();

  @override
  Widget build(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_ActiveTabScope>();
    return LibraryScreen(active: scope == null || scope.tab == 2);
  }
}

// Keep the navigator alive so expanding PiP returns to the same route and position.
class _PipSurface extends StatelessWidget {
  const _PipSurface({required this.state, required this.child});
  final AppState state;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: state,
      builder: (context, _) {
        final ctrl = state.playback.controller;
        // 5.26.202: 성경대학 lectures render their own YouTube view, so in PiP
        // keep the screen itself visible (it hides its chrome) instead of the
        // church playback surface.
        final pip = state.inPip && !state.bibleCollegePipActive;
        return Stack(fit: StackFit.expand, children: [
          Offstage(
            offstage: pip,
            child: OverflowBox(
              minWidth: pip ? 400 : null, maxWidth: pip ? 400 : null,
              minHeight: pip ? 800 : null, maxHeight: pip ? 800 : null,
              child: TickerMode(enabled: !pip, child: child),
            ),
          ),
          if (pip)
            ColoredBox(color: Colors.black, child: Center(
              child: ctrl == null || !ctrl.value.isInitialized || state.playback.audioOnly
                  ? const SizedBox.shrink()
                  : AspectRatio(aspectRatio: ctrl.value.aspectRatio > 0 ? ctrl.value.aspectRatio : 16 / 9,
                      child: playbackSurface(ctrl)),
            )),
        ]);
      },
    );
  }
}

/// 5.26.193: root navigator access for PiP return handling.
final GlobalKey<NavigatorState> logosonNavigatorKey = GlobalKey<NavigatorState>();
final LogosonRouteObserver logosonRouteObserver = LogosonRouteObserver();

class LogosonRouteObserver extends NavigatorObserver {
  final List<Route<dynamic>> stack = <Route<dynamic>>[];

  Route<dynamic>? get top => stack.isEmpty ? null : stack.last;

  bool get playerInStack =>
      stack.any((r) => r.settings.name == playerRouteName);

  bool get playerOnTop => top?.settings.name == playerRouteName;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    stack.add(route);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    stack.remove(route);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    stack.remove(route);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final index = oldRoute == null ? -1 : stack.indexOf(oldRoute);
    if (index >= 0) {
      if (newRoute != null) {
        stack[index] = newRoute;
      } else {
        stack.removeAt(index);
      }
    } else if (newRoute != null) {
      stack.add(newRoute);
    }
  }
}

/// 5.26.193: PiP expanded back into the app -> show the current player on top.
void bringPlayerToTopAfterPip(AppState state) {
  final playback = state.playback;
  if (state.bibleCollegePipActive) return;
  if (!playback.hasSession || playback.audioOnly) return;
  final navigator = logosonNavigatorKey.currentState;
  if (navigator == null) return;
  if (logosonRouteObserver.playerOnTop) return;
  if (logosonRouteObserver.playerInStack) {
    navigator.popUntil((route) =>
        route.settings.name == playerRouteName || route.isFirst);
    if (logosonRouteObserver.playerOnTop) return;
  }
  navigator.push<void>(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: playerRouteName),
      builder: (_) => const PlayerScreen(),
    ),
  );
}

/// 5.26.203: PiP `재생 종료` -> remove PlayerScreen from the stack (playback already stopped).
void closePlayerAfterPipStop() {
  final navigator = logosonNavigatorKey.currentState;
  if (navigator == null) return;
  if (!logosonRouteObserver.playerInStack) return;
  navigator.popUntil((route) =>
      route.settings.name != playerRouteName || route.isFirst);
}
