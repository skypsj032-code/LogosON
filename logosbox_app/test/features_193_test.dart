import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/app.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/data/sermon_filters.dart';
import 'package:logosbox_app/screens/playback_launcher.dart';
import 'package:logosbox_app/screens/player_screen.dart';
import 'package:logosbox_app/screens/sermon_browser_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:logosbox_app/widgets/sanctuary_widgets.dart';
import 'package:logosbox_app/widgets/video_preview_overlay.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

VideoItem _v(String title, String date, String file) => VideoItem(
      title: title,
      date: date,
      url: 'https://ybsvod.vcast.im/vod/$file/index.m3u8',
      thumbnail: 'https://example.test/t.jpg',
    );

// Real B139 shapes (titles never name the service; the file name does).
final _sun4 = _v('인간의 신념의 한계', '2026-07-19', 'se20260719-sun4.mp4');
final _chn = _v('人信念的极限', '2026-07-19', 'se20260719-chn.mp4');
final _sign = _v('인간의 신념의 한계', '2026-07-19', 'se20260719-sign.mp4');
final _sun5 = _v('벙어리가 되어도, 갈보리산 위에', '2026-11-22', 'se20261122-sun5.mp4');
final _wed = _v('그 날이 가까움을 볼수록', '2022-12-28', 'se20221228-wed.mp4');
final _fri = _v('주님의 마지막 절규', '2022-12-23', 'se20221223-fri.mp4');
final _sun2 = _v('말씀이 육신으로 오신 성탄의 예수', '2022-12-25', 'se20221225-sun2.mp4');
final _old2019 = _v('옛 주일 4부 설교', '2019-05-26', 'se20190526-sun4.mp4');
final _hanja = _v('지옥에서 울부짖는 부자(富者)', '2017-10-22', 'se20171022-sun2.mp4');
final _thirdDay = _v('제 삼일에 다시 살아나야 하리라', '2021-03-14', 'se20210314-sun2.mp4');

Map<String, Object> _json(VideoItem v) => {
      'title': v.title,
      'date': v.date,
      'url': v.url,
      'thumbnail': v.thumbnail,
      'seq': v.url.hashCode,
    };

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

