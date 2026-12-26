import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/app.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/screens/home_screen.dart';
import 'package:logosbox_app/screens/library_screen.dart';
import 'package:logosbox_app/screens/more_screen.dart';
import 'package:logosbox_app/screens/player_screen.dart';
import 'package:logosbox_app/screens/playlists_screen.dart';
import 'package:logosbox_app/screens/settings_screen.dart';
import 'package:logosbox_app/screens/video_search_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:logosbox_app/widgets/cover_now_playing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

class _FakeController extends VideoPlayerController {
  _FakeController(String url, {this.isLive = false}) : super.networkUrl(Uri.parse(url));
  final bool isLive;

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
  Future<void> setVolume(double volume) async =>
      value = value.copyWith(volume: volume.clamp(0.0, 1.0));
  @override
  bool isVideoTrackSupportAvailable() => true;
  @override
  Future<List<VideoTrack>> getVideoTracks() async => const [
        VideoTrack(id: 'a', isSelected: true, width: 1920, height: 1080),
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
const _v3 = VideoItem(
  title: '수요 예배 - 기도의 능력',
  date: '2026-12-16',
  url: 'https://cdn.yonsei.or.kr/103.mp4',
  seq: '103',
  category: '예배',
);

http.Response _jsonOk(Object body) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      200,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

class _H {
  _H(this.playback, this.state);
  final PlaybackController playback;
  final AppState state;
}

Future<_H> _harness({Map<String, Object> prefs = const {}}) async {
  SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true, ...prefs});
  final store = await LocalStore.open();
  final client = MockClient((req) async {
    final uri = req.url.toString();
    if (uri.contains('liveurl.php')) {
      return _jsonOk({'liveflag': 'Y', 'url': 'https://cdn.yonsei.or.kr/live.m3u8', 'livebr': '실시간 예배 방송 중'});
    }
    if (uri.contains('tv_home.php')) {
      return _jsonOk([
        {
          'key': 'B139',
          'category': '예배',
          'items': [
            {
              'videos': [
                for (final v in [_v1, _v2, _v3])
                  {'seq': int.parse(v.seq), 'title': v.title, 'date': v.date, 'url': v.url},
              ],
            },
          ],
        },
      ]);
    }
    if (uri.contains('v1/trends')) return _jsonOk({'terms': <String>[]});
    return http.Response('Not found', 404);
  });
  final playback = PlaybackController(
    store: store,
    controllerBuilder: (video, isLive) => _FakeController(video.url, isLive: isLive),
  );
  final state = AppState(
    store: store,
    api: ChurchApi(client: client),
    guideApi: ChurchGuideApi(client: client),
    playback: playback,
  );
  return _H(playback, state);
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

final _nativeCalls = <MethodCall>[];

Future<void> _android() async {
  debugDefaultTargetPlatformOverride = TargetPlatform.android;
  _nativeCalls.clear();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('com.church.logosbox/native_engine'),
    (call) async {
      _nativeCalls.add(call);
      if (call.method == 'getCapabilities') return {'platform': 'android', 'sdkInt': 34};
      if (call.method == 'liveCaptureStatuses') {
        return {'audio': {'state': 'idle'}, 'video': {'state': 'idle'}};
      }
      if (call.method == 'listRecordings') return <Map<Object?, Object?>>[];
      if (call.method == 'phonePage') return true;
      return null;
    },
  );
}

Future<void> _revealInBar(WidgetTester tester, Finder target) async {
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
  if (target.evaluate().isNotEmpty) {
    await tester.ensureVisible(target);
    await _settle(tester);
  }
}

