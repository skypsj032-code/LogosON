import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/screens/player_screen.dart';
import 'package:logosbox_app/screens/playlists_screen.dart';
import 'package:logosbox_app/screens/praise_hub_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/audio_preferences_209.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:logosbox_app/widgets/sanctuary_widgets.dart';
import 'package:logosbox_app/widgets/whats_new_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

class _FakeController extends VideoPlayerController {
  _FakeController(String url) : super.networkUrl(Uri.parse(url));

  @override
  Future<void> initialize() async {
    value = VideoPlayerValue(
      duration: const Duration(minutes: 50),
      size: const Size(1280, 720),
      isInitialized: true,
    );
  }

  @override
  Future<void> play() async => value = value.copyWith(isPlaying: true);
  @override
  Future<void> pause() async => value = value.copyWith(isPlaying: false);
  @override
  Future<void> seekTo(Duration position) async =>
      value = value.copyWith(position: position, isCompleted: false);
  @override
  Future<void> setPlaybackSpeed(double speed) async => value = value.copyWith(playbackSpeed: speed);
  @override
  Future<void> setVolume(double volume) async => value = value.copyWith(volume: volume.clamp(0.0, 1.0));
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

const _v1 = VideoItem(title: '주일 2부 예배 - 믿음의 역사', date: '2026-12-14', url: 'https://cdn.yonsei.or.kr/101.mp4', seq: '101', category: '예배');
const _v2 = VideoItem(title: '주일 3부 예배 - 은혜의 자리', date: '2026-12-14', url: 'https://cdn.yonsei.or.kr/102.mp4', seq: '102', category: '예배');
const _v3 = VideoItem(title: '수요 예배 - 기도의 능력', date: '2026-12-16', url: 'https://cdn.yonsei.or.kr/103.mp4', seq: '103', category: '예배');

http.Response _jsonOk(Object body) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      200,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

class _H {
  _H(this.playback, this.state);
  final PlaybackController playback;
  final AppState state;
  _FakeController get current => playback.controller! as _FakeController;
}

Future<_H> _harness({Map<String, Object> prefs = const {}}) async {
  SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true, ...prefs});
  final store = await LocalStore.open();
  final client = MockClient((req) async {
    final uri = req.url.toString();
    if (uri.contains('liveurl.php')) {
      return _jsonOk({'liveflag': 'N', 'url': '', 'livebr': '주일예배 10:00'});
    }
    if (uri.contains('tv_home.php')) return _jsonOk(<Object>[]);
    if (uri.contains('v1/trends')) return _jsonOk({'terms': <String>[]});
    return http.Response('Not found', 404);
  });
  final playback = PlaybackController(
    store: store,
    controllerBuilder: (video, isLive) => _FakeController(video.url),
  );
  final state = AppState(
    store: store,
    api: ChurchApi(client: client),
    guideApi: ChurchGuideApi(client: client),
    playback: playback,
  );
  return _H(playback, state);
}

