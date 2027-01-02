import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/screens/bible_sermon_finder_screen.dart';
import 'package:logosbox_app/screens/library_screen.dart';
import 'package:logosbox_app/screens/playlist_share_sheet.dart';
import 'package:logosbox_app/screens/praise_hub_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/auto_download_service.dart';
import 'package:logosbox_app/services/calendar_bridge_210.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/services/timestamp_note_service.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:logosbox_app/widgets/whats_new_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _v1 = VideoItem(
  title: '주일 2부 예배 - 로마서 8장 믿음의 역사',
  date: '2026-12-14',
  url: 'https://cdn.yonsei.or.kr/101.mp4',
  seq: '101',
  category: '예배',
);
const _v2 = VideoItem(
  title: '수요 예배 - 기도의 능력',
  date: '2026-12-16',
  url: 'https://cdn.yonsei.or.kr/103.mp4',
  seq: '103',
  category: '예배',
);

Future<AppState> _state() async {
  SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true});
  final store = await LocalStore.open();
  final client = MockClient((req) async => http.Response('Not found', 404));
  return AppState(
    store: store,
    api: ChurchApi(client: client),
    guideApi: ChurchGuideApi(client: client),
    playback: PlaybackController(store: store),
  );
}

Widget _app(AppState state, Widget home) => AppStateScope(
      state: state,
      child: MaterialApp(theme: LogosTheme.build(Brightness.light), home: home),
    );

