import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:shoply/core/modules/app_modules.dart';
import 'package:shoply/data/models/expense_split.dart';
import 'package:shoply/data/models/shopping_history.dart';
import 'package:shoply/data/models/trip_checkout.dart';
import 'package:shoply/data/services/expense_split_service.dart';
import 'package:shoply/data/services/shopping_history_service.dart';
import 'package:shoply/data/services/trip_history_cache.dart';
import 'package:shoply/data/services/trip_outbox.dart';
import 'package:shoply/data/services/trip_push_queue.dart';
import 'package:shoply/presentation/state/auth_provider.dart';
import 'package:shoply/presentation/state/trip_history_provider.dart';

import '../data/services/expense_split_service_test.dart'
    show FakeSplitBackend;
import '../data/services/shopping_history_service_test.dart'
    show FakeTripBackend, item, request;

ShoppingHistory trip(String id, DateTime at, {String? list}) => ShoppingHistory(
  id: id,
  userId: 'me',
  listId: list ?? 'l1',
  listName: 'Wocheneinkauf',
  totalItems: 3,
  completedAt: at,
);

/// The backend answers only when [gate] completes (slow network).
class SlowBackend extends FakeTripBackend {
  final gate = Completer<void>();

  @override
  Future<Map<String, dynamic>> completeTripRpc({
    required String listId,
    required List<String> itemIds,
    String? chainId,
    String? storeSource,
    double? totalCost,
    required bool splitPlanned,
  }) async {
    await gate.future;
    return super.completeTripRpc(
      listId: listId,
      itemIds: itemIds,
      chainId: chainId,
      storeSource: storeSource,
      totalCost: totalCost,
      splitPlanned: splitPlanned,
    );
  }
}

