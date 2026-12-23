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

  testWidgets('Unlimited mode is default and hides remaining time and extend buttons', (
    tester,
  ) async {
    const channel = MethodChannel('com.church.logosbox/native_engine');
    int? startedMinutes;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final args = call.arguments as Map;
      if (call.method == 'liveCaptureStatuses') {
        return {
          'audio': {
            'state': startedMinutes != null ? 'audio' : 'idle',
            'unlimited': true,
            'remaining': -1,
            'extendable': 0,
            'elapsed': 60,
            'free': 1024 * 1024 * 1024,
            'combined': 10 * 1024 * 1024,
          },
          'video': {'state': 'idle'},
        };
      }
      if (args['command'] == 'start') {
        startedMinutes = args['minutes'] as int?;
        return 'audio';
      }
      return 'idle';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: LiveCaptureControl(source: LiveAudioSource.church)),
      ),
    );
    await tester.pump();
    expect(find.text('시간 제한 없음 (기본)'), findsOneWidget);
    await tester.tap(find.text('라이브 녹음'));
    await tester.pump();
    expect(startedMinutes, 0);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.textContaining('라이브 녹음 중 · 0:01:00'), findsOneWidget);
    expect(find.textContaining('저장 공간 약'), findsOneWidget);
    expect(find.textContaining('남은 시간'), findsNothing);
    expect(find.text('+30분'), findsNothing);
    expect(find.text('+60분'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
