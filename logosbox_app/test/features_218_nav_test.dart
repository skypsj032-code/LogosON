
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/screens/home_screen.dart';
import 'package:logosbox_app/screens/more_screen.dart';
import 'package:logosbox_app/screens/settings_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/native_bridge.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:logosbox_app/app.dart';
import 'package:logosbox_app/widgets/control_surface.dart';
import 'package:logosbox_app/services/easy_mode.dart';
import 'package:logosbox_app/widgets/floating_tab_bar.dart';
import 'package:logosbox_app/widgets/logos_motion.dart';

class _TestBridge extends NativeBridge {
  _TestBridge({this.recordings = const []});

  final List<Map<Object?, Object?>> recordings;
  int importFolderCalls = 0;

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
  Future<String> getAppVersion() async => '5.26.222';

  @override
  Future<List<Map<Object?, Object?>>?> listRecordings() async => recordings;

  @override
  Future<int?> importSavedMedia({bool folder = false}) async {
    if (folder) importFolderCalls++;
    return 1;
  }
}

class _FakeChurchApi extends ChurchApi {
  _FakeChurchApi({required this.liveOpen})
      : super(client: MockClient((_) async => http.Response('[]', 200)));

  final bool liveOpen;

  @override
  Future<LiveStatus> fetchLiveStatus() async => LiveStatus(
        open: liveOpen,
        url: liveOpen ? 'https://cdn.example.com/live.m3u8' : '',
        message: liveOpen
            ? '주일예배 실시간 방송'
            : '월,화,수,목,금,토 (09:00 ~ 13:30) 매일 오전기도모임',
      );

  @override
  Future<HomeFeedData> fetchHomeFeed() async => const HomeFeedData(sections: []);
}

class _FakeGuideApi extends ChurchGuideApi {
  _FakeGuideApi() : super(client: MockClient((_) async => http.Response('', 200)));

  @override
  Future<GuidePage> bulletins(int page) async =>
      const GuidePage(entries: [], hasMore: false);

  @override
  Future<GuidePage> news(int page) async =>
      const GuidePage(entries: [], hasMore: false);

  @override
  Future<List<GuideEntry>> recentNewspaper(int limit) async => const [];
}

