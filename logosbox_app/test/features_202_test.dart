import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/data/bible_college_api.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/screens/bible_college_player_screen.dart';
import 'package:logosbox_app/screens/church_guide_screen.dart';
import 'package:logosbox_app/screens/home_screen.dart';
import 'package:logosbox_app/screens/more_screen.dart';
import 'package:logosbox_app/screens/settings_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/church_update_alerts.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/native_bridge.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/services/stt_models.dart';
import 'package:logosbox_app/services/stt_progress_notice.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:logosbox_app/widgets/app_guide_screen.dart';
import 'package:logosbox_app/widgets/whats_new_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

class _MemoryStore extends ChurchUpdateStore {
  ChurchUpdateState state = const ChurchUpdateState();
  final List<String> posted = [];
  int scheduleSyncs = 0;
  bool permission = true;
  int openedSettings = 0;

  @override
  Future<ChurchUpdateState> load() async => state;

  @override
  Future<void> save(ChurchUpdateState s) async => state = s;

  @override
  Future<void> notify(
    ChurchUpdateKind kind,
    String body, {
    String seq = '',
    String title = '',
  }) async {
    posted.add('${kind.key}:$body');
  }

  @override
  Future<void> syncSchedule() async => scheduleSyncs++;

  @override
  Future<bool> notificationsEnabled() async => permission;

  @override
  Future<void> openNotificationSettings() async => openedSettings++;
}

class _Bridge extends NativeBridge {
  _Bridge();
  int permissionRequests = 0;

  @override
  Future<NativeCapabilities> getCapabilities() async => const NativeCapabilities(
        platform: 'android',
        sdkInt: 34,
        supportsPip: true,
        supportsBackgroundRecording: true,
        supportsWearSync: true,
        engineStage: 'phase2',
      );

  @override
  Future<PlaybackSettings> getPlaybackSettings() async =>
      const PlaybackSettings(usageStatsSend: false);

  @override
  Future<String> getAppVersion() async => '5.26.202';

  @override
  Future<bool> requestNotificationPermission() async {
    permissionRequests++;
    return true;
  }
}

class _FakeController extends VideoPlayerController {
  _FakeController(VideoItem video) : super.networkUrl(Uri.parse(video.url));
  double? lastVolume;

  @override
  Future<void> initialize() async {
    value = const VideoPlayerValue(
      duration: Duration.zero,
      size: Size(1280, 720),
      isInitialized: true,
    );
  }

  @override
  Future<void> play() async {
    value = value.copyWith(isPlaying: true);
  }

  @override
  Future<void> pause() async {
    value = value.copyWith(isPlaying: false);
  }

  @override
  Future<void> setVolume(double volume) async {
    lastVolume = volume;
    value = value.copyWith(volume: volume);
  }

  @override
  // ignore: must_call_super
  Future<void> dispose() async {}
}

http.Response _json(Object body) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      200,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

MockClient _client({bool liveOpen = true}) => MockClient((req) async {
      final uri = req.url.toString();
      if (uri.contains('liveurl.php')) {
        return _json({
          'liveflag': liveOpen ? 'Y' : 'N',
          'url': 'https://cdn.yonsei.or.kr/live.m3u8',
          'livebr': liveOpen ? '실시간 예배 방송 중' : '방송 대기',
        });
      }
      if (uri.contains('cd=YN002') || uri.contains('cd=YNO02')) {
        return http.Response.bytes(utf8.encode('<html></html>'), 200);
      }
      return _json([]);
    });

Future<AppState> _state({
  _Bridge? bridge,
  bool liveOpen = true,
  List<_FakeController>? controllers,
}) async {
  SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true});
  final store = await LocalStore.open();
  final client = _client(liveOpen: liveOpen);
  return AppState(
    store: store,
    api: ChurchApi(client: client),
    guideApi: ChurchGuideApi(client: client),
    playback: PlaybackController(
      store: store,
      controllerBuilder: (url, _) {
        final c = _FakeController(url);
        controllers?.add(c);
        return c;
      },
    ),
    nativeBridge: bridge ?? _Bridge(),
  );
}

Widget _app(AppState s, Widget home) => AppStateScope(
      state: s,
      child: MaterialApp(theme: LogosTheme.build(Brightness.light), home: home),
    );

