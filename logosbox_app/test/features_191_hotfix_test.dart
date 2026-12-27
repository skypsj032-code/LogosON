import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/screens/local_saved_media.dart';
import 'package:logosbox_app/screens/player_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:logosbox_app/widgets/live_capture_control.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

class _FakeController extends VideoPlayerController {
  _FakeController(String url, {this.isLive = false})
    : super.networkUrl(Uri.parse(url));

  final bool isLive;
  int playCalls = 0;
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
  Future<void> play() async {
    playCalls++;
    value = value.copyWith(isPlaying: true);
  }

  @override
  Future<void> pause() async {
    pauseCalls++;
    value = value.copyWith(isPlaying: false);
  }

  @override
  Future<void> seekTo(Duration position) async {
    value = value.copyWith(position: position);
  }

  @override
  Future<void> setPlaybackSpeed(double speed) async {
    value = value.copyWith(playbackSpeed: speed);
  }

  @override
  Future<void> setVolume(double volume) async {
    value = value.copyWith(volume: volume.clamp(0.0, 1.0));
  }

  @override
  bool isVideoTrackSupportAvailable() => true;

  @override
  Future<List<VideoTrack>> getVideoTracks() async => const [
    VideoTrack(id: 'a', isSelected: true, width: 1920, height: 1080),
    VideoTrack(id: 'b', isSelected: false, width: 1280, height: 720),
  ];

  @override
  Future<void> selectVideoTrack(VideoTrack? track) async {}

  void emitPosition(Duration position) {
    value = value.copyWith(position: position);
  }

  @override
  // ignore: must_call_super
  Future<void> dispose() async {}
}

http.Response _jsonOk(Object body) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  200,
  headers: const {'content-type': 'application/json; charset=utf-8'},
);

const _live = VideoItem(
  title: '연세중앙교회 실시간 방송',
  date: '',
  url: 'https://cdn.yonsei.or.kr/live.m3u8',
  category: '생방송',
);
const _v1 = VideoItem(
  title: '주일 2부 예배 - 믿음의 역사',
  date: '2026-12-14',
  url: 'https://cdn.yonsei.or.kr/101.mp4',
  seq: '101',
  category: '예배',
);

class _Harness {
  _Harness(this.playback, this.state, this.created);
  final PlaybackController playback;
  final AppState state;
  final List<_FakeController> created;
  _FakeController get current => playback.controller! as _FakeController;
}

Future<_Harness> _harness() async {
  SharedPreferences.setMockInitialValues({
    'logoson.phone_options_imported_v1': true,
  });
  final store = await LocalStore.open();
  final created = <_FakeController>[];
  final playback = PlaybackController(
    store: store,
    controllerBuilder: (video, isLive) {
      final c = _FakeController(video.url, isLive: isLive);
      created.add(c);
      return c;
    },
  );
  final client = MockClient((req) async {
    final uri = req.url.toString();
    if (uri.contains('liveurl.php')) {
      return _jsonOk({
        'liveflag': 'Y',
        'url': _live.url,
        'livebr': '실시간 예배 방송 중',
      });
    }
    return http.Response('Not found', 404);
  });
  final state = AppState(
    store: store,
    api: ChurchApi(client: client),
    guideApi: ChurchGuideApi(client: client),
    playback: playback,
  );
  return _Harness(playback, state, created);
}

Widget _app(AppState state, Widget home) => AppStateScope(
  state: state,
  child: AnimatedBuilder(
    animation: state,
    builder: (_, _) =>
        MaterialApp(theme: LogosTheme.build(Brightness.light), home: home),
  ),
);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void _size(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
}