void main() {
  late SharedPreferences prefs;
  late TripHistoryCache cache;
  final now = DateTime(2026, 11, 9, 12);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    cache = TripHistoryCache(prefs);
  });

  TripHistoryController controller(FakeTripBackend backend) =>
      TripHistoryController(
        service: ShoppingHistoryService(backend: backend),
        userId: 'me',
        cache: cache,
        now: () => now,
      );

  test('shows the cached trips in the first frame, then the server page', () async {
    await cache.writeTrips('me', [trip('cached', now)], now: now);
    final backend = FakeTripBackend()..trips = [trip('server', now)];

    final c = controller(backend);
    expect(c.state.trips.map((t) => t.id), ['cached'], reason: 'sync');
    expect(c.state.isFirstLoad, isFalse);

    await pumpEventQueue();
    expect(c.state.trips.map((t) => t.id), ['server']);
    expect(c.state.synced, isTrue);
    expect(cache.readTrips('me').map((t) => t.id), ['server']);
  });

  test('a failed refresh keeps the last state and says so', () async {
    await cache.writeTrips('me', [trip('cached', now)], now: now);
    final c = TripHistoryController(
      service: ShoppingHistoryService(backend: _FailingBackend()),
      userId: 'me',
      cache: cache,
    );
    await pumpEventQueue();
    expect(c.state.trips.map((t) => t.id), ['cached']);
    expect(c.state.error, isNotNull);
  });

  test('checkout appends the trip at once and replaces it when saved', () async {
    final backend = SlowBackend();
    final c = controller(backend);
    await pumpEventQueue();

    final future = c.checkout(request(cents: 4280));
    final local = c.state.trips.first;
    expect(isLocalTripId(local.id), isTrue);
    expect(c.state.sending, {local.id});
    expect(local.totalCost, 42.8);

    backend.gate.complete();
    final result = await future;
    expect(result, isA<CheckoutSaved>());
    expect(c.state.trips.first.id, 'trip-1');
    expect(c.state.sending, isEmpty);
    expect(c.savedCheckout('trip-1'), isNotNull);
    expect(backend.pages, [null], reason: 'appended, not reloaded (Bug 3)');
  });

  test('a network error marks the trip "Nicht gespeichert"; retry saves it', () async {
    final backend = FakeTripBackend()..rpcError = Exception('offline');
    final c = controller(backend);
    await pumpEventQueue();

    final result = await c.checkout(request());
    expect(result, isA<CheckoutPending>());
    final localId = (result as CheckoutPending).localTripId;
    expect(result.failed, isTrue);
    expect(c.state.failed, {localId});
    expect(c.state.trips.single.id, localId);

    backend.rpcError = null;
    final again = await c.retry(localId);
    expect(again, isA<CheckoutSaved>());
    expect(c.state.failed, isEmpty);
    expect(c.state.trips.single.id, 'trip-1');
  });

  test('I4: refresh sends "Nicht gespeichert" trips again by itself', () async {
    final backend = FakeTripBackend()..rpcError = Exception('offline');
    final c = controller(backend);
    await pumpEventQueue();
    final pending = await c.checkout(request()) as CheckoutPending;
    expect(c.state.failed, {pending.localTripId});

    backend.rpcError = null;
    await c.refresh();
    await pumpEventQueue();
    expect(c.state.failed, isEmpty);
    expect(c.state.trips.map((t) => t.id), contains('trip-1'));
  });

  test('I4: a late rejection after V1 closed is said; a direct one is not', () async {
    final said = <CheckoutResult>[];
    final backend = SlowBackend()
      ..answer = {'status': 'already_completed', 'completed_by_name': 'Lena'};
    final c = TripHistoryController(
      service: ShoppingHistoryService(backend: backend),
      userId: 'me',
      cache: cache,
      now: () => now,
      onLateRejection: said.add,
    );
    await pumpEventQueue();
    final r = request();
    final future = c.checkout(r);
    c.handOver(c.localIdOf(r)!);
    backend.gate.complete();
    expect(await future, isA<CheckoutAlreadyCompleted>());
    expect(said.single, isA<CheckoutAlreadyCompleted>());
    expect(c.state.trips.where((t) => isLocalTripId(t.id)), isEmpty);

    said.clear();
    expect(await c.checkout(request()), isA<CheckoutAlreadyCompleted>());
    expect(said, isEmpty, reason: 'V1 shows it itself');
  });

  test('a rejection removes the local entry again', () async {
    final backend = FakeTripBackend(
      answer: {'status': 'already_completed', 'completed_by_name': 'Lena'},
    );
    final c = controller(backend);
    await pumpEventQueue();
    expect(await c.checkout(request()), isA<CheckoutAlreadyCompleted>());
    expect(c.state.trips, isEmpty);
  });

  test('undo takes the saved trip back', () async {
    final backend = FakeTripBackend();
    final c = controller(backend);
    await pumpEventQueue();
    await c.checkout(request());

    expect(await c.undo('trip-1'), UndoTripResult.undone);
    expect(c.state.trips, isEmpty);
    expect(backend.undoCalls.single, ('trip-1', 'tok'));
  });

  test('undo before the server answered cancels and takes it back', () async {
    final backend = SlowBackend();
    final c = controller(backend);
    await pumpEventQueue();
    final future = c.checkout(request());
    final localId = c.state.trips.first.id;

    expect(await c.undo(localId), UndoTripResult.undone);
    expect(c.state.trips, isEmpty);
    backend.gate.complete();
    await future;
    await pumpEventQueue();
    expect(c.state.trips, isEmpty);
    expect(backend.undoCalls, hasLength(1), reason: 'the late save is undone');
  });

  test('undo with the local id after a late save undoes the server trip (C1)', () async {
    final backend = SlowBackend();
    final c = controller(backend);
    await pumpEventQueue();
    // V1 closed after its 2 s wait: the toast holds the local id.
    final future = c.checkout(request());
    final localId = c.state.trips.first.id;
    backend.gate.complete();
    expect(await future, isA<CheckoutSaved>());
    expect(c.state.trips.single.id, 'trip-1');

    expect(await c.undo(localId), UndoTripResult.undone);
    expect(backend.undoCalls.single, ('trip-1', 'tok'));
    expect(c.state.trips, isEmpty);
  });

  test('a toast gone before the save releases the push once saved', () async {
    final backend = SlowBackend();
    final sent = <String>[];
    final c = TripHistoryController(
      service: ShoppingHistoryService(backend: backend),
      userId: 'me',
      cache: cache,
      pushes: _queue(prefs, sent),
    );
    await pumpEventQueue();
    final future = c.checkout(
      CheckoutRequest(
        listId: 'l1',
        listName: 'WG',
        checkedItems: [item('a')],
        notifyUserIds: const ['lena'],
      ),
    );
    final localId = c.state.trips.first.id;
    c.release(localId);
    backend.gate.complete();
    await future;
    await pumpEventQueue();
    expect(sent, hasLength(1));
    expect(c.savedCheckout('trip-1'), isNotNull, reason: 'undo stays possible');
  });

  test('a refused undo keeps the trip', () async {
    final backend = FakeTripBackend()..undoStatus = 'split_by_other';
    final c = controller(backend);
    await pumpEventQueue();
    await c.checkout(request());
    expect(await c.undo('trip-1'), UndoTripResult.refused);
    expect(c.state.trips.single.id, 'trip-1');
  });

  test('deleteTrip restores the row when the server refuses', () async {
    final backend = FakeTripBackend()..trips = [trip('not-mine', now)];
    final c = controller(backend);
    await pumpEventQueue();
    await expectLater(c.deleteTrip('not-mine'), throwsStateError);
    expect(c.state.trips.single.id, 'not-mine');
  });

  test('fix round 4: deleting a trip another delete took out is done', () async {
    final backend = FakeTripBackend()..trips = [trip('t9', now)];
    final c = controller(backend);
    await pumpEventQueue();
    expect(c.state.trips.single.id, 't9');

    backend
      ..trips = []
      ..goneIds.add('t9');
    await c.deleteTrip('t9');
    expect(c.state.trips, isEmpty);
    expect(backend.deleted, ['t9']);
  });

  test('the cache keeps 3 months and at least 50 trips', () {
    final trips = [
      for (var i = 0; i < 60; i++)
        trip('t$i', now.subtract(Duration(days: 10 * i))),
    ];
    final kept = TripHistoryCache.trimToWindow(trips, now: now);
    expect(kept, hasLength(50));
    final recent = [
      for (var i = 0; i < 60; i++) trip('r$i', now.subtract(Duration(hours: i))),
    ];
    expect(TripHistoryCache.trimToWindow(recent, now: now), hasLength(60));
  });

  group('summaries for Teil A (A-V12)', () {
    test('historyEntrySummaryProvider counts this month, synchronously', () async {
      final backend = FakeTripBackend()
        ..trips = [
          trip('a', DateTime(2026, 11, 2)),
          trip('b', DateTime(2026, 11, 8)),
          trip('c', DateTime(2026, 10, 30)),
        ];
      final container = ProviderContainer(
        overrides: [
          authUserIdProvider.overrideWithValue('me'),
          tripHistoryCacheProvider.overrideWithValue(cache),
          historyClockProvider.overrideWithValue(() => now),
          tripHistoryProvider.overrideWith(
            (ref) => controller(backend),
          ),
        ],
      );
      addTearDown(container.dispose);
      expect(container.read(historyEntrySummaryProvider).hasTrips, isFalse);
      await pumpEventQueue();
      final summary = container.read(historyEntrySummaryProvider);
      expect(summary.tripsThisMonth, 2);
      expect(summary.month, DateTime(2026, 11));
      expect(summary.hasTrips, isTrue);
    });

    test('openBalancesSummaryProvider sums both directions, null when off', () async {
      OpenShare share(String id, {String? user, String? payer, int cents = 500, bool paid = false}) =>
          OpenShare(
            splitId: id,
            historyId: 'trip',
            userId: user,
            participantName: user ?? 'Tom',
            amountCents: cents,
            isPaid: paid,
            listName: 'WG',
            completedAt: now,
            paidByUserId: payer,
          );
      await cache.writeShares('me', [
        share('1', user: 'lena', payer: 'me', cents: 1230),
        share('2', payer: 'me', cents: 500), // Tom, name only
        share('3', user: 'me', payer: 'lena', cents: 1730),
        share('4', user: 'lena', payer: 'me', paid: true),
      ]);
      ProviderContainer make({required bool module}) => ProviderContainer(
        overrides: [
          authUserIdProvider.overrideWithValue('me'),
          tripHistoryCacheProvider.overrideWithValue(cache),
          moduleEnabledProvider.overrideWith((ref, m) => module),
          openSharesProvider.overrideWith(
            (ref) => OpenSharesController(
              service: _noServerSplits(),
              userId: 'me',
              cache: cache,
            ),
          ),
        ],
      );
      final on = make(module: true);
      addTearDown(on.dispose);
      final summary = on.read(openBalancesSummaryProvider)!;
      expect(summary.openCount, 3);
      expect(summary.owedToMeCents, 1730);
      expect(summary.iOweCents, 1730);
      expect(summary.totalOpenCents, 3460);
      expect(summary.people, 2, reason: 'Lena and Tom');

      final off = make(module: false);
      addTearDown(off.dispose);
      expect(off.read(openBalancesSummaryProvider), isNull);
    });
  });

  group('A-V22: the outbox keeps unsaved trips across a restart', () {
    late TripOutbox outbox;
    late List<(Duration, void Function())> timers;

    setUp(() {
      outbox = TripOutbox(prefs);
      timers = [];
    });

    TripHistoryController durable(
      FakeTripBackend backend, {
      String user = 'me',
      void Function(CheckoutResult)? onLate,
      TripPushQueue? pushes,
      DateTime? clock,
    }) => TripHistoryController(
      service: ShoppingHistoryService(backend: backend),
      userId: user,
      cache: cache,
      outbox: outbox,
      pushes: pushes,
      now: () => clock ?? now,
      onLateRejection: onLate,
      timerFactory: (delay, callback) {
        timers.add((delay, callback));
        return _NoTimer();
      },
    );

    test('the checkout is stored before the first send attempt', () async {
      final backend = SlowBackend();
      final c = durable(backend);
      await pumpEventQueue();

      final future = c.checkout(request(cents: 4280));
      final stored = outbox.read('me').single;
      expect(stored.localId, c.state.trips.first.id);
      expect(stored.request.totalCostCents, 4280);
      expect(stored.request.checkedItems.map((i) => i.id), ['a', 'b', 'c']);
      expect(stored.tripId, isNotEmpty);

      backend.gate.complete();
      expect(await future, isA<CheckoutSaved>());
      expect(outbox.read('me'), isEmpty, reason: 'confirmed: out of it');
    });

    test('a trip that failed is back after a restart and sent on start', () async {
      final backend = FakeTripBackend()..rpcError = Exception('offline');
      final first = durable(backend);
      await pumpEventQueue();
      final pending = await first.checkout(request(cents: 4280)) as CheckoutPending;
      first.dispose(); // the app is killed

      backend.rpcError = null;
      final again = durable(backend);
      final row = again.state.trips.single;
      expect(row.id, pending.localTripId, reason: 'in the first frame');
      expect(row.totalCost, 42.8);
      expect(row.storeChainId, 'lidl');
      expect(row.totalItems, 3);
      expect(
        {...again.state.sending, ...again.state.failed},
        {pending.localTripId},
      );

      await pumpEventQueue();
      expect(again.state.trips.single.id, 'trip-1');
      expect(again.state.failed, isEmpty);
      expect(outbox.read('me'), isEmpty);
    });

    test('a trip still on its way when the app was killed is sent again', () async {
      final slow = SlowBackend(); // never answers
      final first = durable(slow);
      await pumpEventQueue();
      unawaited(first.checkout(request()));
      first.dispose();

      final backend = FakeTripBackend();
      final again = durable(backend);
      await pumpEventQueue();
      expect(backend.rpcCalls, hasLength(1));
      expect(again.state.trips.single.id, 'trip-1');
      expect(outbox.read('me'), isEmpty);
    });

    test('another account on the device does not get the trip', () async {
      final backend = FakeTripBackend()..rpcError = Exception('offline');
      final first = durable(backend);
      await pumpEventQueue();
      await first.checkout(request());
      first.dispose();

      final lena = durable(FakeTripBackend(), user: 'lena');
      expect(lena.state.trips, isEmpty);
      expect(outbox.read('me'), hasLength(1), reason: 'kept for me');
    });

    test('a late rejection after a restart is said and removes the entry', () async {
      final backend = FakeTripBackend()..rpcError = Exception('offline');
      final first = durable(backend);
      await pumpEventQueue();
      await first.checkout(request());
      first.dispose();

      backend
        ..rpcError = null
        ..answer = {'status': 'list_gone'};
      final said = <CheckoutResult>[];
      final again = durable(backend, onLate: said.add);
      await pumpEventQueue();
      expect(said.single, isA<CheckoutListGone>());
      expect(again.state.trips, isEmpty);
      expect(outbox.read('me'), isEmpty);
    });

    test('a crash after the server stored it is no second trip', () async {
      final backend = FakeTripBackend(prodSchema: true)..loseRemoveAnswer = true;
      final first = durable(backend);
      await pumpEventQueue();
      final pending = await first.checkout(request()) as CheckoutPending;
      expect(pending.failed, isTrue);
      final tripId = outbox.read('me').single.tripId;
      first.dispose();

      final again = durable(backend);
      await pumpEventQueue();
      expect(backend.insertedTrips, hasLength(1));
      expect(backend.insertedItems, hasLength(2));
      expect(again.state.trips.single.id, tripId);
      expect(again.state.failed, isEmpty);
      expect(outbox.read('me'), isEmpty);
    });

    test('undo of a still-local trip removes it from the outbox', () async {
      final backend = FakeTripBackend()..rpcError = Exception('offline');
      final c = durable(backend);
      await pumpEventQueue();
      final pending = await c.checkout(request()) as CheckoutPending;

      expect(await c.undo(pending.localTripId), UndoTripResult.undone);
      expect(outbox.read('me'), isEmpty);
      c.dispose();
      expect(durable(backend).state.trips, isEmpty);
    });

    test('deleting a "Nicht gespeichert" trip drops it for good', () async {
      final backend = FakeTripBackend()..rpcError = Exception('offline');
      final c = durable(backend);
      await pumpEventQueue();
      final pending = await c.checkout(request()) as CheckoutPending;

      await c.deleteTrip(pending.localTripId);
      expect(c.state.trips, isEmpty);
      expect(c.state.failed, isEmpty);
      expect(outbox.read('me'), isEmpty);
      backend.rpcError = null;
      c.retryFailed();
      await pumpEventQueue();
      expect(backend.rpcCalls, hasLength(1), reason: 'never sent again');
    });

    test('network errors are tried again after 2, 4, … s', () async {
      final backend = FakeTripBackend()..rpcError = Exception('offline');
      final c = durable(backend);
      await pumpEventQueue();
      final pending = await c.checkout(request()) as CheckoutPending;
      expect(timers.single.$1, const Duration(seconds: 2));

      timers.single.$2();
      await pumpEventQueue();
      expect(backend.rpcCalls, hasLength(2));
      expect(timers.last.$1, const Duration(seconds: 4));
      expect(c.state.failed, {pending.localTripId});
      expect(outbox.read('me').single.attempts, 2);

      backend.rpcError = null;
      timers.last.$2();
      await pumpEventQueue();
      expect(c.state.trips.single.id, 'trip-1');
      expect(outbox.read('me'), isEmpty);
    });

    test('a refusal waits for a tap or the next start, no timer', () async {
      final backend = FakeTripBackend()
        ..rpcError = const PostgrestException(message: 'no', code: '42501');
      final c = durable(backend);
      await pumpEventQueue();
      final pending = await c.checkout(request()) as CheckoutPending;
      expect(timers, isEmpty);
      expect(c.state.failed, {pending.localTripId});
      expect(outbox.read('me'), hasLength(1));
    });

    group('fix round 1', () {
      test('a network error while checking the list keeps the trip waiting', () async {
        final backend = FakeTripBackend(prodSchema: true)
          ..listExistsError = Exception('offline');
        final said = <CheckoutResult>[];
        final c = durable(backend, onLate: said.add);
        await pumpEventQueue();
        final pending = await c.checkout(request()) as CheckoutPending;

        expect(pending.failed, isTrue);
        expect(c.state.failed, {pending.localTripId});
        expect(c.state.trips.single.id, pending.localTripId);
        expect(outbox.read('me'), hasLength(1));
        expect(timers.single.$1, const Duration(seconds: 2));
        expect(said, isEmpty, reason: 'no "Liste gelöscht"');
      });

      test('a trip sent a day later keeps the time it was saved', () async {
        final backend = FakeTripBackend(prodSchema: true)
          ..listExistsError = Exception('offline');
        final first = durable(backend);
        await pumpEventQueue();
        await first.checkout(request());
        first.dispose();

        backend.listExistsError = null;
        final again = durable(
          backend,
          clock: now.add(const Duration(days: 1)),
        );
        await pumpEventQueue();
        final saved = again.state.trips.single;
        expect(isLocalTripId(saved.id), isFalse);
        expect(saved.completedAt.isAtSameMomentAs(now), isTrue);
        expect(
          DateTime.parse(
            backend.insertedTrips.single['completed_at'] as String,
          ).isAtSameMomentAs(now),
          isTrue,
        );
      });

      for (final code in ['PGRST301', '401']) {
        test('an expired login ($code) is tried again by itself', () async {
          final backend = FakeTripBackend()
            ..rpcError = PostgrestException(message: 'JWT expired', code: code);
          final c = durable(backend);
          await pumpEventQueue();
          await c.checkout(request());
          expect(timers.single.$1, const Duration(seconds: 2));

          backend.rpcError = null;
          timers.single.$2();
          await pumpEventQueue();
          expect(c.state.trips.single.id, 'trip-1');
          expect(outbox.read('me'), isEmpty);
        });
      }

      test('a trip the server has already shows once after refresh', () async {
        final backend = FakeTripBackend(prodSchema: true)
          ..loseRemoveAnswer = true;
        final first = durable(backend);
        await pumpEventQueue();
        await first.checkout(request());
        final entry = outbox.read('me').single;
        first.dispose();

        // The server has the trip (its page shows it); the retry after the
        // restart fails.
        final stored = await backend.fetchTrip(entry.tripId);
        backend
          ..trips = [stored!]
          ..listExistsError = Exception('offline');
        final again = durable(backend);
        await pumpEventQueue();
        expect(again.state.trips.map((t) => t.id), [entry.tripId]);
        expect(outbox.read('me'), hasLength(1), reason: 'still to confirm');

        backend.listExistsError = null;
        timers.last.$2();
        await pumpEventQueue();
        expect(again.state.trips.map((t) => t.id), [entry.tripId]);
        expect(again.state.failed, isEmpty);
        expect(outbox.read('me'), isEmpty);
        expect(backend.insertedTrips, hasLength(1));
      });

      test("an answer for the previous account cleans that account's outbox", () async {
        final slow = SlowBackend();
        final mine = durable(slow);
        await pumpEventQueue();
        final future = mine.checkout(request());
        expect(outbox.read('me'), hasLength(1));

        // Lena signs in on this device; she has a trip waiting herself.
        mine.dispose();
        final offline = FakeTripBackend()..rpcError = Exception('offline');
        await outbox.put(
          'lena',
          TripOutboxEntry(
            localId: 'local-lena-1',
            tripId: 'lena-1',
            request: request(),
            createdAt: now,
          ),
        );
        final lena = durable(offline, user: 'lena');
        await pumpEventQueue();

        slow.gate.complete();
        expect(await future, isA<CheckoutSaved>());
        await pumpEventQueue();
        expect(outbox.read('me'), isEmpty, reason: 'my trip is saved');
        expect(
          outbox.read('lena').map((e) => e.localId),
          ['local-lena-1'],
          reason: "Lena's waiting trip is untouched",
        );
        expect(lena.state.failed, {'local-lena-1'});
      });

      test('a timer firing while a manual retry is on its way sends once', () async {
        final backend = _FailOnceThenWait();
        final c = durable(backend);
        await pumpEventQueue();
        final pending = await c.checkout(request()) as CheckoutPending;
        final timer = timers.single;

        final manual = c.retry(pending.localTripId); // the person taps
        timer.$2(); // the backoff timer fires meanwhile
        await pumpEventQueue();
        expect(backend.rpcCalls, hasLength(2), reason: 'first try + one retry');

        backend.gate.complete();
        expect(await manual, isA<CheckoutSaved>());
        await pumpEventQueue();
        expect(backend.rpcCalls, hasLength(2));
        expect(c.state.trips.single.id, 'trip-1');
      });
    });

    group('fix round 2: V1 sends a failed trip again itself', () {
      test('changed content goes out under the same trip id', () async {
        final backend = FakeTripBackend(prodSchema: true)
          ..listExistsError = Exception('offline');
        final c = durable(backend);
        await pumpEventQueue();
        final first = request(cents: 1000);
        final pending = await c.checkout(first) as CheckoutPending;
        final id = pending.localTripId;
        final tripId = outbox.read('me').single.tripId;
        c.hold(id);

        // The person picks another market and types another amount.
        backend.listExistsError = null;
        final changed = request(cents: 2500, chainId: 'rewe');
        final again = c.retry(id, request: changed);
        expect(c.localIdOf(changed), id);
        expect(c.state.trips.single.id, id);
        expect(c.state.trips.single.totalCost, 25.0, reason: 'the new amount');
        expect(c.state.trips.single.storeChainId, 'rewe');
        final stored = outbox.read('me').single;
        expect(stored.tripId, tripId, reason: 'the same trip');
        expect(stored.localId, id);
        expect(stored.request.totalCostCents, 2500);
        expect(stored.request.chainId, 'rewe');

        final result = await again;
        expect(result, isA<CheckoutSaved>());
        expect((result as CheckoutSaved).trip.id, tripId);
        expect(backend.insertedTrips, hasLength(1), reason: 'no second trip');
        expect(backend.insertedTrips.single['id'], tripId);
        expect(backend.insertedTrips.single['total_cost'], 25.0);
        expect(backend.insertedItems.first['price_retailer'], 'REWE');
        expect(outbox.read('me'), isEmpty);
      });

      test('a refusal of its resend is V1\'s to show, no late toast', () async {
        final backend = FakeTripBackend()..rpcError = Exception('offline');
        final said = <CheckoutResult>[];
        final c = durable(backend, onLate: said.add);
        await pumpEventQueue();
        final pending = await c.checkout(request()) as CheckoutPending;
        c.hold(pending.localTripId);

        backend
          ..rpcError = null
          ..answer = {'status': 'list_gone'};
        final result = await c.retry(pending.localTripId, request: request());
        expect(result, isA<CheckoutListGone>(), reason: 'V1 gets the answer');
        expect(said, isEmpty, reason: 'no second message over V1');
        expect(c.state.trips, isEmpty);
        expect(outbox.read('me'), isEmpty);
      });

      test('a resend that fails again stays with V1, without a timer', () async {
        final backend = FakeTripBackend()..rpcError = Exception('offline');
        final c = durable(backend);
        await pumpEventQueue();
        final pending = await c.checkout(request()) as CheckoutPending;
        c.hold(pending.localTripId);
        final before = timers.length;

        final result = await c.retry(pending.localTripId);
        expect(result, isA<CheckoutPending>());
        expect((result as CheckoutPending).failed, isTrue);
        expect(timers, hasLength(before), reason: 'V1 decides when');
        expect(outbox.read('me').single.attempts, 2);
      });

      test('nothing sends a held trip by itself', () async {
        final backend = FakeTripBackend()..rpcError = Exception('offline');
        final c = durable(backend);
        await pumpEventQueue();
        final pending = await c.checkout(request()) as CheckoutPending;
        final early = timers.single; // set before V1 held it
        c.hold(pending.localTripId);
        backend.rpcError = null;

        early.$2();
        c.retryFailed(); // back online
        await c.refresh(); // pull to refresh
        await pumpEventQueue();
        expect(backend.rpcCalls, hasLength(1), reason: 'only the first try');
        expect(c.state.failed, {pending.localTripId});
      });

      test('handed over when V1 closes: retried by itself, a refusal is told', () async {
        final backend = FakeTripBackend()..rpcError = Exception('offline');
        final said = <CheckoutResult>[];
        final c = durable(backend, onLate: said.add);
        await pumpEventQueue();
        final pending = await c.checkout(request()) as CheckoutPending;
        c.hold(pending.localTripId);
        final before = timers.length;

        c.handOver(pending.localTripId); // V1 closes, the trip stays
        expect(timers, hasLength(before + 1));
        expect(timers.last.$1, const Duration(seconds: 2));

        backend
          ..rpcError = null
          ..answer = {'status': 'list_gone'};
        timers.last.$2();
        await pumpEventQueue();
        expect(said.single, isA<CheckoutListGone>());
        expect(c.state.trips, isEmpty);
        expect(outbox.read('me'), isEmpty);
      });
    });

    group('fix round 2: delete, account switch, one row per trip', () {
      test('deleting a saved trip also drops its waiting entry', () async {
        // Row and items reached the server, the list removal did not: the
        // items are still checked, so a later resend would save it again.
        final backend = FakeTripBackend(prodSchema: true)
          ..removeError = Exception('connection lost');
        final c = durable(backend);
        await pumpEventQueue();
        await c.checkout(request());
        final tripId = outbox.read('me').single.tripId;

        // The page shows the server's row (the local one is hidden), the
        // resend fails for now.
        backend
          ..trips = [(await backend.fetchTrip(tripId))!]
          ..listExistsError = Exception('offline');
        await c.refresh();
        await pumpEventQueue();
        expect(c.state.trips.map((t) => t.id), [tripId]);
        final calls = backend.rpcCalls.length;

        await c.deleteTrip(tripId);
        expect(backend.deleted, [tripId]);
        expect(outbox.read('me'), isEmpty);
        expect(c.state.failed, isEmpty);

        backend
          ..listExistsError = null
          ..trips = [];
        c.retryFailed();
        for (final t in [...timers]) {
          t.$2();
        }
        await pumpEventQueue();
        expect(backend.rpcCalls, hasLength(calls), reason: 'never sent again');
        expect(backend.insertedTrips, isEmpty, reason: 'stays deleted');
      });

      test('a send cut by an account switch leaves the entry alone', () async {
        final backend = FakeTripBackend(prodSchema: true)
          ..listGate = Completer<void>();
        final mine = durable(backend);
        await pumpEventQueue();
        final future = mine.checkout(request());
        await pumpEventQueue();
        final before = outbox.read('me').single;

        // Lena signs in while my send waits for its list check; she cannot
        // see my list.
        mine.dispose();
        backend
          ..userId = 'lena'
          ..listThere = false;
        durable(FakeTripBackend()..rpcError = Exception('offline'), user: 'lena');
        backend.listGate!.complete();
        final result = await future;

        expect(result, isA<CheckoutPending>(), reason: 'no "list gone"');
        final kept = outbox.read('me').single;
        expect(kept.localId, before.localId);
        expect(kept.tripId, before.tripId);
        expect(kept.attempts, before.attempts, reason: 'untouched');
        expect(outbox.read('lena'), isEmpty);
        expect(backend.insertedTrips, isEmpty);
      });

      test('after an offline restart a cached server row shows once', () async {
        // The trip reached the server and is in the cache; only the
        // answer was lost, so it also waits in the outbox.
        final entry = TripOutboxEntry(
          localId: 'local-t-1',
          tripId: 't-1',
          request: request(),
          createdAt: now,
        );
        await outbox.put('me', entry);
        await cache.writeTrips('me', [trip('t-1', now)], now: now);

        final c = durable(
          FakeTripBackend()
            ..fetchError = Exception('offline')
            ..rpcError = Exception('offline'),
        );
        expect(c.state.trips.map((t) => t.id), ['t-1'], reason: 'first frame');
        await pumpEventQueue();
        expect(c.state.trips.map((t) => t.id), ['t-1']);
        expect(outbox.read('me'), hasLength(1), reason: 'still to confirm');
      });
    });

    group('fix round 3', () {
      test('a resend with new content keeps one row next to the server row', () async {
        final backend = FakeTripBackend(prodSchema: true)
          ..removeError = Exception('connection lost');
        final c = durable(backend);
        await pumpEventQueue();
        final pending = await c.checkout(request()) as CheckoutPending;
        final tripId = outbox.read('me').single.tripId;
        backend
          ..trips = [(await backend.fetchTrip(tripId))!]
          ..listExistsError = Exception('offline');
        await c.refresh();
        await pumpEventQueue();
        expect(c.state.trips.map((t) => t.id), [tripId]);

        final again = c.retry(
          pending.localTripId,
          request: request(cents: 2500, chainId: 'rewe'),
        );
        expect(c.state.trips.map((t) => t.id), [tripId], reason: 'sending');
        await again;
        expect(c.state.trips.map((t) => t.id), [tripId], reason: 'failed');
      });

      test('a failed delete keeps the waiting entry', () async {
        final backend = FakeTripBackend(prodSchema: true)
          ..removeError = Exception('connection lost');
        final c = durable(backend);
        await pumpEventQueue();
        await c.checkout(request());
        final tripId = outbox.read('me').single.tripId;
        backend
          ..trips = [(await backend.fetchTrip(tripId))!]
          ..listExistsError = Exception('offline');
        await c.refresh();
        await pumpEventQueue();

        backend.deleteError = Exception('offline');
        await expectLater(c.deleteTrip(tripId), throwsException);
        expect(c.state.trips.map((t) => t.id), [tripId], reason: 'row back');
        expect(outbox.read('me'), hasLength(1), reason: 'still to complete');
      });

      test('deleted while sending, then another account: no ghost entry', () async {
        final backend = FakeTripBackend(prodSchema: true)
          ..listGate = Completer<void>();
        final c = durable(backend);
        await pumpEventQueue();
        final future = c.checkout(request());
        await pumpEventQueue();
        final localId = c.state.trips.single.id;

        await c.deleteTrip(localId);
        backend
          ..userId = 'lena'
          ..listThere = false;
        backend.listGate!.complete();
        await future;
        await pumpEventQueue();
        expect(c.state.failed, isEmpty);
        expect(c.state.sending, isEmpty);
        expect(c.state.trips, isEmpty);
        expect(outbox.read('me'), isEmpty);
      });

      test('undone while sending, then the app section closes: still undone', () async {
        final backend = SlowBackend();
        final c = durable(backend);
        await pumpEventQueue();
        final future = c.checkout(request());
        expect(await c.undo(c.state.trips.single.id), UndoTripResult.undone);
        c.dispose();

        backend.gate.complete();
        expect(await future, isA<CheckoutSaved>());
        await pumpEventQueue();
        expect(backend.undoCalls, hasLength(1));
      });

      test('deleted while sending, then the app section closes: still deleted', () async {
        final backend = SlowBackend();
        final c = durable(backend);
        await pumpEventQueue();
        final future = c.checkout(request());
        await c.deleteTrip(c.state.trips.single.id);
        c.dispose();

        backend.gate.complete();
        expect(await future, isA<CheckoutSaved>());
        await pumpEventQueue();
        expect(backend.deleted, ['trip-1']);
        expect(outbox.read('me'), isEmpty);
      });
    });

    group('fix round 4', () {
      test('a resend after a lost answer: V1 and the history agree', () async {
        // Everything reached the server, only the answer of the last step
        // was lost; V1 sends it again with another market and amount.
        final backend = FakeTripBackend(prodSchema: true)
          ..loseRemoveAnswer = true;
        final c = durable(backend);
        await pumpEventQueue();
        final pending =
            await c.checkout(request(cents: 1000)) as CheckoutPending;
        expect(pending.failed, isTrue);
        final tripId = outbox.read('me').single.tripId;
        c.hold(pending.localTripId);

        final result = await c.retry(
          pending.localTripId,
          request: request(cents: 2500, chainId: 'rewe'),
        );
        final saved = (result as CheckoutSaved).trip;
        expect(saved.id, tripId);
        expect(saved.totalCost, 25.0);
        expect(saved.storeChainId, 'rewe');
        expect(saved.items, hasLength(2));
        expect(backend.insertedItems, hasLength(2), reason: 'no row deleted');
        expect(backend.deleted, isEmpty);
        expect(outbox.read('me'), isEmpty);
        expect(c.state.trips.single.storeChainId, 'rewe');

        // The page from the server shows the same trip.
        backend.trips = [(await backend.fetchTrip(tripId))!];
        await c.refresh();
        final row = c.state.trips.single;
        expect(row.id, tripId);
        expect(row.totalCost, 25.0);
        expect(row.storeChainId, 'rewe', reason: 'the market V1 got');
        expect(row.items, hasLength(2));
      });
    });

    group('final review I1: no second trip with the same items', () {
      test('two waiting trips of one list with the same items save once', () async {
        // Offline in the shop she saved twice; both wait in the outbox and
        // go out on the next start.
        final backend = FakeTripBackend(prodSchema: true);
        await outbox.put(
          'me',
          TripOutboxEntry(
            localId: 'local-t-1',
            tripId: 't-1',
            request: request(cents: 4280),
            createdAt: now,
          ),
        );
        await outbox.put(
          'me',
          TripOutboxEntry(
            localId: 'local-t-2',
            tripId: 't-2',
            request: request(cents: 4280),
            createdAt: now.add(const Duration(minutes: 1)),
          ),
        );

        final c = durable(backend);
        await pumpEventQueue();
        expect(backend.insertedTrips, hasLength(1), reason: 'counted once');
        expect(backend.insertedTrips.single['id'], 't-1', reason: 'the older');
        expect(backend.insertedItems, hasLength(2));
        expect(c.state.trips.map((t) => t.id), ['t-1']);
        expect(c.state.sending, isEmpty);
        expect(c.state.failed, isEmpty);
        expect(outbox.read('me'), isEmpty);
      });

      test('a send of a list waits for the one before; another list does not', () async {
        final backend = _CountingSlowBackend();
        final c = durable(backend);
        await pumpEventQueue();

        final first = c.checkout(request());
        final second = c.checkout(request(cents: 500));
        final other = c.checkout(
          CheckoutRequest(
            listId: 'l2',
            listName: 'Drogerie',
            checkedItems: [item('x')],
          ),
        );
        await pumpEventQueue();
        expect(backend.started, 2, reason: 'l1 once, l2 at once');
        expect(c.state.sending, hasLength(3), reason: 'all show the mark');

        backend.gate.complete();
        await first;
        await second;
        await other;
        expect(backend.started, 3);
        expect(c.state.sending, isEmpty);
      });

      test('waitingTripOf names a failed trip of that list nothing sends or holds', () async {
        final backend = FakeTripBackend()..rpcError = Exception('offline');
        final c = durable(backend);
        await pumpEventQueue();
        expect(c.waitingTripOf('l1'), isNull);
        final pending =
            await c.checkout(request(cents: 4280)) as CheckoutPending;
        final id = pending.localTripId;

        expect(c.waitingTripOf('l1'), id);
        expect(c.waitingTripOf('l2'), isNull, reason: 'another list');
        expect(c.waitingRequest(id)?.totalCostCents, 4280);

        c.hold(id);
        expect(c.waitingTripOf('l1'), isNull, reason: 'V1 holds it');
        c.handOver(id);
        expect(c.waitingTripOf('l1'), id);

        final again = c.retry(id);
        expect(c.waitingTripOf('l1'), isNull, reason: 'on its way');
        await again;
        expect(c.waitingTripOf('l1'), id, reason: 'failed again');
      });

      test('checkoutOrResume completes the waiting trip (Avo complete_list)', () async {
        final backend = FakeTripBackend(prodSchema: true)
          ..listExistsError = Exception('offline');
        final c = durable(backend);
        await pumpEventQueue();
        final pending =
            await c.checkout(request(cents: 4280)) as CheckoutPending;
        expect(pending.failed, isTrue);
        final tripId = outbox.read('me').single.tripId;

        // Avo knows neither market nor amount; the waiting trip does.
        backend.listExistsError = null;
        final result = await c.checkoutOrResume(
          CheckoutRequest(
            listId: 'l1',
            listName: 'Wocheneinkauf',
            checkedItems: [item('a'), item('b')],
          ),
        );
        expect(result, isA<CheckoutSaved>());
        expect((result as CheckoutSaved).trip.id, tripId, reason: 'same trip');
        expect(backend.insertedTrips, hasLength(1), reason: 'no second trip');
        expect(backend.insertedTrips.single['id'], tripId);
        expect(backend.insertedTrips.single['total_cost'], 42.8);
        expect(c.state.trips.single.id, tripId);
        expect(c.state.trips.single.storeChainId, 'lidl');
        expect(c.state.failed, isEmpty);
        expect(c.waitingTripOf('l1'), isNull);
        expect(outbox.read('me'), isEmpty);
      });

      test('a refusal of a resumed trip is the caller\'s, no late toast', () async {
        final backend = FakeTripBackend()..rpcError = Exception('offline');
        final first = durable(backend);
        await pumpEventQueue();
        await first.checkout(request());
        first.dispose();

        // After a restart the trip failed again and waits.
        final said = <CheckoutResult>[];
        final c = durable(backend, onLate: said.add);
        await pumpEventQueue();
        expect(c.waitingTripOf('l1'), isNotNull);

        backend
          ..rpcError = null
          ..answer = {'status': 'list_gone'};
        expect(await c.checkoutOrResume(request()), isA<CheckoutListGone>());
        expect(said, isEmpty, reason: 'Avo says it itself');
        expect(c.state.trips, isEmpty);
        expect(outbox.read('me'), isEmpty);
      });

      test('without a waiting trip checkoutOrResume is a new checkout', () async {
        final backend = FakeTripBackend();
        final c = durable(backend);
        await pumpEventQueue();
        expect(await c.checkoutOrResume(request()), isA<CheckoutSaved>());
        expect(c.state.trips.single.id, 'trip-1');
      });
    });

    test('a restored trip sends its member push once saved', () async {
      final backend = FakeTripBackend()..rpcError = Exception('offline');
      final sent = <String>[];
      // The queue runs on the same clock as the history here.
      TripPushQueue queue() => TripPushQueue(
        send:
            ({
              required List<String> userIds,
              required String title,
              required String body,
              Map<String, dynamic>? data,
            }) async => sent.add(body),
        prefs: () async => prefs,
        now: () => now,
      );
      final first = durable(backend, pushes: queue());
      await pumpEventQueue();
      await first.checkout(
        CheckoutRequest(
          listId: 'l1',
          listName: 'WG',
          checkedItems: [item('a')],
          notifyUserIds: const ['lena'],
          actorName: 'Mama',
        ),
      );
      first.dispose();

      backend.rpcError = null;
      durable(backend, pushes: queue());
      await pumpEventQueue();
      await pumpEventQueue();
      expect(sent, hasLength(1), reason: 'no undo toast after a restart');
    });
  });

  test('a saved trip queues the member push behind the undo window', () async {
    final backend = FakeTripBackend();
    final sent = <String>[];
    final c = TripHistoryController(
      service: ShoppingHistoryService(backend: backend),
      userId: 'me',
      cache: cache,
      pushes: _queue(prefs, sent),
    );
    await pumpEventQueue();
    await c.checkout(
      CheckoutRequest(
        listId: 'l1',
        listName: 'WG',
        checkedItems: [item('a'), item('b')],
        chainId: 'lidl',
        notifyUserIds: const ['me', 'lena'],
        actorName: 'Jannis',
      ),
    );
    await pumpEventQueue();
    expect(sent, isEmpty, reason: 'held until the toast is gone');
    c.release('trip-1');
    await pumpEventQueue();
    expect(sent.single, contains('Lidl'));
  });
}

