import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/app.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/screens/home_screen.dart';
import 'package:logosbox_app/screens/live_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/native_bridge.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestBridge extends NativeBridge {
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
      const PlaybackSettings(usageStatsSend: false, liveWait: false);

  @override
  Future<String> getAppVersion() async => '5.26.218';
}

class _FakeChurchApi extends ChurchApi {
  _FakeChurchApi({required this.onLive}) : super(client: MockClient((_) async => http.Response('[]', 200)));

  Future<LiveStatus> Function() onLive;

  @override
  Future<LiveStatus> fetchLiveStatus() => onLive();

  @override
  Future<HomeFeedData> fetchHomeFeed() async => const HomeFeedData(sections: []);
}

class _FakeGuideApi extends ChurchGuideApi {
  _FakeGuideApi() : super(client: MockClient((_) async => http.Response('', 200)));

  Future<GuidePage> Function(int page)? onBulletins;
  Future<GuidePage> Function(int page)? onNews;
  Future<String> Function(String id)? onNewsBody;
  Future<List<GuideEntry>> Function(int limit)? onNewspaper;
  Future<String> Function(GuideEntry entry)? onNewspaperExcerpt;

  @override
  Future<GuidePage> bulletins(int page) async =>
      onBulletins != null ? onBulletins!(page) : const GuidePage(entries: [], hasMore: false);

  @override
  Future<GuidePage> news(int page) async =>
      onNews != null ? onNews!(page) : const GuidePage(entries: [], hasMore: false);

  @override
  Future<String> newsBody(String id) async =>
      onNewsBody != null ? onNewsBody!(id) : '';

  @override
  Future<List<GuideEntry>> recentNewspaper(int limit) async =>
      onNewspaper != null ? onNewspaper!(limit) : const [];

  @override
  Future<String> newspaperExcerpt(GuideEntry entry) async =>
      onNewspaperExcerpt != null ? onNewspaperExcerpt!(entry) : '';
}

