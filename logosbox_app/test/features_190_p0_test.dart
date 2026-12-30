import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/data/sermon_topics.dart';
import 'package:logosbox_app/data/ybs_catalog.dart';
import 'package:logosbox_app/screens/sermon_browser_screen.dart';
import 'package:logosbox_app/screens/video_search_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/widgets/mini_player_dock.dart';
import 'package:logosbox_app/widgets/sanctuary_widgets.dart';

class _CountingStore extends LocalStore {
  _CountingStore(super.prefs);
  int loadResumeMapCalls = 0;

  @override
  Map<String, ResumeRecord> loadResumeMap() {
    loadResumeMapCalls++;
    return super.loadResumeMap();
  }
}

class _FakeVideoController extends ValueNotifier<VideoPlayerValue>
    implements VideoPlayerController {
  _FakeVideoController()
      : super(
          const VideoPlayerValue(
            duration: Duration(minutes: 30),
            size: Size(1280, 720),
            isInitialized: true,
            isPlaying: true,
          ),
        );

  // 5.26.221: the mini player now draws VideoPlayer, which reads playerId.
  @override
  int get playerId => VideoPlayerController.kUninitializedPlayerId;

  void emitPosition(Duration pos) {
    value = value.copyWith(position: pos);
  }

  void emitPlaying(bool playing) {
    value = value.copyWith(isPlaying: playing);
  }

  @override
  Future<void> initialize() async {}

  @override
  Future<void> play() async {
    value = value.copyWith(isPlaying: true);
  }

  @override
  Future<void> pause() async {
    value = value.copyWith(isPlaying: false);
  }

  @override
  Future<void> seekTo(Duration position) async {
    value = value.copyWith(position: position);
  }

  @override
  Future<void> setVolume(double volume) async {
    value = value.copyWith(volume: volume);
  }

  @override
  Future<void> setPlaybackSpeed(double speed) async {
    value = value.copyWith(playbackSpeed: speed);
  }

  @override
  Future<void> dispose() async {
    super.dispose();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

http.Response _jsonOk(Object body) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      200,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

http.Response _htmlOk(String html) => http.Response.bytes(
      utf8.encode(html),
      200,
      headers: const {'content-type': 'text/html; charset=utf-8'},
    );

void main() {
  group('5.26.190 P0 Bug 1 — Jank & rebuild isolation', () {
    test('playback position ticks do not trigger AppState.notifyListeners or loadResumeMap', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = _CountingStore(prefs);
      late _FakeVideoController fakeCtrl;
      final playback = PlaybackController(
        store: store,
        enableVideoPlugin: true,
        controllerBuilder: (_, _) {
          fakeCtrl = _FakeVideoController();
          return fakeCtrl;
        },
      );
      final api = ChurchApi(client: MockClient((_) async => _jsonOk([])));
      final state = AppState(
        store: store,
        api: api,
        guideApi: ChurchGuideApi(client: MockClient((_) async => _htmlOk(''))),
        playback: playback,
      );

      const video = VideoItem(
        title: '주일 2부 예배 설교',
        date: '2026-12-20',
        url: 'https://ybsvod.vcast.im/vod/se20261220-sun2.mp4/index.m3u8',
      );
      await playback.open(video);

      var appStateNotifications = 0;
      state.addListener(() => appStateNotifications++);
      final resumeReadsBefore = store.loadResumeMapCalls;

      // Simulate 20 high-frequency playback position ticks (every 250ms).
      for (var i = 1; i <= 20; i++) {
        fakeCtrl.emitPosition(Duration(milliseconds: i * 250));
      }

      expect(appStateNotifications, 0, reason: 'Plain position ticks must not notify AppState');
      expect(store.loadResumeMapCalls, resumeReadsBefore,
          reason: 'Plain position ticks must not re-parse SharedPreferences resume JSON');
      expect(playback.position, const Duration(seconds: 5));

      // Structural state change (pause) MUST notify AppState.
      fakeCtrl.emitPlaying(false);
      expect(appStateNotifications, 1);

      state.dispose();
    });

    testWidgets('MiniPlayerDock updates position on ticks while MaterialApp does not rebuild', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = _CountingStore(prefs);
      late _FakeVideoController fakeCtrl;
      final playback = PlaybackController(
        store: store,
        enableVideoPlugin: true,
        controllerBuilder: (_, _) {
          fakeCtrl = _FakeVideoController();
          return fakeCtrl;
        },
      );
      final api = ChurchApi(client: MockClient((_) async => _jsonOk([])));
      final state = AppState(
        store: store,
        api: api,
        guideApi: ChurchGuideApi(client: MockClient((_) async => _htmlOk(''))),
        playback: playback,
      );

      const video = VideoItem(
        title: '주일 2부 예배 말씀',
        date: '2026-12-20',
        url: 'https://ybsvod.vcast.im/vod/se20261220-sun2.mp4/index.m3u8',
      );
      await playback.open(video);

      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: MaterialApp(
            home: Scaffold(
              body: MiniPlayerDock(onOpenPlayer: () {}),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('재생 중 · 00:00'), findsOneWidget);

      fakeCtrl.emitPosition(const Duration(seconds: 42));
      await tester.pump();

      expect(find.text('재생 중 · 00:42'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      state.dispose();
    });

    testWidgets('SanctuarySkeletonBox has zero continuous animation tickers', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SanctuarySkeletonBox(height: 16),
          ),
        ),
      );
      expect(tester.binding.transientCallbackCount, 0);
    });
  });

  group('5.26.190 P0 Bug 2 — 5부 예배 classified as 찬양, excluded from 설교', () {
    test('YbsCatalog moves BS111 into B140 (찬양) with updated description', () {
      final worship = YbsCatalog.group('B139')!;
      final praise = YbsCatalog.group('B140')!;
      expect(worship.sections.any((s) => s.code == 'BS111'), isFalse);
      expect(praise.sections.any((s) => s.code == 'BS111'), isTrue);
      expect(praise.description, '주일 5부·금요찬양·찬양대·예배찬양·특송');
    });

    test('SermonTopics.isPraise catches all 5부 예배 variants and sun5 URLs', () {
      const cases = [
        VideoItem(
          title: '벙어리가 되어도, 갈보리산 위에',
          date: '2026-11-22',
          url: 'https://ybsvod.vcast.im/vod/se20261122-sun5.mp4/index.m3u8',
        ),
        VideoItem(
          title: '주일 5부 예배 찬양',
          date: '2026-11-22',
          url: 'https://ybsvod.vcast.im/vod/other.mp4/index.m3u8',
        ),
        VideoItem(
          title: '5부 예배 감사찬양',
          date: '2026-11-22',
          url: 'https://ybsvod.vcast.im/vod/other2.mp4/index.m3u8',
        ),
        VideoItem(
          title: '5부예배',
          date: '2026-11-22',
          url: 'https://ybsvod.vcast.im/vod/other3.mp4/index.m3u8',
        ),
        VideoItem(
          title: '주일 5부 감사찬양기도',
          date: '2026-11-22',
          url: 'https://ybsvod.vcast.im/vod/other4.mp4/index.m3u8',
        ),
        VideoItem(
          title: '은혜의 찬양',
          date: '2026-11-22',
          url: 'https://ybsvod.vcast.im/vod/other5.mp4/index.m3u8',
          detailUrl: 'https://www.ybstv.com/page/subp.html?cd=BS111&mo=_view&seq=123',
        ),
      ];
      for (final item in cases) {
        expect(SermonTopics.isPraise(item), isTrue, reason: 'Expected praise for ${item.title} / ${item.url}');
      }

      const sermon = VideoItem(
        title: '인간의 신념의 한계',
        date: '2026-07-19',
        url: 'https://ybsvod.vcast.im/vod/se20260719-sun4.mp4/index.m3u8',
      );
      expect(SermonTopics.isPraise(sermon), isFalse);
    });

    test('fetchHomeFeed moves sun5 out of B139 into B140 and backfills sermons', () async {
      final client = MockClient((req) async {
        if (req.url.path.endsWith('/tv_home.php')) {
          return _jsonOk([
            {
              'key': 'B139',
              'category': '예배',
              'items': [
                {
                  'videos': [
                    {
                      'seq': 66036,
                      'title': '벙어리가 되어도, 갈보리산 위에',
                      'date': '2026-11-22',
                      'url': 'https://ybsvod.vcast.im/vod/se20261122-sun5.mp4/index.m3u8',
                    },
                  ],
                },
              ],
            },
            {
              'key': 'B140',
              'category': '찬양',
              'items': [
                {
                  'videos': [
                    {
                      'seq': 66100,
                      'title': '천부여 의지 없어서',
                      'date': '2026-12-06',
                      'url': 'https://ybsvod.vcast.im/vod/so20261206-isaac.mp4/index.m3u8',
                    },
                  ],
                },
              ],
            },
          ]);
        }
        if (req.url.path.endsWith('/tv_list.php') && req.url.queryParameters['key'] == 'B139') {
          return _jsonOk([
            {
              'seq': 66036,
              'title': '벙어리가 되어도, 갈보리산 위에',
              'date': '2026-11-22',
              'url': 'https://ybsvod.vcast.im/vod/se20261122-sun5.mp4/index.m3u8',
            },
            {
              'seq': 65500,
              'title': '인간의 신념의 한계',
              'date': '2026-07-19',
              'url': 'https://ybsvod.vcast.im/vod/se20260719-sun4.mp4/index.m3u8',
            },
          ]);
        }
        return _jsonOk([]);
      });

      final api = ChurchApi(client: client);
      final feed = await api.fetchHomeFeed();
      final b139 = feed.sections.firstWhere((s) => s.key == 'B139');
      final b140 = feed.sections.firstWhere((s) => s.key == 'B140');

      expect(b139.videos.map((v) => v.title), ['인간의 신념의 한계']);
      expect(b140.videos.map((v) => v.title), contains('벙어리가 되어도, 갈보리산 위에'));
    });

    testWidgets('SermonBrowserScreen excludes 5부 예배 even when no topic is selected', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = LocalStore(prefs);
      final client = MockClient((req) async {
        return _jsonOk([
          {
            'seq': 66036,
            'title': '벙어리가 되어도, 갈보리산 위에',
            'date': '2026-11-22',
            'url': 'https://ybsvod.vcast.im/vod/se20261122-sun5.mp4/index.m3u8',
          },
          {
            'seq': 65500,
            'title': '인간의 신념의 한계',
            'date': '2026-07-19',
            'url': 'https://ybsvod.vcast.im/vod/se20260719-sun4.mp4/index.m3u8',
          },
        ]);
      });
      final state = AppState(
        store: store,
        api: ChurchApi(client: client),
        guideApi: ChurchGuideApi(client: client),
        playback: PlaybackController(store: store, enableVideoPlugin: false),
      );

      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: const MaterialApp(home: SermonBrowserScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('인간의 신념의 한계'), findsOneWidget);
      expect(find.text('벙어리가 되어도, 갈보리산 위에'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      state.dispose();
    });
  });

  group('5.26.190 P0 Bug 3 — Sermons appear in search (Logos + YBSTV)', () {
    test('searchVideos(SERMON / B139) returns sermons via S000 even when B139 ignores sw=', () async {
      final client = MockClient((req) async {
        final key = req.url.queryParameters['key'];
        if (key == 'S000') {
          return _jsonOk([
            {
              'seq': 1,
              'title': '2026년 11월 첫째주 YBS News',
              'date': '2026-11-01',
              'url': 'https://ybsvod.vcast.im/vod/yn20261101-431.mp4/index.m3u8',
            },
            {
              'seq': 2,
              'title': '회개하라, 천국이 가까왔느니라',
              'date': '2026-04-19',
              'url': 'https://ybsvod.vcast.im/vod/se20260419-sun4.mp4/index.m3u8',
            },
            {
              'seq': 3,
              'title': '회개 찬양',
              'date': '2026-05-01',
              'url': 'https://ybsvod.vcast.im/vod/se20260501-sun5.mp4/index.m3u8',
            },
          ]);
        }
        // Simulate real server behavior: key=B139 ignores sw= and returns unfiltered sun5.
        if (key == 'B139') {
          return _jsonOk([
            {
              'seq': 66036,
              'title': '벙어리가 되어도, 갈보리산 위에',
              'date': '2026-11-22',
              'url': 'https://ybsvod.vcast.im/vod/se20261122-sun5.mp4/index.m3u8',
            },
          ]);
        }
        return _jsonOk([]);
      });

      final api = ChurchApi(client: client);
      final sermons = await api.searchVideos('회개', categoryKey: 'SERMON');
      expect(sermons.map((v) => v.title), ['회개하라, 천국이 가까왔느니라']);

      final worship = await api.searchVideos('회개', categoryKey: 'B139');
      expect(worship.map((v) => v.title), ['회개하라, 천국이 가까왔느니라']);
    });

    testWidgets('VideoSearchScreen has 설교 chip and auto-merges YBSTV sermon results', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = LocalStore(prefs);
      const ybsHtml = '''
      <html><body>
        <article class="post-tp-17">
          <h3><a href="/page/subp.html?cd=BS101&amp;mo=_view&amp;seq=56581">당신의 불가능을 해결하는 기도</a></h3>
          <img src="/thumb/sermon.jpg">
          <span>2026-05-10</span>
        </article>
        <article class="post-tp-17">
          <h3><a href="/page/subp.html?cd=BS111&amp;mo=_view&amp;seq=66036">주일 5부 감사찬양기도</a></h3>
          <img src="/thumb/praise.jpg">
          <span>2026-11-22</span>
        </article>
      </body></html>
      ''';
      final client = MockClient((req) async {
        if (req.url.host == 'www.ybstv.com') {
          return _htmlOk(ybsHtml);
        }
        if (req.url.path.endsWith('/tv_list.php')) {
          return _jsonOk([
            {
              'seq': 65167,
              'title': '항상 기도하며 깨어 있으라',
              'date': '2026-06-14',
              'url': 'https://ybsvod.vcast.im/vod/se20260614-sun4.mp4/index.m3u8',
            },
          ]);
        }
        return _jsonOk({'terms': []});
      });
      final state = AppState(
        store: store,
        api: ChurchApi(client: client),
        guideApi: ChurchGuideApi(client: client),
        playback: PlaybackController(store: store, enableVideoPlugin: false),
      );

      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: const MaterialApp(home: VideoSearchScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('설교'), findsOneWidget);
      await tester.tap(find.text('설교'));
      await tester.pump();

      await tester.enterText(find.byType(TextField), '기도');
      await tester.tap(find.text('검색'));
      await tester.pumpAndSettle();

      // Both Logos sermon and YBSTV BS101 sermon appear; BS111 (5부) is excluded from 설교!
      expect(find.text('항상 기도하며 깨어 있으라'), findsOneWidget);
      expect(find.text('당신의 불가능을 해결하는 기도'), findsOneWidget);
      expect(find.text('주일 5부 감사찬양기도'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      state.dispose();
    });
  });

  group('5.26.190 Bonus P0 — LivePlaybackNotice FGS contract', () {
    test('LiveEngine.kt guards pendingStart and unconditionally calls startForeground in promoteThenStop', () {
      final kt = File('android/app/src/main/kotlin/com/church/logosbox/logosbox_app/LiveEngine.kt')
          .readAsStringSync();
      expect(kt.contains('private var pendingStart = false'), isTrue);
      expect(kt.contains('canStopNow = runningInForeground && !pendingStart'), isTrue);
      expect(kt.contains('runCatching { callStartForeground(buildFallbackNotification()) }'), isTrue);
    });
  });
}
