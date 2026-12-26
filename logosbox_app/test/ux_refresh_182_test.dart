import 'dart:convert';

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
import 'package:logosbox_app/screens/player_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:logosbox_app/theme/logos_tokens.dart';
import 'package:logosbox_app/widgets/live_capture_control.dart';
import 'package:logosbox_app/widgets/sanctuary_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

class _FakeController extends VideoPlayerController {
  _FakeController(String url, {this.isLive = false}) : super.networkUrl(Uri.parse(url));
  final bool isLive;
  double? lastVolume;

  @override
  Future<void> initialize() async {
    value = VideoPlayerValue(
      duration: isLive ? Duration.zero : const Duration(minutes: 50),
      size: const Size(1280, 720),
      isInitialized: true,
    );
  }

  @override
  Future<void> play() async => value = value.copyWith(isPlaying: true);
  @override
  Future<void> pause() async => value = value.copyWith(isPlaying: false);
  @override
  Future<void> seekTo(Duration position) async => value = value.copyWith(position: position);
  @override
  Future<void> setPlaybackSpeed(double speed) async => value = value.copyWith(playbackSpeed: speed);
  @override
  Future<void> setVolume(double volume) async {
    lastVolume = volume.clamp(0.0, 1.0);
    value = value.copyWith(volume: volume.clamp(0.0, 1.0));
  }

  @override
  bool isVideoTrackSupportAvailable() => true;
  @override
  Future<List<VideoTrack>> getVideoTracks() async => const [
        VideoTrack(id: 'a', isSelected: true, width: 1920, height: 1080),
        VideoTrack(id: 'b', isSelected: false, width: 1280, height: 720),
      ];
  @override
  Future<void> selectVideoTrack(VideoTrack? track) async {}
  @override
  // ignore: must_call_super
  Future<void> dispose() async {}
}

const _v1 = VideoItem(
  title: '주일 2부 예배 - 믿음의 역사',
  date: '2026-12-14',
  url: 'https://cdn.yonsei.or.kr/101.mp4',
  seq: '101',
  category: '예배',
);
const _v2 = VideoItem(
  title: '주일 3부 예배 - 은혜의 자리',
  date: '2026-12-14',
  url: 'https://cdn.yonsei.or.kr/102.mp4',
  seq: '102',
  category: '예배',
);

http.Response _jsonOk(Object body) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      200,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

Map<String, Object> _resume(VideoItem v, {int pos = 600000, int dur = 3000000}) => {
      v.resumeKey: {
        'key': v.resumeKey,
        'title': v.title,
        'url': v.url,
        'date': v.date,
        'thumbnail': v.thumbnail,
        'positionMs': pos,
        'durationMs': dur,
        'updatedAtMs': 1,
      },
    };

class _H {
  _H(this.playback, this.state, this.created);
  final PlaybackController playback;
  final AppState state;
  final List<_FakeController> created;
  _FakeController get current => playback.controller! as _FakeController;
}

Future<_H> _harness({bool liveOpen = true, Map<String, Object> prefs = const {}}) async {
  SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true, ...prefs});
  final store = await LocalStore.open();
  final client = MockClient((req) async {
    final uri = req.url.toString();
    if (uri.contains('liveurl.php')) {
      return _jsonOk(liveOpen
          ? {'liveflag': 'Y', 'url': 'https://cdn.yonsei.or.kr/live.m3u8', 'livebr': '실시간 예배 방송 중'}
          : {'liveflag': 'N', 'url': '', 'livebr': '주일예배 10:00'});
    }
    if (uri.contains('tv_home.php')) {
      return _jsonOk([
        {
          'key': 'B139',
          'category': '예배',
          'items': [
            {
              'videos': [
                {'seq': 101, 'title': _v1.title, 'date': _v1.date, 'url': _v1.url},
                {'seq': 102, 'title': _v2.title, 'date': _v2.date, 'url': _v2.url},
              ],
            },
          ],
        },
      ]);
    }
    if (uri.contains('v1/trends')) return _jsonOk({'terms': <String>[]});
    return http.Response('Not found', 404);
  });
  final created = <_FakeController>[];
  final playback = PlaybackController(
    store: store,
    controllerBuilder: (video, isLive) {
      final c = _FakeController(video.url, isLive: isLive);
      created.add(c);
      return c;
    },
  );
  final state = AppState(
    store: store,
    api: ChurchApi(client: client),
    guideApi: ChurchGuideApi(client: client),
    playback: playback,
  );
  return _H(playback, state, created);
}

Widget _app(_H h, Widget home, {Brightness brightness = Brightness.light}) => AppStateScope(
      state: h.state,
      child: AnimatedBuilder(
        animation: h.state,
        builder: (_, _) => MaterialApp(theme: LogosTheme.build(brightness), home: home),
      ),
    );

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void _size(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
}

