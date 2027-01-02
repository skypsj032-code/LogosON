import 'dart:convert';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/screens/home_screen.dart';
import 'package:logosbox_app/screens/library_screen.dart';
import 'package:logosbox_app/screens/player_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/audio_preferences_209.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:logosbox_app/theme/logos_tokens.dart';
import 'package:logosbox_app/widgets/logos_brand.dart';
import 'package:logosbox_app/widgets/mini_player_dock.dart';
import 'package:logosbox_app/widgets/sanctuary_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

class _FakeVideoController extends VideoPlayerController {
  _FakeVideoController(String url, {this.isLive = false})
      : super.networkUrl(Uri.parse(url));
  final bool isLive;

  @override
  Future<void> initialize() async {
    value = VideoPlayerValue(
      duration: isLive ? Duration.zero : const Duration(minutes: 45),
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
      value = value.copyWith(position: position);
  @override
  Future<void> setPlaybackSpeed(double speed) async =>
      value = value.copyWith(playbackSpeed: speed);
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

http.Response _jsonOk(Object body) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      200,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

Future<AppState> _makeState({
  bool liveOpen = false,
  String liveMessage = '월,화,수,목,금,토 (09:00 ~ 13:30) 매일 오전기도모임 (오전 10시~낮 12시)',
  List<Map<String, Object?>> recordings = const [],
  String firstTitle = '주일 2부 예배 - 믿음의 역사',
  ResumeRecord? resume,
}) async {
  SharedPreferences.setMockInitialValues({
    'logoson.phone_options_imported_v1': true,
  });
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  for (final name in const [
    'com.church.logosbox/native_engine',
    'logoson/live-engine',
    'logoson/deep-link',
    'logoson/updater',
  ]) {
    messenger.setMockMethodCallHandler(MethodChannel(name), (call) async {
      if (call.method == 'getCapabilities') {
        return {'platform': 'android', 'sdkInt': 34};
      }
      if (call.method == 'listRecordings') return recordings;
      if (call.method == 'playbackSettings') return <String, Object?>{};
      if (call.method == 'getLauncherIcon') return 'record';
      if (call.method == 'liveCaptureStatuses') {
        return {'audio': {'state': 'idle'}, 'video': {'state': 'idle'}};
      }
      return null;
    });
  }
  final store = await LocalStore.open();
  if (resume != null) await store.saveResumeRecord(resume);
  final client = MockClient((req) async {
    final uri = req.url.toString();
    if (uri.contains('liveurl.php')) {
      return _jsonOk({
        'liveflag': liveOpen ? 'Y' : 'N',
        'url': liveOpen ? 'https://cdn.yonsei.or.kr/live.m3u8' : '',
        'livebr': liveMessage,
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
                  'seq': 1,
                  'title': firstTitle,
                  'date': '2026-12-27',
                  'url': 'https://cdn.yonsei.or.kr/1.mp4',
                },
                {
                  'seq': 2,
                  'title': '주일 3부 예배 - 은혜의 자리',
                  'date': '2026-12-27',
                  'url': 'https://cdn.yonsei.or.kr/2.mp4',
                },
              ],
            },
          ],
        },
      ]);
    }
    if (uri.contains('v1/trends')) return _jsonOk({'terms': <String>[]});
    return http.Response('Not found', 404);
  });
  return AppState(
    store: store,
    api: ChurchApi(client: client),
    guideApi: ChurchGuideApi(client: client),
    playback: PlaybackController(
      store: store,
      controllerBuilder: (video, isLive) =>
          _FakeVideoController(video.url, isLive: isLive),
    ),
  );
}

