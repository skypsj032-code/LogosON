import 'package:logosbox_app/services/live_engine.dart';
import 'package:flutter/services.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/screens/player_screen.dart';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/app.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response _jsonOk(Object body) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      200,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

AppState _buildTestState(LocalStore store, [PlaybackController? playback]) {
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
                  'title': '주일 2부 예배 - 믿음의 역사',
                  'date': '2026-12-14',
                  'url': 'https://cdn.yonsei.or.kr/101.mp4',
                },
              ],
            },
          ],
        },
      ]);
    }
    if (uri.contains('tv_list.php')) {
      return _jsonOk([
        {
          'seq': 202,
          'title': '은혜의 찬양',
          'date': '2026-12-10',
          'url': 'https://cdn.yonsei.or.kr/202.mp4',
        },
      ]);
    }
    if (uri.contains('v1/trends')) {
      return _jsonOk({'terms': ['믿음', '기도', '감사']});
    }
    if (uri.contains('cd=YN002') && !uri.contains('mo=_view')) {
      return http.Response.bytes(
        utf8.encode('''
        <div onclick="location.href='/page/subp.html?cd=YN002&amp;mo=_view&amp;seq=10'">
          <p class="text-overflo">2026년 12월 13일 교회 주보</p>
          <p class="list-date">2026-12-13</p>
        </div>
        '''),
        200,
      );
    }
    if (uri.contains('cd=YNO02') && !uri.contains('mo=_view')) {
      return http.Response.bytes(
        utf8.encode(
          '<a href="/mc/page/subp.html?cd=YNO02&amp;mo=_view&amp;seq=12&amp;pno=1">결혼 감사 소식</a><span>2026-12-12</span>',
        ),
        200,
      );
    }
    if (uri.contains('cd=YNO02') && uri.contains('mo=_view')) {
      return http.Response.bytes(
        utf8.encode('<div class="sub-content">예식 일시: 토요일 오후 1시</div>'),
        200,
      );
    }
    if (uri.contains('news.yonsei.or.kr')) {
      return http.Response.bytes(utf8.encode('등록된 게시물이 없습니다'), 200);
    }
    return http.Response('Not found', 404);
  });

  return AppState(
    store: store,
    api: ChurchApi(client: client),
    guideApi: ChurchGuideApi(client: client),
    playback: playback ?? PlaybackController(store: store, enableVideoPlugin: false),
  );
}

class _GesturePlayback extends PlaybackController {
  _GesturePlayback(LocalStore store, this.controller) : super(store: store, enableVideoPlugin: false);
  @override
  final AndroidLiveController controller;
  @override
  VideoItem get currentVideo => const VideoItem(title: '영상', date: '', url: 'https://example.org/test');
  @override
  bool get hasSession => true;
  @override
  Duration get duration => const Duration(minutes: 5);
  @override
  Duration get position => const Duration(minutes: 2);
  final seeks = <Duration>[];
  @override
  Future<void> seekTo(Duration target) async { seeks.add(target); }
}

