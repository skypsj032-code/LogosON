import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/data/bible_college_api.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/screens/bible_college_player_screen.dart';
import 'package:logosbox_app/screens/local_saved_media.dart';
import 'package:logosbox_app/screens/player_screen.dart';
import 'package:logosbox_app/screens/sermon_review_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/audio_preferences_209.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/services/sermon_ai.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:logosbox_app/widgets/mini_player_dock.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

class _FakeController extends VideoPlayerController {
  _FakeController(String url) : super.networkUrl(Uri.parse(url));

  int seekCalls = 0;
  Duration? lastSeek;
  double currentVolume = 1.0;

  @override
  Future<void> initialize() async {
    value = const VideoPlayerValue(
      duration: Duration(minutes: 10),
      size: Size(1280, 720),
      isInitialized: true,
    );
  }

  @override
  Future<void> play() async {
    value = value.copyWith(isPlaying: true, isCompleted: false);
  }

  @override
  Future<void> pause() async {
    value = value.copyWith(isPlaying: false);
  }

  @override
  Future<void> seekTo(Duration position) async {
    seekCalls++;
    lastSeek = position;
    value = value.copyWith(position: position, isCompleted: false);
  }

  @override
  Future<void> setPlaybackSpeed(double speed) async {
    value = value.copyWith(playbackSpeed: speed);
  }

  @override
  Future<void> setVolume(double volume) async {
    currentVolume = volume.clamp(0.0, 1.0);
    value = value.copyWith(volume: currentVolume);
  }

  void simulatePosition(Duration position, {bool playing = true}) {
    value = value.copyWith(position: position, isPlaying: playing, isCompleted: false);
  }

  void simulateCompleted() {
    value = value.copyWith(position: value.duration, isPlaying: false, isCompleted: true);
  }

  @override
  // ignore: must_call_super
  Future<void> dispose() async {}
}

const _v1 = VideoItem(
  title: '주일 1부 설교',
  date: '2026-12-27',
  url: 'https://cdn.yonsei.or.kr/sermon_1.mp4',
  seq: '1001',
  category: '설교',
);
const _v2 = VideoItem(
  title: '주일 2부 설교',
  date: '2026-12-27',
  url: 'https://cdn.yonsei.or.kr/sermon_2.mp4',
  seq: '1002',
  category: '설교',
);
const _v3 = VideoItem(
  title: '주일 3부 설교',
  date: '2026-12-27',
  url: 'https://cdn.yonsei.or.kr/sermon_3.mp4',
  seq: '1003',
  category: '설교',
);

Future<({AppState state, List<_FakeController> controllers})> _makeHarness() async {
  SharedPreferences.setMockInitialValues({
    'logoson.phone_options_imported_v1': true,
    'logoson.whats_new_seen_version': '5.26.217',
    'logoson.app_guide_seen': true,
  });
  final store = await LocalStore.open();
  final client = MockClient((_) async => http.Response('[]', 200));
  final controllers = <_FakeController>[];
  final playback = PlaybackController(
    store: store,
    controllerBuilder: (video, _) {
      final ctrl = _FakeController(video.url);
      controllers.add(ctrl);
      return ctrl;
    },
  );
  final state = AppState(
    store: store,
    api: ChurchApi(client: client),
    guideApi: ChurchGuideApi(client: client),
    playback: playback,
  );
  return (state: state, controllers: controllers);
}

