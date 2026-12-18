import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/app.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response _jsonOk(Object body) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      200,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

AppState _buildTestState(LocalStore store) {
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
                {
                  'seq': 101,
                  'title': '주일 2부 예배 - 믿음의 역사',
                  'date': '2026-12-14',
                  'url': 'https://cdn.yonsei.or.kr/101.mp4',
                },
              ],
            },
          ],
        },
      ]);
    }
    if (uri.contains('tv_list.php')) {
      return _jsonOk([
        {
          'seq': 202,
          'title': '은혜의 찬양',
          'date': '2026-12-10',
          'url': 'https://cdn.yonsei.or.kr/202.mp4',
        },
      ]);
    }
    if (uri.contains('v1/trends')) {
      return _jsonOk({'terms': ['믿음', '기도', '감사']});
    }
    if (uri.contains('cd=YN002') && !uri.contains('mo=_view')) {
      return http.Response.bytes(
        utf8.encode('''
        <div onclick="location.href='/page/subp.html?cd=YN002&amp;mo=_view&amp;seq=10'">
          <p class="text-overflo">2026년 12월 13일 교회 주보</p>
          <p class="list-date">2026-12-13</p>
        </div>
        '''),
        200,
      );
    }
    if (uri.contains('cd=YNO02') && !uri.contains('mo=_view')) {
      return http.Response.bytes(
        utf8.encode(
          '<a href="/mc/page/subp.html?cd=YNO02&amp;mo=_view&amp;seq=12&amp;pno=1">결혼 감사 소식</a><span>2026-12-12</span>',
        ),
        200,
      );
    }
    if (uri.contains('cd=YNO02') && uri.contains('mo=_view')) {
      return http.Response.bytes(
        utf8.encode('<div class="sub-content">예식 일시: 토요일 오후 1시</div>'),
        200,
      );
    }
    if (uri.contains('news.yonsei.or.kr')) {
      return http.Response.bytes(utf8.encode('등록된 게시물이 없습니다'), 200);
    }
    return http.Response('Not found', 404);
  });

  return AppState(
    store: store,
    api: ChurchApi(client: client),
    guideApi: ChurchGuideApi(client: client),
    playback: PlaybackController(store: store, enableVideoPlugin: false),
  );
}

void main() {
  testWidgets('Phone layout renders tabs, search, sermon browser, and player safely', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = await LocalStore.open();
    final state = _buildTestState(store);

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(LogosBoxApp(appState: state));
    await tester.pumpAndSettle();

    expect(find.text('로고스박스'), findsOneWidget);
    expect(find.text('방송 중'), findsOneWidget);
    expect(find.text('주일 2부 예배 - 믿음의 역사'), findsOneWidget);

    await tester.tap(find.text('라이브'));
    await tester.pumpAndSettle();
    expect(find.text('연세중앙교회 생방송 송출 중'), findsOneWidget);

    await tester.tap(find.text('보관함'));
    await tester.pumpAndSettle();
    expect(find.text('이어보기 (0)'), findsOneWidget);

    await tester.tap(find.text('더보기'));
    await tester.pumpAndSettle();
    expect(find.text('교회 안내'), findsOneWidget);

    await tester.tap(find.text('영상 검색'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '은혜');
    await tester.tap(find.text('검색').last);
    await tester.pumpAndSettle();
    expect(find.text('은혜의 찬양'), findsOneWidget);

    await tester.tap(find.text('은혜의 찬양'));
    await tester.pumpAndSettle();
    expect(find.text('듣기 모드'), findsOneWidget);
  });

  testWidgets('Wide desktop dark mode renders NavigationRail without overflow', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'logosbox.theme_mode': 'dark',
    });
    final store = await LocalStore.open();
    final state = _buildTestState(store);

    tester.view.physicalSize = const Size(1100, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(LogosBoxApp(appState: state));
    await tester.pumpAndSettle();

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.text('로고스박스'), findsOneWidget);
  });
}
