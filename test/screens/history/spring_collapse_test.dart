import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:shoply/presentation/screens/history/widgets/savings_line.dart';

void main() {
  testWidgets('a SpringCollapse that was never visible disposes cleanly', (
    tester,
  ) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: SpringCollapse(visible: false, child: Text('Gespart')),
      ),
    );
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });

  testWidgets('a visible SpringCollapse shows its child and disposes cleanly', (
    tester,
  ) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: SpringCollapse(visible: true, child: Text('Gespart')),
      ),
    );
    expect(find.text('Gespart'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });
}
