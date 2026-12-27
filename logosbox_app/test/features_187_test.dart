import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/screens/live_screen.dart';
import 'package:logosbox_app/screens/player_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/backup_codec.dart';
import 'package:logosbox_app/services/backup_service.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/native_bridge.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:logosbox_app/widgets/cover_now_playing.dart';
import 'package:logosbox_app/widgets/live_capture_control.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

class _FakeController extends VideoPlayerController {
  _FakeController(String url, {this.isLive = false}) : super.networkUrl(Uri.parse(url));
  final bool isLive;

  @override
  Future<void> initialize() async {
    value = VideoPlayerValue(
      duration: isLive ? Duration.zero : const Duration(minutes: 50),
      size: const Size(1280, 720),
      isInitialized: true,
    );
  }

  @override
  Future<void> play() async => value = value.copyWith(isPlaying: true, isCompleted: false);
  @override
  Future<void> pause() async => value = value.copyWith(isPlaying: false);
  @override
  Future<void> seekTo(Duration position) async =>
      value = value.copyWith(position: position, isCompleted: false);
  @override
  Future<void> setPlaybackSpeed(double speed) async => value = value.copyWith(playbackSpeed: speed);
  @override
  Future<void> setVolume(double volume) async =>
      value = value.copyWith(volume: volume.clamp(0.0, 1.0));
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
    this.watchStatus = const WatchStatus(),
    this.permissionResult = true,
  });

  WatchStatus watchStatus;
  bool permissionResult;
  int permissionCalls = 0;

  @override
  Future<WatchStatus> fetchWatchStatus() async => watchStatus;

  @override
  Future<bool> requestNotificationPermission() async {
    permissionCalls++;
    return permissionResult;
  }

  @override
  Future<Map<String, dynamic>> exportNativeSettings() async => {};

  @override
  Future<List<Map<String, dynamic>>> exportSchedules() async => const [];

  @override
  Future<bool> restoreSchedules(List<Map<String, dynamic>> schedules) async => true;
}

const _sampleVideo = VideoItem(
  title: '주일 2부 예배 - 믿음의 역사',
  date: '2026-12-20',
  url: 'https://cdn.yonsei.or.kr/201.mp4',
  seq: '201',
  category: '예배',
);

http.Response _jsonOk(Object body) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      200,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

Future<({AppState state, PlaybackController playback, _FakeNativeBridge bridge})> _makeHarness({
  Map<String, Object> prefs = const {},
  WatchStatus watchStatus = const WatchStatus(),
  bool permissionResult = true,
}) async {
  SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true, ...prefs});
  final store = await LocalStore.open();
  final bridge = _FakeNativeBridge(
    watchStatus: watchStatus,
    permissionResult: permissionResult,
  );
  final client = MockClient((req) async {
    final p = req.url.path;
    if (p.contains('liveurl')) {
      return _jsonOk({'open': false, 'url': '', 'msg': '지금은 방송 시간이 아니에요'});
    }
    return _jsonOk({'list': []});
  });
  final api = ChurchApi(client: client);
  final guideApi = ChurchGuideApi(client: client);
  final playback = PlaybackController(
    store: store,
    controllerBuilder: (video, isLive) => _FakeController(video.url, isLive: isLive),
  );
  final state = AppState(
    store: store,
    api: api,
    guideApi: guideApi,
    nativeBridge: bridge,
    playback: playback,
  );
  return (state: state, playback: playback, bridge: bridge);
}

