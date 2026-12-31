import 'dart:math' as math;
import 'package:flutter/rendering.dart';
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

// ---------------------------------------------------------------------------
// 5.26.218: shared motion pieces for the 19 UX animation principles.
// Every effect is finite, never delays the real action, and shows only the
// final state when reduce-motion is on.
// ---------------------------------------------------------------------------

/// Rolling numbers: only the digits that changed roll (250ms).
/// At rest the whole string is a single [Text], so text finders and screen
/// readers see the full string.
class RollingNumberText extends StatefulWidget {
  const RollingNumberText(
    this.text, {
    super.key,
    this.style,
    this.textAlign,
  });

  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;

  @override
  State<RollingNumberText> createState() => _RollingNumberTextState();
}

class _RollingNumberTextState extends State<RollingNumberText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 250),
  );
  String? _previous;

  @override
  void didUpdateWidget(covariant RollingNumberText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      _previous = oldWidget.text;
      if (!LogosMotion.reduceMotion(context)) {
        _c.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  static bool _digit(String s) =>
      s.length == 1 && s.codeUnitAt(0) >= 0x30 && s.codeUnitAt(0) <= 0x39;

  @override
  Widget build(BuildContext context) {
    final style = widget.style ?? DefaultTextStyle.of(context).style;
    return Semantics(
      label: widget.text,
      excludeSemantics: true,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final prev = _previous;
          if (!_c.isAnimating || prev == null || prev.length != widget.text.length) {
            return Text(widget.text, style: style, textAlign: widget.textAlign);
          }
          final t = Curves.easeOutCubic.transform(_c.value);
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < widget.text.length; i++)
                if (_digit(widget.text[i]) &&
                    _digit(prev[i]) &&
                    prev[i] != widget.text[i])
                  ClipRect(
                    child: Stack(
                      children: [
                        Transform.translate(
                          offset: Offset(0, -20 * t),
                          child: Opacity(
                            opacity: 1 - t,
                            child: Text(prev[i], style: style),
                          ),
                        ),
                        Transform.translate(
                          offset: Offset(0, 20 * (1 - t)),
                          child: Text(widget.text[i], style: style),
                        ),
                      ],
                    ),
                  )
                else
                  Text(widget.text[i], style: style),
            ],
          );
        },
      ),
    );
  }
}

/// Staggering: the first items of a list rise 8dp and fade in, 30ms apart.
/// Plays once per [group] per app session, so scrolling back or returning to
/// the tab does not replay it.
class StaggerIn extends StatefulWidget {
  const StaggerIn({
    super.key,
    required this.group,
    required this.index,
    required this.child,
    this.repeatOnMount = false,
  });

  final String group;
  final int index;
  final Widget child;

  /// Menus animate each time they are opened.
  final bool repeatOnMount;

  static final Set<String> _played = <String>{};
  static final Set<String> _pending = <String>{};

  @visibleForTesting
  static void resetForTest() => _played.clear();

  @override
  State<StaggerIn> createState() => _StaggerInState();
}

class _StaggerInState extends State<StaggerIn>
    with SingleTickerProviderStateMixin {
  AnimationController? _c;

  @override
  void initState() {
    super.initState();
    final group = widget.group;
    final first = widget.repeatOnMount || !StaggerIn._played.contains(group);
    if (!widget.repeatOnMount && first && StaggerIn._pending.add(group)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        StaggerIn._played.add(group);
        StaggerIn._pending.remove(group);
      });
    }
    if (first && widget.index < 6) {
      _c = AnimationController(
        vsync: this,
        duration: Duration(milliseconds: 200 + 30 * widget.index),
      )..forward();
    }
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (c == null || LogosMotion.reduceMotion(context)) return widget.child;
    return AnimatedBuilder(
      animation: c,
      child: widget.child,
      builder: (context, child) {
        final total = 200 + 30 * widget.index;
        final start = 30 * widget.index / total;
        final raw = ((c.value - start) / (1 - start)).clamp(0.0, 1.0);
        final t = Curves.easeOutCubic.transform(raw);
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, 8 * (1 - t)),
            child: child,
          ),
        );
      },
    );
  }
}

/// Squash and stretch on press, via a Listener so child taps are never stolen.
class PressSquash extends StatefulWidget {
  const PressSquash({super.key, required this.child, this.enabled = true});
  final Widget child;
  final bool enabled;

  @override
  State<PressSquash> createState() => _PressSquashState();
}

