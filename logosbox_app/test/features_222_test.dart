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
import 'package:logosbox_app/screens/library_screen.dart';
import 'package:logosbox_app/screens/local_saved_media.dart';
import 'package:logosbox_app/screens/player_screen.dart';
import 'package:logosbox_app/screens/settings_screen.dart';
import 'package:logosbox_app/screens/stt_transcript_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/auto_download_service.dart';
import 'package:logosbox_app/services/church_update_alerts.dart';
import 'package:logosbox_app/services/drive_sync_settings_214.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/native_bridge.dart';
import 'package:logosbox_app/services/network_guard.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/services/universal_preferences.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:logosbox_app/widgets/live_capture_control.dart';
import 'package:logosbox_app/widgets/saved_capture_222.dart';
import 'package:logosbox_app/widgets/sanctuary_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _native = MethodChannel('com.church.logosbox/native_engine');
const _drive = MethodChannel('logoson/drive_backup_214');
const _audio = 'content://media/external/audio/media/22';
const _video = 'content://media/external/video/media/33';

class _Routes extends NavigatorObserver {
  final List<Route<dynamic>> pushed = [];
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null) pushed.add(route);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<MethodCall> calls;
  late Map<String, Object?> playbackSettings;
  late AppState state;
  late _Routes routes;
  var driveConfigured = false;
  var missing = false;
  var captureState = 'saved';

  final rows = <Map<String, Object?>>[
    {'uri': 'content://media/external/audio/media/11', 'name': '이전 녹음.m4a', 'kind': 'audio', 'dateSeconds': 1700000000, 'size': 1000},
    {'uri': _audio, 'name': '새 녹음.m4a', 'kind': 'audio', 'dateSeconds': 1700000100, 'size': 1000},
    {'uri': _video, 'name': '새 녹화.mp4', 'kind': 'video', 'dateSeconds': 1700000200, 'size': 1000},
  ];

  setUp(() {
    calls = [];
    driveConfigured = false;
    missing = false;
    captureState = 'saved';
    playbackSettings = {'orientation': 'portrait'};
    SharedPreferences.setMockInitialValues({
      'logoson.phone_options_imported_v1': true,
      'logoson.app_guide_seen': true,
    });
    messenger.setMockMethodCallHandler(_native, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'getCapabilities':
          return {'platform': 'android', 'sdkInt': 34};
        case 'playbackSettings':
          return playbackSettings;
        case 'setPlaybackSetting':
          final args = call.arguments as Map;
          playbackSettings[args['key'] as String] = args['value'];
          return true;
        case 'getLauncherIcon':
          return 'record';
        case 'listRecordings':
          return missing ? [] : rows;
        case 'liveCaptureStatuses':
          return {
            'audio': {
              'state': captureState,
              'savedUri': captureState == 'saved' ? 'content://media/external_primary/audio/media/22' : '',
            },
            'video': {
              'state': 'saved',
              'savedUri': _video,
            },
          };
        case 'liveCaptureCommand':
          final args = call.arguments as Map;
          if (args['command'] == 'stop') {
            captureState = 'saved';
            return 'saved';
          }
          return captureState;
      }
      return null;
    });
    messenger.setMockMethodCallHandler(_drive, (call) async {
      if (call.method == 'isOAuthConfigured') return driveConfigured;
      return null;
    });
  });

  Future<void> makeState([Map<String, Object> extra = const {}]) async {
    final prefs = await SharedPreferences.getInstance();
    for (final e in extra.entries) {
      final v = e.value;
      if (v is bool) await prefs.setBool(e.key, v);
      if (v is String) await prefs.setString(e.key, v);
    }
    final store = await LocalStore.open();
    final client = MockClient((_) async => http.Response('{}', 404));
    state = AppState(
      store: store,
      api: ChurchApi(client: client),
      guideApi: ChurchGuideApi(client: client),
      playback: PlaybackController(store: store),
    );
    await state.initCapabilities();
    await state.refreshPlaybackSettings();
  }

  tearDown(() async {
    messenger.setMockMethodCallHandler(_native, null);
    messenger.setMockMethodCallHandler(_drive, null);
    openSavedLibraryTab222 = null;
    LibraryShortcut218.instance.takeSaved();
  });

  Future<void> pumpScreen(WidgetTester tester, Widget screen) async {
    routes = _Routes();
    await tester.pumpWidget(AppStateScope(
      state: state,
      child: MaterialApp(
        theme: LogosTheme.build(Brightness.light),
        navigatorObservers: [routes],
        home: Scaffold(body: screen),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  void androidTest(String name, Future<void> Function(WidgetTester) body) {
    testWidgets(name, (tester) async {
      tester.view.physicalSize = const Size(420, 2400);
      tester.view.devicePixelRatio = 1;
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        await body(tester);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 5));
        state.dispose();
        debugDefaultTargetPlatformOverride = null;
        tester.view.reset();
      }
    });
  }

  Future<Widget> takeDestination(WidgetTester tester) async {
    await tester.pump();
    await tester.pump();
    expect(routes.pushed, hasLength(1));
    final route = routes.pushed.removeLast();
    final context = route.navigator!.context;
    Widget widget;
    if (route is MaterialPageRoute) {
      widget = route.builder(context);
    } else {
      widget = (route as PageRouteBuilder).pageBuilder(
        context, const AlwaysStoppedAnimation<double>(1), const AlwaysStoppedAnimation<double>(0));
    }
    route.navigator!.removeRoute(route);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    return widget;
  }

  void expectNoPermissionRequests() {
    for (final c in calls) {
      final m = c.method.toLowerCase();
      expect(m.contains('permission') || m.contains('microphone'), isFalse, reason: c.method);
    }
  }

  for (final kind in ['audio', 'video']) {
    androidTest('saved $kind card routes play, library and transcription to the saved file', (tester) async {
      await makeState();
      await pumpScreen(tester, const LiveCaptureControl(source: LiveAudioSource.church));
      final video = kind == 'video';
      final uri = video ? _video : _audio;
      final card = find.byKey(ValueKey('saved-capture-$kind'));
      expect(card, findsOneWidget);
      expect(find.descendant(of: card, matching: find.textContaining('저장 완료')), findsOneWidget);
      expect(find.descendant(of: card, matching: find.text(video ? '바로 보기' : '바로 듣기')), findsOneWidget);
      for (final a in ['play', 'library', 'transcribe']) {
        final b = find.byKey(ValueKey('saved-capture-$kind-$a'));
        expect(b, findsOneWidget);
        expect(tester.getSize(b).height, greaterThanOrEqualTo(48));
      }

      await tester.tap(find.byKey(ValueKey('saved-capture-$kind-play')));
      final player = await takeDestination(tester) as LocalSavedMedia;
      expect(player.uri.toString(), uri);
      expect(player.video, video);
      expect(player.title, video ? '새 녹화.mp4' : '새 녹음.m4a');

      var opened = 0;
      openSavedLibraryTab222 = () => opened++;
      await tester.tap(find.byKey(ValueKey('saved-capture-$kind-library')));
      await tester.pump();
      expect(opened, 1);
      expect(LibraryShortcut218.instance.takeSaved(), uri);

      await tester.tap(find.byKey(ValueKey('saved-capture-$kind-transcribe')));
      final stt = await takeDestination(tester) as SttTranscriptScreen;
      expect(stt.recordingUri, uri);
      expect(stt.autoStart, isTrue);
      expect(stt.recordedAtSeconds, video ? 1700000200 : 1700000100);
      expectNoPermissionRequests();
    });
  }

  androidTest('saved card without a shell opens the library screen', (tester) async {
    await makeState();
    await pumpScreen(tester, const SavedCaptureCard222(source: LiveAudioSource.church, kind: 'audio', savedUri: _audio));
    await tester.tap(find.byKey(const ValueKey('saved-capture-audio-library')));
    await tester.pumpAndSettle();
    expect(find.byType(LibraryScreen), findsOneWidget);
    expect(find.textContaining('새 녹음'), findsWidgets);
    expect(LibraryShortcut218.instance.takeSaved(), isNull);
    expect(tester.takeException(), isNull);
  });

  androidTest('missing saved file shows a message and opens nothing', (tester) async {
    await makeState();
    missing = true;
    await pumpScreen(tester, const SavedCaptureCard222(source: LiveAudioSource.church, kind: 'audio', savedUri: _audio));
    for (final a in ['play', 'library', 'transcribe']) {
      await tester.tap(find.byKey(ValueKey('saved-capture-audio-$a')));
      await tester.pump();
      await tester.pump();
      expect(find.text('저장된 파일을 찾지 못했어요. 보관함에서 확인해 주세요.'), findsOneWidget);
    }
    expect(routes.pushed, isEmpty);
  });

  androidTest('library shows and highlights the saved recording', (tester) async {
    await makeState();
    await pumpScreen(tester, const LibraryScreen());
    await tester.pumpAndSettle();
    LibraryShortcut218.showSaved(_audio);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final highlighted = find.ancestor(
      of: find.textContaining('새 녹음'),
      matching: find.byWidgetPredicate((w) =>
          w is Container && w.decoration is BoxDecoration && (w.decoration as BoxDecoration).border is Border &&
          ((w.decoration as BoxDecoration).border as Border).top.width == 2),
    );
    // The saved card may render the display title without its extension.
    expect(LibraryShortcut218.instance.takeSaved(), isNull);
    expect(highlighted, findsWidgets);
    await tester.pump(const Duration(seconds: 5));
    expect(highlighted, findsNothing);
  });

  androidTest('save snackbar plays the saved file', (tester) async {
    await makeState();
    captureState = 'audio';
    await pumpScreen(tester, const LiveCaptureControl(source: LiveAudioSource.church));
    await tester.tap(find.text('녹음 중지·저장'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final snack = find.byKey(const ValueKey('saved-capture-snackbar'));
    expect(snack, findsOneWidget);
    expect(find.text('이름 변경'), findsOneWidget);
    await tester.tap(snack);
    final player = await takeDestination(tester) as LocalSavedMedia;
    expect(player.uri.toString(), _audio);
    expect(player.video, isFalse);
  });

  test('saved MediaStore URI matching', () {
    expect(sameSavedMediaUri(_audio, 'content://media/external_primary/audio/media/22'), isTrue);
    expect(sameSavedMediaUri(_audio, 'content://media/external/audio/media/11'), isFalse);
    expect(sameSavedMediaUri('', ''), isFalse);
  });

  androidTest('settings shows only kept controls and uses stream recording icon', (tester) async {
    await makeState();
    await pumpScreen(tester, const SettingsScreen());
    await tester.pumpAndSettle();
    for (final kept in [
      '화면 테마', '검정 OLED 예배 모드', '쉬운 화면 모드', '고대비 화면', '움직임 줄이기',
      '앱 아이콘', '데이터·배터리 절약 모드', '익명 사용 통계 · 검색 순위 참여',
      '데이터 백업하기', '백업 파일 복원하기', '모든 설정 초기화',
    ]) {
      expect(find.text(kept), findsOneWidget, reason: kept);
    }
    expect(find.byKey(const ValueKey('settings-version-row')), findsOneWidget);
    expect(find.textContaining('언어'), findsNothing);
    expect(find.textContaining('Language'), findsNothing);
    expect(find.text('English'), findsNothing);
    expect(find.textContaining('누구나 쓰기'), findsNothing);
    expect(find.byType(DriveSyncSettingsTile214), findsNothing);
    expect(find.text('Google 드라이브 동기화'), findsNothing);
    for (final gone in [
      '영상 색으로 배경 바꾸기', '관련 영상 자동 재생', '백그라운드 오디오 재생',
      '홈으로 이동 시 작은 화면', '플레이어 작은 화면 버튼 표시', '재생 컨트롤 표시',
      '방송 대기 시 자동 확인', '영상 녹화 허용', '음성 녹음 허용', '백그라운드 녹화 허용',
      'Wi-Fi에서만 녹음·녹화', 'Wi-Fi에서만 다운로드', '모바일 데이터 사용 전 확인',
      '예약 녹음·녹화 전체 사용', '녹음·녹화 알림에 상세 정보 표시', '기본 녹화 형식',
      '플레이어 기본 화면 방향', '홈 화면 카드 구성', 'Wi-Fi 전용 자동 다운로드',
      '교우소식 새 글 알림', '교회주보 새 호 알림',
    ]) {
      expect(find.text(gone), findsNothing, reason: gone);
    }
    await pumpScreen(tester, const LiveCaptureControl(source: LiveAudioSource.church));
    expect(find.byIcon(Icons.graphic_eq_rounded), findsOneWidget);
    expect(find.byIcon(Icons.videocam_outlined), findsOneWidget);
  });

  androidTest('Drive card appears when OAuth is configured', (tester) async {
    driveConfigured = true;
    await makeState();
    await pumpScreen(tester, const SettingsScreen());
    await tester.pumpAndSettle();
    expect(find.byType(DriveSyncSettingsTile214), findsOneWidget);
  });

  androidTest('player more menu opens orientation and keeps stored portrait', (tester) async {
    await makeState();
    await state.playback.open(const VideoItem(
      title: '주일설교 테스트',
      date: '2026-12-27',
      url: 'https://example.com/v.mp4',
    ));
    await pumpScreen(tester, const PlayerScreen());
    final more = find.byKey(const ValueKey('player-more-button'));
    expect(more, findsWidgets);
    await tester.ensureVisible(more.first);
    await tester.tap(more.first);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final entry = find.byKey(const ValueKey('tools-playback-settings'));
    await tester.ensureVisible(entry);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(entry);
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final bar = find.byType(SanctuarySegmentBar<String>);
    expect(bar, findsOneWidget);
    expect(tester.widget<SanctuarySegmentBar<String>>(bar).selected, 'portrait');
    expect(calls.where((c) => c.method == 'setPlaybackSetting'), isEmpty);

    await tester.tap(find.descendant(of: bar, matching: find.text('가로')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(state.playbackSettings.orientation, 'landscape');
    expect(playbackSettings['orientation'], 'landscape');
    expect(tester.widget<SanctuarySegmentBar<String>>(bar).selected, 'landscape');
  });

  androidTest('library more menu has one auto-download switch, off by default', (tester) async {
    await makeState();
    final svc = AutoDownloadService.instance;
    await svc.load();
    expect(svc.enabled, isFalse);
    await pumpScreen(tester, const LibraryScreen());
    await tester.pumpAndSettle();

    Future<void> openMenu(bool expected) async {
      await tester.tap(find.byKey(const ValueKey('library-more-menu')));
      await tester.pumpAndSettle();
      final item = find.byKey(const ValueKey('library-download-settings'));
      expect(item, findsOneWidget);
      final sw = find.descendant(of: item, matching: find.byType(Switch));
      expect(sw, findsOneWidget);
      expect(tester.widget<Switch>(sw).value, expected);
    }

    await openMenu(false);
    await tester.tap(find.byKey(const ValueKey('library-download-settings')));
    await tester.pumpAndSettle();
    expect(svc.enabled, isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(AutoDownloadService.enabledKey), isTrue);

    await openMenu(true);
    await tester.tap(find.byKey(const ValueKey('library-download-settings')));
    await tester.pumpAndSettle();
    expect(svc.enabled, isFalse);
    expect(prefs.getBool(AutoDownloadService.enabledKey), isFalse);
  });

  androidTest('home edit button opens the home card editor', (tester) async {
    await makeState();
    await pumpScreen(tester, const HomeScreen());
    final edit = find.byKey(const ValueKey('home-edit-layout'));
    await tester.scrollUntilVisible(edit, 300, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(edit);
    await tester.pumpAndSettle();
    expect(find.descendant(of: edit, matching: find.text('홈 편집')), findsOneWidget);
    expect(tester.getSize(edit).height, greaterThanOrEqualTo(48));
    await tester.tap(edit);
    await tester.pumpAndSettle();
    expect(find.text('적용하기'), findsOneWidget);
    await tester.tap(find.text('적용하기'));
    await tester.pumpAndSettle();
  });

  test('removed settings use fixed defaults despite old stored values', () async {
    playbackSettings = {
      'orientation': 'portrait',
      'backgroundAudio': false,
      'pipButton': false,
      'liveWait': false,
      'liveIntervalSec': 120,
      'liveAutoRecord': 'video',
      'pipHome': false,
      'wifiOnly': true,
      'downloadWifiOnly': true,
      'videoRecord': false,
      'audioRecord': false,
      'scheduleEnabled': false,
      'notificationDetail': false,
      'showControls': false,
      'videoFormat': 'ts',
      'backgroundRecord': false,
      'usageStatsSend': false,
    };
    SharedPreferences.setMockInitialValues({
      'logoson.phone_options_imported_v1': true,
      'logosbox.ambient_player_bg': false,
      'logosbox.language_code': 'en',
      kWarnOnCellularPrefKey: false,
      AutoDownloadService.audioOnlyKey: true,
      AutoDownloadService.autoCleanKey: false,
      'logoson.church_updates.newsEnabled': false,
      'logoson.church_updates.bulletinEnabled': false,
      'logoson.church_updates.quietHoursEnabled': false,
    });
    await UniversalPreferences.load();
    await makeState();
    addTearDown(state.dispose);

    final p = await const NativeBridge().getPlaybackSettings();
    for (final s in [p, state.playbackSettings]) {
      expect(s.orientation, 'portrait');
      expect(s.backgroundAudio, isTrue);
      expect(s.pipButton, isTrue);
      expect(s.pipHome, isTrue);
      expect(s.showControls, isTrue);
      expect(s.liveWait, isTrue);
      expect(s.liveIntervalSec, 20);
      expect(s.liveAutoRecord, 'off');
      expect(s.videoRecord, isTrue);
      expect(s.audioRecord, isTrue);
      expect(s.backgroundRecord, isTrue);
      expect(s.scheduleEnabled, isTrue);
      expect(s.notificationDetail, isTrue);
      expect(s.videoFormat, 'mp4');
      expect(s.wifiOnly, isFalse);
      expect(s.downloadWifiOnly, isFalse);
      expect(s.usageStatsSend, isFalse);
    }
    expect(state.ambientPlayerBg, isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('logosbox.language_code'), isFalse);
    expect(await NetworkGuard.instance.warnOnCellular(), isTrue);

    final dl = AutoDownloadService.instance;
    await dl.load();
    expect(dl.enabled, isFalse);
    expect(dl.audioOnly, isFalse);
    expect(dl.autoClean, isTrue);

    final alerts = await PrefsChurchUpdateStore().load();
    expect(alerts.newsEnabled, isTrue);
    expect(alerts.bulletinEnabled, isTrue);
    expect(alerts.quietHoursEnabled, isTrue);

    final java = File('../church-tv-mod/src/com/church/recordmod/AppSettings.java').readAsStringSync();
    final start = java.indexOf('// 5.26.222: retired settings');
    final end = java.indexOf('return true;', start);
    expect(start, greaterThan(0));
    final fixed = java.substring(start, end);
    for (final key in [
      'NOTIFICATION_DETAIL', 'BACKGROUND_RECORD', 'VIDEO_RECORD', 'AUDIO_RECORD',
      'SHOW_CONTROLS', 'BACKGROUND_AUDIO', 'PIP_HOME', 'PIP_BUTTON', 'LIVE_WAIT', 'SCHEDULE_ENABLED',
    ]) {
      expect(fixed, contains('$key.equals(key)'), reason: key);
    }
    expect(java, contains('public static int pollMs(Context c) {\n        return 20000;'));
    expect(java, contains('public static boolean preferMp4(Context c) {\n        return true;'));
    expect(java, contains('public static boolean wifiAllowed(Context c) {\n        return true;'));
    expect(java, contains('public static boolean downloadWifiAllowed(Context c){\n        return true;'));
    final orientation = java.substring(java.indexOf('public static String orientation(Context c)'));
    expect(orientation.substring(0, orientation.indexOf('}')), contains('ORIENTATION'));
  });
}
