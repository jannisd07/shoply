import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/presentation/widgets/design/row_highlight.dart';

Widget _app(String? rowId) => CupertinoApp(
  home: AvoDesignScope(
    child: RowHighlightScope(
      rowId: rowId,
      child: const CupertinoPageScaffold(
        child: Column(
          children: [
            HighlightableRow(id: 'diet.allergies', child: Text('Allergies')),
            HighlightableRow(id: 'diet.adapt', child: Text('Adapt')),
          ],
        ),
      ),
    ),
  ),
);

Finder _fillOf(String text) => find.descendant(
  of: find.widgetWithText(HighlightableRow, text),
  matching: find.byType(DecoratedBox),
);

void main() {
  testWidgets('only the named row lights up and fades after a second', (
    tester,
  ) async {
    await tester.pumpWidget(_app('diet.allergies'));
    await tester.pump();
    expect(_fillOf('Allergies'), findsOneWidget);
    expect(_fillOf('Adapt'), findsNothing);

    await tester.pump(const Duration(milliseconds: 1100));
    await tester.pumpAndSettle();
    expect(_fillOf('Allergies'), findsNothing);
  });

  for (final scroll in [true, false]) {
    testWidgets(
      scroll
          ? 'by default the row scrolls into view'
          : 'scrollIntoView: false only lights it up, the list stays',
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          CupertinoApp(
            home: AvoDesignScope(
              child: RowHighlightScope(
                rowId: 'row-12',
                child: ListView(
                  controller: controller,
                  children: [
                    for (var i = 0; i < 40; i++)
                      HighlightableRow(
                        id: 'row-$i',
                        scrollIntoView: scroll,
                        child: SizedBox(height: 60, child: Text('Row $i')),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
        // Row 12 (720–780) is built in the cache area below the 600 pt
        // screen, and lit.
        await tester.pump();
        expect(
          find.descendant(
            of: find.byWidgetPredicate(
              (w) => w is HighlightableRow && w.id == 'row-12',
              skipOffstage: false,
            ),
            matching: find.byType(DecoratedBox, skipOffstage: false),
            skipOffstage: false,
          ),
          findsOneWidget,
          reason: 'lit up either way',
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(controller.offset, scroll ? greaterThan(0) : 0);
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();
      },
    );
  }

  testWidgets('no row lights up without a row id', (tester) async {
    await tester.pumpWidget(_app(null));
    await tester.pump();
    expect(_fillOf('Allergies'), findsNothing);
    expect(_fillOf('Adapt'), findsNothing);
  });
}
