import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/screens/home_screen.dart';
import 'package:logosbox_app/screens/library_screen.dart';
import 'package:logosbox_app/screens/live_screen.dart';
import 'package:logosbox_app/screens/local_short_stt_sheet.dart';
import 'package:logosbox_app/screens/more_screen.dart';
import 'package:logosbox_app/screens/player_screen.dart';
import 'package:logosbox_app/screens/settings_screen.dart';
import 'package:logosbox_app/screens/video_search_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/native_bridge.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:logosbox_app/widgets/sanctuary_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestBridge extends NativeBridge {
  _TestBridge({this.recordings = const []});

  final List<Map<Object?, Object?>> recordings;
  int importFolderCalls = 0;

  @override
  Future<NativeCapabilities> getCapabilities() async => const NativeCapabilities(
        platform: 'android',
        sdkInt: 35,
        supportsPip: true,
        supportsBackgroundRecording: true,
        supportsWearSync: true,
        engineStage: 'phase2',
      );

  @override
  Future<PlaybackSettings> getPlaybackSettings() async =>
      const PlaybackSettings(usageStatsSend: false, liveWait: false);

  @override
  Future<String> getAppVersion() async => '5.26.217';

  @override
  Future<List<Map<Object?, Object?>>?> listRecordings() async => recordings;

  @override
  Future<int?> importSavedMedia({bool folder = false}) async {
    if (folder) importFolderCalls++;
    return 1;
  }
}

class _FakeChurchApi extends ChurchApi {
  _FakeChurchApi({required this.liveOpen})
      : super(client: MockClient((_) async => http.Response('[]', 200)));

  final bool liveOpen;

  @override
  Future<LiveStatus> fetchLiveStatus() async => LiveStatus(
        open: liveOpen,
        url: liveOpen ? 'https://cdn.example.com/live.m3u8' : '',
        message: liveOpen
            ? '주일예배 실시간 방송'
            : '월,화,수,목,금,토 (09:00 ~ 13:30) 매일 오전기도모임',
      );

  @override
  Future<HomeFeedData> fetchHomeFeed() async => const HomeFeedData(sections: []);
}

class _FakeGuideApi extends ChurchGuideApi {
  _FakeGuideApi() : super(client: MockClient((_) async => http.Response('', 200)));

  @override
  Future<GuidePage> bulletins(int page) async =>
      const GuidePage(entries: [], hasMore: false);

  @override
  Future<GuidePage> news(int page) async =>
      const GuidePage(entries: [], hasMore: false);

  @override
  Future<List<GuideEntry>> recentNewspaper(int limit) async => const [];
}

