import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/widgets/app_guide_screen.dart';
import 'package:logosbox_app/screens/church_guide_screen.dart';
import 'package:logosbox_app/app.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/screens/settings_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/church_update_alerts.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/native_bridge.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:logosbox_app/widgets/whats_new_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

class _MemoryStore extends ChurchUpdateStore {
  ChurchUpdateState state = const ChurchUpdateState();
  final List<String> posted = [];

  @override
  Future<ChurchUpdateState> load() async => state;

  @override
  Future<void> save(ChurchUpdateState s) async => state = s;

  @override
  Future<void> notify(
    ChurchUpdateKind kind,
    String body, {
    String seq = '',
    String title = '',
  }) async {
    posted.add('${kind.key}:$body|$seq');
  }
}

class _FakeController extends VideoPlayerController {
  _FakeController(VideoItem video) : super.networkUrl(Uri.parse(video.url));

  @override
  Future<void> initialize() async {
    value = const VideoPlayerValue(
      duration: Duration.zero,
      size: Size(1280, 720),
      isInitialized: true,
    );
  }

  @override
  Future<void> play() async {
    value = value.copyWith(isPlaying: true);
  }

  @override
  Future<void> pause() async {
    value = value.copyWith(isPlaying: false);
  }

  @override
  // ignore: must_call_super
  Future<void> dispose() async {}
}

http.Response _json(Object body) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      200,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

http.Response _html(String body) => http.Response.bytes(
      utf8.encode(body),
      200,
      headers: const {'content-type': 'text/html; charset=utf-8'},
    );

String _newsHtml(List<String> ids) => ids
    .map((id) =>
        '<a href="/mc/page/subp.html?cd=YNO02&mo=_view&seq=$id&pno=1">소식 $id</a>')
    .join('\n');

String _bulletinHtml(List<String> ids) => ids
    .map((id) =>
        '<div onclick="location.href=\'/page/subp.html?cd=YN002&mo=_view&seq=$id&pno=1\'">'
        '<p class="text-overflo">주보 $id</p></div>')
    .join('\n');

/// [news] / [bulletins]: list of ids, or null to fail that request.
/// [gate] delays the guide responses until completed.
MockClient _client({
  List<String>? news = const ['1'],
  List<String>? bulletins = const ['b1'],
  Completer<void>? gate,
}) =>
    MockClient((req) async {
      final uri = req.url.toString();
      if (uri.contains('liveurl.php')) {
        return _json({
          'liveflag': 'N',
          'url': 'https://cdn.yonsei.or.kr/live.m3u8',
          'livebr': '방송 대기',
        });
      }
      if (uri.contains('cd=YNO02') || uri.contains('cd=YN002')) {
        if (gate != null) await gate.future;
        final ids = uri.contains('cd=YNO02') ? news : bulletins;
        if (ids == null) return http.Response('error', 500);
        return _html(uri.contains('cd=YNO02') ? _newsHtml(ids) : _bulletinHtml(ids));
      }
      return _json([]);
    });

class _Bridge extends NativeBridge {
  @override
  Future<NativeCapabilities> getCapabilities() async => const NativeCapabilities(
        platform: 'android',
        sdkInt: 34,
        supportsPip: true,
        supportsBackgroundRecording: true,
        supportsWearSync: true,
        engineStage: 'phase2',
      );

  @override
  Future<PlaybackSettings> getPlaybackSettings() async =>
      const PlaybackSettings(usageStatsSend: false);

  @override
  Future<String> getAppVersion() async => '5.26.205';

  @override
  Future<bool> requestNotificationPermission() async => true;
}

Future<AppState> _state({http.Client? client}) async {
  SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true});
  final store = await LocalStore.open();
  final c = client ?? _client();
  return AppState(
    store: store,
    api: ChurchApi(client: c),
    guideApi: ChurchGuideApi(client: c),
    playback: PlaybackController(
      store: store,
      controllerBuilder: (url, _) => _FakeController(url),
    ),
    nativeBridge: _Bridge(),
  );
}

Widget _app(AppState s, Widget home) => AppStateScope(
      state: s,
      child: MaterialApp(theme: LogosTheme.build(Brightness.light), home: home),
    );

ChurchUpdateItem _i(String id) => ChurchUpdateItem(id, '소식 $id');

