import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import '../services/audio_preferences_209.dart';
import '../theme/logos_tokens.dart';

/// A bounded translucent surface for persistent controls.
class ControlSurface extends StatelessWidget {
  const ControlSurface({super.key, required this.child, this.radius = 0});

  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final surface = context.logos.surface;
    final opaque =
        AudioPreferences209.instance.oledWorship ||
        MediaQuery.highContrastOf(context);
    final borderRadius = BorderRadius.circular(radius);
    if (opaque) {
      return DecoratedBox(
        key: const ValueKey('control-surface-opaque'),
        decoration: BoxDecoration(color: surface, borderRadius: borderRadius),
        child: child,
      );
    }
    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        key: const ValueKey('control-surface-blur'),
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: DecoratedBox(
          decoration: BoxDecoration(color: surface.withValues(alpha: 0.94)),
          child: child,
        ),
      ),
    );
  }
}
