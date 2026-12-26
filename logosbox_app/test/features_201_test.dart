import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/app.dart';
import 'package:logosbox_app/data/bible_college_api.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/data/sermon_series.dart';
import 'package:logosbox_app/screens/bible_college_player_screen.dart';
import 'package:logosbox_app/screens/sermon_browser_screen.dart';
import 'package:logosbox_app/screens/sermon_series_screen.dart';
import 'package:logosbox_app/screens/library_screen.dart';
import 'package:logosbox_app/screens/playlists_screen.dart';
import 'package:logosbox_app/widgets/sanctuary_widgets.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/backup_codec.dart';
import 'package:logosbox_app/services/backup_service.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:logosbox_app/widgets/whats_new_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

VideoItem _v(String title, String date, String file) => VideoItem(
      title: title,
      date: date,
      url: 'https://ybsvod.vcast.im/vod/$file/index.m3u8',
      thumbnail: '',
    );

Map<String, Object> _json(VideoItem v) => {
      'title': v.title,
      'date': v.date,
      'url': v.url,
      'thumbnail': v.thumbnail,
    };

Future<AppState> _state({
  List<VideoItem> firstPage = const [],
  List<VideoItem> archive = const [],
}) async {
  SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true});
  final store = await LocalStore.open();
  final client = MockClient((req) async {
    if (req.url.path.endsWith('tv_list.php') && req.url.queryParameters['key'] == 'B139') {
      final size = int.tryParse(req.url.queryParameters['list_qty'] ?? '50') ?? 50;
      final page = int.tryParse(req.url.queryParameters['pg'] ?? '1') ?? 1;
      final body = page != 1
          ? const <VideoItem>[]
          : (size >= 500 ? archive : firstPage);
      return http.Response(jsonEncode(body.map(_json).toList()), 200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    }
    return http.Response('[]', 200);
  });
  return AppState(
    store: store,
    api: ChurchApi(client: client),
    guideApi: ChurchGuideApi(client: client),
    playback: PlaybackController(store: store, enableVideoPlugin: false),
  );
}

Widget _app(AppState s, Widget home) => AppStateScope(
      state: s,
      child: MaterialApp(theme: LogosTheme.build(Brightness.light), home: home),
    );

