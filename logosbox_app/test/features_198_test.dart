import 'dart:convert';

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/data/bible_college_api.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/screens/sermon_browser_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:logosbox_app/widgets/sanctuary_widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:logosbox_app/screens/bible_college_player_screen.dart';
import 'package:logosbox_app/screens/bible_college_screen.dart';
import 'package:material_ui/material_ui.dart';

final _playlistsHtml = _page({
  'contents': [
    {
      'lockupViewModel': {
        'contentId': 'PLNXuorg4gUD8',
        'contentType': 'LOCKUP_CONTENT_TYPE_PLAYLIST',
        'metadata': {
          'lockupMetadataViewModel': {
            'title': {'content': '2027 복음의 이해(마가복음 통독)'},
          },
        },
      },
    },
  ],
});

String _page(Object data) =>
    '<html><script nonce="x">var ytInitialData = ${jsonEncode(data)};</script></html>';

Map<String, Object?> _videoLockup(String id, String title) => {
      'lockupViewModel': {
        'contentId': id,
        'contentType': 'LOCKUP_CONTENT_TYPE_VIDEO',
        'metadata': {
          'lockupMetadataViewModel': {
            'title': {'content': title},
          },
        },
      },
    };

final _videosHtml = _page({
  'contents': [
    _videoLockup('7N3-SYp2O88', '복음의 이해 (마가복음 서론)'),
    _videoLockup('6w5bG1hYjRg', '복음의 이해 (마가복음 1장)'),
    _videoLockup('Ubv7bflodHo', '로마서 소개 강의'),
  ],
});

MockClient _client() => MockClient((req) async {
      final url = req.url.toString();
      if (url.contains('/playlists')) {
        return http.Response.bytes(utf8.encode(_playlistsHtml), 200);
      }
      if (url.contains('/playlist?list=')) {
        return http.Response.bytes(utf8.encode(_videosHtml), 200);
      }
      return http.Response('[]', 200);
    });

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(412 * 3, 915 * 3);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}


