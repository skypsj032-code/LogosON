import 'package:material_ui/material_ui.dart';

import '../theme/logos_tokens.dart';
import 'logos_motion.dart';

typedef DrawerItem218 = ({String label, IconData icon, VoidCallback onTap});

/// 5.26.218: request bus so the home top bar can open the side menu.
class PushDrawer218 {
  PushDrawer218._();
  static final PushDrawer218 instance = PushDrawer218._();
  VoidCallback? open;
}

/// 5.26.218: push-over side menu. The body slides right, scales to 0.88 and
/// gets rounded corners while the menu is revealed underneath on the left.
class PushDrawerHost extends StatefulWidget {
  const PushDrawerHost({
    super.key,
    required this.child,
    required this.items,
    required this.enabled,
  });

  final Widget child;
  final List<DrawerItem218> items;
  final bool enabled;

  static PushDrawerHostState? of(BuildContext context) =>
      context.findAncestorStateOfType<PushDrawerHostState>();

  @override
  State<PushDrawerHost> createState() => PushDrawerHostState();
}

class PushDrawerHostState extends State<PushDrawerHost>
    with SingleTickerProviderStateMixin {
  /// Notifies the shell so system back can close the drawer first.
  final ValueNotifier<bool> openState = ValueNotifier<bool>(false);
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
    reverseDuration: const Duration(milliseconds: 220),
  );
  bool _open = false;
  bool get isOpen => _open;

  @override
  void initState() {
    super.initState();
    PushDrawer218.instance.open = openDrawer;
  }

  @override
  void dispose() {
    if (PushDrawer218.instance.open == openDrawer) {
      PushDrawer218.instance.open = null;
    }
    openState.dispose();
    _c.dispose();
    super.dispose();
  }

  void openDrawer() {
    if (!widget.enabled || _open) return;
    setState(() => _open = true);
    openState.value = true;
    if (LogosMotion.reduceMotion(context)) {
      _c.value = 1;
    } else {
      _c.forward();
    }
  }

  void closeDrawer() {
    if (!_open) return;
    setState(() => _open = false);
    openState.value = false;
    if (LogosMotion.reduceMotion(context)) {
      _c.value = 0;
    } else {
      _c.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final width = MediaQuery.sizeOf(context).width;
    final menuWidth = (width * 0.75).clamp(0.0, 300.0);
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) {
        final t = Curves.easeOutCubic.transform(_c.value);
        final shifted = _c.value > 0;
        return Stack(
          children: [
            if (shifted)
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: menuWidth,
                child: Material(
                  key: const ValueKey('push-drawer-menu'),
                  color: c.surface,
                  child: SafeArea(
                    child: ListView(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 8, 12, 8),
                          child: Row(
                            children: [
                              Expanded(
                                child: Semantics(
                                  header: true,
                                  child: Text(
                                    '메뉴',
                                    style: TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.w800,
                                      color: c.ink,
                                    ),
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: '메뉴 닫기',
                                onPressed: closeDrawer,
                                icon: Icon(Icons.close_rounded, color: c.ink),
                              ),
                            ],
                          ),
                        ),
                        for (final (i, item) in widget.items.indexed)
                          StaggerIn(
                            group: 'push-drawer', repeatOnMount: true,
                            index: i,
                            child: ListTile(
                            leading: Icon(item.icon, color: c.accent),
                            title: Text(item.label),
                            minTileHeight: 52,
                            onTap: () {
                              closeDrawer();
                              item.onTap();
                            },
                          ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            Transform.translate(
              offset: Offset(menuWidth * t, 0),
              child: Transform.scale(
                scale: 1 - 0.12 * t,
                alignment: Alignment.centerLeft,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(28 * t),
                  child: Stack(
                    children: [
                      ExcludeSemantics(
                        excluding: _open,
                        child: IgnorePointer(ignoring: _open, child: child),
                      ),
                      if (_open)
                        Positioned.fill(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: closeDrawer,
                            onHorizontalDragEnd: (d) {
                              if ((d.primaryVelocity ?? 0) < -300) closeDrawer();
                            },
                            child: Semantics(
                              button: true,
                              label: '메뉴 닫기',
                              child: const SizedBox.expand(),
                            ),
                          ),
                        ),
                    ],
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
