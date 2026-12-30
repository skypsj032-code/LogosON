import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/screens/home_screen.dart';
import 'package:logosbox_app/screens/more_screen.dart';
import 'package:logosbox_app/screens/player_screen.dart';
import 'package:logosbox_app/screens/settings_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

class _FakeController extends VideoPlayerController {
  _FakeController(String url, {this.isLive = false}) : super.networkUrl(Uri.parse(url));

  final bool isLive;
  bool disposed = false;
  double? lastVolume;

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
    if (disposed) return;
    value = value.copyWith(isPlaying: true);
  }

  @override
  Future<void> pause() async {
    if (disposed) return;
    value = value.copyWith(isPlaying: false);
  }

  @override
  Future<void> seekTo(Duration position) async {
    if (disposed) return;
    value = value.copyWith(position: position);
  }

  @override
  Future<void> setPlaybackSpeed(double speed) async {
    value = value.copyWith(playbackSpeed: speed);
  }

  @override
  Future<void> setVolume(double volume) async {
    if (disposed) return;
    lastVolume = volume.clamp(0.0, 1.0);
    value = value.copyWith(volume: volume.clamp(0.0, 1.0));
  }

  int? selectedTrack;

  @override
  bool isVideoTrackSupportAvailable() => true;

  @override
  Future<List<VideoTrack>> getVideoTracks() async => const [
        VideoTrack(id: 'a', isSelected: true, width: 1920, height: 1080),
        VideoTrack(id: 'b', isSelected: false, width: 1280, height: 720),
        VideoTrack(id: 'c', isSelected: false, width: 640, height: 360),
      ];

  @override
  Future<void> selectVideoTrack(VideoTrack? track) async {
    selectedTrack = track?.height;
  }

  void simulateCompleted() {
    value = value.copyWith(
      position: value.duration,
      isPlaying: false,
      isCompleted: true,
    );
  }

  @override
  // ignore: must_call_super
  Future<void> dispose() async {
    disposed = true;
  }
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
const _v2 = VideoItem(
  title: '주일 3부 예배 - 은혜의 자리',
  date: '2026-12-14',
  url: 'https://cdn.yonsei.or.kr/102.mp4',
  seq: '102',
  category: '예배',
);
const _v3 = VideoItem(
  title: '은혜의 찬양',
  date: '2026-12-10',
  url: 'https://cdn.yonsei.or.kr/202.mp4',
  seq: '202',
);

AppState _buildState(LocalStore store, PlaybackController playback) {
  final client = MockClient((req) async {
    final uri = req.url.toString();
    if (uri.contains('liveurl.php')) {
      return _jsonOk({
        'liveflag': 'Y',
        'url': 'https://cdn.yonsei.or.kr/live.m3u8',
        'livebr': '실시간 예배 방송 중',
      });
    }
    if (uri.contains('tv_home.php')) {
      return _jsonOk([
        {
          'key': 'B139',
          'category': '예배',
          'items': [
            {
              'videos': [
                {
                  'seq': 101,
                  'title': _v1.title,
                  'date': _v1.date,
                  'url': _v1.url,
                },
                {
                  'seq': 102,
                  'title': _v2.title,
                  'date': _v2.date,
                  'url': _v2.url,
                },
              ],
            },
          ],
        },
      ]);
    }
    if (uri.contains('tv_list.php')) {
      return _jsonOk([
        {'seq': 202, 'title': _v3.title, 'date': _v3.date, 'url': _v3.url},
      ]);
    }
    if (uri.contains('v1/trends')) {
      return _jsonOk({'terms': <String>[]});
    }
    return http.Response('Not found', 404);
  });
  return AppState(
    store: store,
    api: ChurchApi(client: client),
    guideApi: ChurchGuideApi(client: client),
    playback: playback,
  );
}

class _Harness {
  _Harness(this.store, this.playback, this.state, this.created);
  final LocalStore store;
  final PlaybackController playback;
  final AppState state;
  final List<_FakeController> created;
  _FakeController get current => playback.controller! as _FakeController;
}