void _mockChannels() {
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  for (final name in [
    'com.church.logosbox/native_engine',
    'logoson/live-engine',
    'logoson/deep-link',
    'logoson/updater',
    'logoson/media-session',
    'logoson/auto-download',
    'logoson/saved-media',
    'logoson/church-updates',
    'logoson/worship-reminder',
    'logoson/drive-sync',
  ]) {
    messenger.setMockMethodCallHandler(MethodChannel(name), (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(MethodChannel(name), null));
  }
}

Future<({AppState state, _TestBridge bridge})> _makeState({
  bool liveOpen = false,
  Map<String, Object> prefs = const {},
  List<Map<Object?, Object?>> recordings = const [],
}) async {
  SharedPreferences.setMockInitialValues({
    'logoson.phone_options_imported_v1': true,
    'logoson.whats_new_seen_version': '5.26.222',
    'logoson.app_guide_seen': true,
    ...prefs,
  });
  final store = await LocalStore.open();
  final bridge = _TestBridge(recordings: recordings);
  final state = AppState(
    store: store,
    api: _FakeChurchApi(liveOpen: liveOpen),
    guideApi: _FakeGuideApi(),
    playback: PlaybackController(store: store, enableVideoPlugin: false),
    nativeBridge: bridge,
  );
  await state.initCapabilities();
  return (state: state, bridge: bridge);
}


Finder _tab(String label) => find.descendant(
      of: find.byKey(const ValueKey('tab-sliding-pill')),
      matching: find.text(label),
    );

int _selected(WidgetTester tester) => tester
    .widget<NavigationBar>(find.byKey(const ValueKey('tab-sliding-pill')))
    .selectedIndex;

Future<void> _tapTab(WidgetTester tester, String label) async {
  await tester.tap(_tab(label));
  await tester.pumpAndSettle();
}

Future<void> _start(
  WidgetTester tester, {
  double width = 390,
  double scale = 1.0,
  bool easy = false,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 800);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  _mockChannels();
  final h = await _makeState(prefs: {kEasyModePrefKey: easy});
  addTearDown(h.state.dispose);
  await EasyModeSettings.set(easy);
  await tester.pumpWidget(LogosBoxApp(appState: h.state));
  await tester.pumpAndSettle();
}

Future<void> _scrollMore(WidgetTester tester) async {
  await tester.drag(find.byType(MoreScreen), const Offset(0, -160));
  await tester.pumpAndSettle();
}

Rect _pill(WidgetTester tester) => tester.getRect(find.descendant(
      of: find.byKey(const ValueKey('floating-tab-pill')),
      matching: find.byType(ControlSurface),
    ).first);

void _expectTabsVisible(WidgetTester tester) {
  final pill = _pill(tester);
  for (final label in ['홈', '라이브', '보관함', '더보기']) {
    expect(_tab(label), findsOneWidget);
    final rect = tester.getRect(_tab(label));
    expect(rect.left, greaterThanOrEqualTo(pill.left - 0.5));
    expect(rect.right, lessThanOrEqualTo(pill.right + 0.5));
    expect(rect.top, greaterThanOrEqualTo(pill.top - 0.5));
    expect(rect.bottom, lessThanOrEqualTo(pill.bottom + 0.5));
  }
  final quick = tester.getSize(find.byKey(const ValueKey('tab-quick-menu-button')));
  expect(quick.width, greaterThanOrEqualTo(48));
  expect(quick.height, greaterThanOrEqualTo(48));
  expect(tester.takeException(), isNull);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    EasyModeSettings.enabled.value = false;
  });

  testWidgets('tapping each tab selects it', (tester) async {
    await _start(tester);
    expect(_selected(tester), 0);
    for (final (index, label) in ['홈', '라이브', '보관함', '더보기'].indexed) {
      await _tapTab(tester, label);
      expect(_selected(tester), index);
    }
    await _tapTab(tester, '홈');
    expect(_selected(tester), 0);
  });

  testWidgets('re-tapping the active tab returns to the top', (tester) async {
    await _start(tester, width: 320);
    await _tapTab(tester, '더보기');
    await _scrollMore(tester);
    final scrollable = find.descendant(
      of: find.byType(MoreScreen),
      matching: find.byType(Scrollable),
    ).first;
    expect(tester.state<ScrollableState>(scrollable).position.pixels, greaterThan(0));
    await _tapTab(tester, '더보기');
    expect(_selected(tester), 3);
    expect(tester.state<ScrollableState>(scrollable).position.pixels, closeTo(0, 0.5));
  });

  testWidgets('re-tapping the active tab closes its sub-screen', (tester) async {
    await _start(tester);
    await tester.longPress(_tab('더보기'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
      of: find.byKey(const ValueKey('tab-quick-menu-panel')),
      matching: find.text('설정'),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);
    await _tapTab(tester, '더보기');
    expect(find.byType(SettingsScreen), findsNothing);
    expect(_selected(tester), 3);
  });

  testWidgets('back closes the quick menu and keeps the current tab', (tester) async {
    await _start(tester);
    await _tapTab(tester, '보관함');
    await tester.tap(find.byKey(const ValueKey('tab-quick-menu-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tab-quick-menu-panel')), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tab-quick-menu-panel')), findsNothing);
    expect(_selected(tester), 2);
  });

  testWidgets('back on home closes the quick menu without leaving the app', (tester) async {
    await _start(tester);
    await tester.tap(find.byKey(const ValueKey('tab-quick-menu-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tab-quick-menu-panel')), findsOneWidget);
    final handled = await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(handled, isTrue);
    expect(find.byKey(const ValueKey('tab-quick-menu-panel')), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('back closes the side menu', (tester) async {
    await _start(tester);
    await tester.tap(find.byTooltip('메뉴 열기'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('push-drawer-menu')), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('push-drawer-menu')), findsNothing);
    expect(_selected(tester), 0);
  });

  testWidgets('320dp at 1.35x text shows all tabs and menus without overflow', (tester) async {
    await _start(tester, width: 320, scale: 1.35);
    expect(MediaQuery.textScalerOf(tester.element(find.byType(FloatingTabBar))).scale(10),
        closeTo(13.5, 0.01));
    _expectTabsVisible(tester);
    await _tapTab(tester, '보관함');
    _expectTabsVisible(tester);
    await tester.tap(find.byKey(const ValueKey('tab-quick-menu-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tab-quick-menu-panel')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('320dp easy mode shows all tabs and side menu at 1.5x', (tester) async {
    await _start(tester, width: 320, scale: 1.35, easy: true);
    expect(MediaQuery.textScalerOf(tester.element(find.byType(FloatingTabBar))).scale(10),
        closeTo(15, 0.01));
    _expectTabsVisible(tester);
    await _tapTab(tester, '더보기');
    _expectTabsVisible(tester);
    await _tapTab(tester, '홈');
    await tester.tap(find.byTooltip('메뉴 열기'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('push-drawer-menu')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('scrolling down shrinks the tab bar without changing the body', (tester) async {
    await _start(tester, width: 320);
    await _tapTab(tester, '더보기');
    final before = _pill(tester);
    final body = tester.getSize(find.byType(MoreScreen));
    await _scrollMore(tester);
    final after = _pill(tester);
    expect(after.height, lessThan(before.height));
    expect(after.width, lessThan(before.width));
    expect(tester.getSize(find.byType(MoreScreen)), body);
    _expectTabsVisible(tester);
    await tester.drag(find.byType(MoreScreen), const Offset(0, 60));
    await tester.pumpAndSettle();
    expect(_pill(tester).height, closeTo(before.height, 0.5));
  });

  for (final scale in [1.3, 1.35]) {
    testWidgets('tab bar does not shrink at $scale x text', (tester) async {
      await _start(tester, width: 320, scale: scale);
      await _tapTab(tester, '더보기');
      final before = _pill(tester);
      await _scrollMore(tester);
      final c = tester.widget<FloatingTabBar>(find.byType(FloatingTabBar)).compactController;
      expect(c.compact, isTrue);
      expect(_pill(tester), before);
    });
  }

  testWidgets('tab bar does not shrink in easy mode', (tester) async {
    await _start(tester, width: 320, easy: true);
    await _tapTab(tester, '더보기');
    final before = _pill(tester);
    await _scrollMore(tester);
    final c = tester.widget<FloatingTabBar>(find.byType(FloatingTabBar)).compactController;
    expect(c.compact, isTrue);
    expect(_pill(tester), before);
  });

  testWidgets('tab bar does not shrink with a screen reader', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(accessibleNavigation: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _start(tester, width: 320);
    await _tapTab(tester, '더보기');
    final before = _pill(tester);
    await _scrollMore(tester);
    expect(_pill(tester), before);
  });

  for (final short in [false, true]) {
    testWidgets(short ? 'bouncing short list keeps pull-to-refresh' : 'bouncing long list keeps pull-to-refresh',
        (tester) async {
      var refreshes = 0;
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(MaterialApp(
        scrollBehavior: const LogosScrollBehavior(),
        home: Scaffold(
          body: RefreshIndicator(
            onRefresh: () async => refreshes++,
            child: ListView(
              controller: controller,
              children: [
                for (var i = 0; i < (short ? 2 : 30); i++)
                  SizedBox(height: 60, child: Text('항목 $i')),
              ],
            ),
          ),
        ),
      ));
      await tester.fling(find.text('항목 0'), const Offset(0, 350), 1000);
      await tester.pumpAndSettle();
      expect(refreshes, 1);
      expect(controller.offset, closeTo(0, 0.5));
      expect(controller.position.physics, isA<BouncingScrollPhysics>());
    });
  }

  testWidgets('bouncing scroll still reports the end of a list for infinite loading',
      (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    var loads = 0;
    controller.addListener(() {
      final pos = controller.position;
      if (loads == 0 && pos.pixels >= pos.maxScrollExtent - 300) loads++;
    });
    await tester.pumpWidget(MaterialApp(
      scrollBehavior: const LogosScrollBehavior(),
      home: Scaffold(
        body: ListView(
          controller: controller,
          children: [
            for (var i = 0; i < 30; i++)
              SizedBox(height: 60, child: Text('항목 $i')),
          ],
        ),
      ),
    ));
    await tester.fling(find.byType(ListView), const Offset(0, -3000), 4000);
    await tester.pumpAndSettle();
    expect(loads, 1);
    expect(controller.offset, closeTo(controller.position.maxScrollExtent, 0.5));
  });
}
