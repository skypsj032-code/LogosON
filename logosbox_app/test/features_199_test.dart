import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/app.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/data/sermon_filters.dart';
import 'package:logosbox_app/screens/playlists_screen.dart';
import 'package:logosbox_app/screens/sermon_browser_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/catalog_cache_service.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/services/stt_models.dart';
import 'package:logosbox_app/services/stt_service.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:logosbox_app/widgets/sanctuary_widgets.dart';
import 'package:logosbox_app/widgets/whats_new_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

VideoItem _v(String title, String date, String file) => VideoItem(
      title: title,
      date: date,
      url: 'https://ybsvod.vcast.im/vod/$file/index.m3u8',
      thumbnail: '',
    );

final _sun4 = _v('성령의 인도하심', '2026-07-19', 'se20260719-sun4.mp4');
final _spirit2 = _v('성령 충만한 삶', '2025-05-04', 'se20250504-sun2.mp4');
final _other = _v('믿음의 사람들', '2026-07-12', 'se20260712-sun4.mp4');
final _chn = _v('人信念的极限', '2026-07-19', 'se20260719-chn.mp4');
final _sign = _v('수어 주일 설교', '2026-07-19', 'se20260719-sign.mp4');

Map<String, Object> _json(VideoItem v) => {
      'title': v.title,
      'date': v.date,
      'url': v.url,
      'thumbnail': v.thumbnail,
    };

Future<AppState> _state({
  required List<VideoItem> firstPage,
  List<VideoItem> archive = const [],
  Map<String, Object> prefs = const {},
  List<int>? archiveRequests,
}) async {
  SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true, ...prefs});
  final store = await LocalStore.open();
  final client = MockClient((req) async {
    if (req.url.path.endsWith('tv_list.php') && req.url.queryParameters['key'] == 'B139') {
      final size = int.tryParse(req.url.queryParameters['list_qty'] ?? '50') ?? 50;
      final page = int.tryParse(req.url.queryParameters['pg'] ?? '1') ?? 1;
      List<VideoItem> body;
      if (size >= 500) {
        archiveRequests?.add(page);
        body = page == 1 ? archive : const <VideoItem>[];
      } else {
        body = page == 1 ? firstPage : const <VideoItem>[];
      }
      return http.Response(jsonEncode(body.map(_json).toList()), 200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    }
    return http.Response('[]', 200);
  });
  return AppState(
    store: store,
    api: ChurchApi(client: client),
    guideApi: ChurchGuideApi(client: client),
    playback: PlaybackController(store: store, enableVideoPlugin: false),
  );
}

Widget _app(AppState s, Widget home) => AppStateScope(
      state: s,
      child: MaterialApp(theme: LogosTheme.build(Brightness.light), home: home),
    );

