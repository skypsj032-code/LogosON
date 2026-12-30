import 'package:material_ui/material_ui.dart';

abstract final class LogosButton {
  static const double radius = 14;
  static const double height = 48;
  static const double compactHeight = 44;
  static const double iconSize = 18;
  static const double gap = 6;
}

abstract final class LogosGeometry {
  static const double cardRadius = 22;
  static const double buttonRadius = 16;
  static const double inputRadius = 14;
  static const double subCardRadius = 14;
  static const double iconTileRadius = 11;
  static const double pillRadius = 999;
  static const double cardStroke = 1;
  static const double cardElevation = 1.5;
  static const double pagePaddingHorizontal = 16;
}

@immutable
class LogosColors extends ThemeExtension<LogosColors> {
  const LogosColors({
    required this.brand,
    required this.overlay,
    required this.posterFallbackStart,
    required this.posterFallbackEnd,
    required this.canvas,
    required this.surface,
    required this.surfaceMuted,
    required this.cardBorder,
    required this.separator,
    required this.ink,
    required this.secondary,
    required this.tertiary,
    required this.guideOnCanvas,
    required this.accent,
    required this.primaryFill,
    required this.softRed,
    required this.liveDot,
    required this.green,
    required this.control,
    required this.controlBorder,
    required this.iconTileBg,
    required this.iconTileInk,
    required this.switchOffTrack,
  });

  final Color brand;
  final Color overlay;
  final Color posterFallbackStart;
  final Color posterFallbackEnd;
  final Color canvas;
  final Color surface;
  final Color surfaceMuted;
  final Color cardBorder;
  final Color separator;
  final Color ink;
  final Color secondary;
  final Color tertiary;
  final Color guideOnCanvas;
  final Color accent;
  final Color primaryFill;
  final Color softRed;
  final Color liveDot;
  final Color green;
  final Color control;
  final Color controlBorder;
  final Color iconTileBg;
  final Color iconTileInk;
  final Color switchOffTrack;

  static const light = LogosColors(
    brand: Color(0xFFB51E3B),
    overlay: Color(0xFF1C1917),
    posterFallbackStart: Color(0xFF8C2338),
    posterFallbackEnd: Color(0xFFC8A98E),
    canvas: Color(0xFFF7F5F2),
    surface: Color(0xFFFFFFFF),
    surfaceMuted: Color(0xFFF1EDE8),
    cardBorder: Color(0xFFEAE5DF),
    separator: Color(0xFFECE7E1),
    ink: Color(0xFF1C1917),
    secondary: Color(0xFF57504A),
    tertiary: Color(0xFF70675F),
    guideOnCanvas: Color(0xFF49433D),
    accent: Color(0xFFA61B34),
    primaryFill: Color(0xFFA61B34),
    softRed: Color(0xFFFCEBEF),
    liveDot: Color(0xFFD92643),
    green: Color(0xFF1E7A46),
    control: Color(0xFFD9D0C3),
    controlBorder: Color(0xFF948B82),
    iconTileBg: Color(0xFFF8E8EC),
    iconTileInk: Color(0xFF9E1B32),
    switchOffTrack: Color(0xFFB8AEA0),
  );

  static const dark = LogosColors(
    brand: Color(0xFFB51E3B),
    overlay: Color(0xFF1C1917),
    posterFallbackStart: Color(0xFF8C2338),
    posterFallbackEnd: Color(0xFFC8A98E),
    canvas: Color(0xFF0F0E0D),
    surface: Color(0xFF1C1A18),
    surfaceMuted: Color(0xFF2A2724),
    cardBorder: Color(0xFF302C29),
    separator: Color(0xFF3B3630),
    ink: Color(0xFFF6F3EE),
    secondary: Color(0xFFCFC8BF),
    tertiary: Color(0xFFB2AAA0),
    guideOnCanvas: Color(0xFFD6CFC6),
    accent: Color(0xFFF26B83),
    primaryFill: Color(0xFFC82846),
    softRed: Color(0xFF381B22),
    liveDot: Color(0xFFFF5A75),
    green: Color(0xFF34C769),
    control: Color(0xFF35302B),
    controlBorder: Color(0xFF837A70),
    iconTileBg: Color(0xFF341D23),
    iconTileInk: Color(0xFFF48A9D),
    switchOffTrack: Color(0xFF524C45),
  );

  /// 5.26.220: shared secondary button and chip colors.
  bool get _isHighContrastPalette =>
      cardBorder == const Color(0xFFB3B3B3) ||
      cardBorder == const Color(0xFF555555);

  Color get buttonFill {
    if (_isHighContrastPalette) return surfaceMuted;
    if (canvas.toARGB32() == 0xFF000000) return const Color(0xFF262626);
    return canvas.computeLuminance() < 0.5 ? control : surfaceMuted;
  }