Widget _wrap(AppState state, Widget child, {double textScale = 1.0}) {
  return AppStateScope(
    state: state,
    child: MaterialApp(
      theme: LogosTheme.build(Brightness.light),
      builder: (context, w) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
        child: w!,
      ),
      home: child,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    AudioPreferences209.instance.resetForTest();
  });

  testWidgets('MediaSessionRouter preserves main player controls after LocalSavedMedia opens and closes',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const mediaChannel = MethodChannel('logoson/media-session');
    messenger.setMockMethodCallHandler(mediaChannel, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(mediaChannel, null));

    final h = await _makeHarness();
    addTearDown(h.state.dispose);

    await h.state.playback.open(_v1);
    expect(h.state.playback.isPlaying, isTrue);

    // Opening LocalSavedMedia pauses main playback so audio never overlaps.
    final savedCtrl = _FakeController('https://cdn.yonsei.or.kr/saved.mp4');
    await tester.pumpWidget(
      _wrap(
        h.state,
        LocalSavedMedia(
          uri: Uri.parse('content://media/external/audio/1'),
          title: '저장 설교',
          video: false,
          controller: savedCtrl,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(h.state.playback.isPlaying, isFalse);
    expect(savedCtrl.value.isPlaying, isTrue);
    expect(find.byTooltip('뒤로'), findsOneWidget);

    // Saved player receives its own media session command.
    await messenger.handlePlatformMessage(
      mediaChannel.name,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('command', {'owner': 'saved', 'command': 'becomingNoisy'}),
      ),
      (_) {},
    );
    await tester.pump();
    expect(savedCtrl.value.isPlaying, isFalse);

    // Closing LocalSavedMedia leaves the main player's media-session handler intact.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();

    await h.state.playback.togglePlayPause();
    expect(h.state.playback.isPlaying, isTrue);

    await messenger.handlePlatformMessage(
      mediaChannel.name,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('command', {'owner': 'main', 'command': 'becomingNoisy'}),
      ),
      (_) {},
    );
    await tester.pump();
    expect(h.state.playback.isPlaying, isFalse);
  });

  test('Shuffle off restores activeQueueIndex to the playing track and stop clears shuffle', () async {
    final h = await _makeHarness();
    addTearDown(h.state.dispose);
    final p = h.state.playback;

    await p.open(_v2, playlist: const [_v1, _v2, _v3]);
    expect(p.activeQueueIndex, 1);
    expect(p.previousVideo?.url, _v1.url);

    p.setPlaylistShuffled(true, Random(7));
    expect(p.playlistShuffled, isTrue);
    expect(p.activeQueueIndex, 0);
    expect(p.activeQueue.first.url, _v2.url);

    p.setPlaylistShuffled(false);
    expect(p.playlistShuffled, isFalse);
    expect(p.activeQueueIndex, 1);
    expect(p.activeQueue[p.activeQueueIndex].url, _v2.url);

    p.setPlaylistShuffled(true, Random(7));
    await p.stop();
    expect(p.playlistShuffled, isFalse);
  });

  test('Crossfade guards autoplay-off and restores volume immediately when turned off', () async {
    final h = await _makeHarness();
    addTearDown(h.state.dispose);
    final p = h.state.playback;

    await AudioPreferences209.instance.setCrossfadeSeconds(10);
    await p.setAutoPlayNext(false);
    await p.open(_v1, playlist: const [_v1, _v2]);
    final ctrl = h.controllers.last;

    // Autoplay is off -> volume must stay at 1.0 near the end.
    ctrl.simulatePosition(const Duration(minutes: 9, seconds: 56));
    expect(ctrl.currentVolume, 1.0);

    // Enable autoplay -> fades down near end.
    await p.setAutoPlayNext(true);
    ctrl.simulatePosition(const Duration(minutes: 9, seconds: 57));
    expect(ctrl.currentVolume, lessThan(1.0));

    // Disable crossfade mid-fade -> next tick restores volume to 1.0.
    await AudioPreferences209.instance.setCrossfadeSeconds(0);
    ctrl.simulatePosition(const Duration(minutes: 9, seconds: 58));
    expect(ctrl.currentVolume, 1.0);
  });

  test('Timed sleep timer persists across autoplay transition and replay from end restarts at zero',
      () async {
    final h = await _makeHarness();
    addTearDown(h.state.dispose);
    final p = h.state.playback;
    var now = DateTime(2026, 12, 30, 1, 0);
    p.sleepClock = () => now;

    await p.open(_v1, playlist: const [_v1, _v2]);
    p.sleepAfter(10);
    expect(p.sleepAt, isNotNull);

    await p.playNext(fromAutoplay: true);
    expect(p.currentVideo?.url, _v2.url);
    expect(p.sleepAt, isNotNull);
    final c2 = h.controllers.last;
    expect(c2.value.isPlaying, isTrue);

    // Advance sleep clock past 10 minutes on the autoplayed second track -> pauses v2.
    now = now.add(const Duration(minutes: 10, seconds: 1));
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(c2.value.isPlaying, isFalse);
    expect(p.sleepAt, isNull);

    // Completing v2 then tapping togglePlayPause restarts from 00:00.
    c2.simulateCompleted();
    await p.togglePlayPause();
    expect(c2.lastSeek, Duration.zero);
    expect(p.isPlaying, isTrue);

    // A-B repeat start point can always be cleared via clearRepeat().
    c2.simulatePosition(const Duration(minutes: 9, seconds: 59, milliseconds: 500));
    expect(p.markRepeat(), contains('시작점'));
    expect(p.repeatStart, isNotNull);
    p.clearRepeat();
    expect(p.repeatStart, isNull);
    expect(p.repeatEnd, isNull);
  });

  testWidgets('AI review screen timestamp jump seeks active online VOD instead of failing in LocalSavedMedia',
      (tester) async {
    final h = await _makeHarness();
    addTearDown(h.state.dispose);

    await h.state.playback.open(_v1);
    final reviewStore = await SermonReviewStore.open();
    await reviewStore.save(
      SermonReviewNote(
        recordingUri: _v1.url,
        title: _v1.title,
        chapters: const [SermonChapter(title: '본론', startSeconds: 120)],
        updatedAtMs: 1,
      ),
    );

    await tester.pumpWidget(
      _wrap(
        h.state,
        SermonReviewScreen(
          recordingUri: _v1.url,
          recordingTitle: _v1.title,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final chapter = find.byKey(const ValueKey('review-chapter-0'));
    await tester.ensureVisible(chapter);
    await tester.tap(chapter);
    await tester.pumpAndSettle();

    expect(h.controllers.first.lastSeek, const Duration(seconds: 120));
    expect(find.byType(LocalSavedMedia), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('PlayerScreen 320dp 200% active tool chips, MiniPlayerDock retry, and BibleCollege back button work cleanly',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 720);
    addTearDown(tester.view.reset);

    final h = await _makeHarness();
    addTearDown(h.state.dispose);

    await h.state.playback.open(_v1, playlist: const [_v1, _v2]);
    h.controllers.first.simulatePosition(const Duration(minutes: 2));
    h.state.playback.markRepeat();
    h.state.playback.sleepAfterCurrentEnds();

    await tester.pumpWidget(_wrap(h.state, const PlayerScreen(), textScale: 2.0));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byKey(const ValueKey('active-ab-repeat-chip')), findsOneWidget);
    expect(find.byKey(const ValueKey('active-sleep-end-chip')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Clear A-B repeat directly from the active chip.
    final clearRepeatBtn = find.descendant(
      of: find.byKey(const ValueKey('active-ab-repeat-chip')),
      matching: find.byType(IconButton),
    );
    await tester.drag(find.byType(ListView).first, const Offset(0, -280));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(clearRepeatBtn);
    await tester.pump();
    expect(h.state.playback.repeatStart, isNull);

    // BibleCollegePlayerScreen exposes a visible 48dp back button.
    const lecture = BibleCollegeVideo(
      videoId: 'abc123XYZ',
      title: '1강 창세기',
      playlistId: 'PL1',
      thumbnailUrl: '',
    );
    await tester.pumpWidget(
      _wrap(
        h.state,
        BibleCollegePlayerScreen(
          initialVideo: lecture,
          playlistTitle: '성경대학',
          playlistVideos: const [lecture],
          embedBuilder: (_) => const ColoredBox(color: Colors.black),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final bcBack = find.byKey(const ValueKey('bible-college-back-button'));
    expect(bcBack, findsOneWidget);
    expect(tester.getSize(bcBack).height, greaterThanOrEqualTo(48));

    // MiniPlayerDock offers retry button when playback has an error.
    final store = await LocalStore.open();
    final errPlayback = PlaybackController(store: store, enableVideoPlugin: false);
    final errState = AppState(
      store: store,
      api: ChurchApi(client: MockClient((_) async => http.Response('[]', 200))),
      guideApi: ChurchGuideApi(client: MockClient((_) async => http.Response('', 200))),
      playback: errPlayback,
    );
    addTearDown(errState.dispose);
    await errPlayback.open(_v1);
    await tester.pumpWidget(
      _wrap(
        errState,
        Scaffold(body: MiniPlayerDock(onOpenPlayer: () {})),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.refresh_rounded), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
