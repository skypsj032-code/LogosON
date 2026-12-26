import 'package:material_ui/material_ui.dart';

/// 5.26.206: five-step type scale shared by every screen.
/// 20 title · 17 section · 15 body/card title · 13 sub/button · 12 caption (floor).
abstract final class LogosTypography {
  static const double title = 20;
  static const double section = 17;
  static const double body = 15;
  static const double sub = 13;
  static const double caption = 12;

  /// Smallest allowed text size.
  static const double minSize = caption;

  static const List<double> scale = [title, section, body, sub, caption];

  /// Snap an arbitrary size onto the nearest step, never below [minSize].
  static double snap(double size) {
    if (size <= caption) return caption;
    var best = scale.first;
    for (final step in scale) {
      if ((step - size).abs() < (best - size).abs()) best = step;
    }
    return best;
  }

  static const TextStyle titleStyle = TextStyle(
    fontFamily: 'Pretendard', fontSize: title, fontWeight: FontWeight.w700,
    height: 1.25, letterSpacing: -0.3,
  );
  static const TextStyle sectionStyle = TextStyle(
    fontFamily: 'Pretendard', fontSize: section, fontWeight: FontWeight.w700,
    height: 1.3, letterSpacing: -0.2,
  );
  static const TextStyle bodyStyle = TextStyle(
    fontFamily: 'Pretendard', fontSize: body, fontWeight: FontWeight.w400, height: 1.4,
  );
  static const TextStyle cardTitleStyle = TextStyle(
    fontFamily: 'Pretendard', fontSize: body, fontWeight: FontWeight.w600, height: 1.4,
  );
  static const TextStyle subStyle = TextStyle(
    fontFamily: 'Pretendard', fontSize: sub, fontWeight: FontWeight.w500, height: 1.35,
  );
  static const TextStyle captionStyle = TextStyle(
    fontFamily: 'Pretendard', fontSize: caption, fontWeight: FontWeight.w500, height: 1.3,
  );
}
