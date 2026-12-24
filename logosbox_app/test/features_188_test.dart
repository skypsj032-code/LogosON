import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/screens/church_guide_screen.dart';
import 'package:logosbox_app/screens/library_screen.dart';
import 'package:logosbox_app/screens/local_saved_media.dart';
import 'package:logosbox_app/screens/notebook_lm_screen.dart';
import 'package:logosbox_app/screens/playback_launcher.dart';
import 'package:logosbox_app/screens/playlists_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/native_bridge.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

class _FakeController extends VideoPlayerController {
  _FakeController(
    String url, {
    this.isLive = false,
  }) : super.networkUrl(Uri.parse(url));

  final bool isLive;
  final List<Duration> seeks = [];
  int pauseCalls = 0;

  @override
  Future<void> initialize() async {
    value = VideoPlayerValue(
      duration: isLive ? Duration.zero : const Duration(minutes: 50),
      size: const Size(1280, 720),
      isInitialized: true,
    );
  }

  @override
  Future<void> play() async =>
      value = value.copyWith(isPlaying: true, isCompleted: false);

  @override
  Future<void> pause() async {
    pauseCalls++;
    value = value.copyWith(isPlaying: false);
  }

  @override
  Future<void> seekTo(Duration position) async {
    seeks.add(position);
    value = value.copyWith(position: position, isCompleted: false);
  }

  @override
  Future<void> setPlaybackSpeed(double speed) async =>
      value = value.copyWith(playbackSpeed: speed);

  @override
  Future<void> setVolume(double volume) async =>
      value = value.copyWith(volume: volume.clamp(0.0, 1.0));

  void simulatePosition(Duration position, {bool playing = true, bool completed = false}) {
    value = value.copyWith(
      position: position,
      isPlaying: playing,
      isCompleted: completed,
    );
  }

  @override
  bool isVideoTrackSupportAvailable() => true;

  @override
  Future<List<VideoTrack>> getVideoTracks() async => const [];

  @override
  Future<void> selectVideoTrack(VideoTrack? track) async {}

  @override
  // ignore: must_call_super
  Future<void> dispose() async {}
}

class _FakeNativeBridge extends NativeBridge {
  _FakeNativeBridge({
    this.recordings = const [],
  });

  List<Map<Object?, Object?>> recordings;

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
  Future<String> getAppVersion() async => '5.26.188';

  @override
  Future<List<Map<Object?, Object?>>?> listRecordings() async => recordings;
}

const _v1 = VideoItem(
  title: '주일 1부 예배 - 믿음의 시작',
  date: '2026-12-20',
  url: 'https://cdn.yonsei.or.kr/101.mp4',
  seq: '101',
  category: '예배',
);

const _v2 = VideoItem(
  title: '주일 2부 예배 - 기도의 능력',
  date: '2026-12-20',
  url: 'https://cdn.yonsei.or.kr/102.mp4',
  seq: '102',
  category: '예배',
);

const _v3 = VideoItem(
  title: '주일 3부 예배 - 성령의 인도',
  date: '2026-12-20',
  url: 'https://cdn.yonsei.or.kr/103.mp4',
  seq: '103',
  category: '예배',
);

http.Response _jsonOk(Object body) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      200,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

Future<
    ({
      AppState state,
      PlaybackController playback,
      _FakeNativeBridge bridge,
      List<_FakeController> controllers,
    })> _makeHarness({
  Map<String, Object> prefs = const {},
  http.Client? httpClient,
  List<Map<Object?, Object?>> recordings = const [],
}) async {
  SharedPreferences.setMockInitialValues({
    'logoson.phone_options_imported_v1': true,
    ...prefs,
  });
  final store = await LocalStore.open();
  final client = httpClient ?? MockClient((_) async => _jsonOk([]));
  final api = ChurchApi(client: client);
  final guideApi = ChurchGuideApi(client: client);
  final controllers = <_FakeController>[];
  final playback = PlaybackController(
    store: store,
    controllerBuilder: (video, isLive) {
      final ctrl = _FakeController(video.url, isLive: isLive);
      controllers.add(ctrl);
      return ctrl;
    },
  );
  final bridge = _FakeNativeBridge(recordings: recordings);
  final state = AppState(
    store: store,
    api: api,
    guideApi: guideApi,
    playback: playback,
    nativeBridge: bridge,
  );
  await state.initCapabilities();
  return (state: state, playback: playback, bridge: bridge, controllers: controllers);
}

