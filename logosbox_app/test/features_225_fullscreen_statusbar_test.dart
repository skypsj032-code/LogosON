import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/screens/player_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

class _FakeController extends VideoPlayerController {
  _FakeController(String url) : super.networkUrl(Uri.parse(url));

  @override
  Future<void> initialize() async {
    value = VideoPlayerValue(
      duration: const Duration(minutes: 45),
      size: const Size(1280, 720),
      isInitialized: true,
    );
  }

  @override
  Future<void> play() async => value = value.copyWith(isPlaying: true);

  @override
  Future<void> pause() async => value = value.copyWith(isPlaying: false);

  @override
  Future<void> seekTo(Duration position) async =>
      value = value.copyWith(position: position, isCompleted: false);

  @override
  Future<void> setPlaybackSpeed(double speed) async =>
      value = value.copyWith(playbackSpeed: speed);

  @override
  Future<void> setVolume(double volume) async =>
      value = value.copyWith(volume: volume.clamp(0.0, 1.0));

  @override
  // ignore: must_call_super
  Future<void> dispose() async {}
}

const _sampleVideo = VideoItem(
  title: '주일 2부 예배 - 믿음의 역사',
  date: '2026-12-31',
  url: 'https://cdn.yonsei.or.kr/sermon.mp4',
  seq: '225',
  category: '예배',
);

const _nativeChannel = MethodChannel('com.church.logosbox/native_engine');
const _pipChannel = MethodChannel('logoson/pip');

class _UiCall {
  const _UiCall(this.method, this.arguments);
  final String method;
  final Object? arguments;

  bool get isImmersiveSticky =>
      method == 'SystemChrome.setEnabledSystemUIMode' &&
      arguments == 'SystemUiMode.immersiveSticky';

  bool get isManualTopOnly =>
      method == 'SystemChrome.setEnabledSystemUIOverlays' &&
      arguments is List &&
      listEquals(arguments as List, const ['SystemUiOverlay.top']);

  bool get isManualAll =>
      method == 'SystemChrome.setEnabledSystemUIOverlays' &&
      arguments is List &&
      listEquals(
        arguments as List,
        const ['SystemUiOverlay.top', 'SystemUiOverlay.bottom'],
      );
}

