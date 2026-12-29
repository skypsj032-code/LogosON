import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/services/app_updater.dart';

class _Native extends UpdaterNative {
  const _Native(this.cache);
  final String cache;
  @override
  Future<String?> cacheDir() async => cache;
  @override
  Future<String?> sha256File(String path) async => 'wrong-hash';
}

void main() {
  test('로그인 HTML은 설치 파일로 인정하지 않고 삭제한다', () async {
    final dir = await Directory.systemTemp.createTemp('logoson-update-test-');
    addTearDown(() => dir.delete(recursive: true));
    final client = MockClient((_) async => http.Response('<html>login</html>', 200));
    addTearDown(client.close);
    final result = await AppUpdater(client: client, native: _Native(dir.path)).download(
      const UpdateManifest(versionName: '5.26.216', versionCode: 11073, downloadUrl: 'https://example.org/app.apk'),
    );
    expect(result.status, 'failed');
    expect(result.path, isNull);
    expect(File('${dir.path}/updates/logoson-11073.apk').existsSync(), isFalse);
  });

  test('해시가 다른 파일은 설치 파일로 인정하지 않고 삭제한다', () async {
    final dir = await Directory.systemTemp.createTemp('logoson-update-test-');
    addTearDown(() => dir.delete(recursive: true));
    final client = MockClient((_) async => http.Response('PK test bytes', 200));
    addTearDown(client.close);
    final result = await AppUpdater(client: client, native: _Native(dir.path)).download(
      const UpdateManifest(versionName: '5.26.216', versionCode: 11073, downloadUrl: 'https://example.org/app.apk', sha256: 'expected'),
    );
    expect(result.status, 'mismatch');
    expect(result.path, isNull);
    expect(File('${dir.path}/updates/logoson-11073.apk').existsSync(), isFalse);
  });
}
