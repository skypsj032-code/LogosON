import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/screens/library_screen.dart';
import 'package:logosbox_app/screens/live_screen.dart';
import 'package:logosbox_app/screens/player_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/live_relay.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/services/recording_event_223.dart';
import 'package:logosbox_app/services/server_capture_service.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:logosbox_app/widgets/saved_capture_222.dart';
import 'package:logosbox_app/widgets/server_capture_card.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _channel = MethodChannel('com.church.logosbox/native_engine');
const _adminPass = 'admin-secret-225';
const _streamUrl = 'https://relay.example.test/live/playlist.m3u8';
final _android = TargetPlatformVariant.only(TargetPlatform.android);

Map<String, dynamic> _statusJson({
  String kind = 'audio',
  String state = 'idle',
  bool stopRequested = false,
  String? session,
  int? startedAt,
  int? stoppedAt,
  String? key,
  int? bytes,
  double? durSec,
  String? err,
}) =>
    {
      'ok': true,
      'kind': kind,
      'state': state,
      'stopRequested': stopRequested,
      'session': session,
      'startedAt': startedAt,
      'stoppedAt': stoppedAt,
      'key': key,
      'bytes': bytes,
      'durSec': durSec,
      'err': err,
    };

void _enableAdminRole() {
  LiveRelay.decodeConfig(
    jsonEncode({
      'v': 1,
      's': base64.encode(utf8.encode(_streamUrl)),
      'a': 1,
    }),
  );
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 80));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    LiveRelay.resetForTest();
    ServerCaptureService.instance.resetForTest();
    openSavedLibraryTab222 = null;
    LibraryShortcut218.instance.takeSaved();
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
    LiveRelay.resetForTest();
    ServerCaptureService.instance.resetForTest();
    openSavedLibraryTab222 = null;
    LibraryShortcut218.instance.takeSaved();
  });

  group('5.26.225 ServerCaptureService state & safety', () {
    test('transitions through 6 states, prevents duplicate start, handles 403/429',
        () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
      var now = DateTime.utc(2026, 2, 16, 1, 0, 0); // 10:00 KST
      LiveRelay.now = () => now;
      var storedPassword = _adminPass;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_channel, (call) async {
        switch (call.method) {
          case 'liveRelayGetPassword':
            return storedPassword;
          case 'liveRelayDeletePassword':
            storedPassword = '';
            return true;
        }
        return null;
      });
      _enableAdminRole();

      final startCompleter = Completer<void>();
      var startCalls = 0;
      var stopCalls = 0;
      var nextStatusCode = 200;
      var serverState = _statusJson(state: 'idle');

      final client = MockClient((req) async {
        final path = req.url.path;
        if (nextStatusCode != 200) {
          return http.Response('{"ok":false}', nextStatusCode);
        }
        if (path == '/v1/rec/start') {
          startCalls++;
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          final kind = body['kind'] as String;
          if (!startCompleter.isCompleted) {
            await startCompleter.future;
          }
          serverState = _statusJson(
            kind: kind,
            state: 'requested',
            session: 's1',
            startedAt: now.millisecondsSinceEpoch,
          );
          return http.Response(jsonEncode(serverState), 200);
        }
        if (path == '/v1/rec/stop') {
          stopCalls++;
          serverState = _statusJson(
            kind: serverState['kind'] as String,
            state: 'recording',
            stopRequested: true,
            session: 's1',
            startedAt: now.millisecondsSinceEpoch - 125000,
          );
          return http.Response(jsonEncode(serverState), 200);
        }
        if (path == '/v1/rec/status') {
          return http.Response(jsonEncode(serverState), 200);
        }
        return http.Response('', 404);
      });

      final downloads = <({String key, String kind, String title})>[];
      final svc = ServerCaptureService(
        client: client,
        passwordLoader: () async => storedPassword.isEmpty ? null : storedPassword,
        downloadSaver: ({required key, required kind, required title}) async {
          downloads.add((key: key, kind: kind, title: title));
          return (status: 'ok', uri: 'content://media/external/audio/media/99');
        },
        existingNamesLoader: (_) async => const [
          '01_설날 축복 대성회 20260215am.m4a',
        ],
        now: () => now,
      );
      addTearDown(svc.dispose);

      // Concurrent double-tap start guard: only 1 POST /v1/rec/start fires.
      final f1 = svc.start('audio');
      final f2 = svc.start('audio');
      startCompleter.complete();
      expect(await f1, isTrue);
      expect(await f2, isFalse);
      expect(startCalls, 1);
      expect(svc.status.state, ServerCaptureState.requested);

      // Transition to recording with elapsed clock.
      serverState = _statusJson(
        kind: 'audio',
        state: 'recording',
        session: 's1',
        startedAt: now.millisecondsSinceEpoch - 65000,
      );
      expect(await svc.refreshStatus(), isTrue);
      expect(svc.status.state, ServerCaptureState.recording);
      expect(ServerCaptureService.formatDuration(svc.elapsed), '00:01:05');

      // Stop marks stopRequested and guards repeated stop.
      expect(await svc.stop(), isTrue);
      expect(stopCalls, 1);
      expect(svc.status.stopRequested, isTrue);
      expect(await svc.stop(), isFalse);
      expect(stopCalls, 1);

      // Transition to uploading.
      serverState = _statusJson(kind: 'audio', state: 'uploading', session: 's1');
      await svc.refreshStatus();
      expect(svc.status.state, ServerCaptureState.uploading);

      // Configure church event period -> done triggers automatic MediaStore save with event title.
      await RecordingEventStore.save(
        const RecordingEventPeriod(
          name: '설날 축복 대성회',
          startDate: '2026-02-15',
          endDate: '2026-02-19',
        ),
      );
      serverState = _statusJson(
        kind: 'audio',
        state: 'done',
        session: 's1',
        startedAt: now.millisecondsSinceEpoch, // 2026-02-16 10:00 KST -> am
        durSec: 185,
        key: 'rec/20260216-1000.m4a',
      );
      await svc.refreshStatus();
      await svc.waitForPendingDownloadForTest();

      expect(svc.status.state, ServerCaptureState.done);
      expect(svc.downloadState, ServerCaptureDownloadState.saved);
      expect(downloads, hasLength(1));
      expect(downloads.single.key, 'rec/20260216-1000.m4a');
      expect(downloads.single.title, '02_설날 축복 대성회 20260216am');

      // Simulate restart: same key must NOT be downloaded again (once per key).
      await svc.simulateRestartForTest();
      await svc.refreshStatus();
      await svc.waitForPendingDownloadForTest();
      expect(downloads, hasLength(1));
      expect(svc.downloadState, ServerCaptureDownloadState.saved);

      // 429 records persistent rate limit.
      nextStatusCode = 429;
      await svc.refreshStatus();
      expect(LiveRelay.rateLimited, isTrue);

      // 403 immediately locks LiveRelay and resets service state.
      nextStatusCode = 403;
      await svc.refreshStatus();
      expect(LiveRelay.isAdmin, isFalse);
      expect(storedPassword, isEmpty);
      expect(svc.status.state, ServerCaptureState.idle);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    test('failed download does not mark key downloaded; retry succeeds; errors sanitize secrets',
        () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
      final now = DateTime.utc(2026, 12, 31, 2, 30, 0); // 11:30 KST
      LiveRelay.now = () => now;
      _enableAdminRole();

      var shouldFailDownload = true;
      var downloadAttempts = 0;
      final serverState = _statusJson(
        kind: 'video',
        state: 'error',
        startedAt: now.millisecondsSinceEpoch,
        key: 'rec/20261231-1130.mp4',
        err: 'ffmpeg interrupted https://secret-host.internal/pass=$_adminPass',
      );
      final client = MockClient(
        (_) async => http.Response(jsonEncode(serverState), 200),
      );

      final svc = ServerCaptureService(
        client: client,
        passwordLoader: () async => _adminPass,
        downloadSaver: ({required key, required kind, required title}) async {
          downloadAttempts++;
          if (shouldFailDownload) return (status: 'error', uri: null);
          return (status: 'ok', uri: 'content://media/external/video/media/77');
        },
        existingNamesLoader: (_) async => const [],
        now: () => now,
      );
      addTearDown(svc.dispose);

      await svc.refreshStatus();
      await svc.waitForPendingDownloadForTest();
      expect(downloadAttempts, 1);
      expect(svc.downloadState, ServerCaptureDownloadState.failed);

      // Key must NOT be persisted on failure.
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(kServerCaptureDownloadedKeysPref), isNull);

      // Retry succeeds and records key.
      shouldFailDownload = false;
      await svc.retryDownload();
      expect(downloadAttempts, 2);
      expect(svc.downloadState, ServerCaptureDownloadState.saved);
      expect(svc.savedTitle, '연세중앙교회 생방송 20261231_113000');
      expect(
        prefs.getString(kServerCaptureDownloadedKeysPref),
        contains('rec/20261231-1130.mp4'),
      );

      // Sanitized error never leaks password, host, or key.
      final safeMsg = sanitizeServerCaptureError(
        serverState['err'] as String,
        kind: 'video',
        hasPartialKey: true,
      );
      expect(safeMsg, contains('일부만 저장'));
      expect(safeMsg, isNot(contains(_adminPass)));
      expect(safeMsg, isNot(contains('secret-host')));
      expect(safeMsg, isNot(contains('rec/')));
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    test('persists 205+ downloaded keys across restart without evicting the first key',
        () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        final baseTime = DateTime.utc(2026, 1, 1, 0, 0, 0);
        LiveRelay.now = () => baseTime;
        _enableAdminRole();

        String two(int v) => v.toString().padLeft(2, '0');
        final keys = List<String>.generate(205, (i) {
          final dt = baseTime.add(Duration(minutes: i));
          return 'rec/${dt.year}${two(dt.month)}${two(dt.day)}-${two(dt.hour)}${two(dt.minute)}.m4a';
        });

        var currentKey = keys.first;
        var downloadCalls = 0;
        final client = MockClient(
          (_) async => http.Response(
            jsonEncode(
              _statusJson(
                kind: 'audio',
                state: 'done',
                startedAt: baseTime.millisecondsSinceEpoch,
                durSec: 60,
                key: currentKey,
              ),
            ),
            200,
          ),
        );

        final svc = ServerCaptureService(
          client: client,
          passwordLoader: () async => _adminPass,
          downloadSaver: ({required key, required kind, required title}) async {
            downloadCalls++;
            return (
              status: 'ok',
              uri: 'content://media/external/audio/media/$downloadCalls',
            );
          },
          existingNamesLoader: (_) async => const [],
          now: () => baseTime,
        );
        addTearDown(svc.dispose);

        for (final key in keys) {
          currentKey = key;
          expect(await svc.refreshStatus(), isTrue);
          await svc.waitForPendingDownloadForTest();
        }
        expect(downloadCalls, 205);

        final prefs = await SharedPreferences.getInstance();
        final rawStored = prefs.getString(kServerCaptureDownloadedKeysPref);
        expect(rawStored, isNotNull);
        final stored = (jsonDecode(rawStored!) as List).cast<String>();
        expect(stored, hasLength(205));
        expect(stored.toSet(), hasLength(205));
        expect(stored.first, keys.first);
        expect(stored.last, keys.last);

        // Restart and replay the 1st key as done -> must NOT re-download.
        await svc.simulateRestartForTest();
        currentKey = keys.first;
        expect(await svc.refreshStatus(), isTrue);
        await svc.waitForPendingDownloadForTest();
        expect(downloadCalls, 205);
        expect(svc.downloadState, ServerCaptureDownloadState.saved);
        expect(svc.savedKey, keys.first);

        // Cold-start with a brand-new service instance -> still must NOT re-download.
        var freshDownloads = 0;
        final freshSvc = ServerCaptureService(
          client: client,
          passwordLoader: () async => _adminPass,
          downloadSaver: ({required key, required kind, required title}) async {
            freshDownloads++;
            return (status: 'ok', uri: 'content://media/external/audio/media/999');
          },
          existingNamesLoader: (_) async => const [],
          now: () => baseTime,
        );
        addTearDown(freshSvc.dispose);

        expect(await freshSvc.refreshStatus(), isTrue);
        await freshSvc.waitForPendingDownloadForTest();
        expect(freshDownloads, 0);
        expect(freshSvc.downloadState, ServerCaptureDownloadState.saved);
        expect(freshSvc.savedKey, keys.first);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    test('persists downloaded key when LiveRelay.lock() races with native save completion',
        () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        final now = DateTime.utc(2026, 12, 31, 3, 0, 0);
        LiveRelay.now = () => now;
        var storedPassword = _adminPass;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(_channel, (call) async {
          switch (call.method) {
            case 'liveRelayGetPassword':
              return storedPassword;
            case 'liveRelayDeletePassword':
              storedPassword = '';
              return true;
          }
          return null;
        });
        _enableAdminRole();

        const publishedKey = 'rec/20261231-1200.m4a';
        const failedKey = 'rec/20261231-1205.m4a';
        var currentKey = publishedKey;
        var downloadAttempts = 0;
        var saveStarted = Completer<void>();
        var saveResult = Completer<({String status, String? uri})>();

        final client = MockClient(
          (_) async => http.Response(
            jsonEncode(
              _statusJson(
                kind: 'audio',
                state: 'done',
                startedAt: now.millisecondsSinceEpoch,
                durSec: 120,
                key: currentKey,
              ),
            ),
            200,
          ),
        );

        final svc = ServerCaptureService(
          client: client,
          passwordLoader: () async => storedPassword.isEmpty ? null : storedPassword,
          downloadSaver: ({required key, required kind, required title}) async {
            downloadAttempts++;
            if (!saveStarted.isCompleted) saveStarted.complete();
            return saveResult.future;
          },
          existingNamesLoader: (_) async => const [],
          now: () => now,
        );
        addTearDown(svc.dispose);

        // Start auto-download and wait until native save is in flight.
        expect(await svc.refreshStatus(), isTrue);
        await saveStarted.future;
        expect(downloadAttempts, 1);
        expect(svc.downloadState, ServerCaptureDownloadState.downloading);

        // Re-lock while MediaStore publish is still running.
        expect(await LiveRelay.lock(), isTrue);
        expect(LiveRelay.isAdmin, isFalse);
        expect(svc.status.state, ServerCaptureState.idle);
        expect(svc.downloadState, ServerCaptureDownloadState.idle);

        // Native publish finishes with a valid saved URI after lock().
        saveResult.complete(
          (status: 'ok', uri: 'content://media/external/audio/media/501'),
        );
        await svc.waitForPendingDownloadForTest();

        // Key MUST be persisted in SharedPreferences, while locked UI state stays untouched.
        final prefs = await SharedPreferences.getInstance();
        expect(
          prefs.getString(kServerCaptureDownloadedKeysPref),
          contains(publishedKey),
        );
        expect(svc.status.state, ServerCaptureState.idle);
        expect(svc.downloadState, ServerCaptureDownloadState.idle);
        expect(svc.savedUri, isNull);
        expect(svc.savedKey, isNull);
        expect(svc.savedTitle, isNull);

        // Re-unlock and receive the exact same done status -> must NOT re-download.
        storedPassword = _adminPass;
        _enableAdminRole();
        expect(await svc.refreshStatus(), isTrue);
        await svc.waitForPendingDownloadForTest();
        expect(downloadAttempts, 1);
        expect(svc.downloadState, ServerCaptureDownloadState.saved);
        expect(svc.savedKey, publishedKey);

        // Failure racing with lock() must still NOT record the key.
        currentKey = failedKey;
        saveStarted = Completer<void>();
        saveResult = Completer<({String status, String? uri})>();
        expect(await svc.refreshStatus(), isTrue);
        await saveStarted.future;
        expect(downloadAttempts, 2);

        expect(await LiveRelay.lock(), isTrue);
        saveResult.complete((status: 'error', uri: null));
        await svc.waitForPendingDownloadForTest();

        expect(
          prefs.getString(kServerCaptureDownloadedKeysPref),
          isNot(contains(failedKey)),
        );
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });

  group('5.26.225 ServerCaptureCard UX & responsiveness', () {
    testWidgets('renders only for admin, handles stop confirm dialog, opens library, and has zero overflow at 320dp 2.0x',
        (tester) async {
      final now = DateTime.utc(2026, 12, 31, 2, 0, 0);
      LiveRelay.now = () => now;
      var serverState = _statusJson(state: 'idle');
      var stopCalled = 0;

      final client = MockClient((req) async {
        if (req.url.path == '/v1/rec/start') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          serverState = _statusJson(
            kind: body['kind'] as String,
            state: 'recording',
            startedAt: now.millisecondsSinceEpoch - 3661000,
          );
          return http.Response(jsonEncode(serverState), 200);
        }
        if (req.url.path == '/v1/rec/stop') {
          stopCalled++;
          serverState = _statusJson(
            kind: serverState['kind'] as String,
            state: 'done',
            durSec: 3661,
            key: 'rec/20261231-1100.mp4',
          );
          return http.Response(jsonEncode(serverState), 200);
        }
        return http.Response(jsonEncode(serverState), 200);
      });

      final svc = ServerCaptureService(
        client: client,
        passwordLoader: () async => _adminPass,
        downloadSaver: ({required key, required kind, required title}) async =>
            (status: 'ok', uri: 'content://media/external/video/media/42'),
        existingNamesLoader: (_) async => const [],
        now: () => now,
      );
      addTearDown(svc.dispose);

      var libraryOpened = false;
      openSavedLibraryTab222 = () => libraryOpened = true;

      for (final scale in [1.35, 2.0]) {
        tester.view.physicalSize = const Size(320, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MaterialApp(
            theme: LogosTheme.build(Brightness.light),
            home: MediaQuery(
              data: MediaQueryData(
                size: const Size(320, 800),
                textScaler: TextScaler.linear(scale),
              ),
              child: Scaffold(
                body: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [ServerCaptureCard(service: svc)],
                ),
              ),
            ),
          ),
        );
        await _settle(tester);

        // Non-admin sees nothing.
        if (scale == 1.35) {
          expect(find.byKey(const ValueKey('server-capture-card')), findsNothing);
          _enableAdminRole();
          await _settle(tester);
        }

        expect(find.byKey(const ValueKey('server-capture-card')), findsOneWidget);
        expect(find.text('서버 녹음 시작'), findsOneWidget);
        expect(find.text('서버 녹화 시작'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'idle overflow at scale=$scale');

        if (scale == 2.0) {
          // Verify start video -> recording -> stop confirm cancel -> stop confirm -> done -> open library.
          await tester.tap(find.byKey(const ValueKey('server-capture-start-video')));
          await _settle(tester);
          expect(find.text('녹화 중 · 01:01:01'), findsOneWidget);
          final clockWidget = tester.widget<Text>(
            find.byKey(const ValueKey('server-capture-recording-clock')),
          );
          expect(
            clockWidget.style?.fontFeatures,
            contains(const FontFeature.tabularFigures()),
          );
          expect(find.text('방송이 끝나면 3분 뒤 자동으로 멈춰요 · 최대 4시간'), findsOneWidget);
          expect(find.text('서버 녹화 끝'), findsOneWidget);
          expect(tester.takeException(), isNull, reason: 'recording overflow at 2.0x');

          // Tap stop -> confirmation dialog -> cancel keeps recording.
          await tester.tap(find.byKey(const ValueKey('server-capture-stop-btn')));
          await _settle(tester);
          expect(find.byKey(const ValueKey('server-capture-stop-dialog')), findsOneWidget);
          await tester.tap(find.byKey(const ValueKey('server-capture-stop-cancel')));
          await _settle(tester);
          expect(stopCalled, 0);
          expect(svc.status.state, ServerCaptureState.recording);

          // Tap stop -> confirm -> done + auto-download -> 보관함 열기.
          await tester.tap(find.byKey(const ValueKey('server-capture-stop-btn')));
          await _settle(tester);
          await tester.tap(find.byKey(const ValueKey('server-capture-stop-confirm')));
          await _settle(tester);
          await svc.waitForPendingDownloadForTest();
          await _settle(tester);

          expect(stopCalled, 1);
          expect(find.text('✓ 저장 완료 · 01:01:01'), findsOneWidget);
          expect(find.text('보관함에 받아 뒀어요'), findsOneWidget);
          expect(tester.takeException(), isNull, reason: 'done overflow at 2.0x');

          // Verify zero sensitive info leaked into rendered text.
          final rendered = find
              .byType(Text)
              .evaluate()
              .map((e) => (e.widget as Text).data ?? '')
              .join('\n');
          expect(rendered, isNot(contains(_adminPass)));
          expect(rendered, isNot(contains(_streamUrl)));
          expect(rendered, isNot(contains('rec/20261231')));

          await tester.ensureVisible(
            find.byKey(const ValueKey('server-capture-open-library')),
          );
          await tester.tap(find.byKey(const ValueKey('server-capture-open-library')));
          await _settle(tester);
          expect(libraryOpened, isTrue);
          expect(
            LibraryShortcut218.instance.takeSaved(),
            'content://media/external/video/media/42',
          );
        }
      }
      await tester.pumpWidget(const SizedBox());
    }, variant: _android);

    testWidgets('PlayerScreen and LiveScreen share ServerCaptureService.instance for church live',
        (tester) async {
      tester.view.physicalSize = const Size(412, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      _enableAdminRole();
      final client = MockClient((req) async {
        if (req.url.toString().contains('liveurl.php')) {
          return http.Response(
            jsonEncode({'liveflag': 'Y', 'url': _streamUrl, 'livebr': ''}),
            200,
          );
        }
        if (req.url.path == '/v1/rec/status') {
          return http.Response(
            jsonEncode(_statusJson(kind: 'audio', state: 'recording', startedAt: 1000)),
            200,
          );
        }
        return http.Response('[]', 200);
      });

      ServerCaptureService.instance.configureForTest(
        client: client,
        passwordLoader: () async => _adminPass,
      );
      final store = LocalStore(await SharedPreferences.getInstance());
      final state = AppState(
        store: store,
        api: ChurchApi(client: client),
        guideApi: ChurchGuideApi(client: client),
        playback: PlaybackController(store: store, enableVideoPlugin: false),
      );
      addTearDown(state.dispose);

      // Mount LiveScreen -> shows shared ServerCaptureCard.
      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: MaterialApp(
            theme: LogosTheme.build(Brightness.light),
            home: const LiveScreen(),
          ),
        ),
      );
      await _settle(tester);
      expect(find.byKey(const ValueKey('live-server-capture-card')), findsOneWidget);
      expect(find.textContaining('녹음 중'), findsOneWidget);

      // Mount PlayerScreen in church live -> shows the exact same active recording state.
      await state.playback.open(
        const VideoItem(
          title: '연세중앙교회 생방송',
          date: '',
          url: _streamUrl,
          category: '생방송',
        ),
        isLive: true,
        liveAudioSource: LiveAudioSource.church,
      );
      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: MaterialApp(
            theme: LogosTheme.build(Brightness.light),
            home: const PlayerScreen(),
          ),
        ),
      );
      await _settle(tester);
      expect(find.byKey(const ValueKey('player-server-capture-card')), findsOneWidget);
      expect(find.textContaining('녹음 중'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
    }, variant: _android);
  });
}
