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
import 'package:logosbox_app/screens/player_screen.dart';
import 'package:logosbox_app/screens/settings_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/backup_codec.dart';
import 'package:logosbox_app/services/backup_service.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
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


final _nativeCalls = <MethodCall>[];
Map<String, Object?> _nativeSettings = {};
List<Map<String, Object?>> _nativeSchedules = [];
Map<String, Object?>? _pickReply;
String _saveReply = 'saved';
String? _savedContent;
bool _restoreSchedulesOk = true;
bool _malformedScheduleReply = false;

Future<void> _android({Map<String, Object?>? pick}) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.android;
  _pickReply = pick;
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('com.church.logosbox/native_engine'),
    (call) async {
      _nativeCalls.add(call);
      switch (call.method) {
        case 'getCapabilities':
          return {'platform': 'android', 'sdkInt': 34};
        case 'playbackSettings':
          return Map<String, Object?>.from(_nativeSettings);
        case 'getLauncherIcon':
          return _nativeSettings['launcherIcon'] ?? 'record';
        case 'setLauncherIcon':
          _nativeSettings['launcherIcon'] = (call.arguments as Map)['style'];
          return true;
        case 'setPlaybackSetting':
          final args = call.arguments as Map;
          final key = args['key'] as String;
          final camel = key.replaceAllMapped(RegExp(r'_(\w)'), (m) => m[1]!.toUpperCase());
          _nativeSettings[camel == 'liveInterval' ? 'liveIntervalSec' : camel] =
              camel == 'liveInterval' ? int.parse(args['value'] as String) : args['value'];
          return true;
        case 'backupSchedules':
          if (_malformedScheduleReply) return 'invalid';
          return _nativeSchedules;
        case 'restoreSchedules':
          if (!_restoreSchedulesOk) return false;
          _nativeSchedules = [
            for (final r in (call.arguments as Map)['schedules'] as List) Map<String, Object?>.from(r as Map),
          ];
          return true;
        case 'saveBackupFile':
          _savedContent = (call.arguments as Map)['content'] as String;
          return _saveReply;
        case 'pickBackupFile':
          return _pickReply ?? {'status': 'cancelled'};
        case 'liveCaptureStatuses':
          return {'audio': {'state': 'idle'}, 'video': {'state': 'idle'}};
      }
      return null;
    },
  );
}

