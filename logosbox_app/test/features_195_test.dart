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

Future<AppState> _state() async {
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
    guideApi: ChurchGuideApi(client: client),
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
}
