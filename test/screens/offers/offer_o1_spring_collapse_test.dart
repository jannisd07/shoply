// O1 (audit-ios P3-9, P2-4): the offers' SpringCollapse creates its
// controller at once, fades through a FadeTransition (no Opacity widget per
// frame), keeps the child's state when a fold starts, reports the end of a
// fold, and under Reduce Motion fades at full height instead of jumping.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:shoply/presentation/screens/offers/widgets/spring_collapse.dart';

class _Probe extends StatefulWidget {
  const _Probe();

  static int created = 0;

  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  @override
  void initState() {
    super.initState();
    _Probe.created++;
  }

  @override
  Widget build(BuildContext context) =>
      const SizedBox(height: 60, child: Text('Haferflocken'));
}

Widget _host(bool visible, {VoidCallback? onHidden, bool reduce = false}) =>
    MediaQuery(
      data: MediaQueryData(
        size: const Size(390, 844),
        disableAnimations: reduce,
      ),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topCenter,
          child: SpringCollapse(
            visible: visible,
            onHidden: onHidden,
            child: const _Probe(),
          ),
        ),
      ),
    );

double _height(WidgetTester tester) =>
    tester.getSize(find.byType(SpringCollapse)).height;

void main() {
  setUp(() => _Probe.created = 0);

  testWidgets('hidden from the start: not built, reported once', (
    tester,
  ) async {
    var hidden = 0;
    await tester.pumpWidget(_host(false, onHidden: () => hidden++));
    await tester.pump();
    expect(find.text('Haferflocken'), findsNothing);
    expect(_Probe.created, 0);
    expect(hidden, 1);
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull, reason: 'disposed cleanly');
  });

  testWidgets('folds height and opacity together on a spring', (tester) async {
    var hidden = 0;
    await tester.pumpWidget(_host(true, onHidden: () => hidden++));
    expect(_height(tester), 60);
    expect(find.byType(Opacity), findsNothing, reason: 'FadeTransition only');

    await tester.pumpWidget(_host(false, onHidden: () => hidden++));
    await tester.pump(const Duration(milliseconds: 80));
    final fade = tester.widget<FadeTransition>(find.byType(FadeTransition));
    expect(fade.opacity.value, inExclusiveRange(0, 1));
    expect(_height(tester), inExclusiveRange(0, 60));
    expect(_Probe.created, 1, reason: 'the child kept its state');
    expect(hidden, 0, reason: 'not before the fold has ended');

    await tester.pumpAndSettle();
    expect(find.text('Haferflocken'), findsNothing);
    expect(_height(tester), 0);
    expect(hidden, 1);
  });

  testWidgets('interrupted: unfolds from where it is, reports nothing', (
    tester,
  ) async {
    var hidden = 0;
    await tester.pumpWidget(_host(true, onHidden: () => hidden++));
    await tester.pumpWidget(_host(false, onHidden: () => hidden++));
    await tester.pump(const Duration(milliseconds: 80));
    expect(_height(tester), inExclusiveRange(0, 60));
    await tester.pumpWidget(_host(true, onHidden: () => hidden++));
    await tester.pumpAndSettle();
    expect(_height(tester), 60);
    expect(hidden, 0);
  });

  testWidgets('Reduce Motion: fades at full height, then gone', (tester) async {
    var hidden = 0;
    await tester.pumpWidget(
      _host(true, reduce: true, onHidden: () => hidden++),
    );
    await tester.pumpWidget(
      _host(false, reduce: true, onHidden: () => hidden++),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(_height(tester), 60, reason: 'the height does not move');
    final fade = tester.widget<FadeTransition>(find.byType(FadeTransition));
    expect(fade.opacity.value, inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    expect(_height(tester), 0);
    expect(hidden, 1);
  });
}
