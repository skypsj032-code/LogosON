import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/data/sermon_classifier.dart';
import 'package:logosbox_app/screens/bible_sermon_finder_screen.dart';
import 'package:logosbox_app/screens/category_browser_screen.dart';
import 'package:logosbox_app/screens/sermon_browser_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/auto_download_service.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:logosbox_app/theme/logos_tokens.dart';
import 'package:logosbox_app/widgets/sanctuary_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

VideoItem _v(String title, String suffix, String seq) => VideoItem(
      title: title,
      date: '2026-07-19',
      url: 'https://ybsvod.vcast.im/vod/se20260719-$suffix.mp4/index.m3u8',
      seq: seq,
    );

final _sermon = _v('로마서 8장 설교', 'sun4', '1');
final _praise = _v('로마서 찬송 노래', 'sun5', '2');
final _sign = _v('로마서 수어 영상', 'sign', '3');
final _chn = _v('로마서 번역 영상', 'chn', '4');
final _unknown = _v('로마서 다른 형식', 'other', '5');
final _hub = _v('[예물찬양] 로마서 노래', 'wed', '6');
final _all = [_praise, _sign, _chn, _sermon, _unknown, _hub];

Map<String, Object> _json(VideoItem v) => {
      'title': v.title,
      'date': v.date,
      'url': v.url,
      'seq': v.seq,
      'category': v.category,
    };

ChurchApi _api(List<Uri> requests) => ChurchApi(
      client: MockClient((req) async {
        requests.add(req.url);
        http.Response ok(Object o) => http.Response(
              jsonEncode(o),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
        final page = req.url.queryParameters['pg'];
        final key = req.url.queryParameters['key'];
        if (req.url.path.endsWith('tv_home.php')) {
          return ok([
            {
              'key': 'B139',
              'category': '예배',
              'items': [
                {'videos': [_praise, _sign].map(_json).toList()},
              ],
            },
            {
              'key': 'B140',
              'category': '찬양',
              'items': [
                {
                  'videos': [
                    _json(const VideoItem(
                      title: '기존 찬양',
                      date: '2026-07-20',
                      url: 'https://ybsvod.vcast.im/vod/so20260720-a.mp4/index.m3u8',
                      seq: '20',
                    )),
                  ],
                },
              ],
            },
          ]);
        }
        if (req.url.path.endsWith('tv_list.php') && page == '1') {
          if (key == 'B140') {
            return ok([
              _json(const VideoItem(
                title: '기존 찬양',
                date: '2026-07-20',
                url: 'https://ybsvod.vcast.im/vod/so20260720-a.mp4/index.m3u8',
                seq: '20',
              )),
            ]);
          }
          return ok(_all.map(_json).toList());
        }
        return ok(const []);
      }),
    );

Future<AppState> _state(List<Uri> requests) async {
  SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true});
  final store = await LocalStore.open();
  return AppState(
    store: store,
    api: _api(requests),
    guideApi: ChurchGuideApi(
      client: MockClient((_) async => http.Response('[]', 200)),
    ),
    playback: PlaybackController(store: store, enableVideoPlugin: false),
  );
}

Widget _wrap(AppState s, Widget home) => AppStateScope(
      state: s,
      child: MaterialApp(theme: LogosTheme.build(Brightness.light), home: home),
    );

void _expectGeneralOnly() {
  expect(find.text(_sermon.title), findsOneWidget);
  expect(find.text(_unknown.title), findsOneWidget);
  for (final v in [_praise, _sign, _chn, _hub]) {
    expect(find.text(v.title), findsNothing, reason: v.title);
  }
}

Future<void> _tapChip(WidgetTester tester, String label) async {
  final chip = find.widgetWithText(SanctuaryFilterChip, label);
  await tester.ensureVisible(chip);
  await tester.pumpAndSettle();
  await tester.tap(chip);
  await tester.pumpAndSettle();
}