Future<({AppState state, PlaybackController playback, List<_UiCall> uiCalls})>
    _mountPlayer(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true});
  final uiCalls = <_UiCall>[];
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'SystemChrome.setEnabledSystemUIMode' ||
        call.method == 'SystemChrome.setEnabledSystemUIOverlays') {
      uiCalls.add(_UiCall(call.method, call.arguments));
    }
    return null;
  });
  messenger.setMockMethodCallHandler(_nativeChannel, (call) async {
    if (call.method == 'getCapabilities') {
      return {
        'platform': 'android',
        'sdkInt': 35,
        'supportsPip': true,
        'supportsBackgroundRecording': true,
        'supportsWearSync': false,
        'engineStage': 'phase2',
      };
    }
    return null;
  });
  messenger.setMockMethodCallHandler(_pipChannel, (_) async => false);
  addTearDown(() {
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    messenger.setMockMethodCallHandler(_nativeChannel, null);
    messenger.setMockMethodCallHandler(_pipChannel, null);
  });

  final store = await LocalStore.open();
  final client = MockClient((req) async {
    if (req.url.toString().contains('tv_home.php')) {
      return http.Response(jsonEncode(<Object>[]), 200);
    }
    return http.Response('[]', 200);
  });
  final playback = PlaybackController(
    store: store,
    controllerBuilder: (video, isLive) => _FakeController(video.url),
  );
  final state = AppState(
    store: store,
    api: ChurchApi(client: client),
    guideApi: ChurchGuideApi(client: client),
    playback: playback,
  );
  await state.initCapabilities();
  await playback.open(_sampleVideo);

  tester.view.physicalSize = const Size(412, 860);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    AppStateScope(
      state: state,
      child: AnimatedBuilder(
        animation: state,
        builder: (_, _) => MaterialApp(
          theme: LogosTheme.build(Brightness.light),
          home: const PlayerScreen(),
        ),
      ),
    ),
  );
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 80));
  }
  return (state: state, playback: playback, uiCalls: uiCalls);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
  });

  group('5.26.225 fullscreen top status bar control', () {
    testWidgets(
      'syncs immersiveSticky while playing, manual+top on tap/pause, 3s auto-hide, lock, exit, PiP, and dispose',
      (tester) async {
        final h = await _mountPlayer(tester);
        addTearDown(h.state.dispose);

        // Enter fullscreen while playing.
        await tester.tap(find.byTooltip('전체화면'));
        await tester.pump(const Duration(milliseconds: 100));
        expect(h.uiCalls.last.isManualTopOnly, isTrue);

        // After 3 seconds of active playback, overlay & status bar hide -> immersiveSticky.
        await tester.pump(const Duration(seconds: 3, milliseconds: 100));
        expect(h.uiCalls.last.isImmersiveSticky, isTrue);

        // Tapping video center reveals overlay + top status bar, then returns to immersiveSticky after 3s.
        final stage = find.byKey(const ValueKey('playback-stage'));
        await tester.tapAt(tester.getCenter(stage));
        await tester.pump(const Duration(milliseconds: 400));
        expect(h.uiCalls.last.isManualTopOnly, isTrue);

        await tester.pump(const Duration(seconds: 3, milliseconds: 100));
        expect(h.uiCalls.last.isImmersiveSticky, isTrue);

        // Pausing while hidden brings back manual+top and keeps it visible past 3 seconds.
        await h.playback.togglePlayPause();
        await tester.pump(const Duration(milliseconds: 100));
        expect(h.playback.isPlaying, isFalse);
        expect(h.uiCalls.last.isManualTopOnly, isTrue);

        await tester.pump(const Duration(seconds: 5));
        expect(h.uiCalls.last.isManualTopOnly, isTrue);

        // Locking in fullscreen immediately enters immersiveSticky.
        await tester.tap(find.byTooltip('화면 잠금'));
        await tester.pump(const Duration(milliseconds: 100));
        expect(h.uiCalls.last.isImmersiveSticky, isTrue);

        // Unlocking restores manual+top (still paused).
        await tester.tap(find.byTooltip('화면 잠금 해제'));
        await tester.pump(const Duration(milliseconds: 100));
        expect(h.uiCalls.last.isManualTopOnly, isTrue);

        // Entering PiP while in fullscreen restores SystemUiOverlay.values.
        const pipCodec = StandardMethodCodec();
        await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          'logoson/pip',
          pipCodec.encodeMethodCall(const MethodCall('visible', true)),
          (_) {},
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(h.state.inPip, isTrue);
        expect(h.uiCalls.last.isManualAll, isTrue);

        // Leaving PiP returns to fullscreen state (paused -> manual+top).
        await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          'logoson/pip',
          pipCodec.encodeMethodCall(const MethodCall('visible', false)),
          (_) {},
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(h.uiCalls.last.isManualTopOnly, isTrue);

        // Resuming playback then exiting fullscreen restores SystemUiOverlay.values.
        await h.playback.togglePlayPause();
        await tester.pump(const Duration(seconds: 3, milliseconds: 100));
        expect(h.uiCalls.last.isImmersiveSticky, isTrue);

        await tester.tapAt(tester.getCenter(stage));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.byTooltip('전체화면 닫기'));
        await tester.pump(const Duration(milliseconds: 100));
        expect(h.uiCalls.last.isManualAll, isTrue);

        // Re-enter fullscreen, hide to immersiveSticky, then dispose -> unconditionally restores all overlays.
        await tester.tap(find.byTooltip('전체화면'));
        await tester.pump(const Duration(seconds: 3, milliseconds: 100));
        expect(h.uiCalls.last.isImmersiveSticky, isTrue);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(h.uiCalls.last.isManualAll, isTrue);
      },
    );

    testWidgets('video stage rect stays at 0px shift when status bar padding toggles in fullscreen',
        (tester) async {
      final h = await _mountPlayer(tester);
      addTearDown(h.state.dispose);

      tester.view.physicalSize = const Size(840, 390);
      tester.view.devicePixelRatio = 1.0;
      tester.view.padding = const FakeViewPadding(top: 0, bottom: 0, left: 0, right: 0);
      tester.view.viewPadding = const FakeViewPadding(top: 28, bottom: 0, left: 0, right: 0);
      await tester.pump();

      await tester.tap(find.byTooltip('전체화면'));
      await tester.pump(const Duration(milliseconds: 100));

      final stage = find.byKey(const ValueKey('playback-stage'));
      final rectHiddenBar = tester.getRect(stage);
      expect(rectHiddenBar, const Rect.fromLTWH(0, 0, 840, 390));

      // Simulate status bar appearing (padding.top changes 0 -> 28).
      tester.view.padding = const FakeViewPadding(top: 28, bottom: 0, left: 0, right: 0);
      await tester.pump(const Duration(milliseconds: 100));

      final rectShownBar = tester.getRect(stage);
      expect(rectShownBar, rectHiddenBar);
      expect(find.byKey(const ValueKey('player-fullscreen-top-scrim')), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    test('Android MainActivity applies edge-to-edge fullscreen window and safe server capture download',
        () {
      final mainActivity = File(
        'android/app/src/main/kotlin/com/church/logosbox/logosbox_app/MainActivity.kt',
      ).readAsStringSync();
      expect(mainActivity, contains('WindowCompat.setDecorFitsSystemWindows(window, false)'));
      expect(mainActivity, contains('Color.TRANSPARENT'));
      expect(mainActivity, contains('LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES'));
      expect(mainActivity, contains('"saveServerCapture"'));
      expect(mainActivity, contains('instanceFollowRedirects = false'));
      expect(mainActivity, contains('logoson-live.search-trends.workers.dev'));
    });
  });
}
