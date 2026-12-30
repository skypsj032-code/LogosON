import 'dart:convert';

import 'package:flutter/rendering.dart';
import 'package:logosbox_app/screens/bible_college_player_screen.dart';
import 'package:logosbox_app/screens/church_guide_screen.dart';
import 'package:logosbox_app/screens/library_screen.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:logosbox_app/widgets/church_youtube_section.dart';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/screens/home_screen.dart';
import 'package:logosbox_app/screens/more_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/native_bridge.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:logosbox_app/app.dart';

class _TestBridge extends NativeBridge {
  _TestBridge();

  final List<Map<Object?, Object?>> recordings = const [];
  int importFolderCalls = 0;

  @override
  Future<NativeCapabilities> getCapabilities() async => const NativeCapabilities(
        platform: 'android',
        sdkInt: 35,
        supportsPip: true,
        supportsBackgroundRecording: true,
        supportsWearSync: true,
        engineStage: 'phase2',
      );

  @override
  Future<PlaybackSettings> getPlaybackSettings() async =>
      const PlaybackSettings(usageStatsSend: false, liveWait: false);

  @override
  Future<String> getAppVersion() async => '5.26.221';

  @override
  Future<List<Map<Object?, Object?>>?> listRecordings() async => recordings;

  @override
  Future<int?> importSavedMedia({bool folder = false}) async {
    if (folder) importFolderCalls++;
    return 1;
  }
}

class _FakeChurchApi extends ChurchApi {
  _FakeChurchApi({required this.liveOpen})
      : super(client: MockClient((_) async => http.Response('[]', 200)));

  final bool liveOpen;

  @override
  Future<LiveStatus> fetchLiveStatus() async => LiveStatus(
        open: liveOpen,
        url: liveOpen ? 'https://cdn.example.com/live.m3u8' : '',
        message: liveOpen
            ? '주일예배 실시간 방송'
            : '월,화,수,목,금,토 (09:00 ~ 13:30) 매일 오전기도모임',
      );

  @override
  Future<HomeFeedData> fetchHomeFeed() async => const HomeFeedData(sections: []);
}

class _FakeGuideApi extends ChurchGuideApi {
  _FakeGuideApi() : super(client: MockClient((_) async => http.Response('', 200)));

  @override
  Future<GuidePage> bulletins(int page) async =>
      const GuidePage(entries: [], hasMore: false);

  @override
  Future<GuidePage> news(int page) async =>
      const GuidePage(entries: [], hasMore: false);

  @override
  Future<List<GuideEntry>> recentNewspaper(int limit) async => const [];
}

void _mockChannels() {
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  for (final name in [
    'com.church.logosbox/native_engine',
    'logoson/live-engine',
    'logoson/deep-link',
    'logoson/updater',
    'logoson/media-session',
    'logoson/auto-download',
    'logoson/saved-media',
    'logoson/church-updates',
    'logoson/worship-reminder',
    'logoson/drive-sync',
  ]) {
    messenger.setMockMethodCallHandler(MethodChannel(name), (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(MethodChannel(name), null));
  }
}

Finder _tab(String label) => find.descendant(
      of: find.byKey(const ValueKey('tab-sliding-pill')),
      matching: find.text(label),
    );

int _selected(WidgetTester tester) => tester
    .widget<NavigationBar>(find.byKey(const ValueKey('tab-sliding-pill')))
    .selectedIndex;

Future<void> _tapTab(WidgetTester tester, String label) async {
  await tester.tap(_tab(label));
  await tester.pumpAndSettle();
}


class _Guide extends _FakeGuideApi {
  final body = List.generate(
    80,
    (i) => '본문 $i 하나님께서 세상을 이처럼 사랑하사 독생자를 주셨으니',
  ).join(' ');

  List<GuideEntry> get entries => [
        for (var i = 0; i < 30; i++)
          GuideEntry(
            id: '$i',
            title: '게시물 번호 $i',
            date: '2026-12-20',
            url: 'https://news.yonsei.or.kr/article/$i',
          ),
      ];

  @override
  Future<GuidePage> bulletins(int page) async =>
      GuidePage(entries: entries, hasMore: false);

  @override
  Future<GuidePage> news(int page) async =>
      GuidePage(entries: entries, hasMore: false);

  @override
  Future<GuidePage> newspaper(NewspaperSection section, int page) async =>
      GuidePage(entries: entries, hasMore: false);

  @override
  Future<String> issue(String id) async => body;

  @override
  Future<List<ArticlePiece>> newspaperPieces(String url) async =>
      [ArticlePiece(text: body)];

  @override
  Future<String> newspaperExcerpt(GuideEntry article) async => '';
}

Future<AppState> _make(WidgetTester tester, {_Guide? guide, double width = 390}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 800);
  addTearDown(tester.view.reset);
  _mockChannels();
  SharedPreferences.setMockInitialValues({
    'logoson.phone_options_imported_v1': true,
    'logoson.whats_new_seen_version': '5.26.221',
    'logoson.app_guide_seen': true,
  });
  final store = await LocalStore.open();
  final state = AppState(
    store: store,
    api: _FakeChurchApi(liveOpen: false),
    guideApi: guide ?? _Guide(),
    playback: PlaybackController(store: store, enableVideoPlugin: false),
    nativeBridge: _TestBridge(),
  );
  await state.initCapabilities();
  addTearDown(state.dispose);
  return state;
}

