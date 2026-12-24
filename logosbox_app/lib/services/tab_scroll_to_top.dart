import 'dart:async';
import 'package:flutter/widgets.dart';

/// 5.26.186: bottom-tab re-tap → scroll the active tab back to the top.
class TabScrollToTop extends ChangeNotifier {
  int _tab = -1;
  int get tab => _tab;

  void request(int tab) {
    _tab = tab;
    notifyListeners();
  }

  static TabScrollToTop? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TabScrollToTopScope>()?.notifier;
}

class TabScrollToTopScope extends InheritedNotifier<TabScrollToTop> {
  const TabScrollToTopScope({
    super.key,
    required TabScrollToTop super.notifier,
    required super.child,
  });
}

/// Smoothly scrolls [controller] to offset 0 when it is attached and scrolled.
/// Returns true when a scroll animation was started.
bool animateScrollToTop(ScrollController controller) {
  if (!controller.hasClients) return false;
  final positions = controller.positions.toList(growable: false);
  if (positions.length != 1) return false;
  if (positions.single.pixels <= 0) return false;
  unawaited(controller.animateTo(
    0,
    duration: const Duration(milliseconds: 280),
    curve: Curves.easeOutCubic,
  ));
  return true;
}
