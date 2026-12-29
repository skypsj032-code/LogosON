import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/app.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/screens/library_screen.dart';
import 'package:logosbox_app/screens/player_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:logosbox_app/theme/logos_tokens.dart';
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
  Future<void> play() async => value = value.copyWith(isPlaying: true);
  @override
  Future<void> pause() async => value = value.copyWith(isPlaying: false);
  @override
  Future<void> seekTo(Duration position) async => value = value.copyWith(position: position);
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

const _v1 = VideoItem(
  title: '주일 2부 예배 - 믿음의 역사',
  date: '2026-12-14',
  url: 'https://cdn.yonsei.or.kr/101.mp4',
  seq: '101',
  category: '예배',
);

http.Response _jsonOk(Object body) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      200,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

class _H {
  _H(this.playback, this.state);
  final PlaybackController playback;
  final AppState state;
}

Future<_H> _harness({Map<String, Object> prefs = const {}}) async {
  SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true, ...prefs});
  final store = await LocalStore.open();
  final client = MockClient((req) async {
    final uri = req.url.toString();
    if (uri.contains('liveurl.php')) {
      return _jsonOk({'liveflag': 'Y', 'url': 'https://cdn.yonsei.or.kr/live.m3u8', 'livebr': '실시간 예배 방송 중'});
    }
    if (uri.contains('tv_home.php')) {
      return _jsonOk([
        {
          'key': 'B139',
          'category': '예배',
          'items': [
            {
              'videos': [
                {'seq': 101, 'title': _v1.title, 'date': _v1.date, 'url': _v1.url},
              ],
            },
          ],
        },
      ]);
    }
    if (uri.contains('v1/trends')) return _jsonOk({'terms': <String>[]});
    return http.Response('Not found', 404);
  });
  final playback = PlaybackController(
    store: store,
    controllerBuilder: (video, isLive) => _FakeController(video.url, isLive: isLive),
  );
  final state = AppState(
    store: store,
    api: ChurchApi(client: client),
    guideApi: ChurchGuideApi(client: client),
    playback: playback,
  );
  return _H(playback, state);
}

Widget _app(_H h, Widget home) => AppStateScope(
      state: h.state,
      child: AnimatedBuilder(
        animation: h.state,
        builder: (_, _) => MaterialApp(theme: LogosTheme.build(Brightness.light), home: home),
      ),
    );

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void _size(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
}

Future<void> _revealInBar(WidgetTester tester, Finder target) async {
  // 5.26.209: the action bar is a fixed 5-column row without horizontal scroll.
  if (find.descendant(
    of: find.byKey(const ValueKey('player-action-bar')),
    matching: find.byType(Scrollable),
  ).evaluate().isEmpty) {
    return;
  }
  final barScroll = find.descendant(
    of: find.byKey(const ValueKey('player-action-bar')),
    matching: find.byType(Scrollable),
  );
  for (var i = 0; i < 6 && target.evaluate().isEmpty; i++) {
    await tester.drag(barScroll, const Offset(-120, 0));
    await _settle(tester);
  }
  final barRect = tester.getRect(find.byKey(const ValueKey('player-action-bar')));
  var rect = tester.getRect(target);
  if (rect.right > barRect.right) {
    await tester.drag(barScroll, Offset(barRect.right - rect.right - 4, 0));
    await _settle(tester);
  }
  rect = tester.getRect(target);
  if (rect.left < barRect.left) {
    await tester.drag(barScroll, Offset(barRect.left - rect.left + 4, 0));
    await _settle(tester);
  }
}

const _native = MethodChannel('com.church.logosbox/native_engine');
int _listReads = 0;
final _captureCommands = <String>[];
String _captureState = 'idle';
final _haptics = <String>[];

