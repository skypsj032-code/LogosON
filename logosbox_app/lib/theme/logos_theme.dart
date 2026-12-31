// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:material_ui/material_ui.dart';

import 'logos_tokens.dart';

abstract final class LogosTheme {
  static ThemeData build(Brightness brightness, {bool oled = false, bool highContrast = false}) {
    final isDark = brightness == Brightness.dark;
    final base = isDark ? LogosColors.dark : LogosColors.light;
    // 5.26.209: 검정 OLED 예배 모드 paints backgrounds pure black.
    var colors = oled && isDark
        ? base.copyWith(
            canvas: const Color(0xFF000000),
            surface: const Color(0xFF000000),
            surfaceMuted: const Color(0xFF0A0A0A),
            cardBorder: const Color(0xFF666666),
            separator: const Color(0xFF5A5A5A),
          )
        : base;
    if (highContrast) {
      colors = isDark
          ? colors.copyWith(
              canvas: const Color(0xFF000000),
              surface: const Color(0xFF000000),
              surfaceMuted: const Color(0xFF141414),
              ink: const Color(0xFFFFFFFF),
              secondary: const Color(0xFFE6E6E6),
              tertiary: const Color(0xFFCCCCCC),
              cardBorder: const Color(0xFFB3B3B3),
              separator: const Color(0xFF8C8C8C),
            )
          : colors.copyWith(
              canvas: const Color(0xFFFFFFFF),
              surface: const Color(0xFFFFFFFF),
              surfaceMuted: const Color(0xFFF0F0F0),
              ink: const Color(0xFF000000),
              secondary: const Color(0xFF222222),
              tertiary: const Color(0xFF333333),
              cardBorder: const Color(0xFF555555),
              separator: const Color(0xFF666666),
            );
    }

    final scheme = ColorScheme(
      brightness: brightness,
      primary: colors.primaryFill,
      onPrimary: Colors.white,
      primaryContainer: colors.softRed,
      onPrimaryContainer: colors.accent,
      secondary: colors.iconTileInk,
      onSecondary: Colors.white,
      secondaryContainer: colors.iconTileBg,
      onSecondaryContainer: colors.iconTileInk,
      surface: colors.surface,
      onSurface: colors.ink,
      surfaceContainerHighest: colors.surfaceMuted,
      onSurfaceVariant: colors.secondary,
      outline: colors.cardBorder,
      outlineVariant: colors.separator,
      error: colors.liveDot,
      onError: Colors.white,
    );

    final baseText = ThemeData(
      brightness: brightness,
      fontFamily: 'Pretendard',
    ).textTheme.apply(
          fontFamily: 'Pretendard',
          bodyColor: colors.ink,
          displayColor: colors.ink,
        );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      fontFamily: 'Pretendard',
      scaffoldBackgroundColor: colors.canvas,
      canvasColor: colors.canvas,
      textTheme: baseText,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        },
      ),
      extensions: [colors],
      dividerTheme: DividerThemeData(
        color: colors.separator,
        thickness: 1,
        space: 1,
      ),
      cardTheme: CardThemeData(
        color: colors.surface,
        elevation: isDark ? 0 : LogosGeometry.cardElevation,
        shadowColor: Colors.black.withValues(alpha: 0.08),
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(LogosGeometry.cardRadius),
          side: BorderSide(color: colors.cardBorder, width: LogosGeometry.cardStroke),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: colors.primaryFill,
          foregroundColor: Colors.white,
          elevation: 0,
          shadowColor: Colors.transparent,
          minimumSize: const Size(0, LogosButton.height),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(LogosButton.radius),
          ),
          textStyle: const TextStyle(
            fontFamily: 'Pretendard',
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        // 5.26.220: Secondary (Tonal) button — tonal fill, 1dp border, 14dp radius.
        style: OutlinedButton.styleFrom(
          backgroundColor: colors.buttonFill,
              disabledBackgroundColor: colors.buttonFill,
          foregroundColor: colors.ink,
              disabledForegroundColor: colors.ink.withValues(alpha: 0.38),
          elevation: 0,
          shadowColor: Colors.transparent,
          minimumSize: const Size(0, LogosButton.height),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(LogosButton.radius),
          ),
          textStyle: const TextStyle(
            fontFamily: 'Pretendard',
            fontSize: 15,
            fontWeight: FontWeight.w600,
              ),
            ).copyWith(
              side: WidgetStateProperty.resolveWith<BorderSide?>((states) {
                if (states.contains(WidgetState.disabled)) {
                  return colors.buttonSide(disabled: true);
                }
                return colors.buttonSide(
                  selected: states.contains(WidgetState.selected),
                );
              }),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: colors.secondary,
          elevation: 0,
          shadowColor: Colors.transparent,
          minimumSize: const Size(LogosButton.compactHeight, LogosButton.compactHeight),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(LogosButton.radius),
          ),
          textStyle: const TextStyle(
            fontFamily: 'Pretendard',
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith<Color?>(
            (states) => states.contains(WidgetState.selected)
                ? colors.softRed
                : colors.buttonFill,
          ),
          foregroundColor: WidgetStateProperty.resolveWith<Color?>((states) {
            final color = states.contains(WidgetState.selected)
                ? colors.accent
                : colors.ink;
            return states.contains(WidgetState.disabled)
                ? color.withValues(alpha: 0.38)
                : color;
          }),
          side: WidgetStateProperty.resolveWith<BorderSide?>(
            (states) => colors.buttonSide(
              selected: states.contains(WidgetState.selected),
              disabled: states.contains(WidgetState.disabled),
            ),
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: colors.buttonFill,
        selectedColor: colors.softRed,
        disabledColor: colors.buttonFill,
        side: WidgetStateBorderSide.resolveWith(
          (states) => colors.buttonSide(
            disabled: states.contains(WidgetState.disabled),
            selected:
                states.contains(WidgetState.selected) &&
                !states.contains(WidgetState.disabled),
          ),
        ),
        elevation: 0,
        pressElevation: 0,
        shape: const StadiumBorder(),
        labelStyle: TextStyle(
          fontFamily: 'Pretendard',
          fontSize: 13,
          fontWeight: FontWeight.w500,
          color: colors.ink,
        ),
        secondaryLabelStyle: TextStyle(
          fontFamily: 'Pretendard',
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: colors.accent,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.surface,
        hintStyle: TextStyle(color: colors.tertiary, fontSize: 14),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(LogosGeometry.inputRadius),
          borderSide: BorderSide(color: colors.cardBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(LogosGeometry.inputRadius),
          borderSide: BorderSide(color: colors.cardBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(LogosGeometry.inputRadius),
          borderSide: BorderSide(color: colors.accent, width: 1.5),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(LogosGeometry.cardRadius),
          side: BorderSide(color: colors.cardBorder),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        height: 68,
        indicatorColor: colors.softRed,
        // 5.26.199: no tap ripple/highlight circle on the bottom tabs.
        overlayColor: const WidgetStatePropertyAll<Color>(Colors.transparent),
        indicatorShape: const StadiumBorder(),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? colors.accent : colors.tertiary,
            size: 22,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontFamily: 'Pretendard',
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? colors.accent : colors.secondary,
          );
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: colors.surface,
        indicatorColor: colors.softRed,
        selectedIconTheme: IconThemeData(color: colors.accent, size: 22),
        unselectedIconTheme: IconThemeData(color: colors.tertiary, size: 22),
        selectedLabelTextStyle: TextStyle(
          fontFamily: 'Pretendard',
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: colors.accent,
        ),
        unselectedLabelTextStyle: TextStyle(
          fontFamily: 'Pretendard',
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
          color: colors.secondary,
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? Colors.white : colors.surface,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? colors.green
              : colors.switchOffTrack,
        ),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: colors.overlay,
        contentTextStyle: const TextStyle(
          fontFamily: 'Pretendard',
          color: Colors.white,
          fontSize: 13.5,
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(LogosGeometry.subCardRadius),
        ),
      ),
    );
  }
}