  Color get buttonBorder {
    if (_isHighContrastPalette) return cardBorder;
    if (canvas.toARGB32() == 0xFF000000) return const Color(0xFF5C5C5C);
    return controlBorder;
  }

  BorderSide buttonSide({bool selected = false, bool disabled = false}) {
    final color = selected ? accent : buttonBorder;
    return BorderSide(
      color: disabled ? color.withValues(alpha: 0.38) : color,
      width: 1,
    );
  }

  Color get softAccentBorder => accent.withValues(alpha: 0.24);

  @override
  LogosColors copyWith({
    Color? brand,
    Color? overlay,
    Color? posterFallbackStart,
    Color? posterFallbackEnd,
    Color? canvas,
    Color? surface,
    Color? surfaceMuted,
    Color? cardBorder,
    Color? separator,
    Color? ink,
    Color? secondary,
    Color? tertiary,
    Color? guideOnCanvas,
    Color? accent,
    Color? primaryFill,
    Color? softRed,
    Color? liveDot,
    Color? green,
    Color? control,
    Color? controlBorder,
    Color? iconTileBg,
    Color? iconTileInk,
    Color? switchOffTrack,
  }) {
    return LogosColors(
      brand: brand ?? this.brand,
      overlay: overlay ?? this.overlay,
      posterFallbackStart: posterFallbackStart ?? this.posterFallbackStart,
      posterFallbackEnd: posterFallbackEnd ?? this.posterFallbackEnd,
      canvas: canvas ?? this.canvas,
      surface: surface ?? this.surface,
      surfaceMuted: surfaceMuted ?? this.surfaceMuted,
      cardBorder: cardBorder ?? this.cardBorder,
      separator: separator ?? this.separator,
      ink: ink ?? this.ink,
      secondary: secondary ?? this.secondary,
      tertiary: tertiary ?? this.tertiary,
      guideOnCanvas: guideOnCanvas ?? this.guideOnCanvas,
      accent: accent ?? this.accent,
      primaryFill: primaryFill ?? this.primaryFill,
      softRed: softRed ?? this.softRed,
      liveDot: liveDot ?? this.liveDot,
      green: green ?? this.green,
      control: control ?? this.control,
      controlBorder: controlBorder ?? this.controlBorder,
      iconTileBg: iconTileBg ?? this.iconTileBg,
      iconTileInk: iconTileInk ?? this.iconTileInk,
      switchOffTrack: switchOffTrack ?? this.switchOffTrack,
    );
  }

  @override
  LogosColors lerp(ThemeExtension<LogosColors>? other, double t) {
    if (other is! LogosColors) return this;
    return LogosColors(
      brand: Color.lerp(brand, other.brand, t) ?? brand,
      overlay: Color.lerp(overlay, other.overlay, t) ?? overlay,
      posterFallbackStart:
          Color.lerp(posterFallbackStart, other.posterFallbackStart, t) ??
              posterFallbackStart,
      posterFallbackEnd:
          Color.lerp(posterFallbackEnd, other.posterFallbackEnd, t) ??
              posterFallbackEnd,
      canvas: Color.lerp(canvas, other.canvas, t) ?? canvas,
      surface: Color.lerp(surface, other.surface, t) ?? surface,
      surfaceMuted:
          Color.lerp(surfaceMuted, other.surfaceMuted, t) ?? surfaceMuted,
      cardBorder: Color.lerp(cardBorder, other.cardBorder, t) ?? cardBorder,
      separator: Color.lerp(separator, other.separator, t) ?? separator,
      ink: Color.lerp(ink, other.ink, t) ?? ink,
      secondary: Color.lerp(secondary, other.secondary, t) ?? secondary,
      tertiary: Color.lerp(tertiary, other.tertiary, t) ?? tertiary,
      guideOnCanvas:
          Color.lerp(guideOnCanvas, other.guideOnCanvas, t) ?? guideOnCanvas,
      accent: Color.lerp(accent, other.accent, t) ?? accent,
      primaryFill: Color.lerp(primaryFill, other.primaryFill, t) ?? primaryFill,
      softRed: Color.lerp(softRed, other.softRed, t) ?? softRed,
      liveDot: Color.lerp(liveDot, other.liveDot, t) ?? liveDot,
      green: Color.lerp(green, other.green, t) ?? green,
      control: Color.lerp(control, other.control, t) ?? control,
      controlBorder:
          Color.lerp(controlBorder, other.controlBorder, t) ?? controlBorder,
      iconTileBg: Color.lerp(iconTileBg, other.iconTileBg, t) ?? iconTileBg,
      iconTileInk: Color.lerp(iconTileInk, other.iconTileInk, t) ?? iconTileInk,
      switchOffTrack: Color.lerp(switchOffTrack, other.switchOffTrack, t) ??
          switchOffTrack,
    );
  }
}

extension LogosColorsContext on BuildContext {
  LogosColors get logos =>
      Theme.of(this).extension<LogosColors>() ?? LogosColors.light;
}