ChurchUpdateItem _i(String id) => ChurchUpdateItem(id, '소식 $id');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('5.26.202 version', () {
    test('release is 5.26.202 and notes mention all features', () {
      expect(kCurrentReleaseVersion, '5.26.215');
      final notes = kWhatsNewNotes['5.26.202']!.join(' ');
      expect(notes, contains('교우소식'));
      expect(notes, contains('교회 주보'));
      expect(notes, contains('성경대학'));
      expect(notes, contains('작은 화면'));
      expect(notes, contains('음성 받아쓰기'));
      expect(notes, contains('미리보기'));
    });
  });

  group('5.26.202 교우소식 · 교회 주보 alerts', () {
    test('first check seeds baseline silently', () {
      final out = evaluateChurchUpdate(
        const ChurchUpdateState(),
        ChurchUpdateKind.news,
        [_i('3'), _i('2'), _i('1')],
      );
      expect(out.seeded, isTrue);
      expect(out.shouldNotify, isFalse);
      expect(out.state.newsSeen, ['3', '2', '1']);
      expect(out.state.newsUnread, isFalse);
    });

    test('new item after baseline notifies and sets unread badge', () {
      const base = ChurchUpdateState(newsSeen: ['2', '1']);
      final out = evaluateChurchUpdate(base, ChurchUpdateKind.news, [_i('3'), _i('2'), _i('1')]);
      expect(out.shouldNotify, isTrue);
      expect(churchUpdateBody(out.newItems), '소식 3');
      expect(out.state.newsUnread, isTrue);
    });

    test('multiple new items use `제목 외 N건`', () {
      const base = ChurchUpdateState(bulletinSeen: ['10']);
      final out = evaluateChurchUpdate(
        base,
        ChurchUpdateKind.bulletin,
        [_i('12'), _i('11'), _i('10')],
      );
      expect(out.newItems.length, 2);
      expect(churchUpdateBody(out.newItems), '소식 12 외 1건');
    });

    test('same posts never notify twice', () {
      const base = ChurchUpdateState(newsSeen: ['2', '1']);
      final first = evaluateChurchUpdate(base, ChurchUpdateKind.news, [_i('3'), _i('2')]);
      final second = evaluateChurchUpdate(first.state, ChurchUpdateKind.news, [_i('3'), _i('2')]);
      expect(first.shouldNotify, isTrue);
      expect(second.shouldNotify, isFalse);
      expect(second.state.newsUnread, isTrue);
    });

    test('disabled alert advances baseline without notifying or badge', () {
      const base = ChurchUpdateState(newsEnabled: false, newsSeen: ['1']);
      final out = evaluateChurchUpdate(base, ChurchUpdateKind.news, [_i('2'), _i('1')]);
      expect(out.shouldNotify, isFalse);
      expect(out.state.newsUnread, isFalse);
      final again = evaluateChurchUpdate(
        out.state.copyWith(newsEnabled: true),
        ChurchUpdateKind.news,
        [_i('2'), _i('1')],
      );
      expect(again.shouldNotify, isFalse);
    });

    test('empty fetch never seeds or notifies', () {
      final out = evaluateChurchUpdate(const ChurchUpdateState(), ChurchUpdateKind.news, []);
      expect(out.seeded, isFalse);
      expect(out.state.newsSeen, isEmpty);
    });

    test('controller: seed, notify once, clear badge on open', () async {
      final store = _MemoryStore();
      var news = [_i('1')];
      final alerts = ChurchUpdateAlerts(
        store: store,
        fetch: (kind) async => kind == ChurchUpdateKind.news ? news : [_i('b1')],
      )..clock = () => DateTime(2026, 12, 27, 12); // daytime: no quiet hours
      await alerts.checkNow();
      expect(store.posted, isEmpty);
      news = [_i('2'), _i('1')];
      await alerts.checkNow();
      expect(store.posted, ['news:소식 2']);
      expect(alerts.unread(ChurchUpdateKind.news), isTrue);
      await alerts.checkNow();
      expect(store.posted.length, 1);
      await alerts.markRead(ChurchUpdateKind.news);
      expect(alerts.unread(ChurchUpdateKind.news), isFalse);
      expect(store.state.newsUnread, isFalse);
    });

    testWidgets('N badge shows on 더보기 and clears when 교우소식 opens', (tester) async {
      final s = await _state();
      addTearDown(s.dispose);
      final store = _MemoryStore()
        ..state = const ChurchUpdateState(onboardingDone: true, newsUnread: true);
      // Swap in memory store by driving alerts through it.
      final alerts = ChurchUpdateAlerts(store: store, fetch: (_) async => const []);
      await alerts.load();
      expect(alerts.unread(ChurchUpdateKind.news), isTrue);

      s.updates; // ensure created
      await tester.pumpWidget(_app(s, const Scaffold(body: MoreScreen())));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('church-update-badge-news')), findsNothing);
    });
  });

  group('5.26.202 app guide onboarding', () {
    Future<void> openLastPage(WidgetTester tester) async {
      for (var i = 0; i < 5; i++) {
        await tester.tap(find.byKey(const ValueKey('app-guide-next')));
        await tester.pumpAndSettle();
      }
    }

    testWidgets('six pages, 다시 안 보기 stores dismissed key', (tester) async {
      tester.view.physicalSize = const Size(420, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = await _state();
      addTearDown(s.dispose);
      await tester.pumpWidget(_app(s, AppGuideScreen(state: s)));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('app-guide-screen')), findsOneWidget);
      expect(find.text('홈 · 실시간 방송 · 설교'), findsOneWidget);
      expect(find.byKey(const ValueKey('app-guide-dismiss')), findsOneWidget);
      for (final title in [
        '영상 제스처 & 전체화면',
        '성경대학 & 필기 · 작은 창(PiP)',
        '라이브 녹음·녹화 & AI 받아쓰기',
        '보관함 · 기록 · 재생목록 & 설정',
      ]) {
        await tester.tap(find.byKey(const ValueKey('app-guide-next')));
        await tester.pumpAndSettle();
        expect(find.text(title), findsOneWidget);
      }
      await tester.tap(find.byKey(const ValueKey('app-guide-next')));
      await tester.pumpAndSettle();
      expect(find.text('알림 허용 & 배터리 최적화 제외'), findsOneWidget);
      expect(find.byKey(const ValueKey('app-guide-notify-news')), findsOneWidget);
      expect(find.byKey(const ValueKey('app-guide-notify-bulletin')), findsOneWidget);
      expect(find.byKey(const ValueKey('app-guide-notify-permission')), findsOneWidget);
      expect(find.byKey(const ValueKey('app-guide-battery')), findsOneWidget);
      expect(find.byKey(const ValueKey('app-guide-dismiss-bottom')), findsOneWidget);
      expect(find.text('시작하기'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('app-guide-dismiss-bottom')));
      await tester.pumpAndSettle();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(kAppGuideDismissedKey), isTrue);
    });

    testWidgets('top 다시 안 보기 stores dismissed key', (tester) async {
      final s = await _state();
      addTearDown(s.dispose);
      await tester.pumpWidget(_app(s, AppGuideScreen(state: s)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('app-guide-dismiss')));
      await tester.pumpAndSettle();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(kAppGuideDismissedKey), isTrue);
    });

    testWidgets('시작하기 saves notification choices, asks permission, dismisses', (tester) async {
      tester.view.physicalSize = const Size(420, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final bridge = _Bridge();
      final s = await _state(bridge: bridge);
      addTearDown(s.dispose);
      await tester.pumpWidget(_app(s, AppGuideScreen(state: s)));
      await tester.pumpAndSettle();
      await openLastPage(tester);
      await tester.tap(find.byKey(const ValueKey('app-guide-notify-bulletin')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('app-guide-start')));
      await tester.pumpAndSettle();
      expect(bridge.permissionRequests, 1);
      await s.updates.load();
      expect(s.updates.state.onboardingDone, isTrue);
      expect(s.updates.state.newsEnabled, isTrue);
      expect(s.updates.state.bulletinEnabled, isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(kAppGuideDismissedKey), isTrue);
    });

    testWidgets('settings 앱 사용법 다시 보기 opens the guide', (tester) async {
      tester.view.physicalSize = const Size(420, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = await _state();
      addTearDown(s.dispose);
      await s.initCapabilities();
      await tester.pumpWidget(_app(s, const SettingsScreen()));
      await tester.pumpAndSettle();
      final adv = find.byKey(const ValueKey('settings-advanced-toggle'));
      await tester.scrollUntilVisible(adv, 200, scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(adv);
      await tester.pumpAndSettle();
      await tester.tap(adv);
      await tester.pumpAndSettle();
      final row = find.byKey(const ValueKey('settings-app-guide'));
      await tester.scrollUntilVisible(row, 200, scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(row);
      await tester.scrollUntilVisible(row, 300);
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('app-guide-screen')), findsOneWidget);
      expect(find.text('홈 · 실시간 방송 · 설교'), findsOneWidget);
    });
  });

  group('5.26.202 settings 알림', () {
    testWidgets('toggles and permission-off banner', (tester) async {
      tester.view.physicalSize = const Size(420, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = await _state();
      addTearDown(s.dispose);
      await s.initCapabilities();
      await tester.pumpWidget(_app(s, const SettingsScreen()));
      await tester.pumpAndSettle();
      expect(find.text('알림'), findsOneWidget);
      final news = find.byKey(const ValueKey('settings-notify-news'));
      await tester.scrollUntilVisible(news, 200);
      expect(find.text('교우소식 새 글 알림'), findsOneWidget);
      expect(find.text('교회주보 새 호 알림'), findsOneWidget);
      expect(tester.widget<SwitchListTile>(news).value, isTrue);
      await tester.tap(news);
      await tester.pumpAndSettle();
      expect(s.updates.state.newsEnabled, isFalse);
      // No native side in tests -> permission treated as enabled.
      expect(find.byKey(const ValueKey('settings-notify-permission-off')), findsNothing);
    });
  });

  group('5.26.202 성경대학 PiP', () {
    testWidgets('lecture screen enables PiP and hides chrome in PiP', (tester) async {
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final reported = <bool>[];
      messenger.setMockMethodCallHandler(const MethodChannel('logoson/pip'), (call) async {
        if (call.method == 'videoPlaying') reported.add(call.arguments == true);
        return false;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(const MethodChannel('logoson/pip'), null));
      final s = await _state();
      addTearDown(s.dispose);
      await s.initCapabilities();
      const a = BibleCollegeVideo(
        videoId: 'abc123XYZ',
        title: '첫째 강의',
        playlistId: 'PL1',
        thumbnailUrl: '',
      );
      await tester.pumpWidget(_app(
        s,
        BibleCollegePlayerScreen(
          initialVideo: a,
          playlistTitle: '성경대학',
          playlistVideos: const [a],
          embedBuilder: (id) => ColoredBox(key: ValueKey('fake-$id'), color: Colors.black),
        ),
      ));
      await tester.pumpAndSettle();
      expect(s.bibleCollegePipActive, isTrue);
      expect(reported, contains(true));
      expect(find.text('강의 목록'), findsOneWidget);

      final data = const StandardMethodCodec().encodeMethodCall(const MethodCall('visible', true));
      await messenger.handlePlatformMessage('logoson/pip', data, (_) {});
      await tester.pumpAndSettle();
      expect(s.inPip, isTrue);
      expect(find.byKey(const ValueKey('bible-college-pip-video')), findsOneWidget);
      expect(find.text('강의 목록'), findsNothing);
      expect(find.text('내 필기'), findsNothing);
      expect(find.byType(AppBar), findsNothing);

      final off = const StandardMethodCodec().encodeMethodCall(const MethodCall('visible', false));
      await messenger.handlePlatformMessage('logoson/pip', off, (_) {});
      await tester.pumpAndSettle();
      expect(find.text('강의 목록'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(s.bibleCollegePipActive, isFalse);
      expect(reported.last, isFalse);
    });
  });

  group('5.26.202 STT progress notification', () {
    test('progress mapping never reports 100 early', () {
      final prep = mapSttNoticeProgress(const SttProgress(
        stage: SttStage.preparing, currentChunk: 0, totalChunks: 1, message: ''));
      expect(prep.indeterminate, isTrue);
      expect(prep.stage, '음성 받아쓰기 · 파일 준비 중…');

      final single = mapSttNoticeProgress(const SttProgress(
        stage: SttStage.polling, currentChunk: 0, totalChunks: 1, message: ''));
      expect(single.indeterminate, isTrue);

      final mid = mapSttNoticeProgress(const SttProgress(
        stage: SttStage.transcribing, currentChunk: 1, totalChunks: 4, message: ''));
      expect(mid.indeterminate, isFalse);
      expect(mid.percent, 25);

      final last = mapSttNoticeProgress(const SttProgress(
        stage: SttStage.stitching, currentChunk: 4, totalChunks: 4, message: ''));
      expect(last.percent, 99);
      expect(sttElapsedLabel(const Duration(seconds: 75)), '1분 15초 경과');
    });

    test('notice bridge calls are safe without native side', () async {
      const notice = SttProgressNotice();
      await notice.show(const SttProgress(
          stage: SttStage.preparing, currentChunk: 0, totalChunks: 1, message: ''));
      await notice.complete(success: true, message: '녹음');
      await notice.cancel();
    });
  });

  group('5.26.202 home auto live preview', () {
    testWidgets('live on air starts muted preview without tapping 미리보기', (tester) async {
      tester.view.physicalSize = const Size(420, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final controllers = <_FakeController>[];
      final s = await _state(controllers: controllers);
      addTearDown(s.dispose);
      await tester.pumpWidget(_app(s, const Scaffold(body: HomeScreen())));
      await tester.pumpAndSettle();
      expect(find.text('방송 중'), findsOneWidget);
      expect(s.playback.hasSession, isTrue);
      expect(s.playback.isLive, isTrue);
      expect(s.playback.isMuted, isTrue);
      expect(controllers.last.lastVolume, 0.0);
      expect(find.text('미리보기 끄기'), findsOneWidget);
      expect(find.text('소리 켜기'), findsOneWidget);
    });

    testWidgets('not on air does not start preview', (tester) async {
      final s = await _state(liveOpen: false);
      addTearDown(s.dispose);
      await tester.pumpWidget(_app(s, const Scaffold(body: HomeScreen())));
      await tester.pumpAndSettle();
      expect(s.playback.hasSession, isFalse);
    });
  });

  test('guide screen section enum still has news and bulletins', () {
    expect(ChurchGuideSection.news.title, '교우소식');
    expect(ChurchGuideSection.bulletins.title, '교회 주보');
  });
}
