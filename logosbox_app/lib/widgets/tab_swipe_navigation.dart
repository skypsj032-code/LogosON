import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:material_ui/material_ui.dart';

/// 5.26.218: marks a sub-screen where swiping right anywhere may go back.
/// [enabled] lets a screen turn it off while it shows its own horizontal
/// paging (e.g. a church news article).
class SwipeBackRegion extends StatefulWidget {
  const SwipeBackRegion({super.key, required this.child, this.enabled = true});
  final Widget child;
  final bool enabled;

  static final Set<_SwipeBackRegionState> _mounted = <_SwipeBackRegionState>{};

  /// True when an enabled region belongs to the top route of [navigator].
  /// Other tabs keep their navigators alive, so their routes must be ignored.
  static bool anyCurrentAllowed(NavigatorState? navigator) {
    if (navigator == null) return false;
    for (final s in _mounted) {
      if (!s.mounted || !s.widget.enabled) continue;
      final route = s._route;
      if (route != null && route.navigator == navigator && route.isCurrent) {
        return true;
      }
    }
    return false;
  }

  @override
  State<SwipeBackRegion> createState() => _SwipeBackRegionState();
}

class _SwipeBackScope extends InheritedWidget {
  const _SwipeBackScope({required this.enabled, required super.child});
  final bool enabled;

  @override
  bool updateShouldNotify(_SwipeBackScope oldWidget) =>
      oldWidget.enabled != enabled;
}

class _SwipeBackRegionState extends State<SwipeBackRegion> {
  ModalRoute<dynamic>? _route;

  @override
  void initState() {
    super.initState();
    SwipeBackRegion._mounted.add(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  @override
  void dispose() {
    SwipeBackRegion._mounted.remove(this);
    super.dispose();
  }
  @override
  Widget build(BuildContext context) =>
      _SwipeBackScope(enabled: widget.enabled, child: widget.child);
}

/// 5.26.218: body gestures.
/// - On a tab root: a mostly horizontal swipe switches to the neighbour tab.
/// - On an allowed sub-screen: a right swipe goes back through [onBack]
///   (which must call maybePop so PopScope confirmations still run).
/// Uses a raw pointer listener, so horizontal lists, chips, sliders, text
/// fields, the edge back gesture and long-press previews keep their gestures.
class TabSwipeNavigation extends StatefulWidget {
  const TabSwipeNavigation({
    super.key,
    required this.child,
    required this.isRoot,
    required this.tabIndex,
    required this.tabCount,
    required this.onSwitchTab,
    required this.onBack,
    required this.allowBack,
    this.onOpenDrawer,
  });

  final Widget child;
  final bool Function() isRoot;
  final int Function() tabIndex;
  final int tabCount;
  final ValueChanged<int> onSwitchTab;
  final VoidCallback onBack;
  final bool Function() allowBack;
  final VoidCallback? onOpenDrawer;

  @override
  State<TabSwipeNavigation> createState() => _TabSwipeNavigationState();
}

class _TabSwipeNavigationState extends State<TabSwipeNavigation> {
  int? _pointer;
  Offset _start = Offset.zero;
  Duration _startTime = Duration.zero;
  bool _cancelled = false;
  bool _horizontalScroll = false;
  bool _rootAtStart = true;

  void _down(PointerDownEvent e) {
    if (_pointer != null) {
      // A second finger: not a simple swipe.
      _cancelled = true;
      return;
    }
    _pointer = e.pointer;
    _start = e.position;
    _startTime = e.timeStamp;
    _cancelled = false;
    _horizontalScroll = false;
    _rootAtStart = widget.isRoot();
  }

  void _move(PointerMoveEvent e) {
    if (e.pointer != _pointer || _cancelled) return;
    final d = e.position - _start;
    // Vertical intent: leave it to scrolling.
    if (d.dy.abs() > kTouchSlop * 2 && d.dy.abs() > d.dx.abs()) {
      _cancelled = true;
    }
  }

  void _end(PointerUpEvent e) {
    if (e.pointer != _pointer) return;
    _pointer = null;
    if (_cancelled || _horizontalScroll) return;
    final d = e.position - _start;
    final elapsed = e.timeStamp - _startTime;
    final ms = elapsed.inMicroseconds / 1000.0;
    final velocity = ms <= 0 ? 0.0 : d.dx / ms * 1000.0; // dp/s
    final flung = d.dx.abs() >= 12 && velocity.abs() >= 650;
    final dragged = d.dx.abs() >= 64 && elapsed <= const Duration(milliseconds: 700);
    if (!flung && !dragged) return;
    if (d.dx.abs() < d.dy.abs() * 1.6) return;
    final width = MediaQuery.sizeOf(context).width;
    // Keep the screen edges for the system / Cupertino back gesture.
    if (_start.dx < 36 || _start.dx > width - 36) return;
    if (_rootAtStart && widget.isRoot()) {
      final current = widget.tabIndex();
      if (d.dx > 0 && current == 0) {
        widget.onOpenDrawer?.call();
        return;
      }
      final next = d.dx < 0 ? current + 1 : current - 1;
      if (next >= 0 && next < widget.tabCount) widget.onSwitchTab(next);
      return;
    }
    if (!_rootAtStart && d.dx > 0 && widget.allowBack() && !_editingText()) {
      widget.onBack();
    }
  }

  /// Skip swipe-back while a text field is being edited.
  bool _editingText() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return false;
    if (ctx.widget is EditableText) return true;
    return ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  bool _onScroll(ScrollNotification n) {
    if (n.metrics.axis == Axis.horizontal &&
        (n is ScrollStartNotification || n is ScrollUpdateNotification)) {
      _horizontalScroll = true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: _down,
        onPointerMove: _move,
        onPointerUp: _end,
        onPointerCancel: (e) {
          if (e.pointer == _pointer) {
            _pointer = null;
            _cancelled = true;
          }
        },
        child: widget.child,
      ),
    );
  }
}

/// 5.26.218: collapsing title progress for 라이브 · 보관함 · 더보기 headers.
class HeaderCollapse extends StatefulWidget {
  const HeaderCollapse({super.key, required this.child});
  final Widget child;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_HeaderCollapseScope>()?.t ?? 0;

  @override
  State<HeaderCollapse> createState() => _HeaderCollapseState();
}

class _HeaderCollapseScope extends InheritedWidget {
  const _HeaderCollapseScope({required this.t, required super.child});
  final double t;

  @override
  bool updateShouldNotify(_HeaderCollapseScope oldWidget) => oldWidget.t != t;
}

class _HeaderCollapseState extends State<HeaderCollapse> {
  double _t = 0;

  bool _onScroll(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical || n.depth > 0) return false;
    final next = (n.metrics.pixels / 48).clamp(0.0, 1.0);
    if ((next - _t).abs() > 0.01) setState(() => _t = next);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: _HeaderCollapseScope(t: _t, child: widget.child),
    );
  }
}
