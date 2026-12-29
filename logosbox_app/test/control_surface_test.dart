import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:logosbox_app/services/audio_preferences_209.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:logosbox_app/widgets/control_surface.dart';

void main() {
  tearDown(() => AudioPreferences209.instance.oledWorship = false);

  Future<void> showSurface(
    WidgetTester tester, {
    bool highContrast = false,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: LogosTheme.build(Brightness.light),
        home: MediaQuery(
          data: MediaQueryData(highContrast: highContrast),
          child: const ControlSurface(child: Text('조작')),
        ),
      ),
    );
  }

  testWidgets('일반 모드에는 흐림을 적용한다', (tester) async {
    await showSurface(tester);
    expect(find.byKey(const ValueKey('control-surface-blur')), findsOneWidget);
    expect(find.text('조작'), findsOneWidget);
  });

  testWidgets('고대비와 OLED 모드에는 불투명 배경을 사용한다', (tester) async {
    await showSurface(tester, highContrast: true);
    expect(
      find.byKey(const ValueKey('control-surface-opaque')),
      findsOneWidget,
    );
    expect(find.byType(BackdropFilter), findsNothing);

    AudioPreferences209.instance.oledWorship = true;
    await showSurface(tester);
    expect(
      find.byKey(const ValueKey('control-surface-opaque')),
      findsOneWidget,
    );
    expect(find.byType(BackdropFilter), findsNothing);
  });
}
