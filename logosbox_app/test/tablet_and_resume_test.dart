import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/app.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/screens/home_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void _mockChannels() {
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('MainShell uses extended NavigationRail on large tablet (1280x800)', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.reset);
    _mockChannels();
    SharedPreferences.setMockInitialValues({
      'logoson.phone_options_imported_v1': true,
      'logoson.whats_new_seen_version': '5.26.217',
      'logoson.app_guide_seen': true,
    });
    final store = await LocalStore.open();
    final client = MockClient((_) async => http.Response('{}', 404));
    final state = AppState(
      store: store,
      api: ChurchApi(client: client),
      guideApi: ChurchGuideApi(client: client),
      playback: PlaybackController(store: store, enableVideoPlugin: false),
    );
    addTearDown(state.dispose);
    addTearDown(client.close);

    await tester.pumpWidget(LogosBoxApp(appState: state));
    await tester.pumpAndSettle();

    final railFinder = find.byKey(const ValueKey('main-navigation-rail'));
    expect(railFinder, findsOneWidget);
    final rail = tester.widget<NavigationRail>(railFinder);
    expect(rail.extended, isTrue);
    expect(rail.labelType, NavigationRailLabelType.none);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('MainShell uses compact NavigationRail on mid tablet (768x1024)', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(768, 1024);
    addTearDown(tester.view.reset);
    _mockChannels();
    SharedPreferences.setMockInitialValues({
      'logoson.phone_options_imported_v1': true,
      'logoson.whats_new_seen_version': '5.26.217',
      'logoson.app_guide_seen': true,
    });
    final store = await LocalStore.open();
    final client = MockClient((_) async => http.Response('{}', 404));
    final state = AppState(
      store: store,
      api: ChurchApi(client: client),
      guideApi: ChurchGuideApi(client: client),
      playback: PlaybackController(store: store, enableVideoPlugin: false),
    );
    addTearDown(state.dispose);
    addTearDown(client.close);

    await tester.pumpWidget(LogosBoxApp(appState: state));
    await tester.pumpAndSettle();

    final rail = tester.widget<NavigationRail>(find.byKey(const ValueKey('main-navigation-rail')));
    expect(rail.extended, isFalse);
    expect(rail.labelType, NavigationRailLabelType.all);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('HomeScreen shows resume shortcut card for in-progress sermon and completed state',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 915);
    addTearDown(tester.view.reset);
    _mockChannels();
    SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true});
    final store = await LocalStore.open();
    await store.saveResumeMap({
      'sermon-1': const ResumeRecord(
        key: 'sermon-1',
        title: '은혜로 사는 삶 주일설교',
        url: 'https://example.com/1',
        date: '2026-12-27',
        thumbnail: '',
        positionMs: 600000,
        durationMs: 3600000,
        updatedAtMs: 1000,
      ),
    });
    final client = MockClient((_) async => http.Response('{}', 404));
    final state = AppState(
      store: store,
      api: ChurchApi(client: client),
      guideApi: ChurchGuideApi(client: client),
      playback: PlaybackController(store: store, enableVideoPlugin: false),
    );
    addTearDown(state.dispose);
    addTearDown(client.close);

    await tester.pumpWidget(AppStateScope(
      state: state,
      child: MaterialApp(
        theme: LogosTheme.build(Brightness.light),
        home: const Scaffold(body: HomeScreen()),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('home-resume-shortcut-card')), findsOneWidget);
    expect(find.text('최근 이어보기'), findsOneWidget);
    expect(find.text('이어서 보기'), findsOneWidget);
    expect(find.text('처음부터'), findsOneWidget);
    expect(find.text('10:00 / 1:00:00'), findsOneWidget);
    expect(tester.getSize(find.byKey(const ValueKey('home-resume-continue'))).height, greaterThanOrEqualTo(48));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('HomeScreen shows audio labels for completed audioOnly resume record',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 720);
    addTearDown(tester.view.reset);
    _mockChannels();
    SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true});
    final store = await LocalStore.open();
    await store.saveResumeMap({
      'sermon-2': const ResumeRecord(
        key: 'sermon-2',
        title: '금요철야 말씀 음성 듣기',
        url: 'https://example.com/2',
        date: '2026-12-25',
        thumbnail: '',
        positionMs: 3500000,
        durationMs: 3600000,
        updatedAtMs: 2000,
        audioOnly: true,
      ),
    });
    final client = MockClient((_) async => http.Response('{}', 404));
    final state = AppState(
      store: store,
      api: ChurchApi(client: client),
      guideApi: ChurchGuideApi(client: client),
      playback: PlaybackController(store: store, enableVideoPlugin: false),
    );
    addTearDown(state.dispose);
    addTearDown(client.close);

    await tester.pumpWidget(AppStateScope(
      state: state,
      child: MaterialApp(
        theme: LogosTheme.build(Brightness.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2.0)),
          child: child!,
        ),
        home: const Scaffold(body: HomeScreen()),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('최근 완청한 설교'), findsOneWidget);
    expect(find.text('다시 듣기'), findsOneWidget);
    expect(find.text('처음부터'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('AndroidManifest unlocks orientation for widget duration and recording schedule', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest.contains('android:screenOrientation="portrait"'), isFalse);
  });
}
