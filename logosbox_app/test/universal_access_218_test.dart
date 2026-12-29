import 'package:flutter_test/flutter_test.dart';
import 'package:logosbox_app/services/easy_mode.dart';
import 'package:logosbox_app/services/universal_preferences.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:logosbox_app/theme/logos_tokens.dart';
import 'package:logosbox_app/widgets/logos_motion.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await UniversalPreferences.setDataSaver(false);
    await UniversalPreferences.setHighContrast(false);
    await UniversalPreferences.setReduceMotion(false);
    await UniversalPreferences.setLanguageCode('ko');
  });

  test('EasyModeSettings.scaleFor lifts text by 1.25x and caps easy mode at 1.5x', () {
    expect(EasyModeSettings.scaleFor(1.0, false), 1.0);
    expect(EasyModeSettings.scaleFor(1.35, false), 1.35);
    expect(EasyModeSettings.scaleFor(1.0, true), closeTo(1.25, 0.001));
    expect(EasyModeSettings.scaleFor(1.35, true), 1.5);
  });

  test('UniversalPreferences persists data saver, high contrast, reduce motion, and language', () async {
    await UniversalPreferences.setDataSaver(true);
    await UniversalPreferences.setHighContrast(true);
    await UniversalPreferences.setReduceMotion(true);
    await UniversalPreferences.setLanguageCode('en');

    // Reset in-memory notifiers and reload from SharedPreferences.
    UniversalPreferences.dataSaver.value = false;
    UniversalPreferences.highContrast.value = false;
    UniversalPreferences.reduceMotion.value = false;
    UniversalPreferences.languageCode.value = 'ko';

    await UniversalPreferences.load();
    expect(UniversalPreferences.dataSaver.value, isTrue);
    expect(UniversalPreferences.highContrast.value, isTrue);
    expect(UniversalPreferences.reduceMotion.value, isTrue);
    expect(UniversalPreferences.languageCode.value, 'en');
    expect(UniversalPreferences.isEnglish, isTrue);
  });

  test('LogosTheme high contrast uses pure black/white foreground and background', () {
    final lightHc = LogosTheme.build(Brightness.light, highContrast: true)
        .extension<LogosColors>()!;
    expect(lightHc.canvas, const Color(0xFFFFFFFF));
    expect(lightHc.ink, const Color(0xFF000000));

    final darkHc = LogosTheme.build(Brightness.dark, highContrast: true)
        .extension<LogosColors>()!;
    expect(darkHc.canvas, const Color(0xFF000000));
    expect(darkHc.ink, const Color(0xFFFFFFFF));
  });

  testWidgets('LogosMotion.reduceMotion honors in-app preference even when system animations are on',
      (tester) async {
    late bool reduced;
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: false),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Builder(
            builder: (context) {
              reduced = LogosMotion.reduceMotion(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    expect(reduced, isFalse);

    await UniversalPreferences.setReduceMotion(true);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: false),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Builder(
            builder: (context) {
              reduced = LogosMotion.reduceMotion(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    expect(reduced, isTrue);
  });
}
