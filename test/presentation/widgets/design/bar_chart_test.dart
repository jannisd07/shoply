import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/presentation/widgets/design/bar_chart.dart';

import '../../../layout/layout_matrix.dart';

const _bars = [
  BarDatum(label: 'Jun', value: 212, valueLabel: '212 €'),
  BarDatum(label: 'Jul', value: 198, valueLabel: '198 €'),
  BarDatum(label: 'Aug', value: 201, valueLabel: '201 €'),
  BarDatum(label: 'Sep', value: 236, valueLabel: '236 €'),
  BarDatum(label: 'Okt', value: 208, valueLabel: '208 €'),
  BarDatum(label: 'Nov', value: 183, valueLabel: '183 €', highlighted: true),
];

void main() {
  layoutMatrix(
    'AvoBarChart',
    (context) => const Padding(
      padding: EdgeInsets.all(16),
      child: AvoBarChart(bars: _bars, semanticLabel: 'Ausgaben'),
    ),
  );

  testWidgets('one VoiceOver element with every value', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(layoutHarness(
      const LayoutCase(width: 390, scale: 1),
      const AvoBarChart(bars: _bars, semanticLabel: 'Ausgaben'),
    ));
    expect(find.bySemanticsLabel(RegExp(r'^Ausgaben: Jun 212 €.*Nov 183 €$')),
        findsOneWidget);
    handle.dispose();
  });

  testWidgets('becomes a list at accessibility sizes', (tester) async {
    await tester.pumpWidget(layoutHarness(
      const LayoutCase(width: 390, scale: 2.0),
      const AvoBarChart(bars: _bars, semanticLabel: 'Ausgaben'),
    ));
    expect(find.byType(Wrap), findsNWidgets(6));
  });
}