void main() {
  for (final listen in [true, false]) {
    testWidgets('Live session survives volume overlay and screen lock (listen=$listen)', (tester) async {
      SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true});
      const engine = MethodChannel('logoson/live-engine');
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(engine, (call) async {
        calls.add(call);
        return call.method == 'open' ? 43 : null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(engine, null));
      final playback = PlaybackController(store: await LocalStore.open());
      final binding = tester.binding;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await playback.open(const VideoItem(title: '예배', date: '', url: 'https://example.org/test.m3u8'),
          isLive: true, liveAudioSource: LiveAudioSource.church, audioOnly: listen);
      await tester.pump();
      expect(playback.controller, isA<AndroidLiveController>());
      expect(calls.first.arguments['listen'], listen);
      final count = calls.length;
      for (final state in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        binding.handleAppLifecycleStateChanged(state);
        await tester.pump();
      }
      expect(calls, hasLength(count));
      for (final state in [AppLifecycleState.inactive, AppLifecycleState.hidden,
          AppLifecycleState.paused, AppLifecycleState.hidden, AppLifecycleState.inactive,
          AppLifecycleState.resumed]) {
        binding.handleAppLifecycleStateChanged(state);
        await tester.pump();
      }
      expect(calls.skip(count).map((call) => call.method), ['visibility','visibility']);
      expect(calls.skip(count).map((call) => call.arguments['hidden']), [true,false]);
      expect(calls.skip(count).map((call) => call.arguments['listen']), [listen,listen]);
      expect(calls.map((call) => call.method), isNot(contains('pause')));
      await playback.stop();
      playback.dispose();
    });
  }
  testWidgets('Swipe fullscreen, seek both ways, adjust media volume and exit without replacing video', (tester) async {
    SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true});
    const native = MethodChannel('com.church.logosbox/native_engine');
    const engine = MethodChannel('logoson/live-engine');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final events = <String>[];
    messenger.setMockMethodCallHandler(native, (call) async {
      events.add(call.method);
      if (call.method == 'mediaVolume') return 40;
      return null;
    });
    messenger.setMockMethodCallHandler(engine, (call) async {
      events.add(call.method);
      return call.method == 'open' ? 42 : null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(native, null);
      messenger.setMockMethodCallHandler(engine, null);
    });
    final store = await LocalStore.open();
    final video = AndroidLiveController(Uri.parse('https://example.org/test'), 'cts', 'test', false);
    await video.initialize();
    final playback = _GesturePlayback(store,video);
    final state = _buildTestState(store, playback);
    await tester.pumpWidget(AppStateScope(state: state, child: const MaterialApp(home: PlayerScreen())));
    await tester.pumpAndSettle();
    final stage = find.byKey(const ValueKey('playback-stage'));
    Future<void> drag(double x, Offset delta) async {
      final box = tester.getRect(stage);
      await tester.dragFrom(box.topLeft + Offset(box.width * x, box.height * .4), delta);
      await tester.pumpAndSettle();
    }
    await drag(.7,const Offset(-180,0));
    expect(playback.seeks,isEmpty);
    await drag(.5,const Offset(0,-130));
    expect(find.byTooltip('전체화면 닫기'), findsOneWidget);
    await drag(.7,const Offset(-180,0));
    await drag(.3,const Offset(180,0));
    expect(playback.seeks,hasLength(2));
    expect(playback.seeks.first,lessThan(playback.position));
    expect(playback.seeks.last,greaterThan(playback.position));
    await drag(.85,const Offset(0,140));
    expect(events.where((m) => m == 'mediaVolume').length,greaterThan(1));
    expect(events.where((m) => m == 'open'),hasLength(1));
    expect(events, isNot(contains('volume')));
    expect(events, isNot(contains('dispose')));
    expect(find.byType(Texture), findsOneWidget);
    await tester.tap(find.byTooltip('화면 잠금'));
    await tester.pump();
    await drag(.3,const Offset(180,0));
    expect(playback.seeks,hasLength(2));
    await tester.tap(find.byTooltip('화면 잠금 해제'));
    await tester.pump();
    await drag(.5,const Offset(0,130));
    expect(find.byTooltip('전체화면'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    state.dispose();
    await video.dispose();
  });

  for (final live in [false, true]) {
    testWidgets('One player restores inline layout after fullscreen (live=$live)', (tester) async {
      SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true,});
      final state = _buildTestState(await LocalStore.open());
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(354, 768);
      addTearDown(tester.view.reset);
      const channel = MethodChannel('com.church.logosbox/native_engine');
      final events = <String>[];
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'playerOrientation') events.add(call.arguments['mode'] as String);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await state.playback.open(
        const VideoItem(title: '재생 확인', date: '', url: 'https://example.org/video.mp4'),
        isLive: live, startAtMs: live ? null : 991000);
      await tester.pumpWidget(AppStateScope(state: state,
        child: const MaterialApp(home: PlayerScreen())));
      await tester.pumpAndSettle();
      expect(find.byTooltip('다시 시도'), findsOneWidget);
      await tester.tap(find.byTooltip('다시 시도'));
      await tester.pumpAndSettle();
      expect(state.playback.isLive, live);
      expect(find.textContaining('고급 플레이어'), findsNothing);
      expect(find.text('재생 제스처'), findsNothing);
      expect(find.byTooltip('제스처 끄기'), findsNothing);
      expect(find.textContaining('10초 이동'), findsNothing);
      if (!live) {
        expect(find.text('16:31'), findsOneWidget);
        expect(find.text('00:00'), findsNothing);
      }
      await tester.tap(find.byTooltip('전체화면'));
      tester.view.physicalSize = const Size(768,354);
      await tester.pumpAndSettle();
      expect(find.text('재생 제스처'), findsNothing);
      await tester.tap(find.byTooltip('제스처 끄기'));
      await tester.pump();
      expect(find.byTooltip('제스처 켜기'), findsOneWidget);
      await tester.tap(find.byTooltip('제스처 켜기'));
      await tester.pump();
      await tester.tap(find.byTooltip('화면 잠금'));
      await tester.pump();
      expect(find.byTooltip('화면 잠금 해제'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byTooltip('전체화면 닫기'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(354,768);
      await tester.pumpAndSettle();
      expect(find.byTooltip('전체화면'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(events, ['inline','full','inline','leave']);
      expect(tester.takeException(), isNull);
      state.dispose();
    });
  }

  test('Retry preserves CTS source and listening mode', () async {
    SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true,});
    final state = _buildTestState(await LocalStore.open());
    addTearDown(state.dispose);
    final playback = state.playback;
    await playback.open(
      const VideoItem(title: 'CTS', date: '', url: 'https://example.org/live.m3u8'),
      isLive: true, liveAudioSource: LiveAudioSource.cts, audioOnly: true,
    );
    await playback.retry();
    expect(playback.liveAudioSource, LiveAudioSource.cts);
    expect(playback.audioOnly, isTrue);
    expect(playback.position, Duration.zero);
  });

  test('An older stop cannot clear a newer playback session', () async {
    SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true,});
    final state = _buildTestState(await LocalStore.open());
    addTearDown(state.dispose);
    final playback = state.playback;
    await playback.open(const VideoItem(title: 'A', date: '', url: 'https://example.org/a'));
    final closing = playback.stop();
    await playback.open(const VideoItem(title: 'B', date: '', url: 'https://example.org/b'));
    await closing;
    expect(playback.currentVideo?.title, 'B');
  });

  testWidgets('Phone layout renders tabs, search, sermon browser, and player safely', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true,});
    final store = await LocalStore.open();
    final state = _buildTestState(store);

    const channel = MethodChannel('com.church.logosbox/native_engine');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var reads = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'listRecordings') {
        reads++;
        return <Object?>[];
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(LogosBoxApp(appState: state));
    await tester.pumpAndSettle();

    expect(find.text('로고스온'), findsOneWidget);
    expect(find.text('방송 중'), findsOneWidget);
    expect(find.text('주일 2부 예배 - 믿음의 역사'), findsOneWidget);

    await tester.tap(find.text('라이브'));
    await tester.pumpAndSettle();
    expect(find.text('연세중앙교회 생방송 송출 중'), findsOneWidget);
    expect(find.textContaining('2단계'), findsNothing);
    expect(find.textContaining('힐웨이즈 워십'), findsOneWidget);

    await tester.tap(find.text('보관함'));
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == '재생 기록 · 0편',
      ),
      findsOneWidget);
    expect(reads, 1);
    await tester.tap(find.text('라이브'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('보관함'));
    await tester.pumpAndSettle();
    expect(reads, 2);

    await tester.tap(find.text('더보기'));
    await tester.pumpAndSettle();
    expect(find.text('교회 안내'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('more-video-categories')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('영상 검색'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '은혜');
    await tester.tap(find.text('검색').last);
    await tester.pumpAndSettle();
    expect(find.text('은혜의 찬양'), findsOneWidget);

    await tester.tap(find.text('은혜의 찬양'));
    await tester.pumpAndSettle();
    // 5.26.209: the 5-column bar labels the listen button 「듣기」.
    expect(find.byKey(const ValueKey('player-mode-button')), findsOneWidget);
    expect(find.text('듣기'), findsOneWidget);
  });

  testWidgets('Wide desktop dark mode renders NavigationRail without overflow', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true,
      'logosbox.theme_mode': 'dark',
    });
    final store = await LocalStore.open();
    final state = _buildTestState(store);

    tester.view.physicalSize = const Size(1100, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(LogosBoxApp(appState: state));
    await tester.pumpAndSettle();

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.text('로고스온'), findsOneWidget);
  });

  test('Only active video sessions request automatic PiP', () {
    for (var mask = 0; mask < 64; mask++) {
      bool bit(int index) => (mask & (1 << index)) != 0;
      expect(AppState.shouldAutoPip(
        session: bit(0), audioOnly: bit(1), playing: bit(2),
        ready: bit(3), failed: bit(4), completed: bit(5),
      ), mask == 13, reason: 'state $mask');
    }
  });

  test('Playlist tracks nextVideo and previousVideo across VOD items', () async {
    SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true});
    final state = _buildTestState(await LocalStore.open());
    addTearDown(state.dispose);
    final playback = state.playback;
    const list = [
      VideoItem(title: '1부 예배', date: '', url: 'https://example.org/1.mp4'),
      VideoItem(title: '2부 예배', date: '', url: 'https://example.org/2.mp4'),
      VideoItem(title: '3부 예배', date: '', url: 'https://example.org/3.mp4'),
    ];
    await playback.open(list[0], playlist: list);
    expect(playback.previousVideo, isNull);
    expect(playback.nextVideo?.title, '2부 예배');
    await playback.playNext();
    expect(playback.currentVideo?.title, '2부 예배');
    expect(playback.previousVideo?.title, '1부 예배');
    expect(playback.nextVideo?.title, '3부 예배');
    await playback.playPrevious();
    expect(playback.currentVideo?.title, '1부 예배');
    await playback.stop();
    expect(playback.nextVideo, isNull);
    expect(playback.previousVideo, isNull);
    expect(playback.liveAudioSource, isNull);
  });
}
