import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/screens/live_alarm.dart';
import 'package:logosbox_app/widgets/live_capture_control.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('scheduled minutes have no upper limit (min 1)', () {
    expect(clampScheduledMinutes(0), 1);
    expect(clampScheduledMinutes(20), 20);
    expect(clampScheduledMinutes(50), 50);
    expect(clampScheduledMinutes(100), 100);
    expect(clampScheduledMinutes(180), 180);
    expect(clampScheduledMinutes(181), 181);
    expect(clampScheduledMinutes(200), 200);
    expect(clampScheduledMinutes(500), 500);
    expect(clampScheduledMinutes(1440), 1440);
    expect(clampScheduledMinutes(-5), 1);
  });

  testWidgets('direct input: invalid shows error, empty or 0 means unlimited', (tester) async {
    const channel = MethodChannel('com.church.logosbox/native_engine');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'liveCaptureStatuses') {
        return {
          'audio': {'state': 'idle'},
          'video': {'state': 'idle'},
        };
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: LiveCaptureControl(source: LiveAudioSource.church)),
      ),
    );
    await tester.pump();

    Future<void> openDialog() async {
      await tester.tap(find.byType(DropdownButton<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('직접 입력 (분)…').last);
      await tester.pumpAndSettle();
      expect(find.text('원하는 분 입력 (비우면 제한 없음)'), findsOneWidget);
    }

    await openDialog();
    await tester.enterText(find.byType(TextField), 'abc');
    await tester.tap(find.text('적용'));
    await tester.pumpAndSettle();
    expect(find.text('1 이상의 숫자를 입력해 주세요.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '-5');
    await tester.tap(find.text('적용'));
    await tester.pumpAndSettle();
    expect(find.text('1 이상의 숫자를 입력해 주세요.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '200');
    await tester.tap(find.text('적용'));
    await tester.pumpAndSettle();
    expect(find.text('직접 입력 · 200분'), findsOneWidget);

    await openDialog();
    await tester.enterText(find.byType(TextField), '500');
    await tester.tap(find.text('적용'));
    await tester.pumpAndSettle();
    expect(find.text('직접 입력 · 500분'), findsOneWidget);

    await openDialog();
    await tester.enterText(find.byType(TextField), '50');
    await tester.tap(find.text('적용'));
    await tester.pumpAndSettle();
    expect(find.text('직접 입력 · 50분'), findsOneWidget);

    await openDialog();
    await tester.enterText(find.byType(TextField), '');
    await tester.tap(find.text('적용'));
    await tester.pumpAndSettle();
    expect(find.text('시간 제한 없음 (기본)'), findsOneWidget);

    // Pick 20, then reset with 0.
    await openDialog();
    await tester.enterText(find.byType(TextField), '20');
    await tester.tap(find.text('적용'));
    await tester.pumpAndSettle();
    expect(find.text('직접 입력 · 20분'), findsOneWidget);
    await openDialog();
    await tester.enterText(find.byType(TextField), '0');
    await tester.tap(find.text('적용'));
    await tester.pumpAndSettle();
    expect(find.text('시간 제한 없음 (기본)'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