Future<void> _androidSdk34() async {
  debugDefaultTargetPlatformOverride = TargetPlatform.android;
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('com.church.logosbox/native_engine'),
    (call) async {
      if (call.method == 'getCapabilities') return {'platform': 'android', 'sdkInt': 34};
      if (call.method == 'liveCaptureStatuses') {
        return {'audio': {'state': 'idle'}, 'video': {'state': 'idle'}};
      }
      return null;
    },
  );
}


Future<void> _revealInBar(WidgetTester tester, Finder target) async {
  // 5.26.209: the action bar is a fixed 5-column row without horizontal scroll.
  if (find.descendant(
    of: find.byKey(const ValueKey('player-action-bar')),
    matching: find.byType(Scrollable),
  ).evaluate().isEmpty) {
    return;
  }
  final barScroll = find.descendant(
    of: find.byKey(const ValueKey('player-action-bar')),
    matching: find.byType(Scrollable),
  );
  for (var i = 0; i < 6 && target.evaluate().isEmpty; i++) {
    await tester.drag(barScroll, const Offset(120, 0));
    await _settle(tester);
  }
  for (var i = 0; i < 6 && target.evaluate().isEmpty; i++) {
    await tester.drag(barScroll, const Offset(-120, 0));
    await _settle(tester);
  }
  final barRect = tester.getRect(find.byKey(const ValueKey('player-action-bar')));
  var rect = tester.getRect(target);
  if (rect.right > barRect.right) {
    await tester.drag(barScroll, Offset(barRect.right - rect.right - 4, 0));
    await _settle(tester);
  }
  rect = tester.getRect(target);
  if (rect.left < barRect.left) {
    await tester.drag(barScroll, Offset(barRect.left - rect.left + 4, 0));
    await _settle(tester);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final name in ['com.church.logosbox/native_engine', 'logoson/live-engine', 'logoson/deep-link']) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (call) async => null);
    }
  });

  group('5.26.182 tokens', () {
    test('light & dark refresh tokens and geometry', () {
      expect(LogosGeometry.cardRadius, 22);
      expect(LogosGeometry.buttonRadius, 16);
      expect(LogosGeometry.subCardRadius, 14);
      expect(LogosColors.light.canvas.toARGB32(), 0xFFF7F5F2);
      expect(LogosColors.light.surfaceMuted.toARGB32(), 0xFFF1EDE8);
      expect(LogosColors.light.cardBorder.toARGB32(), 0xFFEAE5DF);
      expect(LogosColors.light.separator.toARGB32(), 0xFFECE7E1);
      expect(LogosColors.light.controlBorder.toARGB32(), 0xFFD4CDC4);
      expect(LogosColors.dark.canvas.toARGB32(), 0xFF0F0E0D);
      expect(LogosColors.dark.surface.toARGB32(), 0xFF1C1A18);
      expect(LogosColors.dark.surfaceMuted.toARGB32(), 0xFF2A2724);
      expect(LogosColors.dark.cardBorder.toARGB32(), 0xFF302C29);
      expect(LogosColors.dark.accent.toARGB32(), 0xFFF26B83);
      expect(LogosTheme.build(Brightness.light).scaffoldBackgroundColor.toARGB32(), 0xFFF7F5F2);
      expect(LogosTheme.build(Brightness.dark).scaffoldBackgroundColor.toARGB32(), 0xFF0F0E0D);
      final side = LogosTheme.build(Brightness.light)
          .outlinedButtonTheme
          .style!
          .side!
          .resolve(<WidgetState>{});
      expect(side == null || side.style == BorderStyle.none, isTrue,
          reason: 'outlined buttons are tone-on-tone fills, no heavy border');
    });
  });

  group('5.26.182 player 1-row action bar', () {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      testWidgets('action bar pills + unified 저장 sheet + 더보기 tools (${brightness.name}), no overflow',
          (tester) async {
        _size(tester, const Size(390, 844));
        final h = await _harness();
        await h.playback.open(_v1, playlist: const [_v1, _v2]);
        await tester.pumpWidget(_app(h, const PlayerScreen(), brightness: brightness));
        await _settle(tester);

        final bar = find.byKey(const ValueKey('player-action-bar'));
        expect(bar, findsOneWidget);
        expect(tester.getSize(bar).height, greaterThanOrEqualTo(48));
        final mode = find.byKey(const ValueKey('player-mode-button'));
        expect(find.descendant(of: mode, matching: find.text('듣기')), findsOneWidget);
        final quality = find.byKey(const ValueKey('quality-panel-button'));
        await _revealInBar(tester, quality);
        expect(find.descendant(of: quality, matching: find.text('자동')), findsOneWidget);
        expect(find.descendant(of: bar, matching: find.byType(Scrollable)), findsNothing);
        // 5.26.184: 「목록 담기」 moved into the 「재생 도구」 sheet as 「재생목록에 추가」.
        for (final label in ['저장', '더보기']) {
          await _revealInBar(tester, find.descendant(of: bar, matching: find.text(label)));
          expect(find.descendant(of: bar, matching: find.text(label)), findsOneWidget, reason: label);
        }

        // All pills share one row.
        await _revealInBar(tester, quality);
        final rowDy = <double>{tester.getTopLeft(mode).dy};
        for (final key in ['player-save-button', 'player-more-button']) {
          final f = find.byKey(ValueKey(key));
          await _revealInBar(tester, f);
          rowDy.add(tester.getTopLeft(f).dy);
          expect(tester.getSize(f).height, greaterThanOrEqualTo(48), reason: key);
        }
        expect(rowDy.length, 1, reason: 'all action pills share one row');

        // Old multi-row buttons and duplicate offline section are gone.
        expect(find.text('외부 열기'), findsNothing);
        expect(find.text('영상 받기'), findsNothing);
        expect(find.text('음성 받기'), findsNothing);
        expect(find.descendant(of: bar, matching: find.byKey(const ValueKey('player-playlist-button'))), findsNothing);
        expect(find.descendant(of: bar, matching: find.text('더보기')), findsOneWidget);
        expect(find.descendant(of: bar, matching: find.text('목록 담기')), findsNothing);
        expect(find.text('오프라인 저장'), findsNothing);
        expect(find.byType(ExpansionTile), findsNothing);

        // Related videos + autoplay toggle are on the first screen.
        expect(find.text('관련 영상'), findsOneWidget);
        expect(find.byKey(const ValueKey('related-autoplay-switch')), findsOneWidget);
        expect(tester.getTopLeft(find.text('관련 영상')).dy, lessThan(844));

        // 화질 pill opens the quality sheet.
        await _revealInBar(tester, quality);
        await tester.tap(quality);
        await _settle(tester);
        expect(find.text('화질 설정'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('quality-option-720')));
        await _settle(tester);
        expect(h.playback.qualityHeight, 720);
        expect(find.descendant(of: quality, matching: find.text('720p')), findsOneWidget);

        // 저장 opens unified sheet.
        await _revealInBar(tester, find.byKey(const ValueKey('player-save-button')));
        await tester.tap(find.byKey(const ValueKey('player-save-button')));
        await _settle(tester);
        expect(find.byKey(const ValueKey('player-save-sheet')), findsOneWidget);
        expect(find.byKey(const ValueKey('save-video')), findsOneWidget);
        expect(find.text('영상 받기'), findsOneWidget);
        expect(find.text('음성 받기'), findsOneWidget);
        Navigator.of(tester.element(find.byKey(const ValueKey('save-video')))).pop();
        await _settle(tester);

        // 재생 도구 → 재생목록에 추가 opens playlist sheet.
        await _revealInBar(tester, find.byKey(const ValueKey('player-more-button')));
        await tester.tap(find.byKey(const ValueKey('player-more-button')));
        await _settle(tester);
        expect(find.text('재생 도구'), findsWidgets);
        await tester.tap(find.byKey(const ValueKey('player-playlist-button')));
        await _settle(tester);
        expect(find.byKey(const ValueKey('player-save-sheet')), findsNothing);
        expect(find.byKey(const ValueKey('player-playlist-button')), findsNothing);
        Navigator.of(tester.element(bar)).pop();
        await _settle(tester);

        // 더보기 opens tools sheet with 배속 · 구간 반복 · 취침 타이머 · 외부 열기.
        final more = find.byKey(const ValueKey('player-more-button'));
        await _revealInBar(tester, more);
        await tester.tap(more);
        await _settle(tester);
        expect(find.text('배속'), findsOneWidget);
        expect(find.byKey(const ValueKey('tools-speed-1.5')), findsOneWidget);
        expect(find.text('반복 시작점 A 지정'), findsOneWidget);
        expect(find.textContaining('취침 타이머'), findsOneWidget);
        expect(find.byKey(const ValueKey('tools-open-external')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('tools-speed-1.5')));
        await _settle(tester);
        expect(h.playback.speed, 1.5);

        // 듣기 모드 toggles to 영상 보기 and hides 화질/목록 담기.
        await _revealInBar(tester, mode);
        await tester.tap(mode);
        await _settle(tester);
        expect(h.playback.audioOnly, isTrue);
        expect(find.descendant(of: mode, matching: find.text('영상')), findsOneWidget);
        expect(quality, findsNothing);

        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        h.state.dispose();
      });
    }

    testWidgets('live playback keeps LiveCaptureControl directly on the player', (tester) async {
      _size(tester, const Size(390, 900));
      await _androidSdk34();
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final h = await _harness();
      await h.state.initCapabilities();
      expect(h.state.capabilities.sdkInt, 34);
      await h.playback.open(
        const VideoItem(title: '연세중앙교회 실시간 방송', date: '', url: 'https://cdn.yonsei.or.kr/live.m3u8', category: '생방송'),
        isLive: true,
        liveAudioSource: LiveAudioSource.church,
      );
      await tester.pumpWidget(_app(h, const PlayerScreen()));
      await _settle(tester);
      expect(find.byKey(const ValueKey('player-action-bar')), findsOneWidget);
      expect(find.byKey(const ValueKey('player-save-button')), findsNothing);
      expect(find.byType(LiveCaptureControl), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });
  });

  group('5.26.182 home slimming', () {
    testWidgets('waiting live (open == false) is a compact 1-line bar; cards show 듣기 모드 + 저장',
        (tester) async {
      _size(tester, const Size(390, 1200));
      final h = await _harness(liveOpen: false, prefs: {
        'logosbox.resume_map': jsonEncode(_resume(_v1)),
      });
      await tester.pumpWidget(_app(h, const Scaffold(body: HomeScreen())));
      await _settle(tester);

      final bar = find.byKey(const ValueKey('home-live-waiting-bar'));
      expect(bar, findsOneWidget);
      expect(tester.getSize(bar).height, lessThanOrEqualTo(72));
      expect(find.text('방송 대기 · 주일예배 10:00'), findsOneWidget);
      expect(find.byKey(const ValueKey('home-live-tab-button')), findsOneWidget);
      expect(find.byTooltip('방송 상태 새로고침'), findsOneWidget);
      expect(find.text('미리보기'), findsNothing);
      expect(find.text('CTS 기독교TV 실시간 보기'), findsNothing);
      // 5.26.206: featured entry & topbar search are shown without duplicate quick chips.
      expect(find.text('설교 다시보기'), findsOneWidget);

      final cards = find.byType(VideoPosterCard);
      expect(cards, findsWidgets);
      expect(find.descendant(of: cards, matching: find.byTooltip('듣기 모드')), findsWidgets);
      expect(find.descendant(of: cards, matching: find.byKey(const ValueKey('card-slim-actions'))), findsWidgets);
      expect(find.descendant(of: cards, matching: find.byTooltip('저장')), findsWidgets);
      expect(find.text('영상 보기'), findsNothing);
      expect(find.text('영상 받기'), findsNothing);
      expect(find.text('음성 받기'), findsNothing);
      expect(find.text('재생목록에 추가'), findsNothing);

      // Continue-watching hairline progress on the home card with saved progress.
      final progress = find.byKey(const ValueKey('card-resume-progress'));
      expect(progress, findsOneWidget);
      expect(tester.widget<LinearProgressIndicator>(progress).value, closeTo(0.2, 0.001));
      expect(tester.getSize(progress).height, 3);

      // 저장 opens the video/audio choice sheet.
      await tester.tap(find.descendant(of: cards, matching: find.byKey(const ValueKey('card-save-button'))).first);
      await _settle(tester);
      expect(find.byKey(const ValueKey('card-save-sheet')), findsOneWidget);
      expect(find.text('영상 받기'), findsOneWidget);
      expect(find.text('음성 받기'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });

    testWidgets('open live keeps expanded 16:9 preview, muted default + 소리 켜기/음소거', (tester) async {
      _size(tester, const Size(390, 1200));
      final h = await _harness();
      await tester.pumpWidget(_app(h, const Scaffold(body: HomeScreen())));
      await _settle(tester);
      expect(find.byKey(const ValueKey('home-live-waiting-bar')), findsNothing);
      expect(find.text('방송 중'), findsOneWidget);
      expect(find.text('생방송 보기'), findsOneWidget);
      // 5.26.202: auto-started muted preview.
      expect(find.text('미리보기 끄기'), findsOneWidget);
      await _settle(tester);
      expect(h.playback.isMuted, isTrue);
      expect(h.current.lastVolume, 0.0);
      expect(find.text('소리 켜기'), findsOneWidget);
      await tester.tap(find.text('소리 켜기'));
      await _settle(tester);
      expect(h.playback.isMuted, isFalse);
      expect(find.text('음소거'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });

    testWidgets('library 이어보기 card shows thin progress bar for saved progress', (tester) async {
      _size(tester, const Size(390, 900));
      final h = await _harness(prefs: {'logosbox.resume_map': jsonEncode(_resume(_v1))});
      await tester.pumpWidget(_app(h, const Scaffold(body: LibraryScreen())));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('library-filter-resume')));
      await _settle(tester);
      final progress = find.byKey(const ValueKey('library-resume-progress'));
      expect(progress, findsOneWidget);
      expect(tester.widget<LinearProgressIndicator>(progress).value, closeTo(0.2, 0.001));
      expect(tester.getSize(progress).height, 3);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });
  });
}