void _mockChannels() {
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  _listReads = 0;
  _captureCommands.clear();
  _captureState = 'idle';
  _haptics.clear();
  messenger.setMockMethodCallHandler(_native, (call) async {
    final args = call.arguments is Map ? call.arguments as Map : const {};
    switch (call.method) {
      case 'getCapabilities':
        return {'platform': 'android', 'sdkInt': 34};
      case 'listRecordings':
        _listReads++;
        return <Object?>[];
      case 'liveCaptureStatuses':
        return {
          'audio': {'state': 'idle'},
          'video': {'state': _captureState, 'canRecover': false, 'elapsed': 12},
        };
      case 'liveCaptureCommand':
        final command = args['command'] as String;
        _captureCommands.add('${args['kind']}:$command');
        if (command == 'start') return _captureState = 'video';
        if (command == 'stop') return _captureState = 'saving';
        return _captureState;
    }
    return null;
  });
  for (final name in ['logoson/live-engine', 'logoson/deep-link']) {
    messenger.setMockMethodCallHandler(MethodChannel(name), (call) async => null);
  }
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'HapticFeedback.vibrate') _haptics.add('${call.arguments}');
    return null;
  });
}

void _clearChannels() {
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(_native, null);
  messenger.setMockMethodCallHandler(SystemChannels.platform, null);
  debugDefaultTargetPlatformOverride = null;
}

