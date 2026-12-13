// Audit fix H (F3): history actions.
// - audit-mother P2-1: "Alle wieder auf die Liste" with everything open says so.
// - audit-mother P3-15: a failed re-add says it was not added.
// - audit-ios P2-1: a starting swipe or long press reads the split ahead of
//   "Löschen"; a plain touch, a scroll or offline reads nothing.
// - audit-ios P2-6: "Bezahlt" shows its toast before the server answers; a
//   failure replaces it; the newest tap decides the row.
import 'dart:async';

import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shoply/core/localization/translations/common.dart';
import 'package:shoply/data/repositories/item_repository.dart';
import 'package:shoply/presentation/screens/history/widgets/trip_row.dart';
import 'package:shoply/presentation/state/expense_split_provider.dart';

import '../../data/services/expense_split_service_test.dart'
    show FakeSplitBackend;
import '../offers/offer_test_harness.dart' show testItem;
import 'history_test_harness.dart';

/// Every re-add fails (offline).
class _FailingRepo extends FakeItemRepo {
  @override
  Future<AddItemsResult> addItemsSkippingOpen(
    String listId,
    List<NewItem> items,
  ) async => throw Exception('offline');
}

class _FailingRepoWorld extends HistoryWorld {
  _FailingRepoWorld({required super.prefs, super.trips, super.lists});

  // The harness has no hook for this backend; a subclass field it is.
  @override
  // ignore: overridden_fields
  final FakeItemRepo repo = _FailingRepo();
}

/// "Bezahlt" waits for [gate]; then fails when [fail].
class _SlowSplitBackend extends FakeSplitBackend {
  final gate = Completer<void>();
  bool fail = false;

  @override
  Future<Map<String, dynamic>> updatePaid(String splitId, bool isPaid) async {
    await gate.future;
    if (fail) throw Exception('offline');
    return super.updatePaid(splitId, isPaid);
  }
}

/// The first save waits for [firstGate] and is then refused; every later
/// one is saved at once. [calls] records what was sent.
class _RaceSplitBackend extends FakeSplitBackend {
  final firstGate = Completer<void>();
  final calls = <bool>[];

  @override
  Future<Map<String, dynamic>> updatePaid(String splitId, bool isPaid) async {
    calls.add(isPaid);
    if (calls.length == 1) {
      await firstGate.future;
      throw Exception('offline');
    }
    return super.updatePaid(splitId, isPaid);
  }
}

class _SlowSplitWorld extends HistoryWorld {
  _SlowSplitWorld({
    required super.prefs,
    super.trips,
    super.shares,
    super.splits,
    bool race = false,
  }) : splitBackend = race ? _RaceSplitBackend() : _SlowSplitBackend();

  // The harness has no hook for this backend; a subclass field it is.
  @override
  // ignore: overridden_fields
  final FakeSplitBackend splitBackend;

  _SlowSplitBackend get slow => splitBackend as _SlowSplitBackend;
  _RaceSplitBackend get racing => splitBackend as _RaceSplitBackend;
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