final _bookmarks = [
  {
    'id': 'bm_a',
    'videoKey': _v1.resumeKey,
    'video': _v1.toJson(),
    'positionMs': 754000,
    'memo': '은혜받은 구절',
    'createdAtMs': 2,
  },
];

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('com.church.logosbox/native_engine'), null);
  });

  group('5.26.184 delete safety (M1–M4)', () {
    testWidgets('M1 player bookmark delete asks first; 취소 keeps it', (tester) async {
      _size(tester, const Size(390, 844));
      final h = await _harness(prefs: {'logosbox.sermon_bookmarks': jsonEncode(_bookmarks)});
      await h.playback.open(_v1, playlist: const [_v1]);
      await tester.pumpWidget(_app(h, const PlayerScreen()));
      await _settle(tester);
      final pill = find.byKey(const ValueKey('player-bookmark-button'));
      await _revealInBar(tester, pill);
      await tester.tap(pill);
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('bookmark-delete-bm_a')));
      await _settle(tester);
      expect(find.text('이 북마크를 삭제할까요?'), findsOneWidget);
      expect(h.state.bookmarks, hasLength(1));
      await tester.tap(find.widgetWithText(TextButton, '취소'));
      await _settle(tester);
      expect(h.state.bookmarks, hasLength(1));
      await tester.tap(find.byKey(const ValueKey('bookmark-delete-bm_a')));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('bookmark-delete-confirm')));
      await _settle(tester);
      expect(h.state.bookmarks, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });

    testWidgets('M1 library bookmark delete asks first', (tester) async {
      _size(tester, const Size(390, 900));
      final h = await _harness(prefs: {'logosbox.sermon_bookmarks': jsonEncode(_bookmarks)});
      await tester.pumpWidget(_app(h, const Scaffold(body: LibraryScreen())));
      await _settle(tester);
      final chip = find.byKey(const ValueKey('library-filter-bookmarks'));
      await tester.ensureVisible(chip);
      await tester.tap(chip);
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('library-bookmark-delete-bm_a')));
      await _settle(tester);
      expect(find.text('이 북마크를 삭제할까요?'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, '취소'));
      await _settle(tester);
      expect(h.state.bookmarks, hasLength(1));
      await tester.tap(find.byKey(const ValueKey('library-bookmark-delete-bm_a')));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('bookmark-delete-confirm')));
      await _settle(tester);
      expect(h.state.bookmarks, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });

    testWidgets('M3 더보기 최근 검색어 지우기 / 이어보기 기록 지우기 ask first', (tester) async {
      _size(tester, const Size(390, 1400));
      final h = await _harness(prefs: {
        'logosbox.recent_searches': <String>['믿음', '은혜'],
        'logosbox.resume_map': jsonEncode({
          _v1.resumeKey: {
            'key': _v1.resumeKey,
            'title': _v1.title,
            'url': _v1.url,
            'date': _v1.date,
            'thumbnail': '',
            'positionMs': 60000,
            'durationMs': 3000000,
            'updatedAtMs': 1,
          },
        }),
      });
      await tester.pumpWidget(_app(h, const Scaffold(body: MoreScreen())));
      await _settle(tester);
      expect(h.state.recentSearches, hasLength(2));
      expect(h.state.sortedResumeList, hasLength(1));

      await tester.ensureVisible(find.text('최근 검색어 지우기'));
      await tester.tap(find.text('최근 검색어 지우기'));
      await _settle(tester);
      expect(find.text('최근 검색어를 모두 지울까요?'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, '취소'));
      await _settle(tester);
      expect(h.state.recentSearches, hasLength(2));
      await tester.tap(find.text('최근 검색어 지우기'));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('clear-searches-confirm')));
      await _settle(tester);
      expect(h.state.recentSearches, isEmpty);
      expect(find.text('최근 검색어를 모두 지웠어요.'), findsOneWidget);

      await tester.tap(find.text('기록 지우기'));
      await _settle(tester);
      expect(find.text('이어보기 기록을 모두 지울까요?'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, '취소'));
      await _settle(tester);
      expect(h.state.sortedResumeList, hasLength(1));
      await tester.tap(find.text('기록 지우기'));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('clear-resume-confirm')));
      await _settle(tester);
      expect(h.state.sortedResumeList, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });

    testWidgets('M4 검색 최근 검색어 모두 지우기 asks first', (tester) async {
      _size(tester, const Size(390, 900));
      final h = await _harness(prefs: {'logosbox.recent_searches': <String>['믿음', '은혜']});
      await tester.pumpWidget(_app(h, const VideoSearchScreen()));
      await _settle(tester);
      await tester.tap(find.text('모두 지우기'));
      await _settle(tester);
      expect(find.text('최근 검색어를 모두 지울까요?'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, '취소'));
      await _settle(tester);
      expect(h.state.recentSearches, hasLength(2));
      await tester.tap(find.text('모두 지우기'));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('clear-searches-confirm')));
      await _settle(tester);
      expect(h.state.recentSearches, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });
  });

  testWidgets('L6 playlist remove shows 되돌리기 and restores original position', (tester) async {
    _size(tester, const Size(390, 900));
    final h = await _harness(prefs: {
      'logosbox.user_playlists': jsonEncode([
        UserPlaylist(id: 'pl_1', name: '주일 설교', videos: const [_v1, _v2, _v3], createdAtMs: 1).toJson(),
      ]),
    });
    await tester.pumpWidget(_app(h, const PlaylistDetailScreen(playlistId: 'pl_1')));
    await _settle(tester);
    await tester.tap(find.byTooltip('목록에서 빼기').at(1));
    await _settle(tester);
    expect(h.state.userPlaylists.single.videos.map((v) => v.url), [_v1.url, _v3.url]);
    expect(find.text('‘주일 설교’에서 뺐어요'), findsOneWidget);
    await tester.tap(find.text('되돌리기'));
    await _settle(tester);
    expect(h.state.userPlaylists.single.videos.map((v) => v.url), [_v1.url, _v2.url, _v3.url]);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    h.state.dispose();
  });

  for (final width in [320.0, 360.0, 390.0]) {
    testWidgets('M5/L1/L2 action bar: 재생 도구 label, no 목록 담기, 재생목록에 추가 in sheet (${width.toInt()}dp)',
        (tester) async {
      _size(tester, Size(width, 844));
      final h = await _harness();
      await h.playback.open(_v1, playlist: const [_v1, _v2]);
      await tester.pumpWidget(_app(h, const PlayerScreen()));
      await _settle(tester);
      final bar = find.byKey(const ValueKey('player-action-bar'));
      expect(find.descendant(of: bar, matching: find.text('더보기')), findsNothing);
      expect(find.descendant(of: bar, matching: find.text('목록 담기')), findsNothing);
      expect(find.descendant(of: bar, matching: find.byKey(const ValueKey('player-playlist-button'))),
          findsNothing);
      // Order: 듣기 모드 · 저장 · 북마크 · 배속 · 화질 · 재생 도구.
      final keys = [
        'player-mode-button',
        'player-save-button',
        'player-bookmark-button',
        'player-speed-button',
        'quality-panel-button',
        'player-more-button',
      ];
      final xs = <double>[];
      for (final k in keys) {
        final f = find.byKey(ValueKey(k));
        await _revealInBar(tester, f);
        xs.add(tester.getTopLeft(f).dx - tester.getTopLeft(bar).dx +
            tester.state<ScrollableState>(find.descendant(of: bar, matching: find.byType(Scrollable))).position.pixels);
      }
      for (var i = 1; i < xs.length; i++) {
        expect(xs[i], greaterThan(xs[i - 1]), reason: keys[i]);
      }
      // Horizontal scrolling inside the 1-row bar is intentional when 6 pills do not fit.
      // Every pill can be scrolled fully into view, with no RenderFlex overflow.
      final barRect = tester.getRect(bar);
      for (final k in keys) {
        final f = find.byKey(ValueKey(k));
        await _revealInBar(tester, f);
        final r = tester.getRect(f);
        expect(r.left, greaterThanOrEqualTo(barRect.left - 0.5), reason: k);
        expect(r.right, lessThanOrEqualTo(barRect.right + 0.5), reason: k);
        expect(r.height, greaterThanOrEqualTo(48), reason: k);
      }
      // 듣기 모드 · 저장 are fully visible, and 북마크 starts on screen, without scrolling.
      await _revealInBar(tester, find.byKey(const ValueKey('player-mode-button')));
      for (final k in keys.take(2)) {
        final r = tester.getRect(find.byKey(ValueKey(k)));
        expect(r.left, greaterThanOrEqualTo(barRect.left - 0.5), reason: k);
        expect(r.right, lessThanOrEqualTo(barRect.right + 0.5), reason: k);
      }
      final bookmarkRect = tester.getRect(find.byKey(const ValueKey('player-bookmark-button')));
      expect(bookmarkRect.left, lessThan(barRect.right), reason: '북마크 starts inside the bar');
      expect(tester.takeException(), isNull);
      final more = find.byKey(const ValueKey('player-more-button'));
      await _revealInBar(tester, more);
      expect(find.descendant(of: more, matching: find.text('재생 도구')), findsOneWidget);
      final barScrollable = tester.state<ScrollableState>(
        find.descendant(of: bar, matching: find.byType(Scrollable)),
      );
      expect(barScrollable.position.axis, Axis.horizontal);
      await tester.tap(more);
      await _settle(tester);
      final add = find.byKey(const ValueKey('player-playlist-button'));
      expect(add, findsOneWidget);
      expect(find.descendant(of: add, matching: find.text('재생목록에 추가')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
      debugDefaultTargetPlatformOverride = null;
    });
  }

  testWidgets('M7 cover 전체 메뉴 button is at least 48dp tall', (tester) async {
    _size(tester, const Size(340, 400));
    final h = await _harness();
    await tester.pumpWidget(_app(h, CoverNowPlayingScreen(onOpenFullApp: () {})));
    await _settle(tester);
    final button = find.byKey(const ValueKey('cover-open-full-app'));
    expect(button, findsOneWidget);
    expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    h.state.dispose();
  });

  testWidgets('M8 backup wording has no JSON', (tester) async {
    _size(tester, const Size(390, 2400));
    await _android();
    final h = await _harness();
    await h.state.initCapabilities();
    await tester.pumpWidget(_app(h, const SettingsScreen()));
    await _settle(tester);
    expect(find.text('설정·재생목록·예약·북마크를 백업 파일로 저장'), findsOneWidget);
    expect(find.text('저장해 둔 백업 파일에서 불러오기'), findsOneWidget);
    expect(find.textContaining('JSON'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    h.state.dispose();
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('L7 dark LIVE badge keeps white text on #D92643 (>= 4.5:1)', (tester) async {
    _size(tester, const Size(390, 1200));
    final h = await _harness();
    await tester.pumpWidget(_app(h, const Scaffold(body: HomeScreen()), brightness: Brightness.dark));
    await _settle(tester);
    // 5.26.202: auto-started muted preview.
    expect(find.text('미리보기 끄기'), findsOneWidget);
    final text = find.byKey(const ValueKey('home-live-badge-text'));
    expect(text, findsOneWidget);
    final badge = tester.widget<Container>(
      find.ancestor(of: text, matching: find.byType(Container)).first,
    );
    final bg = (badge.decoration! as BoxDecoration).color!;
    expect(bg, const Color(0xFFD92643));
    expect(_contrast(bg, tester.widget<Text>(text).style!.color!), greaterThanOrEqualTo(4.5));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    h.state.dispose();
  });

  for (final width in [320.0, 360.0]) {
    testWidgets('M6 library legacy recovery button fits (${width.toInt()}dp)', (tester) async {
      _size(tester, Size(width, 1200));
      await _android();
      final h = await _harness();
      await h.state.initCapabilities();
      await tester.pumpWidget(_app(h, const Scaffold(body: LibraryScreen())));
      await _settle(tester);
      final button = find.byKey(const ValueKey('library-legacy-recovery'));
      expect(button, findsOneWidget);
      expect(find.text('예전 녹화 복구'), findsOneWidget);
      expect(find.text('파일 관리'), findsNothing);
      expect(tester.getRect(button).right, lessThanOrEqualTo(width));
      expect(tester.takeException(), isNull);
      await tester.tap(button);
      await _settle(tester);
      final call = _nativeCalls.lastWhere((c) => c.method == 'phonePage');
      expect((call.arguments as Map)['page'], 'library');
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
      debugDefaultTargetPlatformOverride = null;
    });
  }

  testWidgets('bottom tab 4 stays 더보기', (tester) async {
    _size(tester, const Size(390, 844));
    final h = await _harness();
    await tester.pumpWidget(LogosBoxApp(appState: h.state));
    await _settle(tester);
    final nav = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect((nav.destinations[3] as NavigationDestination).label, '더보기');
    await tester.pumpWidget(const SizedBox.shrink());
    h.state.dispose();
  });
}
