import 'package:logosbox_app/screens/playback_launcher.dart';
import 'package:logosbox_app/widgets/logos_motion.dart';
import 'package:logosbox_app/screens/church_guide_screen.dart';
import 'package:logosbox_app/screens/more_screen.dart';
import 'package:logosbox_app/screens/bug_report_screen.dart';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/app.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/screens/player_screen.dart';
import 'package:logosbox_app/screens/sermon_browser_screen.dart';
import 'package:logosbox_app/screens/video_search_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/widgets/mini_player_dock.dart';
import 'package:logosbox_app/widgets/modern_search_bar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response _json(Object body) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      200,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

Map<String, Object> _item(int seq, String title, String date, String file) => {
      'seq': seq,
      'title': title,
      'date': date,
      'url': 'https://ybsvod.vcast.im/vod/$file/index.m3u8',
      'thumbnail': '',
    };

final _searchRequests = <Uri>[];

Future<AppState> _state({http.Client? guideClient}) async {
  SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true});
  final store = await LocalStore.open();
  final client = MockClient((req) async {
    final uri = req.url;
    if (uri.path.endsWith('tv_list.php')) {
      final key = uri.queryParameters['key'];
      final sw = uri.queryParameters['sw'] ?? '';
      if (key == 'S000' && sw.isNotEmpty) {
        _searchRequests.add(uri);
        final pg = int.tryParse(uri.queryParameters['pg'] ?? '1') ?? 1;
        if (pg > 1) return _json([]);
        // Server order deliberately not newest-first, with duplicates.
        return _json([
          _item(3, '영혼의 때를 위하여', '2012-12-30', 'se20121230-sunf.mp4'),
          _item(1, '영혼의 양식', '2024-03-10', 'se20240310-sun2.mp4'),
          _item(3, '영혼의 때를 위하여', '2012-12-30', 'se20121230-sunf.mp4'),
          _item(2, '영혼을 깨우는 말씀', '2017-12-31', 'se20171231-sun2.mp4'),
          {..._item(4, '영혼의 양식', '2024-03-10', 'other.mp4'), 'url': 'https://ybsvod.vcast.im/vod/se20240310-sun2.mp4/index.m3u8'},
        ]);
      }
      return _json([]);
    }
    if (uri.path.endsWith('tv_home.php')) return _json([]);
    if (uri.toString().contains('v1/trends')) return _json({'terms': <String>[]});
    return http.Response('[]', 200);
  });
  return AppState(
    store: store,
    api: ChurchApi(client: client),
    guideApi: ChurchGuideApi(client: guideClient ?? client),
    playback: PlaybackController(store: store, enableVideoPlugin: false),
  );
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(412 * 3, 915 * 3);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

const _video = VideoItem(
  title: '주일 2부 예배 말씀',
  date: '2026-12-20',
  url: 'https://ybsvod.vcast.im/vod/se20261220-sun2.mp4/index.m3u8',
);