Future<void> _tapBar(WidgetTester tester, String key) async {
  final f = find.byKey(ValueKey(key));
  await _revealInBar(tester, f);
  await tester.tap(f);
  await _settle(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final name in ['com.church.logosbox/native_engine', 'logoson/live-engine', 'logoson/deep-link']) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (call) async => null);
    }
    _nativeCalls.clear();
    _nativeSettings = {};
    _nativeSchedules = [];
    _savedContent = null;
    _saveReply = 'saved';
    _restoreSchedulesOk = true;
  });

  tearDown(() => debugDefaultTargetPlatformOverride = null);

  group('5.26.183 quick speed', () {
    testWidgets('배속 pill next to 화질, sheet selects 1.25x, persists, syncs 더보기', (tester) async {
      _size(tester, const Size(390, 844));
      final h = await _harness();
      await h.playback.open(_v1, playlist: const [_v1, _v2]);
      await tester.pumpWidget(_app(h, const PlayerScreen()));
      await _settle(tester);

      final speed = find.byKey(const ValueKey('player-speed-button'));
      expect(speed, findsOneWidget);
      // 5.26.209: speed is the top app bar button showing e.g. 1.0x.
      expect(find.descendant(of: speed, matching: find.text('1.0x')), findsOneWidget);
      expect(tester.getSize(speed).height, greaterThanOrEqualTo(48));
      final quality = find.byKey(const ValueKey('quality-panel-button'));
      final bookmark = find.byKey(const ValueKey('player-bookmark-button'));
      // 5.26.209: 배속 · 화질 sit in the top app bar, 북마크 lives in 더보기.
      expect(bookmark, findsNothing);
      expect(tester.getTopLeft(speed).dx, lessThan(tester.getTopLeft(quality).dx));

      await tester.tap(speed);
      await _settle(tester);
      expect(find.byKey(const ValueKey('player-speed-sheet')), findsOneWidget);
      expect(find.text('재생 속도'), findsOneWidget);
      for (final sp in ['0.75', '1.0', '1.25', '1.5', '1.75', '2.0']) {
        expect(find.byKey(ValueKey('speed-option-$sp')), findsOneWidget, reason: sp);
      }
      await tester.tap(find.byKey(const ValueKey('speed-option-1.25')));
      await _settle(tester);
      expect(h.playback.speed, 1.25);
      expect(h.current.value.playbackSpeed, 1.25);
      expect(find.descendant(of: speed, matching: find.text('1.25x')), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getDouble('logosbox.playback_speed'), 1.25);

      // 5.26.215 (P1-1): speed lives in the header in portrait; more sheet shows 3 groups.
      await _tapBar(tester, 'player-more-button');
      expect(find.byKey(const ValueKey('tools-group-playback')), findsOneWidget);
      Navigator.of(tester.element(find.byKey(const ValueKey('tools-group-playback')))).pop();
      await _settle(tester);

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();

      // Next launch restores the persisted speed.
      final again = PlaybackController(store: await LocalStore.open());
      expect(again.speed, 1.25);
      again.dispose();
    });

    testWidgets('speed and bookmark pills hidden on live', (tester) async {
      _size(tester, const Size(390, 900));
      final h = await _harness();
      await h.playback.open(
        const VideoItem(title: '실시간', date: '', url: 'https://cdn.yonsei.or.kr/live.m3u8'),
        isLive: true,
        liveAudioSource: LiveAudioSource.church,
      );
      await tester.pumpWidget(_app(h, const PlayerScreen()));
      await _settle(tester);
      expect(find.byKey(const ValueKey('player-action-bar')), findsOneWidget);
      expect(find.byKey(const ValueKey('player-speed-button')), findsNothing);
      expect(find.byKey(const ValueKey('player-bookmark-button')), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });
  });

  group('5.26.183 sermon bookmarks', () {
    testWidgets('save timestamp + memo, 북마크 · 1, seek, edit, delete, persisted', (tester) async {
      _size(tester, const Size(390, 844));
      final h = await _harness();
      await h.playback.open(_v1);
      await h.playback.seekTo(const Duration(minutes: 12, seconds: 34));
      await tester.pumpWidget(_app(h, const PlayerScreen()));
      await _settle(tester);

      await tester.tap(find.byKey(const ValueKey('player-more-button')));
      await _settle(tester);
      final pill = find.byKey(const ValueKey('player-bookmark-button'));
      await tester.ensureVisible(pill);
      expect(find.descendant(of: pill, matching: find.text('북마크')), findsOneWidget);
      await tester.tap(pill);
      await _settle(tester);
      expect(find.text('설교 북마크·메모'), findsOneWidget);
      expect(find.text('듣다가 기억하고 싶은 시점을 눌러 남겨 보세요.'), findsOneWidget);
      expect(find.text('현재 시점 저장 (12:34)'), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('bookmark-memo-field')), '은혜받은 구절');
      await tester.tap(find.byKey(const ValueKey('bookmark-save-now')));
      await _settle(tester);
      expect(h.state.bookmarks, hasLength(1));
      final mark = h.state.bookmarks.single;
      expect(mark.positionMs, 754000);
      expect(mark.memo, '은혜받은 구절');
      expect(mark.videoKey, _v1.resumeKey);
      expect(find.text('은혜받은 구절'), findsOneWidget);
      final stored = (await LocalStore.open()).loadBookmarks();
      expect(stored.single.memo, '은혜받은 구절');

      // Save without memo shows default label.
      await h.playback.seekTo(const Duration(minutes: 3));
      await _settle(tester);
      expect(find.text('현재 시점 저장 (03:00)'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('bookmark-save-now')));
      await _settle(tester);
      expect(h.state.bookmarks, hasLength(2));
      expect(find.text('구간 북마크'), findsOneWidget);

      // Edit memo.
      await tester.tap(find.byKey(ValueKey('bookmark-edit-${mark.id}')));
      await _settle(tester);
      await tester.enterText(find.byKey(const ValueKey('bookmark-edit-field')), '다시 들을 부분');
      await tester.tap(find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, '저장'),
      ));
      await _settle(tester);
      expect(find.text('다시 들을 부분'), findsOneWidget);

      // Tap row seeks and closes sheet.
      await h.playback.seekTo(Duration.zero);
      await tester.tap(find.byKey(ValueKey('bookmark-row-${mark.id}')));
      await _settle(tester);
      expect(find.byKey(const ValueKey('player-bookmark-sheet')), findsNothing);
      expect(h.playback.position, const Duration(minutes: 12, seconds: 34));
      // 5.26.209: 북마크 is inside the 더보기 sheet.
      await tester.tap(find.byKey(const ValueKey('player-more-button')));
      await _settle(tester);
      expect(find.descendant(of: pill, matching: find.text('북마크 · 2')), findsOneWidget);

      // Delete.
      await _revealInBar(tester, pill);
      await tester.tap(pill);
      await _settle(tester);
      final other = h.state.bookmarks.firstWhere((b) => b.id != mark.id);
      await tester.tap(find.byKey(ValueKey('bookmark-delete-${other.id}')));
      await _settle(tester);
      // 5.26.184 (M1): deletion asks for confirmation first.
      expect(h.state.bookmarks, hasLength(2));
      await tester.tap(find.byKey(const ValueKey('bookmark-delete-confirm')));
      await _settle(tester);
      expect(h.state.bookmarks, hasLength(1));
      Navigator.of(tester.element(find.byKey(const ValueKey('player-bookmark-sheet')))).pop();
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('player-more-button')));
      await _settle(tester);
      expect(find.descendant(of: pill, matching: find.text('북마크 · 1')), findsOneWidget);

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
    });

    for (final width in [320.0, 360.0, 390.0]) {
      testWidgets('library 북마크 filter lists bookmarks, opens at timestamp (${width.toInt()}dp)', (tester) async {
        _size(tester, Size(width, 900));
        final bookmarks = [
          {
            'id': 'bm_a',
            'videoKey': _v1.resumeKey,
            'video': _v1.toJson(),
            'positionMs': 754000,
            'memo': '은혜받은 구절',
            'createdAtMs': 2,
          },
          {
            'id': 'bm_b',
            'videoKey': _v2.resumeKey,
            'video': _v2.toJson(),
            'positionMs': 65000,
            'memo': '',
            'createdAtMs': 1,
          },
        ];
        final h = await _harness(prefs: {'logosbox.sermon_bookmarks': jsonEncode(bookmarks)});
        await tester.pumpWidget(_app(h, const Scaffold(body: LibraryScreen())));
        await _settle(tester);
        expect(tester.takeException(), isNull);

        final chip = find.byKey(const ValueKey('library-filter-bookmarks'));
        await tester.ensureVisible(chip);
        await tester.tap(chip);
        await _settle(tester);
        expect(find.text('북마크 (2)'), findsOneWidget);
        expect(find.byKey(const ValueKey('library-bookmark-bm_a')), findsOneWidget);
        expect(find.byKey(const ValueKey('library-bookmark-bm_b')), findsOneWidget);
        expect(find.text('12:34'), findsOneWidget);
        expect(find.text('01:05'), findsOneWidget);
        expect(find.text('구간 북마크'), findsOneWidget);
        expect(find.textContaining('이어보기 ('), findsNothing);
        expect(tester.takeException(), isNull);

        await tester.tap(find.byKey(const ValueKey('library-bookmark-bm_b')));
        await _settle(tester);
        expect(find.byType(PlayerScreen), findsOneWidget);
        expect(h.playback.currentVideo?.url, _v2.url);
        expect(h.playback.position, const Duration(seconds: 65));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        h.state.dispose();
      });
    }
  });

  group('5.26.183 JSON backup / restore', () {
    test('parse rejects invalid or foreign JSON', () {
      for (final bad in ['', 'not json', '[]', '{"a":1}', '{"format":"logoson-backup","version":99,"bookmarks":[]}',
        '{"format":"logoson-backup","version":1,"playlists":{}}', '{"format":"logoson-backup","version":1}']) {
        expect(() => parseBackup(bad), throwsA(isA<BackupFormatException>()), reason: bad);
      }
      final ok = parseBackup('{"format":"logoson-backup","version":1,"bookmarks":[]}');
      expect(ok.bookmarks, isEmpty);
      expect(backupFileName(DateTime(2026, 12, 4)), 'logoson-backup-20261204.json');
    });

    test('export + restore round-trip settings, playlists, schedules, bookmarks', () async {
      await _android();
      SharedPreferences.setMockInitialValues({
        'logoson.phone_options_imported_v1': true,
        'logosbox.theme_mode': 'dark',
        'logosbox.playback_speed': 1.5,
        'logosbox.user_playlists': jsonEncode([
          UserPlaylist(id: 'pl_1', name: '주일 설교', videos: const [_v1], createdAtMs: 1).toJson(),
        ]),
      });
      _nativeSettings = {'backgroundAudio': false, 'videoFormat': 'ts', 'launcherIcon': 'original', 'hasAnyPref': true};
      _nativeSchedules = [
        {'id': 's1', 'kind': 'play', 'title': '찬양', 'url': 'https://x/1.mp3', 'at': 4102444800000, 'days': 0},
      ];
      final store = await LocalStore.open();
      final state = AppState(
        store: store,
        api: ChurchApi(client: MockClient((_) async => http.Response('{}', 404))),
        guideApi: ChurchGuideApi(client: MockClient((_) async => http.Response('{}', 404))),
        playback: PlaybackController(store: store),
      );
      await state.addBookmark(_v1, positionMs: 754000, memo: '메모');
      final json = await buildBackupJson(state);
      final decoded = jsonDecode(json) as Map<String, dynamic>;
      expect(decoded['format'], 'logoson-backup');
      expect(decoded['version'], 1);

      // Change everything.
      await state.setThemeMode(AppThemePreference.light);
      await store.saveUserPlaylists(const []);
      await store.saveBookmarks(const []);
      await store.savePlaybackSpeed(1.0);
      _nativeSettings = {'backgroundAudio': true, 'videoFormat': 'mp4', 'launcherIcon': 'record'};
      _nativeSchedules = [];
      state.reloadFromStore();
      expect(state.userPlaylists, isEmpty);

      final data = parseBackup(json);
      expect(data.playlists, hasLength(1));
      expect(data.schedules, hasLength(1));
      expect(data.bookmarks, hasLength(1));
      expect(await restoreBackup(state, data), isTrue);
      expect(state.themeMode, AppThemePreference.dark);
      expect(state.userPlaylists.single.name, '주일 설교');
      expect(state.bookmarks.single.memo, '메모');
      expect(state.playback.speed, 1.5);
      expect(store.loadBookmarks().single.positionMs, 754000);
      expect(_nativeSettings['backgroundAudio'], false);
      expect(_nativeSettings['videoFormat'], 'ts');
      expect(_nativeSettings['launcherIcon'], 'original');
      expect(_nativeSchedules.single['id'], 's1');
      state.dispose();
    });

    test('failed schedule restore rolls local data back', () async {
      await _android();
      final h = await _harness();
      await h.state.addBookmark(_v1, positionMs: 1000);
      final backup = parseBackup(encodeBackup(
        settings: const {},
        nativeSettings: const {},
        playlists: const [],
        schedules: const [],
        bookmarks: const [],
      ));
      _restoreSchedulesOk = false;
      expect(await restoreBackup(h.state, backup), isFalse);
      expect(h.state.bookmarks, hasLength(1));
      h.state.dispose();
    });

    testWidgets('settings backup rows, export, restore dialog counts, invalid file', (tester) async {
      _size(tester, const Size(390, 2400));
      await _android();
      final h = await _harness();
      await h.state.initCapabilities();
      await h.state.addBookmark(_v1, positionMs: 5000);
      await tester.pumpWidget(_app(h, const SettingsScreen()));
      await _settle(tester);

      final export = find.byKey(const ValueKey('backup-export-row'));
      await tester.scrollUntilVisible(export, 200, scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(export);
      await _settle(tester);
      expect(find.text('백업 · 복원'), findsNothing);
      expect(find.text('고급 · 데이터 관리'), findsNothing);
      expect(find.text('데이터 백업하기'), findsOneWidget);
      expect(find.text('백업 파일 복원하기'), findsOneWidget);
      final iconY = tester.getTopLeft(find.text('앱 아이콘')).dy;
      final versionY = tester.getTopLeft(find.byKey(const ValueKey('settings-version-row'))).dy;
      expect(tester.getTopLeft(find.text('데이터 백업하기')).dy, greaterThan(iconY));
      expect(tester.getTopLeft(find.text('백업 파일 복원하기')).dy, lessThan(versionY));

      await tester.tap(export);
      await _settle(tester);
      final save = _nativeCalls.lastWhere((c) => c.method == 'saveBackupFile');
      expect((save.arguments as Map)['name'], matches(RegExp(r'^logoson-backup-\d{8}\.json$')));
      expect(parseBackup(_savedContent!).bookmarks, hasLength(1));
      expect(find.text('백업 파일을 만들었어요.'), findsOneWidget);

      final backupJson = encodeBackup(
        settings: const {'themeMode': 'dark'},
        nativeSettings: const {},
        playlists: [UserPlaylist(id: 'p', name: '목록', videos: const [_v1], createdAtMs: 1)],
        schedules: const [
          {'id': 'a', 'kind': 'audio'},
          {'id': 'b', 'kind': 'video'},
        ],
        bookmarks: const [],
      );
      _pickReply = {'status': 'picked', 'content': backupJson};
      await tester.tap(find.byKey(const ValueKey('backup-import-row')));
      await _settle(tester);
      expect(find.text('백업 복원'), findsOneWidget);
      expect(
        find.text('설정 · 재생목록 1개 · 예약 2개 · 북마크 0개를 불러옵니다. 현재 목록을 덮어쓸까요? (저장한 영상·녹음 파일은 지워지지 않아요)'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('backup-restore-confirm')));
      await _settle(tester);
      expect(find.text('백업 데이터를 복원했어요.'), findsOneWidget);
      expect(h.state.userPlaylists.single.name, '목록');
      expect(h.state.bookmarks, isEmpty);
      expect(h.state.themeMode, AppThemePreference.dark);

      _malformedScheduleReply = true;
      _pickReply = {'status': 'picked', 'content': backupJson};
      await tester.tap(find.byKey(const ValueKey('backup-import-row')));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('backup-restore-confirm')));
      await _settle(tester);
      expect(find.text('복원 중 오류가 발생했어요. 데이터를 확인한 후 다시 시도해 주세요.'), findsOneWidget);
      _malformedScheduleReply = false;

      _pickReply = {'status': 'error'};
      await tester.tap(find.byKey(const ValueKey('backup-import-row')));
      await _settle(tester);
      expect(find.text('백업 파일을 읽지 못했어요. 파일을 다시 선택해 주세요.'), findsOneWidget);
      expect(find.text('백업 내용 붙여넣기'), findsNothing);

      _pickReply = {'status': 'picked', 'content': '{"hello":"world"}'};
      await tester.tap(find.byKey(const ValueKey('backup-import-row')));
      await _settle(tester);
      expect(find.text('백업 복원'), findsNothing);
      expect(find.text('올바른 로고스온 백업 파일이 아니에요.'), findsOneWidget);

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      h.state.dispose();
      debugDefaultTargetPlatformOverride = null;
    });
  });
}