Widget _wrapApp(AppState state, Widget child) {
  return AppStateScope(
    state: state,
    child: MaterialApp(
      theme: LogosTheme.build(Brightness.light),
      home: child,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('5.26.188 Item 1: Finished-sermon resume policy (15s end margin)', () {
    test('isResumeNearEnd and shouldApplyResume enforce 15s margin', () {
      const dur = 600000; // 10 min
      expect(PlaybackController.isResumeNearEnd(584999, dur), isFalse);
      expect(PlaybackController.isResumeNearEnd(585000, dur), isTrue);
      expect(PlaybackController.isResumeNearEnd(600000, dur), isTrue);
      expect(PlaybackController.shouldApplyResume(1500, dur), isFalse);
      expect(PlaybackController.shouldApplyResume(20000, dur), isTrue);
      expect(PlaybackController.shouldApplyResume(585000, dur), isFalse);
      expect(PlaybackController.shouldApplyResume(595000, dur), isFalse);
    });

    test('persistCurrentProgress does not save near-end position and clears stale resume', () async {
      final h = await _makeHarness();
      addTearDown(h.state.dispose);

      // Save a valid mid-sermon resume first.
      await h.playback.open(_v1);
      final ctrl = h.controllers.last;
      ctrl.simulatePosition(const Duration(minutes: 25));
      await h.playback.persistCurrentProgress();
      expect(h.state.store.loadResumeMap()[_v1.resumeKey]?.positionMs, 25 * 60 * 1000);

      // Advance within 15s of the 50m end -> persist clears resume instead of saving near-end.
      ctrl.simulatePosition(const Duration(minutes: 49, seconds: 50));
      await h.playback.persistCurrentProgress();
      expect(h.state.store.loadResumeMap()[_v1.resumeKey], isNull);
    });

    test('completion clears existing resume record and reopening starts from 0:00', () async {
      final h = await _makeHarness();
      addTearDown(h.state.dispose);

      await h.state.store.saveResumeRecord(
        const ResumeRecord(
          key: 'seq:101',
          title: '주일 1부 예배 - 믿음의 시작',
          url: 'https://cdn.yonsei.or.kr/101.mp4',
          date: '2026-12-20',
          thumbnail: '',
          positionMs: 2990000, // 10s before 50m end
          durationMs: 3000000,
          updatedAtMs: 1000,
        ),
      );

      // Opening with a near-end startAtMs must NOT seek to 2990000 and must clear stale resume.
      await h.playback.open(_v1, startAtMs: 2990000);
      expect(h.controllers.last.seeks, isEmpty);
      await Future<void>.delayed(Duration.zero);
      expect(h.state.store.loadResumeMap()[_v1.resumeKey], isNull);
    });

    testWidgets('openPlaybackScreen ignores near-end saved resume and supports ignoreResume', (tester) async {
      final h = await _makeHarness();
      addTearDown(h.state.dispose);

      await h.state.store.saveResumeRecord(
        const ResumeRecord(
          key: 'seq:101',
          title: '주일 1부 예배 - 믿음의 시작',
          url: 'https://cdn.yonsei.or.kr/101.mp4',
          date: '2026-12-20',
          thumbnail: '',
          positionMs: 2992000,
          durationMs: 3000000,
          updatedAtMs: 2000,
        ),
      );
      await h.state.store.saveResumeRecord(
        const ResumeRecord(
          key: 'seq:102',
          title: '주일 2부 예배 - 기도의 능력',
          url: 'https://cdn.yonsei.or.kr/102.mp4',
          date: '2026-12-20',
          thumbnail: '',
          positionMs: 300000,
          durationMs: 3000000,
          updatedAtMs: 3000,
        ),
      );
      await h.state.refreshResumeMap();

      await tester.pumpWidget(
        _wrapApp(
          h.state,
          Builder(
            builder: (context) => Column(
              children: [
                TextButton(
                  key: const ValueKey('open-near-end'),
                  onPressed: () => openPlaybackScreen(context, _v1),
                  child: const Text('open1'),
                ),
                TextButton(
                  key: const ValueKey('open-from-start'),
                  onPressed: () => openPlaybackScreen(context, _v2, ignoreResume: true),
                  child: const Text('open2'),
                ),
              ],
            ),
          ),
        ),
      );

      const bridgeChannel = MethodChannel('com.church.logosbox/native_engine');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(bridgeChannel, (call) async => null);
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(bridgeChannel, null);
      });

      await tester.tap(find.byKey(const ValueKey('open-near-end')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(h.controllers, isNotEmpty);
      expect(h.controllers.last.seeks, isEmpty);

      // Pop back and test ignoreResume on mid-video resume.
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      await tester.tap(find.byKey(const ValueKey('open-from-start')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(h.controllers.last.seeks, isEmpty);
    });
  });

  group('5.26.188 Item 2: Library download queue initial load + auto refresh', () {
    testWidgets('loads download queue on initial entry and reloads on saved-media changed event', (tester) async {
      const bridgeChannel = MethodChannel('com.church.logosbox/native_engine');
      const updatesChannel = MethodChannel('logoson/saved-media');
      var queueCalls = 0;
      var queueRows = <Map<String, Object?>>[
        {
          'id': 'job-1',
          'title': '수요예배',
          'displayTitle': '수요예배',
          'audioOnly': false,
          'state': 'failed',
          'message': '네트워크 오류',
          'status': '',
          'active': false,
        },
      ];

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(bridgeChannel, (call) async {
        if (call.method == 'listDownloadQueue') {
          queueCalls++;
          return queueRows;
        }
        if (call.method == 'liveCaptureStatuses') return <String, dynamic>{};
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(bridgeChannel, null);
      });

      final h = await _makeHarness();
      addTearDown(h.state.dispose);

      await tester.pumpWidget(_wrapApp(h.state, const Scaffold(body: LibraryScreen(active: true))));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(queueCalls, greaterThanOrEqualTo(1));
      expect(find.text('다운로드 대기열 (1)'), findsOneWidget);
      expect(find.text('수요예배'), findsOneWidget);
      expect(find.text('네트워크 오류'), findsOneWidget);

      // Simulate native emitting saved-media changed after download finishes.
      queueRows = const [];
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      await messenger.handlePlatformMessage(
        updatesChannel.name,
        const StandardMethodCodec().encodeMethodCall(const MethodCall('changed')),
        (_) {},
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(queueCalls, greaterThanOrEqualTo(2));
      expect(find.text('다운로드 대기열 (1)'), findsNothing);
    });
  });

  group('5.26.188 Item 3: Pause on AUDIO_BECOMING_NOISY', () {
    test('PlaybackController pauses on becomingNoisy callback', () async {
      final h = await _makeHarness();
      addTearDown(h.state.dispose);

      await h.playback.open(_v1);
      expect(h.playback.isPlaying, isTrue);

      await h.playback.handleAudioBecomingNoisy();
      expect(h.playback.isPlaying, isFalse);
      expect(h.controllers.last.pauseCalls, greaterThanOrEqualTo(1));
    });

    testWidgets('PlaybackController and LocalSavedMedia respond to logoson/media-session becomingNoisy', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      const mediaChannel = MethodChannel('logoson/media-session');
      final mediaCalls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(mediaChannel, (call) async {
        mediaCalls.add(call);
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(mediaChannel, null);
      });

      final h = await _makeHarness();
      addTearDown(h.state.dispose);

      // 1) PlaybackController
      await h.playback.open(_v1);
      expect(h.playback.isPlaying, isTrue);
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
        mediaChannel.name,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('command', {'owner': 'main', 'command': 'becomingNoisy'}),
        ),
        (_) {},
      );
      await tester.pump();
      expect(h.playback.isPlaying, isFalse);

      // 2) LocalSavedMedia
      final savedCtrl = _FakeController('https://cdn.yonsei.or.kr/saved.mp4');
      await tester.pumpWidget(
        _wrapApp(
          h.state,
          LocalSavedMedia(
            uri: Uri.parse('content://media/external/audio/1'),
            title: '초기 녹음 제목',
            video: false,
            controller: savedCtrl,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(savedCtrl.value.isPlaying, isTrue);

      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
        mediaChannel.name,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('command', {'owner': 'saved', 'command': 'becomingNoisy'}),
        ),
        (_) {},
      );
      await tester.pump();
      expect(savedCtrl.value.isPlaying, isFalse);
    });
  });

  group('5.26.188 Item 4: Background notification title updates after rename', () {
    testWidgets('LocalSavedMedia sends renamed _title to logoson/media-session after rename', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      const mediaChannel = MethodChannel('logoson/media-session');
      const bridgeChannel = MethodChannel('com.church.logosbox/native_engine');
      final updateTitles = <String>[];

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(mediaChannel, (call) async {
        if (call.method == 'update' && call.arguments is Map) {
          final title = (call.arguments as Map)['title']?.toString();
          if (title != null) updateTitles.add(title);
        }
        return null;
      });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(bridgeChannel, (call) async {
        if (call.method == 'renameRecording') return true;
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(mediaChannel, null);
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(bridgeChannel, null);
      });

      final uri = Uri.parse('content://media/external/audio/42');
      final h = await _makeHarness(
        recordings: [
          {'uri': uri.toString(), 'name': '새 예배 녹음'},
        ],
      );
      addTearDown(h.state.dispose);

      final savedCtrl = _FakeController('https://cdn.yonsei.or.kr/saved42.mp4');
      await tester.pumpWidget(
        _wrapApp(
          h.state,
          LocalSavedMedia(
            uri: uri,
            title: '원래 녹음',
            video: false,
            controller: savedCtrl,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(updateTitles, contains('원래 녹음'));

      // Open actions sheet -> rename -> submit
      await tester.ensureVisible(find.byKey(const ValueKey('saved-file-actions')));
      await tester.tap(find.byKey(const ValueKey('saved-file-actions')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));

      await tester.tap(find.byKey(const ValueKey('saved-action-rename')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));

      await tester.enterText(find.byType(TextField), '새 예배 녹음');
      await tester.tap(find.text('저장'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('새 예배 녹음'), findsOneWidget);
      expect(updateTitles.last, '새 예배 녹음');
    });
  });

  group('5.26.188 Items 5 & 6: Playlist reorder, play from start, shuffle', () {
    test('reorderPlaylistVideos persists new order in LocalStore', () async {
      final h = await _makeHarness();
      addTearDown(h.state.dispose);

      final pl = await h.state.createPlaylist('은혜 설교', initialVideo: _v1);
      await h.state.addVideoToPlaylist(pl!.id, _v2);
      await h.state.addVideoToPlaylist(pl.id, _v3);

      await h.state.reorderPlaylistVideos(pl.id, 0, 2);
      final updated = h.state.userPlaylists.firstWhere((p) => p.id == pl.id);
      expect(updated.videos.map((v) => v.seq).toList(), ['102', '103', '101']);

      // Reload from store to confirm persistence.
      final reloaded = h.state.store.loadUserPlaylists().firstWhere((p) => p.id == pl.id);
      expect(reloaded.videos.map((v) => v.seq).toList(), ['102', '103', '101']);
    });

    testWidgets('PlaylistDetailScreen shows ReorderableListView, 처음부터 재생, and 무작위 재생', (tester) async {
      final h = await _makeHarness();
      addTearDown(h.state.dispose);

      final pl = await h.state.createPlaylist('주일 설교', initialVideo: _v1);
      await h.state.addVideoToPlaylist(pl!.id, _v2);
      await h.state.addVideoToPlaylist(pl.id, _v3);

      // Save a mid-video resume on _v1.
      await h.state.store.saveResumeRecord(
        const ResumeRecord(
          key: 'seq:101',
          title: '주일 1부 예배 - 믿음의 시작',
          url: 'https://cdn.yonsei.or.kr/101.mp4',
          date: '2026-12-20',
          thumbnail: '',
          positionMs: 420000,
          durationMs: 3000000,
          updatedAtMs: 5000,
        ),
      );
      await h.state.refreshResumeMap();

      await tester.pumpWidget(
        _wrapApp(
          h.state,
          PlaylistDetailScreen(playlistId: pl.id, random: Random(7)),
        ),
      );
      await tester.pump();

      expect(find.byKey(const ValueKey('playlist-reorderable-list')), findsOneWidget);
      expect(find.byKey(const ValueKey('playlist-play-from-start')), findsOneWidget);
      expect(find.byKey(const ValueKey('playlist-play-shuffle')), findsOneWidget);

      // Tap "처음부터 재생" -> starts _v1 at 0:00 (no seek to 420000).
      await tester.tap(find.byKey(const ValueKey('playlist-play-from-start')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(h.playback.currentVideo?.seq, '101');
      expect(h.controllers.last.seeks, isEmpty);

      // Pop back and tap "무작위 재생".
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      final expectedShuffled = shuffledPlaylistVideos([_v1, _v2, _v3], Random(7));
      await tester.tap(find.byKey(const ValueKey('playlist-play-shuffle')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(h.playback.currentVideo?.seq, expectedShuffled.first.seq);
    });
  });

  group('5.26.188 Item 7: Church guide article error retry button', () {
    testWidgets('shows 다시 시도 button on article load error and retries successfully', (tester) async {
      var articleAttempts = 0;
      final client = MockClient((req) async {
        if (req.url.toString().contains('12345')) {
          articleAttempts++;
          if (articleAttempts == 1) {
            return http.Response('server error', 500);
          }
          return http.Response.bytes(
            utf8.encode(
              '<html><body><div class="board_view"><p>은혜로운 주일 소식입니다.</p></div></body></html>',
            ),
            200,
            headers: const {'content-type': 'text/html; charset=utf-8'},
          );
        }
        return http.Response('<html><body></body></html>', 200);
      });

      final h = await _makeHarness(httpClient: client);
      addTearDown(h.state.dispose);

      const entry = GuideEntry(
        id: '12345',
        title: '12월 교회 소식',
        url: 'https://www.yonsei.or.kr/mc/page/subp.html?cd=YNO02&mo=_view&seq=12345',
        date: '2026-12-20',
      );

      await tester.pumpWidget(
        _wrapApp(
          h.state,
          const ChurchGuideScreen(
            section: ChurchGuideSection.news,
            initialEntry: entry,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('본문을 불러오지 못했어요.'), findsOneWidget);
      expect(find.byKey(const ValueKey('guide-article-retry')), findsOneWidget);
      expect(find.text('다시 시도'), findsOneWidget);
      expect(find.text('웹에서 원문 보기'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('guide-article-retry')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(articleAttempts, greaterThanOrEqualTo(2));
      expect(find.text('본문을 불러오지 못했어요.'), findsNothing);
    });
  });

  group('5.26.188 Item 8: NotebookLM manual link URL validation', () {
    test('validateManualLinkUrl accepts http/https with host and rejects invalid URLs', () {
      expect(NotebookLmScreen.validateManualLinkUrl(''), isNotNull);
      expect(NotebookLmScreen.validateManualLinkUrl('   '), isNotNull);
      expect(NotebookLmScreen.validateManualLinkUrl('ftp://example.com/a.mp4'), isNotNull);
      expect(NotebookLmScreen.validateManualLinkUrl('https://'), isNotNull);
      expect(NotebookLmScreen.validateManualLinkUrl('not-a-url'), isNotNull);
      expect(NotebookLmScreen.validateManualLinkUrl('http://example.com/a'), isNull);
      expect(NotebookLmScreen.validateManualLinkUrl('https://youtu.be/abc123'), isNull);
    });

    testWidgets('dialog shows Korean error on invalid URL and accepts valid URL', (tester) async {
      final h = await _makeHarness();
      addTearDown(h.state.dispose);

      await tester.pumpWidget(_wrapApp(h.state, const NotebookLmScreen()));
      await tester.pump();

      await tester.tap(find.text('링크 추가'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));

      await tester.enterText(find.byKey(const ValueKey('notebook-manual-url')), 'invalid-link');
      await tester.tap(find.byKey(const ValueKey('notebook-manual-submit')));
      await tester.pump();

      expect(
        find.text('http:// 또는 https://로 시작하는 올바른 주소를 입력해 주세요.'),
        findsOneWidget,
      );

      // Fix URL and submit
      await tester.enterText(
        find.byKey(const ValueKey('notebook-manual-title')),
        '특강 설교',
      );
      await tester.enterText(
        find.byKey(const ValueKey('notebook-manual-url')),
        'https://www.yonsei.or.kr/sermon/999',
      );
      await tester.tap(find.byKey(const ValueKey('notebook-manual-submit')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('직접 링크 추가'), findsNothing);
      expect(find.text('특강 설교'), findsOneWidget);
    });
  });
}
