// O1 (audit-ios P3-1, P1-3, P1-2): an offer row fills edge to edge while
// pressed and springs back (PressHighlight), the plus keeps its own press
// and does not highlight the row, the row with a plus keeps its height, and
// the savings card swipes through SwipeActions, also under Reduce Motion.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:shoply/core/design/design.dart';
import 'package:shoply/presentation/screens/offers/widgets/offer_row.dart';
import 'package:shoply/presentation/screens/offers/widgets/offer_summary_card.dart';
import 'package:shoply/presentation/widgets/design/inset_section.dart';
import 'package:shoply/presentation/widgets/design/press_highlight.dart';
import 'package:shoply/presentation/widgets/design/swipe_actions.dart';

import 'offer_test_harness.dart';

Finder _fill() => find.descendant(
  of: find.byType(PressHighlight),
  matching: find.byType(ColoredBox),
);

double _fillAlpha(WidgetTester tester) =>
    tester.widget<ColoredBox>(_fill().first).color.a;

void main() {
  testWidgets('pressing fills the row at once, release springs it back', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    var taps = 0;
    var adds = 0;
    await pumpOffers(
      tester,
      InsetSection(
        children: [
          OfferRow(
            title: 'Weidemilch 3,8 %',
            lines: const ['1 l · 0,99 €/l'],
            price: '0,99 €',
            semanticLabel: 'Weidemilch',
            onTap: () => taps++,
            onAdd: (_) => adds++,
            addLabel: 'Weidemilch auf die Liste',
          ),
        ],
      ),
    );
    expect(find.byType(PressHighlight), findsOneWidget);
    expect(_fillAlpha(tester), 0);

    final press = await tester.startGesture(
      tester.getCenter(find.text('Weidemilch 3,8 %')),
    );
    await tester.pump(const Duration(milliseconds: 150));
    expect(_fillAlpha(tester), greaterThan(0), reason: 'pressed fill');
    await press.up();
    await tester.pump(const Duration(milliseconds: 50));
    final mid = _fillAlpha(tester);
    expect(mid, greaterThan(0), reason: 'springs back, not off at once');
    await tester.pumpAndSettle();
    expect(_fillAlpha(tester), closeTo(0, 0.001));
    expect(taps, 1);

    // The plus: its own action, the row stays unpressed.
    final plus = await tester.startGesture(
      tester.getCenter(find.bySemanticsLabel('Weidemilch auf die Liste')),
    );
    await tester.pump(const Duration(milliseconds: 150));
    expect(
      _fillAlpha(tester),
      closeTo(0, 0.001),
      reason: 'the plus does not press the row',
    );
    await plus.up();
    await tester.pumpAndSettle();
    expect(adds, 1);
    expect(taps, 1);
    handle.dispose();
  });

  testWidgets('the fill covers the whole row, also under the plus', (
    tester,
  ) async {
    await pumpOffers(
      tester,
      SizedBox(
        width: 390,
        child: OfferRow(
          title: 'Weidemilch',
          price: '0,99 €',
          semanticLabel: 'Weidemilch',
          onTap: () {},
          onAdd: (_) {},
          addLabel: 'Auf die Liste',
        ),
      ),
    );
    final row = tester.getRect(find.byType(OfferRow));
    final fill = tester.getRect(find.byType(PressHighlight));
    expect(fill.left, row.left);
    expect(fill.right, row.right, reason: 'edge to edge');
  });

  testWidgets('with a plus a compact row is at least 60 pt, as before', (
    tester,
  ) async {
    await pumpOffers(
      tester,
      SizedBox(
        width: 390,
        child: OfferRow(
          compact: true,
          title: 'Milch',
          price: '0,99 €',
          semanticLabel: 'Milch',
          onTap: () {},
          onAdd: (_) {},
          addLabel: 'Auf die Liste',
        ),
      ),
    );
    expect(
      tester.getSize(find.byType(OfferRow)).height,
      greaterThanOrEqualTo(AvoSizes.hitTarget + 16),
    );
  });

  testWidgets('a row without a tap has no highlight but keeps a long press', (
    tester,
  ) async {
    var longPresses = 0;
    await pumpOffers(
      tester,
      SizedBox(
        width: 390,
        child: OfferRow(
          title: 'Milch',
          price: '0,99 €',
          semanticLabel: 'Milch',
          onLongPress: () => longPresses++,
          longPressLabel: 'Angebot ansehen',
        ),
      ),
    );
    expect(find.byType(PressHighlight), findsNothing);
    await tester.longPress(find.text('Milch'));
    expect(longPresses, 1);
  });

  group('savings card swipe (audit-ios P1-2)', () {
    for (final reduce in [false, true]) {
      testWidgets(
        'swipe to the start hides it${reduce ? ', Reduce Motion' : ''}',
        (tester) async {
          if (reduce) {
            tester.platformDispatcher.accessibilityFeaturesTestValue =
                const FakeAccessibilityFeatures(disableAnimations: true);
            addTearDown(
              tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
            );
          }
          var hidden = 0;
          await pumpOffers(
            tester,
            SizedBox(
              width: 358,
              child: OfferSummaryCard(
                head: '4 von 11 Artikeln diese Woche bei Lidl im Angebot',
                detail: 'ca. 3,20 € gespart',
                semanticLabel: 'Satz',
                onHideWeek: () => hidden++,
              ),
            ),
          );
          expect(find.byType(Dismissible), findsNothing);
          expect(find.byType(SwipeActions), findsOneWidget);
          await tester.timedDrag(
            find.textContaining('4 von 11'),
            const Offset(-100, 0),
            const Duration(seconds: 1),
          );
          await tester.pumpAndSettle();
          expect(find.text('Diese Woche ausblenden'), findsOneWidget);
          await tester.tap(find.text('Diese Woche ausblenden'));
          await tester.pumpAndSettle();
          expect(hidden, 1);
        },
      );
    }

    testWidgets('the still card has no swipe', (tester) async {
      await pumpOffers(
        tester,
        const SizedBox(
          width: 358,
          child: OfferSummaryCard(
            head: '4 von 11 Artikeln diese Woche bei Lidl im Angebot',
            detail: 'in deiner Region',
            semanticLabel: 'Satz',
          ),
        ),
      );
      expect(find.byType(SwipeActions), findsNothing);
    });
  });
}
