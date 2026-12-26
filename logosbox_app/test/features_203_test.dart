import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/app.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/data/sermon_series.dart';
import 'package:logosbox_app/screens/player_screen.dart';
import 'package:logosbox_app/screens/sermon_series_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:logosbox_app/widgets/whats_new_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

VideoItem _v(String title, String date, String file) => VideoItem(
      title: title,
      date: date,
      url: 'https://ybsvod.vcast.im/vod/$file/index.m3u8',
      thumbnail: '',
    );

Map<String, Object> _json(VideoItem v) => {
      'title': v.title,
      'date': v.date,
      'url': v.url,
      'thumbnail': v.thumbnail,
    };

class _FakePlayer extends VideoPlayerController {
  _FakePlayer() : super.networkUrl(Uri.parse('https://example.test/main.mp4'));

  @override
  Future<void> initialize() async {
    value = const VideoPlayerValue(
      duration: Duration(minutes: 10),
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
  Future<void> setLooping(bool looping) async {}

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> setPlaybackSpeed(double speed) async {}

  @override
  Future<Duration> get position async => value.position;
}

Future<AppState> _state({PlaybackController Function(LocalStore store)? playback}) async {
  SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true});
  final store = await LocalStore.open();
  final client = MockClient((req) async {
    if (req.url.path.endsWith('tv_list.php') && req.url.queryParameters['key'] == 'B139') {
      return http.Response(jsonEncode(const <VideoItem>[].map(_json).toList()), 200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    }
    return http.Response('[]', 200);
  });
  return AppState(
    store: store,
    api: ChurchApi(client: client),
    guideApi: ChurchGuideApi(client: client),
    playback: playback?.call(store) ?? PlaybackController(store: store, enableVideoPlugin: false),
  );
}

Widget _app(AppState s, Widget home) => AppStateScope(
      state: s,
      child: MaterialApp(theme: LogosTheme.build(Brightness.light), home: home),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('5.26.203 same-date duplicate uploads are not a series', () {
    test('same date + no part marker (예배 [전체] + 설교본) stays separate', () {
      for (final title in ['그 날의 영광을 위하여', '회개로 꺼지지 않는 지옥의 고통을 면하라']) {
        final entries = groupSermonSeries([
          _v(title, title.contains('영광') ? '2017-11-12' : '2017-11-05', 'full.mp4'),
          _v(title, title.contains('영광') ? '2017-11-12' : '2017-11-05', 'sermon.mp4'),
        ]);
        expect(entries.any((e) => e.isSeries), isFalse, reason: title);
        expect(entries.length, 2, reason: title);
        expect(entries.every((e) => e.video!.title == title), isTrue);
      }
    });

    test('same title on 2+ different dates is still a series', () {
      final entries = groupSermonSeries([
        _v('영혼의 때를 위하여', '2015-10-25', 'd2.mp4'),
        _v('영혼의 때를 위하여', '2009-04-26', 'd1.mp4'),
      ]);
      final groups = entries.where((e) => e.isSeries).toList();
      expect(groups.length, 1);
      expect(groups.single.group!.count, 2);
    });

    test('same date with distinct part markers (1) (2) stays a series', () {
      final entries = groupSermonSeries([
        _v('믿음의 길 (2)', '2024-03-03', 'p2.mp4'),
        _v('믿음의 길 (1)', '2024-03-03', 'p1.mp4'),
      ]);
      final groups = entries.where((e) => e.isSeries).toList();
      expect(groups.length, 1);
      final g = groups.single.group!;
      expect(g.numbered, isTrue);
      expect(g.items.map((v) => v.url.split('/')[4]).toList(), ['p1.mp4', 'p2.mp4']);
    });

    test('same date with only one marked episode is not a series', () {
      final entries = groupSermonSeries([
        _v('믿음의 길 1', '2024-03-03', 'p1.mp4'),
        _v('믿음의 길', '2024-03-03', 'p0.mp4'),
      ]);
      expect(entries.any((e) => e.isSeries), isFalse);
    });
  });

  group('5.26.203 series detail header shows 편 once', () {
    testWidgets('header is `시리즈 · 날짜 · N편`', (tester) async {
      tester.view.physicalSize = const Size(420, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final g = groupSermonSeries([
        _v('믿음의 길 2', '2024-03-10', 'a2.mp4'),
        _v('믿음의 길 1', '2024-03-03', 'a1.mp4'),
      ]).firstWhere((e) => e.isSeries).group!;
      final s = await _state();
      addTearDown(s.dispose);
      await tester.pumpWidget(_app(s, SermonSeriesScreen(group: g)));
      await tester.pumpAndSettle();
      expect(find.text('시리즈 · 2024-03-03 ~ 2024-03-10 · 2편'), findsOneWidget);
      expect(find.text('시리즈 · 2편 · 2024-03-03 ~ 2024-03-10 · 2편'), findsNothing);
      expect(find.textContaining('2편 · 2024-03-03'), findsNothing);
    });

    testWidgets('single-date numbered series header has one 편', (tester) async {
      tester.view.physicalSize = const Size(420, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final g = groupSermonSeries([
        _v('믿음의 길 (2)', '2017-11-12', 'a2.mp4'),
        _v('믿음의 길 (1)', '2017-11-12', 'a1.mp4'),
      ]).firstWhere((e) => e.isSeries).group!;
      final s = await _state();
      addTearDown(s.dispose);
      await tester.pumpWidget(_app(s, SermonSeriesScreen(group: g)));
      await tester.pumpAndSettle();
      expect(find.text('시리즈 · 2017-11-12 · 2편'), findsOneWidget);
    });
  });

  group('5.26.203 PiP RemoteActions', () {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final pipCalls = <MethodCall>[];

    Future<void> sendPip(String method, [Object? args]) async {
      final data = const StandardMethodCodec().encodeMethodCall(MethodCall(method, args));
      await messenger.handlePlatformMessage('logoson/pip', data, (_) {});
    }

    setUp(() {
      pipCalls.clear();
      messenger.setMockMethodCallHandler(
        const MethodChannel('com.church.logosbox/native_engine'),
        (call) async => call.method == 'getCapabilities'
            ? <String, Object>{'platform': 'android', 'sdkInt': 34, 'supportsPip': true}
            : null,
      );
      messenger.setMockMethodCallHandler(const MethodChannel('logoson/pip'), (call) async {
        pipCalls.add(call);
        return false;
      });
    });

    tearDown(() {
      messenger.setMockMethodCallHandler(const MethodChannel('logoson/pip'), null);
      messenger.setMockMethodCallHandler(const MethodChannel('com.church.logosbox/native_engine'), null);
    });

    Future<(AppState, _FakePlayer)> playing(WidgetTester tester) async {
      final fake = _FakePlayer();
      final s = await _state(playback: (store) => PlaybackController(
            store: store,
            controllerBuilder: (_, _) => fake,
          ));
      addTearDown(s.dispose);
      await s.initCapabilities();
      await s.playback.open(_v('주일 설교', '2024-03-03', 'sun4.mp4'));
      await fake.play();
      return (s, fake);
    }

    testWidgets('toggle pauses and resumes; play state is reported for the icon', (tester) async {
      final (s, fake) = await playing(tester);
      await tester.pumpWidget(LogosBoxApp(appState: s));
      await tester.pumpAndSettle();
      await sendPip('visible', true);

      await sendPip('action', 'toggle');
      await tester.pumpAndSettle();
      expect(fake.value.isPlaying, isFalse);
      expect(s.playback.hasSession, isTrue);
      expect(
        pipCalls.where((c) => c.method == 'setPipPlaybackState').map((c) => c.arguments).last,
        isFalse,
      );

      await sendPip('action', 'toggle');
      await tester.pumpAndSettle();
      expect(fake.value.isPlaying, isTrue);
      expect(
        pipCalls.where((c) => c.method == 'setPipPlaybackState').map((c) => c.arguments).last,
        isTrue,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('listen switches to 듣기 모드 and keeps playing', (tester) async {
      final (s, fake) = await playing(tester);
      await tester.pumpWidget(LogosBoxApp(appState: s));
      await tester.pumpAndSettle();
      await sendPip('visible', true);
      expect(s.inPip, isTrue);
      expect(s.playback.audioOnly, isFalse);

      await sendPip('action', 'listen');
      await tester.pumpAndSettle();
      expect(s.playback.audioOnly, isTrue);
      expect(s.playback.hasSession, isTrue);
      expect(fake.value.isPlaying, isTrue);
      expect(s.inPip, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('stop ends playback and closes PlayerScreen', (tester) async {
      final (s, fake) = await playing(tester);
      await tester.pumpWidget(LogosBoxApp(appState: s));
      await tester.pumpAndSettle();
      await sendPip('visible', true);
      await sendPip('returned');
      await tester.pumpAndSettle();
      expect(find.byType(PlayerScreen), findsOneWidget);

      await sendPip('visible', true);
      await sendPip('action', 'stop');
      await tester.pumpAndSettle();
      expect(s.playback.hasSession, isFalse);
      expect(logosonRouteObserver.playerInStack, isFalse);
      expect(find.byType(PlayerScreen), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('registered player (저장 영상 · 성경대학) receives the action instead', (tester) async {
      final (s, fake) = await playing(tester);
      final received = <String>[];
      Future<void> target(String action) async => received.add(action);
      s.registerPipActionTarget(target);
      await sendPip('action', 'toggle');
      await sendPip('action', 'stop');
      expect(received, ['toggle', 'stop']);
      expect(fake.value.isPlaying, isTrue);
      expect(s.playback.hasSession, isTrue);

      s.unregisterPipActionTarget(target);
      await sendPip('action', 'toggle');
      expect(received.length, 2);
      expect(fake.value.isPlaying, isFalse);
    });
  });

  test('5.26.203 release version', () {
    expect(kCurrentReleaseVersion, '5.26.206');
    expect(kWhatsNewNotes['5.26.203']!.join(' '), contains('작은 화면'));
  });
}