Widget _app(AppState state, Widget home) => AppStateScope(
      state: state,
      child: MaterialApp(theme: LogosTheme.build(Brightness.light), home: home),
    );

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<AppState> _state(
  List<VideoItem> firstPage, {
  List<VideoItem> archive = const [],
  PlaybackController Function(LocalStore store)? playback,
}) async {
  final store = await LocalStore.open();
  final client = MockClient((req) async {
    if (req.url.path.endsWith('tv_list.php') && req.url.queryParameters['key'] == 'B139') {
      final size = int.tryParse(req.url.queryParameters['list_qty'] ?? '50') ?? 50;
      final page = int.tryParse(req.url.queryParameters['pg'] ?? '1') ?? 1;
      final source = size >= 500 ? archive : (page == 1 ? firstPage : const <VideoItem>[]);
      return http.Response(jsonEncode(source.map(_json).toList()), 200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    }
    return http.Response('[]', 200);
  });
  return AppState(
    store: store,
    api: ChurchApi(client: client),
    guideApi: ChurchGuideApi(client: client),
    playback: playback?.call(store) ?? PlaybackController(store: store, enableVideoPlugin: false),
  );
}


/// Horizontal chip rows are lazy ListViews: scroll the row until [chip] is built
/// and visible, like a user swiping the filter bar.
Future<void> _revealChip(WidgetTester tester, Finder chip) async {
  if (chip.evaluate().isEmpty) {
    final rows = find.byType(Scrollable);
    for (var i = 0; i < rows.evaluate().length && chip.evaluate().isEmpty; i++) {
      final row = rows.at(i);
      final state = tester.state<ScrollableState>(row);
      if (state.position.axis != Axis.horizontal) continue;
      try {
        await tester.scrollUntilVisible(chip, 120, scrollable: row, maxScrolls: 60);
      } catch (_) {}
    }
  }
  if (chip.evaluate().isNotEmpty) {
    await tester.ensureVisible(chip);
    await tester.pumpAndSettle();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final created = <_FakePreview>[];

  setUp(() {
    created.clear();
    SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true});
    InlineVideoPreviewManager.debugCaptureActive = () async => false;
    InlineVideoPreviewManager.debugControllerFactory = (source) {
      final c = _FakePreview(source.title);
      created.add(c);
      return c;
    };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
  });

  tearDown(() {
    InlineVideoPreviewManager.instance.resetForTest();
  });

  group('classification from real server data', () {
    test('worship services come from the stream file name', () {
      expect(SermonFilters.matchesService('주일4부', _sun4), isTrue);
      expect(SermonFilters.matchesService('주일2부', _sun4), isFalse);
      expect(SermonFilters.matchesService('주일2부', _sun2), isTrue);
      expect(SermonFilters.matchesService('삼일', _wed), isTrue);
      expect(SermonFilters.matchesService('금요철야', _fri), isTrue);
      expect(SermonFilters.matchesService('삼일', _fri), isFalse);
      expect(SermonFilters.matchesService('금요철야', _wed), isFalse);
      expect(SermonFilters.matchesService('삼일', _thirdDay), isFalse);
      expect(SermonFilters.matchesService('주일4부', _old2019), isTrue);
    });

    test('weekday fallback when no service code exists', () {
      const wed = VideoItem(title: '이름 없는 말씀', date: '2022-12-28', url: 'https://example.test/x.mp4');
      const fri = VideoItem(title: '이름 없는 말씀', date: '2022-12-23', url: 'https://example.test/y.mp4');
      const sun = VideoItem(title: '이름 없는 말씀', date: '2022-12-25', url: 'https://example.test/z.mp4');
      expect(SermonFilters.matchesService('삼일', wed), isTrue);
      expect(SermonFilters.matchesService('금요철야', fri), isTrue);
      expect(SermonFilters.matchesService('삼일', sun), isFalse);
      expect(SermonFilters.matchesService('삼일', const VideoItem(title: '삼일예배 말씀', date: '2022-12-25', url: 'https://example.test/q.mp4')), isTrue);
    });

    test('Chinese detection keeps Korean titles with a few hanja', () {
      expect(SermonFilters.isChineseSermon(_chn), isTrue);
      expect(SermonFilters.isChineseSermon(_sun4), isFalse);
      expect(SermonFilters.isChineseSermon(_hanja), isFalse);
      expect(
        SermonFilters.isChineseSermon(const VideoItem(title: '[CHN] 주일 설교', date: '2020-01-05', url: 'https://example.test/a.mp4')),
        isTrue,
      );
      expect(
        SermonFilters.isChineseSermon(const VideoItem(title: '神的旨意是真理', date: '2026-07-12', url: 'https://example.test/b.mp4')),
        isTrue,
      );
    });

    test('newest first', () {
      final list = [_old2019, _wed, _sun4]..sort(SermonFilters.compareNewestFirst);
      expect(list.map((v) => v.date), ['2026-07-19', '2022-12-28', '2019-05-26']);
    });
  });

  testWidgets('old sermon archive failure offers a working retry', (tester) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var attempts = 0;
    final client = MockClient((req) async {
      if (req.url.path.endsWith('tv_list.php') && req.url.queryParameters['key'] == 'S000') {
        attempts++;
        if (attempts == 1) return http.Response('failure', 500);
        return http.Response(jsonEncode([_json(_v('오래된 설교', '1999-01-03', 'se19990103-sun2.mp4'))]), 200);
      }
      return http.Response('[]', 200);
    });
    final store = await LocalStore.open();
    final state = AppState(store: store, api: ChurchApi(client: client),
      guideApi: ChurchGuideApi(client: client),
      playback: PlaybackController(store: store, enableVideoPlugin: false));
    addTearDown(state.dispose);
    await tester.pumpWidget(_app(state, const SermonBrowserScreen()));
    await _settle(tester);
    final year = find.widgetWithText(SanctuaryFilterChip, '1999', skipOffstage: false);
    await _revealChip(tester, year);
    await tester.tap(year);
    await _settle(tester);
    expect(find.text('오래된 설교를 불러오지 못했어요. 연결을 확인해 주세요.'), findsOneWidget);
    await tester.tap(find.text('다시 시도'));
    await _settle(tester);
    expect(attempts, 2);
    expect(find.textContaining('오래된 설교', findRichText: true, skipOffstage: false), findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('filter chips are not clipped and pre-2021 years are offered', (tester) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = await _state([_sun5, _chn, _sign, _sun4]);
    addTearDown(s.dispose);
    await tester.pumpWidget(_app(s, const SermonBrowserScreen()));
    await tester.pumpAndSettle();

    for (final label in ['전체 설교', '주일 4부', '전체 주제', '중국어 설교', '수어 설교', '2026', '2020', '2019', '2001']) {
      final chip = find.widgetWithText(SanctuaryFilterChip, label, skipOffstage: false);
      await _revealChip(tester, chip);
      expect(chip, findsOneWidget, reason: label);
      expect(tester.getSize(chip).height, greaterThanOrEqualTo(44), reason: label);
      final chipRect = tester.getRect(chip);
      final textRect = tester.getRect(find.descendant(of: chip, matching: find.text(label, skipOffstage: false)));
      expect(textRect.bottom, lessThanOrEqualTo(chipRect.bottom + 0.1), reason: label);
      expect(textRect.top, greaterThanOrEqualTo(chipRect.top - 0.1), reason: label);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('주일 4부 / 삼일예배 / 금요철야 list real items newest first; Chinese toggle hides CHN', (tester) async {
    tester.view.physicalSize = const Size(390, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = await _state(
      [_sun5, _chn, _sign, _sun4],
      archive: [_sun5, _chn, _sign, _sun4, _sun2, _wed, _fri, _old2019, _hanja],
    );
    addTearDown(s.dispose);
    await tester.pumpWidget(_app(s, const SermonBrowserScreen()));
    await tester.pumpAndSettle();

    // 5.26.199: Chinese / sign-language sermons are kept out of the general list
    // and collected under their own categories.
    expect(find.byKey(const ValueKey('sermon-hide-chinese')), findsNothing);
    expect(find.text(_chn.title), findsNothing);
    expect(find.text(_sun4.title), findsWidgets);

    Future<void> pick(String label) async {
      final chip = find.widgetWithText(SanctuaryFilterChip, label, skipOffstage: false);
      await _revealChip(tester, chip);
      await tester.tap(chip);
      await tester.pumpAndSettle();
    }

    await pick('주일 4부');
    expect(find.text('선택한 조건에 맞는 설교 영상이 아직 없어요.'), findsNothing);
    expect(find.text(_old2019.title), findsOneWidget);
    final newer = tester.getTopLeft(find.text(_sun4.title).first).dy;
    final older = tester.getTopLeft(find.text(_old2019.title)).dy;
    expect(newer, lessThan(older));

    await pick('삼일예배');
    expect(find.text(_wed.title), findsOneWidget);
    expect(find.text(_fri.title), findsNothing);

    await pick('금요철야');
    expect(find.text(_fri.title), findsOneWidget);
    expect(find.text(_wed.title), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('selecting a pre-2021 year auto-loads that year newest first', (tester) async {
    tester.view.physicalSize = const Size(390, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final older2019 = _v('2019 초 설교', '2019-01-06', 'se20190106-sun4.mp4');
    final s = await _state([_sun5, _sun4], archive: [_sun5, _sun4, older2019, _old2019]);
    addTearDown(s.dispose);
    await tester.pumpWidget(_app(s, const SermonBrowserScreen()));
    await tester.pumpAndSettle();
    // 5.26.199: the archive loads automatically on open, so 2019 is already listed.
    expect(find.text(_old2019.title), findsOneWidget);
    final chip = find.widgetWithText(SanctuaryFilterChip, '2019', skipOffstage: false);
    await _revealChip(tester, chip);
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(find.text(_old2019.title), findsOneWidget);
    expect(find.text(older2019.title), findsOneWidget);
    expect(
      tester.getTopLeft(find.text(_old2019.title)).dy,
      lessThan(tester.getTopLeft(find.text(older2019.title)).dy),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('empty filtered state shows only one load-more button', (tester) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = await _state([_sun5, _sun4]);
    addTearDown(s.dispose);
    await tester.pumpWidget(_app(s, const SermonBrowserScreen()));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '존재하지않는검색어xyz');
    await tester.pumpAndSettle();
    expect(find.text('선택한 조건에 맞는 설교 영상이 아직 없어요.'), findsOneWidget);
    final buttons = find.text('이전 예배 더 불러오기').evaluate().length +
        find.text('설교 영상 더 불러오기').evaluate().length;
    expect(buttons, lessThanOrEqualTo(1));
    expect(find.text('설교 영상 더 불러오기'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('inline preview: release before 3s stops; >=3s locks through release and card dispose', (tester) async {
    final s = await _state(const []);
    addTearDown(s.dispose);
    final show = ValueNotifier<bool>(true);
    addTearDown(show.dispose);
    await tester.pumpWidget(_app(
      s,
      Scaffold(
        body: ValueListenableBuilder<bool>(
          valueListenable: show,
          builder: (_, visible, _) => ListView(children: [
            if (visible) VideoPosterCard(video: _sun4, onPlay: () {}),
            for (var i = 0; i < 6; i++) const SizedBox(height: 300),
          ]),
        ),
      ),
    ));
    final m = InlineVideoPreviewManager.instance;

    // Release before 3 s.
    var g = await tester.startGesture(tester.getCenter(find.text(_sun4.title)));
    await tester.pump(const Duration(milliseconds: 450));
    await _settle(tester);
    expect(find.byKey(const ValueKey('inline-preview-surface')), findsOneWidget);
    expect(find.byKey(const ValueKey('long-press-preview-overlay')), findsNothing);
    expect(created.single.lastVolume, 1.0);
    await tester.pump(const Duration(milliseconds: 1000));
    await g.up();
    await _settle(tester);
    expect(m.isActive, isFalse);
    expect(created.single.disposed, isTrue);
    expect(m.debugLockTimerActive, isFalse);

    // Hold >= 3 s -> locked.
    g = await tester.startGesture(tester.getCenter(find.text(_sun4.title)));
    await tester.pump(const Duration(milliseconds: 450));
    await _settle(tester);
    expect(m.isActive, isTrue);
    expect(m.isLocked, isFalse);
    await tester.pump(const Duration(milliseconds: 2700));
    expect(m.isLocked, isTrue);
    expect(find.text('고정 재생 중'), findsOneWidget);
    await g.up();
    await _settle(tester);
    expect(m.isActive, isTrue);
    expect(m.isLocked, isTrue);
    final locked = created.last;
    expect(locked.disposed, isFalse);
    expect(locked.value.isPlaying, isTrue);
    expect(locked.lastVolume, 1.0);

    // Card scrolled off / disposed: locked preview keeps playing with sound.
    show.value = false;
    await _settle(tester);
    expect(find.byType(VideoPosterCard), findsNothing);
    expect(m.isActive, isTrue);
    expect(locked.disposed, isFalse);
    expect(locked.value.isPlaying, isTrue);
    expect(locked.value.volume, 1.0);
    expect(find.byKey(const ValueKey('inline-preview-stop-bar')), findsOneWidget);

    // Back on screen: card re-attaches to the live controller.
    show.value = true;
    await _settle(tester);
    expect(find.byKey(const ValueKey('inline-preview-surface')), findsOneWidget);
    expect(find.byKey(const ValueKey('inline-preview-stop-bar')), findsNothing);
    expect(identical(m.controller, locked), isTrue);

    // Full playback stops the inline preview.
    await s.playback.open(_sun2);
    await _settle(tester);
    expect(m.isActive, isFalse);
    expect(locked.disposed, isTrue);
    expect(m.debugLockTimerActive, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('starting another preview stops the locked one', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = await _state(const []);
    addTearDown(s.dispose);
    await tester.pumpWidget(_app(
      s,
      Scaffold(
        body: ListView(children: [
          VideoPosterCard(video: _sun4, onPlay: () {}),
          VideoPosterCard(video: _sun2, onPlay: () {}),
        ]),
      ),
    ));
    final m = InlineVideoPreviewManager.instance;
    var g = await tester.startGesture(tester.getCenter(find.text(_sun4.title)));
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump(const Duration(milliseconds: 2700));
    await _settle(tester);
    await g.up();
    await _settle(tester);
    expect(m.isLocked, isTrue);
    final first = created.single;
    g = await tester.startGesture(tester.getCenter(find.text(_sun2.title)));
    await tester.pump(const Duration(milliseconds: 450));
    await _settle(tester);
    expect(first.disposed, isTrue);
    expect(m.currentSource?.title, _sun2.title);
    expect(m.isLocked, isFalse);
    await g.up();
    await _settle(tester);
    expect(m.isActive, isFalse);
    expect(m.debugLockTimerActive, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  group('PiP exit', () {
    Future<void> sendPip(String method, [Object? args]) async {
      final data = const StandardMethodCodec().encodeMethodCall(MethodCall(method, args));
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage('logoson/pip', data, (_) {});
    }

    testWidgets('returned brings PlayerScreen to top once; dismissed pauses without opening it', (tester) async {
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        const MethodChannel('com.church.logosbox/native_engine'),
        (call) async => call.method == 'getCapabilities'
            ? <String, Object>{'platform': 'android', 'sdkInt': 34, 'supportsPip': true}
            : null,
      );
      final fake = _FakePreview('main');
      final s = await _state(const [], playback: (store) => PlaybackController(
            store: store,
            controllerBuilder: (_, _) => fake,
          ));
      addTearDown(s.dispose);
      await s.initCapabilities();
      await s.playback.open(_sun4);
      await fake.play();
      expect(s.playback.hasSession, isTrue);

      await tester.pumpWidget(LogosBoxApp(appState: s));
      await _settle(tester);
      expect(find.byType(PlayerScreen), findsNothing);

      await sendPip('visible', true);
      await sendPip('returned');
      await _settle(tester);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(PlayerScreen), findsOneWidget);
      expect(logosonRouteObserver.playerOnTop, isTrue);

      await sendPip('visible', true);
      await sendPip('returned');
      await _settle(tester);
      expect(logosonRouteObserver.stack.where((r) => r.settings.name == playerRouteName).length, 1);

      await sendPip('visible', true);
      await sendPip('dismissed');
      await _settle(tester);
      expect(fake.value.isPlaying, isFalse);
      expect(logosonRouteObserver.stack.where((r) => r.settings.name == playerRouteName).length, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('dismissed while on another screen pauses and does not push PlayerScreen', (tester) async {
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        const MethodChannel('com.church.logosbox/native_engine'),
        (call) async => call.method == 'getCapabilities'
            ? <String, Object>{'platform': 'android', 'sdkInt': 34, 'supportsPip': true}
            : null,
      );
      final fake = _FakePreview('main');
      final s = await _state(const [], playback: (store) => PlaybackController(
            store: store,
            controllerBuilder: (_, _) => fake,
          ));
      addTearDown(s.dispose);
      await s.initCapabilities();
      await s.playback.open(_sun4);
      await fake.play();
      await tester.pumpWidget(LogosBoxApp(appState: s));
      await _settle(tester);
      await sendPip('visible', true);
      await sendPip('dismissed');
      await _settle(tester);
      expect(fake.value.isPlaying, isFalse);
      expect(find.byType(PlayerScreen), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
