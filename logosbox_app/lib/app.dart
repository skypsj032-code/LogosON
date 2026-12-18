import 'package:material_ui/material_ui.dart';

import 'services/app_state.dart';
import 'theme/logos_theme.dart';
import 'theme/logos_tokens.dart';
import 'widgets/mini_player_dock.dart';
import 'screens/home_screen.dart';
import 'screens/library_screen.dart';
import 'screens/live_screen.dart';
import 'screens/more_screen.dart';
import 'screens/playback_launcher.dart';

class LogosBoxApp extends StatelessWidget {
  const LogosBoxApp({
    super.key,
    required this.appState,
  });

  final AppState appState;

  @override
  Widget build(BuildContext context) {
    return AppStateScope(
      state: appState,
      child: AnimatedBuilder(
        animation: appState,
        builder: (context, _) {
          return MaterialApp(
            title: '로고스박스',
            debugShowCheckedModeBanner: false,
            theme: LogosTheme.build(Brightness.light),
            darkTheme: LogosTheme.build(Brightness.dark),
            themeMode: appState.materialThemeMode,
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

class _MainShellState extends State<MainShell> {
  int _tab = 0;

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
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 840;

    final body = IndexedStack(
      index: _tab,
      children: const [
        HomeScreen(),
        LiveScreen(),
        LibraryScreen(),
        MoreScreen(),
      ],
    );

    if (isWide) {
      return Scaffold(
        backgroundColor: c.canvas,
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: _tab,
              onDestinationSelected: (idx) => setState(() => _tab = idx),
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
      );
    }

    return Scaffold(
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
          border: Border(top: BorderSide(color: c.separator, width: 1)),
        ),
        child: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (idx) => setState(() => _tab = idx),
          destinations: _tabs
              .map(
                (t) => NavigationDestination(
                  icon: Icon(t.icon),
                  selectedIcon: Icon(t.activeIcon),
                  label: t.label,
                  tooltip: t.tooltip,
                ),
              )
              .toList(growable: false),
        ),
      ),
    );
  }
}
