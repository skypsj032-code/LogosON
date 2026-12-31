import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:logosbox_app/widgets/mini_player_dock.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

class _FakeController extends VideoPlayerController {
  _FakeController(VideoItem video) : super.networkUrl(Uri.parse(video.url));
  int initializeCalls = 0;

  @override
  Future<void> initialize() async {
    initializeCalls++;
    value = const VideoPlayerValue(
      duration: Duration(minutes: 40),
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
  Future<void> seekTo(Duration position) async {
    value = value.copyWith(position: position);
  }

  @override
  Future<void> setVolume(double volume) async {
    value = value.copyWith(volume: volume);
  }

  @override
  Future<void> setPlaybackSpeed(double speed) async {}

  @override
  // ignore: must_call_super
  Future<void> dispose() async {}
}

const _sermon = VideoItem(
  title: '하나님 뜻의 진리',
  date: '2026-12-27',
  url: 'https://ybsvod.vcast.im/vod/sermon.mp4/index.m3u8',
);

const _live = VideoItem(
  title: '연세중앙교회 실시간 방송',
  date: '',
  url: 'https://cdn.yonsei.or.kr/live.m3u8',
  category: '생방송',
);

Future<(AppState, List<_FakeController>)> _state() async {
  SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true});
  final store = await LocalStore.open();
  final created = <_FakeController>[];
  final state = AppState(
    store: store,
    api: ChurchApi(client: MockClient((_) async => http.Response('[]', 200))),
    guideApi: ChurchGuideApi(client: MockClient((_) async => http.Response('[]', 200))),
    playback: PlaybackController(
      store: store,
      controllerBuilder: (video, _) {
        final c = _FakeController(video);
        created.add(c);
        return c;
      },
    ),
  );
  return (state, created);
}

Widget _dock(AppState state, {bool oled = false, VoidCallback? onOpen}) {
  return AppStateScope(
    state: state,
    child: MaterialApp(
      theme: LogosTheme.build(Brightness.dark, oled: oled),
      home: Scaffold(
        body: Align(
          alignment: Alignment.bottomCenter,
          child: MiniPlayerDock(onOpenPlayer: onOpen ?? () {}),
        ),
      ),
    ),
  );
}

Finder _videoInMini() => find.descendant(
      of: find.byType(MiniPlayerDock),
      matching: find.byKey(const ValueKey('mini-player-video')),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('5.26.222 mini player shows the playing VOD video surface', (tester) async {
    final (state, created) = await _state();
    addTearDown(state.dispose);
    await state.playback.open(_sermon);
    await tester.pumpWidget(_dock(state));
    await tester.pump();

    expect(find.byKey(const ValueKey('mini-player-expanded')), findsOneWidget);
    expect(find.text('하나님 뜻의 진리'), findsOneWidget);
    expect(_videoInMini(), findsOneWidget);
    expect(
      find.descendant(of: _videoInMini(), matching: find.byType(VideoPlayer)),
      findsOneWidget,
    );
    // Same controller instance, opened once: no second player / reopen.
    expect(created, hasLength(1));
    expect(identical(state.playback.controller, created.single), isTrue);
    expect(created.single.initializeCalls, 1);

    // Existing controls stay.
    expect(find.byTooltip('작게 보기'), findsOneWidget);
    expect(find.byTooltip('닫기'), findsWidgets);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('compact controls pause, resume, expand and close the same session', (tester) async {
    final (state, created) = await _state();
    addTearDown(state.dispose);
    await state.playback.open(_sermon);
    await tester.pumpWidget(_dock(state));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('mini-player-shrink')));
    await tester.pumpAndSettle();
    final toggle = find.byKey(const ValueKey('mini-player-compact-play-toggle'));
    final initiallyPlaying = state.playback.isPlaying;
    await tester.tap(toggle);
    await tester.pump();
    expect(state.playback.isPlaying, isNot(initiallyPlaying));
    await tester.tap(toggle);
    await tester.pump();
    expect(state.playback.isPlaying, initiallyPlaying);
    expect(created, hasLength(1));
    await tester.tap(find.byKey(const ValueKey('mini-player-compact')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mini-player-expanded')), findsOneWidget);
    await tester.tap(find.byTooltip('\ub2eb\uae30').last);
    await tester.pumpAndSettle();
    expect(state.playback.currentVideo, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('5.26.222 mini player shows the playing live video surface', (tester) async {
    final (state, created) = await _state();
    addTearDown(state.dispose);
    await state.playback.open(_live, isLive: true, liveAudioSource: LiveAudioSource.church);
    await tester.pumpWidget(_dock(state, oled: true));
    await tester.pump();

    expect(state.playback.isLive, isTrue);
    expect(_videoInMini(), findsOneWidget);
    expect(created, hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('5.26.222 tapping the mini video opens the full player; audio-only keeps the thumbnail',
      (tester) async {
    final (state, _) = await _state();
    addTearDown(state.dispose);
    await state.playback.open(_sermon);
    var opened = 0;
    await tester.pumpWidget(_dock(state, onOpen: () => opened++));
    await tester.pump();
    expect(_videoInMini(), findsOneWidget);

    await tester.tap(_videoInMini(), warnIfMissed: false);
    await tester.pump();
    expect(opened, 1);

    state.playback.toggleAudioOnly();
    await tester.pump();
    expect(state.playback.audioOnly, isTrue);
    expect(_videoInMini(), findsNothing);

    // Compact pill also shows the video once video mode is back.
    state.playback.toggleAudioOnly();
    await tester.pump();
    expect(_videoInMini(), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mini-player-shrink')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('mini-player-compact')), findsOneWidget);
    expect(_videoInMini(), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('5.26.222 no video surface without a plugin controller (preview mode)', (tester) async {
    SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true});
    final store = await LocalStore.open();
    final state = AppState(
      store: store,
      api: ChurchApi(client: MockClient((_) async => http.Response('[]', 200))),
      guideApi: ChurchGuideApi(client: MockClient((_) async => http.Response('[]', 200))),
      playback: PlaybackController(store: store, enableVideoPlugin: false),
    );
    addTearDown(state.dispose);
    await state.playback.open(_sermon);
    await tester.pumpWidget(_dock(state));
    await tester.pump();
    expect(find.byKey(const ValueKey('mini-player-expanded')), findsOneWidget);
    expect(_videoInMini(), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