const _selection = 'HapticFeedbackType.selectionClick';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(_mockChannels);
  tearDown(_clearChannels);

  group('5.26.185 text scale clamp', () {
    for (final (input, expected) in [(2.0, 2.0), (2.4, 2.0), (0.7, 0.9), (1.1, 1.1)]) {
      testWidgets('system ${input}x is shown as ${expected}x', (tester) async {
        _size(tester, const Size(390, 844));
        tester.platformDispatcher.textScaleFactorTestValue = input;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final h = await _harness();
        await tester.pumpWidget(LogosBoxApp(appState: h.state));
        await _settle(tester);
        final shell = tester.element(find.byType(MainShell));
        expect(MediaQuery.textScalerOf(shell).scale(10), closeTo(10 * expected, 0.001));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        h.state.dispose();
      });
    }
  });

  group('5.26.185 system bar theme sync', () {
    for (final dark in [false, true]) {
      testWidgets('MainShell bars follow ${dark ? 'dark' : 'light'} theme', (tester) async {
        _size(tester, const Size(390, 844));
        final h = await _harness(prefs: {'logosbox.theme_mode': dark ? 'dark' : 'light'});
        await tester.pumpWidget(LogosBoxApp(appState: h.state));
        await _settle(tester);
        final region = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
          find.ancestor(
            of: find.byType(Scaffold).first,
            matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
          ).first,
        );
        final style = region.value;
        final canvas = (dark ? LogosColors.dark : LogosColors.light).canvas;
        expect(style.statusBarColor, Colors.transparent);
        expect(style.statusBarIconBrightness, dark ? Brightness.light : Brightness.dark);
        expect(style.statusBarBrightness, dark ? Brightness.dark : Brightness.light);
        expect(style.systemNavigationBarColor, canvas);
        expect(style.systemNavigationBarIconBrightness, dark ? Brightness.light : Brightness.dark);
        await tester.pumpWidget(const SizedBox.shrink());
        h.state.dispose();
      });
    }

    testWidgets('cover screen is wrapped with the same system bar style', (tester) async {
      _size(tester, const Size(340, 380));
      final h = await _harness(prefs: {'logosbox.theme_mode': 'dark'});
      await tester.pumpWidget(LogosBoxApp(appState: h.state));
      await _settle(tester);
      final regions = tester
          .widgetList<AnnotatedRegion<SystemUiOverlayStyle>>(find.byType(AnnotatedRegion<SystemUiOverlayStyle>));
      expect(regions.any((r) => r.value.systemNavigationBarColor == LogosColors.dark.canvas), isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });

    test('player keeps its own light overlay style', () {
      final src = File('lib/screens/player_screen.dart').readAsStringSync();
      expect(src.contains('value: SystemUiOverlayStyle.light,'), isTrue);
    });
  });

  group('5.26.185 library pull-to-refresh', () {
    testWidgets('RefreshIndicator wraps an always-scrollable list and reloads', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      _size(tester, const Size(390, 844));
      final h = await _harness();
      await tester.pumpWidget(_app(h, const Scaffold(body: LibraryScreen())));
      await _settle(tester);
      final indicator = find.byKey(const ValueKey('library-pull-to-refresh'));
      expect(indicator, findsOneWidget);
      final list = tester.widget<ListView>(find.descendant(of: indicator, matching: find.byType(ListView)).first);
      expect(list.physics, isA<AlwaysScrollableScrollPhysics>());

      final before = _listReads;
      await tester.fling(find.descendant(of: indicator, matching: find.byType(ListView)).first,
          const Offset(0, 320), 1000);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await _settle(tester);
      expect(_listReads, greaterThan(before));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = null;
      h.state.dispose();
    });
  });

  group('5.26.185 key haptics', () {
    testWidgets('bookmark save and speed change trigger selectionClick', (tester) async {
      _size(tester, const Size(390, 900));
      final h = await _harness();
      await h.playback.open(_v1);
      await tester.pumpWidget(_app(h, const PlayerScreen()));
      await _settle(tester);

      final speed = find.byKey(const ValueKey('player-speed-button'));
      await _revealInBar(tester, speed);
      await tester.tap(speed);
      await _settle(tester);
      _haptics.clear();
      await tester.tap(find.byKey(const ValueKey('speed-option-1.25')));
      await _settle(tester);
      expect(_haptics, contains(_selection));

      await tester.tap(find.byKey(const ValueKey('player-more-button')));
      await _settle(tester);
      final pill = find.byKey(const ValueKey('player-bookmark-button'));
      await tester.ensureVisible(pill);
      await tester.tap(pill);
      await _settle(tester);
      _haptics.clear();
      await tester.tap(find.byKey(const ValueKey('bookmark-save-now')));
      await _settle(tester);
      expect(_haptics, contains(_selection));
      expect(h.state.bookmarksFor(_v1).length, 1);
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });

    testWidgets('live capture start and stop trigger selectionClick', (tester) async {
      _size(tester, const Size(390, 844));
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: LiveCaptureControl(source: LiveAudioSource.cts)),
      ));
      await _settle(tester);
      await tester.tap(find.text('라이브 녹화'));
      await _settle(tester);
      expect(_captureCommands, contains('video:start'));
      expect(_haptics.where((h) => h == _selection).length, 1);
      await tester.tap(find.text('녹화 중지·저장'));
      await _settle(tester);
      expect(_captureCommands, contains('video:stop'));
      expect(_haptics.where((h) => h == _selection).length, 2);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('5.26.185 splash parity', () {
    const res = 'android/app/src/main/res';
    test('launch canvas matches Flutter canvas in light and night', () {
      final light = File('$res/values/colors.xml').readAsStringSync();
      final night = File('$res/values-night/colors.xml').readAsStringSync();
      expect(light, contains('<color name="logosbox_launch_canvas">#F7F5F2</color>'));
      expect(night, contains('<color name="logosbox_launch_canvas">#0F0E0D</color>'));
      expect(LogosColors.light.canvas, const Color(0xFFF7F5F2));
      expect(LogosColors.dark.canvas, const Color(0xFF0F0E0D));
    });

    test('drawable and drawable-v21 launch backgrounds use the launch canvas', () {
      for (final path in ['$res/drawable/launch_background.xml', '$res/drawable-v21/launch_background.xml']) {
        final xml = File(path).readAsStringSync();
        expect(xml, contains('@color/logosbox_launch_canvas'), reason: path);
        expect(xml, isNot(contains('?android:colorBackground')), reason: path);
      }
    });
  });
}
