import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logosbox_app/services/live_engine.dart';

void main() {
  test('Android live texture, screen state and transport use one session', () async {
    const channel = MethodChannel('logoson/live-engine');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return call.method == 'open' ? 31 : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final controller = AndroidLiveController(
      Uri.parse('https://example.org/live.m3u8'), 'cts', 'CTS', false);
    await controller.initialize();
    expect(controller.surfaceId, 31);
    expect(controller.value.isInitialized, isTrue);
    await controller.play();
    await controller.visibility(true, false);
    await controller.visibility(false, true);
    await controller.visibility(false, false);
    await controller.setVolume(.4);
    expect(controller.value.volume, .4);
    await controller.pause();
    await controller.dispose();
    await controller.dispose();
    expect(calls.map((c) => c.method), [
      'open','play','visibility','visibility','visibility','volume','pause','dispose',
    ]);
    expect(calls.map((c) => c.arguments['id']).toSet(), hasLength(1));
    expect(calls[2].arguments['hidden'], isTrue);
    expect(calls[3].arguments['listen'], isTrue);
    expect(calls[4].arguments['hidden'], isFalse);
    expect(calls[4].arguments['listen'], isFalse);
  });
}
