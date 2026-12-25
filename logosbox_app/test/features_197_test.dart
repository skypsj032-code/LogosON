import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/widgets/live_capture_control.dart';
import 'package:material_ui/material_ui.dart';

const _native = MethodChannel('com.church.logosbox/native_engine');

void main() {
  testWidgets('5.26.197 saving shows progress, stage and keeps protected strings', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.reset);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_native, (call) async {
      if (call.method == 'liveCaptureStatuses') {
        return {
          'audio': {
            'state': 'saving',
            'bytes': 3 * 1048576,
            'saveStage': '녹음 변환 중',
            'savePercent': 45,
            'gaps': '10:00:00-10:00:02',
          },
          'video': {'state': 'saving'},
        };
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_native, null));
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: LiveCaptureControl(source: LiveAudioSource.church)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('파일 확인 및 저장 중…'), findsNWidgets(2));
    expect(find.byType(LinearProgressIndicator), findsNWidgets(2));
    final bars = tester.widgetList<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(bars.any((b) => b.value == 0.45), isTrue);
    expect(bars.any((b) => b.value == null), isTrue);
    expect(find.text('녹음 변환 중 · 45% · 수신 3.0 MB'), findsOneWidget);
    expect(find.text('잠시만 기다려 주세요'), findsOneWidget);
    expect(find.text('수신 불안정 1회'), findsOneWidget);
    expect(find.text('(자동 이어받음)'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