  testWidgets('P2-1: re-add with everything open says so, adds nothing', (
    tester,
  ) async {
    final world = HistoryWorld(
      prefs: prefs,
      trips: trips,
      lists: [histList('l1', 'Wocheneinkauf')],
      open: [testItem('o1', 'Milch'), testItem('o2', 'Brot')],
    );
    await pumpHistory(tester, '/history', await world.overrides());
    await tester.longPress(find.text('42,80 €'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alle wieder auf die Liste'));
    await tester.pumpAndSettle();
    expect(find.text('Alles steht schon auf Wocheneinkauf.'), findsOneWidget);
    expect(world.repo.added, isEmpty);
  });

  testWidgets('P3-15: a failed re-add says it was not added', (tester) async {
    final world = _FailingRepoWorld(
      prefs: prefs,
      trips: trips,
      lists: [histList('l1', 'Wocheneinkauf')],
    );
    await pumpHistory(tester, '/history/t1', await world.overrides());
    await tester.tap(find.text('Alle wieder auf die Liste'));
    await tester.pumpAndSettle();
    expect(
      find.text('Konnte nicht auf die Liste gesetzt werden.'),
      findsOneWidget,
    );
  });

  group('iOS P2-1 the split is read only when a swipe or long press starts', () {
    HistoryWorld world({bool offline = false}) => HistoryWorld(
      prefs: prefs,
      trips: trips,
      offline: offline,
      lists: [histList('l1', 'Wocheneinkauf', shared: false)],
      splits: {
        't1': [
          histSplit('a', user: 'me', name: 'Jannis', cents: 2140, paid: true),
          histSplit('b', user: 'lena', name: 'Lena', cents: 2140, position: 1, paid: true),
        ],
      },
    );

    Future<ProviderContainer> open(WidgetTester tester, HistoryWorld w) async {
      await pumpHistory(tester, '/history', await w.overrides());
      final container = ProviderScope.containerOf(
        tester.element(find.byType(TripRow).first),
      );
      expect(container.exists(tripSplitsProvider('t1')), isFalse);
      return container;
    }

    Offset row(WidgetTester tester) =>
        tester.getCenter(find.text('42,80 €'));

    testWidgets('a touch and a scroll read nothing (no network while scrolling)', (
      tester,
    ) async {
      final container = await open(tester, world());
      // A finger resting shortly, then lifted off without a tap.
      var gesture = await tester.startGesture(row(tester));
      await tester.pump(const Duration(milliseconds: 100));
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(container.exists(tripSplitsProvider('t1')), isFalse);
      // A scroll that starts on the row.
      gesture = await tester.startGesture(row(tester));
      await gesture.moveBy(const Offset(0, -60));
      await tester.pump();
      await gesture.moveBy(const Offset(0, -60));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(container.exists(tripSplitsProvider('t1')), isFalse);
    });

    testWidgets('a sideways swipe reads it; "Löschen" then names the split', (
      tester,
    ) async {
      final container = await open(tester, world());
      final gesture = await tester.startGesture(row(tester));
      await gesture.moveBy(const Offset(-30, 0));
      await tester.pump();
      expect(container.exists(tripSplitsProvider('t1')), isTrue);
      expect(container.read(tripSplitsProvider('t1')).hasValue, isTrue);
      await gesture.cancel();
      await tester.pumpAndSettle();

      await tester.longPress(find.text('42,80 €'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Löschen'));
      await tester.pumpAndSettle();
      // The question names the settled split (W11 M1), from the kept value.
      expect(
        find.text(
          'Der Einkauf und seine Aufteilung werden für alle Mitglieder gelöscht. '
          'Das lässt sich nicht rückgängig machen.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a finger resting for the long press reads it', (tester) async {
      final container = await open(tester, world());
      final gesture = await tester.startGesture(row(tester));
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      // The menu is open; its route cancelled the touch, and the split was
      // still read.
      expect(find.text('Löschen'), findsOneWidget);
      expect(container.exists(tripSplitsProvider('t1')), isTrue);
      await gesture.up();
      await tester.pumpAndSettle();
    });

    testWidgets('offline nothing is read', (tester) async {
      final container = await open(tester, world(offline: true));
      final gesture = await tester.startGesture(row(tester));
      await gesture.moveBy(const Offset(-30, 0));
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      expect(container.exists(tripSplitsProvider('t1')), isFalse);
      await gesture.cancel();
      await tester.pumpAndSettle();
    });
  });

  testWidgets('iOS P2-6, V8: the toast comes before the server answers', (
    tester,
  ) async {
    final world = _SlowSplitWorld(
      prefs: prefs,
      trips: trips,
      shares: [histShare('s1')],
    );
    await pumpHistory(tester, '/splits', await world.overrides());
    await tester.tap(find.text('Bezahlt').first);
    await tester.pump();
    expect(find.text('Lena: bezahlt'), findsOneWidget);
    expect(world.slow.gate.isCompleted, isFalse);
    world.slow.gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Erledigt (1)'), findsOneWidget);
  });

  testWidgets('iOS P2-6, V8: a failed save replaces the toast', (tester) async {
    final world = _SlowSplitWorld(
      prefs: prefs,
      trips: trips,
      shares: [histShare('s1')],
    );
    await pumpHistory(tester, '/splits', await world.overrides());
    world.slow.fail = true;
    await tester.tap(find.text('Bezahlt').first);
    await tester.pump();
    expect(find.text('Lena: bezahlt'), findsOneWidget);
    world.slow.gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Lena: bezahlt'), findsNothing);
    // The toast and the row both say it; the row is open again.
    expect(find.text('Nicht gespeichert.'), findsWidgets);
    expect(find.text('Bezahlt'), findsWidgets);
    expect(find.text('Erledigt (1)'), findsNothing);
  });

  testWidgets('iOS P2-6, V5: the toast comes before the server answers', (
    tester,
  ) async {
    final world = _SlowSplitWorld(
      prefs: prefs,
      trips: trips,
      splits: {
        't1': [
          histSplit('a', user: 'me', name: 'Jannis', cents: 2140, paid: true),
          histSplit('b', user: 'lena', name: 'Lena', cents: 2140, position: 1),
        ],
      },
    );
    await pumpHistory(tester, '/history/t1', await world.overrides());
    await tester.tap(find.text('Bezahlt'));
    await tester.pump();
    expect(find.text('Lena: bezahlt'), findsOneWidget);
    world.slow.gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Lena: bezahlt'), findsOneWidget);
  });

  testWidgets('iOS P2-6, V5: a failed save replaces the toast, the row goes back', (
    tester,
  ) async {
    final world = _SlowSplitWorld(
      prefs: prefs,
      trips: trips,
      splits: {
        't1': [
          histSplit('a', user: 'me', name: 'Jannis', cents: 2140, paid: true),
          histSplit('b', user: 'lena', name: 'Lena', cents: 2140, position: 1),
        ],
      },
    );
    await pumpHistory(tester, '/history/t1', await world.overrides());
    world.slow.fail = true;
    await tester.tap(find.text('Bezahlt'));
    await tester.pump();
    expect(find.text('Lena: bezahlt'), findsOneWidget);
    expect(find.text('Bezahlt'), findsNothing);
    world.slow.gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Lena: bezahlt'), findsNothing);
    // The toast and the row's status line both say it; the button is back.
    expect(find.text('Nicht gespeichert.'), findsWidgets);
    expect(find.text('Bezahlt'), findsOneWidget);
    expect(find.text('offen'), findsOneWidget);
  });

  testWidgets('V8: the newest tap wins over a late refusal of an older one', (
    tester,
  ) async {
    final world = _SlowSplitWorld(
      prefs: prefs,
      trips: trips,
      shares: [histShare('s1')],
      race: true,
    );
    await pumpHistory(tester, '/splits', await world.overrides());
    // "Bezahlt", then "Widerrufen" while the first save is still out. The
    // toast first rises into place (in its first frame it sits lower, where
    // a tap misses it), as it has for any real finger.
    await tester.tap(find.text('Bezahlt').first);
    await tester.pumpAndSettle();
    expect(world.racing.calls, [true]);
    expect(world.racing.firstGate.isCompleted, isFalse);
    await tester.tap(find.text(commonDe['common_undo']!));
    await tester.pumpAndSettle();
    expect(world.racing.calls, [true, false]);
    // Now the first save is refused.
    world.racing.firstGate.complete();
    await tester.pumpAndSettle();
    // The newest choice (open) stands without being sent again: a second
    // save would push the other person a second time.
    expect(world.racing.calls, [true, false]);
    expect(find.text('Nicht gespeichert.'), findsNothing);
    expect(find.text('Erledigt (1)'), findsNothing);
    expect(find.text('Bezahlt'), findsWidgets);
  });
}