void main() {
  group('5.26.187 cover screen ±10s seek', () {
    testWidgets('shows -10초 / +10초 buttons with >=48dp targets on compact cover without overflow', (
      tester,
    ) async {
      final h = await _makeHarness();
      addTearDown(h.state.dispose);
      await h.playback.open(_sampleVideo, startAtMs: 25000);
      await h.playback.seekTo(const Duration(seconds: 25));

      tester.view.physicalSize = const Size(280, 280);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        AppStateScope(
          state: h.state,
          child: MaterialApp(
            theme: LogosTheme.build(Brightness.light),
            home: const CoverNowPlayingScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      final backFinder = find.byKey(const ValueKey('cover-seek-back-10'));
      final fwdFinder = find.byKey(const ValueKey('cover-seek-forward-10'));
      expect(backFinder, findsOneWidget);
      expect(fwdFinder, findsOneWidget);
      expect(find.text('-10초'), findsOneWidget);
      expect(find.text('+10초'), findsOneWidget);

      final backSize = tester.getSize(backFinder);
      final fwdSize = tester.getSize(fwdFinder);
      expect(backSize.height, greaterThanOrEqualTo(48));
      expect(fwdSize.height, greaterThanOrEqualTo(48));

      await tester.tap(backFinder);
      await tester.pump(const Duration(milliseconds: 50));
      expect(h.playback.position, const Duration(seconds: 15));

      await tester.tap(fwdFinder);
      await tester.pump(const Duration(milliseconds: 50));
      expect(h.playback.position, const Duration(seconds: 25));

      // Clamp to 0 when seeking below start
      await h.playback.seekTo(const Duration(seconds: 4));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(backFinder);
      await tester.pump(const Duration(milliseconds: 50));
      expect(h.playback.position, Duration.zero);

      expect(tester.takeException(), isNull);
    });

    testWidgets('hides -10초 / +10초 buttons when playing live', (tester) async {
      final h = await _makeHarness();
      addTearDown(h.state.dispose);
      await h.playback.open(
        const VideoItem(
          title: '연세중앙교회 생방송',
          date: '',
          url: 'https://cdn.yonsei.or.kr/live.m3u8',
          category: '생방송',
        ),
        isLive: true,
        liveAudioSource: LiveAudioSource.church,
      );

      await tester.pumpWidget(
        AppStateScope(
          state: h.state,
          child: MaterialApp(
            theme: LogosTheme.build(Brightness.light),
            home: const CoverNowPlayingScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byKey(const ValueKey('cover-seek-back-10')), findsNothing);
      expect(find.byKey(const ValueKey('cover-seek-forward-10')), findsNothing);
    });
  });

  group('5.26.187 backup resume_map roundtrip & backwards compatibility', () {
    test('encodeBackup / parseBackup roundtrips resumeMap and supports legacy snake_case', () {
      const rec = ResumeRecord(
        key: 'seq:201',
        title: '주일 2부 예배',
        date: '2026-12-20',
        url: 'https://cdn.yonsei.or.kr/201.mp4',
        thumbnail: '',
        positionMs: 123000,
        durationMs: 3000000,
        updatedAtMs: 1766200000000,
      );
      final json = encodeBackup(
        settings: const {},
        nativeSettings: const {},
        playlists: const [],
        schedules: const [],
        bookmarks: const [],
        resumeMap: {'seq:201': rec},
      );
      final parsed = parseBackup(json);
      expect(parsed.hasResumeMap, isTrue);
      expect(parsed.resumeMap.length, 1);
      expect(parsed.resumeMap['seq:201']?.positionMs, 123000);
      expect(restoreConfirmMessage(parsed), contains('이어보기 1개'));

      // Older backup without resumeMap
      final oldJson = jsonEncode({
        'format': backupFormat,
        'version': 1,
        'bookmarks': [],
      });
      final oldParsed = parseBackup(oldJson);
      expect(oldParsed.hasResumeMap, isFalse);
      expect(oldParsed.resumeMap, isEmpty);
      expect(restoreConfirmMessage(oldParsed), isNot(contains('이어보기')));

      // Legacy snake_case resume_map accepted
      final snakeJson = jsonEncode({
        'format': backupFormat,
        'version': 1,
        'resume_map': {'seq:201': rec.toJson()},
      });
      final snakeParsed = parseBackup(snakeJson);
      expect(snakeParsed.hasResumeMap, isTrue);
      expect(snakeParsed.resumeMap['seq:201']?.url, rec.url);
    });

    test('buildBackupJson and restoreBackup persist and reload resume_map', () async {
      final h = await _makeHarness();
      addTearDown(h.state.dispose);
      const rec = ResumeRecord(
        key: 'seq:301',
        title: '수요예배',
        date: '2026-12-23',
        url: 'https://cdn.yonsei.or.kr/301.mp4',
        thumbnail: '',
        positionMs: 45000,
        durationMs: 1800000,
        updatedAtMs: 1766500000000,
      );
      await h.state.store.saveResumeRecord(rec);
      final exported = await buildBackupJson(h.state);

      // Clear and restore
      await h.state.store.saveResumeMap({});
      h.state.reloadFromStore();
      expect(h.state.sortedResumeList, isEmpty);

      final ok = await restoreBackup(h.state, parseBackup(exported));
      expect(ok, isTrue);
      expect(h.state.sortedResumeList.length, 1);
      expect(h.state.sortedResumeList.first.positionMs, 45000);

      // Restoring an older backup without resumeMap preserves existing resume records
      final oldBackup = parseBackup(jsonEncode({
        'format': backupFormat,
        'version': 1,
        'settings': {'autoPlayNext': false},
      }));
      final okOld = await restoreBackup(h.state, oldBackup);
      expect(okOld, isTrue);
      expect(h.state.sortedResumeList.length, 1);
    });
  });

  group('5.26.187 fullscreen aspect toggle', () {
    testWidgets('toggles BoxFit.contain and BoxFit.cover in fullscreen overlay', (tester) async {
      final h = await _makeHarness();
      addTearDown(h.state.dispose);
      await h.playback.open(_sampleVideo);

      // PlayerScreen renders VideoPlayer via playbackSurface automatically.

      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        AppStateScope(
          state: h.state,
          child: MaterialApp(
            theme: LogosTheme.build(Brightness.light),
            home: const PlayerScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      // Enter fullscreen (wait past kDoubleTapTimeout so single tap resolves in gesture arena)
      await tester.tap(find.byTooltip('전체화면'));
      await tester.pump(const Duration(milliseconds: 400));

      final toggle = find.byKey(const ValueKey('player-fullscreen-fit-toggle'));
      expect(toggle, findsOneWidget);
      expect(find.byKey(const ValueKey('player-video-fitted-cover')), findsNothing);

      // Switch to BoxFit.cover ("화면 채우기 · 가장자리 잘림")
      await tester.tap(toggle);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const ValueKey('player-video-fitted-cover')), findsOneWidget);
      expect(find.text('화면 채우기 · 가장자리 잘림'), findsOneWidget);

      // Switch back to BoxFit.contain ("화면에 맞추기")
      await tester.tap(toggle);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const ValueKey('player-video-fitted-cover')), findsNothing);
      expect(find.text('화면에 맞추기'), findsOneWidget);
    });
  });

  group('5.26.187 watch status card in LiveScreen', () {
    testWidgets('shows unavailable, disconnected, and connected states gracefully', (tester) async {
      // 1) Unavailable -> 확인 안 됨
      final h1 = await _makeHarness(watchStatus: const WatchStatus(available: false));
      addTearDown(h1.state.dispose);
      await tester.pumpWidget(
        AppStateScope(
          state: h1.state,
          child: MaterialApp(
            theme: LogosTheme.build(Brightness.light),
            home: const Scaffold(body: LiveScreen(key: ValueKey('live-1'))),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      // 5.26.215 (P1-5): watch status is inside collapsible 기기 연동 상태.
      final toggle = find.byKey(const ValueKey('live-device-status-toggle'));
      await tester.scrollUntilVisible(toggle, 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('live-watch-status-card')), findsOneWidget);
      expect(find.text('워치 상태 · 확인 안 됨'), findsOneWidget);

      // 2) Available but disconnected -> 연결 안 됨
      final hDisc = await _makeHarness(
        watchStatus: const WatchStatus(available: true, connected: false),
      );
      addTearDown(hDisc.state.dispose);
      await tester.pumpWidget(
        AppStateScope(
          state: hDisc.state,
          child: MaterialApp(
            theme: LogosTheme.build(Brightness.light),
            home: const Scaffold(body: LiveScreen(key: ValueKey('live-disc'))),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      final t2 = find.byKey(const ValueKey('live-device-status-toggle'));
      await tester.scrollUntilVisible(t2, 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(t2);
      await tester.pumpAndSettle();
      expect(find.text('워치 연결 안 됨'), findsOneWidget);

      // 3) Connected with last watch recording
      final h2 = await _makeHarness(
        watchStatus: const WatchStatus(
          available: true,
          connected: true,
          nodeName: 'Galaxy Watch6',
          nodeCount: 1,
          lastAction: 'start',
          lastResult: '교회 라이브 녹음 요청',
          lastAtMs: 1766540000000,
        ),
      );
      addTearDown(h2.state.dispose);
      await tester.pumpWidget(
        AppStateScope(
          state: h2.state,
          child: MaterialApp(
            theme: LogosTheme.build(Brightness.light),
            home: const Scaffold(body: LiveScreen(key: ValueKey('live-2'))),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('워치 연결됨 · Galaxy Watch6'), findsWidgets);
      final t3 = find.byKey(const ValueKey('live-device-status-toggle'));
      await tester.scrollUntilVisible(t3, 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(t3);
      await tester.pumpAndSettle();
      expect(find.textContaining('최근 워치 녹음: 교회 라이브 녹음 요청'), findsOneWidget);
    });
  });

  group('5.26.187 first-capture notification permission flow', () {
    testWidgets('requests notification permission before start and does not block on decline', (
      tester,
    ) async {
      final h = await _makeHarness(permissionResult: false);
      addTearDown(h.state.dispose);

      const channel = MethodChannel('com.church.logosbox/native_engine');
      final events = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'liveCaptureStatuses') {
          return {
            'audio': {'state': 'idle'},
            'video': {'state': 'idle'},
          };
        }
        if (call.method == 'liveCaptureCommand') {
          events.add('capture:${call.arguments['command']}:${call.arguments['kind']}');
          return 'starting';
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      await tester.pumpWidget(
        AppStateScope(
          state: h.state,
          child: MaterialApp(
            theme: LogosTheme.build(Brightness.light),
            home: const Scaffold(
              body: LiveCaptureControl(source: LiveAudioSource.church),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      await tester.tap(find.text('라이브 녹음'));
      await tester.pump(const Duration(milliseconds: 50));

      expect(h.bridge.permissionCalls, 1);
      expect(events, ['capture:start:audio']);

      // Second manual start in same session does not nag again
      await tester.tap(find.text('라이브 녹화'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(h.bridge.permissionCalls, 1);
      expect(events, ['capture:start:audio', 'capture:start:video']);

      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
