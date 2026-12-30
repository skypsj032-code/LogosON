import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/services/app_updater.dart';
import 'package:logosbox_app/services/notice_banner_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const body = '{"versionName":"5.26.220","versionCode":11077}';

  test('5.26.220 public addresses use logoson.pages.dev', () {
    expect(kUpdateManifestUrl, 'https://logoson.pages.dev/update.json');
    expect(
      kUpdateManifestFallbackUrl,
      'https://skypsj032-code.github.io/LogosON/update.json',
    );
    expect(kNoticeUrl, 'https://logoson.pages.dev/notice.json');
    expect(
      File('lib/screens/more_screen.dart').readAsStringSync(),
      contains('https://logoson.pages.dev/privacy-policy.html'),
    );
    expect(
      File('lib/services/bug_report_service.dart').readAsStringSync(),
      contains('https://github.com/skypsj032-code/logoson-bug-reports/issues/new'),
    );
  });

  test('update check uses only the new address when it succeeds', () async {
    final calls = <String>[];
    final updater = AppUpdater(client: MockClient((req) async {
      calls.add(req.url.toString());
      return http.Response(body, 200);
    }));
    expect((await updater.fetchManifest())?.versionCode, 11077);
    expect(calls, [kUpdateManifestUrl]);
  });

  for (final failure in ['404', '500', 'network', 'invalid']) {
    test('update check falls back once after primary failure: $failure', () async {
      final calls = <String>[];
      final updater = AppUpdater(client: MockClient((req) async {
        calls.add(req.url.toString());
        if (req.url.toString() == kUpdateManifestFallbackUrl) {
          return http.Response(body, 200);
        }
        if (failure == 'network') throw http.ClientException('offline');
        if (failure == 'invalid') return http.Response('<html></html>', 200);
        return http.Response('', int.parse(failure));
      }));
      expect((await updater.fetchManifest())?.versionCode, 11077);
      expect(calls, [kUpdateManifestUrl, kUpdateManifestFallbackUrl]);
    });
  }

  test('update check stops after both addresses fail', () async {
    final calls = <String>[];
    final updater = AppUpdater(client: MockClient((req) async {
      calls.add(req.url.toString());
      return http.Response('', 404);
    }));
    expect(await updater.fetchManifest(), isNull);
    expect(calls, [kUpdateManifestUrl, kUpdateManifestFallbackUrl]);
  });

  test('notice banner reads the new static address', () async {
    SharedPreferences.setMockInitialValues({});
    final calls = <String>[];
    final service = NoticeBannerService(client: MockClient((req) async {
      calls.add(req.url.toString());
      if (req.url.toString() == kNoticeUrl) {
        return http.Response(
          '{"id":"1","active":true,"text":"notice"}',
          200,
        );
      }
      return http.Response('', 404);
    }));
    expect((await service.fetch()).text, 'notice');
    expect(calls, contains('https://logoson.pages.dev/notice.json'));
  });
}
