import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/screens/home_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/native_bridge.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:logosbox_app/widgets/mini_player_dock.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

class _Bridge extends NativeBridge {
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
      const PlaybackSettings(usageStatsSend: false);

  @override
  Future<String> getAppVersion() async => '5.26.215';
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

MockClient _client() => MockClient((req) async {
      final uri = req.url.toString();
      if (uri.contains('liveurl.php')) {
        return _json({
          'liveflag': 'Y',
          'url': 'https://cdn.yonsei.or.kr/live.m3u8',
          'livebr': '09:00~13:30 매일 오전기도모임 (월~토)',
        });
      }
      if (uri.contains('cd=YN002') || uri.contains('cd=YNO02')) {
        return http.Response.bytes(utf8.encode('<html></html>'), 200);
      }
      return _json([]);
    });

Future<AppState> _state({List<_FakeController>? controllers}) async {
  SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true});
  final store = await LocalStore.open();
  final client = _client();
  return AppState(
    store: store,
    api: ChurchApi(client: client),
    guideApi: ChurchGuideApi(client: client),
    playback: PlaybackController(
      store: store,
      controllerBuilder: (video, _) {
        final c = _FakeController(video);
        controllers?.add(c);
        return c;
      },
    ),
    nativeBridge: _Bridge(),
  );
}

Widget _shell(
  AppState state, {
  Brightness brightness = Brightness.dark,
  bool oled = false,
  double textScale = 1.0,
  bool highContrast = false,
  bool disableAnimations = false,
}) {
  return AppStateScope(
    state: state,
    child: MaterialApp(
      theme: LogosTheme.build(brightness, oled: oled),
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            highContrast: highContrast,
            disableAnimations: disableAnimations,
          ),
          child: Scaffold(
            body: Column(
              children: [
                const Expanded(child: HomeScreen()),
                MiniPlayerDock(onOpenPlayer: () {}),
              ],
            ),
            bottomNavigationBar: NavigationBar(
              selectedIndex: 0,
              onDestinationSelected: (_) {},
              destinations: const [
                NavigationDestination(icon: Icon(Icons.home_rounded), label: '홈'),
                NavigationDestination(icon: Icon(Icons.live_tv_rounded), label: '라이브'),
                NavigationDestination(icon: Icon(Icons.video_library_rounded), label: '보관함'),
                NavigationDestination(icon: Icon(Icons.grid_view_rounded), label: '더보기'),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('preview controls are grouped with 48dp targets, toggle sound/preview, and allow 2-line schedule',
      (tester) async {
    tester.view.physicalSize = const Size(360, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final controllers = <_FakeController>[];
    final state = await _state(controllers: controllers);
    addTearDown(state.dispose);

    await tester.pumpWidget(_shell(state));
    await tester.pumpAndSettle();

    final previewBtn = find.text('미리보기 끄기');
    final soundBtn = find.text('소리 켜기');
    final watchBtn = find.text('생방송 보기');

    expect(previewBtn, findsOneWidget);
    expect(soundBtn, findsOneWidget);
    expect(watchBtn, findsOneWidget);

    final previewRect = tester.getRect(previewBtn);
    final soundRect = tester.getRect(soundBtn);
    final watchRect = tester.getRect(watchBtn);

    // Same dedicated row above the primary live CTA.
    expect((previewRect.center.dy - soundRect.center.dy).abs(), lessThanOrEqualTo(4));
    expect(previewRect.bottom, lessThan(watchRect.top));

    // At least 48dp hit target heights.
    expect(tester.getSize(find.ancestor(of: previewBtn, matching: find.byType(InkWell)).first).height,
        greaterThanOrEqualTo(48));
    expect(tester.getSize(find.ancestor(of: soundBtn, matching: find.byType(InkWell)).first).height,
        greaterThanOrEqualTo(48));

    // 2-line schedule text without truncation config at 1 line.
    final scheduleFinder = find.textContaining('매일 오전기도모임');
    expect(scheduleFinder, findsOneWidget);
    expect(tester.widget<Text>(scheduleFinder).maxLines, 2);

    // Toggle sound on and back to muted.
    await tester.tap(soundBtn);
    await tester.pumpAndSettle();
    expect(find.text('음소거'), findsOneWidget);
    expect(state.playback.isMuted, isFalse);
    expect(controllers.last.lastVolume, 1.0);

    await tester.tap(find.text('음소거'));
    await tester.pumpAndSettle();
    expect(find.text('소리 켜기'), findsOneWidget);
    expect(state.playback.isMuted, isTrue);
    expect(controllers.last.lastVolume, 0.0);

    // Toggle preview off collapses the 16:9 video box and keeps schedule/actions visible.
    await tester.tap(previewBtn);
    await tester.pumpAndSettle();
    expect(state.playback.hasSession, isFalse);
    expect(find.text('미리보기'), findsOneWidget);
    expect(find.byKey(const ValueKey('home-live-badge-text')), findsNothing);
    expect(find.textContaining('매일 오전기도모임'), findsOneWidget);
    expect(find.text('생방송 보기'), findsOneWidget);
    expect(find.text('듣기 모드'), findsOneWidget);

    await tester.tap(find.text('미리보기'));
    await tester.pumpAndSettle();
    expect(state.playback.hasSession, isTrue);
    expect(state.playback.isMuted, isTrue);
    expect(find.text('미리보기 끄기'), findsOneWidget);
    expect(find.byKey(const ValueKey('home-live-badge-text')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('theme and mini-player shrink icons are clear and shrink/expand works', (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final state = await _state();
    addTearDown(state.dispose);

    await tester.pumpWidget(_shell(state));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.contrast_rounded), findsOneWidget);
    expect(find.byIcon(Icons.brightness_auto_rounded), findsNothing);

    final shrinkBtn = find.byKey(const ValueKey('mini-player-shrink'));
    expect(shrinkBtn, findsOneWidget);
    expect(find.byIcon(Icons.keyboard_arrow_down_rounded), findsOneWidget);
    expect(find.byIcon(Icons.close_fullscreen_rounded), findsNothing);

    await tester.tap(shrinkBtn);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mini-player-compact')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('mini-player-compact')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mini-player-expanded')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('small screen with 1.35x text, OLED, high contrast, and reduced motion scrolls cleanly above mini-player',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final state = await _state();
    addTearDown(state.dispose);

    await tester.pumpWidget(
      _shell(
        state,
        brightness: Brightness.dark,
        oled: true,
        textScale: 1.35,
        highContrast: true,
        disableAnimations: true,
      ),
    );
    await tester.pumpAndSettle();

    final listView = find.byType(ListView).first;
    await tester.drag(listView, const Offset(0, -1200));
    await tester.pumpAndSettle();

    final listRect = tester.getRect(listView);
    final dockRect = tester.getRect(find.byType(MiniPlayerDock));
    expect(listRect.bottom, lessThanOrEqualTo(dockRect.top + 0.5));
    expect(tester.takeException(), isNull);
  });
}
