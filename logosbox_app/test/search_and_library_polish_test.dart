import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/screens/library_screen.dart';
import 'package:logosbox_app/screens/video_search_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:logosbox_app/widgets/modern_search_bar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response _jsonOk(Object body) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      200,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

List<Map<String, Object>> _items(int count, {String prefix = '영혼 설교'}) => [
      for (var i = 1; i <= count; i++)
        {
          'seq': i,
          'title': '$prefix $i',
          'date': '2026-12-${(i % 28 + 1).toString().padLeft(2, '0')}',
          'url': 'https://ybsvod.vcast.im/vod/s$i.mp4/index.m3u8',
          'thumbnail': '',
        },
    ];

Future<AppState> _makeState(http.Client client) async {
  SharedPreferences.setMockInitialValues({
    'logoson.phone_options_imported_v1': true,
  });
  final store = await LocalStore.open();
  return AppState(
    store: store,
    api: ChurchApi(client: client),
    guideApi: ChurchGuideApi(client: client),
    playback: PlaybackController(store: store, enableVideoPlugin: false),
  );
}

class _DelayedSearchState extends AppState {
  _DelayedSearchState(LocalStore store, http.Client client)
      : super(
          store: store,
          api: ChurchApi(client: client),
          guideApi: ChurchGuideApi(client: client),
          playback: PlaybackController(store: store, enableVideoPlugin: false),
        );

  final firstSave = Completer<void>();

  @override
  Future<void> rememberSearch(String query) =>
      query == '영혼' ? firstSave.future : Future<void>.value();
}

Widget _wrap(
  AppState state,
  Widget child, {
  double textScale = 1.0,
  Brightness brightness = Brightness.light,
}) =>
    AppStateScope(
      state: state,
      child: MaterialApp(
        theme: LogosTheme.build(brightness),
        builder: (context, w) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
          ),
          child: w!,
        ),
        home: Scaffold(body: child),
      ),
    );