class _PressSquashState extends State<PressSquash> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v && mounted) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    final reduce = LogosMotion.reduceMotion(context);
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerMove: (e) {
        final box = context.findRenderObject();
        if (box is RenderBox && box.hasSize &&
            !(Offset.zero & box.size).contains(e.localPosition)) {
          _set(false);
        }
      },
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _down && !reduce ? 0.97 : 1,
        duration: reduce ? Duration.zero : const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// Exaggeration: one 1.0 → 1.2 → 1.0 pulse when [trigger] changes.
class PulseOnChange extends StatefulWidget {
  const PulseOnChange({super.key, required this.trigger, required this.child});
  final Object? trigger;
  final Widget child;

  @override
  State<PulseOnChange> createState() => _PulseOnChangeState();
}

class _PulseOnChangeState extends State<PulseOnChange>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
  );

  @override
  void didUpdateWidget(covariant PulseOnChange oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trigger != widget.trigger &&
        !LogosMotion.reduceMotion(context)) {
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) {
        final t = _c.value;
        final s = t == 0 ? 1.0 : 1 + 0.2 * math.sin(t * math.pi);
        return Transform.scale(scale: s, child: child);
      },
    );
  }
}

/// Peak-end: a check mark drawn in 400ms for successful completion.
class DrawnCheck extends StatefulWidget {
  const DrawnCheck({super.key, this.size = 28, this.color});
  final double size;
  final Color? color;

  @override
  State<DrawnCheck> createState() => _DrawnCheckState();
}

class _DrawnCheckState extends State<DrawnCheck>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 400),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (LogosMotion.reduceMotion(context)) {
      _c.value = 1;
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? Theme.of(context).colorScheme.primary;
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) => CustomPaint(
          size: Size.square(widget.size),
          painter: _CheckPainter(_c.value, color),
        ),
      ),
    );
  }
}

class _CheckPainter extends CustomPainter {
  _CheckPainter(this.t, this.color);
  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.12
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path()
      ..moveTo(size.width * 0.18, size.height * 0.55)
      ..lineTo(size.width * 0.42, size.height * 0.78)
      ..lineTo(size.width * 0.84, size.height * 0.26);
    for (final metric in path.computeMetrics()) {
      canvas.drawPath(metric.extractPath(0, metric.length * t), paint);
    }
  }

  @override
  bool shouldRepaint(_CheckPainter oldDelegate) =>
      oldDelegate.t != t || oldDelegate.color != color;
}

/// Morph: icon slot that becomes a spinner while busy, keeping its size.
class MorphingIcon extends StatelessWidget {
  const MorphingIcon({
    super.key,
    required this.busy,
    required this.icon,
    this.size = 20,
  });
  final bool busy;
  final Widget icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    final reduce = LogosMotion.reduceMotion(context);
    return SizedBox(
      width: size,
      height: size,
      child: AnimatedSwitcher(
        duration: reduce ? Duration.zero : const Duration(milliseconds: 180),
        child: busy
            ? Padding(
                key: const ValueKey('morph-spinner'),
                padding: const EdgeInsets.all(2),
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: IconTheme.of(context).color,
                ),
              )
            : KeyedSubtree(key: const ValueKey('morph-icon'), child: icon),
      ),
    );
  }
}

/// Labour illusion: cross-fades real progress stage text when it changes.
class StageSwitcher extends StatelessWidget {
  const StageSwitcher({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reduce = LogosMotion.reduceMotion(context);
    return AnimatedSwitcher(
      duration: reduce ? Duration.zero : const Duration(milliseconds: 200),
      child: child,
    );
  }
}

/// Scroll snap for horizontal chip rows with variable widths.
class ChipSnapPhysics extends ScrollPhysics {
  const ChipSnapPhysics({required this.offsets, super.parent});
  final List<double> Function() offsets;

  @override
  ChipSnapPhysics applyTo(ScrollPhysics? ancestor) =>
      ChipSnapPhysics(offsets: offsets, parent: buildParent(ancestor));