class _FailingBackend extends FakeTripBackend {
  @override
  Future<List<ShoppingHistory>> fetchTrips({int? limit, DateTime? before}) =>
      Future.error(Exception('offline'));
}

/// Open shares come from the cache only in these tests.
class _OfflineSplits extends FakeSplitBackend {
  @override
  Future<List<Map<String, dynamic>>> openSharesRpc() =>
      Future.error(Exception('offline'));
}

ExpenseSplitService _noServerSplits() =>
    ExpenseSplitService.withBackend(_OfflineSplits());

TripPushQueue _queue(SharedPreferences prefs, List<String> sent) =>
    TripPushQueue(
      send:
          ({
            required List<String> userIds,
            required String title,
            required String body,
            Map<String, dynamic>? data,
          }) async => sent.add(body),
      prefs: () async => prefs,
    );

/// A retry timer the test fires by hand.
class _NoTimer implements Timer {
  @override
  void cancel() {}

  @override
  bool get isActive => true;

  @override
  int get tick => 0;
}

/// A [SlowBackend] that counts the checkouts that started: the base records
/// them only once its gate opens.
class _CountingSlowBackend extends SlowBackend {
  int started = 0;

  @override
  Future<Map<String, dynamic>> completeTripRpc({
    required String listId,
    required List<String> itemIds,
    String? chainId,
    String? storeSource,
    double? totalCost,
    required bool splitPlanned,
  }) {
    started++;
    return super.completeTripRpc(
      listId: listId,
      itemIds: itemIds,
      chainId: chainId,
      storeSource: storeSource,
      totalCost: totalCost,
      splitPlanned: splitPlanned,
    );
  }
}

/// Fails the first send (offline), then waits for [gate].
class _FailOnceThenWait extends FakeTripBackend {
  final gate = Completer<void>();
  var _failed = false;

  @override
  Future<Map<String, dynamic>> completeTripRpc({
    required String listId,
    required List<String> itemIds,
    String? chainId,
    String? storeSource,
    double? totalCost,
    required bool splitPlanned,
  }) async {
    if (!_failed) {
      _failed = true;
      rpcCalls.add({'list': listId});
      throw Exception('offline');
    }
    rpcCalls.add({'list': listId});
    await gate.future;
    return {
      'status': 'saved',
      'trip_id': 'trip-1',
      'undo_token': 'tok',
      'total_items': itemIds.length,
      'completed_at': '2026-11-09T10:00:00Z',
    };
  }
}
