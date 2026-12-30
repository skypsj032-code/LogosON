import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/audio_preferences_209.dart';
import '../services/easy_mode.dart';
import '../theme/logos_tokens.dart';
import 'control_surface.dart';
import 'logos_motion.dart';

typedef FloatingTabSpec = ({
  String label,
  IconData icon,
  IconData activeIcon,
  String tooltip,
});

typedef TabShortcut = ({String label, IconData icon, VoidCallback onTap});

/// 5.26.218: lets the shell close the expanded tab menu on system back.
class TabMenuController extends ChangeNotifier {
  bool _open = false;
  bool get isOpen => _open;
  VoidCallback? _close;
  void attach(VoidCallback close) => _close = close;
  void detach(VoidCallback close) {
    if (_close == close) _close = null;
  }

  void setOpen(bool value) {
    if (_open == value) return;
    _open = value;
    notifyListeners();
  }

  void close() => _close?.call();
}

/// 5.26.218: shared look for the floating tab bar and the mini player on phones.
abstract final class FloatingChrome218 {
  static const double maxWidth = 480;
  static const double radius = 24;

  static Color borderColor(BuildContext context) {
    final c = context.logos;
    return MediaQuery.highContrastOf(context) ? c.controlBorder : c.cardBorder;
  }

  static List<BoxShadow> shadow(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final flat = AudioPreferences209.instance.oledWorship ||
        MediaQuery.highContrastOf(context);
    if (flat) return const <BoxShadow>[];
    return <BoxShadow>[
      BoxShadow(
        color: Colors.black.withValues(alpha: dark ? 0.35 : 0.08),
        blurRadius: 20,
        offset: const Offset(0, 6),
      ),
    ];
  }
}

/// 5.26.218: scroll-driven compact state of the floating tab bar.
/// The reserved bottom slot keeps its expanded height, so shrinking never
/// changes the body viewport (no scroll jump or flicker).
class TabBarCompactController extends ChangeNotifier {
  bool _compact = false;
  bool get compact => _compact;

  void setCompact(bool value) {
    if (_compact == value) return;
    _compact = value;
    notifyListeners();
  }

  /// Returns false so notifications keep bubbling.
  bool handleScroll(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    final m = n.metrics;
    if (n is ScrollUpdateNotification) {
      final delta = n.scrollDelta ?? 0;
      final atEdge =
          m.pixels <= m.minScrollExtent + 2 || m.pixels >= m.maxScrollExtent - 2;
      if (atEdge) {
        setCompact(false);
      } else if (delta > 1.5 && m.pixels > m.minScrollExtent + 24) {
        setCompact(true);
      } else if (delta < -1.5) {
        setCompact(false);
      }
    } else if (n is ScrollEndNotification) {
      if (m.pixels <= m.minScrollExtent + 2 ||
          m.pixels >= m.maxScrollExtent - 2) {
        setCompact(false);
      }
    }
    return false;
  }
}

