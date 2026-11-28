// Audit fix H (F3), V5 "Einkauf-Detail":
// - audit-mother P2-4: "Erinnern" is a visible button, not only a swipe.
// - audit-mother P2-5: one article goes back on the list with a visible "+".
// - audit-ios P2-11: the articles are built lazily.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shoply/data/models/shopping_history.dart';
import 'package:shoply/presentation/widgets/design/app_button.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';

import '../offers/offer_test_harness.dart' show testItem;
import 'history_test_harness.dart';

Finder _button(String label) =>
    find.byWidgetPredicate((w) => w is AppButton && w.label == label);

final Finder _plus = find.ancestor(
  of: find.byWidgetPredicate(
    (w) => w is AvoIcon && w.icon == AvoIcons.plusCircle,
  ),
  matching: find.byType(PressableScale),
);

void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  final trip = histTrip(
    't1',
    histNow.subtract(const Duration(hours: 2)),
    cost: 42.80,
  );

  group('P2-4 "Erinnern" visible', () {
    testWidgets('an open share owed to you: "Bezahlt" and "Erinnern" buttons', (
      tester,
    ) async {
      final world = HistoryWorld(
        prefs: prefs,
        trips: [trip],
        splits: {
          't1': [
            histSplit('a', user: 'me', name: 'Jannis', cents: 1428, paid: true),
            histSplit('b', user: 'lena', name: 'Lena', cents: 1426, position: 1),
            histSplit('c', user: 'tom', name: 'Tom', cents: 1426, position: 2, paid: true),
          ],
        },
      );
      await pumpHistory(tester, '/history/t1', await world.overrides());
      // Only Lena is open: one of each, the paid row Tom has none.
      expect(_button('Bezahlt'), findsOneWidget);
      expect(_button('Erinnern'), findsOneWidget);
      // Both under Lena's name, the amount stays beside it.
      final name = tester.getTopLeft(find.text('Lena'));
      expect(tester.getTopLeft(_button('Erinnern')).dy, greaterThan(name.dy));
    });

    testWidgets('a share you owe: "Zurückgezahlt" only, no "Erinnern"', (
      tester,
    ) async {
      final theirs = histTrip(
        't1',
        histNow.subtract(const Duration(hours: 2)),
        cost: 42.80,
        user: 'lena',
        byName: 'Lena',
      );
      final world = HistoryWorld(
        prefs: prefs,
        trips: [theirs],
        splits: {
          't1': [
            histSplit('a', user: 'lena', name: 'Lena', cents: 2140, paid: true),
            histSplit('b', user: 'me', name: 'Jannis', cents: 2140, position: 1),
          ],
        },
      );
      await pumpHistory(tester, '/history/t1', await world.overrides());
      expect(_button('Zurückgezahlt'), findsOneWidget);
      expect(_button('Erinnern'), findsNothing);
    });
  });

  group('P2-5 "+" per article', () {
    testWidgets('a "+" adds just that article; none when it is on the list', (
      tester,
    ) async {
      final world = HistoryWorld(
        prefs: prefs,
        trips: [trip],
        splitModule: false,
        lists: [histList('l1', 'Wocheneinkauf')],
        open: [testItem('o', 'Milch')],
      );
      await pumpHistory(tester, '/history/t1', await world.overrides());
      await tester.scrollUntilVisible(find.text('Brot'), 200);
      await tester.pumpAndSettle();
      // Milch is open on the list already: only Brot has one.
      expect(_plus, findsOneWidget);
      await tester.tap(_plus);
      await tester.pumpAndSettle();
      expect(world.repo.added.single.$1, 'l1');
      expect([for (final i in world.repo.added.single.$2) i.name], ['Brot']);
      expect(find.text('Brot auf Wocheneinkauf'), findsOneWidget);
    });
  });

  testWidgets('P2-11: many articles come lazily', (tester) async {
    final big = histTrip(
      't1',
      histNow.subtract(const Duration(hours: 2)),
      cost: 99,
      items: 60,
      lines: [
        for (var i = 0; i < 60; i++)
          ShoppingHistoryItem(id: 'i$i', historyId: 't1', name: 'Artikel $i'),
      ],
    );
    final world = HistoryWorld(
      prefs: prefs,
      trips: [big],
      splitModule: false,
      lists: [histList('l1', 'Wocheneinkauf')],
    );
    await pumpHistory(tester, '/history/t1', await world.overrides());
    expect(find.text('ARTIKEL'), findsOneWidget);
    expect(find.text('Artikel 59', skipOffstage: false), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Artikel 59'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Artikel 59'), findsOneWidget);
  });
}
