import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logosbox_app/theme/logos_tokens.dart';

int _parseHexColor(String hex) {
  final clean = hex.trim().replaceFirst('#', '');
  if (clean.length == 6) {
    return int.parse('FF$clean', radix: 16);
  }
  if (clean.length == 8) {
    return int.parse(clean, radix: 16);
  }
  throw FormatException('Unsupported hex color: $hex');
}

double _channel(double c) {
  return c <= 0.03928 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
}

double _luminance(Color color) {
  final r = _channel(color.r);
  final g = _channel(color.g);
  final b = _channel(color.b);
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

double _contrastRatio(Color a, Color b) {
  final l1 = _luminance(a);
  final l2 = _luminance(b);
  final bright = math.max(l1, l2);
  final dark = math.min(l1, l2);
  return (bright + 0.05) / (dark + 0.05);
}

void main() {
  test('LogosColors and LogosGeometry match church-tv-mod/design/tokens.json', () {
    final candidates = [
      File('../church-tv-mod/design/tokens.json'),
      File('church-tv-mod/design/tokens.json'),
    ];
    final tokensFile = candidates.firstWhere(
      (f) => f.existsSync(),
      orElse: () => throw StateError('tokens.json not found from ${Directory.current.path}'),
    );

    final json = jsonDecode(tokensFile.readAsStringSync()) as Map<String, dynamic>;
    final geo = json['geometry'] as Map<String, dynamic>;

    expect(LogosGeometry.cardRadius, (geo['cardRadiusDp'] as num).toDouble());
    expect(LogosGeometry.buttonRadius, (geo['buttonRadiusDp'] as num).toDouble());
    expect(LogosGeometry.inputRadius, (geo['inputRadiusDp'] as num).toDouble());
    expect(LogosGeometry.subCardRadius, (geo['subCardRadiusDp'] as num).toDouble());
    expect(LogosGeometry.iconTileRadius, (geo['iconTileRadiusDp'] as num).toDouble());
    expect(LogosGeometry.pillRadius, (geo['pillRadiusDp'] as num).toDouble());
    expect(LogosGeometry.cardStroke, (geo['cardStrokeDp'] as num).toDouble());
    expect(LogosGeometry.cardElevation, (geo['cardElevationDp'] as num).toDouble());
    expect(
      LogosGeometry.pagePaddingHorizontal,
      (geo['pagePaddingHorizontalDp'] as num).toDouble(),
    );

    final brandHex = _parseHexColor(json['brand'] as String);
    expect(LogosColors.light.brand.toARGB32(), brandHex);
    expect(LogosColors.dark.brand.toARGB32(), brandHex);

    void verifyMode(LogosColors palette, Map<String, dynamic> raw) {
      expect(palette.canvas.toARGB32(), _parseHexColor(raw['canvas'] as String));
      expect(palette.surface.toARGB32(), _parseHexColor(raw['surface'] as String));
      expect(palette.surfaceMuted.toARGB32(), _parseHexColor(raw['surfaceMuted'] as String));
      expect(palette.cardBorder.toARGB32(), _parseHexColor(raw['cardBorder'] as String));
      expect(palette.separator.toARGB32(), _parseHexColor(raw['separator'] as String));
      expect(palette.ink.toARGB32(), _parseHexColor(raw['ink'] as String));
      expect(palette.secondary.toARGB32(), _parseHexColor(raw['secondary'] as String));
      expect(palette.tertiary.toARGB32(), _parseHexColor(raw['tertiary'] as String));
      expect(palette.guideOnCanvas.toARGB32(), _parseHexColor(raw['guideOnCanvas'] as String));
      expect(palette.accent.toARGB32(), _parseHexColor(raw['accent'] as String));
      expect(palette.primaryFill.toARGB32(), _parseHexColor(raw['primaryFill'] as String));
      expect(palette.softRed.toARGB32(), _parseHexColor(raw['softRed'] as String));
      expect(palette.liveDot.toARGB32(), _parseHexColor(raw['liveDot'] as String));
      expect(palette.green.toARGB32(), _parseHexColor(raw['green'] as String));
      expect(palette.control.toARGB32(), _parseHexColor(raw['control'] as String));
      expect(palette.controlBorder.toARGB32(), _parseHexColor(raw['controlBorder'] as String));
      expect(palette.iconTileBg.toARGB32(), _parseHexColor(raw['iconTileBg'] as String));
      expect(palette.iconTileInk.toARGB32(), _parseHexColor(raw['iconTileInk'] as String));
      expect(palette.switchOffTrack.toARGB32(), _parseHexColor(raw['switchOffTrack'] as String));
    }

    verifyMode(LogosColors.light, json['light'] as Map<String, dynamic>);
    verifyMode(LogosColors.dark, json['dark'] as Map<String, dynamic>);
  });

  test('Plan A light and dark palettes satisfy WCAG contrast thresholds', () {
    for (final palette in [LogosColors.light, LogosColors.dark]) {
      expect(_contrastRatio(palette.ink, palette.surface), greaterThanOrEqualTo(7.0));
      expect(_contrastRatio(palette.secondary, palette.surface), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(palette.accent, palette.surface), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(palette.guideOnCanvas, palette.canvas), greaterThanOrEqualTo(4.5));
    }
  });
}