  double _target(ScrollMetrics position, Tolerance tolerance, double velocity) {
    final points = offsets();
    if (points.isEmpty) return position.pixels;
    var pixels = position.pixels;
    if (velocity < -tolerance.velocity) {
      pixels -= 1;
    } else if (velocity > tolerance.velocity) {
      pixels += 1;
    }
    var best = points.first;
    for (final p in points) {
      if ((p - pixels).abs() < (best - pixels).abs()) best = p;
    }
    return best.clamp(position.minScrollExtent, position.maxScrollExtent);
  }

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    if ((velocity <= 0.0 && position.pixels <= position.minScrollExtent) ||
        (velocity >= 0.0 && position.pixels >= position.maxScrollExtent)) {
      return super.createBallisticSimulation(position, velocity);
    }
    final tolerance = toleranceFor(position);
    final target = _target(position, tolerance, velocity);
    if ((target - position.pixels).abs() < tolerance.distance) return null;
    return ScrollSpringSimulation(
      spring,
      position.pixels,
      target,
      velocity,
      tolerance: tolerance,
    );
  }

  @override
  bool get allowImplicitScrolling => false;
}

/// Wraps a horizontal chip row and snaps to the nearest chip start.
class SnapChipRow extends StatefulWidget {
  const SnapChipRow({super.key, required this.builder});

  /// Builds the horizontal scrollable with the given controller and physics.
  final Widget Function(
    BuildContext context,
    ScrollController controller,
    ScrollPhysics physics,
  ) builder;

  @override
  State<SnapChipRow> createState() => _SnapChipRowState();
}

class _SnapChipRowState extends State<SnapChipRow> {
  final ScrollController _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  List<double> _offsets() {
    if (!_controller.hasClients) return const [];
    final position = _controller.position;
    final viewport = position.context.notificationContext?.findRenderObject();
    if (viewport is! RenderBox) return const [];
    final result = <double>[0];
    void visit(RenderObject node) {
      if (node is RenderBox &&
          node.hasSize &&
          node != viewport &&
          node.size.height > 0 &&
          node.size.width >= 32 &&
          node.size.width < viewport.size.width * 0.9 &&
          node.parentData is! BoxParentData == false) {
        // handled below
      }
      node.visitChildren(visit);
    }
    visit(viewport);
    // Collect chip-like boxes: direct children of the horizontal flex.
    RenderFlex? row;
    void findRow(RenderObject node) {
      if (row != null) return;
      if (node is RenderFlex && node.direction == Axis.horizontal) {
        row = node;
        return;
      }
      node.visitChildren(findRow);
    }
    findRow(viewport);
    final flex = row;
    if (flex == null) return const [];
    flex.visitChildren((child) {
      if (child is RenderBox && child.hasSize) {
        final dx = child.localToGlobal(Offset.zero, ancestor: flex).dx;
        result.add((dx + position.pixels).clamp(0.0, position.maxScrollExtent));
      }
    });
    result.add(position.maxScrollExtent);
    return result;
  }

  @override
  Widget build(BuildContext context) {
    return widget.builder(
      context,
      _controller,
      ChipSnapPhysics(offsets: _offsets),
    );
  }
}

/// Records the last pointer-down position for origin-aware transitions.
abstract final class LastTap {
  static Offset? position;
  static Rect? rect;
  static int? pointer;
  static String thumbnail = '';
  static Rect? Function()? locate;
}

/// Change blindness: flies a small icon from [from] to the 보관함 tab.
abstract final class FlyToLibrary {
  static final GlobalKey libraryTabKey = GlobalKey();

  static void fly(BuildContext context, {Offset? from, IconData icon = Icons.playlist_add_check_rounded}) {
    if (LogosMotion.reduceMotion(context)) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    final targetBox =
        libraryTabKey.currentContext?.findRenderObject() as RenderBox?;
    if (overlay == null || targetBox == null || !targetBox.hasSize) return;
    final start = from ?? LastTap.position;
    if (start == null) return;
    final end = targetBox.localToGlobal(targetBox.size.center(Offset.zero));
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _FlyIcon(
        start: start,
        end: end,
        icon: icon,
        onDone: () {
          entry.remove();
        },
      ),
    );
    overlay.insert(entry);
  }
}

class _FlyIcon extends StatefulWidget {
  const _FlyIcon({
    required this.start,
    required this.end,
    required this.icon,
    required this.onDone,
  });
  final Offset start;
  final Offset end;
  final IconData icon;
  final VoidCallback onDone;

  @override
  State<_FlyIcon> createState() => _FlyIconState();
}

