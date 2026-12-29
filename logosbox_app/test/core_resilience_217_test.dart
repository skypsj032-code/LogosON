import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/screens/app_update_screen.dart';
import 'package:logosbox_app/screens/praise_hub_screen.dart';
import 'package:logosbox_app/services/app_updater.dart';
import 'package:logosbox_app/services/auto_download_service.dart';
import 'package:logosbox_app/services/native_bridge.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ThrowingUpdaterNative extends UpdaterNative {
  const _ThrowingUpdaterNative();

  @override
  Future<Map<String, dynamic>> buildInfo() async {
    throw StateError('native unavailable');
  }
}

class _FailingListBridge extends NativeBridge {
  @override
  Future<List<Map<Object?, Object?>>?> listRecordings() async {
    throw PlatformException(code: 'io', message: 'cannot list');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('PraiseHubScreen shows retry button on load error and recovers on tap', (tester) async {
    var calls = 0;
    await tester.pumpWidget(MaterialApp(
      theme: LogosTheme.build(Brightness.light),
      home: PraiseHubScreen(
        loader: (code) async {
          calls++;
          if (calls == 1) throw Exception('network down');
          return [
            YbsVideo(
              title: '주 은혜임을 ($code)',
              pageUrl: 'https://ybstv.kr/vod/$code/1',
              thumbnail: '',
              date: '2026-12-29',
            ),
          ];
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('찬양 목록을 불러오지 못했어요. 연결을 확인해 주세요.'), findsOneWidget);
    final retryBtn = find.byKey(const ValueKey('praise-retry-btn'));
    expect(retryBtn, findsOneWidget);

    await tester.tap(retryBtn);
    await tester.pumpAndSettle();

    expect(find.textContaining('주 은혜임을'), findsWidgets);
    expect(find.byKey(const ValueKey('praise-retry-btn')), findsNothing);
  });

  testWidgets('AppUpdateScreen handles buildInfo failure without getting stuck', (tester) async {
    final updater = AppUpdater(
      client: MockClient((_) async => http.Response('{}', 500)),
      native: const _ThrowingUpdaterNative(),
    );
    await tester.pumpWidget(MaterialApp(
      theme: LogosTheme.build(Brightness.light),
      home: AppUpdateScreen(updater: updater),
    ));
    await tester.pumpAndSettle();

    expect(find.text('업데이트 정보를 불러오지 못했어요. 인터넷 연결과 앱 상태를 확인해 주세요.'), findsOneWidget);
    expect(find.byKey(const ValueKey('update-recheck')), findsOneWidget);
  });

  test('AutoDownloadService skips instead of re-downloading when listRecordings fails', () async {
    SharedPreferences.setMockInitialValues({'auto_download_wifi_enabled': true});
    final svc = AutoDownloadService.instance;
    await svc.load();
    await svc.setEnabled(true);

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.church.logosbox/native_engine'),
      (call) async {
        if (call.method == 'getNetworkType') return 'wifi';
        return null;
      },
    );
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('com.church.logosbox/native_engine'),
        null,
      );
    });

    final count = await svc.runIfDue(
      api: ChurchApi(),
      bridge: _FailingListBridge(),
      force: true,
    );
    expect(count, 0);
    expect(svc.lastResult, '보관함 목록을 확인하지 못해 자동 다운로드를 건너뛰었어요.');
  });

  test('core resilience guards exist in review, home, search, notes, and backup', () {
    final review = File('lib/screens/sermon_review_screen.dart').readAsStringSync();
    expect(review, contains("const ValueKey('review-retry-btn')"));
    expect(review, contains('설교 복습 노트를 불러오지 못했어요. 다시 시도해 주세요.'));

    final home = File('lib/screens/home_screen.dart').readAsStringSync();
    expect(home, contains('방송 확인 실패 · 연결을 확인해 주세요'));
    expect(home, contains('안내 링크를 열지 못했어요. 기본 브라우저 앱을 확인해 주세요.'));

    final search = File('lib/screens/video_search_screen.dart').readAsStringSync();
    expect(search, contains("const ValueKey('search-trends-error')"));

    final notes = File('lib/screens/timestamp_notes_screen.dart').readAsStringSync();
    expect(notes, contains('class _MemoEditDialogState'));
    expect(notes, contains('_ctrl.dispose()'));

    final backup = File('lib/services/backup_service.dart').readAsStringSync();
    expect(backup, contains('lastBackupRollbackFailures'));
  });
}
