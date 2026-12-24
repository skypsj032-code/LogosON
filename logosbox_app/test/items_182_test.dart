
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/app.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/screens/library_screen.dart';
import 'package:logosbox_app/screens/live_screen.dart';
import 'package:logosbox_app/screens/player_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/widgets/cover_now_playing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

class _FakeController extends VideoPlayerController {
  _FakeController(String url, {this.isLive = false}) : super.networkUrl(Uri.parse(url));
  final bool isLive;
  bool disposed = false;

  @override
  Future<void> initialize() async {
    value = VideoPlayerValue(
      duration: isLive ? Duration.zero : const Duration(minutes: 50),
      size: const Size(1280, 720),
      isInitialized: true,
    );
  }

  @override
  Future<void> play() async {
    if (!disposed) value = value.copyWith(isPlaying: true);
  }

  @override
  Future<void> pause() async {
    if (!disposed) value = value.copyWith(isPlaying: false);
  }

  @override
  Future<void> seekTo(Duration position) async {
    if (!disposed) value = value.copyWith(position: position);
  }

  @override
  Future<void> setVolume(double volume) async {
    if (!disposed) value = value.copyWith(volume: volume.clamp(0.0, 1.0));
  }

  @override
  // ignore: must_call_super
  Future<void> dispose() async {
    disposed = true;
  }
}

http.Response _jsonOk(Object body) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      200,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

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
  title: '은혜의 찬양',
  date: '2026-12-10',
  url: 'https://cdn.yonsei.or.kr/202.mp4',
  seq: '202',
);

class _Harness {
  _Harness(this.playback, this.state);
  final PlaybackController playback;
  final AppState state;
}

