import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/screens/home_screen.dart';
import 'package:logosbox_app/screens/live_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/bug_report_service.dart';
import 'package:logosbox_app/services/live_relay.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/services/server_capture_service.dart';
import 'package:logosbox_app/services/universal_preferences.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:logosbox_app/widgets/sanctuary_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _stream = 'https://relay.example.test/live/playlist.m3u8';
const _variant = 'https://relay.example.test/live/chunk.m3u8';
const _official = 'https://official.example.test/live/playlist.m3u8';
const _password = ' secret-pass ';
const _channel = MethodChannel('com.church.logosbox/native_engine');
const _card = ValueKey('live-status-card');
const _title = ValueKey('live-title-unlock');

class _Env {
  String flag = 'N';
  String? stored;
  int workerStatus = 200;
  bool isAdmin = false;
  bool networkError = false;
  bool streamEnded = false;
  final requests = <http.Request>[];
  final captures = <Map<dynamic, dynamic>>[];
  DateTime time = DateTime(2026, 12, 31, 10);
  late ChurchApi api;
  late MockClient client;
  late AppState state;

  _Env({
    bool unlocked = false,
    Future<void>? variantProbeGate,
    Future<void> Function()? beforeOfficialCheck,
  }) {
    if (unlocked) stored = _password;
    client = MockClient((req) async {
      requests.add(req);
      final u = req.url.toString();
      if (u.contains('liveurl.php')) {
        final flag = this.flag;
        if (beforeOfficialCheck != null) await beforeOfficialCheck();
        return http.Response(
          jsonEncode({
            'liveflag': flag,
            'url': flag == 'Y' ? _official : '',
            'livebr': '',
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (u == kLiveRelayEndpoint) {
        if (networkError) throw http.ClientException('offline');
        if (workerStatus != 200) return http.Response('', workerStatus);
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        if (req.method != 'POST' || body['p'] != _password) {
          return http.Response('', 403);
        }
        return http.Response(
          jsonEncode({
            'v': 1,
            's': base64.encode(utf8.encode(_stream)),
            if (isAdmin) 'a': 1,
          }),
          200,
        );
      }
      if (u.endsWith('/v1/rec/status')) {
        return http.Response(
          jsonEncode({'ok': true, 'kind': 'audio', 'state': 'idle', 'stopRequested': false}),
          200,
        );
      }
      if (u == _stream) {
        return http.Response(
          '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1200000\nchunk.m3u8\n',
          200,
        );
      }
      if (u == _variant) {
        if (variantProbeGate != null) await variantProbeGate;
        return http.Response(
          '#EXTM3U\n#EXTINF:6.0,\nseg.ts\n${streamEnded ? '#EXT-X-ENDLIST\n' : ''}',
          200,
        );
      }
      return http.Response('Not found', 404);
    });
    api = ChurchApi(client: client);
  }

  int get workerCalls =>
      requests.where((r) => r.url.toString() == kLiveRelayEndpoint).length;

  void install() {
    LiveRelay.now = () => time;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
      switch (call.method) {
        case 'liveRelayGetPassword':
          return stored;
        case 'liveRelaySavePassword':
          stored = (call.arguments as Map)['password'] as String;
          return true;
        case 'liveRelayDeletePassword':
          stored = null;
          return true;
        case 'getCapabilities':
          return {'platform': 'android', 'sdkInt': 34};
        case 'liveCaptureCommand':
          captures.add(Map<dynamic, dynamic>.from(call.arguments as Map));
          return 'starting';
        case 'liveCaptureStatus':
          return <String, dynamic>{};
      }
      return null;
    });
  }
}

final _android = TargetPlatformVariant.only(TargetPlatform.android);

void androidTest(String name, Future<void> Function() body) {
  test(name, () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await body();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<_Env> _mount(
  WidgetTester tester, {
  bool unlocked = false,
  String flag = 'N',
  bool capture = false,
  bool isAdmin = false,
}) async {
  tester.view.physicalSize = const Size(1000, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final e = _Env(unlocked: unlocked)
    ..flag = flag
    ..isAdmin = isAdmin;
  e.install();
  final store = LocalStore(await SharedPreferences.getInstance());
  e.state = AppState(
    store: store,
    api: e.api,
    guideApi: ChurchGuideApi(client: e.client),
    playback: PlaybackController(store: store, enableVideoPlugin: false),
  );
  if (capture) await e.state.initCapabilities();
  await tester.pumpWidget(
    AppStateScope(
      state: e.state,
      child: MaterialApp(
        theme: LogosTheme.build(Brightness.light),
        home: const LiveScreen(),
      ),
    ),
  );
  await _settle(tester);
  return e;
}

Future<void> _press(WidgetTester tester, _Env e, int count) async {
  for (var i = 0; i < count; i++) {
    await tester.tap(find.byKey(_title));
    await tester.pump(const Duration(milliseconds: 100));
    e.time = e.time.add(const Duration(milliseconds: 300));
  }
  await _settle(tester);
}

String _cardText(WidgetTester tester) {
  final texts = find.descendant(
    of: find.byKey(_card),
    matching: find.text('연세중앙교회 생방송 송출 중'),
  );
  if (texts.evaluate().isNotEmpty) return '연세중앙교회 생방송 송출 중';
  return find
      .descendant(of: find.byKey(_card), matching: find.byType(Text))
      .evaluate()
      .map((e) => (e.widget as Text).data)
      .whereType<String>()
      .firstWhere((t) => t.contains('자동 확인해'));
}

Future<void> _submit(WidgetTester tester, String password) async {
  await tester.enterText(
    find.byKey(const ValueKey('live-unlock-password')),
    password,
  );
  await tester.tap(find.byKey(const ValueKey('live-unlock-confirm')));
  await _settle(tester);
}

Future<void> _refresh(WidgetTester tester) async {
  await tester.tap(find.text('지금 방송 확인'));
  await _settle(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    UniversalPreferences.dataSaver.value = false;
    LiveRelay.resetForTest();
    ServerCaptureService.instance.resetForTest();
    ErrorRingBuffer.instance.clear();
    CurrentScreenTracker.setTab(1);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
    LiveRelay.resetForTest();
    ServerCaptureService.instance.resetForTest();
    UniversalPreferences.dataSaver.value = false;
  });

  group('password entry', () {
    testWidgets('9 taps on the header title show no feedback or dialog; 10 open password dialog',
        (tester) async {
      final e = await _mount(tester);
      final haptics = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'HapticFeedback.vibrate') haptics.add(call.method);
          return null;
        },
      );
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      final before = find
          .descendant(of: find.byKey(_card), matching: find.byType(Text))
          .evaluate()
          .map((e) => (e.widget as Text).data)
          .toList();
      final card = tester.widget<SanctuaryCard>(find.byKey(_card));
      expect(card.onTap, isNull);
      final title = find.byKey(_title);
      expect(title, findsOneWidget);
      expect(
        find.ancestor(of: title, matching: find.byType(InkWell)),
        findsNothing,
      );
      expect(
        find.ancestor(of: title, matching: find.byType(GestureDetector)),
        findsOneWidget,
      );

      await _press(tester, e, 9);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text('방송 대기'), findsOneWidget);
      expect(e.workerCalls, 0);
      expect(haptics, isEmpty);
      expect(
        find.descendant(of: find.byKey(_card), matching: find.byType(Text))
            .evaluate()
            .map((e) => (e.widget as Text).data)
            .toList(),
        before,
      );

      await _press(tester, e, 1);
      expect(find.byType(AlertDialog), findsOneWidget);
      final field = tester.widget<TextField>(
        find.byKey(const ValueKey('live-unlock-password')),
      );
      expect(field.obscureText, isTrue);
      expect(find.text('확인'), findsOneWidget);
      expect(find.text('취소'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }, variant: _android);

    testWidgets('counter resets after a 1.1 second gap and when leaving the tab',
        (tester) async {
      final e = await _mount(tester);
      await _press(tester, e, 9);
      // _press already advanced 300 ms after the ninth tap.
      e.time = e.time.add(const Duration(milliseconds: 800));
      await _press(tester, e, 1);
      expect(find.byType(AlertDialog), findsNothing);

      await _press(tester, e, 8);
      CurrentScreenTracker.setTab(0);
      CurrentScreenTracker.setTab(1);
      await _press(tester, e, 1);
      expect(find.byType(AlertDialog), findsNothing);

      await _press(tester, e, 9);
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }, variant: _android);

    testWidgets('taps exactly one second apart still open the dialog',
        (tester) async {
      final e = await _mount(tester);
      for (var i = 0; i < 10; i++) {
        await tester.tap(find.byKey(_title));
        await tester.pump();
        if (i < 9) expect(find.byType(AlertDialog), findsNothing);
        e.time = e.time.add(const Duration(milliseconds: 1000));
      }
      await _settle(tester);
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }, variant: _android);

    testWidgets('long presses do nothing on locked or unlocked devices',
        (tester) async {
      for (final unlocked in [false, true]) {
        await _mount(tester, unlocked: unlocked);
        for (var i = 0; i < 10; i++) {
          await tester.longPress(find.byKey(_title));
          await tester.pump(const Duration(milliseconds: 100));
        }
        await _settle(tester);
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text('잠금 다시 걸기'), findsNothing);
        expect(find.byType(SnackBar), findsNothing);
        await tester.pumpWidget(const SizedBox());
        LiveRelay.resetForTest();
      }
    }, variant: _android);

    testWidgets('429 shows retry message, disables confirm for 10 minutes, and is not a wrong attempt',
        (tester) async {
      final e = await _mount(tester);
      await _press(tester, e, 10);
      for (var i = 0; i < 4; i++) {
        await _submit(tester, 'wrong');
      }
      e.workerStatus = 429;
      await _submit(tester, _password);
      expect(find.text('잠시 후 다시 해 주세요'), findsOneWidget);
      expect(find.text('비밀번호가 맞지 않아요'), findsNothing);
      FilledButton confirm() => tester.widget<FilledButton>(
            find.byKey(const ValueKey('live-unlock-confirm')),
          );
      expect(confirm().onPressed, isNull);
      expect(LiveRelay.blocked, isFalse);
      final calls = e.workerCalls;
      await tester.tap(find.byKey(const ValueKey('live-unlock-confirm')));
      await _settle(tester);
      expect(e.workerCalls, calls);

      e.time = e.time.add(const Duration(minutes: 9, seconds: 59));
      await tester.pump(const Duration(minutes: 9, seconds: 59));
      expect(confirm().onPressed, isNull);

      e.time = e.time.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(confirm().onPressed, isNotNull);

      // The four earlier wrong passwords remain; a fifth still locks.
      e.workerStatus = 200;
      await _submit(tester, 'wrong');
      expect(LiveRelay.blocked, isTrue);
      await tester.pumpWidget(const SizedBox());
    }, variant: _android);

    testWidgets('429 during background checks keeps the unlocked device',
        (tester) async {
      final e = await _mount(tester, unlocked: true);
      e.workerStatus = 429;
      await _refresh(tester);
      expect(e.stored, _password);
      expect(await LiveRelay.loadPassword(), _password);
      expect(LiveRelay.rateLimited, isFalse);
      e.workerStatus = 200;
      await _refresh(tester);
      expect(find.text('방송 중'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }, variant: _android);

    testWidgets('403 does not unlock and shows only the wrong-password message',
        (tester) async {
      final e = await _mount(tester);
      await _press(tester, e, 10);
      await _submit(tester, 'wrong');
      expect(e.stored, isNull);
      expect(find.text('비밀번호가 맞지 않아요'), findsOneWidget);
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text('취소'));
      await _settle(tester);
      expect(find.text('방송 대기'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }, variant: _android);

    testWidgets('200 unlocks, persists password, and shows normal live after reload',
        (tester) async {
      final e = await _mount(tester);
      await _press(tester, e, 10);
      await _submit(tester, _password);
      expect(e.stored, _password);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('방송 중'), findsOneWidget);

      final post = e.requests.firstWhere(
        (r) => r.url.toString() == kLiveRelayEndpoint,
      );
      expect(post.method, 'POST');
      expect(jsonDecode(post.body), {'p': _password});
      final prefs = await SharedPreferences.getInstance();
      for (final key in prefs.getKeys()) {
        final value = prefs.get(key).toString();
        expect(value.contains(_stream), isFalse);
        expect(value.contains(_password), isFalse);
      }

      // Simulate an app restart: memory is cleared, secure storage remains.
      LiveRelay.resetForTest();
      expect(await LiveRelay.loadPassword(), _password);
      await tester.pumpWidget(const SizedBox());
    }, variant: _android);

    testWidgets('five wrong passwords block input for one minute', (tester) async {
      final e = await _mount(tester);
      await _press(tester, e, 10);
      for (var i = 0; i < 5; i++) {
        await _submit(tester, 'wrong');
      }
      expect(e.workerCalls, 5);
      expect(LiveRelay.blocked, isTrue);
      expect(find.text('비밀번호가 맞지 않아요'), findsOneWidget);
      final confirm = tester.widget<FilledButton>(
        find.byKey(const ValueKey('live-unlock-confirm')),
      );
      expect(confirm.onPressed, isNull);
      await tester.tap(find.text('취소'));
      await _settle(tester);

      await _press(tester, e, 10);
      expect(find.byType(AlertDialog), findsNothing);
      expect(await e.api.unlockLiveRelay(_password), LiveRelayUnlockResult.wrong);
      expect(e.workerCalls, 5);
      expect(e.stored, isNull);

      e.time = e.time.add(const Duration(seconds: 56));
      expect(LiveRelay.blocked, isTrue);
      e.time = e.time.add(const Duration(seconds: 1));
      expect(LiveRelay.blocked, isFalse);
      await _press(tester, e, 10);
      expect(find.byType(AlertDialog), findsOneWidget);
      await _submit(tester, _password);
      expect(e.stored, _password);
      await tester.pumpWidget(const SizedBox());
    }, variant: _android);

    androidTest('wrong attempts and lockout persist across app restarts', () async {
      final e = _Env()..install();
      for (var i = 0; i < 4; i++) {
        await e.api.unlockLiveRelay('wrong');
      }
      expect(LiveRelay.blocked, isFalse);
      await LiveRelay.simulateRestartForTest();
      await LiveRelay.loadLockout();
      expect(LiveRelay.blocked, isFalse);

      await e.api.unlockLiveRelay('wrong');
      expect(LiveRelay.blocked, isTrue);
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(LiveRelay.lockoutKey)!;
      expect(jsonDecode(saved)['wrong'], 5);
      expect(saved.contains(_password), isFalse);

      await LiveRelay.simulateRestartForTest();
      final calls = e.workerCalls;
      expect(await e.api.unlockLiveRelay(_password), LiveRelayUnlockResult.wrong);
      expect(e.workerCalls, calls);
      expect(LiveRelay.blocked, isTrue);

      e.time = e.time.add(const Duration(seconds: 61));
      await LiveRelay.simulateRestartForTest();
      expect(await e.api.unlockLiveRelay(_password), LiveRelayUnlockResult.unlocked);
      expect(LiveRelay.blocked, isFalse);
    });

    testWidgets('restart while locked out does not open the password dialog',
        (tester) async {
      final e = await _mount(tester);
      await _press(tester, e, 10);
      for (var i = 0; i < 5; i++) {
        await _submit(tester, 'wrong');
      }
      await tester.pumpWidget(const SizedBox());
      await LiveRelay.simulateRestartForTest();

      // Recreate the screen as after an app restart.
      LiveRelay.now = () => e.time;
      await tester.pumpWidget(
        AppStateScope(
          state: e.state,
          child: MaterialApp(
            theme: LogosTheme.build(Brightness.light),
            home: const LiveScreen(),
          ),
        ),
      );
      await _settle(tester);
      await _press(tester, e, 10);
      expect(find.byType(AlertDialog), findsNothing);
      expect(LiveRelay.blocked, isTrue);
      await tester.pumpWidget(const SizedBox());
    }, variant: _android);

    testWidgets('unlocked device can relock on the waiting card', (tester) async {
      final e = await _mount(tester, unlocked: true);
      expect(find.text('방송 중'), findsOneWidget);
      e.streamEnded = true;
      await _refresh(tester);
      expect(find.text('방송 대기'), findsOneWidget);
      await _press(tester, e, 10);
      expect(find.text('잠금 다시 걸기'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      await tester.tap(find.text('잠금 다시 걸기'));
      await _settle(tester);
      expect(e.stored, isNull);
      expect(find.text('방송 대기'), findsOneWidget);
      expect(find.text('생방송 보기'), findsNothing);

      LiveRelay.resetForTest();
      LiveRelay.now = () => e.time;
      expect(await LiveRelay.loadPassword(), isNull);
      await _press(tester, e, 10);
      expect(find.byKey(const ValueKey('live-unlock-password')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }, variant: _android);

    testWidgets('5.26.225: unlocked device can relock directly on hidden live card (10 taps)',
        (tester) async {
      final e = await _mount(tester, unlocked: true, flag: 'N', isAdmin: true);
      expect(find.text('방송 중'), findsOneWidget);
      expect(LiveRelay.isAdmin, isTrue);

      await _press(tester, e, 10);
      expect(find.text('잠금 다시 걸기'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);

      await tester.tap(find.text('잠금 다시 걸기'));
      await _settle(tester);
      expect(e.stored, isNull);
      expect(LiveRelay.isAdmin, isFalse);
      expect(find.text('방송 대기'), findsOneWidget);
      expect(find.text('생방송 보기'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }, variant: _android);

    androidTest('5.26.225: 429 10-minute lockout persists across restarts, clamps clock rollback, and clears on expiry',
        () async {
      final e = _Env()..install();
      e.workerStatus = 429;
      expect(await e.api.unlockLiveRelay(_password), LiveRelayUnlockResult.rateLimited);
      expect(LiveRelay.rateLimited, isTrue);

      final prefs = await SharedPreferences.getInstance();
      final savedRaw = prefs.getString(LiveRelay.lockoutKey)!;
      final savedMap = jsonDecode(savedRaw) as Map<String, dynamic>;
      expect(savedMap['rateUntil'], isA<int>());
      expect(savedRaw.contains(_password), isFalse);

      // Simulate restart while still within 10 minutes.
      await LiveRelay.simulateRestartForTest();
      final calls = e.workerCalls;
      expect(await e.api.unlockLiveRelay(_password), LiveRelayUnlockResult.rateLimited);
      expect(e.workerCalls, calls);
      expect(LiveRelay.rateLimited, isTrue);

      // Simulate backward clock jump: remaining time is clamped to at most 10 minutes.
      e.time = e.time.subtract(const Duration(hours: 2));
      await LiveRelay.simulateRestartForTest();
      await LiveRelay.loadLockout();
      expect(LiveRelay.rateLimited, isTrue);
      expect(LiveRelay.rateLimitRemaining, lessThanOrEqualTo(const Duration(minutes: 10)));

      // Advance past 10 minutes -> lockout clears and persists null rateUntil.
      e.time = e.time.add(const Duration(minutes: 10, seconds: 1));
      expect(LiveRelay.rateLimited, isFalse);
      await LiveRelay.simulateRestartForTest();
      final clearedMap =
          jsonDecode(prefs.getString(LiveRelay.lockoutKey)!) as Map<String, dynamic>;
      expect(clearedMap['rateUntil'], isNull);

      e.workerStatus = 200;
      expect(await e.api.unlockLiveRelay(_password), LiveRelayUnlockResult.unlocked);
    });

    testWidgets('5.26.225: a=1 detects admin role during official live restart and lock clears admin',
        (tester) async {
      await _mount(tester, unlocked: true, flag: 'Y', isAdmin: true);
      expect(find.text('방송 중'), findsOneWidget);
      expect(LiveRelay.isAdmin, isTrue);
      expect(find.byKey(const ValueKey('server-capture-card')), findsOneWidget);

      await LiveRelay.lock();
      await _settle(tester);
      expect(LiveRelay.isAdmin, isFalse);
      expect(find.byKey(const ValueKey('server-capture-card')), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }, variant: _android);
  });

  group('live tab', () {
    testWidgets('locked device with N stays waiting and does not contact Worker',
        (tester) async {
      final e = await _mount(tester);
      expect(find.text('방송 대기'), findsOneWidget);
      expect(find.text('생방송 보기'), findsNothing);
      expect(e.workerCalls, 0);
      await tester.pumpWidget(const SizedBox());
    }, variant: _android);

    testWidgets('unlocked device with N and live stream gets normal live without auto playback',
        (tester) async {
      final e = await _mount(tester, unlocked: true, capture: true);
      expect(find.text('방송 중'), findsOneWidget);
      expect(find.text('생방송 보기'), findsOneWidget);
      expect(find.text('듣기 모드'), findsOneWidget);
      expect(find.text('YBS 방송 중'), findsNothing);
      expect(find.text('방송 화면 보기'), findsNothing);
      expect((await e.api.fetchLiveStatus()).open, isFalse);
      expect(e.state.playback.hasSession, isFalse);

      await tester.pump(const Duration(seconds: 125));
      await _settle(tester);
      expect(e.state.playback.hasSession, isFalse);
      expect(find.text('방송 중'), findsOneWidget);

      await tester.tap(find.text('생방송 보기'));
      await _settle(tester);
      expect(e.state.playback.currentVideo?.url, _stream);
      expect(LiveRelay.isHiddenVideo(e.state.playback.currentVideo), isTrue);
      await tester.pumpWidget(const SizedBox());
    }, variant: _android);

    testWidgets('Y plays official live; locked never contacts Worker, unlocked checks role once',
        (tester) async {
      for (final unlocked in [false, true]) {
        final e = await _mount(tester, unlocked: unlocked, flag: 'Y');
        expect(find.text('방송 중'), findsOneWidget);
        expect(e.workerCalls, unlocked ? 1 : 0);
        if (unlocked) {
          await _refresh(tester);
          expect(e.workerCalls, 1);
        }
        final status = await e.api.fetchLiveStatus();
        expect(status.open, isTrue);
        expect(status.url, _official);
        await tester.pumpWidget(const SizedBox());
        LiveRelay.resetForTest();
      }
    }, variant: _android);

    testWidgets('5.26.229: during official live, 10 title taps open dialog when locked and relock sheet when unlocked',
        (tester) async {
      for (final unlocked in [false, true]) {
        final e = await _mount(tester, flag: 'Y', unlocked: unlocked);
        expect(find.text('방송 중'), findsOneWidget);
        expect(find.text('연세중앙교회 생방송 송출 중'), findsOneWidget);
        await _press(tester, e, 10);
        expect(e.stored, unlocked ? _password : isNull);
        if (unlocked) {
          expect(find.text('잠금 다시 걸기'), findsOneWidget);
          expect(find.byType(AlertDialog), findsNothing);
        } else {
          expect(
            find.byKey(const ValueKey('live-unlock-password')),
            findsOneWidget,
          );
        }
        await tester.pumpWidget(const SizedBox());
        LiveRelay.resetForTest();
      }
    }, variant: _android);

    testWidgets('5.26.229: 10 taps on the status card no longer open anything',
        (tester) async {
      for (final flag in ['N', 'Y']) {
        for (final unlocked in [false, true]) {
          await _mount(tester, flag: flag, unlocked: unlocked);
          for (var i = 0; i < 10; i++) {
            await tester.tap(find.text(_cardText(tester)));
            await tester.pump(const Duration(milliseconds: 100));
          }
          await _settle(tester);
          expect(find.byType(AlertDialog), findsNothing);
          expect(find.text('잠금 다시 걸기'), findsNothing);
          await tester.pumpWidget(const SizedBox());
          LiveRelay.resetForTest();
        }
      }
    }, variant: _android);

    testWidgets('10 taps on the N waiting header title open dialog with or without a live stream',
        (tester) async {
      for (final ended in [false, true]) {
        final e = await _mount(tester, flag: 'N');
        e.streamEnded = ended;
        await _refresh(tester);
        expect(find.text('방송 대기'), findsOneWidget);
        await _press(tester, e, 10);
        expect(
          find.byKey(const ValueKey('live-unlock-password')),
          findsOneWidget,
        );
        await tester.pumpWidget(const SizedBox());
        LiveRelay.resetForTest();
      }
    }, variant: _android);

    testWidgets('later 403 clears stored password and silently returns to waiting',
        (tester) async {
      final e = await _mount(tester, unlocked: true);
      expect(find.text('방송 중'), findsOneWidget);
      e.workerStatus = 403;
      await _refresh(tester);
      expect(e.stored, isNull);
      expect(find.text('방송 대기'), findsOneWidget);
      expect(find.text('비밀번호가 맞지 않아요'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      LiveRelay.resetForTest();
      expect(await LiveRelay.loadPassword(), isNull);
      await tester.pumpWidget(const SizedBox());
    }, variant: _android);

    testWidgets('network errors and 5xx hide fallback but keep stored password',
        (tester) async {
      final e = await _mount(tester, unlocked: true);
      expect(find.text('방송 중'), findsOneWidget);

      e.networkError = true;
      await _refresh(tester);
      expect(e.stored, _password);
      expect(find.text('방송 대기'), findsOneWidget);

      e.networkError = false;
      e.workerStatus = 503;
      await _refresh(tester);
      expect(e.stored, _password);
      expect(find.text('방송 대기'), findsOneWidget);

      e.workerStatus = 200;
      await _refresh(tester);
      expect(find.text('방송 중'), findsOneWidget);
      expect(e.stored, _password);
      await tester.pumpWidget(const SizedBox());
    }, variant: _android);

    testWidgets('manual live-tab capture passes relay URL only for unlocked fallback',
        (tester) async {
      for (final flag in ['N', 'Y']) {
        final e = await _mount(tester, unlocked: true, flag: flag, capture: true);
        final button = find.text('라이브 녹음');
        await tester.ensureVisible(button);
        await tester.tap(button);
        await _settle(tester);
        expect(e.captures, hasLength(1));
        if (flag == 'N') {
          expect(e.captures.single['relayUrl'], _stream);
        } else {
          expect(e.captures.single.containsKey('relayUrl'), isFalse);
        }
        await tester.pumpWidget(const SizedBox());
        LiveRelay.resetForTest();
      }
    }, variant: _android);

    androidTest('ended stream and data saver make fallback unavailable', () async {
      final e = _Env(unlocked: true)..install();
      e.streamEnded = true;
      var status = await e.api.fetchLiveStatus();
      expect(await e.api.fetchUnlockedLive(status), isNull);

      e.streamEnded = false;
      UniversalPreferences.dataSaver.value = true;
      final before = e.workerCalls;
      status = await e.api.fetchLiveStatus();
      expect(await e.api.fetchUnlockedLive(status), isNull);
      expect(e.workerCalls, before);
    });

    test('config accepts only https HLS URLs', () {
      String cfg(String url) =>
          jsonEncode({'v': 1, 's': base64.encode(utf8.encode(url))});
      expect(LiveRelay.decodeConfig(cfg(_stream)), _stream);
      expect(LiveRelay.decodeConfig(cfg('http://relay.example.test/a.m3u8')), isNull);
      expect(LiveRelay.decodeConfig(cfg('https://relay.example.test/a.mp4')), isNull);
      expect(LiveRelay.decodeConfig('not json'), isNull);
      expect(LiveRelay.decodeConfig('{"v":1,"s":"%%%"}'), isNull);
    });
  });

  group('privacy', () {
    androidTest('redacts runtime stream, encoded config, and password', () async {
      final e = _Env(unlocked: true)..install();
      expect(await LiveRelay.fetchUrl(e.client), _stream);
      final encoded = base64.encode(utf8.encode(_stream));
      final input = ['error', _stream, 'next', _variant, encoded, _password, 'end'].join(' ');
      final out = redactSensitive(input);
      expect(out, isNot(contains('relay.example.test')));
      expect(out, isNot(contains(encoded)));
      expect(out, isNot(contains(_password)));
      expect(out, contains('next'));
      expect(out, contains('end'));

      final report = await BugReportService().buildReport(description: input);
      expect(jsonEncode(report), isNot(contains('relay.example.test')));
      expect(LiveRelay.shareText('생방송', _stream), '생방송');
      expect(LiveRelay.shareText('생방송', _official), '생방송\n$_official');
    });

    test('no hardcoded relay host in app sources and capture requires Dart URL', () {
      final needle = ['n', 'live'].join();
      final dirs = [
        Directory('lib'),
        Directory('android/app/src/main'),
        Directory('ios'),
        Directory('test'),
        Directory('../church-tv-mod/src'),
      ];
      final hits = <String>[];
      for (final dir in dirs) {
        if (!dir.existsSync()) continue;
        for (final f in dir.listSync(recursive: true, followLinks: false)) {
          if (f is! File) continue;
          final ext = f.path.split('.').last.toLowerCase();
          if (!const {'dart', 'kt', 'java', 'xml', 'json', 'swift', 'plist', 'properties', 'gradle', 'kts'}.contains(ext)) {
            continue;
          }
          final text = f.readAsStringSync();
          if (text.contains(needle)) hits.add(f.path);
        }
      }
      expect(hits, isEmpty);

      final svc = File(
        'android/app/src/main/kotlin/com/church/logosbox/logosbox_app/LiveCaptureService.kt',
      ).readAsStringSync();
      expect(svc, contains('val relay = track.relayUrl'));
      expect(svc, contains('RecordingEventNaming.buildEventTitle'));
      final control = File('lib/widgets/live_capture_control.dart').readAsStringSync();
      expect(control, contains("'relayUrl': ?relayUrl"));
    });
  });

  group('home screen', () {
    Future<_Env> mountHome(
      WidgetTester tester, {
      required bool unlocked,
      String flag = 'N',
      Future<void>? variantProbeGate,
      Future<void> Function()? beforeOfficialCheck,
      ValueNotifier<bool>? tabActive,
    }) async {
      tester.view.physicalSize = const Size(1000, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final e = _Env(
        unlocked: unlocked,
        variantProbeGate: variantProbeGate,
        beforeOfficialCheck: beforeOfficialCheck,
      )..flag = flag;
      e.install();
      final store = LocalStore(await SharedPreferences.getInstance());
      e.state = AppState(
        store: store,
        api: e.api,
        guideApi: ChurchGuideApi(client: e.client),
        playback: PlaybackController(store: store, enableVideoPlugin: false),
      );
      addTearDown(e.state.dispose);
      await tester.pumpWidget(
        AppStateScope(
          state: e.state,
          child: MaterialApp(
            theme: LogosTheme.build(Brightness.light),
            home: Scaffold(
              body: tabActive == null
                  ? const HomeScreen()
                  : ValueListenableBuilder<bool>(
                      valueListenable: tabActive,
                      builder: (_, active, child) => Offstage(
                        offstage: !active,
                        child: TickerMode(enabled: active, child: child!),
                      ),
                      child: const HomeScreen(),
                    ),
            ),
          ),
        ),
      );
      await _settle(tester);
      return e;
    }

    testWidgets('locked device with N stays waiting on HomeScreen and does not contact Worker',
        (tester) async {
      final e = await mountHome(tester, unlocked: false);
      expect(find.byKey(const ValueKey('home-live-waiting-bar')), findsOneWidget);
      expect(find.text('생방송 보기'), findsNothing);
      expect(e.workerCalls, 0);
      expect(e.state.playback.hasSession, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    }, variant: _android);

    testWidgets('HomeScreen checks newly unlocked live when its tab or route returns',
        (tester) async {
      final tabActive = ValueNotifier(true);
      addTearDown(tabActive.dispose);
      final e = await mountHome(tester, unlocked: false, tabActive: tabActive);
      for (final coverWithRoute in [false, true]) {
        final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
        if (coverWithRoute) {
          unawaited(navigator.push<void>(
            MaterialPageRoute<void>(builder: (_) => const Scaffold()),
          ));
        } else {
          tabActive.value = false;
        }
        await _settle(tester);
        expect(await LiveRelay.unlock(e.client, _password), LiveRelayUnlockResult.unlocked);
        final callsAfterUnlock = e.workerCalls;
        if (coverWithRoute) {
          navigator.pop();
        } else {
          tabActive.value = true;
        }
        await _settle(tester);
        expect(e.workerCalls, greaterThan(callsAfterUnlock));
        expect(find.text('생방송 보기'), findsOneWidget);
        expect(e.state.playback.hasSession, isFalse);
        expect(await LiveRelay.lock(), isTrue);
        await _settle(tester);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    }, variant: _android);

    testWidgets('a stale official check failure does not replace newer HomeScreen live',
        (tester) async {
      final firstCheck = Completer<void>();
      var checks = 0;
      final e = await mountHome(
        tester,
        unlocked: true,
        beforeOfficialCheck: () => checks++ == 0 ? firstCheck.future : Future.value(),
      );
      expect(find.text('생방송 보기'), findsNothing);
      final refresh = tester.widget<RefreshIndicator>(find.byType(RefreshIndicator));
      await refresh.onRefresh();
      await _settle(tester);
      expect(find.text('생방송 보기'), findsOneWidget);

      firstCheck.completeError(http.ClientException('stale request'));
      await _settle(tester);
      expect(find.text('생방송 보기'), findsOneWidget);
      expect(e.state.playback.hasSession, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    }, variant: _android);

    testWidgets('a late waiting response cannot replace the newer official preview',
        (tester) async {
      final firstCheck = Completer<void>();
      var checks = 0;
      final e = await mountHome(
        tester,
        unlocked: false,
        beforeOfficialCheck: () => checks++ == 0 ? firstCheck.future : Future.value(),
      );

      e.flag = 'Y';
      final refresh = tester.widget<RefreshIndicator>(find.byType(RefreshIndicator));
      await refresh.onRefresh();
      await _settle(tester);

      firstCheck.complete();
      await _settle(tester);
      expect(find.text('생방송 보기'), findsOneWidget);
      expect(e.state.playback.currentVideo?.url, _official);
      expect(e.state.playback.isMuted, isTrue);
      expect(e.workerCalls, 0);
      await tester.pumpWidget(const SizedBox.shrink());
    }, variant: _android);

    testWidgets('an official check error keeps the previous relay state until relock',
        (tester) async {
      var failCheck = false;
      final e = await mountHome(
        tester,
        unlocked: true,
        beforeOfficialCheck: () async {
          if (failCheck) throw http.ClientException('offline');
        },
      );
      expect(find.text('생방송 보기'), findsOneWidget);
      failCheck = true;
      final refresh = tester.widget<RefreshIndicator>(find.byType(RefreshIndicator));
      await refresh.onRefresh();
      await _settle(tester);
      expect(find.text('직전 확인 상태: 방송 중'), findsOneWidget);
      expect(e.state.playback.hasSession, isFalse);

      expect(await LiveRelay.lock(), isTrue);
      await _settle(tester);
      expect(find.text('직전 확인 상태: 방송 중'), findsNothing);
      expect(find.byKey(const ValueKey('home-live-waiting-bar')), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    }, variant: _android);

    for (final entry in ['듣기 모드', '미리보기', '미리보기 카드']) {
      testWidgets('HomeScreen marks relay playback from $entry', (tester) async {
        final e = await mountHome(tester, unlocked: true);
        final fromCard = entry == '미리보기 카드';
        if (fromCard) {
          await e.state.playback.open(
            const VideoItem(title: '공식 방송', date: '', url: _official),
            isLive: true,
          );
          await _settle(tester);
          expect(find.text('탭하여 실시간 예배 시청'), findsOneWidget);
          expect(find.text('방송 시작 대기'), findsNothing);
        }
        await tester.tap(fromCard
            ? find.byKey(const ValueKey('home-live-badge-text'))
            : find.text(entry));
        await _settle(tester);
        expect(e.state.playback.currentVideo?.url, _stream);
        expect(LiveRelay.isHiddenVideo(e.state.playback.currentVideo), isTrue);
        expect(e.state.playback.audioOnly, entry == '듣기 모드');
        expect(e.state.playback.isMuted, entry == '미리보기');
        await tester.pumpWidget(const SizedBox.shrink());
      }, variant: _android);
    }

    testWidgets('a delayed HLS probe cannot reopen the HomeScreen card after relock',
        (tester) async {
      final probe = Completer<void>();
      final e = await mountHome(
        tester,
        unlocked: true,
        variantProbeGate: probe.future,
      );
      expect(e.requests.any((request) => request.url.toString() == _variant), isTrue);
      expect(find.text('생방송 보기'), findsNothing);

      expect(await LiveRelay.lock(), isTrue);
      probe.complete();
      await _settle(tester);
      expect(find.byKey(const ValueKey('home-live-waiting-bar')), findsOneWidget);
      expect(find.text('생방송 보기'), findsNothing);
      expect(e.state.playback.hasSession, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    }, variant: _android);

    testWidgets('unlocked device with N promotes live card on HomeScreen without auto playback and relock restores waiting',
        (tester) async {
      final e = await mountHome(tester, unlocked: true);
      expect(e.workerCalls, greaterThanOrEqualTo(1));
      expect(find.byKey(const ValueKey('home-live-waiting-bar')), findsNothing);
      expect(find.text('생방송 보기'), findsOneWidget);
      expect(e.state.playback.hasSession, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await _settle(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _settle(tester);
      expect(e.state.playback.hasSession, isFalse);

      await tester.tap(find.text('생방송 보기'));
      await _settle(tester);
      expect(e.state.playback.currentVideo?.url, _stream);
      expect(LiveRelay.isHiddenVideo(e.state.playback.currentVideo), isTrue);

      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await _settle(tester);
      expect(await LiveRelay.lock(), isTrue);
      await _settle(tester);
      expect(e.state.playback.hasSession, isFalse);
      expect(find.byKey(const ValueKey('home-live-waiting-bar')), findsOneWidget);
      expect(find.text('생방송 보기'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    }, variant: _android);

    testWidgets('data saver blocks relay lookup and official automatic preview on HomeScreen',
        (tester) async {
      UniversalPreferences.dataSaver.value = true;
      final e = await mountHome(tester, unlocked: true);
      expect(find.byKey(const ValueKey('home-live-waiting-bar')), findsOneWidget);
      expect(find.text('생방송 보기'), findsNothing);
      expect(e.workerCalls, 0);
      expect(e.state.playback.hasSession, isFalse);

      e.flag = 'Y';
      final refresh = tester.widget<RefreshIndicator>(find.byType(RefreshIndicator));
      await refresh.onRefresh();
      await _settle(tester);
      expect(find.text('생방송 보기'), findsOneWidget);
      expect(e.workerCalls, 0);
      expect(e.state.playback.hasSession, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    }, variant: _android);
  });
}