double _contrast(Color a, Color b) {
  final x = a.computeLuminance();
  final y = b.computeLuminance();
  return x > y ? (x + 0.05) / (y + 0.05) : (y + 0.05) / (x + 0.05);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('5.26.220 classifies stream suffixes and praise hub categories', () {
    expect(SermonClassifier.classifyUrl(_sermon.url), SermonMediaKind.sermon);
    expect(SermonClassifier.classifyUrl(_praise.url), SermonMediaKind.praise);
    expect(SermonClassifier.classifyUrl(_sign.url), SermonMediaKind.sign);
    expect(SermonClassifier.classifyUrl(_chn.url), SermonMediaKind.chinese);
    expect(
      SermonClassifier.classifyUrl(
          'https://example.org/se20250720_2-chn.mp4/index.m3u8'),
      SermonMediaKind.chinese,
    );
    expect(SermonClassifier.classifyUrl(_unknown.url), SermonMediaKind.other);
    expect(SermonClassifier.classifyUrl(''), SermonMediaKind.other);
    expect(SermonClassifier.sermons(_all), [_sermon, _unknown]);
    for (final category in ['예배 찬양', '예물찬양', '특송', '찬양대', '찬양기도', '집회']) {
      expect(
        SermonClassifier.isGeneralSermon(_sermon.copyWith(category: category)),
        isFalse,
        reason: category,
      );
    }
    for (final code in ['BS202', 'BS203', 'BS204', 'BS201', 'BS111', 'BS200']) {
      expect(
        SermonClassifier.isGeneralSermon(_unknown.copyWith(
          detailUrl: 'https://www.ybstv.com/page/subp.html?cd=$code&pg=A',
        )),
        isFalse,
        reason: code,
      );
    }
    expect(SermonClassifier.canFollow(_sermon, _praise), isFalse);
    expect(SermonClassifier.canFollow(_sermon, _unknown), isTrue);
    expect(SermonClassifier.canFollow(_praise, _praise), isTrue);
    expect(SermonClassifier.canFollow(_sign, _sign), isTrue);
    expect(SermonClassifier.canFollow(_chn, _chn), isTrue);
  });

  test('5.26.220 home, search, praise and auto-download use the sermon filter', () async {
    final requests = <Uri>[];
    final api = _api(requests);
    final home = await api.fetchHomeFeed();
    final sermons = home.sections.firstWhere((s) => s.key == 'B139').videos;
    expect(sermons.map((v) => v.url), [_sermon.url, _unknown.url]);
    final praise = home.sections.firstWhere((s) => s.key == 'B140').videos;
    expect(praise.where((v) => v.url == _praise.url).length, 1);
    expect(
      requests.any((u) =>
          u.queryParameters['key'] == 'B139' &&
          u.queryParameters['list_qty'] == '100'),
      isTrue,
    );

    for (final category in ['SERMON', 'B139']) {
      final full = await api.searchVideos('로마서', categoryKey: category);
      expect(full.map((v) => v.url).toSet(), {_sermon.url, _unknown.url});
      final quick = await api.searchVideosQuick('로마서', categoryKey: category);
      expect(quick.items.map((v) => v.url).toSet(), {_sermon.url, _unknown.url});
    }
    final global = await api.searchVideos('로마서');
    expect(global.map((v) => v.url), contains(_praise.url));

    final merged = await api.fetchPraisePage();
    expect(merged.map((v) => v.title), ['기존 찬양', _praise.title]);

    final duplicateUrl = VideoItem(
      title: '같은 주소',
      date: '2026-07-19',
      url: _praise.url,
    );
    final duplicateSeq = _praise.copyWith(url: 'https://example.org/other.mp4');
    expect(SermonClassifier.mergePraise([duplicateUrl], [_praise]).length, 1);
    expect(SermonClassifier.mergePraise([duplicateSeq], [_praise]).length, 1);

    final picks = AutoDownloadService.pickCandidates(
      latest: _all,
      savedNames: {},
      queuedTitles: {},
      alreadyAutoDownloaded: 0,
      maxKeep: 10,
    );
    expect(picks.map((v) => v.url), [_sermon.url, _unknown.url]);
  });

  testWidgets('5.26.220 sermon browser excludes non-sermons but keeps 중국어 and 수어',
      (tester) async {
    tester.view.physicalSize = const Size(500, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final requests = <Uri>[];
    final s = await _state(requests);
    addTearDown(s.dispose);
    await tester.pumpWidget(_wrap(s, const SermonBrowserScreen()));
    await tester.pumpAndSettle();
    _expectGeneralOnly();
    expect(
      requests.any((u) =>
          u.queryParameters['key'] == 'B139' &&
          u.queryParameters['list_qty'] == '100'),
      isTrue,
    );

    await _tapChip(tester, '중국어 설교');
    expect(find.text(_chn.title), findsOneWidget);
    expect(find.text(_sermon.title), findsNothing);
    expect(find.text(_sign.title), findsNothing);

    await _tapChip(tester, '수어 설교');
    expect(find.text(_sign.title), findsOneWidget);
    expect(find.text(_chn.title), findsNothing);
    expect(find.text(_sermon.title), findsNothing);

    await _tapChip(tester, '전체 설교');
    _expectGeneralOnly();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('5.26.220 category browser and Bible finder exclude non-sermons',
      (tester) async {
    tester.view.physicalSize = const Size(500, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = await _state(<Uri>[]);
    addTearDown(s.dispose);

    await tester.pumpWidget(_wrap(
      s,
      const CategoryBrowserScreen(title: '설교', categoryKey: 'B139'),
    ));
    await tester.pumpAndSettle();
    _expectGeneralOnly();
    await tester.pumpWidget(const SizedBox.shrink());

    await tester.pumpWidget(_wrap(
      s,
      const CategoryBrowserScreen(title: '찬양', categoryKey: 'B140'),
    ));
    await tester.pumpAndSettle();
    expect(find.text(_praise.title), findsOneWidget);
    expect(find.text('기존 찬양'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());

    await tester.pumpWidget(_wrap(
      s,
      BibleSermonFinderScreen(search: (_) async => _all),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('bible-tab-new')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('bible-book-로마서')));
    await tester.pumpAndSettle();
    _expectGeneralOnly();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('OLED card and separator boundaries remain visible on black', () {
    final theme = LogosTheme.build(Brightness.dark, oled: true);
    final c = theme.extension<LogosColors>()!;
    expect(c.canvas, const Color(0xFF000000));
    expect(c.surface, c.canvas);
    expect(_contrast(c.cardBorder, c.canvas), greaterThanOrEqualTo(3));
    expect(_contrast(c.separator, c.surface), greaterThanOrEqualTo(3));
    expect(theme.colorScheme.outline, c.cardBorder);
    expect(theme.dividerTheme.color, c.separator);

    final highContrast = LogosTheme.build(
      Brightness.dark,
      oled: true,
      highContrast: true,
    ).extension<LogosColors>()!;
    expect(_contrast(highContrast.cardBorder, highContrast.canvas),
        greaterThanOrEqualTo(3));
    expect(_contrast(highContrast.separator, highContrast.surface),
        greaterThanOrEqualTo(3));
  });

  for (final mode in ['light', 'dark', 'oled']) {
    test('5.26.220 button and chip contrast: $mode', () {
      final theme = LogosTheme.build(
        mode == 'light' ? Brightness.light : Brightness.dark,
        oled: mode == 'oled',
      );
      final c = theme.extension<LogosColors>()!;
      final fill = theme.outlinedButtonTheme.style!.backgroundColor!
          .resolve(<WidgetState>{})!;
      final border =
          theme.outlinedButtonTheme.style!.side!.resolve(<WidgetState>{})!;
      final expectedFill = switch (mode) {
        'light' => const Color(0xFFF1EDE8),
        'dark' => const Color(0xFF35302B),
        _ => const Color(0xFF262626),
      };
      final expectedBorder = switch (mode) {
        'light' => const Color(0xFF948B82),
        'dark' => const Color(0xFF837A70),
        _ => const Color(0xFF5C5C5C),
      };
      expect(fill, expectedFill);
      expect(border.color, expectedBorder);
      expect(border.width, 1);
      expect(theme.chipTheme.backgroundColor, expectedFill);
      final chipSide = theme.chipTheme.side! as WidgetStateBorderSide;
      expect(chipSide.resolve(<WidgetState>{})!.color, expectedBorder);
      final selected = chipSide.resolve(<WidgetState>{WidgetState.selected})!;
      expect(selected.color, c.accent);
      expect(theme.chipTheme.selectedColor, c.softRed);
      for (final bg in [theme.scaffoldBackgroundColor, c.surface]) {
        expect(_contrast(border.color, bg), greaterThanOrEqualTo(3));
        expect(_contrast(selected.color, bg), greaterThanOrEqualTo(3));
      }
      expect(_contrast(c.ink, fill), greaterThanOrEqualTo(4.5));
      expect(
        theme.filledButtonTheme.style!.backgroundColor!.resolve(<WidgetState>{}),
        c.primaryFill,
      );
      final seg = theme.segmentedButtonTheme.style!;
      expect(seg.backgroundColor!.resolve(<WidgetState>{}), expectedFill);
      expect(
        seg.backgroundColor!.resolve(<WidgetState>{WidgetState.selected}),
        c.softRed,
      );
    });
  }
}