Widget _app(_H h, Widget home) => AppStateScope(
      state: h.state,
      child: AnimatedBuilder(
        animation: h.state,
        builder: (_, _) => MaterialApp(theme: LogosTheme.build(Brightness.light), home: home),
      ),
    );

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void _size(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    AudioPreferences209.instance.resetForTest();
  });

  for (final width in [320.0, 390.0]) {
    for (final existing in [false, true]) {
      testWidgets('bulk playlist sheet scrolls at $width existing=$existing', (tester) async {
        _size(tester, Size(width, 720));
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final h = await _harness();
        if (existing) await h.state.createPlaylist('Bulk target');
        await tester.pumpWidget(_app(h, Builder(builder: (context) => Scaffold(
          body: TextButton(onPressed: () => showAddVideosToPlaylistSheet(context, const [_v1, _v2]), child: const Text('Open bulk')),
        ))));
        await tester.tap(find.text('Open bulk'));
        await _settle(tester);
        expect(tester.takeException(), isNull);
        if (existing) {
          final target = find.text('Bulk target');
          await tester.ensureVisible(target);
          await tester.tap(target);
          await _settle(tester);
          expect(h.state.userPlaylists.single.videos.length, 2);
        } else {
          final empty = find.textContaining('\uc544\uc9c1 \ub9cc\ub4e0 \uc7ac\uc0dd\ubaa9\ub85d\uc774 \uc5c6\uc5b4\uc694');
          await tester.ensureVisible(empty);
          expect(tester.getRect(empty).bottom, lessThanOrEqualTo(720));
          await tester.ensureVisible(find.byKey(const ValueKey('playlist-bulk-create')));
          await tester.tap(find.byKey(const ValueKey('playlist-bulk-create')));
          await _settle(tester);
          await tester.enterText(find.byType(TextField).last, 'Bulk new');
          await tester.tap(find.text('\ub9cc\ub4e4\uae30'));
          await _settle(tester);
          expect(h.state.userPlaylists.single.videos.length, 2);
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
        h.state.dispose();
        debugDefaultTargetPlatformOverride = null;
      });
    }
  }

  group('5.26.209 player 5-column bar', () {
    for (final width in [320.0, 360.0, 412.0]) {
      testWidgets('fixed 듣기 · 반복 · 담기 · 저장 · 더보기 without horizontal scroll (${width.toInt()}dp)', (tester) async {
        _size(tester, Size(width, 860));
        final h = await _harness();
        await h.playback.open(_v1, playlist: const [_v1, _v2]);
        await tester.pumpWidget(_app(h, const PlayerScreen()));
        await _settle(tester);

        final bar = find.byKey(const ValueKey('player-action-bar'));
        expect(bar, findsOneWidget);
        expect(find.descendant(of: bar, matching: find.byType(Scrollable)), findsNothing);
        final keys = ['player-mode-button', 'player-repeat-button', 'player-queue-button', 'player-save-button', 'player-more-button'];
        final labels = ['듣기', '반복', '담기', '저장', '더보기'];
        final rect = tester.getRect(bar);
        var prev = double.negativeInfinity;
        for (var i = 0; i < keys.length; i++) {
          final f = find.byKey(ValueKey(keys[i]));
          expect(f, findsOneWidget, reason: keys[i]);
          expect(find.descendant(of: f, matching: find.text(labels[i])), findsOneWidget, reason: labels[i]);
          final r = tester.getRect(f);
          expect(r.left, greaterThan(prev));
          prev = r.left;
          expect(r.left, greaterThanOrEqualTo(rect.left - 0.5));
          expect(r.right, lessThanOrEqualTo(rect.right + 0.5));
          expect(r.height, greaterThanOrEqualTo(48));
        }
        // 화질 is fixed on the top app bar; the duplicated 배속 pill is gone.
        final quality = find.byKey(const ValueKey('quality-panel-button'));
        expect(quality, findsOneWidget);
        expect(find.descendant(of: bar, matching: quality), findsNothing);
        expect(find.text('배속 · 1.0x'), findsNothing);
        expect(find.byKey(const ValueKey('player-speed-button')), findsOneWidget);
        expect(find.descendant(of: bar, matching: find.byKey(const ValueKey('player-bookmark-button'))), findsNothing);
        // Big 다음 영상 box is hidden unless the autoplay countdown is running.
        expect(find.text('다음 영상'), findsNothing);
        expect(find.text('지금 재생'), findsNothing);
        expect(find.byKey(const ValueKey('player-autoplay-slim-bar')), findsNothing);
        expect(tester.takeException(), isNull);
        debugDefaultTargetPlatformOverride = null;
      await tester.pumpWidget(const SizedBox.shrink());
        h.state.dispose();
      });
    }

    testWidgets('더보기 sheet keeps bookmark and tools; sleep timer is direct input only', (tester) async {
      _size(tester, const Size(390, 900));
      final h = await _harness();
      await h.playback.open(_v1);
      await tester.pumpWidget(_app(h, const PlayerScreen()));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('player-more-button')));
      await _settle(tester);
      for (final key in ['player-bookmark-button', 'tools-share', 'tools-ai-note', 'tools-transcript', 'tools-audio-settings', 'sleep-minutes-input']) {
        final f = find.byKey(ValueKey(key));
        await tester.ensureVisible(f);
        expect(f, findsOneWidget, reason: key);
      }
      expect(find.byKey(const ValueKey('sleep-end-of-sermon')), findsOneWidget);
      for (final preset in ['15분', '30분', '60분', '90분']) {
        expect(find.widgetWithText(TextButton, preset), findsNothing, reason: preset);
      }
      await tester.ensureVisible(find.byKey(const ValueKey('sleep-minutes-input')));
      await tester.enterText(find.byKey(const ValueKey('sleep-minutes-input')), '25');
      await tester.tap(find.byKey(const ValueKey('sleep-minutes-apply')));
      await _settle(tester);
      expect(h.playback.sleepAt, isNotNull);
      expect(tester.takeException(), isNull);
      debugDefaultTargetPlatformOverride = null;
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });

    testWidgets('담기 sheet offers 현재 재생목록에 바로 추가 and 다음에 바로 재생', (tester) async {
      _size(tester, const Size(390, 900));
      final h = await _harness();
      await h.playback.open(_v1, playlist: const [_v1]);
      await tester.pumpWidget(_app(h, const PlayerScreen()));
      await _settle(tester);
      // Use the sheet for another video while _v1 plays.
      final context = tester.element(find.byKey(const ValueKey('player-action-bar')));
      // ignore: use_build_context_synchronously
      unawaited(showAddToPlaylistSheet(context, _v2));
      await _settle(tester);
      expect(find.byKey(const ValueKey('queue-add-end')), findsOneWidget);
      expect(find.byKey(const ValueKey('queue-add-next')), findsOneWidget);
      expect(find.text('현재 재생목록에 바로 추가'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('queue-add-next')));
      await _settle(tester);
      expect(h.playback.playlist.map((v) => v.url), [_v1.url, _v2.url]);
      expect(h.playback.currentVideo?.url, _v1.url);
      debugDefaultTargetPlatformOverride = null;
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });
  });

  group('5.26.209 repeat mode and queue', () {
    test('repeat cycles off → one → all → off and persists', () async {
      final h = await _harness();
      await Future<void>.delayed(Duration.zero);
      expect(h.playback.repeatMode, QueueRepeatMode.off);
      await h.playback.cycleRepeatMode();
      expect(h.playback.repeatMode, QueueRepeatMode.one);
      await h.playback.cycleRepeatMode();
      expect(h.playback.repeatMode, QueueRepeatMode.all);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('logoson.repeat_mode_209'), 'all');
      await h.playback.cycleRepeatMode();
      expect(h.playback.repeatMode, QueueRepeatMode.off);
      expect(QueueRepeatMode.fromStorage('one'), QueueRepeatMode.one);
      h.state.dispose();
    });

    test('한곡 반복 restarts the same item when it ends', () async {
      final h = await _harness();
      await h.playback.open(_v1, playlist: const [_v1, _v2]);
      await h.playback.setRepeatMode(QueueRepeatMode.one);
      final c = h.current;
      c.value = c.value.copyWith(position: c.value.duration, isPlaying: false, isCompleted: true);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(h.playback.currentVideo?.url, _v1.url);
      expect(h.playback.autoplaySeconds, isNull);
      expect(h.playback.position, Duration.zero);
      h.state.dispose();
    });

    test('전체 반복 wraps from the last item to the first', () async {
      final h = await _harness();
      await h.playback.open(_v2, playlist: const [_v1, _v2]);
      expect(h.playback.nextVideo, isNull);
      await h.playback.setRepeatMode(QueueRepeatMode.all);
      expect(h.playback.nextVideo?.url, _v1.url);
      h.state.dispose();
    });

    test('addToCurrentQueue appends or inserts next without changing the current item', () async {
      final h = await _harness();
      await h.playback.open(_v1, playlist: const [_v1, _v2]);
      expect(h.playback.addToCurrentQueue(_v3), isTrue);
      expect(h.playback.playlist.map((v) => v.url), [_v1.url, _v2.url, _v3.url]);
      const v4 = VideoItem(title: '금요 예배', date: '', url: 'https://cdn.yonsei.or.kr/104.mp4');
      expect(h.playback.addToCurrentQueue(v4, playNext: true), isTrue);
      expect(h.playback.playlist.map((v) => v.url), [_v1.url, v4.url, _v2.url, _v3.url]);
      expect(h.playback.nextVideo?.url, v4.url);
      expect(h.playback.currentVideo?.url, _v1.url);
      expect(h.playback.addToCurrentQueue(_v1), isFalse);
      h.state.dispose();
    });
  });

  group('5.26.209 찬양 hub', () {
    test('filters map to the confirmed YBSTV codes', () {
      expect(PraiseFilter.values.map((f) => f.label), ['전체', '예배 찬양', '예물찬양 · 특송', '찬양대', '찬양기도 · 집회']);
      expect(PraiseFilter.worship.codes, ['BS202']);
      expect(PraiseFilter.offering.codes, ['BS203', 'BS204']);
      expect(PraiseFilter.choir.codes, ['BS201']);
      expect(PraiseFilter.prayer.codes, ['BS111', 'BS200']);
    });

    testWidgets('shows 5 filter chips, 전체 듣기 and 셔플 재생', (tester) async {
      _size(tester, const Size(390, 900));
      final h = await _harness();
      final loaded = <String>[];
      await tester.pumpWidget(_app(
        h,
        PraiseHubScreen(loader: (code) async {
          loaded.add(code);
          return [YbsVideo(title: '찬양 $code', pageUrl: 'https://ybs.example/$code', thumbnail: '', date: '2026-12-20')];
        }),
      ));
      await _settle(tester);
      for (final f in PraiseFilter.values) {
        expect(find.byKey(ValueKey('praise-filter-${f.name}')), findsOneWidget, reason: f.label);
        expect(find.text(f.label), findsWidgets);
      }
      expect(find.byKey(const ValueKey('praise-play-all')), findsOneWidget);
      expect(find.byKey(const ValueKey('praise-shuffle')), findsOneWidget);
      expect(find.text('전체 듣기'), findsOneWidget);
      expect(find.text('셔플 재생'), findsOneWidget);
      expect(loaded.toSet(), PraiseFilter.all.codes.toSet());
      await tester.tap(find.byKey(const ValueKey('praise-filter-choir')));
      await _settle(tester);
      expect(find.text('찬양 BS201'), findsOneWidget);
      expect(tester.takeException(), isNull);
      debugDefaultTargetPlatformOverride = null;
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });
  });

  group('5.26.209 badges, OLED, version, watch', () {
    test('90% watched marks 완청', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = AudioPreferences209.instance;
      await prefs.load();
      expect(prefs.isCompleted('k1'), isFalse);
      await prefs.markCompleted('k1');
      expect(prefs.isCompleted('k1'), isTrue);
    });

    testWidgets('완청 badge shows on a completed card', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await AudioPreferences209.instance.load();
      await AudioPreferences209.instance.markCompleted(_v1.resumeKey);
      await tester.pumpWidget(MaterialApp(
        theme: LogosTheme.build(Brightness.light),
        home: Scaffold(body: VideoPosterCard(video: _v1, onPlay: () {})),
      ));
      await tester.pump();
      expect(find.byKey(const ValueKey('card-completed-badge')), findsOneWidget);
      expect(find.text('완청'), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });

    test('OLED worship mode persists and empty toggles are hidden', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = AudioPreferences209.instance;
      expect(prefs.oledWorship, isFalse);
      await prefs.setOledWorship(true);
      expect(prefs.oledWorship, isTrue);
      final player = File('lib/screens/player_screen.dart').readAsStringSync();
      final settings = File('lib/screens/settings_screen.dart').readAsStringSync();
      expect(player, isNot(contains('audio-skip-silence-toggle')));
      expect(settings, isNot(contains('settings-worship-lead')));
      expect(settings, contains('settings-oled-worship'));
    });

    test('version 5.26.209 (11067) and watch 5.26.26 (11067) keep the package name', () {
      expect(kCurrentReleaseVersion, '5.26.227');
      expect(kWhatsNewNotes['5.26.209'], isNotEmpty);
      expect(File('pubspec.yaml').readAsStringSync(), contains('version: 5.26.227+11084'));
      final props = File('../church-tv-mod/logosbox_version.properties').readAsStringSync();
      expect(props, contains('versionCode=11084'));
      expect(props, contains('versionName=5.26.227'));
      expect(props, contains('wearVersionName=5.26.27'));
      final wear = File('../church-tv-mod/wear/build.gradle').readAsStringSync();
      expect(wear, contains("applicationId 'yonsei_church.yonsei.tv.mod'"));
      expect(wear, contains("getProperty('versionCode')"));
      expect(wear, contains('wearVersionName'));
    });
  });
}
