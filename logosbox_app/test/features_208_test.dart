import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/screens/home_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/app_updater.dart';
import 'package:logosbox_app/services/bug_report_service.dart';
import 'package:logosbox_app/services/easy_mode.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/network_guard.dart';
import 'package:logosbox_app/services/notice_banner_service.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:logosbox_app/widgets/whats_new_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('5.26.208 version', () {
    test('release version is 5.26.208 with notes and matching version files', () {
      expect(kCurrentReleaseVersion, '5.26.229');
      expect(kWhatsNewNotes['5.26.208'], isNotEmpty);
      expect(kWhatsNewNotes['5.26.207'], isNotEmpty);
      expect(File('pubspec.yaml').readAsStringSync(), contains('version: 5.26.229+11086'));
      final props = File('../church-tv-mod/logosbox_version.properties').readAsStringSync();
      expect(props, contains('versionCode=11086'));
      expect(props, contains('versionName=5.26.229'));
      final update = UpdateManifest.parse(File('../docs/update.json').readAsStringSync());
      expect(update, isNotNull);
      expect(update!.versionCode, greaterThanOrEqualTo(11076));
      expect(update.versionName, matches(RegExp(r'^\d+\.\d+\.\d+$')));
      expect(update.resolvedDownloadUrl, startsWith('https://'));
      expect(update.sha256, matches(RegExp(r'^[0-9a-f]{64}$')));
      final notice = NoticeBanner.parse(File('../docs/notice.json').readAsStringSync());
      expect(notice.active, isFalse);
    });
  });

  group('in-app updater', () {
    test('parses update.json', () {
      final m = UpdateManifest.parse(
        '{"versionName":"5.26.209","versionCode":11067,"driveFileId":"abc123",'
        '"downloadUrl":"","sha256":"ABCDEF","notes":["첫 줄","", "둘째 줄"]}',
      );
      expect(m, isNotNull);
      expect(m!.versionName, '5.26.209');
      expect(m.versionCode, 11067);
      expect(m.driveFileId, 'abc123');
      expect(m.sha256, 'abcdef');
      expect(m.notes, ['첫 줄', '둘째 줄']);
      expect(UpdateManifest.parse('not json'), isNull);
      expect(UpdateManifest.parse('[]'), isNull);
      expect(UpdateManifest.parse('{"versionName":"x"}'), isNull);
      expect(UpdateManifest.parse('{"versionCode":"11070"}')!.versionCode, 11070);
    });

    test('builds Drive confirm=t direct URL and prefers downloadUrl', () {
      expect(
        UpdateManifest.driveDirectUrl('abc123'),
        'https://drive.usercontent.google.com/download?id=abc123&export=download&confirm=t',
      );
      final drive = UpdateManifest.parse('{"versionCode":2,"driveFileId":"abc123"}')!;
      expect(drive.resolvedDownloadUrl, UpdateManifest.driveDirectUrl('abc123'));
      final direct = UpdateManifest.parse(
        '{"versionCode":2,"driveFileId":"abc123","downloadUrl":"https://example.com/a.apk"}',
      )!;
      expect(direct.resolvedDownloadUrl, 'https://example.com/a.apk');
      expect(UpdateManifest.parse('{"versionCode":2}')!.resolvedDownloadUrl, '');
    });

    test('newer only when versionCode is greater', () {
      final m = UpdateManifest.parse('{"versionCode":11067}')!;
      expect(m.isNewerThan(11066), isTrue);
      expect(m.isNewerThan(11067), isFalse);
      expect(m.isNewerThan(11068), isFalse);
    });

    test('fetchManifest uses injected client and tolerates errors', () async {
      final ok = AppUpdater(
        client: MockClient((req) async {
          expect(req.url.toString(), kUpdateManifestUrl);
          return http.Response('{"versionName":"5.26.209","versionCode":11067}', 200);
        }),
      );
      expect((await ok.fetchManifest())!.versionCode, 11067);
      final bad = AppUpdater(client: MockClient((_) async => http.Response('', 404)));
      expect(await bad.fetchManifest(), isNull);
    });

    test('updater hidden on Play Store flavor', () {
      expect(updaterAllowedForDistribution('playstore'), isFalse);
      expect(updaterAllowedForDistribution('PlayStore'), isFalse);
      expect(updaterAllowedForDistribution('direct'), isTrue);
      expect(updaterAllowedForDistribution(null), isTrue);
      expect(updaterAllowedForPackage(kPlayStorePackage), isFalse);
      expect(updaterAllowedForPackage(kDirectPackage), isTrue);
      final more = File('lib/screens/more_screen.dart').readAsStringSync();
      expect(more, contains('updaterAllowedForDistribution'));
      expect(more, contains("'업데이트 확인'"));
    });

    test('REQUEST_INSTALL_PACKAGES only in the direct manifest', () {
      const perm = 'android.permission.REQUEST_INSTALL_PACKAGES';
      expect(File('android/app/src/direct/AndroidManifest.xml').readAsStringSync(), contains(perm));
      expect(File('android/app/src/main/AndroidManifest.xml').readAsStringSync(), isNot(contains(perm)));
      expect(
        File('android/app/src/playstore/AndroidManifest.xml').readAsStringSync(),
        isNot(contains(perm)),
      );
      for (final f in ['backup_rules.xml', 'data_extraction_rules.xml']) {
        expect(
          File('android/app/src/main/res/xml/$f').readAsStringSync(),
          isNot(contains('<exclude')),
        );
      }
    });
  });

  group('bug report redaction', () {
    test('removes API keys and email addresses', () {
      final google = 'AIza${'S' * 30}';
      final groq = 'gsk_${'a' * 30}';
      final openai = 'sk-${'b' * 30}';
      final input = 'key=$google groq $groq openai $openai logoson_key:xyz123 '
          'mail someone@example.com and other.person@sample.co.kr';
      final out = redactSensitive(input);
      expect(out, isNot(contains(google)));
      expect(out, isNot(contains(groq)));
      expect(out, isNot(contains(openai)));
      expect(out, isNot(contains('xyz123')));
      expect(out, isNot(contains('someone@example.com')));
      expect(out, isNot(contains('other.person@sample.co.kr')));
      expect(out, contains('[이메일 삭제]'));
    });

    test('report is sanitized and ring buffer is bounded', () async {
      ErrorRingBuffer.instance.clear();
      for (var i = 0; i < 30; i++) {
        ErrorRingBuffer.instance.add('error $i from user$i@example.com');
      }
      expect(ErrorRingBuffer.instance.snapshot().length, ErrorRingBuffer.capacity);
      CurrentScreenTracker.setTab(3);
      final report = await BugReportService().buildReport(description: '문제 me@example.com');
      final text = BugReportService().pretty(report);
      expect(text, isNot(contains('@example.com')));
      expect(report['screen'], '더보기');
      final url = BugReportService().issueUrl(report);
      expect(url.host, 'github.com');
      expect(url.path, '/skypsj032-code/logoson-bug-reports/issues/new');
      ErrorRingBuffer.instance.clear();
      CurrentScreenTracker.setTab(0);
    });
  });

  group('notice banner', () {
    test('active / dismissed / inactive states', () {
      final active = NoticeBanner.parse('{"id":"n1","active":true,"text":"오늘  예배 시간이 변경됩니다","url":""}');
      expect(active.text, '오늘 예배 시간이 변경됩니다');
      expect(active.visibleWith(null), isTrue);
      expect(active.visibleWith('other'), isTrue);
      expect(active.visibleWith('n1'), isFalse);
      expect(NoticeBanner.parse('{"id":"n2","active":false,"text":"공지"}').visibleWith(null), isFalse);
      expect(NoticeBanner.parse('{"id":"n3","active":true,"text":""}').visibleWith(null), isFalse);
      expect(NoticeBanner.parse('broken').visibleWith(null), isFalse);
    });

    test('dismiss persists id and offline fetch yields inactive', () async {
      SharedPreferences.setMockInitialValues({});
      final svc = NoticeBannerService(
        client: MockClient((_) async => http.Response.bytes(utf8.encode('{"id":"n9","active":true,"text":"공지"}'), 200, headers: {'content-type': 'application/json; charset=utf-8'})),
      );
      final n = await svc.fetch();
      expect(n.visibleWith(await svc.dismissedId()), isTrue);
      await svc.dismiss(n.id);
      expect(n.visibleWith(await svc.dismissedId()), isFalse);
      final offline = NoticeBannerService(client: MockClient((_) async => throw const SocketException('x')));
      expect((await offline.fetch()).active, isFalse);
    });
  });

  group('easy mode', () {
    test('setting persists and scales text to about 1.25x', () async {
      SharedPreferences.setMockInitialValues({});
      await EasyModeSettings.set(true);
      expect(EasyModeSettings.enabled.value, isTrue);
      await EasyModeSettings.load();
      expect(EasyModeSettings.enabled.value, isTrue);
      expect(EasyModeSettings.scaleFor(1.0, true), closeTo(1.25, 0.001));
      expect(EasyModeSettings.scaleFor(1.0, false), 1.0);
      expect(EasyModeSettings.scaleFor(1.35, true), lessThanOrEqualTo(1.5));
      await EasyModeSettings.set(false);
      expect(EasyModeSettings.enabled.value, isFalse);
    });

    testWidgets('easy home shows four large core cards', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      SharedPreferences.setMockInitialValues({
        'logoson.phone_options_imported_v1': true,
        'app_guide_seen_v1': true,
        kWhatsNewSeenKey: kCurrentReleaseVersion,
      });
      final store = await LocalStore.open();
      final mockClient = MockClient((_) async => http.Response('', 200));
      final state = AppState(
        store: store,
        api: ChurchApi(client: mockClient),
        guideApi: ChurchGuideApi(client: mockClient),
        playback: PlaybackController(store: store),
      );
      addTearDown(state.dispose);
      EasyModeSettings.enabled.value = true;
      addTearDown(() => EasyModeSettings.enabled.value = false);

      await tester.pumpWidget(
        MaterialApp(
          theme: LogosTheme.build(Brightness.light),
          home: AppStateScope(
            state: state,
            child: const Scaffold(body: HomeScreen()),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('home-easy-mode')), findsOneWidget);
      for (final k in ['easy-home-live', 'easy-home-sermons', 'easy-home-bible-college', 'easy-home-library']) {
        expect(find.byKey(ValueKey(k)), findsOneWidget);
      }
      expect(find.text('생방송'), findsOneWidget);
      expect(find.text('보관함'), findsOneWidget);
      expect(find.byKey(const ValueKey('home-featured-sermons')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('cellular warning & reconnect', () {
    test('warns only on cellular when enabled and not suppressed', () {
      expect(shouldWarnOnCellular(networkType: 'cellular', warnOnCellular: true, sessionSuppressed: false), isTrue);
      expect(shouldWarnOnCellular(networkType: 'wifi', warnOnCellular: true, sessionSuppressed: false), isFalse);
      expect(shouldWarnOnCellular(networkType: 'cellular', warnOnCellular: false, sessionSuppressed: false), isFalse);
      expect(shouldWarnOnCellular(networkType: 'cellular', warnOnCellular: true, sessionSuppressed: true), isFalse);
      expect(shouldWarnOnCellular(networkType: 'none', warnOnCellular: true, sessionSuppressed: false), isFalse);
    });

    test('warnOnCellular always warns until the first confirmation', () async {
      SharedPreferences.setMockInitialValues({kWarnOnCellularPrefKey: false});
      expect(await NetworkGuard.instance.warnOnCellular(), isTrue);
      SharedPreferences.setMockInitialValues({kCellularConfirmedPrefKey: true});
      expect(await NetworkGuard.instance.warnOnCellular(), isFalse);
    });

    test('reconnects on Wi-Fi <-> cellular transitions', () {
      expect(shouldReconnectOnNetworkChange('wifi', 'cellular'), isTrue);
      expect(shouldReconnectOnNetworkChange('cellular', 'wifi'), isTrue);
      expect(shouldReconnectOnNetworkChange('none', 'wifi'), isTrue);
      expect(shouldReconnectOnNetworkChange('wifi', 'none'), isFalse);
      expect(shouldReconnectOnNetworkChange('wifi', 'wifi'), isFalse);
    });
  });

  test('5.26.221 short local dictation (microphone) is removed and 더보기 stays', () {
    expect(File('lib/screens/stt_transcript_screen.dart').readAsStringSync(), isNot(contains('stt-local-short-entry')));
    expect(File('lib/screens/local_short_stt_sheet.dart').existsSync(), isFalse);
    expect(File('android/app/src/main/AndroidManifest.xml').readAsStringSync(), isNot(contains('RECORD_AUDIO')));
    expect(File('lib/app.dart').readAsStringSync(), contains("label: '더보기'"));
  });

  group('5.26.208 update history (version-by-version changes)', () {
    test('lists every version between last seen and current, newest first', () {
      expect(whatsNewVersionsSince('5.26.207'), ['5.26.229', '5.26.228', '5.26.227', '5.26.226', '5.26.225', '5.26.224', '5.26.223', '5.26.222', '5.26.221', '5.26.220', '5.26.219', '5.26.218', '5.26.217', '5.26.216', '5.26.215', '5.26.214', '5.26.213', '5.26.211', '5.26.210', '5.26.209', '5.26.208']);
      expect(whatsNewVersionsSince('5.26.205'), ['5.26.229', '5.26.228', '5.26.227', '5.26.226', '5.26.225', '5.26.224', '5.26.223', '5.26.222', '5.26.221', '5.26.220', '5.26.219', '5.26.218', '5.26.217', '5.26.216', '5.26.215', '5.26.214', '5.26.213', '5.26.211', '5.26.210', '5.26.209', '5.26.208', '5.26.207', '5.26.206']);
      expect(whatsNewVersionsSince('v5.26.206'), ['5.26.229', '5.26.228', '5.26.227', '5.26.226', '5.26.225', '5.26.224', '5.26.223', '5.26.222', '5.26.221', '5.26.220', '5.26.219', '5.26.218', '5.26.217', '5.26.216', '5.26.215', '5.26.214', '5.26.213', '5.26.211', '5.26.210', '5.26.209', '5.26.208', '5.26.207']);
      expect(whatsNewVersionsSince(null), ['5.26.229']);
      expect(compareReleaseVersions('5.26.208', '5.26.99'), greaterThan(0));
      final all = allWhatsNewVersions();
      expect(all.first, '5.26.229');
      expect(all, contains('5.26.199'));
    });

    testWidgets('after skipping versions the dialog groups changes by version', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: LogosTheme.build(Brightness.light),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showWhatsNewDialog(context, sinceVersion: '5.26.205', compareWithPrevious: true),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('업데이트 안내 · 5.26.229'), findsOneWidget);
      expect(find.text('이전 버전(v5.26.205) 대비 달라진 점'), findsOneWidget);
      for (final v in ['5.26.229', '5.26.228', '5.26.227', '5.26.226', '5.26.225', '5.26.224', '5.26.223', '5.26.222', '5.26.221', '5.26.220', '5.26.219', '5.26.218', '5.26.217', '5.26.216', '5.26.215', '5.26.214', '5.26.213', '5.26.211', '5.26.210', '5.26.209', '5.26.208', '5.26.207', '5.26.206']) {
        expect(find.byKey(ValueKey('whats-new-version-$v')), findsOneWidget);
      }
      expect(find.byKey(const ValueKey('whats-new-version-5.26.205')), findsNothing);
    });

    testWidgets('update history dialog lists all recorded versions', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: LogosTheme.build(Brightness.light),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showUpdateHistoryDialog(context),
              child: const Text('history'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('history'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('update-history-dialog')), findsOneWidget);
      expect(find.text('업데이트 기록'), findsOneWidget);
      expect(find.byKey(const ValueKey('whats-new-version-5.26.208')), findsOneWidget);
      expect(find.byKey(const ValueKey('whats-new-version-5.26.199')), findsOneWidget);
      expect(
        File('lib/screens/more_screen.dart').readAsStringSync(),
        contains('업데이트 기록'),
      );
    });

    test('update.json changelog parses version blocks', () {
      final m = UpdateManifest.parse(
        '{"versionCode":11067,"changelog":[{"version":"5.26.208","changes":["가","나"]},'
        '{"versionName":"5.26.207","notes":["다"]},"라"]}',
      )!;
      expect(m.changelog.length, 3);
      expect(m.changelog[0].version, '5.26.208');
      expect(m.changelog[0].changes, ['가', '나']);
      expect(m.changelog[1].version, '5.26.207');
      expect(m.changelog[2].changes, ['라']);
      expect(UpdateManifest.parse('{"versionCode":1}')!.changelog, isEmpty);
      final screen = File('lib/screens/app_update_screen.dart').readAsStringSync();
      expect(screen, contains('update-version-compare'));
      expect(screen, contains('→ 새 버전'));
      expect(screen, contains('update-changelog-title'));
    });
  });

}