Future<_Harness> _harness({Map<String, Object> prefs = const {}}) async {
  SharedPreferences.setMockInitialValues({
    'logoson.phone_options_imported_v1': true,
    ...prefs,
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
  return _Harness(store, playback, _buildState(store, playback), created);
}

Widget _app(_Harness h, Widget home) => AppStateScope(
      state: h.state,
      child: AnimatedBuilder(
        animation: h.state,
        builder: (_, _) => MaterialApp(
          theme: LogosTheme.build(Brightness.light),
          home: home,
        ),
      ),
    );

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void _phone(WidgetTester tester) {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(390, 900);
  addTearDown(tester.view.reset);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final name in [
      'com.church.logosbox/native_engine',
      'logoson/live-engine',
      'logoson/deep-link',
    ]) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (call) async => null);
    }
  });

  group('5.26.180 muted live preview + sound toggle', () {
    testWidgets('preview starts muted (volume 0), toggle sound on/off', (tester) async {
      _phone(tester);
      final h = await _harness();
          await tester.pumpWidget(_app(h, const Scaffold(body: HomeScreen())));
      await _settle(tester);

      // 5.26.202: the muted preview now starts automatically.
      expect(find.text('미리보기 끄기'), findsOneWidget);
      expect(find.text('소리 켜기'), findsOneWidget);
      await _settle(tester);

      expect(h.playback.isLive, isTrue);
      expect(h.playback.hasSession, isTrue);
      expect(h.playback.isMuted, isTrue);
      expect(h.current.lastVolume, 0.0);
      expect(h.current.value.volume, 0.0);
      expect(find.text('미리보기 끄기'), findsOneWidget);
      expect(find.text('소리 켜기'), findsOneWidget);
      expect(find.text('음소거'), findsNothing);

      await tester.tap(find.text('소리 켜기'));
      await _settle(tester);
      expect(h.playback.isMuted, isFalse);
      expect(h.current.value.volume, 1.0);
      expect(find.text('음소거'), findsOneWidget);
      expect(find.text('소리 켜기'), findsNothing);

      await tester.tap(find.text('음소거'));
      await _settle(tester);
      expect(h.playback.isMuted, isTrue);
      expect(h.current.value.volume, 0.0);
      expect(find.text('소리 켜기'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });

    testWidgets('entering full player from muted preview restores sound', (tester) async {
      _phone(tester);
      final h = await _harness();
          await tester.pumpWidget(_app(h, const Scaffold(body: HomeScreen())));
      await _settle(tester);
      // 5.26.202: auto-started muted preview.
      expect(find.text('미리보기 끄기'), findsOneWidget);
      expect(h.playback.isMuted, isTrue);
      expect(h.current.value.volume, 0.0);

      await tester.tap(find.text('생방송 보기'));
      await _settle(tester);
      expect(find.byType(PlayerScreen), findsOneWidget);
      expect(h.playback.isMuted, isFalse);
      expect(h.playback.controller!.value.volume, 1.0);

      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });

    testWidgets('controller: startMuted applies 0.0 and keeps mute across controller use', (tester) async {
      final h = await _harness();
          await h.playback.open(_live, isLive: true, startMuted: true);
      expect(h.playback.isMuted, isTrue);
      expect(h.current.value.volume, 0.0);

      await h.playback.setMuted(false);
      expect(h.playback.isMuted, isFalse);
      expect(h.current.value.volume, 1.0);

      await h.playback.toggleMuted();
      expect(h.playback.isMuted, isTrue);
      expect(h.current.value.volume, 0.0);

      // A normal (non-preview) open starts with sound.
      await h.playback.open(_v1);
      expect(h.playback.isMuted, isFalse);
      expect(h.current.value.volume, 1.0);
      h.state.dispose();
    });
  });

  group('5.26.180 related-video autoplay', () {
    test('defaults to ON', () async {
      final h = await _harness();
          expect(h.playback.autoPlayNext, isTrue);
      expect(h.store.loadAutoPlayNext(), isTrue);
      h.state.dispose();
    });

    test('persists via SharedPreferences key autoplay_next_related', () async {
      final h = await _harness();
      await h.playback.setAutoPlayNext(false);
      expect(h.playback.autoPlayNext, isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('autoplay_next_related'), isFalse);

      final reloaded = PlaybackController(store: await LocalStore.open());
      addTearDown(reloaded.dispose);
      expect(reloaded.autoPlayNext, isFalse);

      await reloaded.setAutoPlayNext(true);
      expect(prefs.getBool('autoplay_next_related'), isTrue);
      final again = PlaybackController(store: await LocalStore.open());
      addTearDown(again.dispose);
      expect(again.autoPlayNext, isTrue);
      h.playback.dispose();
    });

    test('stored OFF is loaded on startup', () async {
      final h = await _harness(prefs: {'autoplay_next_related': false});
          expect(h.playback.autoPlayNext, isFalse);
      h.state.dispose();
    });

    testWidgets('ON: schedules 10s countdown and auto-advances to related video', (tester) async {
      final h = await _harness();
          await h.playback.open(_v1);
      h.playback.setFallbackPlaylist(const [_v1, _v2]);
      expect(h.playback.nextVideo?.url, _v2.url);

      h.current.simulateCompleted();
      expect(h.playback.autoplaySeconds, 10);
      await tester.pump(const Duration(seconds: 10));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(h.playback.currentVideo?.url, _v2.url);
      h.state.dispose();
    });

    testWidgets('OFF: no countdown and no auto-advance after video ends', (tester) async {
      final h = await _harness();
          await h.playback.setAutoPlayNext(false);
      await h.playback.open(_v1);
      h.playback.setFallbackPlaylist(const [_v1, _v2]);

      h.current.simulateCompleted();
      expect(h.playback.autoplaySeconds, isNull);
      await tester.pump(const Duration(seconds: 15));
      await tester.pump();
      expect(h.playback.currentVideo?.url, _v1.url);
      expect(h.playback.autoplaySeconds, isNull);

      // Turning it back ON re-enables autoplay scheduling on a later completion.
      await h.playback.setAutoPlayNext(true);
      await h.playback.seekTo(const Duration(minutes: 10));
      await h.playback.togglePlayPause();
      h.current.simulateCompleted();
      expect(h.playback.autoplaySeconds, 10);
      // Turning it OFF while counting down cancels the countdown.
      await h.playback.setAutoPlayNext(false);
      expect(h.playback.autoplaySeconds, isNull);
      await tester.pump(const Duration(seconds: 12));
      expect(h.playback.currentVideo?.url, _v1.url);
      h.state.dispose();
    });

    testWidgets('player: countdown overlay visible in portrait, related header switch toggles', (tester) async {
      _phone(tester);
      final h = await _harness();
          await h.playback.open(_v1, playlist: const [_v1, _v2]);
      await tester.pumpWidget(_app(h, const PlayerScreen()));
      await _settle(tester);

      expect(find.byTooltip('전체화면 닫기'), findsNothing);
      final sw = find.byKey(const ValueKey('related-autoplay-switch'));
      await tester.scrollUntilVisible(sw, 200, scrollable: find.byType(Scrollable).first);
      expect(sw, findsOneWidget);
      expect(tester.widget<Switch>(sw).value, isTrue);

      h.current.simulateCompleted();
      await tester.pump();
      expect(h.playback.autoplaySeconds, 10);
      expect(find.text('10초 뒤 다음 영상'), findsOneWidget);
      expect(find.text('취소'), findsWidgets);

      await tester.tap(sw);
      await tester.pump();
      expect(h.playback.autoPlayNext, isFalse);
      expect(tester.widget<Switch>(sw).value, isFalse);
      expect(h.playback.autoplaySeconds, isNull);
      expect(find.text('10초 뒤 다음 영상'), findsNothing);
      await tester.pump(const Duration(seconds: 12));
      expect(h.playback.currentVideo?.url, _v1.url);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('autoplay_next_related'), isFalse);

      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });

    testWidgets('settings: 관련 영상 자동 재생 switch defaults ON and syncs with player state', (tester) async {
      _phone(tester);
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('com.church.logosbox/native_engine'),
              (call) async => call.method == 'getCapabilities' ? {'platform': 'android', 'sdkInt': 34} : null);
      final h = await _harness();
      try {
        await h.state.initCapabilities();
        await tester.pumpWidget(_app(h, const SettingsScreen()));
      await _settle(tester);

      expect(find.widgetWithText(SwitchListTile, '관련 영상 자동 재생'), findsNothing);
      expect(h.playback.autoPlayNext, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      await h.playback.open(_v1, playlist: const [_v1, _v2]);
      await tester.pumpWidget(_app(h, const PlayerScreen()));
      await _settle(tester);
      final tile = find.byKey(const ValueKey('related-autoplay-switch'));
      await tester.scrollUntilVisible(tile, 200, scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(tile);
      await _settle(tester);
      expect(tile, findsOneWidget);
      expect(tester.widget<Switch>(tile).value, isTrue);

      await tester.tap(tile);
      await _settle(tester);
      expect(h.playback.autoPlayNext, isFalse);
      expect(tester.widget<Switch>(tile).value, isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('autoplay_next_related'), isFalse);

      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });

  group('5.26.180 phase2 hidden', () {
    testWidgets('MoreScreen does not show phase2 or 실행 플랫폼 · 엔진', (tester) async {
      _phone(tester);
      final h = await _harness();
          await tester.pumpWidget(_app(h, const Scaffold(body: MoreScreen())));
      await _settle(tester);
      expect(find.text('더보기'), findsOneWidget);
      expect(find.textContaining('phase2'), findsNothing);
      expect(find.textContaining('실행 플랫폼'), findsNothing);
      expect(find.textContaining('엔진'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });
  });

  group('5.26.180 prominent quality button', () {
    testWidgets('화질 · 자동 visible on PlayerScreen without opening 재생 도구; opens 화질 설정 sheet', (tester) async {
      _phone(tester);
      final h = await _harness();
          await h.playback.open(_v1, playlist: const [_v1, _v2]);
      await tester.pumpWidget(_app(h, const PlayerScreen()));
      await _settle(tester);

      expect(find.text('화질 설정'), findsNothing);
      // 5.26.215 (P1-1): portrait VOD shows quality in header 1 place (overlay pill hidden).
      expect(find.byKey(const ValueKey('quality-overlay-button')), findsNothing);
      final panel = find.byKey(const ValueKey('quality-panel-button'));
      // 5.26.209: 화질 is fixed on the top app bar.
      await tester.ensureVisible(panel);
      await _settle(tester);
      expect(panel, findsOneWidget);
      expect(find.descendant(of: panel, matching: find.text('자동')), findsOneWidget);

      await tester.tap(panel);
      await _settle(tester);
      expect(find.text('화질 설정'), findsOneWidget);
      for (final label in ['자동(권장)', '1080p', '720p', '480p', '360p']) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('quality-option-720')));
      await _settle(tester);
      expect(find.text('화질 설정'), findsNothing);
      expect(h.playback.qualityHeight, 720);
      expect(find.descendant(of: panel, matching: find.text('720p')), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });

    testWidgets('overlay 화질 button opens the same sheet', (tester) async {
      _phone(tester);
      final h = await _harness();
          await h.playback.open(_v1, playlist: const [_v1, _v2]);
      await tester.pumpWidget(_app(h, const PlayerScreen()));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('quality-panel-button')));
      await _settle(tester);
      expect(find.text('화질 설정'), findsOneWidget);
      expect(find.text('자동(권장)'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('quality-option-0')));
      await _settle(tester);
      expect(h.playback.qualityHeight, 0);

      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });
  });
}