class _FlyIconState extends State<_FlyIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 510),
  );

  @override
  void initState() {
    super.initState();
    _c.forward().whenComplete(widget.onDone);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
          // Anticipation: first ~60ms shrink slightly, then fly.
          final v = _c.value;
          final windup = (v / 0.12).clamp(0.0, 1.0);
          final fly = ((v - 0.12) / 0.88).clamp(0.0, 1.0);
          final t = Curves.easeInOutCubic.transform(fly);
          final pos = Offset.lerp(widget.start, widget.end, t)! +
              Offset(0, -60 * math.sin(t * math.pi));
          final scale = (1 - 0.15 * math.sin(windup * math.pi)) * (1 - 0.4 * t);
          return Positioned(
            left: pos.dx - 14,
            top: pos.dy - 14,
            child: IgnorePointer(
              child: Opacity(
                opacity: (1 - t * 0.3).clamp(0.0, 1.0),
                child: Transform.scale(
                  scale: scale,
                  child: Icon(
                    widget.icon,
                    size: 28,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
            ),
          );
      },
    );
  }
}

/// Shared element: flies the tapped card's thumbnail area to the player video
/// area while the player sheet opens. Never touches the native video surface.
abstract final class SharedThumbTransition {
  /// Where the last opened video's card was, for the return trip.
  static Rect? originRect;
  static String originThumbnail = '';
  static Rect? Function()? _locate;

  static void _insert(OverlayState overlay, Rect start, Rect end,
      String thumbnail, {bool returning = false}) {
    late final OverlayEntry entry;
    var removed = false;
    entry = OverlayEntry(
      builder: (_) => _SharedThumb(
        start: start,
        end: end,
        onDone: () {
          if (removed) return;
          removed = true;
          entry.remove();
          entry.dispose();
        },
        thumbnail: thumbnail,
        fadeIn: returning,
      ),
    );
    // Insert after the route pushed in this same turn, so the image stays
    // above the opening sheet. The native video surface itself is untouched.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (overlay.mounted) {
        overlay.insert(entry);
      } else {
        entry.dispose();
      }
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  /// 5.26.218: closing the player sends the thumbnail back to its card when
  /// that card is still on screen and the same video is playing.
  static void runReverse(BuildContext context, {required String thumbnail}) {
    final locate = _locate;
    _locate = null;
    originRect = null;
    if (LogosMotion.reduceMotion(context)) return;
    final start = locate?.call();
    if (start == null || thumbnail.isEmpty || thumbnail != originThumbnail) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    final size = MediaQuery.sizeOf(context);
    if (!start.overlaps(Offset.zero & size)) return;
    final player = Rect.fromLTWH(0, MediaQuery.paddingOf(context).top + 48,
        size.width, size.width * 9 / 16);
    _insert(overlay, player, start, thumbnail, returning: true);
  }

  static void run(BuildContext context, {Rect? from, String thumbnail = ''}) {
    originRect = null;
    _locate = null;
    final matched = LastTap.thumbnail == thumbnail ? LastTap.rect : null;
    final locate = matched != null ? LastTap.locate : null;
    final start = from ?? matched;
    LastTap.rect = null;
    LastTap.locate = null;
    LastTap.thumbnail = '';
    if (LogosMotion.reduceMotion(context)) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null || start == null || thumbnail.isEmpty) return;
    originRect = start;
    originThumbnail = thumbnail;
    _locate = locate;
    final size = MediaQuery.sizeOf(context);
    final end = Rect.fromLTWH(0, MediaQuery.paddingOf(context).top + 48,
        size.width, size.width * 9 / 16);
    _insert(overlay, start, end, thumbnail);
  }
}

class _SharedThumb extends StatefulWidget {
  const _SharedThumb({required this.start, required this.end, required this.onDone, required this.thumbnail, this.fadeIn = false});
  final bool fadeIn;
  final Rect start;
  final Rect end;
  final VoidCallback onDone;
  final String thumbnail;

  @override
  State<_SharedThumb> createState() => _SharedThumbState();
}

class _SharedThumbState extends State<_SharedThumb>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 340),
  );

  @override
  void initState() {
    super.initState();
    _c.forward().whenComplete(widget.onDone);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = Curves.easeOutCubic.transform(_c.value);
          final rect = Rect.lerp(widget.start, widget.end, t)!;
          return Positioned.fromRect(
            rect: rect,
            child: IgnorePointer(
              child: Opacity(
              opacity: widget.fadeIn ? (t < 0.6 ? 0.15 + t / 0.6 * 0.85 : (1 - t) / 0.4).clamp(0.0, 1.0) : (1 - t * 0.85).clamp(0.0, 1.0),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12 * (1 - t)),
                child: Image.network(
                  widget.thumbnail,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
              ),
            ),
          );
        },
    );
  }
}

/// Rubber banding on every scrollable, keeping pull-to-refresh usable.
class LogosScrollBehavior extends MaterialScrollBehavior {
  const LogosScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
}