Future<void> _revealChip(WidgetTester tester, Finder chip) async {
  final rows = find.byType(Scrollable);
  for (var i = 0; i < rows.evaluate().length && chip.hitTestable().evaluate().isEmpty; i++) {
    final row = rows.at(i);
    if (tester.state<ScrollableState>(row).position.axis != Axis.horizontal) continue;
    try {
      await tester.scrollUntilVisible(chip, 120, scrollable: row, maxScrolls: 60);
    } catch (_) {}
  }
  if (chip.evaluate().isNotEmpty) await tester.ensureVisible(chip);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('5.26.199 YouTube embed origin', () {
    test('uses app origin, strict-origin referrer, no youtube.com base URL', () {
      final src = File(
        'android/app/src/main/kotlin/com/church/logosbox/logosbox_app/YouTubeEmbedView.kt',
      ).readAsStringSync().replaceAll('\r\n', '\n');
      expect(src, contains('https://app.logoson.player'));
      expect(src, contains('strict-origin-when-cross-origin'));
      expect(src, contains('referrerpolicy="strict-origin-when-cross-origin"'));
      expect(src, contains('origin=https%3A%2F%2Fapp.logoson.player'));
      expect(src, contains('loadDataWithBaseURL(\n                "\$APP_ORIGIN/"'));
      expect(src, isNot(contains('loadDataWithBaseURL(\n                "https://www.youtube.com"')));
    });
  });

  group('5.26.199 RTZR VITO STT', () {
    test('credentials parsing and VITO URL detection', () {
      final c = RtzrVitoCredentials.parse('myid:mysecret');
      expect(c.clientId, 'myid');
      expect(c.clientSecret, 'mysecret');
      expect(RtzrVitoCredentials.isVitoUrl('https://openapi.vito.ai'), isTrue);
      expect(RtzrVitoCredentials.isVitoUrl('https://api.openai.com/v1'), isFalse);
      expect(SttProviderPresets.byId(SttProviderId.rtzrVito).defaultModel, 'sommers');
    });

    test('authenticate -> transcribe -> poll -> transcript assembled', () async {
      final calls = <String>[];
      final client = MockClient((req) async {
        calls.add('${req.method} ${req.url.path}');
        if (req.url.path == '/v1/authenticate') {
          expect(req.bodyFields['client_id'], 'cid');
          expect(req.bodyFields['client_secret'], 'csecret');
          return http.Response(jsonEncode({'access_token': 'tok', 'expire_at': 9999999999}), 200);
        }
        if (req.url.path == '/v1/transcribe' && req.method == 'POST') {
          expect(req.headers['Authorization'], 'Bearer tok');
          final body = latin1.decode(req.bodyBytes);
          expect(body, contains('"model_name":"sommers"'));
          expect(body, contains('name="file"'));
          return http.Response(jsonEncode({'id': 'job1'}), 200);
        }
        if (req.url.path == '/v1/transcribe/job1') {
          final polls = calls.where((c) => c == 'GET /v1/transcribe/job1').length;
          if (polls < 2) return http.Response(jsonEncode({'status': 'transcribing'}), 200);
          return http.Response(
            jsonEncode({
              'status': 'completed',
              'results': {
                'utterances': [
                  {'start_at': 0, 'duration': 1000, 'msg': '안녕하세요'},
                  {'start_at': 1200, 'duration': 900, 'msg': '성령의 은혜'},
                ],
              },
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('not found', 404);
      });
      final service = SttService(
        client: client,
        assemblyPollInterval: Duration.zero,
        readChunkBytes: (_) async => Uint8List.fromList([1, 2, 3, 4]),
      );
      final text = await service.transcribeChunkBytes(
        bytes: Uint8List.fromList([1, 2, 3, 4]),
        fileName: 'chunk_0.m4a',
        mimeType: 'audio/mp4',
        settings: const SttSettings(providerId: SttProviderId.rtzrVito, model: 'sommers'),
        apiKey: 'cid:csecret',
      );
      expect(text, '안녕하세요 성령의 은혜');
      expect(calls.first, 'POST /v1/authenticate');
      expect(calls, contains('POST /v1/transcribe'));
      expect(calls.where((c) => c == 'GET /v1/transcribe/job1').length, 2);
      expect(calls.any((c) => c.contains('audio/transcriptions')), isFalse);
    });

    test('custom endpoint pointed at openapi.vito.ai uses the VITO flow', () async {
      final paths = <String>[];
      final client = MockClient((req) async {
        paths.add(req.url.path);
        if (req.url.path == '/v1/authenticate') {
          return http.Response(jsonEncode({'access_token': 'tok'}), 200);
        }
        if (req.url.path == '/v1/transcribe' && req.method == 'POST') {
          return http.Response(jsonEncode({'id': 'j'}), 200);
        }
        return http.Response(
          jsonEncode({
            'status': 'completed',
            'results': {
              'utterances': [
                {'msg': '은혜'},
              ],
            },
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
      final service = SttService(client: client, assemblyPollInterval: Duration.zero);
      final text = await service.transcribeChunkBytes(
        bytes: Uint8List.fromList([1]),
        fileName: 'a.m4a',
        mimeType: 'audio/mp4',
        settings: const SttSettings(
          providerId: SttProviderId.customOpenai,
          customBaseUrl: 'https://openapi.vito.ai',
        ),
        apiKey: 'cid:csecret',
      );
      expect(text, '은혜');
      expect(paths, isNot(contains('/v1/audio/transcriptions')));
    });
  });

  group('5.26.199 예배 다시보기', () {
    test('sign-language detection', () {
      expect(SermonFilters.isSignLanguageSermon(_sign), isTrue);
      expect(SermonFilters.isSignLanguageSermon(_sun4), isFalse);
    });

    testWidgets('slim icon actions, playlist add, categories, add-all, no publisher link', (tester) async {
      tester.view.physicalSize = const Size(390, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = await _state(
        firstPage: [_sun4, _spirit2, _other, _chn, _sign],
        archive: [_sun4, _spirit2, _other, _chn, _sign],
      );
      addTearDown(s.dispose);
      await tester.pumpWidget(_app(s, const SermonBrowserScreen(initialTopic: '성령')));
      await tester.pumpAndSettle();

      expect(find.textContaining('연세말씀사에서'), findsNothing);
      expect(find.text('중국어 설교 숨기기'), findsNothing);
      expect(find.text('듣기 모드'), findsNothing);
      expect(find.byKey(const ValueKey('card-slim-actions')), findsWidgets);
      expect(find.byTooltip('듣기 모드'), findsWidgets);
      expect(find.byTooltip('저장'), findsWidgets);
      expect(find.byTooltip('재생목록에 추가'), findsWidgets);
      final listen = tester.getSize(find.byKey(const ValueKey('card-listen-button')).first);
      expect(listen.width, inInclusiveRange(40, 48));
      expect(listen.height, inInclusiveRange(40, 48));

      // Topic 성령 filters to two sermons; Chinese/sign hidden from general list.
      expect(find.text(_sun4.title), findsOneWidget);
      expect(find.text(_spirit2.title), findsOneWidget);
      expect(find.text(_other.title), findsNothing);
      expect(find.text(_chn.title), findsNothing);

      // Bookmark/add-to-playlist icon opens the playlist sheet.
      await tester.tap(find.byKey(const ValueKey('card-playlist-button')).first);
      await tester.pumpAndSettle();
      expect(find.text('새 재생목록 만들기'), findsOneWidget);
      Navigator.of(tester.element(find.text('새 재생목록 만들기'))).pop();
      await tester.pumpAndSettle();

      // Add all filtered results into a new playlist pre-filled with the topic.
      await tester.tap(find.byKey(const ValueKey('sermon-add-all-to-playlist')));
      await tester.pumpAndSettle();
      expect(find.text('새 재생목록 만들기 (‘성령’)'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('playlist-bulk-create')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, '성령'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, '만들기'));
      await tester.pumpAndSettle();
      expect(s.userPlaylists.single.name, '성령');
      expect(s.userPlaylists.single.videos.length, 2);

      // Dedicated categories.
      await tester.tap(find.text('전체 주제'));
      await tester.pumpAndSettle();
      final chnChip = find.widgetWithText(SanctuaryFilterChip, '중국어 설교');
      await _revealChip(tester, chnChip);
      await tester.tap(chnChip);
      await tester.pumpAndSettle();
      expect(find.text(_chn.title), findsOneWidget);
      expect(find.text(_sun4.title), findsNothing);
      final signChip = find.widgetWithText(SanctuaryFilterChip, '수어 설교');
      await _revealChip(tester, signChip);
      await tester.tap(signChip);
      await tester.pumpAndSettle();
      expect(find.text(_sign.title), findsOneWidget);
      expect(find.text(_chn.title), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('disk cache fast path shows saved archive and refreshes only page 1', (tester) async {
      tester.view.physicalSize = const Size(390, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final requests = <int>[];
      final old = _v('2003 옛 설교', '2003-02-02', 'se20030202-sun4.mp4');
      final s = await _state(firstPage: [_sun4], archive: [_sun4], archiveRequests: requests);
      addTearDown(s.dispose);
      await SermonArchiveDiskCache.save([_sun4, old], complete: true);
      await tester.pumpWidget(_app(s, const SermonBrowserScreen()));
      await tester.pumpAndSettle();
      expect(find.text(old.title), findsOneWidget);
      expect(requests, [1], reason: 'only page 1 is refreshed in the background');
      // 5.26.215 (P1-6): cache management moved to 앱 설정 > 고급 · 데이터 관리.
      expect(find.byKey(const ValueKey('sermon-cache-done')), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('first run auto-caches the archive progressively and saves it', (tester) async {
      tester.view.physicalSize = const Size(390, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final requests = <int>[];
      final old = _v('2010 설교', '2010-02-02', 'se20100202-sun4.mp4');
      final s = await _state(firstPage: [_sun4], archive: [_sun4, old], archiveRequests: requests);
      addTearDown(s.dispose);
      await tester.pumpWidget(_app(s, const SermonBrowserScreen()));
      await tester.pumpAndSettle();
      expect(requests, contains(1));
      expect(find.text(old.title), findsOneWidget);
      final snap = await SermonArchiveDiskCache.load();
      expect(snap, isNotNull);
      expect(snap!.complete, isTrue);
      expect(snap.items.length, 2);
      // 5.26.215 (P1-6): cache management moved to 앱 설정 > 고급 · 데이터 관리.
      expect(find.byKey(const ValueKey('sermon-cache-done')), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('5.26.199 playlists', () {
    test('shuffle keeps every item exactly once', () {
      final list = [_sun4, _spirit2, _other, _chn];
      final shuffled = shuffledPlaylistVideos(list, Random(3));
      expect(shuffled.toSet(), list.toSet());
      expect(shuffled.length, list.length);
    });

    testWidgets('detail uses compact numbered rows and 셔플 재생', (tester) async {
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = await _state(firstPage: const []);
      addTearDown(s.dispose);
      final pl = await s.createPlaylist('테스트');
      await s.addVideosToPlaylist(pl!.id, [_sun4, _spirit2, _other]);
      await tester.pumpWidget(_app(s, PlaylistDetailScreen(playlistId: pl.id, random: Random(1))));
      await tester.pumpAndSettle();
      expect(find.text('셔플 재생'), findsOneWidget);
      expect(find.byKey(const ValueKey('playlist-play-shuffle')), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(find.byType(ReorderableListView), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    test('playback shuffle toggle orders remaining items without repeats', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await LocalStore.open();
      final p = PlaybackController(store: store, enableVideoPlugin: false);
      addTearDown(p.dispose);
      final list = [_sun4, _spirit2, _other, _chn, _sign];
      await p.open(_sun4, playlist: list);
      p.setPlaylistShuffled(true, Random(2));
      expect(p.playlistShuffled, isTrue);
      expect(p.playlist.first.url, _sun4.url);
      expect(p.playlist.map((v) => v.url).toSet().length, list.length);
      p.setPlaylistShuffled(false);
      expect(p.playlistShuffled, isFalse);
      expect(p.playlist.map((v) => v.url), list.map((v) => v.url));
    });
  });

  group('5.26.199 bottom nav', () {
    test('no misaligned pill overlay and transparent tap overlay', () {
      final app = File('lib/app.dart').readAsStringSync();
      expect(app, contains('FloatingTabBar('));
      final src = File('lib/widgets/floating_tab_bar.dart').readAsStringSync();
      expect(app, isNot(contains('-0.42')));
      expect(src, isNot(contains('-0.42')));
      expect(src, contains('NoSplash.splashFactory'));
      expect(src, contains('overlayColor: const WidgetStatePropertyAll<Color>(Colors.transparent)'));
      expect(src, contains('elevation: 0'));
    });
  });

  group('5.26.199 업데이트 안내', () {
    testWidgets('shows once after an update, not on fresh install', (tester) async {
      SharedPreferences.setMockInitialValues({kWhatsNewSeenKey: '5.26.198'});
      final s = await _state(firstPage: const [], prefs: {kWhatsNewSeenKey: '5.26.198'});
      addTearDown(s.dispose);
      await tester.pumpWidget(LogosBoxApp(appState: s));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('whats-new-dialog')), findsOneWidget);
      expect(find.textContaining('업데이트 안내 · 5.26.227'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('whats-new-close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('whats-new-dialog')), findsNothing);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(kWhatsNewSeenKey), '5.26.227');
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('fresh install records version without dialog', (tester) async {
      final s = await _state(firstPage: const []);
      addTearDown(s.dispose);
      await tester.pumpWidget(LogosBoxApp(appState: s));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('whats-new-dialog')), findsNothing);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(kWhatsNewSeenKey), '5.26.227');
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
