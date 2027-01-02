import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/screens/settings_screen.dart';
import 'package:logosbox_app/services/anonymous_stats_214.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/services/drive_backup_sync_214.dart';
import 'package:logosbox_app/services/drive_sync_settings_214.dart';
import 'package:logosbox_app/services/worker_config_214.dart';
import 'package:logosbox_app/widgets/whats_new_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _read(String path) => File(path).readAsStringSync();

String _backup({List<Map<String, dynamic>> playlists = const [], Map<String, dynamic>? extraSettings}) =>
    jsonEncode({
      'format': 'logoson-backup',
      'version': 1,
      'app': 'logoson',
      'createdAt': '2026-12-27T18:00:00',
      'settings': {'theme': 'dark', ...?extraSettings},
      'playlists': playlists,
      'schedules': [],
      'bookmarks': [],
      'resumeMap': {},
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('5.26.214 version and update.json', () {
    test('release is 5.26.214 (11071); wear unchanged', () {
      expect(kCurrentReleaseVersion, '5.26.229');
      expect(kWhatsNewNotes['5.26.214'], isNotNull);
      expect(kWhatsNewNotes['5.26.214']!.join(' '), contains('Google 드라이브'));
      expect(_read('pubspec.yaml'), contains('version: 5.26.229+11086'));
      final props = _read('../church-tv-mod/logosbox_version.properties');
      expect(props, contains('versionCode=11086'));
      expect(props, contains('versionName=5.26.229'));
      expect(props, contains('wearVersionName=5.26.27'));
      expect(whatsNewVersionsSince('5.26.213'), ['5.26.229', '5.26.228', '5.26.227', '5.26.226', '5.26.225', '5.26.224', '5.26.223', '5.26.222', '5.26.221', '5.26.220', '5.26.219', '5.26.218', '5.26.217', '5.26.216', '5.26.215', '5.26.214']);
    });

    test('update.json keeps valid release metadata and historical 5.26.217 notes', () {
      final decoded = jsonDecode(_read('../docs/update.json')) as Map<String, dynamic>;
      expect(decoded['versionName'], matches(RegExp(r'^\d+\.\d+\.\d+$')));
      expect(decoded['versionCode'], greaterThanOrEqualTo(11076));
      expect(decoded['sha256'], matches(RegExp(r'^[0-9a-f]{64}$')));
      expect((decoded['downloadUrl'] as String), startsWith('https://'));
      final notes = (((decoded['changelog'] as List).firstWhere((e) => (e as Map)['version'] == '5.26.217') as Map)['changes'] as List).join(' ');
      expect(notes, contains('다시 시도'));
      expect(notes, contains('브라우저로 받기'));
      expect(((decoded['changelog'] as List).first as Map)['version'], decoded['versionName']);
    });
  });

  group('5.26.214 optional Worker connection', () {
    test('WORKER_BASE_URL defaults to empty and only https is accepted', () {
      expect(kWorkerBaseUrl, '');
      expect(workerEndpoint('/api/notice'), isNull);
      expect(workerEndpoint('/api/notice', base: 'http://insecure.example'), isNull);
      expect(
        workerEndpoint('/api/bug-report', base: 'https://w.example/')?.toString(),
        'https://w.example/api/bug-report',
      );
    });

    test('services fall back when no Worker is configured', () {
      expect(_read('lib/services/bug_report_service.dart'), contains("workerEndpoint('/api/bug-report')"));
      expect(_read('lib/services/notice_banner_service.dart'), contains("workerEndpoint('/api/notice')"));
      expect(_read('lib/services/notice_banner_service.dart'), contains('kNoticeUrl'));
    });

    test('anonymous stats sends nothing without a Worker or when sharing is off', () async {
      var calls = 0;
      final client = MockClient((_) async {
        calls++;
        return http.Response('{}', 202);
      });
      expect(await AnonymousStats214(client: client).send(event: 'app_open'), isFalse);
      expect(
        await AnonymousStats214(client: client, baseUrl: 'https://w.example')
            .send(event: 'app_open', sharingEnabled: false),
        isFalse,
      );
      expect(calls, 0);
    });

    test('anonymous stats payload has only event, version and feature', () async {
      Map<String, dynamic>? sent;
      final client = MockClient((req) async {
        expect(req.url.toString(), 'https://w.example/api/stats/event');
        sent = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response('{"ok":true}', 202);
      });
      final stats = AnonymousStats214(client: client, baseUrl: 'https://w.example', skipInFlutterTest: false);
      expect(await stats.send(event: 'feature_use', feature: 'drive_backup'), isTrue);
      expect(sent!.keys.toSet(), {'event', 'version', 'feature'});
      expect(await stats.send(event: 'feature_use', feature: 'Bad Feature!'), isFalse);
    });

    test('Worker sources contain no hard-coded secrets or personal email', () {
      for (final f in ['../cloudflare-worker/src/index.js', '../cloudflare-worker/wrangler.toml']) {
        final src = _read(f);
        expect(RegExp(r'gh[pousr]_[0-9A-Za-z]{20,}').hasMatch(src), isFalse, reason: f);
        expect(RegExp(r'[A-Za-z0-9._%+\-]+@gmail\.com').hasMatch(src), isFalse, reason: f);
      }
      expect(Directory('../cloudflare-worker/test').existsSync(), isTrue);
    });
  });

  group('5.26.214 Google Drive backup sync', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('sanitize removes API keys, secret fields and emails', () {
      final raw = _backup(extraSettings: {
        'apiKey': 'abc',
        'sttSecret': 'zzz',
        'contact': 'someone@example.org',
        'note': 'key AIzaSyABCDEFGHIJKLMNOP',
      });
      final clean = sanitizeBackupForDrive(raw);
      expect(clean, isNot(contains('apiKey')));
      expect(clean, isNot(contains('sttSecret')));
      expect(clean, isNot(contains('someone@example.org')));
      expect(clean, isNot(contains('AIzaSy')));
      expect(clean, contains('"theme":"dark"'));
      expect(backupContainsSecrets(clean), isFalse);
    });

    test('merge keeps local settings and unions playlists', () {
      final local = _backup(playlists: [
        {'id': 'a', 'name': '로컬'},
      ]);
      final remote = jsonEncode({
        ...jsonDecode(_backup(playlists: [
          {'id': 'a', 'name': '원격'},
          {'id': 'b', 'name': '다른 기기'},
        ])) as Map<String, dynamic>,
        'settings': {'theme': 'light', 'font': 'large'},
      });
      final merged = jsonDecode(mergeBackupJson(local, remote)) as Map<String, dynamic>;
      expect((merged['settings'] as Map)['theme'], 'dark');
      expect((merged['settings'] as Map)['font'], 'large');
      final ids = (merged['playlists'] as List).map((p) => (p as Map)['id']).toList();
      expect(ids, ['a', 'b']);
      expect(((merged['playlists'] as List).first as Map)['name'], '로컬');
    });

    test('without OAuth configuration nothing is sent and status is honest', () async {
      var calls = 0;
      final client = MockClient((_) async {
        calls++;
        return http.Response('{}', 200);
      });
      final sync = DriveBackupSync214(client: client);
      expect(await sync.isConfigured(), isFalse);
      final up = await sync.backupNow(_backup());
      expect(up.status, DriveSyncStatus.notConfigured);
      expect(up.message, kDriveNotConfiguredMessage);
      final down = await sync.restoreFromDrive();
      expect(down.status, DriveSyncStatus.notConfigured);
      expect(calls, 0);
    });

    test('configured token that is missing is also not configured', () async {
      final sync = DriveBackupSync214(
        client: MockClient((_) async => http.Response('{}', 200)),
        tokenProvider: () async => null,
        configuredCheck: () async => true,
      );
      expect((await sync.backupNow(_backup())).status, DriveSyncStatus.notConfigured);
    });

    test('backup creates an appDataFolder file with sanitized multipart upload', () async {
      final requests = <http.Request>[];
      final client = MockClient((req) async {
        requests.add(req);
        if (req.method == 'GET') {
          expect(req.url.queryParameters['spaces'], 'appDataFolder');
          return http.Response('{"files":[]}', 200);
        }
        return http.Response('{"id":"f1"}', 200);
      });
      final sync = DriveBackupSync214(client: client, tokenProvider: () async => 'access-token');
      final r = await sync.backupNow(_backup(extraSettings: {'contact': 'me@example.org'}));
      expect(r.status, DriveSyncStatus.ok);
      final post = requests.singleWhere((q) => q.method == 'POST');
      expect(post.url.toString(), startsWith(kDriveUploadUrl));
      expect(post.url.queryParameters['uploadType'], 'multipart');
      expect(post.headers['Authorization'], 'Bearer access-token');
      expect(post.body, contains('"parents":["appDataFolder"]'));
      expect(post.body, isNot(contains('me@example.org')));
      expect(await DriveBackupSync214.lastBackupAt(), isNotNull);
    });

    test('backup updates and merges with an existing Drive file', () async {
      final remote = _backup(playlists: [
        {'id': 'r', 'name': '원격'},
      ]);
      String? patched;
      final client = MockClient((req) async {
        if (req.method == 'GET' && req.url.path.endsWith('/files')) {
          return http.Response('{"files":[{"id":"f1"}]}', 200);
        }
        if (req.method == 'GET') {
          expect(req.url.queryParameters['alt'], 'media');
          return http.Response(remote, 200, headers: {'content-type': 'application/json'});
        }
        if (req.method == 'PATCH') {
          patched = req.body;
          return http.Response('{}', 200);
        }
        return http.Response('{}', 500);
      });
      final sync = DriveBackupSync214(client: client, tokenProvider: () async => 'tok');
      final r = await sync.backupNow(_backup(playlists: [
        {'id': 'l', 'name': '로컬'},
      ]));
      expect(r.status, DriveSyncStatus.ok);
      expect(r.mergedWithLocal, isTrue);
      expect(patched, contains('"id":"r"'));
      expect(patched, contains('"id":"l"'));
    });

    test('restore downloads, reports missing backup and expired auth', () async {
      DriveBackupSync214 make(MockClient c) => DriveBackupSync214(client: c, tokenProvider: () async => 'tok');
      final ok = await make(MockClient((req) async {
        if (req.url.path.endsWith('/files')) return http.Response('{"files":[{"id":"f1"}]}', 200);
        return http.Response(_backup(), 200);
      })).restoreFromDrive();
      expect(ok.status, DriveSyncStatus.ok);
      expect(ok.payload, contains('logoson-backup'));

      final none = await make(MockClient((_) async => http.Response('{"files":[]}', 200))).restoreFromDrive();
      expect(none.status, DriveSyncStatus.noBackup);

      final expired = await make(MockClient((_) async => http.Response('{}', 401))).restoreFromDrive();
      expect(expired.status, DriveSyncStatus.unauthorized);
    });

    testWidgets('settings hides Drive until OAuth and keeps device backup', (tester) async {
      SharedPreferences.setMockInitialValues({});
      SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true});
      final store = await LocalStore.open();
      final client = MockClient((_) async => http.Response('{}', 404));
      final state = AppState(
        store: store,
        api: ChurchApi(client: client),
        guideApi: ChurchGuideApi(client: client),
        playback: PlaybackController(store: store),
      );
      tester.view.physicalSize = const Size(390, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('com.church.logosbox/native_engine'),
        (call) async {
          if (call.method == 'getCapabilities') return {'platform': 'android', 'sdkInt': 34};
          if (call.method == 'playbackSettings') return <String, Object?>{};
          if (call.method == 'getLauncherIcon') return 'record';
          return null;
        },
      );
      await state.initCapabilities();
      await tester.pumpWidget(AppStateScope(
        state: state,
        child: const MaterialApp(home: SettingsScreen()),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('drive-sync-214-tile')), findsNothing);
      expect(find.text('Google 드라이브 동기화'), findsNothing);
      expect(find.byKey(const ValueKey('backup-export-row')), findsOneWidget);
      expect(find.byKey(const ValueKey('backup-import-row')), findsOneWidget);
      final settingsContext = tester.element(find.byType(SettingsScreen));
      showModalBottomSheet<void>(
        context: settingsContext,
        builder: (_) => DriveSyncSheet214(state: state, sync: DriveBackupSync214()),
      );
      await tester.pumpAndSettle();
      expect(find.byType(DriveSyncSheet214), findsOneWidget);
      expect(find.text('Google 드라이브 동기화'), findsOneWidget);
      expect(find.text('지금 백업'), findsOneWidget);
      expect(find.text('복원'), findsOneWidget);
      expect(find.textContaining('API 키는 보안상'), findsNothing);
      expect(find.text(kDriveNotConfiguredMessage), findsOneWidget);
      final backup = tester.widget<FilledButton>(find.byKey(const ValueKey('drive-backup-now-214')));
      final restore = tester.widget<OutlinedButton>(find.byKey(const ValueKey('drive-restore-214')));
      expect(backup.onPressed, isNull);
      expect(restore.onPressed, isNull);
      state.dispose();
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('Drive card in settings is hidden until OAuth is configured', (tester) async {
      SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true});
      final store = await LocalStore.open();
      final client = MockClient((_) async => http.Response('{}', 404));
      final state = AppState(
        store: store,
        api: ChurchApi(client: client),
        guideApi: ChurchGuideApi(client: client),
        playback: PlaybackController(store: store),
      );
      tester.view.physicalSize = const Size(390, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(const MethodChannel('com.church.logosbox/native_engine'), (call) async {
        if (call.method == 'getCapabilities') return {'platform': 'android', 'sdkInt': 34};
        if (call.method == 'playbackSettings') return <String, Object?>{};
        if (call.method == 'getLauncherIcon') return 'record';
        return null;
      });
      try {
        await state.initCapabilities();
        await tester.pumpWidget(AppStateScope(state: state, child: const MaterialApp(home: SettingsScreen())));
        await tester.pumpAndSettle();
        expect(find.byType(DriveSyncSettingsTile214), findsNothing);
        expect(find.text('Google 드라이브 동기화'), findsNothing);
        expect(find.byKey(const ValueKey('backup-import-row')), findsOneWidget);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        state.dispose();
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });

  group('5.26.214 Play Store docs and protected rules', () {
    test('play store package exists without personal email', () {
      final checklist = _read('../docs/playstore/PLAY_STORE_CHECKLIST.md');
      final listing = _read('../docs/playstore/store-listing-ko.md');
      for (final doc in [checklist, listing]) {
        expect(RegExp(r'[A-Za-z0-9._%+\-]+@gmail\.com').hasMatch(doc), isFalse);
      }
      expect(checklist, contains('app.logoson.player'));
      expect(checklist, contains('REQUEST_INSTALL_PACKAGES'));
      expect(checklist, contains('https://skypsj032-code.github.io/LogosON/privacy-policy.html'));
      expect(listing, contains('LogosON'));
      expect(listing, contains('play_store_icon_512.png'));
      expect(listing, contains('feature_graphic_1024x500.png'));
    });

    test('permissions and backup allowlist unchanged', () {
      const perm = 'android.permission.REQUEST_INSTALL_PACKAGES';
      expect(_read('android/app/src/direct/AndroidManifest.xml'), contains(perm));
      expect(_read('android/app/src/main/AndroidManifest.xml'), isNot(contains(perm)));
      expect(_read('android/app/src/playstore/AndroidManifest.xml'), isNot(contains(perm)));
      for (final f in ['backup_rules.xml', 'data_extraction_rules.xml']) {
        final xml = _read('android/app/src/main/res/xml/$f');
        expect(xml, isNot(contains('<exclude')));
        expect(xml, contains('<include'));
      }
    });
  });
}