const _native = MethodChannel('com.church.logosbox/native_engine');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('5.26.191 saved video tick isolation', () {
    testWidgets(
      'position ticks do not rebuild the VideoPlayer surface; protected labels kept',
      (tester) async {
        _size(tester, const Size(390, 900));
        final h = await _harness();
        addTearDown(h.state.dispose);
        final saved = _FakeController('content://media/external/video/1');
        await tester.pumpWidget(
          _app(
            h.state,
            LocalSavedMedia(
              uri: Uri.parse('content://media/external/video/1'),
              title: '라이브 녹화 테스트',
              video: true,
              controller: saved,
            ),
          ),
        );
        await _settle(tester);

        final videoFinder = find.byType(VideoPlayer);
        expect(videoFinder, findsOneWidget);
        final before = tester.widget<VideoPlayer>(videoFinder);
        final beforeElement = tester.element(videoFinder);
        expect(
          find.ancestor(
            of: videoFinder,
            matching: find.byType(RepaintBoundary),
          ),
          findsWidgets,
        );
        expect(find.bySemanticsLabel(RegExp('저장 영상 재생 중')), findsOneWidget);

        for (var sec = 1; sec <= 5; sec++) {
          saved.emitPosition(Duration(seconds: sec));
          await tester.pump();
        }
        final after = tester.widget<VideoPlayer>(videoFinder);
        expect(
          identical(before, after),
          isTrue,
          reason: 'VideoPlayer widget instance must be reused across position ticks',
        );
        expect(identical(beforeElement, tester.element(videoFinder)), isTrue);
        // The position-dependent controls still follow the ticks.
        expect(find.text('00:05'), findsWidgets);

        await saved.pause();
        await tester.pump();
        expect(find.bySemanticsLabel(RegExp('저장 영상 일시정지')), findsOneWidget);
        expect(
          identical(before, tester.widget<VideoPlayer>(videoFinder)),
          isTrue,
        );

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets('saved audio keeps 녹음 재생 중 / 녹음 재생 완료 labels', (tester) async {
      _size(tester, const Size(390, 900));
      final h = await _harness();
      addTearDown(h.state.dispose);
      final saved = _FakeController('content://media/external/audio/1');
      await tester.pumpWidget(
        _app(
          h.state,
          LocalSavedMedia(
            uri: Uri.parse('content://media/external/audio/1'),
            title: '녹음 테스트',
            video: false,
            controller: saved,
          ),
        ),
      );
      await _settle(tester);
      expect(find.text('녹음 재생 중'), findsOneWidget);
      saved.value = saved.value.copyWith(isPlaying: false, isCompleted: true);
      await tester.pump();
      expect(find.text('녹음 재생 완료'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('5.26.191 live capture 수신 불안정 summary', () {
    test('gapCount counts comma-separated non-empty entries', () {
      expect(gapCount(''), 0);
      expect(gapCount('21:27:26-21:27:27'), 1);
      expect(
        gapCount('21:27:26-21:27:27, 21:42:51-21:42:53, 22:03:28-22:03:29'),
        3,
      );
    });

    testWidgets(
      'shows 수신 불안정 N회 instead of raw timestamps, keeps 파일 확인 및 저장 중…',
      (tester) async {
        _size(tester, const Size(360, 800));
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(_native, (call) async {
          if (call.method == 'liveCaptureStatuses') {
            return {
              'audio': {
                'state': 'audio',
                'elapsed': 60,
                'gaps': '21:27:25-21:27:27, 21:35:11-21:35:13',
              },
              'video': {
                'state': 'saving',
                'gaps':
                    '21:27:26-21:27:27, 21:42:51-21:42:53, 22:03:28-22:03:29',
              },
            };
          }
          return null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(_native, null));
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: LiveCaptureControl(source: LiveAudioSource.church),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text('수신 불안정 2회'), findsOneWidget);
        expect(find.text('수신 불안정 3회'), findsOneWidget);
        expect(find.textContaining('21:42:51'), findsNothing);
        expect(find.text('파일 확인 및 저장 중…'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  });

  group('5.26.191 live auto-play suppression while capture active', () {
    Future<void> withCapture(
      WidgetTester tester,
      Map<String, Object?> statuses,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(_native, (call) async {
        if (call.method == 'liveCaptureStatuses') return statuses;
        if (call.method == 'logInfo') return true;
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(_native, null);
        debugDefaultTargetPlatformOverride = null;
      });
    }

    testWidgets(
      'live open stays paused (prepared) when live recording is active',
      (tester) async {
        await withCapture(tester, {
          'audio': {'state': 'audio'},
          'video': {'state': 'video'},
        });
        final h = await _harness();
        addTearDown(h.state.dispose);
        await h.playback.open(
          _live,
          isLive: true,
          liveAudioSource: LiveAudioSource.church,
        );
        expect(h.current.playCalls, 0);
        expect(h.playback.isPlaying, isFalse);
        expect(h.playback.controller!.value.isInitialized, isTrue);

        // Manual Play still starts immediately.
        await h.playback.togglePlayPause();
        expect(h.current.playCalls, 1);
        expect(h.playback.isPlaying, isTrue);
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets('live open auto-plays when no capture is active', (
      tester,
    ) async {
      await withCapture(tester, {
        'audio': {'state': 'idle'},
        'video': {'state': 'saved'},
      });
      final h = await _harness();
      addTearDown(h.state.dispose);
      await h.playback.open(
        _live,
        isLive: true,
        liveAudioSource: LiveAudioSource.church,
      );
      expect(h.current.playCalls, 1);
      expect(h.playback.isPlaying, isTrue);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('VOD open is unaffected by an active capture', (tester) async {
      await withCapture(tester, {
        'audio': {'state': 'audio'},
        'video': {'state': 'idle'},
      });
      final h = await _harness();
      addTearDown(h.state.dispose);
      await h.playback.open(_v1);
      expect(h.playback.isPlaying, isTrue);
      debugDefaultTargetPlatformOverride = null;
    });
  });

  group('5.26.191 live action bar at 360dp', () {
    testWidgets('live portrait: no duplicate 화질 pill, 재생 도구 fully visible', (
      tester,
    ) async {
      _size(tester, const Size(360, 800));
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(_native, (call) async {
        if (call.method == 'liveCaptureStatuses') {
          return {
            'audio': {'state': 'idle'},
            'video': {'state': 'idle'},
          };
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(_native, null));
      final h = await _harness();
      addTearDown(h.state.dispose);
      await h.playback.open(
        _live,
        isLive: true,
        liveAudioSource: LiveAudioSource.church,
      );
      await tester.pumpWidget(_app(h.state, const PlayerScreen()));
      await _settle(tester);

      expect(
        find.byKey(const ValueKey('quality-overlay-button')),
        findsNothing,
      );
      final bar = find.byKey(const ValueKey('player-action-bar'));
      expect(bar, findsOneWidget);
      final more = find.byKey(const ValueKey('player-more-button'));
      expect(more, findsOneWidget);
      expect(
        find.byKey(const ValueKey('quality-panel-button')),
        findsOneWidget,
      );
      final barRect = tester.getRect(bar);
      final moreRect = tester.getRect(more);
      expect(moreRect.right, lessThanOrEqualTo(barRect.right + 0.01));
      expect(moreRect.left, greaterThanOrEqualTo(barRect.left - 0.01));
      expect(moreRect.right, lessThanOrEqualTo(360.0));
      expect(barRect.right, lessThanOrEqualTo(360.0));
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('VOD portrait keeps the overlay 화질 button', (tester) async {
      _size(tester, const Size(360, 800));
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(_native, (call) async {
        if (call.method == 'liveCaptureStatuses') {
          return {
            'audio': {'state': 'idle'},
            'video': {'state': 'idle'},
          };
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(_native, null));
      final h = await _harness();
      addTearDown(h.state.dispose);
      await h.playback.open(_v1);
      await tester.pumpWidget(_app(h.state, const PlayerScreen()));
      await _settle(tester);
      expect(find.byKey(const ValueKey('quality-panel-button')), findsOneWidget);
      expect(find.byKey(const ValueKey('quality-overlay-button')), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