Widget _wrap(AppState state, Widget home) => AppStateScope(
      state: state,
      child: MaterialApp(
        theme: LogosTheme.build(Brightness.light),
        home: home,
      ),
    );

String _entry(String id, String title, String published) =>
    [
      '<entry><yt:videoId>$id</yt:videoId><title>$title</title>',
      '<published>$published</published>',
      '<media:group><media:title>$title</media:title></media:group></entry>',
    ].join();

final _rss = [
  '<feed><title>연세중앙교회</title><published>2013-07-17T02:08:17+00:00</published>',
  _entry('aaaaaaaaaaa', '[예배찬양] 나를 사랑하신 하나님 2026-12-27 [연세중앙교회]', '2026-12-30T06:33:14+00:00'),
  _entry('bbbbbbbbbbb', '[주일예배] 믿음으로 사는 삶 2026-12-27 [연세중앙교회]', '2026-12-29T06:33:14+00:00'),
  _entry('ccccccccccc', '[절기행사] 성탄 축하 모임 2026-12-25', '2026-12-28T06:33:14+00:00'),
  _entry('ddddddddddd', '[설교] 중복된 설교 &amp; 말씀 2026-12-20', '2026-12-27T06:33:14+00:00'),
  '</feed>',
].join();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final section in [ChurchGuideSection.bulletins, ChurchGuideSection.newspaper]) {
    testWidgets('A: ${section.name} 본문에서 세로 스크롤되고 길게 눌러 선택할 수 있다',
        (tester) async {
      final guide = _Guide();
      final state = await _make(tester, guide: guide);
      await tester.pumpWidget(_wrap(state, ChurchGuideScreen(section: section)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('게시물 번호 0'));
      await tester.pumpAndSettle();

      final article = find.byKey(ValueKey<String>(
          'church-guide-article-0-${guide.entries.first.url}'));
      expect(article, findsOneWidget);
      final scrollable = find.descendant(of: article, matching: find.byType(Scrollable)).first;
      final position = tester.state<ScrollableState>(scrollable).position;
      final body = find.byType(SelectionArea);
      expect(body, findsOneWidget);

      final slow = await tester.startGesture(const Offset(180, 600));
      for (var i = 0; i < 10; i++) {
        await slow.moveBy(const Offset(0, -20));
        await tester.pump(const Duration(milliseconds: 80));
      }
      await slow.up();
      await tester.pumpAndSettle();
      expect(position.pixels, greaterThan(100));

      final afterSlow = position.pixels;
      await tester.flingFrom(const Offset(180, 600), const Offset(0, -250), 1000);
      await tester.pumpAndSettle();
      expect(position.pixels, greaterThan(afterSlow));

      position.jumpTo(0);
      await tester.pumpAndSettle();
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      final text = find.descendant(of: body, matching: find.byType(Text));
      final copyFinder = find.byType(AdaptiveTextSelectionToolbar);
      await tester.longPressAt(tester.getTopLeft(text) + const Offset(12, 12));
      await tester.pumpAndSettle();
      expect(copyFinder, findsOneWidget);
      final toolbar = tester.widget<AdaptiveTextSelectionToolbar>(copyFinder);
      final buttons = toolbar.buttonItems!;
      expect(buttons.any((b) => b.type == ContextMenuButtonType.copy), isTrue);

      final region = tester.state<SelectableRegionState>(
        find.descendant(of: body, matching: find.byType(SelectableRegion)),
      );
      buttons.firstWhere((b) => b.type == ContextMenuButtonType.copy).onPressed!();
      await tester.pumpAndSettle();
      expect(copied, isNotNull);
      expect(copied!.trim(), isNotEmpty);
      expect(guide.body, contains(copied!.trim()));
      expect(region, isNotNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('B: ${section.name} 글을 열고 돌아와도 목록 위치가 유지된다',
        (tester) async {
      final state = await _make(tester);
      await tester.pumpWidget(_wrap(state, ChurchGuideScreen(section: section)));
      await tester.pumpAndSettle();

      final list = find.byKey(PageStorageKey<String>('church-guide-list-${section.name}'));
      double offset() => tester
          .state<ScrollableState>(
              find.descendant(of: list, matching: find.byType(Scrollable)).first)
          .position
          .pixels;

      await tester.drag(list, const Offset(0, -700));
      await tester.pumpAndSettle();
      final before = offset();
      expect(before, greaterThan(300));

      final visible = find.byWidgetPredicate((w) =>
          w is Text && (w.data ?? '').startsWith('게시물 번호 '));
      Finder? target;
      for (final e in visible.evaluate()) {
        final f = find.text((e.widget as Text).data!);
        final y = tester.getCenter(f).dy;
        if (y > 250 && y < 550) {
          target = f;
          break;
        }
      }
      expect(target, isNotNull);
      await tester.tap(target!);
      await tester.pumpAndSettle();
      expect(list, findsNothing);
      final articleScroll = tester.state<ScrollableState>(find.byType(Scrollable).first);
      expect(articleScroll.position.pixels, 0);

      await tester.dragFrom(const Offset(180, 600), const Offset(0, -300));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(list, findsOneWidget);
      expect(offset(), closeTo(before, 0.5));
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('C: 시스템 뒤로가기는 현재 탭만 한 단계씩 닫는다', (tester) async {
    final state = await _make(tester);
    await tester.pumpWidget(LogosBoxApp(appState: state));
    await tester.pumpAndSettle();

    await _tapTab(tester, '더보기');
    Navigator.of(tester.element(find.byType(MoreScreen))).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('더보기 설정 화면')),
      ),
    );
    await tester.pumpAndSettle();

    await _tapTab(tester, '보관함');
    final library = Navigator.of(tester.element(find.byType(LibraryScreen)));
    for (final name in ['재생목록 화면', '재생목록 항목 화면']) {
      library.push<void>(MaterialPageRoute<void>(
        builder: (_) => Scaffold(body: Text(name)),
      ));
      await tester.pumpAndSettle();
    }
    expect(find.text('재생목록 항목 화면'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('재생목록 항목 화면'), findsNothing);
    expect(find.text('재생목록 화면'), findsOneWidget);
    expect(find.text('더보기 설정 화면', skipOffstage: false), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('재생목록 화면'), findsNothing);
    expect(find.byType(LibraryScreen), findsOneWidget);
    expect(_selected(tester), 2);

    await _tapTab(tester, '더보기');
    expect(find.text('더보기 설정 화면'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('더보기 설정 화면'), findsNothing);
    expect(find.byType(MoreScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final width in [320.0, 360.0, 390.0, 430.0]) {
    testWidgets('D: 보관함의 개수가 따로 줄바꿈되지 않는다 ($width)', (tester) async {
      final state = await _make(tester, width: width);
      await state.createPlaylist('첫째');
      await state.createPlaylist('둘째');
      await tester.pumpWidget(_wrap(state, const Scaffold(body: LibraryScreen())));
      await tester.pumpAndSettle();

      final tail = find.text('목록 · 2개');
      if (tail.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          find.text('목록 · 2개', skipOffstage: false),
          200,
          scrollable: find.byType(Scrollable).first,
        );
      }
      expect(tail, findsOneWidget);
      await tester.ensureVisible(tail);
      await tester.pumpAndSettle();
      final paragraph = tester.renderObject<RenderParagraph>(tail);
      final boxes = paragraph.getBoxesForSelection(
        const TextSelection(baseOffset: 0, extentOffset: '목록 · 2개'.length),
      );
      expect(boxes.map((b) => b.top).toSet().length, 1);
      expect(find.text('2개'), findsNothing);
      final headRect = tester.getRect(find.text('내가 만든'));
      final tailRect = tester.getRect(tail);
      expect(
        (headRect.center.dy - tailRect.center.dy).abs() < 1 ||
            tailRect.top >= headRect.bottom - 1,
        isTrue,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  test('E: 공개 RSS를 읽고 설교와 찬양을 구분한다', () async {
    Uri? requested;
    final client = MockClient((req) async {
      requested = req.url;
      expect(req.headers.containsKey('authorization'), isFalse);
      return http.Response.bytes(utf8.encode(_rss), 200);
    });
    final videos = await ChurchYoutubeFeed.fetch(client: client);
    expect(
      requested.toString(),
      'https://www.youtube.com/feeds/videos.xml?channel_id=UCxpCUGw1ESBlYWrI57RqoGg',
    );
    expect(videos.length, 4);
    expect(videos.map((v) => v.kind).toList(), [
      ChurchYoutubeKind.praise,
      ChurchYoutubeKind.sermon,
      ChurchYoutubeKind.other,
      ChurchYoutubeKind.sermon,
    ]);
    expect(
      ChurchYoutubeFeed.classify('[주일5부 감사찬양 기도예배] 주여 나를 생각하소서'),
      ChurchYoutubeKind.praise,
    );
    expect(ChurchYoutubeFeed.classify('[절기행사] 성탄 감사 찬양'), ChurchYoutubeKind.praise);
    expect(ChurchYoutubeFeed.classify('[YBS뉴스] 둘째주'), ChurchYoutubeKind.other);
    expect(videos.first.date, '2026-12-27');
    expect(videos.last.cleanTitle, '중복된 설교 & 말씀');
    expect(videos.first.video.watchUrl, 'https://www.youtube.com/watch?v=aaaaaaaaaaa');

    final many = StringBuffer('<feed>');
    for (var i = 0; i < 20; i++) {
      many.write(_entry('video${i.toString().padLeft(6, '0')}', '[설교] 영상 $i',
          '2026-12-30T06:33:14+00:00'));
    }
    many.write('</feed>');
    expect(ChurchYoutubeFeed.parse(many.toString()).length, 15);

    final deduped = ChurchYoutubeFeed.dedupe(videos, const [
      VideoItem(title: '중복된 설교 & 말씀', date: '2026-12-20', url: 'https://example.org/1'),
      VideoItem(title: '믿음으로 사는 삶', date: '2026-12-13', url: 'https://example.org/2'),
    ]);
    expect(deduped.map((v) => v.video.videoId), [
      'aaaaaaaaaaa',
      'bbbbbbbbbbb',
      'ccccccccccc',
    ]);

    final failing = MockClient((_) async => http.Response('', 500));
    await expectLater(ChurchYoutubeFeed.fetch(client: failing), throwsA(anything));
  });

  testWidgets('E: 홈 섹션은 중복을 숨기고 기존 YouTube 플레이어로 재생한다', (tester) async {
    final state = await _make(tester);
    final embedded = <String>[];
    await tester.pumpWidget(_wrap(
      state,
      Scaffold(
        body: SingleChildScrollView(
          child: ChurchYoutubeSection(
            churchVideos: const [
              VideoItem(
                title: '중복된 설교 & 말씀',
                date: '2026-12-20',
                url: 'https://example.org/1',
              ),
            ],
            loader: () async => ChurchYoutubeFeed.parse(_rss),
            embedBuilder: (id) {
              embedded.add(id);
              return Text('embed:$id');
            },
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('교회 유튜브 최신 영상'), findsOneWidget);
    expect(find.text('찬양 · 2026-12-27 · YouTube'), findsOneWidget);
    expect(find.text('설교 · 2026-12-27 · YouTube'), findsOneWidget);
    expect(find.text('중복된 설교 & 말씀'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('home-youtube-aaaaaaaaaaa')));
    await tester.pumpAndSettle();
    expect(find.byType(BibleCollegePlayerScreen), findsOneWidget);
    expect(embedded.last, 'aaaaaaaaaaa');
    await tester.pumpWidget(const SizedBox.shrink());

    await tester.pumpWidget(_wrap(state, const Scaffold(body: HomeScreen())));
    await tester.pumpAndSettle();
    expect(find.byType(ChurchYoutubeSection, skipOffstage: false), findsOneWidget);

    await tester.pumpWidget(_wrap(
      state,
      Scaffold(
        body: ChurchYoutubeSection(
          loader: () async => throw Exception('offline'),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('교회 유튜브 최신 영상'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
