import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/screens/home_screen.dart';
import 'package:logosbox_app/screens/library_screen.dart';
import 'package:logosbox_app/screens/live_screen.dart';
import 'package:logosbox_app/screens/more_screen.dart';
import 'package:logosbox_app/screens/settings_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:logosbox_app/theme/logos_tokens.dart';
import 'package:logosbox_app/widgets/logos_buttons.dart';
import 'package:logosbox_app/widgets/sanctuary_widgets.dart';
import 'package:logosbox_app/widgets/timestamp_sync_211.dart';
import 'package:logosbox_app/widgets/whats_new_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<AppState> _makeState() async {
  SharedPreferences.setMockInitialValues({
    'logoson.phone_options_imported_v1': true,
  });
  final store = await LocalStore.open();
  final client = MockClient((_) async => http.Response('{}', 404));
  return AppState(
    store: store,
    api: ChurchApi(client: client),
    guideApi: ChurchGuideApi(client: client),
    playback: PlaybackController(store: store, enableVideoPlugin: false),
  );
}

Widget _wrap(
  AppState state,
  Widget child, {
  double textScale = 1.0,
  Brightness brightness = Brightness.light,
}) {
  return AppStateScope(
    state: state,
    child: MaterialApp(
      theme: LogosTheme.build(brightness),
      builder: (context, w) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
        ),
        child: w!,
      ),
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final name in [
      'com.church.logosbox/native_engine',
      'logoson/live-engine',
      'logoson/deep-link',
      'logoson/updater',
    ]) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (call) async {
        if (call.method == 'getCapabilities') {
          return {'platform': 'android', 'sdkInt': 34};
        }
        if (call.method == 'listRecordings') return <Object?>[];
        if (call.method == 'playbackSettings') return <String, Object?>{};
        if (call.method == 'getLauncherIcon') return 'record';
        return null;
      });
    }
  });

  group('5.26.215 version & button tokens', () {
    test('version is 5.26.215 (11072) and button tokens match spec', () {
      expect(kCurrentReleaseVersion, '5.26.226');
      expect(kWhatsNewNotes['5.26.215'], isNotEmpty);
      expect(File('pubspec.yaml').readAsStringSync(), contains('version: 5.26.226+11083'));
      final props = File('../church-tv-mod/logosbox_version.properties').readAsStringSync();
      expect(props, contains('versionCode=11083'));
      expect(props, contains('versionName=5.26.226'));
      expect(LogosButton.radius, 14);
      expect(LogosButton.height, 48);
      expect(LogosButton.compactHeight, 44);
    });

    testWidgets('3-tier button widgets render cleanly', (tester) async {
      final state = await _makeState();
      addTearDown(state.dispose);
      await tester.pumpWidget(_wrap(
        state,
        Column(
          children: [
            LogosPrimaryButton(label: '생방송 보기', icon: Icons.play_arrow_rounded, onPressed: () {}),
            LogosSecondaryButton(label: '듣기 모드', icon: Icons.headphones_rounded, onPressed: () {}),
            LogosGhostButton(label: '전체 보기', onPressed: () {}),
            LogosIconButton(icon: Icons.more_vert_rounded, tooltip: '더보기', onPressed: () {}),
          ],
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('생방송 보기'), findsOneWidget);
      expect(find.text('듣기 모드'), findsOneWidget);
      expect(find.text('전체 보기'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('5.26.215 P0 core screen declutter', () {
    testWidgets('Home 3-col shortcuts use vertical layout at 1.0x and switch to 2+1 at 1.3x+', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(tester.view.reset);

      final state = await _makeState();
      addTearDown(state.dispose);
      await tester.pumpWidget(_wrap(state, const HomeScreen(), textScale: 1.0));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('home-featured-3col')), findsOneWidget);
      expect(find.text('설교 다시보기'), findsOneWidget);
      expect(find.text('성경대학'), findsOneWidget);
      expect(find.text('찬양'), findsOneWidget);
      expect(find.text('주일·삼일·금요 설교'), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(_wrap(state, const HomeScreen(), textScale: 1.35));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('home-featured-2plus1')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('VideoPosterCard stacks title above 3 action icons', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(360, 640);
      addTearDown(tester.view.reset);

      final state = await _makeState();
      addTearDown(state.dispose);
      await tester.pumpWidget(_wrap(
        state,
        Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: VideoPosterCard(
              video: const VideoItem(
                title: '주일 3부 예배 · 로마서 강해 시리즈 세 번째 이야기',
                date: '2026-12-27',
                url: 'https://example.org/v.mp4',
                category: '주일예배',
              ),
              onPlay: () {},
              onListen: () {},
              onAddToPlaylist: () {},
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('video-card-stacked-overlay')), findsOneWidget);
      expect(find.byKey(const ValueKey('card-slim-actions')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Library top actions are reduced to 예약 관리 + ⋮ menu with all tools inside', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(tester.view.reset);

      final state = await _makeState();
      await state.initCapabilities();
      addTearDown(state.dispose);
      await tester.pumpWidget(_wrap(state, const LibraryScreen()));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('library-top-actions')), findsOneWidget);
      expect(find.byKey(const ValueKey('library-schedule-button')), findsOneWidget);
      expect(find.byKey(const ValueKey('library-more-menu')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('library-more-menu')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('library-timestamp-notes')), findsOneWidget);
      expect(find.byKey(const ValueKey('library-bible-66')), findsOneWidget);
      expect(find.byKey(const ValueKey('library-saved-refresh')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Live screen puts status card at top and collapses device status', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(tester.view.reset);

      final state = await _makeState();
      await state.initCapabilities();
      addTearDown(state.dispose);
      await tester.pumpWidget(_wrap(state, const LiveScreen()));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('live-status-card')), findsOneWidget);
      expect(find.byKey(const ValueKey('live-add-calendar')), findsOneWidget);
      expect(find.byKey(const ValueKey('live-watch-status-card')), findsNothing);
      expect(find.byKey(const ValueKey('live-device-status-toggle')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('More screen is compressed into 4 blocks with all sub-sheets accessible', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(tester.view.reset);

      final state = await _makeState();
      addTearDown(state.dispose);
      await tester.pumpWidget(_wrap(state, const MoreScreen()));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('more-block-church')), findsOneWidget);
      expect(find.byKey(const ValueKey('more-block-review')), findsOneWidget);
      expect(find.byKey(const ValueKey('more-block-video')), findsOneWidget);
      expect(find.byKey(const ValueKey('more-block-settings')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('5.26.215 P1 collapsible panels', () {
    testWidgets('TimestampSyncPanel211 collapses >3 cues to 3 lines and toggles open', (tester) async {
      const video = VideoItem(title: '설교', date: '2026-12-27', url: 'https://example.org/s.mp4');
      await tester.pumpWidget(MaterialApp(
        theme: LogosTheme.build(Brightness.light),
        home: Scaffold(
          body: SingleChildScrollView(
            child: TimestampSyncPanel211(
              video: video,
              positionMs: 0,
              onSeek: (_) async {},
              cuesLoader: (_) async => const [
                SyncedCue(startMs: 0, text: '1번 대지', source: 'memo'),
                SyncedCue(startMs: 60000, text: '2번 대지', source: 'memo'),
                SyncedCue(startMs: 120000, text: '3번 대지', source: 'memo'),
                SyncedCue(startMs: 180000, text: '4번 대지', source: 'memo'),
                SyncedCue(startMs: 240000, text: '5번 대지', source: 'memo'),
              ],
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('전체 보기 (5)'), findsOneWidget);
      expect(find.byKey(const ValueKey('timestamp-sync-cue-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('timestamp-sync-cue-2')), findsOneWidget);
      expect(find.byKey(const ValueKey('timestamp-sync-cue-4')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('timestamp-sync-toggle')));
      await tester.pumpAndSettle();
      expect(find.text('접기'), findsOneWidget);
      expect(find.byKey(const ValueKey('timestamp-sync-cue-4')), findsOneWidget);
    });

    testWidgets('SettingsScreen no longer shows 고급 · 데이터 관리', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 900);
      addTearDown(tester.view.reset);

      final state = await _makeState();
      addTearDown(state.dispose);
      await tester.pumpWidget(_wrap(state, const SettingsScreen()));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('settings-advanced-toggle')), findsNothing);
      expect(find.text('고급 · 데이터 관리'), findsNothing);
      final version = find.byKey(const ValueKey('settings-version-row'));
      await tester.scrollUntilVisible(version, 200, scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(version);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('settings-catalog-cache')), findsNothing);
      expect(find.text('오류 로그 보내기'), findsNothing);
      await tester.tap(version);
      await tester.pumpAndSettle();
      expect(find.text('앱 사용법 다시 보기'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('5.26.215 responsive & text scale matrix (0 RenderFlex overflow)', () {
    for (final width in [320.0, 360.0, 720.0]) {
      for (final scale in [1.0, 1.3, 1.5]) {
        testWidgets('Home/Live/Library/More/Settings render with 0 overflow at ${width.toInt()}dp × ${scale}x', (tester) async {
          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = Size(width, 840);
          addTearDown(tester.view.reset);

          final state = await _makeState();
          addTearDown(state.dispose);

          for (final screen in const <Widget>[
            HomeScreen(),
            LiveScreen(),
            LibraryScreen(),
            MoreScreen(),
            SettingsScreen(),
          ]) {
            await tester.pumpWidget(_wrap(state, screen, textScale: scale));
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason: '${screen.runtimeType} overflowed at ${width.toInt()}dp × ${scale}x',
            );
          }
        });
      }
    }
  });
}
