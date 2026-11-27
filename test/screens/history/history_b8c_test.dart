// B8c (F3 Task C): the month card, the bars, the market chips and the
// re-add on A's building blocks (AvoBarChart, numberXL and chart colour
// tokens, AppFilterChip.trailing, ItemRepository.addItemsSkippingOpen).
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shoply/core/design/design.dart';
import 'package:shoply/presentation/screens/history/widgets/store_choice_chips.dart';
import 'package:shoply/presentation/widgets/design/bar_chart.dart';
import 'package:shoply/presentation/widgets/design/filter_chip.dart';
import 'package:shoply/presentation/widgets/design/rolling_number.dart';
import 'package:shoply/presentation/widgets/home_sections/home_history.dart';

import 'history_test_harness.dart';

void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  final trips = [
    histTrip('t1', histNow.subtract(const Duration(hours: 2)), cost: 42.80),
    histTrip('t2', DateTime(2026, 10, 20, 10), cost: 23.10),
    histTrip('t3', DateTime(2026, 9, 15, 10), cost: 31.00),
    histTrip('t4', DateTime(2026, 8, 12, 10), cost: 18.50),
  ];

  AvoBarChart chart(WidgetTester tester) =>
      tester.widget<AvoBarChart>(find.byType(AvoBarChart));

  group('V4 month card on AvoBarChart', () {
    testWidgets('the bars are an AvoBarChart that picks the month', (
      tester,
    ) async {
      final world = HistoryWorld(prefs: prefs, trips: trips, pro: true);
      await pumpHistory(tester, '/history', await world.overrides());
      expect(chart(tester).selectedIndex, 5);
      expect(chart(tester).onSelected, isNotNull);
      // The running month says "bisher" under its axis label.
      expect(chart(tester).entries.last.secondaryLabel, 'bisher');
      expect(chart(tester).entries.first.secondaryLabel, isNull);

      final bars = tester.getRect(find.byType(AvoBarChart));
      await tester.tapAt(
        Offset(bars.left + bars.width * 4.5 / 6, bars.center.dy),
      );
      await tester.pumpAndSettle();
      expect(chart(tester).selectedIndex, 4);
      expect(find.text('November, bisher'), findsNothing);
    });

    testWidgets('the big number is numberXL', (tester) async {
      final world = HistoryWorld(prefs: prefs, trips: trips, pro: true);
      await pumpHistory(tester, '/history', await world.overrides());
      final number = find.byType(RollingNumber).first;
      final style = tester.widget<RollingNumber>(number).style!;
      final expected = tester
          .element(number)
          .text(AvoTextStyle.numberXL);
      expect(style.fontSize, expected.fontSize);
      expect(style.fontWeight, FontWeight.w700);
      expect(style.fontFamily, expected.fontFamily);
    });
  });

  group('Home V9/V10 tokens', () {
    Future<void> pumpHome(WidgetTester tester) async {
      final world = HistoryWorld(prefs: prefs, trips: trips);
      await tester.pumpWidget(
        ProviderScope(
          overrides: await world.overrides(),
          child: MaterialApp(
            locale: const Locale('de'),
            supportedLocales: const [Locale('de'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: const SingleChildScrollView(
              child: Column(children: [HomeMonthCard(), HomeSpendingComparison()]),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('the spending bars highlight the running month, no picker', (
      tester,
    ) async {
      await pumpHome(tester);
      final c = chart(tester);
      expect(c.highlightIndex, 5);
      expect(c.onSelected, isNull);
      expect(c.selectedIndex, isNull);
      expect(c.entries.last.secondaryLabel, 'bisher');
      // Whole euros on Home.
      expect(c.formatValue(212), isNot(contains(',')));
    });

    testWidgets('the month card uses the monthCardGradient token', (
      tester,
    ) async {
      await pumpHome(tester);
      final card = find.ancestor(
        of: find.textContaining('Dein November'),
        matching: find.byType(DecoratedBox),
      );
      final colors = tester.element(card.first).colors;
      final gradients = [
        for (final e in tester.widgetList<DecoratedBox>(card))
          if ((e.decoration as BoxDecoration).gradient != null)
            (e.decoration as BoxDecoration).gradient,
      ];
      expect(gradients, contains(colors.monthCardGradient));
    });
  });

  group('V1 "Anderer Markt …"', () {
    testWidgets('only the other-store chip has the trailing chevron', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('de'),
          supportedLocales: const [Locale('de'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Material(
            child: StoreChoiceChips(
              entries: const [StoreChoiceEntry('rewe')],
              selected: null,
              onChanged: (_) {},
              onOther: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final other = tester.widget<AppFilterChip>(
        find.byKey(const ValueKey('other')),
      );
      expect(other.trailing, isNotNull);
      expect(other.label, 'Anderer Markt …');
      final rewe = tester.widget<AppFilterChip>(
        find.byKey(const ValueKey('rewe')).evaluate().isEmpty
            ? find.byType(AppFilterChip).first
            : find.descendant(
                of: find.byKey(const ValueKey('rewe')),
                matching: find.byType(AppFilterChip),
              ),
      );
      expect(rewe.trailing, isNull);
    });
  });

  group('V5 re-add on addItemsSkippingOpen', () {
    testWidgets('an item that stands open on the server is not added again, '
        'the toast counts what was added, undo takes back that batch', (
      tester,
    ) async {
      final world = HistoryWorld(
        prefs: prefs,
        trips: trips,
        lists: [histList('l1', 'Wocheneinkauf')],
      );
      world.repo.openOnServer = {'milch'};
      await pumpHistory(tester, '/history/t1', await world.overrides());
      await tester.tap(find.text('Alle wieder auf die Liste'));
      await tester.pumpAndSettle();
      expect(world.repo.added.single.$1, 'l1');
      expect([for (final i in world.repo.added.single.$2) i.name], ['Brot']);
      expect(find.text('1 Artikel auf Wocheneinkauf'), findsOneWidget);
      await tester.tap(find.text('Widerrufen'));
      await tester.pumpAndSettle();
      expect(world.repo.undone, ['tok1']);
    });

    testWidgets('everything open already (late): says so, nothing to undo', (
      tester,
    ) async {
      final world = HistoryWorld(
        prefs: prefs,
        trips: trips,
        lists: [histList('l1', 'Wocheneinkauf')],
      );
      world.repo.openOnServer = {'milch', 'brot'};
      await pumpHistory(tester, '/history/t1', await world.overrides());
      await tester.tap(find.text('Alle wieder auf die Liste'));
      await tester.pumpAndSettle();
      expect(world.repo.added.single.$2, isEmpty);
      expect(find.text('Alles steht schon auf Wocheneinkauf.'), findsWidgets);
      expect(find.text('Widerrufen'), findsNothing);
      expect(world.repo.undone, isEmpty);
    });
  });
}