Future<_Harness> _harness() async {
  SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true});
  final store = await LocalStore.open();
  final client = MockClient((req) async {
    final uri = req.url.toString();
    if (uri.contains('liveurl.php')) {
      return _jsonOk({
        'liveflag': 'Y',
        'url': 'https://cdn.yonsei.or.kr/live.m3u8',
        'livebr': '실시간 예배 방송 중',
      });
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
    if (uri.contains('tv_list.php')) {
      return _jsonOk([
        {'seq': 202, 'title': _v3.title, 'date': _v3.date, 'url': _v3.url},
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
  return _Harness(playback, state);
}

Widget _app(_Harness h) => LogosBoxApp(appState: h.state);

const _deepLink = MethodChannel('logoson/deep-link');

/// Cold start: MainActivity hands the pending route back from consumePendingRoute.
void _mockColdRoute(Map<String, String>? route) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_deepLink, (call) async {
    if (call.method == 'consumePendingRoute') return route;
    return null;
  });
}

/// Warm start: MainActivity.onNewIntent pushes "route" to Flutter.
Future<void> _sendWarmRoute(WidgetTester tester, Map<String, String> route) async {
  final data = const StandardMethodCodec()
      .encodeMethodCall(MethodCall('route', route));
  await tester.binding.defaultBinaryMessenger
      .handlePlatformMessage('logoson/deep-link', data, (_) {});
}

void _size(WidgetTester tester, double w, double h) {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = Size(w, h);
  addTearDown(tester.view.reset);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

int _selectedTab(WidgetTester tester) =>
    tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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
    _mockColdRoute(null);
  });

  group('notification route intents', () {
    testWidgets('cold start: live route opens Live tab', (tester) async {
      _size(tester, 390, 900);
      _mockColdRoute({'tab': 'live'});
      final h = await _harness();
      await tester.pumpWidget(_app(h));
      await _settle(tester);
      expect(_selectedTab(tester), 1);
      expect(find.byType(LiveScreen), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });

    testWidgets('cold start: library route opens Library tab', (tester) async {
      _size(tester, 390, 900);
      _mockColdRoute({'tab': 'library'});
      final h = await _harness();
      await tester.pumpWidget(_app(h));
      await _settle(tester);
      expect(_selectedTab(tester), 2);
      expect(find.byType(LibraryScreen), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });

    testWidgets('cold start: player route opens current player when a session exists',
        (tester) async {
      _size(tester, 390, 900);
      final h = await _harness();
      await h.playback.open(_v1);
      _mockColdRoute({'screen': 'player'});
      await tester.pumpWidget(_app(h));
      await _settle(tester);
      expect(find.byType(PlayerScreen), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });

    testWidgets('cold start: player route without session falls back to Live tab',
        (tester) async {
      _size(tester, 390, 900);
      _mockColdRoute({'screen': 'player'});
      final h = await _harness();
      await tester.pumpWidget(_app(h));
      await _settle(tester);
      expect(find.byType(PlayerScreen), findsNothing);
      expect(_selectedTab(tester), 1);
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });

    testWidgets('warm start: route switches Live -> Library -> Player', (tester) async {
      _size(tester, 390, 900);
      final h = await _harness();
      await tester.pumpWidget(_app(h));
      await _settle(tester);
      expect(_selectedTab(tester), 0);

      await _sendWarmRoute(tester, {'tab': 'live'});
      await _settle(tester);
      expect(_selectedTab(tester), 1);

      await _sendWarmRoute(tester, {'tab': 'library'});
      await _settle(tester);
      expect(_selectedTab(tester), 2);

      await h.playback.open(_v1);
      await _sendWarmRoute(tester, {'screen': 'player'});
      await _settle(tester);
      expect(find.byType(PlayerScreen), findsOneWidget);

      // A second player notification tap does not stack another player.
      await _sendWarmRoute(tester, {'screen': 'player'});
      await _settle(tester);
      expect(find.byType(PlayerScreen), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });

    testWidgets('warm start: schedule route opens Library and schedule manager',
        (tester) async {
      _size(tester, 390, 900);
      final h = await _harness();
      await tester.pumpWidget(_app(h));
      await _settle(tester);
      await _sendWarmRoute(tester, {'tab': 'library', 'screen': 'schedules'});
      await _settle(tester);
      expect(_selectedTab(tester), 2);
      expect(find.byType(BottomSheet).evaluate().isNotEmpty ||
          find.byType(Dialog).evaluate().isNotEmpty ||
          find.byType(AlertDialog).evaluate().isNotEmpty, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });
  });

  group('cover screen compact layout', () {
    test('cover viewport detection', () {
      expect(isCoverScreenSize(const Size(320, 320)), isTrue);
      expect(isCoverScreenSize(const Size(340, 400)), isTrue); // Z Flip square cover
      expect(isCoverScreenSize(const Size(360, 374)), isTrue); // Z Flip cover ~720x748px
      expect(isCoverScreenSize(const Size(320, 500)), isFalse); // tall narrow panel
      // Tall narrow Z Fold cover keeps the normal 4-tab shell.
      expect(isCoverScreenSize(const Size(340, 748)), isFalse);
      // Regular phones keep the normal shell.
      expect(isCoverScreenSize(const Size(360, 800)), isFalse);
      expect(isCoverScreenSize(const Size(384, 854)), isFalse);
      expect(isCoverScreenSize(const Size(412, 915)), isFalse);
      expect(isCoverScreenSize(const Size(915, 412)), isFalse);
    });

    testWidgets('340x748 Z Fold tall cover keeps compact NavigationBar with 더보기',
        (tester) async {
      _size(tester, 340, 748);
      final h = await _harness();
      await tester.pumpWidget(_app(h));
      await _settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.byType(CoverNowPlayingScreen), findsNothing);
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.descendant(of: find.byType(NavigationBar), matching: find.text('더보기')), findsOneWidget);
      await h.playback.open(_v2, playlist: const [_v1, _v2, _v3]);
      await _settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.byType(NavigationBar), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });

    for (final size in const [Size(320, 320), Size(340, 400)]) {
      final label = '${size.width.toInt()}x${size.height.toInt()}';
      testWidgets('idle square cover at $label no overflow + 전체 메뉴 opens tabs',
          (tester) async {
        _size(tester, size.width, size.height);
        final h = await _harness();
        await tester.pumpWidget(_app(h));
        await _settle(tester);
        expect(tester.takeException(), isNull);
        expect(find.byType(CoverNowPlayingScreen), findsOneWidget);
        expect(find.text('지금 재생 중'), findsOneWidget);
        expect(find.text('라이브 시청'), findsOneWidget);
        expect(find.byType(NavigationBar), findsNothing);
        expect(find.text('전체 메뉴'), findsOneWidget);

        await tester.tap(find.text('전체 메뉴'));
        await _settle(tester);
        expect(tester.takeException(), isNull);
        expect(find.byType(CoverNowPlayingScreen), findsNothing);
        expect(find.byType(NavigationBar), findsOneWidget);
        expect(find.descendant(of: find.byType(NavigationBar), matching: find.text('더보기')), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
        h.state.dispose();
      });

      testWidgets('playing square cover at $label no overflow',
          (tester) async {
        _size(tester, size.width, size.height);
        final h = await _harness();
        await h.playback.open(_v2, playlist: const [_v1, _v2, _v3]);
        await tester.pumpWidget(_app(h));
        await _settle(tester);
        expect(tester.takeException(), isNull);
        expect(find.byType(CoverNowPlayingScreen), findsOneWidget);
        expect(find.byKey(const ValueKey('cover-title')), findsOneWidget);
        for (final tip in ['이전 영상', '일시정지', '다음 영상', '음소거']) {
          expect(find.byTooltip(tip), findsOneWidget, reason: tip);
        }
        expect(find.text('라이브 시청'), findsOneWidget);
        expect(find.text('전체 메뉴'), findsOneWidget);

        await tester.tap(find.byTooltip('일시정지'));
        await _settle(tester);
        expect(h.playback.isPlaying, isFalse);
        await tester.tap(find.byTooltip('재생'));
        await _settle(tester);
        expect(h.playback.isPlaying, isTrue);

        await tester.tap(find.byTooltip('음소거'));
        await _settle(tester);
        expect(h.playback.isMuted, isTrue);

        await tester.tap(find.byTooltip('다음 영상'));
        await _settle(tester);
        expect(h.playback.currentVideo?.url, _v3.url);
        await tester.tap(find.byTooltip('이전 영상'));
        await _settle(tester);
        expect(h.playback.currentVideo?.url, _v2.url);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        h.state.dispose();
      });
    }

    testWidgets('cover live quick control starts live playback', (tester) async {
      _size(tester, 320, 320);
      final h = await _harness();
      await tester.pumpWidget(_app(h));
      await _settle(tester);
      await tester.tap(find.text('라이브 시청'));
      await _settle(tester);
      expect(h.playback.isLive, isTrue);
      expect(find.text('방송 중'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });

    testWidgets('전체 메뉴 choice resets after leaving the cover size', (tester) async {
      _size(tester, 320, 320);
      final h = await _harness();
      await tester.pumpWidget(_app(h));
      await _settle(tester);
      await tester.tap(find.text('전체 메뉴'));
      await _settle(tester);
      expect(find.byType(NavigationBar), findsOneWidget);

      tester.view.physicalSize = const Size(384, 854);
      await _settle(tester);
      expect(find.byType(NavigationBar), findsOneWidget);

      tester.view.physicalSize = const Size(320, 320);
      await _settle(tester);
      expect(find.byType(CoverNowPlayingScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });

    testWidgets('regular phone keeps normal shell', (tester) async {
      _size(tester, 384, 854);
      final h = await _harness();
      await tester.pumpWidget(_app(h));
      await _settle(tester);
      expect(find.byType(CoverNowPlayingScreen), findsNothing);
      expect(find.byType(NavigationBar), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });
  });
}
