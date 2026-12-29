import 'package:material_ui/material_ui.dart';

import '../services/universal_preferences.dart';

/// 5.26.206: shared iOS-style motion helpers.
abstract final class LogosMotion {
  static const Duration sheetDuration = Duration(milliseconds: 340);
  static const Duration tabFadeDuration = Duration(milliseconds: 160);
  static const Duration pressDuration = Duration(milliseconds: 100);
  static const Curve curve = Curves.easeOutCubic;

  static bool reduceMotion(BuildContext context) =>
      UniversalPreferences.reduceMotion.value ||
      (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
}

/// Bottom-to-top sheet route for the three players (설교 · 성경대학 · 저장 파일).
/// Slides up over 340ms with easeOutCubic; respects the system reduce-motion setting.
class LogosSheetRoute<T> extends PageRouteBuilder<T> {
  LogosSheetRoute({
    required WidgetBuilder builder,
    super.settings,
    super.fullscreenDialog,
  }) : super(
          transitionDuration: LogosMotion.sheetDuration,
          reverseTransitionDuration: const Duration(milliseconds: 280),
          opaque: true,
          pageBuilder: (context, animation, secondaryAnimation) => builder(context),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            if (LogosMotion.reduceMotion(context)) return child;
            final curved = CurvedAnimation(
              parent: animation,
              curve: LogosMotion.curve,
              reverseCurve: Curves.easeInCubic,
            );
            return SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 1),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            );
          },
        );
}

/// iOS-style press feedback: scales to 0.97 over 100ms while pressed.
class LogosPressScale extends StatefulWidget {
  const LogosPressScale({
    super.key,
    required this.child,
    this.onTap,
    this.pressedScale = 0.97,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double pressedScale;

  @override
  State<LogosPressScale> createState() => _LogosPressScaleState();
}

class _LogosPressScaleState extends State<LogosPressScale> {
  bool _pressed = false;

  void _set(bool value) {
    if (_pressed != value && mounted) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final reduce = LogosMotion.reduceMotion(context);
    return GestureDetector(
      behavior: HitTestBehavior.deferToChild,
      onTapDown: widget.onTap == null ? null : (_) => _set(true),
      onTapUp: widget.onTap == null ? null : (_) => _set(false),
      onTapCancel: widget.onTap == null ? null : () => _set(false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _pressed && !reduce ? widget.pressedScale : 1,
        duration: reduce ? Duration.zero : LogosMotion.pressDuration,
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}