const _channel = MethodChannel('logoson/church-updates');


Future<void> open205Settings(WidgetTester tester, AppState s) async {
  tester.view.physicalSize = const Size(420, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await s.initCapabilities();
  await tester.pumpWidget(_app(s, const SettingsScreen()));
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(find.byKey(const ValueKey('settings-notify-news')), 200);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('5.26.205 lastCheckedAtMs', () {
    test('defaults to 0 and survives copyWith / toMap / fromMap', () {
      const s = ChurchUpdateState();
      expect(s.lastCheckedAtMs, 0);
      final next = s.copyWith(lastCheckedAtMs: 1798300000000);
      expect(next.lastCheckedAtMs, 1798300000000);
      expect(next.copyWith(newsUnread: true).lastCheckedAtMs, 1798300000000);
      expect(next.withUnread(ChurchUpdateKind.news, true).lastCheckedAtMs, 1798300000000);
      expect(next.withEnabled(ChurchUpdateKind.bulletin, false).lastCheckedAtMs, 1798300000000);
      final round = ChurchUpdateState.fromMap(next.toMap());
      expect(round.lastCheckedAtMs, 1798300000000);
      expect(ChurchUpdateState.fromMap(const {}).lastCheckedAtMs, 0);
    });

    test('PrefsChurchUpdateStore persists lastCheckedAtMs', () async {
      SharedPreferences.setMockInitialValues({});
      final store = PrefsChurchUpdateStore();
      expect((await store.load()).lastCheckedAtMs, 0);
      await store.save(const ChurchUpdateState(lastCheckedAtMs: 1798300000000));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('logoson.church_updates.lastCheckedAtMs'), 1798300000000);
      expect((await store.load()).lastCheckedAtMs, 1798300000000);
    });

    test('last checked label uses 15분 and HH:mm', () {
      expect(churchUpdateLastCheckedLabel(0), '15분마다 자동 확인 · 아직 확인 전');
      final t = DateTime(2026, 12, 27, 9, 5);
      expect(
        churchUpdateLastCheckedLabel(t.millisecondsSinceEpoch),
        '15분마다 자동 확인 · 마지막 확인 09:05',
      );
    });
  });

  group('5.26.205 checkNow result', () {
    test('new posts are reported per kind and time is recorded', () async {
      final store = _MemoryStore()
        ..state = const ChurchUpdateState(newsSeen: ['1'], bulletinSeen: ['b1']);
      var news = [_i('1')];
      var bulletins = [_i('b1')];
      final alerts = ChurchUpdateAlerts(
        store: store,
        fetch: (kind) async => kind == ChurchUpdateKind.news ? news : bulletins,
      );
      final before = DateTime.now().millisecondsSinceEpoch;
      news = [_i('2'), _i('1')];
      bulletins = [_i('b2'), _i('b1')];
      final both = await alerts.checkNow();
      expect(both.newNewsCount, 1);
      expect(both.newBulletinCount, 1);
      expect(both.hadError, isFalse);
      expect(both.message, '새 교우소식·주보를 찾았어요');
      expect(store.state.lastCheckedAtMs, greaterThanOrEqualTo(before));
      expect(alerts.state.lastCheckedAtMs, store.state.lastCheckedAtMs);

      news = [_i('3'), _i('2'), _i('1')];
      final onlyNews = await alerts.checkNow();
      expect(onlyNews.message, '새 교우소식을 찾았어요');

      bulletins = [_i('b3'), _i('b2'), _i('b1')];
      final onlyBulletin = await alerts.checkNow();
      expect(onlyBulletin.newNewsCount, 0);
      expect(onlyBulletin.newBulletinCount, 1);
      expect(onlyBulletin.message, '새 교회주보를 찾았어요');
    });

    test('no change reports 새로운 소식이 없어요', () async {
      final store = _MemoryStore()
        ..state = const ChurchUpdateState(newsSeen: ['1'], bulletinSeen: ['b1']);
      final alerts = ChurchUpdateAlerts(
        store: store,
        fetch: (kind) async =>
            kind == ChurchUpdateKind.news ? [_i('1')] : [_i('b1')],
      );
      final r = await alerts.checkNow();
      expect(r.hasNew, isFalse);
      expect(r.hadError, isFalse);
      expect(r.message, '새로운 소식이 없어요');
      expect(store.state.lastCheckedAtMs, greaterThan(0));
    });

    test('first check seeds the baseline without reporting new posts', () async {
      final store = _MemoryStore();
      final alerts = ChurchUpdateAlerts(store: store, fetch: (_) async => [_i('1')]);
      final r = await alerts.checkNow();
      expect(r.hasNew, isFalse);
      expect(r.message, '새로운 소식이 없어요');
    });

    test('total failure reports error and keeps the previous time', () async {
      final store = _MemoryStore()
        ..state = const ChurchUpdateState(lastCheckedAtMs: 1234);
      final alerts = ChurchUpdateAlerts(
        store: store,
        fetch: (_) async => throw Exception('offline'),
      );
      final r = await alerts.checkNow();
      expect(r.hadError, isTrue);
      expect(r.message, '확인하지 못했어요. 잠시 후 다시 시도해 주세요');
      expect(store.state.lastCheckedAtMs, 1234);
    });

    test('partial failure still counts as checked', () async {
      final store = _MemoryStore()
        ..state = const ChurchUpdateState(newsSeen: ['1'], bulletinSeen: ['b1']);
      final alerts = ChurchUpdateAlerts(
        store: store,
        fetch: (kind) async {
          if (kind == ChurchUpdateKind.bulletin) throw Exception('offline');
          return [_i('2'), _i('1')];
        },
      );
      final r = await alerts.checkNow();
      expect(r.hadError, isFalse);
      expect(r.message, '새 교우소식을 찾았어요');
      expect(store.state.lastCheckedAtMs, greaterThan(0));
    });
  });

  group('5.26.205 ChurchUpdateCheck.kt structure', () {
    final kt = File(
      'android/app/src/main/kotlin/com/church/logosbox/logosbox_app/ChurchUpdateCheck.kt',
    ).readAsStringSync();

    test('period is 15 minutes', () {
      expect(kt, contains('private const val PERIOD_MS = 15L * 60L * 1000L'));
      expect(kt, isNot(contains('3L * 60L * 60L * 1000L')));
    });

    test('schedule no longer depends on onboardingDone', () {
      final start = kt.indexOf('fun syncSchedule(');
      final body = kt.substring(start, kt.indexOf('private fun fetch(', start));
      expect(body, isNot(contains('onboardingDone')));
      expect(
        body,
        contains('p.getBoolean("newsEnabled", true) || p.getBoolean("bulletinEnabled", true)'),
      );
    });

    test('job with a different period is cancelled and rescheduled', () {
      final start = kt.indexOf('fun syncSchedule(');
      final body = kt.substring(start, kt.indexOf('private fun fetch(', start));
      expect(body, contains('if (existing != null && existing.intervalMillis == PERIOD_MS) return'));
      final skip = body.indexOf('existing.intervalMillis == PERIOD_MS) return');
      final cancel = body.indexOf('if (existing != null) scheduler.cancel(JOB_ID)', skip);
      final schedule = body.indexOf('scheduler.schedule(', skip);
      expect(cancel, greaterThan(skip));
      expect(schedule, greaterThan(cancel));
    });

    test('lastCheckedAtMs shared with Dart and recorded after a successful check', () {
      expect(kt, contains('"lastCheckedAtMs" to p.getLong("lastCheckedAtMs", 0L)'));
      expect(kt, contains('(m["lastCheckedAtMs"] as? Number)'));
      final run = kt.substring(kt.indexOf('fun runCheck('));
      expect(run, contains('putLong("lastCheckedAtMs", System.currentTimeMillis())'));
    });
  });

  group('5.26.205 settings 알림 UI', () {
    Future<void> open(WidgetTester tester, AppState s) async {
      tester.view.physicalSize = const Size(420, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await s.initCapabilities();
      await tester.pumpWidget(_app(s, const SettingsScreen()));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.byKey(const ValueKey('settings-notify-news')), 200);
      await tester.pumpAndSettle();
    }

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_channel, null);
    });

    testWidgets('allowed banner sits above the switches, check row below', (tester) async {
      final s = await _state();
      addTearDown(s.dispose);
      await open(tester, s);
      expect(find.byKey(const ValueKey('settings-notify-permission-on')), findsOneWidget);
      expect(find.text('기기 알림: 허용됨'), findsOneWidget);
      expect(find.byKey(const ValueKey('settings-notify-permission-off')), findsNothing);
      expect(find.text('새 소식 지금 확인'), findsOneWidget);
      expect(find.text('15분마다 자동 확인 · 아직 확인 전'), findsOneWidget);
      expect(find.text('지금 확인'), findsOneWidget);

      final onY = tester.getTopLeft(find.byKey(const ValueKey('settings-notify-permission-on'))).dy;
      final newsY = tester.getTopLeft(find.byKey(const ValueKey('settings-notify-news'))).dy;
      final bulletinY = tester.getTopLeft(find.byKey(const ValueKey('settings-notify-bulletin'))).dy;
      final rowY = tester.getTopLeft(find.byKey(const ValueKey('settings-notify-check-row'))).dy;
      expect(onY, lessThan(newsY));
      expect(bulletinY, lessThan(rowY));
    });

    testWidgets('permission off shows warning card with 허용하기', (tester) async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_channel, (call) async {
        if (call.method == 'notificationsEnabled') return false;
        return null;
      });
      final s = await _state();
      addTearDown(s.dispose);
      await open(tester, s);
      expect(find.byKey(const ValueKey('settings-notify-permission-off')), findsOneWidget);
      expect(find.text('기기 알림이 꺼져 있어요'), findsOneWidget);
      expect(find.byKey(const ValueKey('settings-notify-allow')), findsOneWidget);
      expect(find.text('기기 알림: 허용됨'), findsNothing);
      final offY = tester.getTopLeft(find.byKey(const ValueKey('settings-notify-permission-off'))).dy;
      final newsY = tester.getTopLeft(find.byKey(const ValueKey('settings-notify-news'))).dy;
      expect(offY, lessThan(newsY));
    });

    testWidgets('지금 확인 shows spinner then 새로운 소식이 없어요 and last time', (tester) async {
      final gate = Completer<void>();
      final s = await _state(client: _client(gate: gate));
      addTearDown(s.dispose);
      await open(tester, s);
      await s.updates.load();
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('settings-notify-check-now')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('settings-notify-check-now')),
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );
      expect(
        tester.widget<TextButton>(find.byKey(const ValueKey('settings-notify-check-now'))).onPressed,
        isNull,
      );
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('새로운 소식이 없어요'), findsOneWidget);
      expect(s.updates.state.lastCheckedAtMs, greaterThan(0));
      final t = DateTime.fromMillisecondsSinceEpoch(s.updates.state.lastCheckedAtMs);
      final hh = t.hour.toString().padLeft(2, '0');
      final mm = t.minute.toString().padLeft(2, '0');
      expect(find.text('15분마다 자동 확인 · 마지막 확인 $hh:$mm'), findsOneWidget);
    });

    testWidgets('지금 확인 reports new posts', (tester) async {
      final s = await _state(client: _client(news: ['2', '1'], bulletins: ['b1']));
      addTearDown(s.dispose);
      await s.updates.store.save(const ChurchUpdateState(
        onboardingDone: true,
        newsSeen: ['1'],
        bulletinSeen: ['b1'],
      ));
      await open(tester, s);
      await tester.tap(find.byKey(const ValueKey('settings-notify-check-now')));
      await tester.pumpAndSettle();
      expect(find.text('새 교우소식을 찾았어요'), findsOneWidget);
    });

    testWidgets('지금 확인 failure shows retry message', (tester) async {
      final s = await _state(client: _client(news: null, bulletins: null));
      addTearDown(s.dispose);
      await open(tester, s);
      await tester.tap(find.byKey(const ValueKey('settings-notify-check-now')));
      await tester.pumpAndSettle();
      expect(find.text('확인하지 못했어요. 잠시 후 다시 시도해 주세요'), findsOneWidget);
    });
  });

  test('5.26.205 release version', () {
    expect(kCurrentReleaseVersion, '5.26.205');
    expect(kWhatsNewNotes['5.26.205']!.join(' '), contains('15분'));
  });

  group('5.26.205 quiet hours', () {
    test('quiet time is 22:00 <= now < 07:00', () {
      expect(churchUpdateIsQuietTime(DateTime(2026, 12, 27, 21, 59)), isFalse);
      expect(churchUpdateIsQuietTime(DateTime(2026, 12, 27, 22, 0)), isTrue);
      expect(churchUpdateIsQuietTime(DateTime(2026, 12, 28, 6, 59)), isTrue);
      expect(churchUpdateIsQuietTime(DateTime(2026, 12, 28, 7, 0)), isFalse);
      expect(const ChurchUpdateState().quietHoursEnabled, isTrue);
    });

    test('overnight posts are held back, badge stays, delivered after 07:00', () async {
      final store = _MemoryStore()
        ..state = const ChurchUpdateState(newsSeen: ['1'], bulletinSeen: ['b1']);
      var news = [_i('1')];
      final alerts = ChurchUpdateAlerts(
        store: store,
        fetch: (kind) async => kind == ChurchUpdateKind.news ? news : [_i('b1')],
      )..clock = () => DateTime(2026, 12, 27, 23, 30);
      news = [_i('2'), _i('1')];
      await alerts.checkNow();
      expect(store.posted, isEmpty);
      expect(alerts.unread(ChurchUpdateKind.news), isTrue);
      expect(store.state.pendingNewsCount, 1);
      expect(store.state.pendingNewsSeq, '2');

      // Still quiet at 06:59.
      alerts.clock = () => DateTime(2026, 12, 28, 6, 59);
      await alerts.checkNow();
      expect(store.posted, isEmpty);
      expect(store.state.pendingNewsCount, 1);

      // 07:00: held-back alert is delivered once, with the single post seq.
      alerts.clock = () => DateTime(2026, 12, 28, 7, 0);
      await alerts.checkNow();
      expect(store.posted, ['news:소식 2|2']);
      expect(store.state.pendingNewsCount, 0);
      await alerts.checkNow();
      expect(store.posted.length, 1);
    });

    test('several overnight posts are merged into one notification', () async {
      final store = _MemoryStore()
        ..state = const ChurchUpdateState(newsSeen: ['1'], bulletinSeen: ['b1']);
      var news = [_i('1')];
      final alerts = ChurchUpdateAlerts(
        store: store,
        fetch: (kind) async => kind == ChurchUpdateKind.news ? news : [_i('b1')],
      )..clock = () => DateTime(2026, 12, 27, 22, 10);
      news = [_i('2'), _i('1')];
      await alerts.checkNow();
      news = [_i('3'), _i('2'), _i('1')];
      await alerts.checkNow();
      expect(store.posted, isEmpty);
      expect(store.state.pendingNewsCount, 2);
      alerts.clock = () => DateTime(2026, 12, 28, 8, 0);
      await alerts.checkNow();
      expect(store.posted, ['news:소식 3 외 1건|']);
    });

    test('quiet hours off delivers at night', () async {
      final store = _MemoryStore()
        ..state = const ChurchUpdateState(
          newsSeen: ['1'],
          bulletinSeen: ['b1'],
          quietHoursEnabled: false,
        );
      var news = [_i('1')];
      final alerts = ChurchUpdateAlerts(
        store: store,
        fetch: (kind) async => kind == ChurchUpdateKind.news ? news : [_i('b1')],
      )..clock = () => DateTime(2026, 12, 27, 23, 0);
      news = [_i('2'), _i('1')];
      await alerts.checkNow();
      expect(store.posted, ['news:소식 2|2']);
    });

    test('turning quiet hours off sends held-back alerts', () async {
      final store = _MemoryStore()
        ..state = const ChurchUpdateState(newsSeen: ['1'], bulletinSeen: ['b1']);
      var news = [_i('1')];
      final alerts = ChurchUpdateAlerts(
        store: store,
        fetch: (kind) async => kind == ChurchUpdateKind.news ? news : [_i('b1')],
      )..clock = () => DateTime(2026, 12, 27, 23, 0);
      news = [_i('2'), _i('1')];
      await alerts.checkNow();
      expect(store.posted, isEmpty);
      await alerts.setQuietHours(false);
      expect(alerts.state.quietHoursEnabled, isFalse);
      expect(store.posted, ['news:소식 2|2']);
    });

    testWidgets('settings quiet-hours switch toggles and persists', (tester) async {
      final s = await _state();
      addTearDown(s.dispose);
      await open205Settings(tester, s);
      final sw = find.byKey(const ValueKey('settings-notify-quiet-hours'));
      await tester.scrollUntilVisible(sw, 200);
      expect(find.text('야간 알림 안 받기 (22:00 ~ 07:00)'), findsOneWidget);
      expect(tester.widget<SwitchListTile>(sw).value, isTrue);
      await tester.tap(sw);
      await tester.pumpAndSettle();
      expect(s.updates.state.quietHoursEnabled, isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('logoson.church_updates.quietHoursEnabled'), isFalse);
    });

    test('native quiet hours hold, merge and deliver after 07:00', () {
      final kt = File(
        'android/app/src/main/kotlin/com/church/logosbox/logosbox_app/ChurchUpdateCheck.kt',
      ).readAsStringSync();
      expect(kt, contains('hour >= 22 || hour < 7'));
      expect(kt, contains('p.getBoolean("quietHoursEnabled", true) && isQuietTime()'));
      expect(kt, contains('deliver(c, kind, fresh)'));
      expect(kt, contains('flushPending(c)'));
      for (final k in [
        'pendingNewsCount',
        'pendingBulletinCount',
        'pendingNewsTitle',
        'pendingBulletinTitle',
        'pendingNewsSeq',
        'pendingBulletinSeq',
      ]) {
        expect(kt, contains(k));
      }
      expect(kt, contains('setSmallIcon(R.drawable.ic_stat_logoson)'));
      expect(File('android/app/src/main/res/drawable/ic_stat_logoson.xml').existsSync(), isTrue);
      final alarm = File(
        'android/app/src/main/kotlin/com/church/logosbox/logosbox_app/LiveAlarm.kt',
      ).readAsStringSync();
      expect(alarm, contains('ChurchUpdateCheck.syncSchedule(context)'));
      expect(alarm, contains('Intent.ACTION_MY_PACKAGE_REPLACED) {'));
    });
  });

  group('5.26.205 onboarding last page', () {
    Future<void> openLastPage(WidgetTester tester) async {
      for (var i = 0; i < 5; i++) {
        await tester.tap(find.byKey(const ValueKey('app-guide-next')));
        await tester.pumpAndSettle();
      }
    }

    testWidgets('last page hides top 다시 안 보기 and shows 나중에 / 시작하기', (tester) async {
      tester.view.physicalSize = const Size(420, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = await _state();
      addTearDown(s.dispose);
      await tester.pumpWidget(_app(s, AppGuideScreen(state: s)));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('app-guide-dismiss')), findsOneWidget);
      await openLastPage(tester);
      expect(find.byKey(const ValueKey('app-guide-dismiss')), findsNothing);
      expect(find.text('다시 안 보기'), findsNothing);
      final later = find.byKey(const ValueKey('app-guide-dismiss-bottom'));
      expect(later, findsOneWidget);
      expect(find.descendant(of: later, matching: find.text('나중에')), findsOneWidget);
      expect(find.byKey(const ValueKey('app-guide-start')), findsOneWidget);
      expect(find.text('시작하기'), findsOneWidget);
      expect(find.text('알림 허용'), findsOneWidget);
      expect(find.text('배터리 제외'), findsOneWidget);
      expect(find.text('배터리 최적화 제외'), findsNothing);
    });

    testWidgets('시작하기 saves the chosen switches', (tester) async {
      tester.view.physicalSize = const Size(420, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = await _state();
      addTearDown(s.dispose);
      await tester.pumpWidget(_app(s, AppGuideScreen(state: s)));
      await tester.pumpAndSettle();
      await openLastPage(tester);
      await tester.tap(find.byKey(const ValueKey('app-guide-notify-news')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('app-guide-start')));
      await tester.pumpAndSettle();
      await s.updates.load();
      expect(s.updates.state.newsEnabled, isFalse);
      expect(s.updates.state.bulletinEnabled, isTrue);
      expect(s.updates.state.onboardingDone, isTrue);
    });

    testWidgets('나중에 closes the guide and marks it dismissed', (tester) async {
      tester.view.physicalSize = const Size(420, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = await _state();
      addTearDown(s.dispose);
      await tester.pumpWidget(_app(s, AppGuideScreen(state: s)));
      await tester.pumpAndSettle();
      await openLastPage(tester);
      await tester.tap(find.byKey(const ValueKey('app-guide-dismiss-bottom')));
      await tester.pumpAndSettle();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(kAppGuideDismissedKey), isTrue);
    });

    test('guide and update notes use single quotes instead of backticks', () {
      expect(File('lib/widgets/app_guide_screen.dart').readAsStringSync(), isNot(contains(String.fromCharCode(96))));
      expect(File('lib/widgets/whats_new_dialog.dart').readAsStringSync(), isNot(contains(String.fromCharCode(96))));
    });
  });

  group('5.26.205 notification tap opens the post', () {
    const deepLink = MethodChannel('logoson/deep-link');

    void mockColdRoute(Map<String, String>? route) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(deepLink, (call) async {
        if (call.method == 'consumePendingRoute') return route;
        return null;
      });
    }

    Future<void> sendWarmRoute(WidgetTester tester, Map<String, String> route) async {
      final data = const StandardMethodCodec().encodeMethodCall(MethodCall('route', route));
      await tester.binding.defaultBinaryMessenger
          .handlePlatformMessage('logoson/deep-link', data, (_) {});
    }

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    setUp(() {
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      for (final name in [
        'com.church.logosbox/native_engine',
        'logoson/live-engine',
        'logoson/pip',
        'logoson/saved-media',
        'logoson/watch',
      ]) {
        messenger.setMockMethodCallHandler(MethodChannel(name), (call) async => null);
      }
      mockColdRoute(null);
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(deepLink, null);
    });

    testWidgets('single news post notification opens the article directly', (tester) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      mockColdRoute({'tab': 'more', 'screen': 'news', 'seq': '2', 'title': '소식 2'});
      final s = await _state(client: _client(news: ['2', '1']));
      await tester.pumpWidget(LogosBoxApp(appState: s));
      await settle(tester);
      final screens = tester.widgetList<ChurchGuideScreen>(find.byType(ChurchGuideScreen)).toList();
      expect(screens, hasLength(1));
      expect(screens.single.section, ChurchGuideSection.news);
      expect(screens.single.initialEntry?.id, '2');
      expect(screens.single.returnToList, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      s.dispose();
    });

    testWidgets('bulletin notification without seq opens the list', (tester) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      mockColdRoute({'tab': 'more', 'screen': 'bulletins'});
      final s = await _state();
      await tester.pumpWidget(LogosBoxApp(appState: s));
      await settle(tester);
      final screens = tester.widgetList<ChurchGuideScreen>(find.byType(ChurchGuideScreen)).toList();
      expect(screens, hasLength(1));
      expect(screens.single.section, ChurchGuideSection.bulletins);
      expect(screens.single.initialEntry, isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      s.dispose();
    });

    testWidgets('tapping notifications again replaces the earlier guide screen', (tester) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = await _state(client: _client(news: ['3', '2', '1'], bulletins: ['b1']));
      await tester.pumpWidget(LogosBoxApp(appState: s));
      await settle(tester);
      await sendWarmRoute(tester, {'tab': 'more', 'screen': 'news', 'seq': '2', 'title': '소식 2'});
      await settle(tester);
      expect(find.byType(ChurchGuideScreen, skipOffstage: false), findsOneWidget);
      await sendWarmRoute(tester, {'tab': 'more', 'screen': 'news', 'seq': '3', 'title': '소식 3'});
      await settle(tester);
      await sendWarmRoute(tester, {'tab': 'more', 'screen': 'bulletins'});
      await settle(tester);
      final screens = tester
          .widgetList<ChurchGuideScreen>(find.byType(ChurchGuideScreen, skipOffstage: false))
          .toList();
      expect(screens, hasLength(1));
      expect(screens.single.section, ChurchGuideSection.bulletins);
      await tester.pumpWidget(const SizedBox.shrink());
      s.dispose();
    });

    test('native notification carries seq only for a single new post', () {
      final kt = File(
        'android/app/src/main/kotlin/com/church/logosbox/logosbox_app/ChurchUpdateCheck.kt',
      ).readAsStringSync();
      expect(kt, contains('post(c, kind, body, if (count == 1) seq else "", title)'));
      expect(kt, contains('launch.putExtra("open_seq", seq).putExtra("open_title", title)'));
      final main = File(
        'android/app/src/main/kotlin/com/church/logosbox/logosbox_app/MainActivity.kt',
      ).readAsStringSync();
      expect(main, contains('map["seq"] = seq'));
    });
  });
}