Future<void> _revealChip(WidgetTester tester, Finder chip) async {
  if (chip.evaluate().isEmpty) {
    final rows = find.byType(Scrollable);
    for (var i = 0; i < rows.evaluate().length && chip.evaluate().isEmpty; i++) {
      final row = rows.at(i);
      final state = tester.state<ScrollableState>(row);
      if (state.position.axis != Axis.horizontal) continue;
      try {
        await tester.scrollUntilVisible(chip, 120, scrollable: row, maxScrolls: 60);
      } catch (_) {}
    }
  }
  if (chip.evaluate().isNotEmpty) {
    await tester.ensureVisible(chip);
    await tester.pumpAndSettle();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('5.26.198 성경대학 in-app YouTube embed', () {
    test('strict videoId validation rejects malformed IDs', () {
      expect(isValidYoutubeVideoId('7N3-SYp2O88'), isTrue);
      expect(isValidYoutubeVideoId('6w5bG1hYjRg'), isTrue);
      expect(isValidYoutubeVideoId(''), isFalse);
      expect(isValidYoutubeVideoId('abc'), isFalse);
      expect(isValidYoutubeVideoId('abc/def'), isFalse);
      expect(isValidYoutubeVideoId('abc def'), isFalse);
      expect(isValidYoutubeVideoId('<script>'), isFalse);
      expect(isValidYoutubeVideoId('abc"onload='), isFalse);
      expect(isValidYoutubeVideoId('a' * 21), isFalse);
      expect(isValidYoutubeVideoId('7N3-SYp2O88?autoplay=1'), isFalse);
    });

    testWidgets('tapping a lecture opens BibleCollegePlayerScreen in-app, not YouTube', (tester) async {
      _phone(tester);
      final opened = <Uri>[];
      final embedded = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BibleCollegeScreen(
              api: BibleCollegeApi(client: _client()),
              openUrl: (uri) async {
                opened.add(uri);
                return true;
              },
              embedBuilder: (id) {
                embedded.add(id);
                return ColoredBox(color: Colors.black, child: Text('embed:$id'));
              },
            ),
          ),
        ),
      );
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('bible-college-chip-PLNXuorg4gUD8')));
      await _settle(tester);
      await tester.tap(find.text('복음의 이해 (마가복음 서론)'));
      await _settle(tester);

      expect(find.byType(BibleCollegePlayerScreen), findsOneWidget);
      expect(opened, isEmpty);
      expect(embedded.last, '7N3-SYp2O88');
      expect(find.byKey(const ValueKey('bible-college-embed-7N3-SYp2O88')), findsOneWidget);
      expect(find.text('2027 복음의 이해(마가복음 통독)'), findsWidgets);
      expect(find.text('1강 / 3강'), findsOneWidget);

      // Next / previous switch the active video inside the app.
      await tester.tap(find.byKey(const ValueKey('bible-college-next')));
      await _settle(tester);
      expect(embedded.last, '6w5bG1hYjRg');
      expect(find.byKey(const ValueKey('bible-college-embed-6w5bG1hYjRg')), findsOneWidget);
      expect(find.byKey(const ValueKey('bible-college-embed-7N3-SYp2O88')), findsNothing);
      expect(find.text('2강 / 3강'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('bible-college-prev')));
      await _settle(tester);
      expect(embedded.last, '7N3-SYp2O88');

      // Tapping another lecture in the playlist list jumps to it in-app.
      await tester.tap(find.byKey(const ValueKey('bible-college-player-item-Ubv7bflodHo')));
      await _settle(tester);
      expect(embedded.last, 'Ubv7bflodHo');
      expect(find.byKey(const ValueKey('bible-college-embed-Ubv7bflodHo')), findsOneWidget);
      expect(find.text('3강 / 3강'), findsOneWidget);
      expect(opened, isEmpty);

      // Fallback: the subtle YouTube button still opens the normal watch page.
      await tester.tap(find.byKey(const ValueKey('bible-college-player-open-youtube')));
      await _settle(tester);
      expect(opened.single.toString(), 'https://www.youtube.com/watch?v=Ubv7bflodHo&list=PLNXuorg4gUD8');

      // Back returns to the lecture list.
      await tester.binding.handlePopRoute();
      await _settle(tester);
      expect(find.byType(BibleCollegePlayerScreen), findsNothing);
      expect(find.byType(BibleCollegeScreen), findsOneWidget);
    });

    testWidgets('malformed videoId shows fallback instead of an embed', (tester) async {
      _phone(tester);
      const bad = BibleCollegeVideo(
        videoId: '../bad',
        title: '잘못된 강의',
        playlistId: 'PLNXuorg4gUD8',
        thumbnailUrl: '',
      );
      final embedded = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: BibleCollegePlayerScreen(
            initialVideo: bad,
            playlistTitle: '테스트',
            playlistVideos: const [bad],
            embedBuilder: null,
          ),
        ),
      );
      await _settle(tester);
      expect(find.textContaining('앱에서 재생할 수 없어요'), findsOneWidget);
      expect(embedded, isEmpty);
      expect(find.byType(AndroidView), findsNothing);
    });
  });

  group('5.26.198 pre-2018 B139 archive', () {
    Map<String, Object?> item(String title, String date, String file) => {
          'title': title,
          'date': date,
          'url': 'https://ybsvod.vcast.im/vod/$file/index.m3u8',
          'thumbnail': 'https://example.test/t.jpg',
        };

    List<Map<String, Object?>> fill(int n, String prefix, String date) => [
          for (var i = 0; i < n; i++) item('$prefix $i', date, 'se${date.replaceAll('-', '')}-sun4-$prefix$i.mp4'),
        ];

    Future<AppState> state(MockClient client) async {
      SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true});
      final store = await LocalStore.open();
      return AppState(
        store: store,
        api: ChurchApi(client: client),
        guideApi: ChurchGuideApi(client: client),
        playback: PlaybackController(store: store, enableVideoPlugin: false),
      );
    }

    testWidgets('short middle page and one failed page do not stop archive; later pages load', (tester) async {
      tester.view.physicalSize = const Size(390, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final requests = <int>[];
      final attempts = <int, int>{};
      final pages = <int, List<Map<String, Object?>>>{
        1: [item('최근 주일 4부', '2026-07-19', 'se20260719-sun4.mp4'), ...fill(499, 'p1', '2024-01-07')],
        2: fill(500, 'p2', '2020-03-01'),
        // Server drops hidden rows: 492 < 500, but older pages still exist.
        3: [...fill(491, 'p3', '2017-03-01'), item('2016 마지막 설교', '2016-12-25', 'se20161225-sun4.mp4')],
        4: [item('2015 주일 4부 설교', '2015-06-07', 'se20150607-sun4.mp4'), ...fill(499, 'p4', '2014-02-02')],
        5: [item('2012 주일 4부 설교', '2012-04-08', 'se20120408-sun4.mp4'), ...fill(200, 'p5', '2008-02-02')],
        6: [item('2005 주일 4부 설교', '2005-03-06', 'se20050306-sun4.mp4')],
        7: [],
        8: [],
      };
      final client = MockClient((req) async {
        if (req.url.path.endsWith('tv_list.php') && req.url.queryParameters['key'] == 'B139') {
          final size = int.parse(req.url.queryParameters['list_qty'] ?? '50');
          final page = int.parse(req.url.queryParameters['pg'] ?? '1');
          if (size < 500) {
            return http.Response(jsonEncode([pages[1]!.first]), 200,
                headers: {'content-type': 'application/json; charset=utf-8'});
          }
          requests.add(page);
          attempts[page] = (attempts[page] ?? 0) + 1;
          if (page == 4 && attempts[page] == 1) {
            return http.Response('temporary', 503);
          }
          return http.Response(jsonEncode(pages[page] ?? const []), 200,
              headers: {'content-type': 'application/json; charset=utf-8'});
        }
        return http.Response('[]', 200);
      });
      final s = await state(client);
      addTearDown(s.dispose);
      await tester.pumpWidget(AppStateScope(
        state: s,
        child: MaterialApp(theme: LogosTheme.build(Brightness.light), home: const SermonBrowserScreen()),
      ));
      await tester.pumpAndSettle();

      final chip = find.widgetWithText(SanctuaryFilterChip, '2005', skipOffstage: false);
      await _revealChip(tester, chip);
      await tester.tap(chip);
      await tester.pumpAndSettle();

      expect(attempts[4], 2, reason: 'failed page 4 is retried once');
      expect(requests, containsAll(<int>[1, 2, 3, 4, 5, 6]));
      expect(requests.where((p) => p > 9), isEmpty);
      expect(requests, contains(5));
      expect(requests, contains(6));
      expect(find.text('2005 주일 4부 설교'), findsOneWidget);
      expect(s.api.sermonArchiveCacheComplete, isTrue);

      // Re-entering the screen reuses the in-memory cache (no new archive requests).
      final before = requests.length;
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(AppStateScope(
        state: s,
        child: MaterialApp(theme: LogosTheme.build(Brightness.light), home: const SermonBrowserScreen()),
      ));
      await tester.pumpAndSettle();
      final chip2 = find.widgetWithText(SanctuaryFilterChip, '2012', skipOffstage: false);
      await _revealChip(tester, chip2);
      await tester.tap(chip2);
      await tester.pumpAndSettle();
      expect(requests.length, before);
      expect(find.text('2012 주일 4부 설교'), findsOneWidget);
    });

    testWidgets('archive loading shows progress instead of empty message', (tester) async {
      tester.view.physicalSize = const Size(390, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final gate = Completer<void>();
      final client = MockClient((req) async {
        if (req.url.path.endsWith('tv_list.php') && req.url.queryParameters['key'] == 'B139') {
          final size = int.parse(req.url.queryParameters['list_qty'] ?? '50');
          if (size < 500) {
            return http.Response(jsonEncode([item('최근 주일 4부', '2026-07-19', 'se20260719-sun4.mp4')]), 200,
                headers: {'content-type': 'application/json; charset=utf-8'});
          }
          await gate.future;
          final page = int.parse(req.url.queryParameters['pg'] ?? '1');
          final body = page == 1 ? [item('2010 주일 4부 설교', '2010-05-02', 'se20100502-sun4.mp4')] : <Object>[];
          return http.Response(jsonEncode(body), 200,
              headers: {'content-type': 'application/json; charset=utf-8'});
        }
        return http.Response('[]', 200);
      });
      final s = await state(client);
      addTearDown(s.dispose);
      await tester.pumpWidget(AppStateScope(
        state: s,
        child: MaterialApp(theme: LogosTheme.build(Brightness.light), home: const SermonBrowserScreen()),
      ));
      await tester.pumpAndSettle();
      final chip = find.widgetWithText(SanctuaryFilterChip, '2010', skipOffstage: false);
      await _revealChip(tester, chip);
      await tester.tap(chip);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const ValueKey('sermon-archive-loading')), findsOneWidget);
      expect(find.text('이전 설교 영상을 불러오는 중…'), findsOneWidget);
      expect(find.text('선택한 조건에 맞는 설교 영상이 아직 없어요.'), findsNothing);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('sermon-archive-loading')), findsNothing);
      expect(find.text('2010 주일 4부 설교'), findsOneWidget);
    });
  });
}
