
import 'package:flutter_test/flutter_test.dart';
import 'package:logosbox_app/widgets/tab_swipe_navigation.dart';
import 'package:material_ui/material_ui.dart';

class _PopCounter extends NavigatorObserver {
  int pops = 0;

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pops++;
  }
}

/// 0 = no SwipeBackRegion (excluded screen), 1 = allowed, 2 = disabled.
const int _excluded = 0;
const int _allowed = 1;
const int _disabled = 2;

Widget _page(String name, int kind) {
  final page = Scaffold(body: SizedBox.expand(child: Center(child: Text(name))));
  if (kind == _excluded) return page;
  return SwipeBackRegion(enabled: kind == _allowed, child: page);
}

Future<({int hiddenPops, int activePops})> _run(
  WidgetTester tester, {
  required int activeKind,
}) async {
  final keys = [GlobalKey<NavigatorState>(), GlobalKey<NavigatorState>()];
  final counters = [_PopCounter(), _PopCounter()];
  var tab = 0;
  late StateSetter update;

  await tester.pumpWidget(MaterialApp(
    home: StatefulBuilder(builder: (context, setState) {
      update = setState;
      return Scaffold(
        body: TabSwipeNavigation(
          isRoot: () => !(keys[tab].currentState?.canPop() ?? false),
          tabIndex: () => tab,
          tabCount: 2,
          onSwitchTab: (_) {},
          onBack: () => keys[tab].currentState?.maybePop(),
          allowBack: () =>
              SwipeBackRegion.anyCurrentAllowed(keys[tab].currentState),
          child: Stack(
            fit: StackFit.expand,
            children: [
              for (var i = 0; i < 2; i++)
                Offstage(
                  offstage: tab != i,
                  child: Navigator(
                    key: keys[i],
                    observers: [counters[i]],
                    onGenerateRoute: (_) => MaterialPageRoute<void>(
                      builder: (_) => Scaffold(body: Text('root $i')),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }),
  ));
  await tester.pumpAndSettle();

  keys[0].currentState!.push<void>(MaterialPageRoute<void>(
    builder: (_) => _page('hidden settings', _allowed),
  ));
  await tester.pumpAndSettle();
  update(() => tab = 1);
  await tester.pumpAndSettle();
  keys[1].currentState!.push<void>(MaterialPageRoute<void>(
    builder: (_) => _page('active page', activeKind),
  ));
  await tester.pumpAndSettle();

  final gesture = await tester.startGesture(const Offset(150, 300));
  await gesture.moveBy(const Offset(150, 0));
  await gesture.up();
  await tester.pumpAndSettle();

  final result = (hiddenPops: counters[0].pops, activePops: counters[1].pops);
  expect(find.text('active page'),
      activeKind == _allowed ? findsNothing : findsOneWidget);
  return result;
}

void main() {
  testWidgets('excluded active screen does not pop because another tab allows swipe back',
      (tester) async {
    final result = await _run(tester, activeKind: _excluded);
    expect(result.activePops, 0);
    expect(result.hiddenPops, 0);
  });

  testWidgets('allowed active screen pops once on swipe back', (tester) async {
    final result = await _run(tester, activeKind: _allowed);
    expect(result.activePops, 1);
    expect(result.hiddenPops, 0);
  });

  testWidgets('disabled region like a church news article does not pop',
      (tester) async {
    final result = await _run(tester, activeKind: _disabled);
    expect(result.activePops, 0);
    expect(result.hiddenPops, 0);
  });
}
