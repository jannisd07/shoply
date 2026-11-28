import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:shoply/core/design/design.dart';
import 'package:shoply/presentation/widgets/design/press_highlight.dart';

Widget _app({VoidCallback? onTap, VoidCallback? onLongPress}) => CupertinoApp(
  home: AvoDesignScope(
    child: CupertinoPageScaffold(
      child: Center(
        child: PressHighlight(
          onTap: onTap,
          onLongPress: onLongPress,
          child: const SizedBox(width: 200, height: 44, child: Text('Zeile')),
        ),
      ),
    ),
  ),
);

double _fillAlpha(WidgetTester tester) {
  final box = tester.widget<ColoredBox>(
    find.descendant(
      of: find.byType(PressHighlight),
      matching: find.byType(ColoredBox),
    ),
  );
  return box.color.a;
}

void main() {
  testWidgets('fills while pressed and springs back after release', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(_app(onTap: () => taps++));
    expect(_fillAlpha(tester), 0);

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Zeile')),
    );
    await tester.pump();
    expect(_fillAlpha(tester), greaterThan(0));

    await gesture.up();
    await tester.pumpAndSettle();
    expect(taps, 1);
    expect(_fillAlpha(tester), closeTo(0, 0.001));
  });

  testWidgets('long press reaches onLongPress', (tester) async {
    var longs = 0;
    await tester.pumpWidget(_app(onTap: () {}, onLongPress: () => longs++));
    await tester.longPress(find.text('Zeile'));
    await tester.pumpAndSettle();
    expect(longs, 1);
  });

  testWidgets('without onTap the child is returned unchanged', (tester) async {
    await tester.pumpWidget(_app());
    expect(
      find.descendant(
        of: find.byType(PressHighlight),
        matching: find.byType(GestureDetector),
      ),
      findsNothing,
    );
  });
}