Future<void> _settle(WidgetTester tester, {int ticks = 10}) async {
  for (var i = 0; i < ticks; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final name in const [
      'com.church.logosbox/native_engine',
      'logoson/live-engine',
      'logoson/deep-link',
      'logoson/updater',
    ]) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (call) async {
        if (call.method == 'getCapabilities') {
          return {'platform': 'android', 'sdkInt': 34};
        }
        if (call.method == 'listRecordings') return <Object?>[];
        if (call.method == 'playbackSettings') return <String, Object?>{};
        if (call.method == 'getLauncherIcon') return 'record';
        return null;
      });
    }
  });

  group('ChurchApi 2-stage search & bounded anchor fallback', () {
    test('searchVideosQuick uses list_qty=100, reports hasMoreArchive, skips anchor on hits', () async {
      final requests = <Uri>[];
      var countToReturn = 100;
      final api = ChurchApi(
        client: MockClient((req) async {
          if (req.url.path.endsWith('tv_list.php')) {
            requests.add(req.url);
            return _jsonOk(_items(countToReturn));
          }
          return _jsonOk([]);
        }),
      );

      final big = await api.searchVideosQuick('영혼');
      expect(requests, hasLength(1));
      expect(requests.single.queryParameters['key'], 'S000');
      expect(requests.single.queryParameters['list_qty'], '100');
      expect(big.hasMoreArchive, isTrue);
      expect(big.items, hasLength(100));

      requests.clear();
      countToReturn = 12;
      final small = await api.searchVideosQuick('영혼');
      expect(requests, hasLength(1));
      expect(requests.single.queryParameters['list_qty'], '100');
      expect(small.hasMoreArchive, isFalse);
      expect(small.items, hasLength(12));
    });

    test('searchVideosQuick falls back to bounded list_qty=200 anchor when empty', () async {
      final requests = <Uri>[];
      final api = ChurchApi(
        client: MockClient((req) async {
          if (req.url.path.endsWith('tv_list.php')) {
            requests.add(req.url);
            final sw = req.url.queryParameters['sw'] ?? '';
            if (sw == '주일예배') return _jsonOk([]);
            return _jsonOk([
              {
                'seq': 801,
                'title': '주일 예배 성령 충만',
                'date': '2026-12-07',
                'url': 'https://ybsvod.vcast.im/vod/v801.mp4/index.m3u8',
              },
            ]);
          }
          return _jsonOk([]);
        }),
      );

      final res = await api.searchVideosQuick('주일예배');
      expect(requests, hasLength(2));
      expect(requests[0].queryParameters['list_qty'], '100');
      expect(requests[1].queryParameters['list_qty'], '200');
      expect(res.hasMoreArchive, isFalse);
      expect(res.items.map((v) => v.seq), ['801']);
    });

    test('searchVideos skips anchor when primary >= 15 and bounds anchor to 200 when < 15', () async {
      final requests = <Uri>[];
      var countToReturn = 20;
      final api = ChurchApi(
        client: MockClient((req) async {
          if (req.url.path.endsWith('tv_list.php')) {
            requests.add(req.url);
            final qty = req.url.queryParameters['list_qty'];
            if (qty == '5000') return _jsonOk(_items(countToReturn));
            return _jsonOk([]);
          }
          return _jsonOk([]);
        }),
      );

      final many = await api.searchVideos('영혼');
      expect(many, hasLength(20));
      expect(requests, hasLength(1));
      expect(requests.single.queryParameters['list_qty'], '5000');

      requests.clear();
      countToReturn = 2;
      final few = await api.searchVideos('영혼');
      expect(few, hasLength(2));
      expect(requests, hasLength(2));
      expect(requests[0].queryParameters['list_qty'], '5000');
      expect(requests[1].queryParameters['list_qty'], '200');
    });
  });

  group('VideoSearchScreen 2-stage UX', () {
    for (final brightness in Brightness.values) {
      testWidgets('320dp Korean search at 200% in $brightness', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 640);
        addTearDown(tester.view.reset);
        final state = await _makeState(MockClient((req) async {
          if (req.url.host == 'www.ybstv.com') {
            return http.Response('<html></html>', 200);
          }
          if (req.url.toString().contains('v1/trends')) {
            return _jsonOk({'terms': <String>[]});
          }
          return _jsonOk([]);
        }));
        addTearDown(state.dispose);
        await tester.pumpWidget(_wrap(
          state,
          const VideoSearchScreen(),
          textScale: 2,
          brightness: brightness,
        ));
        await _settle(tester);
        final input = find.byType(TextField);
        final submit = find.widgetWithText(FilledButton, '검색');
        expect(tester.getTopLeft(submit).dy,
            greaterThanOrEqualTo(tester.getBottomLeft(input).dy));
        expect(tester.getSize(submit).height, greaterThanOrEqualTo(48));
        await tester.enterText(input, '함께 드리는 주일 예배');
        await tester.tap(submit);
        await _settle(tester);
        expect(find.text('검색 결과가 없어요.'), findsOneWidget);
        expect(find.text('다른 검색어로 찾아보세요.'), findsOneWidget);
        await tester.tap(find.byTooltip('검색어 지우기'));
        await _settle(tester);
        expect(find.text('최근 검색어'), findsOneWidget);
        expect(find.text('모두 지우기'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }

    testWidgets('shows Stage 1 results immediately while Stage 2 expands archive', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(384, 832);
      addTearDown(tester.view.reset);

      final stage2 = Completer<http.Response>();
      final client = MockClient((req) async {
        if (req.url.host == 'www.ybstv.com') {
          return http.Response('<html></html>', 200);
        }
        if (req.url.toString().contains('v1/trends')) {
          return _jsonOk({'terms': <String>[]});
        }
        if (req.url.path.endsWith('tv_list.php')) {
          final qty = req.url.queryParameters['list_qty'];
          if (qty == '100') return _jsonOk(_items(100));
          if (qty == '5000') return stage2.future;
        }
        return _jsonOk([]);
      });
      final state = await _makeState(client);
      addTearDown(state.dispose);

      await tester.pumpWidget(_wrap(state, const VideoSearchScreen()));
      await _settle(tester);

      await tester.enterText(
        find.descendant(
          of: find.byType(ModernSearchBar),
          matching: find.byType(TextField),
        ),
        '영혼',
      );
      await tester.tap(
        find.descendant(
          of: find.byType(ModernSearchBar),
          matching: find.text('검색'),
        ),
      );
      await _settle(tester);

      expect(find.byKey(const ValueKey('search-result-count')), findsOneWidget);
      expect(find.text('검색 결과 100건'), findsOneWidget);
      expect(find.byKey(const ValueKey('search-archive-expanding')), findsOneWidget);
      expect(find.text('전체 설교 기록을 찾는 중…'), findsOneWidget);
      expect(tester.takeException(), isNull);

      stage2.complete(_jsonOk(_items(150)));
      await _settle(tester);

      expect(find.text('검색 결과 150건'), findsOneWidget);
      expect(find.byKey(const ValueKey('search-archive-expanding')), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('a delayed earlier search cannot replace the latest search', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(384, 832);
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true});
      final store = await LocalStore.open();
      final requests = <String?>[];
      final client = MockClient((req) async {
        if (req.url.path.endsWith('tv_list.php')) {
          requests.add(req.url.queryParameters['sw']);
          return _jsonOk(_items(20, prefix: '기도 설교'));
        }
        if (req.url.toString().contains('v1/trends')) return _jsonOk({'terms': <String>[]});
        if (req.url.host == 'www.ybstv.com') return http.Response('<html></html>', 200);
        return _jsonOk([]);
      });
      final state = _DelayedSearchState(store, client);
      addTearDown(state.dispose);
      await tester.pumpWidget(_wrap(state, const VideoSearchScreen()));
      await _settle(tester);
      final input = find.descendant(of: find.byType(ModernSearchBar), matching: find.byType(TextField));
      final submit = find.descendant(of: find.byType(ModernSearchBar), matching: find.text('검색'));
      await tester.enterText(input, '영혼');
      await tester.tap(submit);
      await tester.pump();
      await tester.enterText(input, '기도');
      await tester.tap(submit);
      await _settle(tester);
      expect(find.text('검색 결과 20건'), findsOneWidget);
      state.firstSave.complete();
      await _settle(tester);
      expect(requests, isNot(contains('영혼')));
      expect(find.text('검색 결과 20건'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('preserves Stage 1 results on Stage 2 failure and retries cleanly', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(384, 832);
      addTearDown(tester.view.reset);

      var stage2Attempts = 0;
      final stage2Queries = <String?>[];
      final client = MockClient((req) async {
        if (req.url.host == 'www.ybstv.com') {
          return http.Response('<html></html>', 200);
        }
        if (req.url.toString().contains('v1/trends')) {
          return _jsonOk({'terms': <String>[]});
        }
        if (req.url.path.endsWith('tv_list.php')) {
          final qty = req.url.queryParameters['list_qty'];
          if (qty == '100') return _jsonOk(_items(100));
          if (qty == '5000') {
            stage2Attempts++;
            stage2Queries.add(req.url.queryParameters['sw']);
            if (stage2Attempts == 1) {
              return http.Response('server error', 500);
            }
            return _jsonOk(_items(120));
          }
        }
        return _jsonOk([]);
      });
      final state = await _makeState(client);
      addTearDown(state.dispose);

      await tester.pumpWidget(_wrap(state, const VideoSearchScreen()));
      await _settle(tester);

      await tester.enterText(
        find.descendant(
          of: find.byType(ModernSearchBar),
          matching: find.byType(TextField),
        ),
        '영혼',
      );
      await tester.tap(
        find.descendant(
          of: find.byType(ModernSearchBar),
          matching: find.text('검색'),
        ),
      );
      await _settle(tester);

      expect(find.text('검색 결과 100건'), findsOneWidget);
      expect(find.byKey(const ValueKey('search-archive-retry')), findsOneWidget);
      expect(find.text('전체 다시 찾기'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.enterText(
        find.descendant(of: find.byType(ModernSearchBar), matching: find.byType(TextField)),
        '기도',
      );
      await tester.tap(find.text('전체 다시 찾기'));
      await _settle(tester);

      expect(stage2Attempts, 2);
      expect(stage2Queries, ['영혼', '영혼']);
      expect(find.text('검색 결과 120건'), findsOneWidget);
      expect(find.byKey(const ValueKey('search-archive-retry')), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('renders <= 20 results eagerly without SliverList', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(384, 832);
      addTearDown(tester.view.reset);

      final client = MockClient((req) async {
        if (req.url.host == 'www.ybstv.com') {
          return http.Response('<html></html>', 200);
        }
        if (req.url.toString().contains('v1/trends')) {
          return _jsonOk({'terms': <String>[]});
        }
        if (req.url.path.endsWith('tv_list.php')) {
          return _jsonOk(_items(20));
        }
        return _jsonOk([]);
      });
      final state = await _makeState(client);
      addTearDown(state.dispose);

      await tester.pumpWidget(_wrap(state, const VideoSearchScreen()));
      await _settle(tester);

      await tester.enterText(
        find.descendant(
          of: find.byType(ModernSearchBar),
          matching: find.byType(TextField),
        ),
        '영혼',
      );
      await tester.tap(
        find.descendant(
          of: find.byType(ModernSearchBar),
          matching: find.text('검색'),
        ),
      );
      await _settle(tester);

      expect(find.byKey(const ValueKey('search-result-count')), findsOneWidget);
      expect(find.text('검색 결과 20건'), findsOneWidget);
      expect(find.byType(SliverList), findsNothing);
      expect(find.text('영혼 설교 1'), findsOneWidget);
      expect(find.text('영혼 설교 20'), findsOneWidget);
      expect(find.text('YBSTV 아카이브에서 더 찾기'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('uses SliverList.builder when total results exceed 20', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(384, 832);
      addTearDown(tester.view.reset);

      final client = MockClient((req) async {
        if (req.url.host == 'www.ybstv.com') {
          return http.Response('<html></html>', 200);
        }
        if (req.url.toString().contains('v1/trends')) {
          return _jsonOk({'terms': <String>[]});
        }
        if (req.url.path.endsWith('tv_list.php')) {
          return _jsonOk(_items(21));
        }
        return _jsonOk([]);
      });
      final state = await _makeState(client);
      addTearDown(state.dispose);

      await tester.pumpWidget(_wrap(state, const VideoSearchScreen()));
      await _settle(tester);

      await tester.enterText(
        find.descendant(
          of: find.byType(ModernSearchBar),
          matching: find.byType(TextField),
        ),
        '영혼',
      );
      await tester.tap(
        find.descendant(
          of: find.byType(ModernSearchBar),
          matching: find.text('검색'),
        ),
      );
      await _settle(tester);

      expect(find.byKey(const ValueKey('search-result-count')), findsOneWidget);
      expect(find.text('검색 결과 21건'), findsOneWidget);
      final sliverListFinder = find.byType(SliverList);
      expect(sliverListFinder, findsOneWidget);
      final sliverList = tester.widget<SliverList>(sliverListFinder);
      expect(sliverList.delegate, isA<SliverChildBuilderDelegate>());
      expect(sliverList.delegate.estimatedChildCount, 21);
      // Search results are sorted newest first (date descending): 21 (12-22) is
      // at the top and 1 (12-02) is off-screen so the lazy builder skips it.
      expect(find.text('영혼 설교 21'), findsOneWidget);
      expect(find.text('영혼 설교 1'), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('LibraryScreen segmented filter bar fit', () {
    for (final width in [384.0, 360.0]) {
      testWidgets('4 filter tabs + origin button fit on one row at ${width.toInt()}dp x 1.0x', (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = Size(width, 840);
        addTearDown(tester.view.reset);

        final state = await _makeState(MockClient((_) async => _jsonOk([])));
        await state.initCapabilities();
        addTearDown(state.dispose);

        await tester.pumpWidget(_wrap(state, const LibraryScreen()));
        await tester.pumpAndSettle();

        final barRect = tester.getRect(find.byKey(const ValueKey('library-filter-bar')));
        for (final name in const ['all', 'video', 'audio', 'bookmarks']) {
          final tabRect = tester.getRect(find.byKey(ValueKey('library-filter-$name')));
          expect(
            tabRect.left,
            greaterThanOrEqualTo(barRect.left - 0.5),
            reason: '$name left clipped at ${width.toInt()}dp',
          );
          expect(
            tabRect.right,
            lessThanOrEqualTo(barRect.right + 0.5),
            reason: '$name right clipped at ${width.toInt()}dp',
          );
        }
        final originRect = tester.getRect(find.byKey(const ValueKey('library-origin-filter')));
        expect(originRect.left, greaterThanOrEqualTo(barRect.right - 0.5));
        expect(originRect.right, lessThanOrEqualTo(width - 15.0));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }

    for (final spec in const [(320.0, 1.0), (360.0, 1.5)]) {
      testWidgets('falls back without overflow at ${spec.$1.toInt()}dp x ${spec.$2}x', (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = Size(spec.$1, 840);
        addTearDown(tester.view.reset);

        final state = await _makeState(MockClient((_) async => _jsonOk([])));
        await state.initCapabilities();
        addTearDown(state.dispose);

        await tester.pumpWidget(
          _wrap(state, const LibraryScreen(), textScale: spec.$2),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  });
}