void _expectTabsVisible() {
  expect(find.byType(NavigationBar), findsOneWidget);
  for (final label in ['홈', '라이브', '보관함', '더보기']) {
    expect(find.descendant(of: find.byType(NavigationBar), matching: find.text(label)), findsOneWidget);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('5.26.195 pre-2018 YBS search', () {
    test('searchVideos reads the full S000 match set (list_qty=5000), keeps pre-2018, dedupes, newest first', () async {
      _searchRequests.clear();
      final state = await _state();
      addTearDown(state.dispose);
      final results = await state.api.searchVideos('영혼');
      expect(_searchRequests, isNotEmpty);
      expect(_searchRequests.first.queryParameters['list_qty'], '5000');
      expect(_searchRequests.every((u) => u.queryParameters['pg'] == '1'), isTrue);
      expect(results.map((v) => v.date).toList(), ['2024-03-10', '2017-12-31', '2012-12-30']);
      expect(results.any((v) => v.date.startsWith('2012')), isTrue);
      final later = await state.api.searchVideos('영혼', page: 2);
      expect(later, isEmpty);
    });

    test('sermon category search also includes pre-2018 sermons', () async {
      final state = await _state();
      addTearDown(state.dispose);
      final results = await state.api.searchVideos('영혼', categoryKey: 'SERMON');
      expect(results.map((v) => v.date).toList(), ['2024-03-10', '2017-12-31', '2012-12-30']);
    });
  });

  group('5.26.195 persistent bottom tabs + mini player on sub-screens', () {
    testWidgets('SermonBrowserScreen keeps bottom 4 tabs and mini player; Back pops to home', (tester) async {
      _phone(tester);
      final state = await _state();
      addTearDown(state.dispose);
      await state.playback.open(_video);
      await tester.pumpWidget(LogosBoxApp(appState: state));
      await _settle(tester);
      _expectTabsVisible();
      expect(find.byType(MiniPlayerDock), findsOneWidget);

      final chip = find.byKey(const ValueKey('home-featured-sermons'));
      await tester.ensureVisible(chip);
      await tester.tap(chip);
      await _settle(tester);
      expect(find.byType(SermonBrowserScreen), findsOneWidget);
      _expectTabsVisible();
      expect(find.byType(MiniPlayerDock), findsOneWidget);
      expect(find.byType(ModernSearchBar), findsOneWidget);
      expect(find.byType(PlayerScreen), findsNothing);

      await tester.binding.handlePopRoute();
      await _settle(tester);
      expect(find.byType(SermonBrowserScreen), findsNothing);
      _expectTabsVisible();
      expect(find.byType(MiniPlayerDock), findsOneWidget);
    });

    testWidgets('VideoSearchScreen keeps bottom tabs and shows result count with pre-2018 hits', (tester) async {
      _phone(tester);
      final state = await _state();
      addTearDown(state.dispose);
      await state.playback.open(_video);
      await tester.pumpWidget(LogosBoxApp(appState: state));
      await _settle(tester);

      await tester.tap(find.byKey(const ValueKey('home-topbar-search')));
      await _settle(tester);
      expect(find.byType(VideoSearchScreen), findsOneWidget);
      _expectTabsVisible();
      expect(find.byType(MiniPlayerDock), findsOneWidget);

      await tester.enterText(find.descendant(of: find.byType(ModernSearchBar), matching: find.byType(TextField)), '영혼');
      await tester.tap(find.descendant(of: find.byType(ModernSearchBar), matching: find.text('검색')));
      await _settle(tester);
      expect(find.text('검색 결과 3건'), findsOneWidget);
      expect(find.text('검색 결과 더 불러오기'), findsNothing);
      expect(find.text('영혼의 때를 위하여'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await _settle(tester);
      expect(find.byType(VideoSearchScreen), findsNothing);
      _expectTabsVisible();
    });

    testWidgets('bottom tab switch moves the sliding pill and switches tabs', (tester) async {
      _phone(tester);
      final state = await _state();
      addTearDown(state.dispose);
      await tester.pumpWidget(LogosBoxApp(appState: state));
      await _settle(tester);
      NavigationBar bar() => tester.widget<NavigationBar>(find.byType(NavigationBar));
      expect(find.byType(AnimatedAlign).evaluate().where((e) {
        final w = e.widget as AnimatedAlign;
        return w.alignment is Alignment && (w.alignment as Alignment).y == -0.42;
      }), isEmpty);
      // 5.26.218: Material's icon-only indicator is transparent; the floating
      // bar draws its own pill that wraps the icon and the label together.
      expect(bar().indicatorColor, Colors.transparent);
      final indicator = find.byKey(const ValueKey('tab-selection-indicator'));
      expect(indicator, findsOneWidget);
      final homeTab = find.descendant(of: find.byType(NavigationBar), matching: find.text('홈'));
      expect(tester.getCenter(indicator).dx, closeTo(tester.getCenter(homeTab).dx, 1.0));
      expect(bar().overlayColor?.resolve(<WidgetState>{WidgetState.pressed}), Colors.transparent);

      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('보관함')));
      await _settle(tester);
      expect(bar().selectedIndex, 2);
      final libraryTab = find.descendant(of: find.byType(NavigationBar), matching: find.text('보관함'));
      expect(
        tester.getCenter(find.byKey(const ValueKey('tab-selection-indicator'))).dx,
        closeTo(tester.getCenter(libraryTab).dx, 1.0),
      );

      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('더보기')));
      await _settle(tester);
      expect(bar().selectedIndex, 3);
    });
  });

  group('5.26.195 mini player redesign + compact mode', () {
    testWidgets('expanded dock shows status + progress; 작게 collapses to pill; tap expands; play/pause works', (tester) async {
      final state = await _state();
      addTearDown(state.dispose);
      await state.playback.open(_video);
      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: MiniPlayerDock(onOpenPlayer: () {}),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const ValueKey('mini-player-expanded')), findsOneWidget);
      expect(find.byKey(const ValueKey('mini-player-progress')), findsOneWidget);
      expect(find.textContaining('00:00'), findsOneWidget);
      expect(tester.getSize(find.byKey(const ValueKey('mini-player-progress'))).height, 2.5);

      await tester.tap(find.byKey(const ValueKey('mini-player-shrink')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('mini-player-compact')), findsOneWidget);
      expect(find.byKey(const ValueKey('mini-player-expanded')), findsNothing);

      final wasPlaying = state.playback.isPlaying;
      await tester.tap(find.descendant(
        of: find.byKey(const ValueKey('mini-player-compact')),
        matching: find.byTooltip(wasPlaying ? '일시정지' : '재생'),
      ));
      await tester.pump();
      expect(find.byKey(const ValueKey('mini-player-compact')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('mini-player-compact')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('mini-player-expanded')), findsOneWidget);
      expect(find.byKey(const ValueKey('mini-player-compact')), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
  testWidgets('compact player leaves the last More action tappable', (tester) async {
    _phone(tester);
    final state = await _state();
    addTearDown(state.dispose);
    await state.playback.open(_video);
    await tester.pumpWidget(LogosBoxApp(appState: state));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('mini-player-shrink')));
    await _settle(tester);
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('더보기')));
    await _settle(tester);
    final action = find.byKey(const ValueKey('more-bug-report'));
    await tester.scrollUntilVisible(action, 400, scrollable: find.descendant(
      of: find.byType(MoreScreen), matching: find.byType(Scrollable)).first);
    await _settle(tester);
    final rect = tester.getRect(action);
    await tester.tapAt(Offset(rect.right - 24, rect.center.dy));
    await _settle(tester);
    expect(find.byType(BugReportScreen), findsOneWidget);
    expect(find.byKey(const ValueKey('mini-player-compact')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('home last action opens its editor above the compact player', (tester) async {
    _phone(tester);
    final state = await _state();
    addTearDown(state.dispose);
    await state.playback.open(_video);
    await tester.pumpWidget(LogosBoxApp(appState: state));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('mini-player-shrink')));
    await _settle(tester);
    final action = find.byKey(const ValueKey('home-edit-layout'));
    await tester.scrollUntilVisible(action, 400, scrollable: find.ancestor(of: action, matching: find.byType(Scrollable)).first);
    await _settle(tester);
    final rect = tester.getRect(action);
    await tester.tapAt(Offset(rect.right - 8, rect.center.dy));
    await _settle(tester);
    expect(find.byType(BottomSheet), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('compact controls retain semantics and close the playback session', (tester) async {
    _phone(tester);
    final semantics = tester.ensureSemantics();
    final state = await _state();
    addTearDown(state.dispose);
    await state.playback.open(_video);
    await tester.pumpWidget(LogosBoxApp(appState: state));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('mini-player-shrink')));
    await _settle(tester);
    expect(find.bySemanticsLabel(RegExp('\uc791\uac8c \ubcf4\uae30 \ud574\uc81c')), findsOneWidget);
    final close = find.descendant(of: find.byKey(const ValueKey('mini-player-compact')), matching: find.byTooltip('\ub2eb\uae30'));
    expect(close, findsOneWidget);
    await tester.tap(close);
    await _settle(tester);
    expect(state.playback.currentVideo, isNull);
    expect(find.byKey(const ValueKey('mini-player-compact')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    semantics.dispose();
  });

  testWidgets('live last action remains tappable while compact', (tester) async {
    _phone(tester);
    final state = await _state();
    addTearDown(state.dispose);
    await state.playback.open(_video);
    await tester.pumpWidget(LogosBoxApp(appState: state));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('mini-player-shrink')));
    await _settle(tester);
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('\ub77c\uc774\ube0c')));
    await _settle(tester);
    final action = find.byKey(const ValueKey('live-device-status-toggle'));
    await tester.scrollUntilVisible(action, 350);
    await _settle(tester);
    final rect = tester.getRect(action);
    await tester.tapAt(Offset(rect.right - 24, rect.center.dy));
    await _settle(tester);
    expect(find.byKey(const ValueKey('live-watch-status-card')), findsOneWidget);
    expect(find.byKey(const ValueKey('mini-player-compact')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('library playlist last menu opens above compact player', (tester) async {
    _phone(tester);
    final state = await _state();
    addTearDown(state.dispose);
    for (var i = 0; i < 12; i++) {
      await state.createPlaylist('Test playlist $i');
    }
    await state.playback.open(_video);
    await tester.pumpWidget(LogosBoxApp(appState: state));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('mini-player-shrink')));
    await _settle(tester);
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('\ubcf4\uad00\ud568')));
    await _settle(tester);
    final playlists = find.byKey(const ValueKey('library-quick-playlists'));
    await tester.ensureVisible(playlists);
    await tester.tap(playlists);
    await _settle(tester);
    final menu = find.byTooltip('\uc7ac\uc0dd\ubaa9\ub85d \uad00\ub9ac').last;
    await tester.scrollUntilVisible(menu, 400, scrollable: find.ancestor(of: menu, matching: find.byType(Scrollable)).first);
    await _settle(tester);
    await tester.tap(menu);
    await _settle(tester);
    expect(find.text('\uc774\ub984 \ubcc0\uacbd'), findsOneWidget);
    expect(find.byKey(const ValueKey('mini-player-compact')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('church news last row and article next button work with compact player', (tester) async {
    _phone(tester);
    final guide = MockClient((request) async {
      final uri = request.url;
      final html = uri.queryParameters['mo'] == '_view'
          ? "<div class='sub-content'><p>Article body</p></div>"
          : List.generate(12, (i) => '<a href="/mc/page/subp.html?cd=YNO02&mo=_view&seq=${i + 1}&pno=1">Test news ${i + 1}</a>').join();
      return http.Response(html, 200, headers: const {'content-type': 'text/html; charset=utf-8'});
    });
    final state = await _state(guideClient: guide);
    addTearDown(state.dispose);
    await state.playback.open(_video);
    await tester.pumpWidget(LogosBoxApp(appState: state));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('mini-player-shrink')));
    await _settle(tester);
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('\ub354\ubcf4\uae30')));
    await _settle(tester);
    await tester.tap(find.text('\uad50\uc6b0\uc18c\uc2dd'));
    await _settle(tester);
    final item = find.text('Test news 11');
    await tester.scrollUntilVisible(item, 400, scrollable: find.descendant(of: find.byType(ChurchGuideScreen), matching: find.byType(Scrollable)).first);
    await _settle(tester);
    final row = find.ancestor(of: item, matching: find.byType(InkWell)).first;
    final rect = tester.getRect(row);
    await tester.tapAt(Offset(rect.right - 24, rect.center.dy));
    await _settle(tester);
    final next = find.text('\ub2e4\uc74c \uae00');
    await tester.scrollUntilVisible(next, 400, scrollable: find.descendant(of: find.byType(ChurchGuideScreen), matching: find.byType(Scrollable)).first);
    await _settle(tester);
    await tester.tap(next);
    await _settle(tester);
    expect(find.text('Test news 12'), findsWidgets);
    expect(find.byKey(const ValueKey('mini-player-compact')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final width in [320.0, 390.0]) {
    testWidgets('bottom search and player remain accessible at $width dp', (tester) async {
      tester.view.physicalSize = Size(width, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final state = await _state();
      addTearDown(state.dispose);
      await state.playback.open(_video);
      await tester.pumpWidget(LogosBoxApp(appState: state));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('home-topbar-search')));
      await _settle(tester);
      final bar = find.byType(ModernSearchBar);
      final field = find.descendant(of: bar, matching: find.byType(TextField));
      final tabs = find.byType(NavigationBar);
      expect(tester.getRect(bar).bottom, lessThanOrEqualTo(tester.getRect(tabs).top));
      await tester.tap(find.byKey(const ValueKey('mini-player-shrink')));
      await _settle(tester);
      final pill = find.byKey(const ValueKey('mini-player-compact'));
      expect(tester.getRect(pill).bottom, lessThanOrEqualTo(tester.getRect(bar).top));
      await tester.tap(field);
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      await _settle(tester);
      expect(find.byType(NavigationBar), findsNothing);
      expect(pill, findsNothing);
      expect(tester.getRect(find.byType(MiniPlayerBottomObstacle)).bottom, closeTo(440, 1));
      await tester.enterText(field, '영혼');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      tester.view.resetViewInsets();
      tester.testTextInput.hide();
      await _settle(tester);
      expect(pill, findsOneWidget);
      final actions = find.byKey(const ValueKey('card-playlist-button'));
      await tester.scrollUntilVisible(actions.last, 400, scrollable: find.descendant(
        of: find.byType(VideoSearchScreen), matching: find.byType(Scrollable)).first);
      await _settle(tester);
      expect(tester.getRect(actions.last).bottom, lessThanOrEqualTo(tester.getRect(pill).top));
      await tester.tap(actions.last);
      await _settle(tester);
      expect(find.byType(BottomSheet), findsOneWidget);
      await tester.binding.handlePopRoute();
      await _settle(tester);
      await tester.tap(pill);
      await _settle(tester);
      expect(find.byKey(const ValueKey('mini-player-shrink')), findsOneWidget);
      expect(tester.getRect(bar).bottom, lessThanOrEqualTo(tester.getRect(tabs).top));
      await state.playback.stop();
      await _settle(tester);
      expect(find.byKey(const ValueKey('mini-player-shrink')), findsNothing);
      expect(tester.getRect(bar).bottom, lessThanOrEqualTo(tester.getRect(tabs).top));
      await tester.tap(field);
      await tester.enterText(field, '다시 검색');
      expect(tester.widget<TextField>(field).controller!.text, '다시 검색');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final width in [320.0, 390.0]) {
    for (final hasPlaylist in [false, true]) {
      testWidgets('large text search playlist sheet $width existing=$hasPlaylist', (tester) async {
        tester.view.physicalSize = Size(width, 720);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final state = await _state();
        addTearDown(state.dispose);
        if (hasPlaylist) {
          await state.createPlaylist('\ub9c8\uc9c0\ub9c9 \ubaa9\ub85d');
          for (var i = 0; i < 5; i++) {
            await state.createPlaylist('List $i');
          }
        }
        await state.playback.open(_video);
        await tester.pumpWidget(LogosBoxApp(appState: state));
        await _settle(tester);
        await tester.tap(find.byKey(const ValueKey('mini-player-shrink')));
        await _settle(tester);
        await tester.tap(find.byKey(const ValueKey('home-topbar-search')));
        await _settle(tester);
        final field = find.descendant(of: find.byType(ModernSearchBar), matching: find.byType(TextField));
        await tester.tap(field);
        tester.view.viewInsets = const FakeViewPadding(bottom: 280);
        await tester.pump();
        await tester.enterText(field, '\uc601\ud63c');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        tester.view.resetViewInsets();
        await _settle(tester);
        tester.testTextInput.hide();
        await _settle(tester);
        await _settle(tester);
        final actions = find.byKey(const ValueKey('card-playlist-button'));
        await tester.scrollUntilVisible(actions.last, 300, scrollable: find.descendant(of: find.byType(VideoSearchScreen), matching: find.byType(Scrollable)).first);
        await _settle(tester);
        await tester.tap(actions.last);
        await _settle(tester);
        expect(find.byKey(const ValueKey('queue-add-end')), findsOneWidget);
        expect(find.byKey(const ValueKey('queue-add-next')), findsOneWidget);
        expect(tester.takeException(), isNull);
        if (hasPlaylist) {
          final target = find.text('\ub9c8\uc9c0\ub9c9 \ubaa9\ub85d');
          await tester.ensureVisible(target);
          await _settle(tester);
          await tester.tap(target);
          await _settle(tester);
          expect(state.userPlaylists.last.videos, isNotEmpty);
        } else {
          final empty = find.textContaining('\uc544\uc9c1 \ub9cc\ub4e0 \uc7ac\uc0dd\ubaa9\ub85d\uc774 \uc5c6\uc5b4\uc694');
          await tester.ensureVisible(empty);
          expect(tester.getRect(empty).bottom, lessThanOrEqualTo(720));
          final create = find.text('\uc0c8 \uc7ac\uc0dd\ubaa9\ub85d \ub9cc\ub4e4\uae30');
          await tester.ensureVisible(create);
          await tester.tap(create);
          await _settle(tester);
          final name = find.widgetWithText(TextField, '\uc7ac\uc0dd\ubaa9\ub85d \uc774\ub984 \uc785\ub825');
          expect(name, findsOneWidget);
          expect(tester.testTextInput.isVisible, isTrue);
          await tester.enterText(name, '\uc0c8 \ubaa9\ub85d');
          await tester.tap(find.text('\ub9cc\ub4e4\uae30'));
          await _settle(tester);
          expect(state.userPlaylists.single.name, '\uc0c8 \ubaa9\ub85d');
          expect(state.userPlaylists.single.videos, isNotEmpty);
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
      });
    }
  }

  testWidgets('opening a player animates the tapped thumbnail without layout errors', (tester) async {
    _phone(tester);
    final state = await _state();
    addTearDown(state.dispose);
    const video = VideoItem(title: 'Test video', date: '2026-12-20',
      url: 'https://example.org/video.mp4', thumbnail: 'https://example.org/thumb.jpg');
    await tester.pumpWidget(AppStateScope(
      state: state,
      child: MaterialApp(home: Builder(builder: (context) => Scaffold(
        body: TextButton(onPressed: () {
          LastTap.thumbnail = video.thumbnail;
          LastTap.rect = const Rect.fromLTWH(10, 100, 120, 70);
          openPlaybackScreen(context, video, ignoreResume: true);
        }, child: const Text('Open player')),
      ))),
    ));
    await tester.tap(find.text('Open player'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.takeException(), isNull);
    await _settle(tester);
    expect(find.byType(PlayerScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('compact search accepts input and bottom result action opens a sheet above the dock', (tester) async {
    _phone(tester);
    final state = await _state();
    addTearDown(state.dispose);
    await state.playback.open(_video);
    await tester.pumpWidget(LogosBoxApp(appState: state));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('mini-player-shrink')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('home-topbar-search')));
    await _settle(tester);
    final field = find.descendant(of: find.byType(ModernSearchBar), matching: find.byType(TextField));
    await tester.tap(field);
    tester.view.viewInsets = const FakeViewPadding(bottom: 720);
    addTearDown(tester.view.resetViewInsets);
    await tester.pump();
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.enterText(field, '\uc601\ud63c');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    tester.view.resetViewInsets();
    await _settle(tester);
    tester.testTextInput.hide();
    await _settle(tester);
    final actions = find.byKey(const ValueKey('card-playlist-button'));
    await tester.scrollUntilVisible(actions.last, 400, scrollable: find.descendant(
      of: find.byType(VideoSearchScreen), matching: find.byType(Scrollable)).first);
    await _settle(tester);
    await tester.tap(actions.last);
    await _settle(tester);
    expect(find.byKey(const ValueKey('mini-player-compact')), findsOneWidget);
    expect(find.byType(BottomSheet), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('compact layout passes left-side input and preserves scroll state', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final state = await _state();
    addTearDown(state.dispose);
    await state.playback.open(_video);
    var taps = 0;
    final controller = ScrollController();
    final keyboard = ValueNotifier<bool>(false);
    addTearDown(controller.dispose);
    addTearDown(keyboard.dispose);
    await tester.pumpWidget(AppStateScope(
      state: state,
      child: MaterialApp(
        theme: ThemeData.dark(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: Scaffold(
          body: ValueListenableBuilder<bool>(
            valueListenable: keyboard,
            builder: (context, keyboardOpen, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                viewInsets: EdgeInsets.only(bottom: keyboardOpen ? 240 : 0),
              ),
              child: MiniPlayerLayout(
                visible: !keyboardOpen,
                onOpenPlayer: () {},
                child: child!,
              ),
            ),
            child: Builder(builder: (context) => ListView.builder(
              controller: controller,
              padding: EdgeInsets.only(bottom: MiniPlayerClearance.of(context)),
              itemCount: 30,
              itemExtent: 60,
              itemBuilder: (context, index) => InkWell(
                key: ValueKey('row-$index'),
                onTap: () => taps++,
                child: Align(alignment: Alignment.centerRight, child: Text('Test row $index')),
              ),
            )),
          ),
        ),
      ),
    ));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('mini-player-shrink')));
    await tester.pumpAndSettle();
    final pill = tester.getRect(find.byKey(const ValueKey('mini-player-compact')));
    expect(pill.left, greaterThan(0));
    await tester.tapAt(Offset(10, pill.center.dy));
    expect(taps, 1);
    await tester.dragFrom(Offset(10, pill.center.dy), const Offset(0, -220));
    await tester.pumpAndSettle();
    expect(controller.offset, greaterThan(0));
    await tester.drag(find.byType(ListView).first, const Offset(0, -3000));
    await tester.pumpAndSettle();
    final last = find.text('Test row 29');
    expect(tester.getRect(last).bottom, lessThanOrEqualTo(pill.top));
    await tester.tap(last);
    expect(taps, 2);
    final beforeKeyboard = controller.offset;
    keyboard.value = true;
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mini-player-compact')), findsNothing);
    expect(controller.offset, lessThanOrEqualTo(beforeKeyboard));
    keyboard.value = false;
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mini-player-compact')), findsOneWidget);
    tester.view.physicalSize = const Size(640, 320);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -3000));
    await tester.pumpAndSettle();
    final rotatedPill = tester.getRect(find.byKey(const ValueKey('mini-player-compact')));
    final rotatedLast = find.text('Test row 29');
    expect(tester.getRect(rotatedLast).bottom, lessThanOrEqualTo(rotatedPill.top));
    await tester.tap(rotatedLast);
    expect(taps, 3);
    final offset = controller.offset;
    await tester.tap(find.byKey(const ValueKey('mini-player-compact')));
    await tester.pumpAndSettle();
    expect(controller.offset, offset);
    await tester.drag(find.byType(ListView).first, const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(find.text('Test row 29'), findsOneWidget);
    await tester.tap(find.text('Test row 29'));
    expect(taps, 4);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

}
