import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:logosbox_app/screens/live_alarm.dart';

void main() {
  testWidgets('playback and capture schedules retain separate identities', (tester) async {
    const channel = MethodChannel('com.church.logosbox/native_engine');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final at = DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch;
    final rows = <Map<String,dynamic>>[
      {'id':'a','at':at,'kind':'play','days':5,'title':'새벽 말씀','url':'https://example.org/a.mp4'},
      {'id':'b','at':at,'kind':'audio','source':'cts','minutes':30,'days':127},
    ];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'scheduleList') return rows;
      expect(call.method,'liveAlarm');
      expect(call.arguments['op'],'cancel');
      expect(call.arguments['id'],'a');
      rows.removeAt(0);
      return {'status':'ok'};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: ScheduleList(live:true)));
    await tester.pumpAndSettle();
    expect(find.textContaining('매주 월·수'), findsOneWidget);
    expect(find.textContaining('CTS 녹음'), findsOneWidget);
    await tester.tap(find.text('새벽 말씀'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('예약 취소'));
    await tester.pumpAndSettle();
    expect(find.text('새벽 말씀'),findsNothing);
    expect(find.textContaining('CTS 녹음'),findsOneWidget);
  });
}
