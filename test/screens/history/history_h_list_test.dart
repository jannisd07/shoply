// Audit fix H (F3), audit-ios P1-4, P2-4, P3-7: V4 builds its months lazily,
// scrubbing the bars rebuilds only the month card, a deleted trip shrinks
// away, and the next page shows a placeholder row while it loads. Also
// SpringRows, the keyed rows that grow and shrink.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shoply/data/models/shopping_history.dart';
import 'package:shoply/presentation/screens/history/widgets/savings_line.dart';
import 'package:shoply/presentation/screens/history/widgets/trip_row.dart';
import 'package:shoply/presentation/widgets/design/bar_chart.dart';
import 'package:shoply/presentation/widgets/design/skeleton.dart';

import '../../data/services/shopping_history_service_test.dart'
    show FakeTripBackend;
import 'history_test_harness.dart';

/// 3 trips in each of the last 12 months: 36, more than one page.
List<ShoppingHistory> _year() => [
  for (var m = 0; m < 12; m++)
    for (var d = 0; d < 3; d++)
      histTrip(
        'y$m-$d',
        DateTime(2026, 11 - m, 8 - 2 * d, 10),
        cost: 20.0 + m + d,
      ),
];

/// The first page answers; the next one never does (it is "on its way").
class _StuckPageBackend extends FakeTripBackend {
  @override
  Future<List<ShoppingHistory>> fetchTrips({int? limit, DateTime? before}) {
    if (before != null) return Completer<List<ShoppingHistory>>().future;
    return super.fetchTrips(limit: limit, before: before);
  }
}

class _StuckPageWorld extends HistoryWorld {
  _StuckPageWorld({required super.prefs, super.trips});

  // The harness has no hook for this backend; a subclass field it is.
  @override
  // ignore: overridden_fields
  late final FakeTripBackend tripBackend = _StuckPageBackend();
}

void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  final trips = [
    histTrip('t1', histNow.subtract(const Duration(hours: 2)), cost: 42.80),
    histTrip('t2', DateTime(2026, 11, 4, 18), cost: 23.10, chain: 'rewe'),
    histTrip('t3', DateTime(2026, 10, 20, 10), cost: 31.00),
  ];

  testWidgets('P1-4: a month far down is built only when it scrolls in', (
    tester,
  ) async {
    final world = HistoryWorld(prefs: prefs, trips: _year());
    await pumpHistory(tester, '/history', await world.overrides());
    expect(find.text('NOVEMBER'), findsOneWidget);
    // December 2025 is eleven months below: not built yet.
    expect(
      find.textContaining('DEZEMBER', skipOffstage: false),
      findsNothing,
    );
    await tester.scrollUntilVisible(
      find.textContaining('DEZEMBER'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('DEZEMBER'), findsOneWidget);
  });

  testWidgets('P1-4: picking a month rebuilds the card, never the rows', (
    tester,
  ) async {
    final world = HistoryWorld(prefs: prefs, trips: trips, pro: true);
    await pumpHistory(tester, '/history', await world.overrides());
    final before = tester.widget<TripRow>(find.byType(TripRow).first);
    final bars = tester.getRect(find.byType(AvoBarChart));
    await tester.tapAt(Offset(bars.left + bars.width * 4.5 / 6, bars.center.dy));
    await tester.pumpAndSettle();
    expect(
      tester.widget<AvoBarChart>(find.byType(AvoBarChart)).selectedIndex,
      4,
    );
    final after = tester.widget<TripRow>(find.byType(TripRow).first);
    expect(identical(before, after), isTrue);
  });

  testWidgets('P2-4: a deleted trip shrinks away instead of vanishing', (
    tester,
  ) async {
    final world = HistoryWorld(
      prefs: prefs,
      trips: trips,
      lists: [histList('l1', 'Wocheneinkauf', shared: false)],
    );
    await pumpHistory(tester, '/history', await world.overrides());
    final row = find.text('42,80 €');
    // Every row sits in an IgnorePointer of SpringRows; only a leaving one
    // ignores touches.
    final ignoring = find.ancestor(
      of: row,
      matching: find.byWidgetPredicate((w) => w is IgnorePointer && w.ignoring),
    );
    expect(ignoring, findsNothing);
    await tester.longPress(row);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Löschen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Einkauf löschen'));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    // Still there while it shrinks, and no longer touchable.
    expect(row, findsOneWidget);
    expect(ignoring, findsOneWidget);
    await tester.pumpAndSettle();
    expect(world.tripBackend.deleted, ['t1']);
    expect(find.text('42,80 €'), findsNothing);
    expect(find.text('REWE'), findsOneWidget);
  });

  testWidgets('P3-7: one placeholder row while the next page loads', (
    tester,
  ) async {
    final world = _StuckPageWorld(prefs: prefs, trips: _year());
    await pumpHistory(tester, '/history', await world.overrides());
    expect(find.byType(SkeletonSection), findsNothing);
    // Scroll to the end: the next page is asked for and does not come.
    for (var i = 0; i < 30; i++) {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -600));
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.byType(SkeletonSection, skipOffstage: false),
      findsOneWidget,
    );
    expect(find.text('Das sind alle deine Einkäufe.'), findsNothing);
  });

  group('SpringRows', () {
    Widget rows(List<String> ids) => Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topCenter,
        child: SpringRows(
          rows: [
            for (final id in ids)
              SpringRow(id, SizedBox(height: 50, child: Text(id))),
          ],
        ),
      ),
    );

    double heightOf(WidgetTester tester) =>
        tester.getSize(find.byType(SpringRows)).height;

    testWidgets('a removed row shrinks at its place, then leaves', (tester) async {
      await tester.pumpWidget(rows(['a', 'b', 'c']));
      final full = heightOf(tester);
      await tester.pumpWidget(rows(['a', 'c']));
      // The first frame starts the spring, the second is 60 ms in.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.text('b'), findsOneWidget);
      // Between a and c, smaller than before.
      expect(tester.getTopLeft(find.text('b')).dy, greaterThan(tester.getTopLeft(find.text('a')).dy));
      expect(tester.getTopLeft(find.text('c')).dy, greaterThan(tester.getTopLeft(find.text('b')).dy));
      expect(heightOf(tester), lessThan(full));
      await tester.pumpAndSettle();
      expect(find.text('b'), findsNothing);
    });

    testWidgets('an added row grows in; the first build does not animate', (
      tester,
    ) async {
      await tester.pumpWidget(rows(['a']));
      final one = heightOf(tester);
      await tester.pumpWidget(rows(['a', 'b']));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.text('b'), findsOneWidget);
      expect(heightOf(tester), lessThan(2 * one));
      await tester.pumpAndSettle();
      expect(heightOf(tester), greaterThan(2 * one));
    });

    testWidgets('a row that comes back while leaving grows again', (tester) async {
      await tester.pumpWidget(rows(['a', 'b']));
      await tester.pumpWidget(rows(['a']));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pumpWidget(rows(['a', 'b']));
      await tester.pumpAndSettle();
      expect(find.text('b'), findsOneWidget);
    });

    testWidgets('Reduce Motion: a fade at full height', (tester) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: rows(['a', 'b']),
        ),
      );
      final full = heightOf(tester);
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: rows(['a']),
        ),
      );
      await tester.pump(const Duration(milliseconds: 60));
      expect(heightOf(tester), full);
      await tester.pumpAndSettle();
      expect(find.text('b'), findsNothing);
    });
  });
}
