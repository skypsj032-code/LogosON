import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/data/sermon_series.dart';
import 'package:logosbox_app/screens/sermon_browser_screen.dart';
import 'package:logosbox_app/screens/sermon_series_screen.dart';
import 'package:logosbox_app/widgets/sanctuary_widgets.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:logosbox_app/widgets/whats_new_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

Future<AppState> _state({
  List<VideoItem> firstPage = const [],
  List<VideoItem> archive = const [],
}) async {
  SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true});
  final store = await LocalStore.open();
  final client = MockClient((req) async {
    if (req.url.path.endsWith('tv_list.php') && req.url.queryParameters['key'] == 'B139') {
      final size = int.tryParse(req.url.queryParameters['list_qty'] ?? '50') ?? 50;
      final page = int.tryParse(req.url.queryParameters['pg'] ?? '1') ?? 1;
      final body = page != 1 ? const <VideoItem>[] : (size >= 500 ? archive : firstPage);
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

List<String> _titles(List<SermonListEntry> entries) =>
    [for (final e in entries) e.group?.baseTitle ?? e.video!.title];

/// Series list data:
/// - `가장 긴 시리즈`: 4 episodes, newest 2020-01-26 (oldest series)
/// - `나 시리즈`: 2 episodes, newest 2023-05-14
/// - `가 시리즈`: 2 episodes, newest 2023-05-14 (same count + date as `나`)
/// - `최신 시리즈`: 3 episodes, newest 2024-06-16
final _seriesData = [
  _v('최신 시리즈 3', '2024-06-16', 'n3.mp4'),
  _v('최신 시리즈 2', '2024-06-09', 'n2.mp4'),
  _v('최신 시리즈 1', '2024-06-02', 'n1.mp4'),
  _v('나 시리즈 2', '2023-05-14', 'b2.mp4'),
  _v('나 시리즈 1', '2023-05-07', 'b1.mp4'),
  _v('가 시리즈 2', '2023-05-14', 'a2.mp4'),
  _v('가 시리즈 1', '2023-05-07', 'a1.mp4'),
  _v('가장 긴 시리즈 4', '2020-01-26', 'l4.mp4'),
  _v('가장 긴 시리즈 3', '2020-01-19', 'l3.mp4'),
  _v('가장 긴 시리즈 2', '2020-01-12', 'l2.mp4'),
  _v('가장 긴 시리즈 1', '2020-01-05', 'l1.mp4'),
  _v('홀로 선 설교', '2024-06-23', 's.mp4'),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('5.26.204 series sort', () {
    List<SermonListEntry> series() =>
        groupSermonSeries(_seriesData).where((e) => e.isSeries).toList();

    test('latest keeps the existing newest-first order', () {
      final input = series();
      expect(_titles(input), ['최신 시리즈', '나 시리즈', '가 시리즈', '가장 긴 시리즈']);
      expect(_titles(sortSermonSeries(input, SermonSeriesSort.latest)), _titles(input));
    });

    test('mostEpisodes: count desc, then newest date desc, then title', () {
      final input = series();
      final sorted = sortSermonSeries(input, SermonSeriesSort.mostEpisodes);
      expect(_titles(sorted), ['가장 긴 시리즈', '최신 시리즈', '가 시리즈', '나 시리즈']);
      expect(sorted.map((e) => e.group!.count).toList(), [4, 3, 2, 2]);
    });

    test('same count: newer latest date first, regardless of title', () {
      final entries = groupSermonSeries([
        _v('하늘 시리즈 2', '2019-01-13', 'h2.mp4'),
        _v('하늘 시리즈 1', '2019-01-06', 'h1.mp4'),
        _v('바다 시리즈 2', '2022-02-13', 'o2.mp4'),
        _v('바다 시리즈 1', '2022-02-06', 'o1.mp4'),
      ]).where((e) => e.isSeries).toList();
      expect(
        _titles(sortSermonSeries(entries, SermonSeriesSort.mostEpisodes)),
        ['바다 시리즈', '하늘 시리즈'],
      );
    });

    test('input list is not modified', () {
      final input = series();
      final before = _titles(input);
      sortSermonSeries(input, SermonSeriesSort.mostEpisodes);
      sortSermonSeries(input, SermonSeriesSort.latest);
      expect(_titles(input), before);
      final copy = sortSermonSeries(input, SermonSeriesSort.latest);
      expect(identical(copy, input), isFalse);
    });

    test('labels', () {
      expect(SermonSeriesSort.latest.label, '최신순');
      expect(SermonSeriesSort.mostEpisodes.label, '편수 많은 순');
    });
  });

  group('5.26.204 설교 → 시리즈 sort UI', () {
    List<String> cardOrder(WidgetTester tester) {
      final cards = tester.widgetList<SermonSeriesCard>(find.byType(SermonSeriesCard));
      return [for (final c in cards) c.group.baseTitle];
    }

    testWidgets('최신순 / 편수 많은 순 chips reorder the series list', (tester) async {
      tester.view.physicalSize = const Size(420, 6000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = await _state(firstPage: _seriesData, archive: _seriesData);
      addTearDown(s.dispose);
      await tester.pumpWidget(_app(s, const SermonBrowserScreen()));
      await tester.pumpAndSettle();

      // Sort chips appear only in `시리즈` view.
      expect(find.byKey(const ValueKey('sermon-series-sort')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('sermon-series-chip')));
      await tester.pumpAndSettle();
      final latest = find.byKey(const ValueKey('sermon-series-sort-latest'));
      final most = find.byKey(const ValueKey('sermon-series-sort-mostEpisodes'));
      expect(latest, findsOneWidget);
      expect(most, findsOneWidget);
      expect(find.text('최신순'), findsOneWidget);
      expect(find.text('편수 많은 순'), findsOneWidget);
      expect(find.text('시리즈 4개'), findsOneWidget);

      // Default: 최신순.
      expect(tester.widget<SanctuaryFilterChip>(latest).selected, isTrue);
      expect(cardOrder(tester), ['최신 시리즈', '나 시리즈', '가 시리즈', '가장 긴 시리즈']);

      await tester.tap(most);
      await tester.pumpAndSettle();
      expect(tester.widget<SanctuaryFilterChip>(most).selected, isTrue);
      expect(tester.widget<SanctuaryFilterChip>(latest).selected, isFalse);
      expect(cardOrder(tester), ['가장 긴 시리즈', '최신 시리즈', '가 시리즈', '나 시리즈']);

      // Leave `시리즈` and come back: selection is kept and still applied.
      await tester.tap(find.text('전체 주제'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('sermon-series-sort')), findsNothing);
      expect(find.byType(SermonSeriesCard), findsNothing);
      await tester.tap(find.byKey(const ValueKey('sermon-series-chip')));
      await tester.pumpAndSettle();
      expect(tester.widget<SanctuaryFilterChip>(most).selected, isTrue);
      expect(cardOrder(tester), ['가장 긴 시리즈', '최신 시리즈', '가 시리즈', '나 시리즈']);

      await tester.tap(latest);
      await tester.pumpAndSettle();
      expect(cardOrder(tester), ['최신 시리즈', '나 시리즈', '가 시리즈', '가장 긴 시리즈']);
    });
  });

  test('5.26.204 release version', () {
    expect(kCurrentReleaseVersion, '5.26.206');
    expect(kWhatsNewNotes['5.26.204']!.join(' '), contains('편수 많은 순'));
  });
}