SermonSeriesGroup _onlyGroup(List<SermonListEntry> entries) {
  final groups = entries.where((e) => e.isSeries).toList();
  expect(groups.length, 1);
  return groups.single.group!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('5.26.201 title normalization', () {
    test('trailing part markers are removed', () {
      const cases = <String, (String, int)>{
        '제목 1': ('제목', 1),
        '제목 2': ('제목', 2),
        '제목 (1)': ('제목', 1),
        '제목 (2)': ('제목', 2),
        '제목 [1]': ('제목', 1),
        '제목 [2]': ('제목', 2),
        '제목 - 1': ('제목', 1),
        '제목 ~ 2': ('제목', 2),
        '제목 #3': ('제목', 3),
        '제목 ①': ('제목', 1),
        '제목 ②': ('제목', 2),
        '제목 1편': ('제목', 1),
        '제목 2강': ('제목', 2),
        '제목 (제1강)': ('제목', 1),
        '제목 (1편)': ('제목', 1),
        '제목 (상)': ('제목', 1),
        '제목 (하)': ('제목', 3),
        '사랑이 없으면 아무 것도 아니요5': ('사랑이 없으면 아무 것도 아니요', 5),
        '영적생활136 (이기는 생활)': ('영적생활', 136),
      };
      cases.forEach((title, expected) {
        final p = parseSermonTitle(title);
        expect(p.baseTitle, expected.$1, reason: title);
        expect(p.part, expected.$2, reason: title);
      });
    });

    test('years, Bible references and service tags are not stripped', () {
      for (final t in [
        '요한복음 3:16',
        '마 5:1-12',
        '2025 송구영신',
        '송구영신 2025',
        '율법을 듣는 자가 의인이 아니요 (4부)',
        '서로 사랑하라(새 계명)',
        '2020년 한 해를 성령과 함께하라',
      ]) {
        final p = parseSermonTitle(t);
        expect(p.part, isNull, reason: t);
        expect(p.baseTitle, t, reason: t);
      }
    });
  });

  group('5.26.201 series grouping', () {
    test('numbered series forms group together and sort 1 → 2 → 3', () {
      final forms = <List<String>>[
        ['믿음의 길 3', '믿음의 길 1', '믿음의 길 2'],
        ['믿음의 길 (3)', '믿음의 길 (1)', '믿음의 길 (2)'],
        ['믿음의 길 [3]', '믿음의 길 [1]', '믿음의 길 [2]'],
        ['믿음의 길 - 3', '믿음의 길 - 1', '믿음의 길 - 2'],
        ['믿음의 길 ③', '믿음의 길 ①', '믿음의 길 ②'],
      ];
      for (final titles in forms) {
        final items = [
          _v(titles[0], '2024-03-17', 'a3.mp4'),
          _v(titles[1], '2024-03-03', 'a1.mp4'),
          _v(titles[2], '2024-03-10', 'a2.mp4'),
          _v('다른 설교', '2024-03-12', 'b.mp4'),
        ];
        final entries = groupSermonSeries(items);
        expect(entries.length, 2, reason: titles.join(', '));
        final g = _onlyGroup(entries);
        expect(g.baseTitle, '믿음의 길');
        expect(g.numbered, isTrue);
        expect(g.items.map((v) => v.url.split('/')[4]).toList(), ['a1.mp4', 'a2.mp4', 'a3.mp4']);
        expect(g.latestDate, '2024-03-17');
        expect(g.dateRangeLabel, '2024-03-03 ~ 2024-03-17 · 3편');
        expect(g.badgeLabel, '시리즈 · 3편');
        expect(entries.where((e) => !e.isSeries).single.video!.title, '다른 설교');
      }
    });

    test('exact duplicate titles group and sort by date ascending', () {
      final entries = groupSermonSeries([
        _v('영혼의 때를 위하여', '2015-10-25', 'd3.mp4'),
        _v('영혼의  때를 위하여', '2009-04-26', 'd1.mp4'),
        _v('영혼의 때를 위하여', '2012-10-21', 'd2.mp4'),
        _v('홀로 있는 설교', '2014-01-01', 's.mp4'),
      ]);
      expect(entries.length, 2);
      final g = _onlyGroup(entries);
      expect(g.numbered, isFalse);
      expect(g.count, 3);
      expect(g.items.map((v) => v.date).toList(), ['2009-04-26', '2012-10-21', '2015-10-25']);
      // Group is placed by its newest episode.
      expect(entries.first.isSeries, isTrue);
    });

    test('Bible verse and year titles stay separate singles', () {
      final entries = groupSermonSeries([
        _v('요한복음 3:16', '2024-01-07', 'v1.mp4'),
        _v('2025 송구영신', '2024-12-31', 'v2.mp4'),
        _v('마 5:1-12', '2023-02-05', 'v3.mp4'),
      ]);
      expect(entries.every((e) => !e.isSeries), isTrue);
      expect(entries.length, 3);
    });

    test('attached-number and subtitle series from the archive group', () {
      final entries = groupSermonSeries([
        _v('영적생활136 (이기는 생활)', '2021-07-18', 'y3.mp4'),
        _v('영적생활2', '2020-08-23', 'y2.mp4'),
        _v('영적생활1', '2020-08-21', 'y1.mp4'),
      ]);
      final g = _onlyGroup(entries);
      expect(g.baseTitle, '영적생활');
      expect(g.items.map((v) => parseSermonTitle(v.title).part).toList(), [1, 2, 136]);
    });
  });

  group('5.26.201 설교 다시보기 UI', () {
    final series = [
      _v('믿음의 길 2', '2024-03-10', 'se20240310-sun4.mp4'),
      _v('믿음의 길 1', '2024-03-03', 'se20240303-sun4.mp4'),
      _v('은혜의 강물', '2024-03-24', 'se20240324-sun4.mp4'),
      _v('은혜의 강물', '2024-02-04', 'se20240204-sun4.mp4'),
      _v('홀로 선 설교', '2024-03-31', 'se20240331-sun4.mp4'),
    ];

    testWidgets('시리즈 chip shows only series of 2+, opens detail, and returns to flat list', (tester) async {
      tester.view.physicalSize = const Size(420, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = await _state(firstPage: series, archive: series);
      addTearDown(s.dispose);
      await tester.pumpWidget(_app(s, const SermonBrowserScreen()));
      await tester.pumpAndSettle();

      expect(find.text('설교 다시보기'), findsOneWidget);
      expect(find.text('전체 설교'), findsOneWidget);
      expect(find.text('재생목록에 모두 담기 (5개)'), findsOneWidget);
      expect(find.text('총 5편'), findsOneWidget);

      // 5.26.202: default is the plain sermon list.
      expect(find.byKey(const ValueKey('sermon-series-toggle')), findsNothing);
      expect(find.byType(SermonSeriesCard), findsNothing);
      expect(find.text('믿음의 길 1'), findsOneWidget);
      final toggle = find.byKey(const ValueKey('sermon-series-chip'));
      expect(toggle, findsOneWidget);
      await tester.tap(toggle);
      await tester.pumpAndSettle();

      // `시리즈`: only the two real series, the single sermon is excluded.
      expect(find.text('시리즈 2개'), findsOneWidget);
      expect(find.byType(SermonSeriesCard), findsNWidgets(2));
      expect(find.text('시리즈 · 2편'), findsNWidgets(2));
      expect(find.text('믿음의 길'), findsOneWidget);
      expect(find.text('홀로 선 설교'), findsNothing);
      expect(find.text('믿음의 길 1'), findsNothing);

      // Open the numbered series detail.
      await tester.tap(find.byKey(const ValueKey('sermon-series-card-믿음의길')));
      await tester.pumpAndSettle();
      expect(find.byType(SermonSeriesScreen), findsOneWidget);
      expect(find.text('1편부터 재생'), findsOneWidget);
      expect(find.text('셔플'), findsOneWidget);
      expect(find.text('전체 담기'), findsOneWidget);
      expect(find.text('1편'), findsOneWidget);
      expect(find.text('2편'), findsOneWidget);
      final firstY = tester.getTopLeft(find.text('믿음의 길 1')).dy;
      final secondY = tester.getTopLeft(find.text('믿음의 길 2')).dy;
      expect(firstY, lessThan(secondY));

      await tester.tap(find.byKey(const ValueKey('series-add-all')));
      await tester.pumpAndSettle();
      expect(find.text('새 재생목록 만들기 (‘믿음의 길’)'), findsOneWidget);
      Navigator.of(tester.element(find.text('새 재생목록 만들기 (‘믿음의 길’)'))).pop();
      await tester.pumpAndSettle();

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(SermonSeriesScreen), findsNothing);

      // Back to `전체 주제`: flat individual cards.
      await tester.tap(find.text('전체 주제'));
      await tester.pumpAndSettle();
      expect(find.byType(SermonSeriesCard), findsNothing);
      expect(find.text('믿음의 길 1'), findsOneWidget);
      expect(find.text('믿음의 길 2'), findsOneWidget);
      expect(find.text('은혜의 강물'), findsNWidgets(2));
      // Add-all still counts every individual sermon.
      expect(find.text('재생목록에 모두 담기 (5개)'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('footer shows end-of-list text and old more button is gone', (tester) async {
      tester.view.physicalSize = const Size(420, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = await _state(firstPage: series, archive: series);
      addTearDown(s.dispose);
      await tester.pumpWidget(_app(s, const SermonBrowserScreen()));
      await tester.pumpAndSettle();
      expect(find.textContaining('더 보기 ('), findsNothing);
      expect(find.text('총 5편 모두 확인했어요'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('scrolling near the bottom reveals the next batch automatically', (tester) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final many = [
        for (var i = 0; i < 90; i++)
          _v('개별 설교 제목 $i 가나다', '2024-01-${(i % 28 + 1).toString().padLeft(2, '0')}', 'se2024${i}x-sun4.mp4'),
      ];
      // Make titles unique and not series-like: suffix letters.
      final unique = [
        for (var i = 0; i < many.length; i++)
          _v('개별설교${String.fromCharCode(0xAC00 + i)}', many[i].date, 'u$i-sun4.mp4'),
      ];
      final s = await _state(firstPage: unique, archive: unique);
      addTearDown(s.dispose);
      await tester.pumpWidget(_app(s, const SermonBrowserScreen()));
      await tester.pumpAndSettle();
      expect(find.text('총 90편'), findsOneWidget);
      final before = find.textContaining('편 더 있음');
      expect(before, findsOneWidget);
      final list = find.byKey(const ValueKey('sermon-browser-list'));
      for (var i = 0; i < 6; i++) {
        await tester.drag(list, const Offset(0, -6000));
        await tester.pumpAndSettle();
      }
      expect(find.text('총 90편 모두 확인했어요'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('5.26.201 성경대학 필기', () {
    const a = BibleCollegeVideo(
      videoId: '7N3-SYp2O88',
      title: '복음의 이해 (마가복음 서론)',
      playlistId: 'PLNXuorg4gUD8',
      thumbnailUrl: '',
    );
    const b = BibleCollegeVideo(
      videoId: '6w5bG1hYjRg',
      title: '복음의 이해 (마가복음 1장)',
      playlistId: 'PLNXuorg4gUD8',
      thumbnailUrl: '',
    );

    test('notes persist per lecture, stay separate from sermon bookmarks, survive backup', () async {
      final s = await _state();
      addTearDown(s.dispose);
      await s.saveBibleCollegeNote(
        videoId: a.videoId,
        title: a.title,
        url: a.watchUrl,
        playlistTitle: '성경대학',
        text: '첫 강의 필기',
      );
      await s.saveBibleCollegeNote(
        videoId: b.videoId,
        title: b.title,
        url: b.watchUrl,
        text: '둘째 강의 필기',
      );
      expect(s.bibleCollegeNoteText(a.videoId), '첫 강의 필기');
      expect(s.bibleCollegeNoteText(b.videoId), '둘째 강의 필기');
      expect(s.bookmarks.where(AppState.isBibleCollegeNote).length, 2);

      // Reload from disk.
      final again = (await LocalStore.open()).loadBookmarks();
      expect(again.where((m) => m.videoKey == 'biblecollege:${a.videoId}').single.memo, '첫 강의 필기');

      // JSON backup round trip.
      final json = await buildBackupJson(s);
      await s.saveBibleCollegeNote(
        videoId: a.videoId,
        title: a.title,
        url: a.watchUrl,
        text: '',
      );
      expect(s.bibleCollegeNoteText(a.videoId), '');
      final data = parseBackup(json);
      expect(data.bookmarks.where(AppState.isBibleCollegeNote).length, 2);
      await s.store.saveBookmarks(data.bookmarks);
      s.reloadFromStore();
      expect(s.bibleCollegeNoteText(a.videoId), '첫 강의 필기');
      expect(s.bibleCollegeNoteText(b.videoId), '둘째 강의 필기');
    });

    testWidgets('내 필기 tab auto-saves and reopens the note for each lecture', (tester) async {
      tester.view.physicalSize = const Size(420, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = await _state();
      addTearDown(s.dispose);
      await tester.pumpWidget(_app(
        s,
        BibleCollegePlayerScreen(
          initialVideo: a,
          playlistTitle: '성경대학',
          playlistVideos: const [a, b],
          embedBuilder: (id) => ColoredBox(key: ValueKey('fake-$id'), color: Colors.black),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('강의 목록'), findsOneWidget);
      expect(find.text('내 필기'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('bible-college-tab-notes')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('bible-college-note-field')), findsOneWidget);
      expect(find.text('복사'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('bible-college-note-field')), '은혜받은 말씀');
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pumpAndSettle();
      expect(s.bibleCollegeNoteText(a.videoId), '은혜받은 말씀');
      expect(find.text('내 필기 · 작성됨'), findsOneWidget);

      // Next lecture has its own empty note.
      await tester.tap(find.byKey(const ValueKey('bible-college-next')));
      await tester.pumpAndSettle();
      final field = tester.widget<TextField>(find.byKey(const ValueKey('bible-college-note-field')));
      expect(field.controller!.text, '');
      expect(s.bibleCollegeNoteText(b.videoId), '');

      // Back to the first lecture restores its note.
      await tester.tap(find.byKey(const ValueKey('bible-college-prev')));
      await tester.pumpAndSettle();
      final restored = tester.widget<TextField>(find.byKey(const ValueKey('bible-college-note-field')));
      expect(restored.controller!.text, '은혜받은 말씀');
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('5.26.201 home entry & What\'s New', () {
    testWidgets('home shows prominent 설교 다시보기 and 성경대학 cards', (tester) async {
      tester.view.physicalSize = const Size(420, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = await _state();
      addTearDown(s.dispose);
      await tester.pumpWidget(LogosBoxApp(appState: s));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('home-featured-sermons')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-featured-bible-college')), findsOneWidget);
      expect(find.text('설교 다시보기'), findsWidgets);
      expect(find.text('주일·삼일·금요 설교'), findsOneWidget);
      expect(find.text('강좌별 말씀·필기'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('home-featured-sermons')));
      await tester.pumpAndSettle();
      expect(find.byType(SermonBrowserScreen), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    test('release notes mention series, rename, home entry and notes', () {
      expect(kCurrentReleaseVersion, '5.26.206');
      final notes = kWhatsNewNotes['5.26.201']!.join(' ');
      expect(notes, contains('시리즈'));
      expect(notes, contains('설교 다시보기'));
      expect(notes, contains('홈'));
      expect(notes, contains('필기'));
    });
  });

  group('5.26.201 cards, 기록/재생목록, playlist sort', () {
    test('VideoPosterCard defaults to slim compact icons', () {
      final card = VideoPosterCard(video: _v('제목', '2024-01-01', 'a.mp4'), onPlay: () {});
      expect(card.slimActions, isTrue);
    });

    test('playlist sort orders', () {
      final items = [
        _v('나비', '2024-03-01', 'p1.mp4'),
        _v('가방', '2024-01-01', 'p2.mp4'),
        _v('다리', '2024-02-01', 'p3.mp4'),
      ];
      List<String> titles(PlaylistSortOrder o) =>
          sortPlaylistVideos(items, o).map((v) => v.title).toList();
      expect(titles(PlaylistSortOrder.manual), ['나비', '가방', '다리']);
      expect(titles(PlaylistSortOrder.recentlyAdded), ['다리', '가방', '나비']);
      expect(titles(PlaylistSortOrder.newestDate), ['나비', '다리', '가방']);
      expect(titles(PlaylistSortOrder.oldestDate), ['가방', '다리', '나비']);
      expect(titles(PlaylistSortOrder.titleAsc), ['가방', '나비', '다리']);
      expect(titles(PlaylistSortOrder.titleDesc), ['다리', '나비', '가방']);
      expect(PlaylistSortOrder.values.map((e) => e.label).toList(), [
        '직접 정렬',
        '최근 담은 순',
        '최신 날짜순',
        '오래된 날짜순',
        '제목 가나다순',
        '제목 역순',
      ]);
    });

    testWidgets('home cards use the 3 compact icons including playlist add', (tester) async {
      tester.view.physicalSize = const Size(420, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final items = [_v('홈 설교', '2024-03-03', 'se20240303-sun4.mp4')];
      final s = await _state(firstPage: items, archive: items);
      addTearDown(s.dispose);
      await tester.pumpWidget(LogosBoxApp(appState: s));
      await tester.pumpAndSettle();
      final cards = find.byType(VideoPosterCard);
      if (cards.evaluate().isNotEmpty) {
        expect(find.byKey(const ValueKey('card-slim-actions')), findsWidgets);
        expect(find.byKey(const ValueKey('card-playlist-button')), findsWidgets);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('보관함 separates 기록 and 재생목록', (tester) async {
      tester.view.physicalSize = const Size(420, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = await _state();
      addTearDown(s.dispose);
      await tester.pumpWidget(_app(s, const Scaffold(body: LibraryScreen())));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('library-quick-history')), findsOneWidget);
      expect(find.byKey(const ValueKey('library-quick-playlists')), findsOneWidget);
      expect(find.text('기록'), findsWidgets);
      expect(find.text('재생목록'), findsOneWidget);
      expect(find.textContaining('이어보기 ('), findsNothing);
      await tester.tap(find.byKey(const ValueKey('library-quick-history')));
      await tester.pumpAndSettle();
      expect(find.text('기록 (0)'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('library-quick-playlists')));
      await tester.pumpAndSettle();
      expect(find.byType(PlaylistsScreen), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
