// Audit fix H (F3): tappable history rows show the iOS pressed fill
// (audit-ios P1-3), TripRow places its amount without measuring text in
// build (P1-4), a failed trip says how to retry (audit-mother P2-3), and
// "Erledigt" unfolds on a spring (P2-5).
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shoply/data/models/shopping_history.dart';
import 'package:shoply/data/services/shopping_history_service.dart';
import 'package:shoply/presentation/screens/history/widgets/trip_row.dart';
import 'package:shoply/presentation/state/auth_provider.dart';
import 'package:shoply/presentation/state/history_view_provider.dart';
import 'package:shoply/presentation/state/trip_history_provider.dart';
import 'package:shoply/presentation/widgets/design/app_button.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/press_highlight.dart';
import 'package:shoply/presentation/widgets/design/row_actions.dart';
import 'package:shoply/presentation/widgets/slots/b_slots.dart';

import '../../data/services/shopping_history_service_test.dart'
    show FakeTripBackend;
import 'history_test_harness.dart';

/// The fill colour's opacity of the first [PressHighlight] in [of].
double _fillAlpha(WidgetTester tester, Finder of) {
  final fill = find.descendant(
    of: find.descendant(of: of, matching: find.byType(PressHighlight)).first,
    matching: find.byType(ColoredBox),
  );
  return tester.widget<ColoredBox>(fill.first).color.a;
}

/// A history with [failed] and [sending] trips, without the full world.
class _StatusController extends TripHistoryController {
  _StatusController(List<ShoppingHistory> trips, {Set<String> failed = const {}, Set<String> sending = const {}})
    : super(
        service: ShoppingHistoryService(backend: FakeTripBackend()),
        userId: 'me',
        now: () => histNow,
      ) {
    state = state.copyWith(trips: trips, failed: failed, sending: sending);
  }
}

