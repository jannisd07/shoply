// G10: V5 Einkauf-Detail, V6 Betrag and V7 Kosten teilen when the trip or
// its split cannot be read (offline, server error). Not read is not gone:
// a status row with "Erneut versuchen" in the screen's frame, never "Dieser
// Einkauf wurde gelöscht." and never a jump back to the history. V7 without
// its split offers no saving, so shares on the server are never overwritten.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shoply/data/models/expense_split.dart';
import 'package:shoply/presentation/screens/history/history_actions.dart';
import 'package:shoply/presentation/state/expense_split_provider.dart';
import 'package:shoply/presentation/state/trip_history_provider.dart';
import 'package:shoply/presentation/widgets/design/status_row.dart';

import 'history_test_harness.dart';

const _notLoaded = 'Das lässt sich gerade nicht laden.';
const _retry = 'Erneut versuchen';
const _gone = 'Dieser Einkauf wurde gelöscht.';

void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  final t1 = histTrip(
    't1',
    histNow.subtract(const Duration(hours: 2)),
    cost: 42.80,
  );
  // Not in the local history, so the screens read it from the server.
  final far = histTrip('far', DateTime(2026, 10, 2, 18), cost: 18.40);

  /// The server read of [far]: fails while [failing] says so, then answers
  /// as the real provider does (into the local history). Counts the reads.
  Override lookup(List<String> reads, bool Function() failing) =>
      tripLookupProvider.overrideWith((ref, id) async {
        reads.add(id);
        // Like the real read: the answer comes after a gap, never while
        // the screen is building.
        await Future<void>.value();
        if (failing()) throw Exception('offline');
        ref.read(tripHistoryProvider.notifier).upsert(far);
        return far;
      });

  String location(GoRouter router) =>
      router.routerDelegate.currentConfiguration.uri.toString();

  for (final path in [
    '/history/far',
    '/history/far/amount',
    '/history/far/split',
  ]) {
    group(path, () {
      testWidgets('not read: status row with retry, no "gelöscht", stays', (
        tester,
      ) async {
        final reads = <String>[];
        var failing = true;
        final world = HistoryWorld(prefs: prefs, trips: [t1]);
        final router = await pumpHistory(tester, path, [
          ...await world.overrides(),
          lookup(reads, () => failing),
        ]);
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.text(_notLoaded), findsOneWidget);
        expect(find.text(_retry), findsOneWidget);
        expect(
          tester.widget<StatusRow>(find.byType(StatusRow)).kind,
          StatusKind.sectionError,
        );
        expect(find.text(_gone), findsNothing);
        expect(location(router), path);
        expect(reads, ['far']);

        // Retry while still failing: read again, same row, still here.
        await tester.tap(find.text(_retry));
        await tester.pumpAndSettle();
        expect(reads, ['far', 'far']);
        expect(find.text(_notLoaded), findsOneWidget);
        expect(location(router), path);

        // Back online: the trip appears.
        failing = false;
        await tester.tap(find.text(_retry));
        await tester.pumpAndSettle();
        expect(reads, hasLength(3));
        expect(find.text(_notLoaded), findsNothing);
        expect(find.text(_gone), findsNothing);
        expect(location(router), path);
        expect(
          find.text(switch (path) {
            '/history/far' => 'Wocheneinkauf',
            '/history/far/amount' => 'Gesamtbetrag',
            _ => 'Person hinzufügen',
          }),
          findsWidgets,
        );
      });

      testWidgets('offline: the row shows the offline symbol', (tester) async {
        final world = HistoryWorld(prefs: prefs, trips: [t1], offline: true);
        await pumpHistory(tester, path, [
          ...await world.overrides(),
          lookup(<String>[], () => true),
        ]);
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          tester.widget<StatusRow>(find.byType(StatusRow)).kind,
          StatusKind.offline,
        );
        expect(find.text(_retry), findsOneWidget);
        expect(find.text(_gone), findsNothing);
      });
    });
  }

  group('V7 without its split', () {
    testWidgets('no empty editor, no saving; retry reads the split again', (
      tester,
    ) async {
      final reads = <String>[];
      var failing = true;
      final world = HistoryWorld(prefs: prefs, trips: [t1]);
      final router = await pumpHistory(tester, '/history/t1/split', [
        ...await world.overrides(),
        tripSplitsProvider.overrideWith((ref, id) async {
          reads.add(id);
          if (failing) throw Exception('offline');
          return <ExpenseSplit>[
            histSplit('a', user: 'me', name: 'Jannis', cents: 2140),
            histSplit(
              'b',
              user: 'lena',
              name: 'Lena',
              cents: 2140,
              position: 1,
            ),
          ];
        }),
      ]);

      expect(find.text(_notLoaded), findsOneWidget);
      expect(find.text(_retry), findsOneWidget);
      expect(find.text('Aufteilung speichern'), findsNothing);
      expect(find.text('Person hinzufügen'), findsNothing);
      expect(location(router), '/history/t1/split');
      expect(reads, ['t1']);

      failing = false;
      await tester.tap(find.text(_retry));
      await tester.pumpAndSettle();
      expect(reads, ['t1', 't1']);
      expect(find.text(_notLoaded), findsNothing);
      expect(find.text('Aufteilung speichern'), findsOneWidget);
      expect(find.text('Lena'), findsWidgets);
    });
  });
}
