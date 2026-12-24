import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/app.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/screens/church_guide_screen.dart';
import 'package:logosbox_app/screens/live_alarm.dart';
import 'package:logosbox_app/screens/notebook_lm_screen.dart';
import 'package:logosbox_app/screens/rename_recording_dialog.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

AppState _makeState(LocalStore store) {
  final client = MockClient((req) async {
    return http.Response.bytes(
      utf8.encode(jsonEncode(const [])),
      200,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );
  });
  return AppState(
    store: store,
    api: ChurchApi(client: client),
    guideApi: ChurchGuideApi(client: client),
    playback: PlaybackController(store: store, enableVideoPlugin: false),
  );
}

void main() {
  test('UserPlaylist persistence & CRUD keeps original resume/videos intact', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = LocalStore(prefs);

    const v1 = VideoItem(
      title: '주일 설교 1',
      date: '2026-12-20',
      url: 'https://cdn.yonsei.or.kr/v1.mp4',
      seq: '101',
    );
    const v2 = VideoItem(
      title: '주일 설교 2',
      date: '2026-12-21',
      url: 'https://cdn.yonsei.or.kr/v2.mp4',
      seq: '102',
    );

    await store.saveResumeRecord(
      ResumeRecord(
        key: v1.resumeKey,
        title: v1.title,
        date: v1.date,
        url: v1.url,
        thumbnail: v1.thumbnail,
        positionMs: 120000,
        durationMs: 600000,
        updatedAtMs: 1000,
      ),
    );

    final state = _makeState(store);
    addTearDown(state.dispose);

    final created = await state.createPlaylist('은혜의 설교', initialVideo: v1);
    expect(created, isNotNull);
    expect(state.userPlaylists, hasLength(1));
    expect(state.userPlaylists.first.videos, hasLength(1));

    await state.addVideoToPlaylist(created!.id, v2);
    await state.addVideoToPlaylist(created.id, v2); // duplicate ignored
    expect(state.userPlaylists.first.videos, hasLength(2));

    await state.renamePlaylist(created.id, '새벽 묵상');
    expect(state.userPlaylists.first.name, '새벽 묵상');

    // Reload from SharedPreferences to verify persistence
    final reloaded = LocalStore(prefs).loadUserPlaylists();
    expect(reloaded, hasLength(1));
    expect(reloaded.first.name, '새벽 묵상');
    expect(reloaded.first.videos.map((v) => v.seq), ['101', '102']);

    await state.removeVideoFromPlaylist(created.id, v1);
    expect(state.userPlaylists.first.videos, hasLength(1));

    await state.deletePlaylist(created.id);
    expect(state.userPlaylists, isEmpty);
    // Original resume record must remain untouched after deleting playlist
    expect(state.resumeFor(v1), isNotNull);
    expect(state.resumeFor(v1)!.positionMs, 120000);
  });

  test('churchGuideAdjacentIndex respects bounds and excludes worship', () {
    expect(
      churchGuideAdjacentIndex(
        section: ChurchGuideSection.bulletins,
        currentIndex: 0,
        totalCount: 3,
        delta: -1,
      ),
      isNull,
    );
    expect(
      churchGuideAdjacentIndex(
        section: ChurchGuideSection.bulletins,
        currentIndex: 0,
        totalCount: 3,
        delta: 1,
      ),
      1,
    );
    expect(
      churchGuideAdjacentIndex(
        section: ChurchGuideSection.news,
        currentIndex: 2,
        totalCount: 3,
        delta: 1,
      ),
      isNull,
    );
    expect(
      churchGuideAdjacentIndex(
        section: ChurchGuideSection.newspaper,
        currentIndex: 2,
        totalCount: 3,
        delta: -1,
      ),
      1,
    );
    expect(
      churchGuideAdjacentIndex(
        section: ChurchGuideSection.worship,
        currentIndex: 1,
        totalCount: 3,
        delta: 1,
      ),
      isNull,
    );
  });

  test('NotebookLM export, schedule edit helpers, and filename sanitizer work', () {
    final text = formatNotebookLmExport(const [
      NotebookExportItem(
        id: '1',
        title: '주일 2부 예배',
        url: 'https://cdn.yonsei.or.kr/1.mp4',
      ),
      NotebookExportItem(
        id: '2',
        title: '수요 예배',
        url: 'https://cdn.yonsei.or.kr/2.mp4',
      ),
    ]);
    expect(text, contains('1. 주일 2부 예배'));
    expect(text, contains('https://cdn.yonsei.or.kr/1.mp4'));
    expect(text, contains('2. 수요 예배'));
    expect(formatNotebookLmExport(const []), isEmpty);

    expect(clampScheduledMinutes(0), 1);
    expect(clampScheduledMinutes(30), 30);
    expect(clampScheduledMinutes(60), 60);
    expect(clampScheduledMinutes(500), 500);
    expect(clampScheduledMinutes(200), 200);
    expect(clampScheduledMinutes(1440), 1440);

    expect(legacyRepeatToDaysMask('daily', DateTime.monday), 127);
    expect(legacyRepeatToDaysMask('weekly', DateTime.wednesday), 1 << 2);
    expect(legacyRepeatToDaysMask('once', DateTime.sunday), 0);

    expect(sanitizeRecordingName('  주일/설교:1부*  '), '주일_설교_1부_');
  });

  testWidgets('Bottom tab preserves 더보기 and adapts to cover & foldable widths', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final state = _makeState(LocalStore(prefs));
    addTearDown(state.dispose);

    // Compact cover screen width (340 x 400)
    tester.view.physicalSize = const Size(340, 400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(LogosBoxApp(appState: state));
    await tester.pump();

    // 5.26.181: square cover shows the compact now-playing screen; 전체 메뉴 opens tabs.
    expect(find.text('지금 재생 중'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    await tester.tap(find.text('전체 메뉴'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.descendant(of: find.byType(NavigationBar), matching: find.text('더보기')), findsOneWidget);
    final navBar = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(navBar.destinations, hasLength(4));
    final fourthDest = navBar.destinations[3] as NavigationDestination;
    expect(fourthDest.label, '더보기');
    expect(fourthDest.tooltip, '더보기 탭');
    expect(tester.takeException(), isNull);

    // Unfolded foldable width (680 x 820) switches to NavigationRail
    tester.view.physicalSize = const Size(680, 820);
    await tester.pump();
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.text('더보기'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