void _mockChannels() {
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  for (final name in [
    'com.church.logosbox/native_engine',
    'logoson/live-engine',
    'logoson/deep-link',
    'logoson/updater',
    'logoson/media-session',
    'logoson/auto-download',
    'logoson/saved-media',
    'logoson/church-updates',
    'logoson/worship-reminder',
    'logoson/drive-sync',
  ]) {
    messenger.setMockMethodCallHandler(MethodChannel(name), (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(MethodChannel(name), null));
  }
}

Future<({AppState state, _TestBridge bridge})> _makeState({
  bool liveOpen = false,
  Map<String, Object> prefs = const {},
  List<Map<Object?, Object?>> recordings = const [],
}) async {
  SharedPreferences.setMockInitialValues({
    'logoson.phone_options_imported_v1': true,
    'logoson.whats_new_seen_version': '5.26.217',
    'logoson.app_guide_seen': true,
    ...prefs,
  });
  final store = await LocalStore.open();
  final bridge = _TestBridge(recordings: recordings);
  final state = AppState(
    store: store,
    api: _FakeChurchApi(liveOpen: liveOpen),
    guideApi: _FakeGuideApi(),
    playback: PlaybackController(store: store, enableVideoPlugin: false),
    nativeBridge: bridge,
  );
  await state.initCapabilities();
  return (state: state, bridge: bridge);
}

Widget _wrap(
  AppState state,
  Widget child, {
  Brightness brightness = Brightness.light,
  double textScale = 1.0,
  bool highContrast = false,
}) {
  return AppStateScope(
    state: state,
    child: MaterialApp(
      theme: LogosTheme.build(brightness, highContrast: highContrast),
      builder: (context, w) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          highContrast: highContrast,
        ),
        child: w!,
      ),
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('SanctuaryCard tonal reduces repeated borders in light mode but restores border in high contrast',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: LogosTheme.build(Brightness.light),
        home: const Scaffold(
          body: Column(
            children: [
              SanctuaryCard(
                key: ValueKey('tonal-card'),
                tone: SanctuaryCardTone.tonal,
                child: Text('안내'),
              ),
              SanctuaryCard(
                key: ValueKey('featured-card'),
                tone: SanctuaryCardTone.featured,
                child: Text('핵심'),
              ),
            ],
          ),
        ),
      ),
    );
    final tonalMat = tester.widget<Material>(
      find.descendant(of: find.byKey(const ValueKey('tonal-card')), matching: find.byType(Material)).first,
    );
    final featuredMat = tester.widget<Material>(
      find.descendant(of: find.byKey(const ValueKey('featured-card')), matching: find.byType(Material)).first,
    );
    expect((tonalMat.shape as RoundedRectangleBorder).side.style, BorderStyle.none);
    expect((featuredMat.shape as RoundedRectangleBorder).side.style, BorderStyle.solid);

    await tester.pumpWidget(
      MaterialApp(
        theme: LogosTheme.build(Brightness.light, highContrast: true),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(highContrast: true),
          child: child!,
        ),
        home: const Scaffold(
          body: SanctuaryCard(
            key: ValueKey('tonal-card-hc'),
            tone: SanctuaryCardTone.tonal,
            child: Text('고대비 안내'),
          ),
        ),
      ),
    );
    final hcMat = tester.widget<Material>(
      find.descendant(of: find.byKey(const ValueKey('tonal-card-hc')), matching: find.byType(Material)).first,
    );
    expect((hcMat.shape as RoundedRectangleBorder).side.style, BorderStyle.solid);
  });

  testWidgets('Home promotes live card first when open and visually separates 이어서 보기 vs 처음부터',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 900);
    addTearDown(tester.view.reset);
    _mockChannels();

    final resumeJson = jsonEncode({
      'sermon-1': const ResumeRecord(
        key: 'sermon-1',
        title: '은혜의 말씀 주일예배',
        url: 'https://example.com/1',
        date: '2026-12-27',
        thumbnail: '',
        positionMs: 300000,
        durationMs: 3600000,
        updatedAtMs: 1000,
      ).toJson(),
    });
    final h = await _makeState(
      liveOpen: true,
      prefs: {'logosbox.resume_map': resumeJson},
    );
    addTearDown(h.state.dispose);

    await tester.pumpWidget(_wrap(h.state, const HomeScreen()));
    await tester.pumpAndSettle();

    // Live card is promoted above the 3-col featured shortcuts when live is open.
    final liveBadgeY = tester.getTopLeft(find.text('방송 중')).dy;
    final sermonsY = tester.getTopLeft(find.byKey(const ValueKey('home-featured-sermons'))).dy;
    expect(liveBadgeY, lessThan(sermonsY));

    // Continue watching (filled) and restart (outlined) buttons are >= 48dp and visually distinct.
    final cont = find.byKey(const ValueKey('home-resume-continue'));
    final restart = find.byKey(const ValueKey('home-resume-restart'));
    await tester.ensureVisible(restart);
    await tester.pumpAndSettle();
    expect(tester.getSize(cont).height, greaterThanOrEqualTo(48));
    expect(tester.getSize(restart).height, greaterThanOrEqualTo(48));
    final restartBtn = tester.widget<OutlinedButton>(restart);
    final side = restartBtn.style?.side?.resolve(<WidgetState>{});
    expect(side?.style, BorderStyle.solid);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Discoverability: B11 folder import menu, S04 non-drag home layout reorder, P18 player back',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    _mockChannels();

    final h = await _makeState();
    addTearDown(h.state.dispose);

    // B11: Library overflow menu exposes explicit 폴더 불러오기.
    await tester.pumpWidget(_wrap(h.state, const LibraryScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('library-more-menu')));
    await tester.pumpAndSettle();
    final folderMenu = find.byKey(const ValueKey('library-import-folder'));
    expect(folderMenu, findsOneWidget);
    expect(find.text('폴더 불러오기'), findsOneWidget);
    await tester.tap(folderMenu);
    await tester.pumpAndSettle();
    expect(h.bridge.importFolderCalls, 1);

    // S04: Settings opens home card layout editor with 48dp up/down buttons.
    await tester.pumpWidget(_wrap(h.state, const SettingsScreen()));
    await tester.pumpAndSettle();
    final layoutRow = find.byKey(const ValueKey('settings-home-layout-row'));
    await tester.scrollUntilVisible(layoutRow, 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(layoutRow);
    await tester.pumpAndSettle();
    final upBtn = find.byKey(const ValueKey('home-layout-up-search'));
    expect(upBtn, findsOneWidget);
    expect(tester.getSize(upBtn).height, greaterThanOrEqualTo(48));
    await tester.tap(upBtn);
    await tester.pumpAndSettle();
    await tester.tap(find.text('적용하기'));
    await tester.pumpAndSettle();
    expect(h.state.homeLayout.first.id, HomeCardId.search);

    // Player portrait header has a visible >=48dp back button.
    await h.state.playback.open(
      const VideoItem(
        title: '주일설교 테스트',
        date: '2026-12-27',
        url: 'https://example.com/v.mp4',
      ),
    );
    await tester.pumpWidget(_wrap(h.state, const PlayerScreen()));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    final backBtn = find.byKey(const ValueKey('player-back-button'));
    expect(backBtn, findsOneWidget);
    expect(tester.getSize(backBtn).height, greaterThanOrEqualTo(48));
    expect(tester.getSize(backBtn).width, greaterThanOrEqualTo(48));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final brightness in Brightness.values) {
    testWidgets('Core screens render without overflow at 320dp and 200% text scale in ${brightness.name}',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 720);
      addTearDown(tester.view.reset);
      _mockChannels();

      final h = await _makeState();
      addTearDown(h.state.dispose);

      for (final screen in const <Widget>[
        HomeScreen(),
        LiveScreen(),
        LibraryScreen(),
        MoreScreen(),
        SettingsScreen(),
      ]) {
        await tester.pumpWidget(_wrap(
          h.state,
          screen,
          brightness: brightness,
          textScale: 2.0,
        ));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '${screen.runtimeType} ${brightness.name}');
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('B01 resume deletion requires confirmation and preserves history on cancel',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    _mockChannels();

    final resumeJson = jsonEncode({
      'sermon-1': const ResumeRecord(
        key: 'sermon-1',
        title: '주일예배 은혜의 말씀',
        url: 'https://example.com/1',
        date: '2026-12-27',
        thumbnail: '',
        positionMs: 754000,
        durationMs: 3540000,
        updatedAtMs: 1000,
      ).toJson(),
    });
    final h = await _makeState(prefs: {'logosbox.resume_map': resumeJson});
    addTearDown(h.state.dispose);

    await tester.pumpWidget(_wrap(h.state, const LibraryScreen()));
    await tester.pumpAndSettle();

    final delBtn = find.byKey(const ValueKey('library-resume-delete-sermon-1'));
    await tester.ensureVisible(delBtn);
    await tester.pumpAndSettle();
    await tester.tap(delBtn);
    await tester.pumpAndSettle();

    expect(find.text('이 재생 기록을 삭제할까요?'), findsOneWidget);
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(h.state.sortedResumeList.length, 1);

    await tester.tap(delBtn);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('resume-delete-confirm')));
    await tester.pumpAndSettle();
    expect(h.state.sortedResumeList, isEmpty);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'Populated library, search, player, home layout editor, and short STT fit 320dp 200%',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 720);
    addTearDown(tester.view.reset);
    _mockChannels();

    const sampleVideo = VideoItem(
      title: '주일 2부 예배 생명의 말씀 전체 제목 테스트',
      date: '2026-12-27',
      url: 'https://example.com/v1.mp4',
    );
    final resumeJson = jsonEncode({
      'sermon-1': const ResumeRecord(
        key: 'sermon-1',
        title: '주일 2부 예배 생명의 말씀 전체 제목 테스트',
        url: 'https://example.com/v1.mp4',
        date: '2026-12-27',
        thumbnail: '',
        positionMs: 754000,
        durationMs: 3540000,
        updatedAtMs: 1000,
      ).toJson(),
    });
    final bookmarksJson = jsonEncode([
      const SermonBookmark(
        id: 'bm-1',
        video: sampleVideo,
        videoKey: 'url:https://example.com/v1.mp4',
        positionMs: 452000,
        createdAtMs: 2000,
        memo: '기도와 감사로 하루를 시작하자',
      ).toJson(),
    ]);
    final h = await _makeState(
      prefs: {
        'logosbox.resume_map': resumeJson,
        'logosbox.sermon_bookmarks': bookmarksJson,
        'logosbox.recent_searches': <String>['주일예배', '기도회'],
      },
      recordings: const [
        {
          'uri': 'content://media/external/audio/101',
          'name': '20261227_주일예배_설교_녹음.m4a',
          'kind': 'audio',
          'origin': 'recording',
          'bytes': 12582912,
          'dateSeconds': 1735000000,
        },
      ],
    );
    addTearDown(h.state.dispose);

    // Populated LibraryScreen (B01, B02, B12/B14/B15)
    await tester.pumpWidget(_wrap(h.state, const LibraryScreen(), textScale: 2.0));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'Populated LibraryScreen 320dp 200%');

    // VideoSearchScreen (Q01)
    await tester.pumpWidget(_wrap(h.state, const VideoSearchScreen(), textScale: 2.0));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'VideoSearchScreen 320dp 200%');

    // LocalShortSttPanel (M05)
    await tester.pumpWidget(_wrap(h.state, const LocalShortSttPanel(), textScale: 2.0));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('local-short-stt-close')), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const ValueKey('local-short-stt-close'))).height,
      greaterThanOrEqualTo(48),
    );
    expect(tester.takeException(), isNull, reason: 'LocalShortSttPanel 320dp 200%');

    // PlayerScreen portrait (P01-P06, P20)
    await h.state.playback.open(sampleVideo);
    await tester.pumpWidget(_wrap(h.state, const PlayerScreen(), textScale: 2.0));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byKey(const ValueKey('player-back-button')), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'PlayerScreen 320dp 200%');

    // SettingsScreen -> Home layout editor sheet (S04) at 320dp 200%
    await tester.pumpWidget(_wrap(h.state, const SettingsScreen(), textScale: 2.0));
    await tester.pumpAndSettle();
    final layoutRow = find.byKey(const ValueKey('settings-home-layout-row'));
    await tester.scrollUntilVisible(
      layoutRow,
      200,
      maxScrolls: 120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(layoutRow);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-layout-close')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-layout-down-live')), findsOneWidget);
    final upSearch = find.byKey(const ValueKey('home-layout-up-search'));
    await tester.scrollUntilVisible(
      upSearch,
      120,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    expect(upSearch, findsOneWidget);
    expect(tester.getSize(upSearch).height, greaterThanOrEqualTo(48));
    expect(tester.takeException(), isNull, reason: 'Home layout editor 320dp 200%');

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