Future<void> _pumpRow(
  WidgetTester tester,
  Widget row, {
  required List<ShoppingHistory> trips,
  Set<String> failed = const {},
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        historyClockProvider.overrideWithValue(() => histNow),
        authUserIdProvider.overrideWithValue('me'),
        tripHistoryProvider.overrideWith(
          (ref) => _StatusController(trips, failed: failed),
        ),
        tripSavingsCentsProvider.overrideWith((ref, id) => null),
        tripDebtProvider.overrideWith((ref, id) => null),
      ],
      child: MaterialApp(
        locale: const Locale('de'),
        supportedLocales: const [Locale('de'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(body: Center(child: row)),
      ),
    ),
  );
  await tester.pump();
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
  ];

  group('P1-3 pressed fill', () {
    testWidgets('V4: every trip row fills inside its RowActions while pressed', (
      tester,
    ) async {
      final world = HistoryWorld(prefs: prefs, trips: trips);
      await pumpHistory(tester, '/history', await world.overrides());
      final rows = find.byType(TripRow);
      expect(rows, findsNWidgets(2));
      expect(
        find.descendant(
          of: find.descendant(of: rows.first, matching: find.byType(RowActions)),
          matching: find.byType(PressHighlight),
        ),
        findsOneWidget,
      );
      expect(_fillAlpha(tester, rows.first), 0);

      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Lidl')),
      );
      // Past the press delay a scroll view gives a tap (100 ms).
      await tester.pump(const Duration(milliseconds: 150));
      expect(_fillAlpha(tester, rows.first), greaterThan(0));
      await gesture.cancel();
      await tester.pumpAndSettle();
      // The spring lands within its tolerance.
      expect(_fillAlpha(tester, rows.first), lessThan(0.01));
    });

    testWidgets('V4: a tap still opens the trip', (tester) async {
      final world = HistoryWorld(prefs: prefs, trips: trips);
      await pumpHistory(tester, '/history', await world.overrides());
      await tester.tap(find.text('Lidl'));
      await tester.pumpAndSettle();
      expect(find.text('Eingekauft von dir'), findsOneWidget);
    });

    testWidgets('Home "Letzte Einkäufe": the compact row has the fill too', (
      tester,
    ) async {
      final world = HistoryWorld(prefs: prefs, trips: trips);
      await tester.pumpWidget(
        ProviderScope(
          overrides: await world.overrides(),
          child: const MaterialApp(
            locale: Locale('de'),
            supportedLocales: [Locale('de'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: SingleChildScrollView(child: HomeRecentTrips()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final rows = find.byType(TripRow);
      expect(rows, findsNWidgets(2));
      expect(
        find.descendant(of: rows.first, matching: find.byType(PressHighlight)),
        findsOneWidget,
      );
    });

    testWidgets('V8: balance rows and "Erledigt" fill; "Erledigt" unfolds', (
      tester,
    ) async {
      final world = HistoryWorld(
        prefs: prefs,
        trips: trips,
        shares: [histShare('s1'), histShare('s4', name: 'Tom', paid: true)],
      );
      await pumpHistory(tester, '/splits', await world.overrides());
      // One open row and the "Erledigt" row.
      expect(find.byType(PressHighlight), findsNWidgets(2));
      expect(find.text('Tom'), findsNothing);

      final chevron = find.descendant(
        of: find.ancestor(
          of: find.text('Erledigt (1)'),
          matching: find.byType(PressHighlight),
        ),
        matching: find.byType(RotationTransition),
      );
      await tester.tap(find.text('Erledigt (1)'));
      // The first frame starts the springs, the second is 50 ms in.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      // On its way: the group grows from the top.
      expect(find.text('Tom'), findsOneWidget);
      final turns = tester.widget<RotationTransition>(chevron);
      expect(turns.turns.value, inExclusiveRange(0, 0.5));
      await tester.pumpAndSettle();
      expect(turns.turns.value, closeTo(0.5, 0.01));
      expect(find.byType(PressHighlight), findsNWidgets(3));
    });

    testWidgets('V5: "Kosten teilen" fills and opens V7; the list circle shrinks', (
      tester,
    ) async {
      final world = HistoryWorld(
        prefs: prefs,
        trips: trips,
        lists: [histList('l1', 'Wocheneinkauf'), histList('l2', 'Grillabend')],
      );
      await pumpHistory(tester, '/history/t1', await world.overrides());
      expect(
        find.ancestor(
          of: find.text('Kosten teilen'),
          matching: find.byType(PressHighlight),
        ),
        findsOneWidget,
      );
      expect(
        find.ancestor(
          of: find.byWidgetPredicate(
            (w) => w is AvoIcon && w.icon == AvoIcons.chevronDown,
          ),
          matching: find.byType(PressableScale),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Kosten teilen'));
      await tester.pumpAndSettle();
      expect(find.text('WER TEILT?'), findsOneWidget);
    });
  });

  group('P1-4 TripRowLayout', () {
    const main = Key('main');
    const a = Key('a');
    const b = Key('b');

    Future<void> pumpLayout(
      WidgetTester tester, {
      required double width,
      bool stacked = false,
      TextDirection direction = TextDirection.ltr,
    }) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: direction,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: TripRowLayout(
                stacked: stacked,
                lines: const [
                  SizedBox(key: a, width: 100, height: 20),
                  SizedBox(key: b, width: 60, height: 10),
                ],
                child: const SizedBox(key: main, width: 1000, height: 40),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('beside while the widest line takes at most 45 %', (tester) async {
      await pumpLayout(tester, width: 300);
      expect(tester.getSize(find.byKey(main)).width, 300 - 8 - 100);
      expect(tester.getTopLeft(find.byKey(a)), const Offset(200, 0));
      // Each line flush with the end.
      expect(tester.getTopLeft(find.byKey(b)), const Offset(240, 20));
      expect(tester.getSize(find.byType(TripRowLayout)).height, 40);
    });

    // Below the text the lines keep the former Column's gap of 2 pt
    // (AvoSpacing.xxs): 40 + 2, then 20 and 10.
    testWidgets('below, flush with the start, when wider', (tester) async {
      await pumpLayout(tester, width: 200);
      expect(tester.getSize(find.byKey(main)).width, 200);
      expect(tester.getTopLeft(find.byKey(a)), const Offset(0, 42));
      expect(tester.getTopLeft(find.byKey(b)), const Offset(0, 62));
      expect(tester.getSize(find.byType(TripRowLayout)).height, 72);
    });

    testWidgets('always below when stacked (AX)', (tester) async {
      await pumpLayout(tester, width: 300, stacked: true);
      expect(tester.getTopLeft(find.byKey(a)), const Offset(0, 42));
    });

    testWidgets('mirrored right to left', (tester) async {
      await pumpLayout(tester, width: 300, direction: TextDirection.rtl);
      expect(tester.getTopLeft(find.byKey(main)), const Offset(108, 0));
      expect(tester.getTopLeft(find.byKey(a)), Offset.zero);
    });

    testWidgets('a real row: the amount beside the text at 440 pt', (tester) async {
      final trip = trips.first;
      await _pumpRow(
        tester,
        SizedBox(width: 440, child: TripRow(trip: trip, onTap: () {})),
        trips: [trip],
      );
      final amount = tester.getTopLeft(find.text('42,80 €'));
      final title = tester.getTopLeft(find.text('Lidl'));
      expect(amount.dy, title.dy);
      expect(amount.dx, greaterThan(title.dx));
    });
  });

  group('mother P2-3 retry in words', () {
    testWidgets('a failed trip with retry says "Zum Wiederholen tippen"', (
      tester,
    ) async {
      var retried = 0;
      final trip = trips.first;
      await _pumpRow(
        tester,
        SizedBox(
          width: 390,
          child: TripRow(trip: trip, onTap: () {}, onRetry: () => retried++),
        ),
        trips: [trip],
        failed: {trip.id},
      );
      expect(
        find.text('Nicht gespeichert. Zum Wiederholen tippen.'),
        findsOneWidget,
      );
      // Said once, not twice beside the mark.
      expect(find.text('Nicht gespeichert'), findsNothing);
      await tester.tap(find.byType(TripRow));
      await tester.pump();
      expect(retried, 1);
    });

    testWidgets('without retry (Home) the short mark stays', (tester) async {
      final trip = trips.first;
      await _pumpRow(
        tester,
        SizedBox(
          width: 390,
          child: TripRow(
            trip: trip,
            onTap: () {},
            variant: TripRowVariant.compact,
          ),
        ),
        trips: [trip],
        failed: {trip.id},
      );
      expect(find.text('Nicht gespeichert'), findsOneWidget);
      expect(find.textContaining('Zum Wiederholen'), findsNothing);
    });
  });
}