/// Origin awareness: dialog scale transition anchored near the last tap.
Widget originAwareDialogTransition(
  BuildContext context,
  Animation<double> animation,
  Animation<double> secondaryAnimation,
  Widget child,
) {
  if (LogosMotion.reduceMotion(context)) return child;
  final size = MediaQuery.sizeOf(context);
  final tap = LastTap.position;
  final alignment = tap == null
      ? Alignment.center
      : Alignment(
          (tap.dx / size.width) * 2 - 1,
          (tap.dy / size.height) * 2 - 1,
        );
  final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
  return FadeTransition(
    opacity: curved,
    child: ScaleTransition(
      scale: Tween<double>(begin: 0.92, end: 1).animate(curved),
      alignment: alignment,
      child: child,
    ),
  );
}

Future<T?> showOriginAwareDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black54,
    transitionDuration: LogosMotion.reduceMotion(context)
        ? Duration.zero
        : const Duration(milliseconds: 200),
    pageBuilder: (ctx, _, _) => builder(ctx),
    transitionBuilder: originAwareDialogTransition,
  );
}

/// 5.26.218 (reel 3): play <-> pause icon that morphs between the two shapes.
/// Falls back to the plain icons when [failed] shows the retry icon.
/// Does not animate on first build. Honors reduce motion.
class MorphPlayPauseIcon extends StatefulWidget {
  const MorphPlayPauseIcon({
    super.key,
    required this.playing,
    this.failed = false,
    this.size = 24,
    this.color,
    this.retryIcon = Icons.refresh_rounded,
  });

  final bool playing;
  final bool failed;
  final double size;
  final Color? color;
  final IconData retryIcon;

  @override
  State<MorphPlayPauseIcon> createState() => _MorphPlayPauseIconState();
}

class _MorphPlayPauseIconState extends State<MorphPlayPauseIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
    value: widget.playing ? 1 : 0,
  );

  @override
  void didUpdateWidget(covariant MorphPlayPauseIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playing == widget.playing) return;
    final target = widget.playing ? 1.0 : 0.0;
    if (LogosMotion.reduceMotion(context)) {
      _c.value = target;
    } else {
      _c.animateTo(target, curve: Curves.easeOutCubic);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.failed) {
      return Icon(widget.retryIcon, size: widget.size, color: widget.color);
    }
    return AnimatedIcon(
      icon: AnimatedIcons.play_pause,
      progress: _c,
      size: widget.size,
      color: widget.color,
    );
  }
}

/// 5.26.218 (reel 3): overshoot curve for position/size only, never opacity.
/// The overshoot past the target is capped at [maxOvershoot] fraction.
class CappedOvershootCurve extends Curve {
  const CappedOvershootCurve({this.maxOvershoot = 0.04});
  final double maxOvershoot;

  @override
  double transformInternal(double t) {
    final v = Curves.easeOutBack.transform(t);
    return v > 1 + maxOvershoot ? 1 + maxOvershoot : v;
  }
}


/// Doherty threshold: marks the tapped item while its video address resolves.
abstract final class ResolvingItems218 {
  static final ValueNotifier<Set<String>> active =
      ValueNotifier<Set<String>>(const <String>{});

  static void start(String id) => active.value = {...active.value, id};
  static void stop(String id) => active.value = {...active.value}..remove(id);
}

class ResolvingItemOverlay218 extends StatelessWidget {
  const ResolvingItemOverlay218({
    super.key,
    required this.id,
    required this.child,
  });
  final String id;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reduce = LogosMotion.reduceMotion(context);
    return Stack(
      alignment: Alignment.center,
      children: [
        child,
        Positioned.fill(
          child: IgnorePointer(
            child: ValueListenableBuilder<Set<String>>(
              valueListenable: ResolvingItems218.active,
              builder: (context, active, _) {
                if (!active.contains(id)) return const SizedBox.shrink();
                return Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 28),
                    child: Container(
                      key: ValueKey('resolving-$id'),
                      width: 32,
                      height: 32,
                      padding: const EdgeInsets.all(6),
                      decoration: const BoxDecoration(
                        color: Colors.black54,
                        shape: BoxShape.circle,
                      ),
                      child: reduce
                          ? const Icon(
                              Icons.hourglass_top_rounded,
                              size: 20,
                              color: Colors.white,
                              semanticLabel: '불러오는 중',
                            )
                          : const CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                              semanticsLabel: '불러오는 중',
                            ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
