import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/widgets/live_capture_control.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('CTS video start, stop and only report after ready', (
    tester,
  ) async {
    const channel = MethodChannel('com.church.logosbox/native_engine');
    var state = 'idle';
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final args = call.arguments as Map;
      expect(args['source'], 'cts');
      if (call.method == 'liveCaptureStatuses') {
        return {
          'audio': {'state': 'idle'},
          'video': {'state': state, 'canRecover': false, 'elapsed': 12},
        };
      }
      if (args['command'] == 'start') {
        expect(args['kind'], 'video');
        return state = 'video';
      }
      if (args['command'] == 'stop') {
        expect(args['kind'], 'video');
        return state = 'saving';
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: LiveCaptureControl(source: LiveAudioSource.cts)),
      ),
    );
    await tester.pump();
    expect(find.text('라이브 녹음'), findsOneWidget);
    await tester.tap(find.text('라이브 녹화'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('라이브 녹화 중 · 0:00:12'), findsOneWidget);
    expect(find.text('라이브 녹음'), findsOneWidget);
    expect(find.text('저장 완료 · 보관함에서 확인'), findsNothing);
    await tester.tap(find.text('녹화 중지·저장'));
    await tester.pump();
    expect(find.text('파일 확인 및 저장 중…'), findsOneWidget);
    expect(find.text('저장 완료 · 보관함에서 확인'), findsNothing);
    state = 'saved';
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('저장 완료 · 보관함에서 확인'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
