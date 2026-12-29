import 'dart:async';
import 'dart:convert';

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
import 'package:logosbox_app/screens/sermon_browser_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:logosbox_app/widgets/sanctuary_widgets.dart';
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
  Future<void> play() async => value = value.copyWith(isPlaying: true, isCompleted: false);
  @override
  Future<void> pause() async => value = value.copyWith(isPlaying: false);
  @override
  Future<void> seekTo(Duration position) async =>
      value = value.copyWith(position: position, isCompleted: false);
  @override
  Future<void> setPlaybackSpeed(double speed) async => value = value.copyWith(playbackSpeed: speed);
  @override
  Future<void> setVolume(double volume) async =>
      value = value.copyWith(volume: volume.clamp(0.0, 1.0));

  void simulateCompleted() {
    value = value.copyWith(position: value.duration, isPlaying: false, isCompleted: true);
  }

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
const _v2 = VideoItem(
  title: '주일 3부 예배 - 은혜의 자리',
  date: '2026-12-14',
  url: 'https://cdn.yonsei.or.kr/102.mp4',
  seq: '102',
  category: '예배',
);

http.Response _jsonOk(Object body) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      200,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

class _H {
  _H(this.playback, this.state, this.created);
  final PlaybackController playback;
  final AppState state;
  final List<_FakeController> created;
  _FakeController get current => playback.controller! as _FakeController;
}

Future<_H> _harness({
  Map<String, Object> prefs = const {},
  bool hangHome = false,
}) async {
  SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true, ...prefs});
  final store = await LocalStore.open();
  final client = MockClient((req) async {
    final uri = req.url.toString();
    if (hangHome && (uri.contains('tv_home.php') || uri.contains('sermon') || uri.contains('.php'))) {
      // Never completes: keeps the initial loading state.
      return Completer<http.Response>().future;
    }
    if (uri.contains('liveurl.php')) {
      return _jsonOk({'liveflag': 'N', 'url': '', 'livebr': '주일예배 10:00'});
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
                {'seq': 102, 'title': _v2.title, 'date': _v2.date, 'url': _v2.url},
              ],
            },
          ],
        },
      ]);
    }
    if (uri.contains('v1/trends')) return _jsonOk({'terms': <String>[]});
    return http.Response('Not found', 404);
  });
  final created = <_FakeController>[];
  final playback = PlaybackController(
    store: store,
    controllerBuilder: (video, isLive) {
      final c = _FakeController(video.url, isLive: isLive);
      created.add(c);
      return c;
    },
  );
  final state = AppState(
    store: store,
    api: ChurchApi(client: client),
    guideApi: ChurchGuideApi(client: client),
    playback: playback,
  );
  return _H(playback, state, created);
}

Widget _app(_H h, Widget home, {Brightness brightness = Brightness.light}) => AppStateScope(
      state: h.state,
      child: AnimatedBuilder(
        animation: h.state,
        builder: (_, _) => MaterialApp(theme: LogosTheme.build(brightness), home: home),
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

final _haptics = <String>[];
String? _clipboard;

void _mockPlatform() {
  _haptics.clear();
  _clipboard = null;
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'HapticFeedback.vibrate') _haptics.add('${call.arguments}');
    if (call.method == 'Clipboard.setData') {
      _clipboard = (call.arguments as Map)['text'] as String?;
    }
    if (call.method == 'Clipboard.getData') {
      return _clipboard == null ? null : <String, Object?>{'text': _clipboard};
    }
    return null;
  });
}

