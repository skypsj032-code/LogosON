import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/widgets/live_capture_control.dart';

void main() {
  for (final source in [LiveAudioSource.church, LiveAudioSource.cts]) {
    for (final first in ['audio', 'video']) {
      testWidgets('Independent live controls for $source, stop $first first', (tester) async {
        const channel = MethodChannel('com.church.logosbox/native_engine');
        final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final running = <String>{};
        final queried = <String>{};
        messenger.setMockMethodCallHandler(channel, (call) async {
          expect(call.arguments['source'], source.name);
          final kind = call.arguments['kind'] as String;
          if (call.method == 'liveCaptureStatus') {
            queried.add(kind);
            return {'state': running.contains(kind) ? kind : 'idle', 'elapsed': 12};
          }
          expect(call.method, 'liveCaptureCommand');
          if (call.arguments['command'] == 'start') {
            running.add(kind);
            return 'starting';
          }
          expect(call.arguments['command'], 'stop');
          running.remove(kind);
          return 'saving';
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        await tester.pumpWidget(MaterialApp(home: Scaffold(
          body: SizedBox(width: 330, child: LiveCaptureControl(source: source)),
        )));
        await tester.pump();
        expect(queried, {'audio', 'video'});
        final second = first == 'audio' ? 'video' : 'audio';
        String label(String kind) => kind == 'audio' ? '녹음' : '녹화';
        for (final kind in [first, second]) {
          await tester.tap(find.text('라이브 ${label(kind)}'));
          await tester.pump();
        }
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
        expect(running, {'audio', 'video'});
        await tester.tap(find.text('${label(first)} 중지·저장'));
        await tester.pump();
        expect(running, {second});
        expect(find.text('${label(second)} 중지·저장'), findsOneWidget);
        await tester.tap(find.text('${label(second)} 중지·저장'));
        await tester.pump();
        expect(running, isEmpty);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
}
