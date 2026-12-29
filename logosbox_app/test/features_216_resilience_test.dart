import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/screens/app_update_screen.dart';
import 'package:logosbox_app/services/app_updater.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:material_ui/material_ui.dart';

class _FakeUpdaterNative extends UpdaterNative {
  const _FakeUpdaterNative({
    required this.versionCode,
    required this.versionName,
    this.cachePath,
  });

  final int versionCode;
  final String versionName;
  final String? cachePath;

  @override
  Future<Map<String, dynamic>> buildInfo() async => {
        'versionCode': versionCode,
        'versionName': versionName,
      };

  @override
  Future<String?> cacheDir() async => cachePath;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('AppUpdater.download explains login/permission HTML response', () async {
    final tmp = Directory.systemTemp.createTempSync('logoson-updater-test-');
    addTearDown(() => tmp.deleteSync(recursive: true));

    final client = MockClient((req) async {
      return http.Response('<!doctype html><html><body>Sign in</body></html>', 200);
    });
    final updater = AppUpdater(
      client: client,
      native: _FakeUpdaterNative(
        versionCode: 11072,
        versionName: '5.26.215',
        cachePath: tmp.path,
      ),
    );
    const manifest = UpdateManifest(
      versionName: '5.26.216',
      versionCode: 11073,
      driveFileId: 'fakeId',
    );
    final outcome = await updater.download(manifest);
    expect(outcome.ok, isFalse);
    expect(outcome.status, 'failed');
    expect(outcome.message, contains('로그인·권한 확인'));
    expect(outcome.message, contains('브라우저로 받기'));
  });

  testWidgets('AppUpdateScreen hides browser download button when already up to date', (tester) async {
    final body = jsonEncode({
      'versionName': '5.26.216',
      'versionCode': 11073,
      'driveFileId': '1hgV6OsWnB4CeoxEXEt2EuSnV6coc0GKC',
      'downloadUrl': 'https://drive.google.com/uc?export=download&id=1hgV6OsWnB4CeoxEXEt2EuSnV6coc0GKC',
      'notes': ['테스트'],
    });
    final updater = AppUpdater(
      client: MockClient((_) async => http.Response(
            body,
            200,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          )),
      native: const _FakeUpdaterNative(versionCode: 11073, versionName: '5.26.216'),
    );
    await tester.pumpWidget(MaterialApp(
      theme: LogosTheme.build(Brightness.light),
      home: AppUpdateScreen(updater: updater),
    ));
    await tester.pumpAndSettle();
    expect(find.text('최신 버전을 사용하고 있어요.'), findsOneWidget);
    expect(find.byKey(const ValueKey('update-open-browser')), findsNothing);
  });

  testWidgets('AppUpdateScreen shows browser download button when update is available', (tester) async {
    final body = jsonEncode({
      'versionName': '5.26.217',
      'versionCode': 11074,
      'driveFileId': '1hgV6OsWnB4CeoxEXEt2EuSnV6coc0GKC',
      'downloadUrl': 'https://drive.google.com/uc?export=download&id=1hgV6OsWnB4CeoxEXEt2EuSnV6coc0GKC',
      'notes': ['새 업데이트'],
    });
    final updater = AppUpdater(
      client: MockClient((_) async => http.Response(
            body,
            200,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          )),
      native: const _FakeUpdaterNative(versionCode: 11073, versionName: '5.26.216'),
    );
    await tester.pumpWidget(MaterialApp(
      theme: LogosTheme.build(Brightness.light),
      home: AppUpdateScreen(updater: updater),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('update-download-install')), findsOneWidget);
    expect(find.byKey(const ValueKey('update-open-browser')), findsOneWidget);
  });

  test('player_screen error banner provides inline retry action', () {
    final src = File('lib/screens/player_screen.dart').readAsStringSync();
    expect(src, contains("ValueKey('player-error-retry')"));
    expect(src, contains('onPressed: playback.loading ? null : playback.retry'));
  });
}
