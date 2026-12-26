import 'dart:async';
import 'package:flutter/services.dart';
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
import 'package:logosbox_app/widgets/sanctuary_widgets.dart';
import 'package:logosbox_app/widgets/video_preview_overlay.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

class _FakePreview extends VideoPlayerController {
  _FakePreview(this.label) : super.networkUrl(Uri.parse('https://example.test/$label.mp4'));

  final String label;
  bool disposed = false;
  double lastVolume = -1;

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
    value = value.copyWith(isPlaying: true);
  }

  @override
  Future<void> pause() async {
    value = value.copyWith(isPlaying: false);
  }

  @override
  Future<void> setLooping(bool looping) async {}

  @override
  Future<void> setVolume(double volume) async {
    lastVolume = volume;
    value = value.copyWith(volume: volume);
  }

  @override
  // ignore: must_call_super
  Future<void> dispose() async {
    disposed = true;
  }
}

const _a = VideoItem(title: '주일 1부 예배', date: '2026-12-20', url: 'https://example.test/a.mp4');
const _b = VideoItem(title: '주일 2부 예배', date: '2026-12-20', url: 'https://example.test/b.mp4');

Widget _app(AppState state, Widget home) => AppStateScope(
      state: state,
      child: MaterialApp(theme: LogosTheme.build(Brightness.light), home: Scaffold(body: home)),
    );

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final created = <_FakePreview>[];

  setUp(() {
    created.clear();
    VideoPreviewOverlay.debugCaptureActive = () async => false;
    VideoPreviewOverlay.debugControllerFactory = (source) {
      final c = _FakePreview(source.title);
      created.add(c);
      return c;
    };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
  });

  tearDown(() {
    VideoPreviewOverlay.instance.resetForTest();
  });

  Future<AppState> state() async {
    SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true});
    final store = await LocalStore.open();
    final client = MockClient((_) async => http.Response('Not found', 404));
    return AppState(
      store: store,
      api: ChurchApi(client: client),
      guideApi: ChurchGuideApi(client: client),
      playback: PlaybackController(store: store),
    );
  }

  testWidgets('long-press on VideoPosterCard opens inline preview with sound; release closes it',
      (tester) async {
    final s = await state();
    addTearDown(s.dispose);
    await tester.pumpWidget(_app(
      s,
      ListView(children: [VideoPosterCard(video: _a, onPlay: () {})]),
    ));
    final gesture = await tester.startGesture(tester.getCenter(find.text(_a.title)));
    await tester.pump(const Duration(milliseconds: 450));
    await _settle(tester);
    expect(find.byKey(const ValueKey('long-press-preview-overlay')), findsNothing);
    expect(find.byKey(const ValueKey('inline-preview-surface')), findsOneWidget);
    expect(find.text('3초 누르면 계속 재생'), findsOneWidget);
    expect(find.text('🔊 소리 켜짐'), findsOneWidget);
    expect(created, hasLength(1));
    expect(created.single.lastVolume, 1.0);
    expect(VideoPreviewOverlay.instance.isShowing, isTrue);

    await gesture.up();
    await _settle(tester);
    expect(find.byKey(const ValueKey('inline-preview-surface')), findsNothing);
    expect(created.single.disposed, isTrue);
    expect(VideoPreviewOverlay.instance.isShowing, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('cancelling the long press (scroll) closes the preview', (tester) async {
    final s = await state();
    addTearDown(s.dispose);
    await tester.pumpWidget(_app(
      s,
      ListView(children: [
        VideoPosterCard(video: _a, onPlay: () {}),
        for (var i = 0; i < 8; i++) const SizedBox(height: 200),
      ]),
    ));
    final gesture = await tester.startGesture(tester.getCenter(find.text(_a.title)));
    await tester.pump(const Duration(milliseconds: 450));
    await _settle(tester);
    expect(find.byKey(const ValueKey('inline-preview-surface')), findsOneWidget);
    await gesture.cancel();
    await _settle(tester);
    expect(find.byKey(const ValueKey('inline-preview-surface')), findsNothing);
    expect(created.single.disposed, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('sound button mutes the inline preview only', (tester) async {
    final s = await state();
    addTearDown(s.dispose);
    await tester.pumpWidget(_app(
      s,
      ListView(children: [VideoPosterCard(video: _a, onPlay: () {})]),
    ));
    final gesture = await tester.startGesture(tester.getCenter(find.text(_a.title)));
    await tester.pump(const Duration(milliseconds: 450));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('inline-preview-sound')));
    await _settle(tester);
    expect(created.single.lastVolume, 0.0);
    expect(find.text('미리보기 · 음소거'), findsOneWidget);
    await gesture.up();
    await _settle(tester);
    expect(created.single.disposed, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('single slot: starting a second preview disposes the first', (tester) async {
    final s = await state();
    addTearDown(s.dispose);
    await tester.pumpWidget(_app(
      s,
      ListView(children: [
        VideoPosterCard(video: _a, onPlay: () {}),
        VideoPosterCard(video: _b, onPlay: () {}),
      ]),
    ));
    final ctx = tester.element(find.byType(Scaffold));
    final ownerA = Object();
    final ownerB = Object();
    unawaitedStart(VideoPreviewOverlay.instance.start(
      ctx,
      PreviewSource.video(title: 'A', url: _a.url),
      owner: ownerA,
    ));
    await _settle(tester);
    expect(created, hasLength(1));
    unawaitedStart(VideoPreviewOverlay.instance.start(
      ctx,
      PreviewSource.video(title: 'B', url: _b.url),
      owner: ownerB,
    ));
    await _settle(tester);
    expect(created, hasLength(2));
    expect(created.first.disposed, isTrue);
    expect(created.last.disposed, isFalse);
    expect(find.byKey(const ValueKey('inline-preview-surface')), findsOneWidget);
    expect(VideoPreviewOverlay.instance.currentSource?.title, 'B');
    // Releasing the first owner must not close the second preview.
    VideoPreviewOverlay.instance.end(ownerA);
    await _settle(tester);
    expect(VideoPreviewOverlay.instance.isShowing, isTrue);
    VideoPreviewOverlay.instance.end(ownerB);
    await _settle(tester);
    expect(VideoPreviewOverlay.instance.isShowing, isFalse);
    expect(created.last.disposed, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('release before async start completes never leaves an overlay', (tester) async {
    final s = await state();
    addTearDown(s.dispose);
    final gate = Completer<bool>();
    VideoPreviewOverlay.debugCaptureActive = () => gate.future;
    await tester.pumpWidget(_app(
      s,
      ListView(children: [VideoPosterCard(video: _a, onPlay: () {})]),
    ));
    final gesture = await tester.startGesture(tester.getCenter(find.text(_a.title)));
    await tester.pump(const Duration(milliseconds: 450));
    await gesture.up();
    gate.complete(false);
    await _settle(tester);
    expect(find.byKey(const ValueKey('long-press-preview-overlay')), findsNothing);
    expect(created, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('live capture active blocks preview and shows snackbar', (tester) async {
    final s = await state();
    addTearDown(s.dispose);
    VideoPreviewOverlay.debugCaptureActive = () async => true;
    await tester.pumpWidget(_app(
      s,
      ListView(children: [VideoPosterCard(video: _a, onPlay: () {})]),
    ));
    final gesture = await tester.startGesture(tester.getCenter(find.text(_a.title)));
    await tester.pump(const Duration(milliseconds: 450));
    await _settle(tester);
    expect(find.byKey(const ValueKey('long-press-preview-overlay')), findsNothing);
    expect(find.text('녹화 중에는 미리보기를 사용할 수 없어요'), findsOneWidget);
    expect(created, isEmpty);
    await gesture.up();
    await _settle(tester);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('audio items do not trigger video preview', (tester) async {
    final s = await state();
    addTearDown(s.dispose);
    await tester.pumpWidget(_app(
      s,
      ListView(children: const [
        LongPressVideoPreview(
          source: PreviewSource.audio(title: '녹음'),
          child: SizedBox(height: 80, child: Center(child: Text('녹음 파일'))),
        ),
      ]),
    ));
    final gesture = await tester.startGesture(tester.getCenter(find.text('녹음 파일')));
    await tester.pump(const Duration(milliseconds: 600));
    await _settle(tester);
    expect(find.byKey(const ValueKey('long-press-preview-overlay')), findsNothing);
    expect(created, isEmpty);
    await gesture.up();
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

void unawaitedStart(Future<void> f) {}
