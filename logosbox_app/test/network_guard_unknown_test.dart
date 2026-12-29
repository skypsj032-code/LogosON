import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logosbox_app/services/network_guard.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('unknown platform results never become Wi-Fi', () {
    for (final value in [null, '', 'ethernet', 'unexpected']) {
      expect(normalizeNetworkType(value), 'unknown');
    }
    expect(normalizeNetworkType('wifi'), 'wifi');
    expect(normalizeNetworkType('cellular'), 'cellular');
    expect(normalizeNetworkType('none'), 'none');
  });
  test('unknown network prompts when mobile-data warning is enabled', () {
    expect(shouldWarnOnCellular(networkType: 'unknown', warnOnCellular: true, sessionSuppressed: false), isTrue);
    expect(shouldWarnOnCellular(networkType: 'unknown', warnOnCellular: false, sessionSuppressed: false), isFalse);
  });
  test('Android platform failures are not mistaken for Wi-Fi', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    const channel = MethodChannel('com.church.logosbox/native_engine');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
    });
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    expect(await NetworkGuard.instance.networkType(), 'unknown');
    messenger.setMockMethodCallHandler(channel, (_) async => throw PlatformException(code: 'unavailable'));
    expect(await NetworkGuard.instance.networkType(), 'unknown');
    messenger.setMockMethodCallHandler(channel, (_) async => 'wifi');
    expect(await NetworkGuard.instance.networkType(), 'wifi');
  });
}