Widget _wrap(AppState state, Widget home, {Brightness brightness = Brightness.dark}) {
  return AppStateScope(
    state: state,
    child: MaterialApp(
      theme: LogosTheme.build(brightness),
      home: home,
    ),
  );
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 80));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('formatLiveWaitingSummary prioritizes time and compacts weekdays', () {
    expect(
      formatLiveWaitingSummary(
        '월,화,수,목,금,토 (09:00 ~ 13:30) 매일 오전기도모임 (오전 10시~낮 12시)',
      ),
      '09:00~13:30 매일 오전기도모임 (월~토)',
    );
    expect(formatLiveWaitingSummary('주일예배 10:00'), '주일예배 10:00');
    expect(formatLiveWaitingSummary(''), '다음 예배 안내');
    expect(formatLiveWaitingSummary('방송 대기'), '다음 예배 안내');
    expect(formatLiveWaitingSummary('방송 시작 대기'), '다음 예배 안내');
  });

  test('formatSavedFileDisplay turns auto-generated names into readable titles', () {
    final parsed = formatSavedFileDisplay('연세중앙교회 주일 4부예배 20261227_163650_249.m4a');
    expect(parsed.title, '주일 4부예배 · 12월 27일');
    expect(parsed.rawName, '연세중앙교회 주일 4부예배 20261227_163650_249.m4a');

    final plain = formatSavedFileDisplay('은혜로운 간증.mp3');
    expect(plain.title, '은혜로운 간증');
    expect(plain.rawName, '은혜로운 간증.mp3');
  });

  test('dark secondary tokens are brighter and secondary/switch accents are restrained', () {
    expect(LogosColors.dark.secondary.toARGB32(), 0xFFCFC8BF);
    expect(LogosColors.dark.tertiary.toARGB32(), 0xFFB2AAA0);
    expect(LogosColors.dark.guideOnCanvas.toARGB32(), 0xFFD6CFC6);

    final theme = LogosTheme.build(Brightness.dark);
    final textBtnFg = theme.textButtonTheme.style!.foregroundColor!.resolve(<WidgetState>{});
    expect(textBtnFg, LogosColors.dark.secondary);

    final switchOnTrack = theme.switchTheme.trackColor!.resolve(<WidgetState>{WidgetState.selected});
    expect(switchOnTrack, LogosColors.dark.green);
  });

  testWidgets('Home pins top bar above scroll and shows 방송 확인 button with concise waiting text',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);

    final state = await _makeState(liveOpen: false);
    addTearDown(state.dispose);
    await tester.pumpWidget(_wrap(state, const Scaffold(body: HomeScreen())));
    await _settle(tester);

    expect(find.text('방송 대기 · 09:00~13:30 매일 오전기도모임 (월~토)'), findsOneWidget);
    expect(find.byKey(const ValueKey('home-live-tab-button')), findsOneWidget);
    expect(find.text('방송 확인'), findsOneWidget);
    expect(find.text('설교 다시보기'), findsWidgets);

    final headerBefore = tester.getRect(find.byType(LogosWordmark));
    await tester.drag(find.byType(ListView).first, const Offset(0, -400));
    await _settle(tester);
    final headerAfter = tester.getRect(find.byType(LogosWordmark));
    expect(headerAfter.top, headerBefore.top);
    expect(find.descendant(of: find.byType(ListView), matching: find.byType(LogosWordmark)), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('home feed renders thumbnail actions above the metadata', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final state = await _makeState(resume: const ResumeRecord(
      key: 'id:logos:1',
      title: '주일 2부 예배 - 믿음의 역사',
      url: 'https://cdn.yonsei.or.kr/1.mp4',
      date: '2026-12-27',
      thumbnail: '',
      positionMs: 78000,
      durationMs: 300000,
      updatedAtMs: 1,
    ));
    addTearDown(state.dispose);
    await tester.pumpWidget(_wrap(state, const Scaffold(body: HomeScreen())));
    await _settle(tester);
    final card = find.byType(VideoPosterCard).first;
    await tester.ensureVisible(card);
    await _settle(tester);
    Rect cardElementRect(Finder matching) =>
        tester.getRect(find.descendant(of: card, matching: matching));
    final thumb = cardElementRect(find.byKey(const ValueKey('card-overlay-stack')));
    final progress = cardElementRect(find.byKey(const ValueKey('card-resume-progress')));
    for (final key in ['card-listen-button', 'card-playlist-button', 'card-save-button']) {
      final action = cardElementRect(find.byKey(ValueKey(key)));
      expect(thumb.contains(action.topLeft) && thumb.contains(action.bottomRight), isTrue);
      expect(thumb.bottom - action.bottom, closeTo(11, 0.1), reason: key);
      expect(progress.top - action.bottom, closeTo(8, 0.1), reason: key);
    }
    final video = tester.widget<VideoPosterCard>(card).video;
    final title = cardElementRect(find.text(video.title));
    final date = cardElementRect(find.textContaining(RegExp('^${video.date}')));
    expect(date.top - title.bottom, closeTo(4, 0.1));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('wide home feed fits title and date at normal and double text size', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(720, 1000);
    addTearDown(tester.view.reset);
    const longTitle = '하나님의 말씀을 따라 믿음으로 살아가는 우리 모두를 위한 주일 예배';
    for (final scale in [1.0, 2.0]) {
      final state = await _makeState(firstTitle: longTitle);
      addTearDown(state.dispose);
      await tester.pumpWidget(_wrap(state, MediaQuery(
        data: MediaQueryData(size: const Size(720, 1000), textScaler: TextScaler.linear(scale)),
        child: const Scaffold(body: HomeScreen()),
      )));
      await _settle(tester);
      final title = find.text(longTitle);
      final card = find.ancestor(of: title, matching: find.byType(VideoPosterCard));
      await tester.ensureVisible(card);
      await _settle(tester);
      final cardRect = tester.getRect(card);
      final video = tester.widget<VideoPosterCard>(card).video;
      final paragraph = tester.renderObject<RenderParagraph>(title);
      expect(paragraph.textScaler.scale(14), 14 * scale);
      final titleLines = paragraph.getBoxesForSelection(
        const TextSelection(baseOffset: 0, extentOffset: longTitle.length),
      ).map((box) => box.top).toSet();
      expect(titleLines, hasLength(2), reason: 'text scale $scale');
      final date = tester.getRect(find.descendant(
        of: card,
        matching: find.textContaining(RegExp('^${video.date}')),
      ));
      expect(date.top - tester.getRect(title).bottom, closeTo(4, 0.1));
      expect(cardRect.bottom - date.bottom, inInclusiveRange(0, 20),
          reason: 'text scale $scale');
      final thumbnail = tester.getRect(find.descendant(
        of: card,
        matching: find.byKey(const ValueKey('card-overlay-stack')),
      ));
      for (final key in ['card-listen-button', 'card-playlist-button', 'card-save-button']) {
        final action = tester.getRect(find.descendant(
          of: card, matching: find.byKey(ValueKey(key)),
        ));
        expect(action.size, const Size(48, 48), reason: key);
        expect(thumbnail.bottom - action.bottom, closeTo(11, 0.1), reason: key);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('compact mini player keeps a flat border in OLED and high contrast',
      (tester) async {
    final state = await _makeState();
    addTearDown(state.dispose);
    final prefs = AudioPreferences209.instance;
    final previousOled = prefs.oledWorship;
    addTearDown(() => prefs.setOledWorship(previousOled));
    await state.playback.open(const VideoItem(
      title: '설교',
      date: '',
      url: 'https://cdn.example.test/sermon.mp4',
    ));

    for (final (oled, highContrast) in [(true, false), (false, true)]) {
      await prefs.setOledWorship(oled);
      await tester.pumpWidget(AppStateScope(
        state: state,
        child: MaterialApp(
          theme: LogosTheme.build(Brightness.dark, oled: oled),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(highContrast: highContrast),
            child: child!,
          ),
          home: Scaffold(body: MiniPlayerDock(onOpenPlayer: () {})),
        ),
      ));
      await _settle(tester);
      final compact = find.byKey(const ValueKey('mini-player-compact'));
      if (compact.evaluate().isEmpty) {
        await tester.tap(find.byKey(const ValueKey('mini-player-shrink')));
        await _settle(tester);
      }
      final pill = tester.firstWidget<Material>(
        find.descendant(of: compact, matching: find.byType(Material)),
      );
      final border = (pill.shape! as RoundedRectangleBorder).side;
      expect(pill.elevation, 0);
      expect(border.width, highContrast ? 1.25 : LogosGeometry.cardStroke);
      expect(border.color, tester.element(compact).logos.cardBorder);
      if (oled) {
        expect(pill.color, Colors.black);
        expect(border.color, const Color(0xFF666666));
      }
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('VideoPosterCard keeps title below the 16:9 thumbnail with zero overlap',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(390, 800);
    addTearDown(tester.view.reset);

    const video = VideoItem(
      title: '주일 4부 예배 - 성령으로 충만하라',
      date: '2026-12-27',
      url: 'https://cdn.yonsei.or.kr/4.mp4',
      category: '설교',
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: LogosTheme.build(Brightness.dark),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: VideoPosterCard(
              video: video,
              onPlay: () {},
              onListen: () {},
              onAddToPlaylist: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final thumbRect = tester.getRect(find.byKey(const ValueKey('card-overlay-stack')));
    final titleRect = tester.getRect(find.text(video.title));
    expect(titleRect.top, greaterThanOrEqualTo(thumbRect.bottom));
    expect(tester.takeException(), isNull);
  });

  testWidgets('search card actions stay on the thumbnail and do not play the video',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.reset);
    var plays = 0;
    var listens = 0;
    var additions = 0;
    await tester.pumpWidget(MaterialApp(
      theme: LogosTheme.build(Brightness.dark, oled: true),
      home: Scaffold(body: Padding(
        padding: const EdgeInsets.all(16),
        child: VideoPosterCard(
          video: const VideoItem(title: '검색 결과', date: '2026-12-31', url: 'https://example.org/video'),
          actionsOnThumbnail: true,
          onPlay: () => plays++,
          onListen: () => listens++,
          onAddToPlaylist: () => additions++,
        ),
      )),
    ));
    await tester.pumpAndSettle();
    final thumb = tester.getRect(find.byKey(const ValueKey('card-overlay-stack')));
    for (final key in ['card-listen-button', 'card-playlist-button', 'card-save-button']) {
      final button = find.byKey(ValueKey(key));
      final rect = tester.getRect(button);
      expect(thumb.contains(rect.center), isTrue);
      expect(rect.width, greaterThanOrEqualTo(48));
      expect(rect.height, greaterThanOrEqualTo(48));
    }
    await tester.tap(find.byKey(const ValueKey('card-listen-button')));
    await tester.tap(find.byKey(const ValueKey('card-playlist-button')));
    await tester.tap(find.byKey(const ValueKey('card-save-button')));
    await tester.pumpAndSettle();
    expect(listens, 1);
    expect(additions, 1);
    expect(plays, 0);
    expect(find.text('영상 받기'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('HomeScreen thumbnail buttons expose semantics and run separate real actions', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();

    Future<Finder> pumpHome() async {
      final state = await _makeState();
      addTearDown(state.dispose);
      await tester.pumpWidget(_wrap(state, const Scaffold(body: HomeScreen())));
      await _settle(tester);
      final card = find.byType(VideoPosterCard).first;
      await tester.ensureVisible(card);
      await _settle(tester);
      return card;
    }

    var card = await pumpHome();
    for (final entry in {
      'card-listen-button': '듣기 모드',
      'card-playlist-button': '재생목록에 추가',
      'card-save-button': '저장',
    }.entries) {
      final button = find.descendant(of: card, matching: find.byKey(ValueKey(entry.key)));
      final data = tester.getSemantics(button).getSemanticsData();
      expect('${data.label}|${data.tooltip}', contains(entry.value), reason: entry.key);
      expect(data.hasAction(SemanticsAction.tap), isTrue, reason: entry.key);
      final size = tester.getSize(button);
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
    }

    // Save opens the save sheet only: no playback screen, no bottom-nav change.
    await tester.tap(find.descendant(of: card, matching: find.byKey(const ValueKey('card-save-button'))));
    await _settle(tester);
    expect(find.byKey(const ValueKey('card-save-sheet')), findsOneWidget);
    expect(find.byType(PlayerScreen), findsNothing);

    // Playlist opens the add-to-playlist sheet only.
    await tester.pumpWidget(const SizedBox.shrink());
    card = await pumpHome();
    await tester.tap(find.descendant(of: card, matching: find.byKey(const ValueKey('card-playlist-button'))));
    await _settle(tester);
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.byKey(const ValueKey('card-save-sheet')), findsNothing);
    expect(find.byType(PlayerScreen), findsNothing);

    // Listen opens the player; so does tapping the thumbnail image area.
    await tester.pumpWidget(const SizedBox.shrink());
    card = await pumpHome();
    await tester.tap(find.descendant(of: card, matching: find.byKey(const ValueKey('card-listen-button'))));
    await _settle(tester);
    expect(find.byType(PlayerScreen), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    card = await pumpHome();
    final thumb = tester.getRect(find.descendant(of: card, matching: find.byKey(const ValueKey('card-overlay-stack'))));
    await tester.tapAt(thumb.topLeft + const Offset(16, 70));
    await _settle(tester);
    expect(find.byType(PlayerScreen), findsOneWidget);
    expect(find.byKey(const ValueKey('card-save-sheet')), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    semantics.dispose();
  });

  testWidgets('home thumbnail controls keep separate actions and resume indicators at large text', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 800);
    addTearDown(tester.view.reset);
    var plays = 0;
    var listens = 0;
    var additions = 0;
    var downloads = 0;
    const video = VideoItem(title: '한글 제목이 길어 두 줄로 표시되는 설교 영상입니다', date: '2026-12-31', url: 'https://example.org/video');
    const resume = ResumeRecord(key: 'test', title: 'test', url: 'https://example.org/video', date: '', thumbnail: '', positionMs: 78000, durationMs: 300000, updatedAtMs: 1);
    for (final brightness in Brightness.values) {
      await tester.pumpWidget(MaterialApp(
        theme: LogosTheme.build(brightness),
        builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)), child: child!),
        home: Scaffold(body: SingleChildScrollView(child: Padding(
          padding: const EdgeInsets.all(16),
          child: VideoPosterCard(video: video, resume: resume, actionsOnThumbnail: true, thumbnailActionsAtBottom: true,
            onPlay: () => plays++, onListen: () => listens++, onAddToPlaylist: () => additions++, onDownloadVideo: () => downloads++),
        ))),
      ));
      await tester.pumpAndSettle();
      final thumb = tester.getRect(find.byKey(const ValueKey('card-overlay-stack')));
      final progress = tester.getRect(find.byKey(const ValueKey('card-resume-progress')));
      final badge = tester.getRect(find.text('이어보기 01:18'));
      for (final key in ['card-listen-button', 'card-playlist-button', 'card-save-button']) {
        final rect = tester.getRect(find.byKey(ValueKey(key)));
        expect(thumb.contains(rect.topLeft) && thumb.contains(rect.bottomRight), isTrue);
        expect(rect.width, greaterThanOrEqualTo(48));
        expect(rect.height, greaterThanOrEqualTo(48));
        expect(rect.bottom, lessThanOrEqualTo(progress.top - 8));
        expect(rect.overlaps(badge), isFalse);
      }
      expect(find.byTooltip('듣기 모드'), findsOneWidget);
      expect(find.byTooltip('재생목록에 추가'), findsOneWidget);
      expect(find.byTooltip('저장'), findsOneWidget);
      final title = tester.getRect(find.text(video.title));
      final date = tester.getRect(find.text(video.date));
      expect(date.top - title.bottom, closeTo(4, 0.1));
      final playsBeforeActions = plays;
      await tester.tap(find.byKey(const ValueKey('card-listen-button')));
      await tester.tap(find.byKey(const ValueKey('card-playlist-button')));
      await tester.tap(find.byKey(const ValueKey('card-save-button')));
      await tester.pumpAndSettle();
      expect(plays, playsBeforeActions);
      await tester.tap(find.byKey(const ValueKey('card-save-video')));
      await tester.pumpAndSettle();
      await tester.tapAt(thumb.topLeft + const Offset(16, 70));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    expect(listens, 2);
    expect(additions, 2);
    expect(downloads, 2);
    expect(plays, 2);
  });

  testWidgets('Library has 4 segments, removes Wi-Fi toggle, unifies terms, and formats saved row',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(390, 900);
    addTearDown(tester.view.reset);

    final state = await _makeState(
      recordings: [
        {
          'uri': 'content://media/external/audio/media/42',
          'name': '연세중앙교회 주일 4부예배 20261227_163650_249.m4a',
          'kind': 'audio',
          'origin': 'recording',
          'bytes': 76441190,
          'dateSeconds': DateTime(2026, 12, 27, 16, 36).millisecondsSinceEpoch ~/ 1000,
        },
      ],
    );
    await state.initCapabilities();
    addTearDown(state.dispose);

    await tester.pumpWidget(_wrap(state, const Scaffold(body: LibraryScreen())));
    await _settle(tester);

    expect(find.byKey(const ValueKey('library-filter-all')), findsOneWidget);
    expect(find.byKey(const ValueKey('library-filter-video')), findsOneWidget);
    expect(find.byKey(const ValueKey('library-filter-audio')), findsOneWidget);
    expect(find.byKey(const ValueKey('library-filter-bookmarks')), findsOneWidget);
    expect(find.byKey(const ValueKey('library-filter-resume')), findsNothing);
    expect(find.text('Wi-Fi에서만 다운로드'), findsNothing);
    expect(find.text('최근 본 설교 · 0편'), findsNothing);
    expect(
      find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == '재생 기록 · 0편',
      ),
      findsOneWidget);
    expect(find.text('주일 4부예배 · 12월 27일'), findsOneWidget);
    expect(find.text('연세중앙교회 주일 4부예배 20261227_163650_249.m4a'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('library-origin-filter')));
    await tester.pumpAndSettle();
    expect(find.text('녹음·녹화'), findsOneWidget);
    expect(find.text('녹화·녹음'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Player docks bottom controls below portrait video stage and tags Chinese related items',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);

    final state = await _makeState();
    addTearDown(state.dispose);
    const chnCurrent = VideoItem(
      title: '주일 4부 중국어 설교',
      date: '2026-12-27',
      url: 'https://cdn.yonsei.or.kr/se20261227-s4chn.mp4',
      seq: '10',
      category: '중국어 예배',
    );
    const chnRelated = VideoItem(
      title: '主日礼拜 恩典之路',
      date: '2026-12-20',
      url: 'https://cdn.yonsei.or.kr/se20261220-s4chn.mp4',
      seq: '11',
      category: '중국어 예배',
    );
    await state.playback.open(chnCurrent, playlist: const [chnCurrent, chnRelated]);

    await tester.pumpWidget(_wrap(state, const PlayerScreen()));
    await _settle(tester);

    final stageRect = tester.getRect(find.byKey(const ValueKey('playback-stage')));
    final barRect = tester.getRect(find.byKey(const ValueKey('player-bottom-controls')));
    expect(barRect.top, greaterThanOrEqualTo(stageRect.bottom));
    expect(find.byKey(const ValueKey('related-chinese-tag')), findsOneWidget);
    expect(find.text('중국어'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