/// 5.26.218: floating pill tab bar for phones (width < 600).
class FloatingTabBar extends StatefulWidget {
  const FloatingTabBar({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    required this.tabs,
    required this.compactController,
    required this.shortcutsFor,
    required this.compactScreen,
    required this.quickMenu,
    this.menuController,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final List<FloatingTabSpec> tabs;
  final TabBarCompactController compactController;
  final List<TabShortcut> Function(int tab) shortcutsFor;
  final bool compactScreen;
  final List<TabShortcut> quickMenu;
  final TabMenuController? menuController;

  @override
  State<FloatingTabBar> createState() => _FloatingTabBarState();
}

class _FloatingTabBarState extends State<FloatingTabBar>
    with SingleTickerProviderStateMixin {
  double? _dragX;
  int? _dragSlot;
  final GlobalKey _pillKey = GlobalKey();
  OverlayEntry? _menu;
  late final AnimationController _menuAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
    reverseDuration: const Duration(milliseconds: 220),
  );
  bool _plusTurns = false;

  @override
  void initState() {
    super.initState();
    widget.menuController?.attach(_closeMenu);
  }

  @override
  void dispose() {
    widget.menuController?.detach(_closeMenu);
    _menu?.remove();
    _menu = null;
    _menuAnim.dispose();
    super.dispose();
  }

  void _openMenu(String title, List<TabShortcut> items) {
    if (items.isEmpty || _menu != null) return;
    final box = _pillKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    unawaited(HapticFeedback.selectionClick());
    final reduce = LogosMotion.reduceMotion(context);
    _menu = OverlayEntry(
      builder: (_) => _TabMenuOverlay(
        anchor: rect,
        title: title,
        items: items,
        animation: _menuAnim,
        reduceMotion: reduce,
        onClose: _closeMenu,
        onPick: (item) async {
          await _closeMenu();
          item.onTap();
        },
      ),
    );
    Overlay.of(context, rootOverlay: true).insert(_menu!);
    widget.menuController?.setOpen(true);
    setState(() => _plusTurns = true);
    if (reduce) {
      _menuAnim.value = 1;
    } else {
      _menuAnim.forward(from: 0);
    }
  }

  Future<void> _closeMenu() async {
    if (_menu == null) return;
    if (!LogosMotion.reduceMotion(context)) {
      await _menuAnim.reverse();
    }
    _menu?.remove();
    _menu = null;
    widget.menuController?.setOpen(false);
    if (mounted) setState(() => _plusTurns = false);
  }

  int _slotFor(double x, double width) {
    final slot = width / widget.tabs.length;
    return (x / slot).floor().clamp(0, widget.tabs.length - 1);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final mq = MediaQuery.of(context);
    final width = mq.size.width;
    final narrow = width <= 360;
    final scale = mq.textScaler.scale(12) / 12;
    final reduce = LogosMotion.reduceMotion(context);
    final noShrink = EasyModeSettings.enabled.value ||
        mq.accessibleNavigation ||
        scale >= 1.3;

    final baseSide = narrow ? 8.0 : 12.0;
    final baseContent = (widget.compactScreen || narrow) ? 56.0 : 60.0;
    // Large text: grow the bar instead of clipping the labels.
    final contentHeight =
        baseContent + (scale > 1.15 ? (scale - 1.15) * 26 : 0);
    const innerPad = 4.0;
    final expandedBarHeight = contentHeight + innerPad * 2;

    return ColoredBox(
      color: c.canvas,
      child: SafeArea(
        top: false,
        child: ListenableBuilder(
          listenable: widget.compactController,
          builder: (context, _) {
            final compact = widget.compactController.compact && !noShrink;
            final side = compact ? math.min(28.0, baseSide + 16) : baseSide;
            final barHeight = compact
                ? math.max(58.0, expandedBarHeight - 8)
                : expandedBarHeight;
            final duration =
                reduce ? Duration.zero : const Duration(milliseconds: 220);
            return Padding(
              // Reserved slot: always the expanded size.
              padding: EdgeInsets.fromLTRB(baseSide, 4, baseSide, 8),
              child: SizedBox(
                height: expandedBarHeight,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: FloatingChrome218.maxWidth,
                    ),
                    child: KeyedSubtree(
                    key: const ValueKey('floating-tab-pill'),
                    child: AnimatedContainer(
                      key: _pillKey,
                      duration: duration,
                      curve: Curves.easeOutCubic,
                      height: barHeight,
                      margin: EdgeInsets.symmetric(horizontal: side - baseSide),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(barHeight / 2),
                        boxShadow: FloatingChrome218.shadow(context),
                      ),
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(barHeight / 2),
                          border: Border.all(
                            color: FloatingChrome218.borderColor(context),
                          ),
                        ),
                        child: ControlSurface(
                          radius: barHeight / 2,
                          child: Padding(
                            padding: const EdgeInsets.all(innerPad),
                            child: MediaQuery.removePadding(
                              context: context,
                              removeBottom: true,
                              child: Row(
                                children: [
                                  Expanded(child: _buildBar(context, reduce)),
                                  const SizedBox(width: 4),
                                  _QuickMenuButton(
                                    open: _plusTurns,
                                    onPressed: () {
                                      if (_menu != null) {
                                        unawaited(_closeMenu());
                                      } else {
                                        _openMenu('빠른 메뉴', widget.quickMenu);
                                      }
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildBar(BuildContext context, bool reduce) {
    final c = context.logos;
    final count = widget.tabs.length;
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        final slot = w / count;
        double left;
        if (_dragX != null) {
          left = (_dragX! - slot / 2).clamp(0.0, math.max(0.0, w - slot));
        } else {
          left = widget.selectedIndex * slot;
        }
        final indicatorDuration = reduce || _dragX != null
            ? Duration.zero
            : const Duration(milliseconds: 280);
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragStart: (d) {
            final box = context.findRenderObject() as RenderBox?;
            final x = box?.globalToLocal(d.globalPosition).dx ?? 0;
            setState(() {
              _dragX = x;
              _dragSlot = _slotFor(x, w);
            });
          },
          onHorizontalDragUpdate: (d) {
            final box = context.findRenderObject() as RenderBox?;
            final x = box?.globalToLocal(d.globalPosition).dx ?? 0;
            final s = _slotFor(x, w);
            if (s != _dragSlot) HapticFeedback.selectionClick();
            setState(() {
              _dragX = x;
              _dragSlot = s;
            });
          },
          onHorizontalDragEnd: (_) {
            final target = _dragSlot;
            setState(() {
              _dragX = null;
              _dragSlot = null;
            });
            if (target != null && target != widget.selectedIndex) {
              widget.onSelected(target);
            }
          },
          onHorizontalDragCancel: () {
            setState(() {
              _dragX = null;
              _dragSlot = null;
            });
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              AnimatedPositioned(
                key: const ValueKey('tab-selection-indicator'),
                duration: indicatorDuration,
                // 5.26.218: slight overshoot, capped so end tabs stay inside.
                curve: CappedOvershootCurve(
                  maxOvershoot: math.min(0.04, 3.5 / math.max(1.0, w - slot)),
                ),
                left: left,
                top: 0,
                width: slot,
                height: h,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: c.softRed,
                      borderRadius: BorderRadius.circular(h / 2),
                    ),
                  ),
                ),
              ),
              Theme(
                data: Theme.of(context)
                    .copyWith(splashFactory: NoSplash.splashFactory),
                child: NavigationBar(
                  key: const ValueKey('tab-sliding-pill'),
                  height: h,
                  backgroundColor: Colors.transparent,
                  surfaceTintColor: Colors.transparent,
                  shadowColor: Colors.transparent,
                  elevation: 0,
                  indicatorColor: Colors.transparent,
                  overlayColor: const WidgetStatePropertyAll<Color>(Colors.transparent),
                  labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
                  selectedIndex: widget.selectedIndex,
                  onDestinationSelected: widget.onSelected,
                  destinations: [
                    for (var i = 0; i < count; i++)
                      NavigationDestination(
                        key: i == 2 ? FlyToLibrary.libraryTabKey : null,
                        icon: _TabIcon(
                          index: i,
                          icon: widget.tabs[i].icon,
                          selected: false,
                        ),
                        selectedIcon: _TabIcon(
                          index: i,
                          icon: widget.tabs[i].activeIcon,
                          selected: widget.selectedIndex == i,
                        ),
                        label: widget.tabs[i].label,
                        tooltip: widget.tabs[i].tooltip,
                      ),
                  ],
                ),
              ),
              // Long-press layer: sits above the destinations so the built-in
              // long-press tooltip does not open together with the shortcut menu.
              // Taps and horizontal drags pass through to the bar below.
              Row(
                children: [
                  for (var i = 0; i < count; i++)
                    Expanded(
                      child: _LongPressLayer(
                        shortcuts: widget.shortcutsFor(i),
                        tabLabel: widget.tabs[i].label,
                        onOpen: (title, items) => _openMenu(title, items),
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _LongPressLayer extends StatelessWidget {
  const _LongPressLayer({
    required this.shortcuts,
    required this.tabLabel,
    required this.onOpen,
  });
  final List<TabShortcut> shortcuts;
  final String tabLabel;
  final void Function(String title, List<TabShortcut> items) onOpen;

  @override
  Widget build(BuildContext context) {
    if (shortcuts.isEmpty) return const SizedBox.expand();
    return Semantics(
      container: true,
      customSemanticsActions: {
        for (final s in shortcuts)
          CustomSemanticsAction(label: '${s.label} 바로가기'): s.onTap,
      },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onLongPress: () => onOpen('$tabLabel 바로가기', shortcuts),
        child: const SizedBox.expand(),
      ),
    );
  }
}

/// 5.26.218: visible + button at the right end of the floating tab bar.
class _QuickMenuButton extends StatelessWidget {
  const _QuickMenuButton({required this.open, required this.onPressed});
  final bool open;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final reduce = LogosMotion.reduceMotion(context);
    return Semantics(
      button: true,
      label: '빠른 메뉴',
      child: Tooltip(
        message: '빠른 메뉴',
        child: Material(
          color: c.primaryFill,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const ValueKey('tab-quick-menu-button'),
            onTap: onPressed,
            child: SizedBox(
              width: 48,
              height: 48,
              child: Center(
                child: AnimatedRotation(
                  turns: open ? 0.125 : 0,
                  duration: reduce ? Duration.zero : const Duration(milliseconds: 300),
                  curve: Curves.easeOutCubic,
                  child: const Icon(Icons.add_rounded, color: Colors.white),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 5.26.218: the tab bar grows upward into a menu panel.
class _TabMenuOverlay extends StatefulWidget {
  const _TabMenuOverlay({
    required this.anchor,
    required this.title,
    required this.items,
    required this.animation,
    required this.reduceMotion,
    required this.onClose,
    required this.onPick,
  });

  final Rect anchor;
  final String title;
  final List<TabShortcut> items;
  final Animation<double> animation;
  final bool reduceMotion;
  final Future<void> Function() onClose;
  final Future<void> Function(TabShortcut item) onPick;

  @override
  State<_TabMenuOverlay> createState() => _TabMenuOverlayState();
}

class _TabMenuOverlayState extends State<_TabMenuOverlay> {
  double _drag = 0;

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final screen = MediaQuery.sizeOf(context);
    final curved = CurvedAnimation(
      parent: widget.animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    final grow = CurvedAnimation(
      parent: widget.animation,
      curve: const CappedOvershootCurve(maxOvershoot: 0.03),
      reverseCurve: Curves.easeInCubic,
    );
    return AnimatedBuilder(
      animation: curved,
      builder: (context, _) {
        final t = widget.reduceMotion ? 1.0 : curved.value;
        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => widget.onClose(),
                child: ColoredBox(color: Colors.black.withValues(alpha: 0.32 * t)),
              ),
            ),
            Positioned(
              left: widget.anchor.left,
              width: widget.anchor.width,
              bottom: screen.height - widget.anchor.top + 6,
              child: GestureDetector(
                onVerticalDragUpdate: (d) => _drag += d.delta.dy,
                onVerticalDragEnd: (d) {
                  final v = d.primaryVelocity ?? 0;
                  if (_drag > 24 || (v > 650 && _drag > 12)) {
                    widget.onClose();
                  }
                  _drag = 0;
                },
                child: Opacity(
                  opacity: t.clamp(0.0, 1.0),
                  child: Material(
                    key: const ValueKey('tab-quick-menu-panel'),
                    color: c.surface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(28),
                      side: BorderSide(color: FloatingChrome218.borderColor(context)),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: math.max(
                          widget.anchor.height,
                          widget.anchor.top - MediaQuery.paddingOf(context).top - 8,
                        ),
                      ),
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Align(
                              alignment: Alignment.topCenter,
                              heightFactor: widget.reduceMotion
                                  ? 1.0
                                  : grow.value.clamp(0.0, 1.03),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
                                    child: Semantics(
                                      header: true,
                                      child: Text(
                                        widget.title,
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w700,
                                          color: c.ink,
                                        ),
                                      ),
                                    ),
                                  ),
                                  for (final (i, item) in widget.items.indexed)
                                    StaggerIn(
                                      group: 'tab-menu-${widget.title}', repeatOnMount: true,
                                      index: i,
                                      child: ListTile(
                                      leading: Icon(item.icon, color: c.accent),
                                      title: Text(item.label),
                                      minTileHeight: 52,
                                      onTap: () => widget.onPick(item),
                                    ),
                                    ),
                                  const SizedBox(height: 6),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// 5.26.218: one short motion when a tab becomes selected.
class _TabIcon extends StatefulWidget {
  const _TabIcon({
    required this.index,
    required this.icon,
    required this.selected,
  });
  final int index;
  final IconData icon;
  final bool selected;

  @override
  State<_TabIcon> createState() => _TabIconState();
}

class _TabIconState extends State<_TabIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // The selected icon is mounted fresh when its tab becomes selected.
    if (widget.selected && !LogosMotion.reduceMotion(context)) {
      _c.forward(from: 0);
    }
  }

  @override
  void didUpdateWidget(covariant _TabIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected && !oldWidget.selected) {
      if (LogosMotion.reduceMotion(context)) {
        _c.value = 0;
      } else {
        _c.forward(from: 0);
      }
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
      builder: (context, child) {
        final t = _c.value;
        // 0 -> 1 -> 0 pulse
        final pulse = math.sin(t * math.pi);
        switch (widget.index) {
          case 0:
            return Transform.translate(
              offset: Offset(0, -3 * pulse),
              child: child,
            );
          case 1:
            final s = t == 0 ? 1.0 : (t < 0.5 ? 0.9 + 0.44 * (t / 0.5) : 1.12 - 0.12 * ((t - 0.5) / 0.5));
            return Transform.scale(scale: s, child: child);
          case 2:
            final tilt = _c.isAnimating || t > 0
                ? -6 * math.pi / 180 * (1 - Curves.easeOut.transform(t))
                : 0.0;
            return Transform.rotate(angle: tilt, child: child);
          default:
            return Transform.rotate(
              angle: (math.pi / 2) * Curves.easeOutCubic.transform(t) * (t == 0 ? 0 : 1),
              child: child,
            );
        }
      },
      child: Icon(widget.icon),
    );
  }
}
