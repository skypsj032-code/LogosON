import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/screens/app_update_screen.dart';
import 'package:logosbox_app/screens/settings_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/app_updater.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:logosbox_app/widgets/sanctuary_widgets.dart';
import 'package:logosbox_app/widgets/startup_update_dialog.dart';
import 'package:logosbox_app/widgets/whats_new_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _nativeChannel = MethodChannel('com.church.logosbox/native_engine');
const _driveChannel = MethodChannel('logoson/drive_backup_214');

class _FakeUpdaterNative extends UpdaterNative {
  const _FakeUpdaterNative({
    this.dist = 'direct',
    this.versionCode = 11081,
    this.versionName = '5.26.224',
    this.packageName = kDirectPackage,
  });

  final String dist;
  final int versionCode;
  final String versionName;
  final String packageName;

  @override
  Future<String> distribution() async => dist;

  @override
  Future<Map<String, dynamic>> buildInfo() async => {
        'versionCode': versionCode,
        'versionName': versionName,
        'packageName': packageName,
        'distribution': dist,
      };
}

String _sampleManifestJson({
  String versionName = '5.26.226',
  int versionCode = 11083,
  String downloadUrl = 'https://github.com/skypsj032-code/LogosON/releases/download/v5.26.226/LogosON-5.26.226.apk',
  List<String> notes = const ['시작 시 1순위 업데이트 안내가 추가됐어요.'],
  List<Map<String, Object>>? changelog,
}) {
  return jsonEncode({
    'versionName': versionName,
    'versionCode': versionCode,
    'driveFileId': '',
    'downloadUrl': downloadUrl,
    'sha256': 'a' * 64,
    'notes': notes,
    'changelog': changelog ??
        [
          {
            'version': '5.26.226',
            'changes': ['시작 시 1순위 업데이트 안내가 추가됐어요.', '설정에서 자동 확인을 끌 수 있어요.'],
          },
          {
            'version': '5.26.225',
            'changes': ['전체화면 상단 상태바 동작을 개선했어요.'],
          },
          {
            'version': '5.26.224',
            'changes': ['앱 안정성을 개선했어요.'],
          },
          {
            'version': '5.26.223',
            'changes': ['교회주보 본문 줄바꿈을 보존했어요.'],
          },
        ],
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    resetStartupUpdateCheckForTest();
    await UpdateCheckSettings.reset();
  });

  group('5.26.226 fetchLatestManifest & UpdateManifest helpers', () {
    test('adopts newer fallback when primary returns stale 200 OK', () async {
      final calls = <String>[];
      final updater = AppUpdater(
        client: MockClient((req) async {
          calls.add(req.url.toString());
          if (req.url.toString() == kUpdateManifestUrl) {
            return http.Response.bytes(
              utf8.encode(_sampleManifestJson(versionName: '5.26.219', versionCode: 11076)),
              200,
              headers: const {'content-type': 'application/json; charset=utf-8'},
            );
          }
          return http.Response.bytes(
            utf8.encode(_sampleManifestJson(versionName: '5.26.226', versionCode: 11083)),
            200,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );

      final manifest = await updater.fetchLatestManifest();
      expect(manifest, isNotNull);
      expect(manifest!.versionCode, 11083);
      expect(manifest.versionName, '5.26.226');
      expect(calls, containsAll([kUpdateManifestUrl, kUpdateManifestFallbackUrl]));
    });

    test('prefers primary on versionCode tie', () async {
      final updater = AppUpdater(
        client: MockClient((req) async {
          final isPrimary = req.url.toString() == kUpdateManifestUrl;
          return http.Response.bytes(
            utf8.encode(_sampleManifestJson(
              versionName: '5.26.226',
              versionCode: 11083,
              downloadUrl: isPrimary
                  ? 'https://primary.example/app.apk'
                  : 'https://fallback.example/app.apk',
            )),
            200,
          );
        }),
      );

      final manifest = await updater.fetchLatestManifest();
      expect(manifest, isNotNull);
      expect(manifest!.downloadUrl, 'https://primary.example/app.apk');
    });

    test('handles single-side failure/timeout and both-sides failure cleanly', () async {
      final primaryFails = AppUpdater(
        client: MockClient((req) async {
          if (req.url.toString() == kUpdateManifestUrl) {
            throw const SocketException('offline');
          }
          return http.Response.bytes(
            utf8.encode(_sampleManifestJson(versionName: '5.26.226', versionCode: 11083)),
            200,
          );
        }),
      );
      expect((await primaryFails.fetchLatestManifest())?.versionCode, 11083);

      final fallbackTimesOut = AppUpdater(
        client: MockClient((req) async {
          if (req.url.toString() == kUpdateManifestFallbackUrl) {
            await Future<void>.delayed(const Duration(milliseconds: 200));
          }
          return http.Response.bytes(
            utf8.encode(_sampleManifestJson(versionName: '5.26.225', versionCode: 11082)),
            200,
          );
        }),
      );
      expect(
        (await fallbackTimesOut.fetchLatestManifest(timeout: const Duration(milliseconds: 50)))
            ?.versionCode,
        11082,
      );

      final bothFail = AppUpdater(
        client: MockClient((_) async => http.Response('', 503)),
      );
      expect(await bothFail.fetchLatestManifest(), isNull);
    });

    test('compareVersionNames, changesSince, olderChanges, and versionsBehind', () {
      expect(compareVersionNames('5.26.226', '5.26.225'), greaterThan(0));
      expect(compareVersionNames('v5.26.226', '5.26.226'), 0);
      expect(compareVersionNames('5.26.99', '5.26.208'), lessThan(0));

      final manifest = UpdateManifest.parse(_sampleManifestJson())!;
      final since224 = manifest.changesSince('5.26.224');
      expect(since224.map((e) => e.version).toList(), ['5.26.226', '5.26.225']);

      final older224 = manifest.olderChanges('5.26.224');
      expect(older224.map((e) => e.version).toList(), ['5.26.224', '5.26.223']);

      expect(
        manifest.versionsBehind(currentVersionCode: 11081, currentVersionName: '5.26.224'),
        2,
      );
      expect(
        manifest.versionsBehind(currentVersionCode: 11083, currentVersionName: '5.26.226'),
        0,
      );
      expect(
        manifest.versionsBehind(currentVersionCode: 11084, currentVersionName: '5.26.227'),
        0,
      );
      expect(manifest.changesSince('5.26.226'), isEmpty);

      // Notes fallback when changelog is empty
      final notesOnly = UpdateManifest.parse(_sampleManifestJson(
        versionName: '5.26.226',
        versionCode: 11083,
        notes: const ['긴급 안정화 업데이트'],
        changelog: const [],
      ))!;
      final fallbackSince = notesOnly.changesSince('5.26.223');
      expect(fallbackSince.length, 1);
      expect(fallbackSince.first.version, '5.26.226');
      expect(fallbackSince.first.changes, ['긴급 안정화 업데이트']);
      expect(
        notesOnly.versionsBehind(currentVersionCode: 11080, currentVersionName: '5.26.223'),
        3,
      );
    });
  });

  group('5.26.226 startup 1st-priority update dialog', () {
    Future<void> pumpPromptHost(
      WidgetTester tester, {
      required Future<bool> Function(BuildContext context) onTrigger,
      Brightness brightness = Brightness.light,
      double textScale = 1.0,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: LogosTheme.build(brightness),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
            ),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  key: const ValueKey('trigger-startup-check'),
                  onPressed: () => unawaited(onTrigger(context)),
                  child: const Text('check'),
                ),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('shows for newer Direct APK and navigates to AppUpdateScreen on 지금 업데이트',
        (tester) async {
      var fetchCount = 0;
      final updater = AppUpdater(
        client: MockClient((req) async {
          fetchCount++;
          return http.Response.bytes(
            utf8.encode(_sampleManifestJson()),
            200,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          );
        }),
        native: const _FakeUpdaterNative(versionCode: 11081, versionName: '5.26.224'),
      );

      bool? result;
      await pumpPromptHost(
        tester,
        onTrigger: (ctx) async {
          result = await maybeShowStartupUpdatePrompt(ctx, updater: updater, forceInTest: true);
          return result ?? false;
        },
      );

      await tester.tap(find.byKey(const ValueKey('trigger-startup-check')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('startup-update-dialog')), findsOneWidget);
      expect(find.text('새 업데이트가 있어요'), findsOneWidget);
      expect(find.text('2개 버전 업데이트 있음'), findsOneWidget);
      expect(find.text('현재 5.26.224 → 최신 5.26.226'), findsOneWidget);
      expect(find.text('업데이트 이후 달라지는 점'), findsOneWidget);
      expect(find.byKey(const ValueKey('startup-update-version-5.26.226')), findsOneWidget);
      expect(find.byKey(const ValueKey('startup-update-version-5.26.225')), findsOneWidget);
      expect(find.byKey(const ValueKey('startup-update-version-5.26.224')), findsNothing);

      final countBeforePush = fetchCount;
      await tester.tap(find.byKey(const ValueKey('startup-update-now')));
      await tester.pumpAndSettle();

      expect(result, isTrue);
      expect(find.byType(AppUpdateScreen), findsOneWidget);
      // initialManifest passed through -> no redundant manifest fetch on open.
      expect(fetchCount, countBeforePush);
    });

    testWidgets('skips on Play Store, disabled preference, up-to-date, offline, and second call in session',
        (tester) async {
      // 1) Play Store distribution
      var networkCalls = 0;
      final playStoreUpdater = AppUpdater(
        client: MockClient((_) async {
          networkCalls++;
          return http.Response.bytes(utf8.encode(_sampleManifestJson()), 200);
        }),
        native: const _FakeUpdaterNative(dist: 'playstore'),
      );
      bool? r1;
      await pumpPromptHost(
        tester,
        onTrigger: (ctx) async {
          r1 = await maybeShowStartupUpdatePrompt(ctx, updater: playStoreUpdater, forceInTest: true);
          return r1 ?? false;
        },
      );
      await tester.tap(find.byKey(const ValueKey('trigger-startup-check')));
      await tester.pumpAndSettle();
      expect(r1, isFalse);
      expect(networkCalls, 0);
      expect(find.byKey(const ValueKey('startup-update-dialog')), findsNothing);

      // 2) Play Store packageName guard
      resetStartupUpdateCheckForTest();
      final playPkgUpdater = AppUpdater(
        client: MockClient((_) async {
          networkCalls++;
          return http.Response.bytes(utf8.encode(_sampleManifestJson()), 200);
        }),
        native: const _FakeUpdaterNative(dist: 'direct', packageName: kPlayStorePackage),
      );
      await pumpPromptHost(
        tester,
        onTrigger: (ctx) async {
          r1 = await maybeShowStartupUpdatePrompt(ctx, updater: playPkgUpdater, forceInTest: true);
          return r1 ?? false;
        },
      );
      await tester.tap(find.byKey(const ValueKey('trigger-startup-check')));
      await tester.pumpAndSettle();
      expect(r1, isFalse);
      expect(networkCalls, 0);

      // 3) Auto-check OFF
      resetStartupUpdateCheckForTest();
      await UpdateCheckSettings.setAutoCheckOnStart(false);
      final directUpdater = AppUpdater(
        client: MockClient((_) async {
          networkCalls++;
          return http.Response.bytes(utf8.encode(_sampleManifestJson()), 200);
        }),
        native: const _FakeUpdaterNative(versionCode: 11081, versionName: '5.26.224'),
      );
      await pumpPromptHost(
        tester,
        onTrigger: (ctx) async {
          r1 = await maybeShowStartupUpdatePrompt(ctx, updater: directUpdater, forceInTest: true);
          return r1 ?? false;
        },
      );
      await tester.tap(find.byKey(const ValueKey('trigger-startup-check')));
      await tester.pumpAndSettle();
      expect(r1, isFalse);
      expect(networkCalls, 0);

      // 4) Up-to-date
      resetStartupUpdateCheckForTest();
      await UpdateCheckSettings.setAutoCheckOnStart(true);
      final upToDateUpdater = AppUpdater(
        client: MockClient((_) async => http.Response.bytes(utf8.encode(_sampleManifestJson()), 200)),
        native: const _FakeUpdaterNative(versionCode: 11083, versionName: '5.26.226'),
      );
      await pumpPromptHost(
        tester,
        onTrigger: (ctx) async {
          r1 = await maybeShowStartupUpdatePrompt(ctx, updater: upToDateUpdater, forceInTest: true);
          return r1 ?? false;
        },
      );
      await tester.tap(find.byKey(const ValueKey('trigger-startup-check')));
      await tester.pumpAndSettle();
      expect(r1, isFalse);
      expect(find.byKey(const ValueKey('startup-update-dialog')), findsNothing);

      // 5) Offline -> silent false without snackbar/error
      resetStartupUpdateCheckForTest();
      final offlineUpdater = AppUpdater(
        client: MockClient((_) async => throw const SocketException('offline')),
        native: const _FakeUpdaterNative(versionCode: 11081, versionName: '5.26.224'),
      );
      await pumpPromptHost(
        tester,
        onTrigger: (ctx) async {
          r1 = await maybeShowStartupUpdatePrompt(ctx, updater: offlineUpdater, forceInTest: true);
          return r1 ?? false;
        },
      );
      await tester.tap(find.byKey(const ValueKey('trigger-startup-check')));
      await tester.pumpAndSettle();
      expect(r1, isFalse);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.byKey(const ValueKey('startup-update-dialog')), findsNothing);

      // 6) Session once-per-process dedupe
      resetStartupUpdateCheckForTest();
      var promptCalls = 0;
      final sessionUpdater = AppUpdater(
        client: MockClient((_) async {
          promptCalls++;
          return http.Response.bytes(utf8.encode(_sampleManifestJson()), 200);
        }),
        native: const _FakeUpdaterNative(versionCode: 11081, versionName: '5.26.224'),
      );
      await pumpPromptHost(
        tester,
        onTrigger: (ctx) => maybeShowStartupUpdatePrompt(ctx, updater: sessionUpdater, forceInTest: true),
      );
      await tester.tap(find.byKey(const ValueKey('trigger-startup-check')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('startup-update-dialog')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('startup-update-later')));
      await tester.pumpAndSettle();
      final callsAfterFirst = promptCalls;

      await tester.tap(find.byKey(const ValueKey('trigger-startup-check')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('startup-update-dialog')), findsNothing);
      expect(promptCalls, callsAfterFirst);
    });

    testWidgets('disable button turns off auto-check and SnackBar undo restores it', (tester) async {
      final updater = AppUpdater(
        client: MockClient((_) async => http.Response.bytes(utf8.encode(_sampleManifestJson()), 200)),
        native: const _FakeUpdaterNative(versionCode: 11081, versionName: '5.26.224'),
      );
      bool? result;
      await pumpPromptHost(
        tester,
        onTrigger: (ctx) async {
          result = await maybeShowStartupUpdatePrompt(ctx, updater: updater, forceInTest: true);
          return result ?? false;
        },
      );
      await tester.tap(find.byKey(const ValueKey('trigger-startup-check')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('startup-update-disable')));
      await tester.pumpAndSettle();

      expect(result, isFalse);
      expect(UpdateCheckSettings.autoCheckOnStart.value, isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(kAutoUpdateCheckPrefKey), isFalse);
      expect(find.text('시작할 때 자동 확인을 껐어요. 설정에서 다시 켤 수 있어요.'), findsOneWidget);

      await tester.tap(find.text('되돌리기'));
      await tester.pumpAndSettle();
      expect(UpdateCheckSettings.autoCheckOnStart.value, isTrue);
      expect(prefs.getBool(kAutoUpdateCheckPrefKey), isTrue);
    });

    for (final brightness in Brightness.values) {
      testWidgets('320dp 2.0x textScale renders startup dialog with 0 overflow (${brightness.name})',
          (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(320, 640);
        addTearDown(tester.view.reset);

        final updater = AppUpdater(
          client: MockClient((_) async => http.Response.bytes(utf8.encode(_sampleManifestJson()), 200)),
          native: const _FakeUpdaterNative(versionCode: 11081, versionName: '5.26.224'),
        );
        await pumpPromptHost(
          tester,
          brightness: brightness,
          textScale: 2.0,
          onTrigger: (ctx) => maybeShowStartupUpdatePrompt(ctx, updater: updater, forceInTest: true),
        );
        await tester.tap(find.byKey(const ValueKey('trigger-startup-check')));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('startup-update-dialog')), findsOneWidget);
        for (final key in const [
          ValueKey('startup-update-now'),
          ValueKey('startup-update-later'),
          ValueKey('startup-update-disable'),
        ]) {
          final size = tester.getSize(find.byKey(key));
          expect(size.width, greaterThanOrEqualTo(48));
          expect(size.height, greaterThanOrEqualTo(48));
        }
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('5.26.226 AppUpdateScreen consistency', () {
    testWidgets('shows status badge, cumulative changes, collapsible older history, and auto-check OFF notice',
        (tester) async {
      await UpdateCheckSettings.setAutoCheckOnStart(false);
      final updater = AppUpdater(
        client: MockClient((_) async => http.Response.bytes(
              utf8.encode(_sampleManifestJson()),
              200,
              headers: const {'content-type': 'application/json; charset=utf-8'},
            )),
        native: const _FakeUpdaterNative(versionCode: 11081, versionName: '5.26.224'),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: LogosTheme.build(Brightness.light),
          home: AppUpdateScreen(updater: updater),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('update-status-badge')), findsOneWidget);
      expect(find.byType(SanctuaryStatusBadge), findsOneWidget);
      expect(find.text('2개 버전 업데이트 있음'), findsOneWidget);
      expect(find.byKey(const ValueKey('update-version-compare')), findsOneWidget);
      expect(find.text('현재 버전 5.26.224 → 새 버전 5.26.226'), findsOneWidget);
      expect(find.text('업데이트하면 달라지는 점'), findsOneWidget);
      expect(find.byKey(const ValueKey('update-since-version-5.26.226')), findsOneWidget);
      expect(find.byKey(const ValueKey('update-since-version-5.26.225')), findsOneWidget);
      // Notes should not be duplicated when changelog already contains 5.26.226 changes.
      expect(find.text('· 시작 시 1순위 업데이트 안내가 추가됐어요.'), findsOneWidget);

      // Older entries start collapsed.
      expect(find.byKey(const ValueKey('update-older-version-5.26.224')), findsNothing);
      final olderToggle = find.byKey(const ValueKey('update-older-toggle'));
      expect(olderToggle, findsOneWidget);
      expect(find.text('이전 버전 기록 보기 (2개)'), findsOneWidget);
      expect(tester.getSize(olderToggle).height, greaterThanOrEqualTo(48));

      await tester.tap(olderToggle);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('update-older-version-5.26.224')), findsOneWidget);
      expect(find.byKey(const ValueKey('update-older-version-5.26.223')), findsOneWidget);

      final offNotice = find.byKey(const ValueKey('update-auto-check-off-notice'));
      await tester.scrollUntilVisible(
        offNotice,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(offNotice, findsOneWidget);
      expect(find.text('시작할 때 자동 확인이 꺼져 있어요 · 설정에서 다시 켤 수 있어요'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('5.26.226 SettingsScreen auto-update toggle & reset', () {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    Future<AppState> createSettingsState({
      required String distribution,
      required String packageName,
    }) async {
      SharedPreferences.setMockInitialValues({
        'logoson.phone_options_imported_v1': true,
        'logoson.app_guide_seen': true,
      });
      messenger.setMockMethodCallHandler(_nativeChannel, (call) async {
        switch (call.method) {
          case 'getCapabilities':
            return {'platform': 'android', 'sdkInt': 35};
          case 'playbackSettings':
            return {'orientation': 'portrait', 'usage_stats_send': true};
          case 'getLauncherIcon':
            return 'record';
          case 'getDistribution':
            return distribution;
          case 'getAppBuildInfo':
            return {
              'versionCode': 11083,
              'versionName': '5.26.226',
              'packageName': packageName,
              'distribution': distribution,
            };
          case 'resetAppSettings':
            return true;
          default:
            return null;
        }
      });
      messenger.setMockMethodCallHandler(_driveChannel, (call) async {
        if (call.method == 'isOAuthConfigured') return false;
        return null;
      });
      final store = await LocalStore.open();
      final client = MockClient((_) async => http.Response('', 200));
      final state = AppState(
        store: store,
        api: ChurchApi(client: client),
        guideApi: ChurchGuideApi(client: client),
        playback: PlaybackController(store: store),
      );
      await state.initCapabilities();
      await state.refreshPlaybackSettings();
      return state;
    }

    tearDown(() {
      messenger.setMockMethodCallHandler(_nativeChannel, null);
      messenger.setMockMethodCallHandler(_driveChannel, null);
    });

    testWidgets(
      'Direct APK shows toggle, persists OFF, and 모든 설정 초기화 restores ON',
      (tester) async {
        final state = await createSettingsState(
          distribution: 'direct',
          packageName: kDirectPackage,
        );
        addTearDown(state.dispose);

        await tester.pumpWidget(
          AppStateScope(
            state: state,
            child: MaterialApp(
              theme: LogosTheme.build(Brightness.light),
              home: const SettingsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final toggleFinder = find.byKey(const ValueKey('settings-auto-update-check'));
        await tester.scrollUntilVisible(toggleFinder, 200, scrollable: find.byType(Scrollable).first);
        await tester.pumpAndSettle();

        expect(toggleFinder, findsOneWidget);
        expect(find.text('앱 시작 시 업데이트 자동 확인'), findsOneWidget);
        expect(find.text('새 버전이 있으면 시작할 때 바로 알려 드려요'), findsOneWidget);
        expect(UpdateCheckSettings.autoCheckOnStart.value, isTrue);

        await tester.tap(toggleFinder);
        await tester.pumpAndSettle();
        expect(UpdateCheckSettings.autoCheckOnStart.value, isFalse);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool(kAutoUpdateCheckPrefKey), isFalse);

        // Reset all settings -> restores auto-check to ON.
        final resetRow = find.text('모든 설정 초기화');
        await tester.scrollUntilVisible(resetRow, 200, scrollable: find.byType(Scrollable).first);
        await tester.pumpAndSettle();
        await tester.tap(resetRow);
        await tester.pumpAndSettle();
        await tester.tap(find.text('초기화'));
        await tester.pumpAndSettle();

        expect(UpdateCheckSettings.autoCheckOnStart.value, isTrue);
        expect(prefs.containsKey(kAutoUpdateCheckPrefKey), isFalse);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
      variant: const TargetPlatformVariant(<TargetPlatform>{TargetPlatform.android}),
    );

    testWidgets(
      'Play Store hides auto-update toggle completely',
      (tester) async {
        final state = await createSettingsState(
          distribution: 'playstore',
          packageName: kPlayStorePackage,
        );
        addTearDown(state.dispose);

        await tester.pumpWidget(
          AppStateScope(
            state: state,
            child: MaterialApp(
              theme: LogosTheme.build(Brightness.light),
              home: const SettingsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('settings-auto-update-check')), findsNothing);
        expect(find.text('앱 시작 시 업데이트 자동 확인'), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
      variant: const TargetPlatformVariant(<TargetPlatform>{TargetPlatform.android}),
    );
  });

  group('5.26.228 version sync & public notes safety', () {
    test('version files and public release notes match 5.26.228 (11085)', () {
      expect(kCurrentReleaseVersion, '5.26.228');
      final notes = kWhatsNewNotes['5.26.228'];
      expect(notes, isNotNull);
      expect(notes, isNotEmpty);
      expect(File('pubspec.yaml').readAsStringSync(), contains('version: 5.26.228+11085'));
      final props = File('../church-tv-mod/logosbox_version.properties').readAsStringSync();
      expect(props, contains('versionCode=11085'));
      expect(props, contains('versionName=5.26.228'));
      expect(props, contains('wearVersionName=5.26.27'));

      final combined = notes!.join('\n');
      for (final forbidden in const [
        '숨은 라이브',
        '10탭',
        '관리자 비밀번호',
        '서버 녹음',
        '서버 녹화',
        'workers.dev',
      ]) {
        expect(combined, isNot(contains(forbidden)));
      }
    });
  });
}