void _mockChannels(WidgetTester tester) {
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  for (final name in [
    'com.church.logosbox/native_engine',
    'logoson/live-engine',
    'logoson/deep-link',
    'logoson/updater',
    'logoson/media-session',
    'logoson/auto-download',
  ]) {
    messenger.setMockMethodCallHandler(MethodChannel(name), (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(MethodChannel(name), null));
  }
}

Future<AppState> _makeState({
  required ChurchApi api,
  required ChurchGuideApi guideApi,
}) async {
  SharedPreferences.setMockInitialValues({
    'logoson.phone_options_imported_v1': true,
    'logoson.whats_new_seen_version': '5.26.218',
    'logoson.app_guide_seen': true,
  });
  final store = await LocalStore.open();
  return AppState(
    store: store,
    api: api,
    guideApi: guideApi,
    playback: PlaybackController(store: store, enableVideoPlugin: false),
    nativeBridge: _TestBridge(),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Home shows checking state before initial live response (not 방송 대기)',
      (tester) async {
    _mockChannels(tester);
    final pending = Completer<LiveStatus>();
    final api = _FakeChurchApi(onLive: () => pending.future);
    final state = await _makeState(api: api, guideApi: _FakeGuideApi());
    addTearDown(state.dispose);

    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: MaterialApp(
          theme: LogosTheme.build(Brightness.light),
          home: const Scaffold(body: HomeScreen()),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('방송 상태 확인 중 · 잠시만 기다려 주세요'), findsOneWidget);
    expect(find.textContaining('방송 대기 ·'), findsNothing);

    pending.complete(
      const LiveStatus(
        open: false,
        url: '',
        message: '월,화,수,목,금,토 (09:00 ~ 13:30) 매일 오전기도모임 (오전 10시~낮 12시)',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('방송 대기 · 09:00~13:30 매일 오전기도모임 (월~토)'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Home waiting schedule wraps without single-line ellipsis on 320px at 2.0x text scale',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 720);
    addTearDown(tester.view.reset);
    _mockChannels(tester);

    final api = _FakeChurchApi(
      onLive: () async => const LiveStatus(
        open: false,
        url: '',
        message: '월,화,수,목,금,토 (09:00 ~ 13:30) 매일 오전기도모임 특별 안내 문구',
      ),
    );
    final state = await _makeState(api: api, guideApi: _FakeGuideApi());
    addTearDown(state.dispose);

    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: MaterialApp(
          theme: LogosTheme.build(Brightness.light),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2.0)),
            child: child!,
          ),
          home: const Scaffold(body: HomeScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final textFinder = find.textContaining('09:00~13:30 매일 오전기도모임');
    expect(textFinder, findsOneWidget);
    final widget = tester.widget<Text>(textFinder);
    expect(widget.maxLines, isNull);
    expect(widget.overflow, isNot(TextOverflow.ellipsis));

    final refreshBtn = find.byKey(const ValueKey('home-live-refresh-button'));
    final checkBtn = find.byKey(const ValueKey('home-live-tab-button'));
    expect(tester.getSize(refreshBtn).height, greaterThanOrEqualTo(48));
    expect(tester.getSize(checkBtn).height, greaterThanOrEqualTo(48));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Home and Live do not show stale 방송 중 as confirmed state after refresh failure',
      (tester) async {
    _mockChannels(tester);
    var shouldFail = false;
    final api = _FakeChurchApi(
      onLive: () async {
        if (shouldFail) throw const ApiException('offline');
        return const LiveStatus(
          open: true,
          url: 'https://cdn.example.com/live.m3u8',
          message: '실시간 예배',
        );
      },
    );
    final state = await _makeState(api: api, guideApi: _FakeGuideApi());
    addTearDown(state.dispose);

    // Home test
    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: MaterialApp(
          theme: LogosTheme.build(Brightness.light),
          home: const Scaffold(body: HomeScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('방송 중'), findsOneWidget);

    shouldFail = true;
    await tester.tap(find.byTooltip('방송 상태 새로고침'));
    await tester.pumpAndSettle();
    expect(find.text('방송 중'), findsNothing);
    expect(find.text('방송 확인 실패 · 연결을 확인해 주세요'), findsOneWidget);
    expect(find.textContaining('직전 확인 상태: 방송 중'), findsOneWidget);

    // LiveScreen test
    shouldFail = false;
    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: MaterialApp(
          theme: LogosTheme.build(Brightness.light),
          home: const Scaffold(body: LiveScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('방송 중'), findsOneWidget);
    expect(find.text('연세중앙교회 생방송 송출 중'), findsOneWidget);

    shouldFail = true;
    await tester.tap(find.text('지금 방송 확인'));
    await tester.pumpAndSettle();
    expect(find.text('확인 실패'), findsOneWidget);
    expect(find.text('방송 중'), findsNothing);
    expect(find.text('연세중앙교회 생방송 송출 중'), findsNothing);
    expect(find.textContaining('직전 확인 상태: 방송 중'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Home guides clear on empty response, never mix stale excerpt, and show retry on error',
      (tester) async {
    _mockChannels(tester);
    final api = _FakeChurchApi(
      onLive: () async => const LiveStatus(open: false, url: '', message: '주일예배 10:00'),
    );
    final guideApi = _FakeGuideApi();
    var step = 0;
    guideApi.onNews = (_) async {
      if (step == 0) {
        return const GuidePage(
          entries: [GuideEntry(id: '1', title: '[알림] 첫 번째 소식', date: '2026-12-20', url: '')],
          hasMore: false,
        );
      }
      if (step == 1) {
        return const GuidePage(
          entries: [GuideEntry(id: '2', title: '[알림] 두 번째 소식', date: '2026-12-27', url: '')],
          hasMore: false,
        );
      }
      if (step == 2) {
        return const GuidePage(entries: [], hasMore: false);
      }
      throw const ApiException('network');
    };
    guideApi.onNewsBody = (id) async {
      if (id == '1') return '일시: 2026년 12월 20일 오전';
      throw const ApiException('body failed');
    };

    final state = await _makeState(api: api, guideApi: guideApi);
    addTearDown(state.dispose);

    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: MaterialApp(
          theme: LogosTheme.build(Brightness.light),
          home: const Scaffold(body: HomeScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('첫 번째 소식'), findsOneWidget);
    expect(find.textContaining('2026년 12월 20일 오전'), findsOneWidget);

    // Step 1: new news item succeeds, body fails -> old excerpt MUST be cleared.
    step = 1;
    await tester.drag(find.byType(ListView).first, const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(find.textContaining('두 번째 소식'), findsOneWidget);
    expect(find.textContaining('2026년 12월 20일 오전'), findsNothing);

    // Step 2: successful empty list -> clears previous news item.
    step = 2;
    await tester.drag(find.byType(ListView).first, const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(find.textContaining('두 번째 소식'), findsNothing);
    expect(find.text('최신 교우소식을 확인해 보세요.'), findsOneWidget);

    // Step 3: list failure -> shows error banner with retry button.
    step = 3;
    await tester.drag(find.byType(ListView).first, const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(find.text('교우소식을 불러오지 못했어요. 다시 시도해 주세요.'), findsOneWidget);
    expect(find.byKey(const ValueKey('home-news-retry')), findsOneWidget);

    // Recover via retry button.
    step = 0;
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('home-news-retry')),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-news-retry')));
    await tester.pumpAndSettle();
    expect(find.text('교우소식을 불러오지 못했어요. 다시 시도해 주세요.'), findsNothing);
    expect(find.textContaining('첫 번째 소식'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final brightness in Brightness.values) {
    testWidgets('Live and Home buttons stack cleanly on 320dp at 200% in $brightness',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 720);
      addTearDown(tester.view.reset);
      _mockChannels(tester);

      final api = _FakeChurchApi(
        onLive: () async => const LiveStatus(
          open: true,
          url: 'https://cdn.example.com/live.m3u8',
          message: '09:00~13:30 매일 오전기도모임',
        ),
      );
      final state = await _makeState(api: api, guideApi: _FakeGuideApi());
      addTearDown(state.dispose);

      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: MaterialApp(
            theme: LogosTheme.build(brightness),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2.0)),
              child: child!,
            ),
            home: const Scaffold(body: LiveScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final watchBtn = find.text('생방송 보기');
      final listenBtn = find.text('듣기 모드');
      expect(watchBtn, findsOneWidget);
      expect(listenBtn, findsOneWidget);
      expect(tester.getTopLeft(listenBtn).dy, greaterThan(tester.getBottomLeft(watchBtn).dy));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('Bottom NavigationBar adds system gesture padding instead of squashing bar height',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.padding = const FakeViewPadding(bottom: 34);
    addTearDown(tester.view.reset);
    _mockChannels(tester);

    final state = await _makeState(
      api: _FakeChurchApi(
        onLive: () async => const LiveStatus(open: false, url: '', message: '주일예배 10:00'),
      ),
      guideApi: _FakeGuideApi(),
    );
    addTearDown(state.dispose);

    await tester.pumpWidget(LogosBoxApp(appState: state));
    await tester.pumpAndSettle();

    final navBar = find.byKey(const ValueKey('tab-sliding-pill'));
    expect(navBar, findsOneWidget);
    // 5.26.218: the system gesture inset is reserved outside the floating bar,
    // so the bar itself keeps its full content height (not squashed).
    expect(tester.getSize(navBar).height, greaterThanOrEqualTo(56));
    final pill = find.byKey(const ValueKey('floating-tab-pill'));
    expect(tester.getBottomLeft(pill).dy, lessThanOrEqualTo(844 - 34));
    expect(tester.getSize(pill).height, greaterThanOrEqualTo(56));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