Future<void> _doubleTapAt(WidgetTester tester, Offset p) async {
  await tester.tapAt(p);
  await tester.pump(const Duration(milliseconds: 60));
  await tester.tapAt(p);
  await tester.pump(const Duration(milliseconds: 60));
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
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(_mockPlatform);
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    debugDefaultTargetPlatformOverride = null;
  });

  group('5.26.186 player gestures', () {
    testWidgets('double tap right/left thirds seeks ±10s with overlay + cumulative label',
        (tester) async {
      _size(tester, const Size(390, 844));
      final h = await _harness();
      await h.playback.open(_v1);
      await h.playback.seekTo(const Duration(minutes: 5));
      await tester.pumpWidget(_app(h, const PlayerScreen()));
      await _settle(tester);
      final stage = tester.getRect(find.byKey(const ValueKey('playback-stage')));

      await _doubleTapAt(tester, Offset(stage.left + stage.width * 0.85, stage.center.dy));
      expect(h.playback.position, const Duration(minutes: 5, seconds: 10));
      expect(find.byKey(const ValueKey('player-seek-flash')), findsOneWidget);
      expect(find.text('+10초'), findsOneWidget);
      expect(_haptics, contains('HapticFeedbackType.selectionClick'));

      // Consecutive double tap accumulates.
      await _doubleTapAt(tester, Offset(stage.left + stage.width * 0.85, stage.center.dy));
      expect(h.playback.position, const Duration(minutes: 5, seconds: 20));
      expect(find.text('+20초'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 700));
      expect(find.byKey(const ValueKey('player-seek-flash')), findsNothing);

      await tester.pump(const Duration(milliseconds: 1200));
      await _doubleTapAt(tester, Offset(stage.left + stage.width * 0.15, stage.center.dy));
      expect(h.playback.position, const Duration(minutes: 5, seconds: 10));
      expect(find.text('-10초'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 700));

      // Centre third double tap does not seek.
      await tester.pump(const Duration(milliseconds: 1200));
      final before = h.playback.position;
      await _doubleTapAt(tester, stage.center);
      expect(h.playback.position, before);
      expect(find.byKey(const ValueKey('player-seek-flash')), findsNothing);

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });

    testWidgets('single tap still toggles controls', (tester) async {
      _size(tester, const Size(390, 844));
      final h = await _harness();
      await h.playback.open(_v1);
      await tester.pumpWidget(_app(h, const PlayerScreen()));
      await _settle(tester);
      final stage = find.byKey(const ValueKey('playback-stage'));
      final hadControls = find.byKey(const ValueKey('player-center-controls')).evaluate().isNotEmpty;
      final r = tester.getRect(stage);
      await tester.tapAt(Offset(r.center.dx, r.top + 12));
      await tester.pump(const Duration(milliseconds: 400));
      final nowControls = find.byKey(const ValueKey('player-center-controls')).evaluate().isNotEmpty;
      expect(nowControls, isNot(hadControls));
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });

    testWidgets('long press plays temporary 2.0x with badge and restores on release',
        (tester) async {
      _size(tester, const Size(390, 844));
      final h = await _harness();
      await h.playback.open(_v1);
      await h.playback.setSpeed(1.5);
      await h.current.play();
      await tester.pumpWidget(_app(h, const PlayerScreen()));
      await _settle(tester);
      final stage = tester.getRect(find.byKey(const ValueKey('playback-stage')));

      final press = Offset(stage.center.dx, stage.top + 12);
      final g = await tester.startGesture(press);
      await tester.pump(const Duration(milliseconds: 700));
      expect(h.current.value.playbackSpeed, 2.0);
      expect(find.byKey(const ValueKey('player-boost-badge')), findsOneWidget);
      expect(find.text('2.0x 빠르게 재생 중'), findsOneWidget);
      expect(_haptics, contains('HapticFeedbackType.lightImpact'));

      await g.up();
      await tester.pump(const Duration(milliseconds: 400));
      expect(h.current.value.playbackSpeed, 1.5);
      expect(find.byKey(const ValueKey('player-boost-badge')), findsNothing);
      expect(h.playback.speed, 1.5);

      // Cancel also restores.
      final g2 = await tester.startGesture(press);
      await tester.pump(const Duration(milliseconds: 700));
      expect(h.current.value.playbackSpeed, 2.0);
      await g2.cancel();
      await tester.pump(const Duration(milliseconds: 400));
      expect(h.current.value.playbackSpeed, 1.5);
      expect(find.byKey(const ValueKey('player-boost-badge')), findsNothing);

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });

    testWidgets('live ignores double tap seek and long press boost', (tester) async {
      _size(tester, const Size(390, 844));
      final h = await _harness();
      await h.playback.open(_v1, isLive: true);
      await tester.pumpWidget(_app(h, const PlayerScreen()));
      await _settle(tester);
      final stage = tester.getRect(find.byKey(const ValueKey('playback-stage')));
      await _doubleTapAt(tester, Offset(stage.left + stage.width * 0.85, stage.center.dy));
      expect(find.byKey(const ValueKey('player-seek-flash')), findsNothing);
      final g = await tester.startGesture(Offset(stage.center.dx, stage.top + 12));
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.byKey(const ValueKey('player-boost-badge')), findsNothing);
      await g.up();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });
  });

  group('5.26.186 bottom tab re-tap scrolls to top', () {
    testWidgets('home and 더보기 re-tap animate to offset 0', (tester) async {
      _size(tester, const Size(390, 844));
      final h = await _harness();
      await tester.pumpWidget(LogosBoxApp(appState: h.state));
      await _settle(tester);

      ScrollPosition posOf(Finder list) =>
          tester.state<ScrollableState>(find.descendant(of: list, matching: find.byType(Scrollable)).first).position;

      final homeList = find.byType(ListView).first;
      await tester.drag(homeList, const Offset(0, -600));
      await _settle(tester);
      final homePos = posOf(homeList);
      expect(homePos.pixels, greaterThan(0));
      _haptics.clear();
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('홈')));
      await tester.pumpAndSettle();
      expect(homePos.pixels, 0);
      expect(_haptics, contains('HapticFeedbackType.selectionClick'));

      // Already at top: no haptic.
      _haptics.clear();
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('홈')));
      await tester.pumpAndSettle();
      expect(_haptics, isEmpty);

      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('더보기')));
      await _settle(tester);
      final moreList = find.byType(ListView).hitTestable().first;
      await tester.drag(moreList, const Offset(0, -500));
      await _settle(tester);
      final morePos = posOf(moreList);
      expect(morePos.maxScrollExtent, greaterThan(0));
      {
        expect(morePos.pixels, greaterThan(0));
        await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('더보기')));
        await tester.pumpAndSettle();
        expect(morePos.pixels, 0);
      }

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });

    testWidgets('library re-tap animates to offset 0', (tester) async {
      _size(tester, const Size(390, 500));
      final h = await _harness();
      await tester.pumpWidget(LogosBoxApp(appState: h.state));
      await _settle(tester);
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('보관함')));
      await _settle(tester);
      final libList = find.descendant(of: find.byType(LibraryScreen), matching: find.byType(ListView)).first;
      await tester.drag(libList, const Offset(0, -400));
      await _settle(tester);
      final pos = tester
          .state<ScrollableState>(find.descendant(of: libList, matching: find.byType(Scrollable)).first)
          .position;
      expect(pos.maxScrollExtent, greaterThan(0));
      {
        expect(pos.pixels, greaterThan(0));
        await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('보관함')));
        await tester.pumpAndSettle();
        expect(pos.pixels, 0);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });
  });

  group('5.26.186 skeleton loading', () {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      testWidgets('skeleton renders and disposes cleanly (${brightness.name})', (tester) async {
        await tester.pumpWidget(MaterialApp(
          theme: LogosTheme.build(brightness),
          home: const Scaffold(body: SingleChildScrollView(child: SanctuaryVideoListSkeleton(count: 4))),
        ));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(SanctuaryVideoCardSkeleton), findsNWidgets(4));
        expect(find.byType(SanctuarySkeletonBox), findsNWidgets(12));
        final box = tester.widget<Container>(find.descendant(
          of: find.byType(SanctuarySkeletonBox).first,
          matching: find.byType(Container),
        ));
        final color = (box.decoration! as BoxDecoration).color!;
        expect(color, brightness == Brightness.light ? const Color(0xFFF1EDE8) : const Color(0xFF2A2724));
        await tester.pumpWidget(const SizedBox.shrink());
        expect(tester.binding.transientCallbackCount, 0);
      });
    }

    testWidgets('home shows skeleton cards during initial load', (tester) async {
      _size(tester, const Size(390, 844));
      final h = await _harness(hangHome: true);
      await tester.pumpWidget(LogosBoxApp(appState: h.state));
      await _settle(tester);
      expect(find.byKey(const ValueKey('video-list-skeleton')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 30)); // flush request timeouts
      h.state.dispose();
    });

    testWidgets('sermon browser shows skeleton cards during initial load', (tester) async {
      _size(tester, const Size(390, 844));
      final h = await _harness(hangHome: true);
      await tester.pumpWidget(_app(h, const SermonBrowserScreen()));
      await _settle(tester);
      expect(find.byKey(const ValueKey('video-list-skeleton')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 30)); // flush request timeouts
      h.state.dispose();
    });
  });

  group('5.26.186 sleep timer', () {
    test('timed sleep fades volume over last 5s and restores after pause', () async {
      final h = await _harness();
      var now = DateTime(2026, 12, 24, 22);
      h.playback.sleepClock = () => now;
      await h.playback.open(_v1);
      await h.current.play();
      await h.current.setVolume(0.8);
      h.playback.sleepAfter(15);
      expect(h.playback.sleepAt, isNotNull);

      now = now.add(const Duration(minutes: 14, seconds: 50));
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(h.current.value.volume, 0.8);

      now = now.add(const Duration(seconds: 7, milliseconds: 500)); // 2.5s left
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(h.current.value.volume, closeTo(0.4, 0.01));
      expect(h.current.value.isPlaying, isTrue);

      now = now.add(const Duration(seconds: 3));
      await Future<void>.delayed(const Duration(milliseconds: 600));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(h.current.value.isPlaying, isFalse);
      expect(h.current.value.volume, closeTo(0.8, 0.001));
      expect(h.playback.sleepAt, isNull);
      h.state.dispose();
    });

    test('cancelling during fade restores original volume', () async {
      final h = await _harness();
      var now = DateTime(2026, 12, 24, 22);
      h.playback.sleepClock = () => now;
      await h.playback.open(_v1);
      await h.current.play();
      h.playback.sleepAfter(15);
      now = now.add(const Duration(minutes: 14, seconds: 58));
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(h.current.value.volume, lessThan(1.0));
      h.playback.sleepAfter(0);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(h.current.value.volume, 1.0);
      expect(h.playback.sleepAt, isNull);
      h.state.dispose();
    });

    test('「이번 설교 끝나면 종료」 blocks repeat loop and autoplay at the end', () async {
      final h = await _harness();
      await h.playback.open(_v1, playlist: const [_v1, _v2]);
      await h.current.play();
      h.playback.sleepAfterCurrentEnds();
      expect(h.playback.sleepAtEnd, isTrue);
      h.current.simulateCompleted();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(h.playback.sleepAtEnd, isFalse);
      expect(h.playback.autoplaySeconds, isNull);
      expect(h.playback.currentVideo?.url, _v1.url);
      expect(h.created, hasLength(1));
      h.state.dispose();
    });

    testWidgets('sleep sheet offers 「이번 설교 끝나면 종료」', (tester) async {
      _size(tester, const Size(390, 844));
      final h = await _harness();
      await h.playback.open(_v1);
      await tester.pumpWidget(_app(h, const PlayerScreen()));
      await _settle(tester);
      final more = find.byKey(const ValueKey('player-more-button'));
      await _revealInBar(tester, more);
      await tester.tap(more);
      await _settle(tester);
      final option = find.byKey(const ValueKey('sleep-end-of-sermon'));
      await tester.ensureVisible(option);
      await _settle(tester);
      expect(find.text('이번 설교 끝나면 종료'), findsOneWidget);
      expect(tester.getSize(option).height, greaterThanOrEqualTo(48));
      await tester.tap(option);
      await _settle(tester);
      expect(h.playback.sleepAtEnd, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });
  });

  group('5.26.186 bookmark copy', () {
    final bookmarks = [
      {
        'id': 'bm_a',
        'videoKey': _v1.resumeKey,
        'video': _v1.toJson(),
        'positionMs': 754000,
        'memo': '은혜받은 구절',
        'createdAtMs': 2,
      },
      {
        'id': 'bm_b',
        'videoKey': _v2.resumeKey,
        'video': _v2.toJson(),
        'positionMs': 65000,
        'memo': '',
        'createdAtMs': 1,
      },
    ];

    test('share text format', () {
      final withMemo = SermonBookmark(
        id: 'x', video: _v1, videoKey: _v1.resumeKey, positionMs: 1455000, createdAtMs: 0, memo: '메모');
      expect(bookmarkShareText(withMemo), '[${_v1.title}] (24:15)\n메모\n${_v1.url}');
      final noMemo = SermonBookmark(
        id: 'y', video: _v2, videoKey: _v2.resumeKey, positionMs: 65000, createdAtMs: 0);
      expect(bookmarkShareText(noMemo), '[${_v2.title}] (01:05)\n${_v2.url}');
    });

    testWidgets('player bookmark sheet copy button (48dp) copies and shows snackbar', (tester) async {
      _size(tester, const Size(390, 844));
      final h = await _harness(prefs: {'logosbox.sermon_bookmarks': jsonEncode(bookmarks)});
      await h.playback.open(_v1);
      await tester.pumpWidget(_app(h, const PlayerScreen()));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('player-more-button')));
      await _settle(tester);
      final pill = find.byKey(const ValueKey('player-bookmark-button'));
      await tester.ensureVisible(pill);
      await tester.tap(pill);
      await _settle(tester);
      final copy = find.byKey(const ValueKey('bookmark-copy-bm_a'));
      expect(copy, findsOneWidget);
      final size = tester.getSize(copy);
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
      expect(tester.widget<IconButton>(copy).tooltip, '북마크 복사');
      await tester.tap(copy);
      await _settle(tester);
      expect(_clipboard, '[${_v1.title}] (12:34)\n은혜받은 구절\n${_v1.url}');
      expect(find.text('북마크 내용을 복사했어요.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });

    testWidgets('library bookmark row copy button copies without memo line', (tester) async {
      _size(tester, const Size(390, 900));
      final h = await _harness(prefs: {'logosbox.sermon_bookmarks': jsonEncode(bookmarks)});
      await tester.pumpWidget(_app(h, const Scaffold(body: LibraryScreen())));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('library-filter-bookmarks')));
      await _settle(tester);
      final copy = find.descendant(
        of: find.byKey(const ValueKey('library-bookmark-bm_b')),
        matching: find.byKey(const ValueKey('bookmark-copy-bm_b')),
      );
      expect(copy, findsOneWidget);
      final size = tester.getSize(copy);
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
      await tester.ensureVisible(copy);
      await tester.tap(copy);
      await _settle(tester);
      expect(_clipboard, '[${_v2.title}] (01:05)\n${_v2.url}');
      expect(find.text('북마크 내용을 복사했어요.'), findsOneWidget);
      expect(h.playback.hasSession, isFalse);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });
  });
}