void _size(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    TimestampNoteService.instance.resetForTest();
  });

  group('5.26.210 timestamp notes', () {
    test('add, edit, delete and persist positionMs in SharedPreferences', () async {
      SharedPreferences.setMockInitialValues({});
      final svc = TimestampNoteService.instance;
      await svc.load(force: true);
      expect(svc.notes, isEmpty);

      final a = await svc.add(_v1, 754000, memo: '은혜받은 구절');
      final b = await svc.add(_v1, 12000, memo: '도입');
      expect(a.positionMs, 754000);
      expect(svc.notes.length, 2);
      expect(svc.notesFor(_v1).map((n) => n.positionMs), [12000, 754000]);

      await svc.updateMemo(a.id, '수정한 메모');
      expect(svc.notes.firstWhere((n) => n.id == a.id).memo, '수정한 메모');

      final prefs = await SharedPreferences.getInstance();
      final stored = jsonDecode(prefs.getString(TimestampNoteService.prefsKey)!) as List;
      expect(stored.length, 2);

      svc.resetForTest();
      await svc.load();
      expect(svc.notes.length, 2);
      expect(svc.notes.firstWhere((n) => n.id == a.id).memo, '수정한 메모');
      expect(svc.notes.firstWhere((n) => n.id == a.id).video.url, _v1.url);

      await svc.remove(b.id);
      expect(svc.notes.map((n) => n.id), [a.id]);
      svc.resetForTest();
      await svc.load();
      expect(svc.notes.length, 1);
    });

    test('negative position is clamped to 0', () async {
      SharedPreferences.setMockInitialValues({});
      final svc = TimestampNoteService.instance;
      await svc.load(force: true);
      final n = await svc.add(_v2, -5);
      expect(n.positionMs, 0);
    });
  });

  group('5.26.210 Bible 66 books', () {
    test('39 Old Testament + 27 New Testament books with abbreviations', () {
      expect(kBibleBooks.length, 66);
      expect(kBibleBooks.where((b) => b.oldTestament).length, 39);
      expect(kBibleBooks.where((b) => !b.oldTestament).length, 27);
      expect(kBibleBooks.map((b) => b.name).toSet().length, 66);
      expect(kBibleBooks.first.name, '창세기');
      expect(kBibleBooks.last.name, '요한계시록');
      expect(kBibleBooks.every((b) => b.abbr.isNotEmpty), isTrue);
    });

    test('title matching by full name, abbreviation + chapter', () {
      final romans = kBibleBooks.firstWhere((b) => b.name == '로마서');
      expect(titleMentionsBibleBook('주일설교 로마서 8장 성령의 법', romans), isTrue);
      expect(titleMentionsBibleBook('롬 8:28 모든 것이 합력하여', romans), isTrue);
      expect(titleMentionsBibleBook('롬8장', romans), isTrue);
      expect(titleMentionsBibleBook('수요예배 기도의 능력', romans), isFalse);
      expect(titleMentionsBibleBook('로마서 8장', romans, chapter: 8), isTrue);
      expect(titleMentionsBibleBook('로마서 8장', romans, chapter: 1), isFalse);
      expect(titleMentionsBibleBook('로마서 12장', romans, chapter: 1), isFalse);
      expect(chapterInTitle('로마서 8장 성령', romans), 8);
    });

    testWidgets('tabs, abbreviation search and selecting a book lists sermons', (tester) async {
      _size(tester, const Size(412, 900));
      final state = await _state();
      final queries = <String>[];
      await tester.pumpWidget(_app(
        state,
        BibleSermonFinderScreen(search: (q) async {
          queries.add(q);
          return const [
            _v1,
            _v2,
            VideoItem(title: '로마서 12장 산 제사', date: '2026-12-01', url: 'https://cdn.yonsei.or.kr/90.mp4'),
          ];
        }),
      ));
      await _settle(tester);
      expect(find.byKey(const ValueKey('bible-two-pane')), findsNothing);
      expect(find.byKey(const ValueKey('bible-book-창세기')), findsOneWidget);
      expect(find.byKey(const ValueKey('bible-book-로마서')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('bible-tab-new')));
      await _settle(tester);
      expect(find.byKey(const ValueKey('bible-book-로마서')), findsOneWidget);
      expect(find.byKey(const ValueKey('bible-book-창세기')), findsNothing);

      await tester.enterText(find.byKey(const ValueKey('bible-book-search')), '롬');
      await _settle(tester);
      expect(find.byKey(const ValueKey('bible-book-로마서')), findsOneWidget);
      expect(find.byKey(const ValueKey('bible-book-마태복음')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('bible-book-로마서')));
      await _settle(tester);
      expect(queries, contains('로마서'));
      expect(find.byKey(const ValueKey('bible-result-list')), findsOneWidget);
      expect(find.text(_v1.title), findsOneWidget);
      expect(find.text('로마서 12장 산 제사'), findsOneWidget);
      expect(find.text(_v2.title), findsNothing);

      await tester.tap(find.byKey(const ValueKey('bible-chapter-8')));
      await _settle(tester);
      expect(find.text(_v1.title), findsOneWidget);
      expect(find.text('로마서 12장 산 제사'), findsNothing);
      expect(tester.takeException(), isNull);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('wide screens (>= 900dp) show books and sermons side by side', (tester) async {
      _size(tester, const Size(1200, 800));
      final state = await _state();
      await tester.pumpWidget(_app(state, BibleSermonFinderScreen(search: (_) async => const [_v1])));
      await _settle(tester);
      expect(find.byKey(const ValueKey('bible-two-pane')), findsOneWidget);
      expect(find.byKey(const ValueKey('bible-book-grid')), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });
  });

  group('5.26.210 playlist share and import', () {
    test('deep link round trip keeps name and videos', () {
      final link = PlaylistShareCodec.deepLink('아침 묵상', const [_v1, _v2]);
      expect(link, startsWith('logoson://playlist?d='));
      final parsed = PlaylistShareCodec.parse(link);
      expect(parsed, isNotNull);
      expect(parsed!.name, '아침 묵상');
      expect(parsed.videos.map((v) => v.url), [_v1.url, _v2.url]);
      expect(parsed.videos.first.seq, '101');
      expect(parsed.videos.first.title, _v1.title);

      final text = PlaylistShareCodec.shareText('아침 묵상', const [_v1, _v2]);
      expect(text, contains(link));
      expect(text, contains('1. ${_v1.title}'));
      final fromText = PlaylistShareCodec.parse(text);
      expect(fromText!.videos.length, 2);
      expect(PlaylistShareCodec.parse('그냥 글'), isNull);
      expect(PlaylistShareCodec.parse(''), isNull);
    });

    test('QR matrix is generated with finder patterns and valid size', () {
      final link = PlaylistShareCodec.deepLink('아침 묵상', const [_v1, _v2]);
      final qr = QrCode210.encode(link);
      expect(qr, isNotNull);
      expect(qr!.size, qr.version * 4 + 17);
      expect(qr.version, inInclusiveRange(1, 20));
      for (final (ox, oy) in [(0, 0), (qr.size - 7, 0), (0, qr.size - 7)]) {
        expect(qr.modules[oy][ox], isTrue);
        expect(qr.modules[oy + 1][ox + 1], isFalse);
        expect(qr.modules[oy + 3][ox + 3], isTrue);
      }
      expect(qr.modules[6][8], isTrue); // timing pattern
      final small = QrCode210.encode('logoson://playlist?d=abc')!;
      expect(small.version, inInclusiveRange(1, 2));
      expect(QrCode210.encode('a' * 2000), isNull);
    });

    testWidgets('share sheet shows link, copy and QR toggle', (tester) async {
      _size(tester, const Size(412, 900));
      final state = await _state();
      final playlist = UserPlaylist(id: 'p1', name: '아침 묵상', videos: const [_v1, _v2], createdAtMs: 1);
      await tester.pumpWidget(_app(
        state,
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showPlaylistShareSheet(context, playlist),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await _settle(tester);
      expect(find.byKey(const ValueKey('playlist-share-sheet')), findsOneWidget);
      expect(find.byKey(const ValueKey('playlist-share-link')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('playlist-share-qr-toggle')));
      await _settle(tester);
      expect(find.byKey(const ValueKey('playlist-qr')), findsOneWidget);
      expect(tester.takeException(), isNull);
      debugDefaultTargetPlatformOverride = null;
    });
  });

  group('5.26.210 Wi-Fi auto download', () {
    test('default OFF, direct input range, persisted', () async {
      SharedPreferences.setMockInitialValues({});
      final svc = AutoDownloadService.instance;
      await svc.load();
      expect(svc.enabled, isFalse);
      expect(svc.maxKeep, AutoDownloadService.defaultMaxKeep);
      expect(await svc.setMaxKeep('12'), isTrue);
      expect(svc.maxKeep, 12);
      expect(await svc.setMaxKeep('0'), isFalse);
      expect(await svc.setMaxKeep('abc'), isFalse);
      expect(await svc.setMaxKeep('1000'), isFalse);
      expect(svc.maxKeep, 12);
      await svc.setEnabled(true);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(AutoDownloadService.enabledKey), isTrue);
      expect(prefs.getInt(AutoDownloadService.maxKeepKey), 12);
      await svc.setEnabled(false);
    });

    test('does nothing while disabled or inside widget tests', () async {
      SharedPreferences.setMockInitialValues({});
      final svc = AutoDownloadService.instance;
      await svc.load();
      final state = await _state();
      expect(AutoDownloadService.inFlutterTest, isTrue);
      expect(await svc.runIfDue(api: state.api, bridge: state.nativeBridge), 0);
      await svc.setEnabled(true);
      expect(await svc.runIfDue(api: state.api, bridge: state.nativeBridge), 0);
      await svc.setEnabled(false);
    });

    test('candidate selection skips saved/queued and respects max keep', () {
      const a = VideoItem(title: '주일예배 설교 A', date: '', url: 'u1');
      const b = VideoItem(title: '주일예배 설교 B', date: '', url: 'u2');
      const c = VideoItem(title: '주일예배 설교 C', date: '', url: 'u3');
      final picks = AutoDownloadService.pickCandidates(
        latest: const [a, b, c],
        savedNames: {'주일예배 설교 a.mp4'},
        queuedTitles: {'주일예배 설교 b'},
        alreadyAutoDownloaded: 0,
        maxKeep: 5,
      );
      expect(picks.map((v) => v.url), ['u3']);
      final none = AutoDownloadService.pickCandidates(
        latest: const [a, b, c],
        savedNames: {},
        queuedTitles: {},
        alreadyAutoDownloaded: 2,
        maxKeep: 2,
      );
      expect(none, isEmpty);
    });
  });

  group('5.26.210 calendar helper', () {
    test('parses worship times and weekdays', () {
      final now = DateTime(2026, 12, 27, 8); // Sunday
      final sunday = CalendarBridge210.nextOccurrence('오전 11:00', now: now, weekday: DateTime.sunday);
      expect(sunday, DateTime(2026, 12, 27, 11));
      final evening = CalendarBridge210.nextOccurrence('오후 7:30', now: now, weekday: DateTime.wednesday);
      expect(evening, DateTime(2026, 12, 30, 19, 30));
      expect(CalendarBridge210.nextOccurrence('시간 미정', now: now), isNull);
      expect(CalendarBridge210.weekdayFromGroup('주일예배'), DateTime.sunday);
      expect(CalendarBridge210.weekdayFromGroup('삼일예배'), DateTime.wednesday);
    });
  });

  group('5.26.210 two-pane layout', () {
    testWidgets('library stays single column below 900dp and splits at >= 900dp', (tester) async {
      _size(tester, const Size(800, 900));
      var state = await _state();
      await tester.pumpWidget(_app(state, const Scaffold(body: LibraryScreen())));
      await _settle(tester);
      expect(find.byKey(const ValueKey('library-two-pane')), findsNothing);
      // 5.26.215 (P0-3): timestamp notes & bible 66 live in the top ⋮ menu.
      expect(find.byKey(const ValueKey('library-more-menu')), findsOneWidget);

      _size(tester, const Size(1100, 800));
      state = await _state();
      await tester.pumpWidget(_app(state, const Scaffold(body: LibraryScreen())));
      await _settle(tester);
      expect(find.byKey(const ValueKey('library-two-pane')), findsOneWidget);
      expect(tester.takeException(), isNull);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('praise hub splits only at >= 900dp', (tester) async {
      Future<List<YbsVideo>> loader(String code) async => [
            YbsVideo(title: '찬양 $code', pageUrl: 'https://ybs.example/$code', thumbnail: '', date: ''),
          ];
      _size(tester, const Size(800, 900));
      var state = await _state();
      await tester.pumpWidget(_app(state, PraiseHubScreen(loader: loader)));
      await _settle(tester);
      expect(find.byKey(const ValueKey('praise-two-pane')), findsNothing);
      expect(find.byKey(const ValueKey('praise-list')), findsOneWidget);

      _size(tester, const Size(1000, 800));
      state = await _state();
      await tester.pumpWidget(_app(state, PraiseHubScreen(loader: loader)));
      await _settle(tester);
      expect(find.byKey(const ValueKey('praise-two-pane')), findsOneWidget);
      await tester.tap(find.descendant(of: find.byKey(const ValueKey('praise-list')), matching: find.byType(InkWell)).first);
      await _settle(tester);
      expect(find.byKey(const ValueKey('praise-detail-pane')), findsOneWidget);
      expect(tester.takeException(), isNull);
      debugDefaultTargetPlatformOverride = null;
    });
  });

  group('5.26.210 version', () {
    test('release is 5.26.210 (11068) with notes; wear unchanged', () {
      expect(kCurrentReleaseVersion, '5.26.229');
      expect(kWhatsNewNotes['5.26.210'], isNotEmpty);
      expect(kWhatsNewNotes['5.26.210']!.join(' '), contains('타임스탬프 메모'));
      expect(kWhatsNewNotes['5.26.210']!.join(' '), contains('성경 66권'));
      expect(File('pubspec.yaml').readAsStringSync(), contains('version: 5.26.229+11086'));
      final props = File('../church-tv-mod/logosbox_version.properties').readAsStringSync();
      expect(props, contains('versionCode=11086'));
      expect(props, contains('versionName=5.26.229'));
      expect(props, contains('wearVersionName=5.26.27'));
      expect(whatsNewVersionsSince('5.26.209'), ['5.26.229', '5.26.228', '5.26.227', '5.26.226', '5.26.225', '5.26.224', '5.26.223', '5.26.222', '5.26.221', '5.26.220', '5.26.219', '5.26.218', '5.26.217', '5.26.216', '5.26.215', '5.26.214', '5.26.213', '5.26.211', '5.26.210']);
    });
  });
}
