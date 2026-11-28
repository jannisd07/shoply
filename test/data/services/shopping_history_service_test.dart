import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:shoply/data/models/shopping_history.dart';
import 'package:shoply/data/models/shopping_item_model.dart';
import 'package:shoply/data/models/trip_checkout.dart';
import 'package:shoply/data/services/shopping_history_service.dart';
import 'package:shoply/data/services/trip_store_overrides.dart';

/// `shopping_history` on production (27.11.2026, no `b_trip_checkout`).
const prodTripColumns = {
  'id',
  'user_id',
  'list_name',
  'total_items',
  'completed_at',
  'created_at',
  'list_id',
  'completed_by_name',
  'total_cost',
  'paid_by_user_id',
  'paid_by_name',
};

/// `shopping_history_items` on production.
const prodTripItemColumns = {
  'id',
  'history_id',
  'name',
  'quantity',
  'unit',
  'category',
  'created_at',
  'price',
  'price_retailer',
  'price_old_value',
};

/// A history backend without a server. [rpcMissing] answers like a database
/// without the migration `b_trip_checkout`; [prodSchema] also refuses every
/// write of a column production does not have, and keeps the rows it was
/// given like a table with primary keys (duplicate ids fail with 23505).
class FakeTripBackend implements TripHistoryBackend {
  FakeTripBackend({
    bool rpcMissing = false,
    this.answer,
    this.prodSchema = false,
    this.userId = 'me',
  }) : rpcMissing = rpcMissing || prodSchema;

  bool rpcMissing;
  Map<String, dynamic>? answer;
  Object? rpcError;
  bool listThere = true;
  String undoStatus = 'undone';

  /// Production columns only; RPCs of the migration are missing.
  final bool prodSchema;

  /// The signed-in account.
  String? userId;

  /// The code a write of a missing column fails with (`42703` from
  /// Postgres, `PGRST204` from PostgREST's schema cache).
  String missingColumnCode = '42703';

  /// Thrown once by the next items insert / list removal (connection lost
  /// after the step before reached the server).
  Object? itemsError;
  Object? removeError;

  final rpcCalls = <Map<String, Object?>>[];
  final insertedTrips = <Map<String, dynamic>>[];
  final insertedItems = <Map<String, dynamic>>[];
  final removed = <String>[];
  final restored = <String>[];
  final deleted = <String>[];
  final undoCalls = <(String, String)>[];
  List<ShoppingHistory> trips = [];
  final pages = <DateTime?>[];

  static const _missing = PostgrestException(
    message: 'Could not find the function public.complete_shopping_trip',
    code: 'PGRST202',
  );

  static const _duplicate = PostgrestException(
    message: 'duplicate key value violates unique constraint',
    code: '23505',
  );

  void _checkColumns(Iterable<String> keys, Set<String> allowed) {
    if (!prodSchema) return;
    for (final key in keys) {
      if (!allowed.contains(key)) {
        throw PostgrestException(
          message: 'column "$key" of relation does not exist',
          code: missingColumnCode,
        );
      }
    }
  }

  @override
  String? get currentUserId => userId;

  @override
  Future<Map<String, dynamic>> completeTripRpc({
    required String listId,
    required List<String> itemIds,
    String? chainId,
    String? storeSource,
    double? totalCost,
    required bool splitPlanned,
  }) async {
    rpcCalls.add({
      'list': listId,
      'items': itemIds,
      'chain': chainId,
      'source': storeSource,
      'cost': totalCost,
      'split': splitPlanned,
    });
    if (rpcMissing) throw _missing;
    if (rpcError != null) throw rpcError!;
    return answer ??
        {
          'status': 'saved',
          'trip_id': 'trip-1',
          'undo_token': 'tok',
          'total_items': itemIds.length,
          'completed_at': '2026-11-09T10:00:00Z',
          'completed_by_name': 'Jannis',
        };
  }

  @override
  Future<String> undoTripRpc(String tripId, String token) async {
    undoCalls.add((tripId, token));
    if (rpcMissing) throw _missing;
    return undoStatus;
  }

  @override
  Future<String?> currentUserName() async => 'Jannis';

  @override
  Future<bool> listExists(String listId) async {
    if (listExistsError case final e?) throw e;
    if (listGate case final gate?) await gate.future;
    if (switchUserOnListCheck case final next?) userId = next;
    return listThere;
  }

  /// Set: [listExists] waits for it (a slow answer).
  Completer<void>? listGate;

  /// Set: another account is signed in while the list is checked.
  String? switchUserOnListCheck;

  /// Thrown by [listExists] (offline while checking the list).
  Object? listExistsError;

  @override
  Future<String> insertTrip(Map<String, dynamic> row) async {
    _checkColumns(row.keys, prodTripColumns);
    final id = row['id'] as String? ?? 'legacy-1';
    if (insertedTrips.any((t) => (t['id'] ?? 'legacy-1') == id)) {
      throw _duplicate;
    }
    insertedTrips.add(row);
    return id;
  }

  @override
  Future<void> insertTripItems(List<Map<String, dynamic>> rows) async {
    for (final row in rows) {
      _checkColumns(row.keys, prodTripItemColumns);
    }
    if (itemsError case final e?) {
      itemsError = null;
      throw e;
    }
    final known = {for (final r in insertedItems) r['id']};
    if (rows.any((r) => r['id'] != null && known.contains(r['id']))) {
      throw _duplicate; // one statement: nothing of it is written
    }
    insertedItems.addAll(rows);
  }

  /// Ids a member unchecked meanwhile (server state).
  final uncheckedOnServer = <String>{};

  @override
  Future<Set<String>> checkedItemIds(String listId, List<String> itemIds) async =>
      {
        for (final id in itemIds)
          if (!uncheckedOnServer.contains(id) && !removed.contains(id)) id,
      };

  /// The next list removal is done on the server, but its answer is lost.
  bool loseRemoveAnswer = false;

  @override
  Future<void> removeListItems(String listId, List<String> itemIds) async {
    if (removeError case final e?) {
      removeError = null;
      throw e; // never reached the server
    }
    removed.addAll(itemIds);
    if (loseRemoveAnswer) {
      loseRemoveAnswer = false;
      throw Exception('connection lost');
    }
  }

  @override
  Future<void> restoreListItems(
    String listId,
    List<ShoppingItemModel> items,
  ) async => restored.addAll([for (final i in items) i.name]);

  bool amountRpcMissing = false;
  final List<(String, double?)> amountCalls = [];
  final List<(String, String?)> storeCalls = [];
  final List<(String, Map<String, dynamic>)> tripUpdates = [];

  @override
  Future<void> setTripAmountRpc(String tripId, double? totalCost) async {
    if (amountRpcMissing || prodSchema) {
      throw const PostgrestException(message: 'missing', code: 'PGRST202');
    }
    amountCalls.add((tripId, totalCost));
  }

  @override
  Future<void> setTripStoreRpc(String tripId, String? chainId) async {
    if (amountRpcMissing || prodSchema) {
      throw const PostgrestException(message: 'missing', code: 'PGRST202');
    }
    storeCalls.add((tripId, chainId));
  }

  /// Thrown once by the next [updateTrip] / [deleteTrip] (offline).
  Object? updateError;
  Object? deleteError;

  /// Trips deleted already (by another delete): a delete matches no row.
  final goneIds = <String>{};

  @override
  Future<void> updateTrip(String tripId, Map<String, dynamic> values) async {
    tripUpdates.add((tripId, values));
    if (updateError case final e?) {
      updateError = null;
      throw e;
    }
    _checkColumns(values.keys, prodTripColumns);
    for (final row in insertedTrips) {
      if (row['id'] == tripId) row.addAll(values);
    }
  }

  @override
  Future<bool> deleteTrip(String tripId) async {
    deleted.add(tripId);
    if (deleteError case final e?) {
      deleteError = null;
      throw e;
    }
    if (tripId == 'not-mine' || goneIds.contains(tripId)) return false;
    insertedTrips.removeWhere((t) => t['id'] == tripId);
    insertedItems.removeWhere((i) => i['history_id'] == tripId);
    return true;
  }

  @override
  Future<ShoppingHistory?> fetchTrip(String tripId) async {
    if (trips.where((t) => t.id == tripId).firstOrNull case final trip?) {
      return trip;
    }
    final row = insertedTrips.where((t) => t['id'] == tripId).firstOrNull;
    if (row == null) return null;
    return ShoppingHistory.fromJson({
      ...row,
      'items': [
        for (final i in insertedItems)
          if (i['history_id'] == tripId) i,
      ],
    });
  }

  /// Thrown by [fetchTrips] (offline, server error).
  Object? fetchError;

  @override
  Future<List<ShoppingHistory>> fetchTrips({
    int? limit,
    DateTime? before,
  }) async {
    pages.add(before);
    if (fetchError case final e?) throw e;
    final older = [
      for (final t in trips)
        if (before == null || t.completedAt.isBefore(before)) t,
    ];
    return limit == null ? older : older.take(limit).toList();
  }

  @override
  Future<List<ShoppingHistory>> fetchTripsForList(String listId) async => [
    for (final t in trips)
      if (t.listId == listId) t,
  ];

  @override
  Future<void> deleteOwnTrips() async => trips.clear();

  final tracked = <String>[];

  @override
  Future<void> trackPurchases(List<ShoppingItemModel> items) async =>
      tracked.addAll([for (final i in items) i.id]);
}

ShoppingItemModel item(
  String id, {
  bool checked = true,
  double? price,
  double? old,
  String? retailer,
}) => ShoppingItemModel(
  id: id,
  listId: 'l1',
  name: 'Item $id',
  isChecked: checked,
  createdAt: DateTime(2026, 11, 9),
  updatedAt: DateTime(2026, 11, 9),
  price: price,
  priceOldValue: old,
  priceRetailer: retailer,
);

CheckoutRequest request({
  List<ShoppingItemModel>? items,
  String? chainId = 'lidl',
  int? cents,
}) => CheckoutRequest(
  listId: 'l1',
  listName: 'Wocheneinkauf',
  checkedItems: items ?? [item('a'), item('b'), item('c', checked: false)],
  chainId: chainId,
  storeSource: TripStoreSource.list,
  totalCostCents: cents,
);

final _uuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

void main() {
  // The service keeps "Markt ändern" in SharedPreferences (device market).
  setUp(() => SharedPreferences.setMockInitialValues({}));

  fixRound1();

  group('completeTrip with the server function (L1)', () {
    test('sends only checked items, the chain and the typed amount', () async {
      final backend = FakeTripBackend();
      final service = ShoppingHistoryService(backend: backend);

      final result = await service.completeTrip(request(cents: 4280));

      expect(result, isA<CheckoutSaved>());
      final call = backend.rpcCalls.single;
      expect(call['items'], ['a', 'b']);
      expect(call['chain'], 'lidl');
      expect(call['source'], 'list');
      expect(call['cost'], 42.8);
      final saved = result as CheckoutSaved;
      expect(saved.trip.id, 'trip-1');
      expect(saved.trip.storeChainId, 'lidl');
      expect(saved.trip.totalCost, 42.8);
      expect(saved.trip.totalCostSource, 'user');
      expect(saved.trip.totalItems, 2);
      expect(saved.undoToken, 'tok');
      expect(saved.legacy, isFalse);
      expect(backend.insertedTrips, isEmpty, reason: 'no separate inserts');
    });

    test('never takes the amount from offer prices (Bug 7)', () async {
      final backend = FakeTripBackend();
      final service = ShoppingHistoryService(backend: backend);
      final result = await service.completeTrip(
        request(items: [item('a', price: 1.99, old: 2.49)]),
      );
      expect(backend.rpcCalls.single['cost'], isNull);
      expect((result as CheckoutSaved).trip.totalCost, isNull);
    });

    test('an unknown chain id is not stored', () async {
      final backend = FakeTripBackend();
      await ShoppingHistoryService(
        backend: backend,
      ).completeTrip(request(chainId: 'Lidl Freiburg Hbf'));
      expect(backend.rpcCalls.single['chain'], isNull);
      expect(backend.rpcCalls.single['source'], isNull);
    });

    test('a member who was faster comes back as already completed', () async {
      final backend = FakeTripBackend(
        answer: {
          'status': 'already_completed',
          'trip_id': 'lena-trip',
          'completed_by_name': 'Lena',
        },
      );
      final result = await ShoppingHistoryService(
        backend: backend,
      ).completeTrip(request());
      expect(result, isA<CheckoutAlreadyCompleted>());
      expect((result as CheckoutAlreadyCompleted).byName, 'Lena');
      expect(result.tripId, 'lena-trip');
    });

    test('a deleted list comes back as list gone', () async {
      final backend = FakeTripBackend(answer: {'status': 'list_gone'});
      expect(
        await ShoppingHistoryService(backend: backend).completeTrip(request()),
        isA<CheckoutListGone>(),
      );
    });

    test('nothing checked never calls the server', () async {
      final backend = FakeTripBackend();
      final result = await ShoppingHistoryService(
        backend: backend,
      ).completeTrip(request(items: [item('a', checked: false)]));
      expect(result, isA<CheckoutNothingChecked>());
      expect(backend.rpcCalls, isEmpty);
    });

    test('a network error is thrown, not hidden', () async {
      final backend = FakeTripBackend()..rpcError = Exception('offline');
      expect(
        ShoppingHistoryService(backend: backend).completeTrip(request()),
        throwsException,
      );
    });
  });

  group('completeTrip without the migration (fallback)', () {
    test('saves with today\'s inserts and removes the items', () async {
      final backend = FakeTripBackend(rpcMissing: true);
      final result = await ShoppingHistoryService(
        backend: backend,
      ).completeTrip(request(cents: 1000));

      final saved = result as CheckoutSaved;
      expect(saved.legacy, isTrue);
      expect(saved.trip.id, backend.insertedTrips.single['id']);
      expect(saved.trip.id, matches(_uuid), reason: 'a fresh client id');
      expect(saved.restoreItems.map((i) => i.id), ['a', 'b']);
      final row = backend.insertedTrips.single;
      expect(row.containsKey('store_chain'), isFalse, reason: 'old schema');
      expect(row['total_cost'], 10.0);
      expect(row['total_items'], 2);
      expect(backend.insertedItems, hasLength(2));
      expect(
        backend.insertedItems.first['price_retailer'],
        'Lidl',
        reason: 'the market goes into the retailer as before',
      );
      expect(backend.removed, ['a', 'b']);
    });

    test('I3: a run-time error of the applied function falls back too', () async {
      final backend = FakeTripBackend()
        ..rpcError = const PostgrestException(
          message: 'column "x" of relation "shopping_items" does not match',
          code: '42804',
        );
      final saved = await ShoppingHistoryService(
        backend: backend,
      ).completeTrip(request(cents: 1000)) as CheckoutSaved;
      expect(saved.legacy, isTrue);
      expect(backend.insertedTrips, hasLength(1));
    });

    test('I3: a refusal (not a member) is not retried with inserts', () async {
      final backend = FakeTripBackend()
        ..rpcError = const PostgrestException(message: 'not a member', code: '42501');
      await expectLater(
        ShoppingHistoryService(backend: backend).completeTrip(request()),
        throwsA(isA<PostgrestException>()),
      );
      expect(backend.insertedTrips, isEmpty);
    });

    test('keeps an item\'s own offer retailer', () async {
      final backend = FakeTripBackend(rpcMissing: true);
      await ShoppingHistoryService(backend: backend).completeTrip(
        request(items: [item('a', price: 1, old: 2, retailer: 'REWE')]),
      );
      expect(backend.insertedItems.single['price_retailer'], 'REWE');
    });

    test('an item a member unchecked meanwhile stays on the list (I1)', () async {
      final backend = FakeTripBackend(rpcMissing: true)..uncheckedOnServer.add('b');
      final saved = await ShoppingHistoryService(
        backend: backend,
      ).completeTrip(request()) as CheckoutSaved;
      expect(backend.removed, ['a']);
      expect(backend.insertedItems.map((r) => r['name']), ['Item a']);
      expect(backend.insertedTrips.single['total_items'], 1);
      expect(saved.restoreItems.map((i) => i.id), ['a']);
    });

    test('everything taken back meanwhile: nothing saved', () async {
      final backend = FakeTripBackend(rpcMissing: true)
        ..uncheckedOnServer.addAll(['a', 'b']);
      expect(
        await ShoppingHistoryService(backend: backend).completeTrip(request()),
        isA<CheckoutNothingChecked>(),
      );
      expect(backend.insertedTrips, isEmpty);
      expect(backend.removed, isEmpty);
    });

    test('a list that is gone saves nothing', () async {
      final backend = FakeTripBackend(rpcMissing: true)..listThere = false;
      final result = await ShoppingHistoryService(
        backend: backend,
      ).completeTrip(request());
      expect(result, isA<CheckoutListGone>());
      expect(backend.insertedTrips, isEmpty);
    });
  });

  group('undoTrip', () {
    test('uses the token with the server function', () async {
      final backend = FakeTripBackend();
      final service = ShoppingHistoryService(backend: backend);
      final saved = await service.completeTrip(request()) as CheckoutSaved;

      expect(await service.undoTrip(saved), UndoTripResult.undone);
      expect(backend.undoCalls.single, ('trip-1', 'tok'));
    });

    test('a refusal (split by a member) is reported', () async {
      final backend = FakeTripBackend()..undoStatus = 'split_by_other';
      final service = ShoppingHistoryService(backend: backend);
      final saved = await service.completeTrip(request()) as CheckoutSaved;
      expect(await service.undoTrip(saved), UndoTripResult.refused);
    });

    test('fallback: deletes the trip and puts the items back', () async {
      final backend = FakeTripBackend(rpcMissing: true);
      final service = ShoppingHistoryService(backend: backend);
      final saved = await service.completeTrip(request()) as CheckoutSaved;

      expect(await service.undoTrip(saved), UndoTripResult.undone);
      expect(backend.restored, ['Item a', 'Item b']);
      expect(backend.deleted, [saved.trip.id]);
      expect(backend.undoCalls, isEmpty);
    });
  });

  test('isMissingServerFeature knows the PostgREST codes only', () {
    expect(
      isMissingServerFeature(
        const PostgrestException(message: 'x', code: 'PGRST202'),
      ),
      isTrue,
    );
    expect(
      isMissingServerFeature(
        const PostgrestException(
          message: 'column "store_chain" does not exist',
          code: '42703',
        ),
      ),
      isTrue,
    );
    expect(
      isMissingServerFeature(
        const PostgrestException(message: 'not a member', code: '42501'),
      ),
      isFalse,
    );
    expect(isMissingServerFeature(Exception('offline')), isFalse);
  });

  test('deleteHistory throws when no row was deleted (Bug 4)', () async {
    final service = ShoppingHistoryService(
      backend: FakeTripBackend()
        ..trips = [
          ShoppingHistory(
            id: 'not-mine',
            userId: 'lena',
            listName: 'WG',
            totalItems: 1,
            completedAt: DateTime(2026, 11, 9),
          ),
        ],
    );
    await service.deleteHistory('mine');
    expect(service.deleteHistory('not-mine'), throwsStateError);
  });

  test('the history\'s own delete counts a trip already gone as done', () async {
    final backend = FakeTripBackend()..goneIds.add('t9');
    await ShoppingHistoryService(backend: backend).deleteHistory(
      't9',
      goneIsDone: true,
    );
    expect(backend.deleted, ['t9']);
  });

  test('fix round 4: for Avo a trip that never existed is not deleted', () async {
    final backend = FakeTripBackend()
      ..goneIds.add('ghost')
      ..trips = [
        ShoppingHistory(
          id: 'not-mine',
          userId: 'lena',
          listName: 'WG',
          totalItems: 1,
          completedAt: DateTime(2026, 11, 9),
        ),
      ];
    final service = ShoppingHistoryService(backend: backend);
    await expectLater(service.deleteHistory('ghost'), throwsStateError);
    await expectLater(
      service.deleteHistory('not-mine', goneIsDone: true),
      throwsStateError,
      reason: "someone else's trip is still no success (Bug 4)",
    );
  });

  group('fix round 4: a resend never deletes stored item rows', () {
    const tripId = '7f9c2ba4-1e4b-4f0a-9d3c-2a1b0c9d8e7f';
    final changed = request(cents: 2500, chainId: 'rewe');
    late SharedPreferences prefs;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
    });

    ShoppingHistoryService serviceOf(FakeTripBackend backend) =>
        ShoppingHistoryService(
          backend: backend,
          storeOverrides: TripStoreOverrides(prefs: () async => prefs),
        );

    List<String?> retailers(FakeTripBackend backend) => [
      for (final row in backend.insertedItems)
        row['price_retailer'] as String?,
    ];

    List<String?> names(FakeTripBackend backend) => [
      for (final row in backend.insertedItems) row['name'] as String?,
    ];

    /// The resend's amount and market; the rows of the first try (at Lidl)
    /// stay as they were stored.
    Future<void> expectNewContentOldRows(
      FakeTripBackend backend,
      ShoppingHistoryService service,
      CheckoutResult result,
    ) async {
      final saved = result as CheckoutSaved;
      expect(saved.trip.id, tripId);
      expect(saved.trip.totalCost, 25.0);
      expect(saved.trip.storeChainId, 'rewe');
      expect(saved.trip.items, hasLength(2));
      expect(saved.trip.totalItems, 2);
      expect(backend.insertedTrips, hasLength(1), reason: 'no second trip');
      expect(backend.insertedTrips.single['total_cost'], 25.0);
      expect(names(backend), ['Item a', 'Item b']);
      expect(retailers(backend), ['Lidl', 'Lidl'], reason: 'rows kept');
      final read = (await service.getTrip(tripId))!;
      expect(read.totalCost, 25.0, reason: 'the server has the new amount');
      expect(read.storeChainId, 'rewe', reason: 'the market, on the device');
      expect(read.items, hasLength(2));
      expect(backend.deleted, isEmpty, reason: 'the trip is never deleted');
    }

    test('row and items stored, list not cleared: new amount and market', () async {
      final backend = FakeTripBackend(prodSchema: true)
        ..removeError = Exception('connection lost');
      final service = serviceOf(backend);
      await expectLater(
        service.completeTrip(request(cents: 1000), tripId: tripId),
        throwsException,
      );
      expect(backend.insertedTrips.single['total_cost'], 10.0);

      final result = await service.completeTrip(changed, tripId: tripId);
      await expectNewContentOldRows(backend, service, result);
      expect(backend.removed, ['a', 'b']);
      expect(
        (result as CheckoutSaved).restoreItems.map((i) => i.id),
        ['a', 'b'],
      );
    });

    test('everything stored, only the answer lost: new amount and market', () async {
      final backend = FakeTripBackend(prodSchema: true)
        ..loseRemoveAnswer = true;
      final service = serviceOf(backend);
      await expectLater(
        service.completeTrip(request(cents: 1000), tripId: tripId),
        throwsException,
      );

      final result = await service.completeTrip(changed, tripId: tripId);
      await expectNewContentOldRows(backend, service, result);
      expect(backend.removed, ['a', 'b'], reason: 'removed once');
    });

    test('N1: an insert failing after a market change loses nothing', () async {
      // The first try saves a (b was taken back meanwhile) and removes it
      // from the list; its answer is lost.
      final backend = FakeTripBackend(prodSchema: true)
        ..uncheckedOnServer.add('b')
        ..loseRemoveAnswer = true;
      final service = serviceOf(backend);
      await expectLater(
        service.completeTrip(request(cents: 1000), tripId: tripId),
        throwsException,
      );
      expect(backend.removed, ['a']);

      // b is checked again; the resend at REWE cannot write b's row.
      backend
        ..uncheckedOnServer.clear()
        ..itemsError = Exception('connection lost');
      await expectLater(
        service.completeTrip(changed, tripId: tripId),
        throwsException,
      );
      expect(backend.insertedTrips, hasLength(1), reason: 'the trip stays');
      expect(names(backend), ['Item a']);
      expect(retailers(backend), ['Lidl']);
      expect(backend.removed, ['a'], reason: 'b stays on the list');

      // The next try completes the trip.
      final result =
          await service.completeTrip(changed, tripId: tripId) as CheckoutSaved;
      expect(backend.deleted, isEmpty);
      expect(names(backend), ['Item a', 'Item b']);
      expect(retailers(backend), ['Lidl', 'REWE'], reason: 'only b at REWE');
      expect(backend.insertedTrips.single['total_items'], 2);
      expect(backend.insertedTrips.single['total_cost'], 25.0);
      expect(backend.removed, ['a', 'b']);
      expect(result.trip.items, hasLength(2));
      expect(result.trip.totalItems, 2);
      expect(result.trip.totalCost, 25.0);
      expect(result.trip.storeChainId, 'rewe');
      expect(result.restoreItems.map((i) => i.id), ['a', 'b']);
      final read = (await service.getTrip(tripId))!;
      expect(read.storeChainId, 'rewe');
      expect(read.items, hasLength(2));
    });

    test('N1: a failing write after everything was saved keeps the trip', () async {
      final backend = FakeTripBackend(prodSchema: true)
        ..loseRemoveAnswer = true;
      final service = serviceOf(backend);
      await expectLater(
        service.completeTrip(request(cents: 1000), tripId: tripId),
        throwsException,
      );

      backend.updateError = Exception('offline');
      await expectLater(
        service.completeTrip(changed, tripId: tripId),
        throwsException,
      );
      expect(backend.deleted, isEmpty);
      expect(names(backend), ['Item a', 'Item b']);
      expect(backend.insertedTrips.single['total_cost'], 10.0);

      final result = await service.completeTrip(changed, tripId: tripId);
      await expectNewContentOldRows(backend, service, result);
    });

    test('N2: a lost answer and a newly checked item keep a and b', () async {
      final backend = FakeTripBackend(prodSchema: true)
        ..loseRemoveAnswer = true;
      final service = serviceOf(backend);
      await expectLater(
        service.completeTrip(request(), tripId: tripId),
        throwsException,
      );
      expect(backend.removed, ['a', 'b']);

      // c was checked since; the resend carries all three.
      final result = await service.completeTrip(
        request(items: [item('a'), item('b'), item('c')]),
        tripId: tripId,
      ) as CheckoutSaved;
      expect(names(backend), ['Item a', 'Item b', 'Item c']);
      expect(backend.insertedTrips.single['total_items'], 3);
      expect(backend.removed, ['a', 'b', 'c']);
      expect(result.trip.totalItems, 3);
      expect(
        result.trip.items.map((i) => i.name),
        ['Item a', 'Item b', 'Item c'],
      );
      expect(
        result.restoreItems.map((i) => i.id),
        ['a', 'b', 'c'],
        reason: 'an undo puts all three back',
      );
      expect((await service.getTrip(tripId))!.items, hasLength(3));
    });

    test('a duplicate key on the added rows counts only when all are stored', () async {
      final backend = FakeTripBackend(prodSchema: true)
        ..loseRemoveAnswer = true;
      final service = serviceOf(backend);
      await expectLater(
        service.completeTrip(request(), tripId: tripId),
        throwsException,
      );
      final three = request(items: [item('a'), item('b'), item('c')]);
      backend.itemsError = const PostgrestException(
        message: 'duplicate key value violates unique constraint',
        code: '23505',
      );
      await expectLater(
        service.completeTrip(three, tripId: tripId),
        throwsA(isA<PostgrestException>()),
      );
      expect(backend.removed, ['a', 'b'], reason: 'c is not in the trip');

      expect(
        await service.completeTrip(three, tripId: tripId),
        isA<CheckoutSaved>(),
      );
      expect(names(backend), ['Item a', 'Item b', 'Item c']);
      expect(backend.removed, ['a', 'b', 'c']);
    });

    test('a smaller cart keeps the rows already stored', () async {
      final backend = FakeTripBackend(prodSchema: true)
        ..removeError = Exception('connection lost');
      final service = serviceOf(backend);
      await expectLater(
        service.completeTrip(request(), tripId: tripId),
        throwsException,
      );

      final result = await service.completeTrip(
        request(items: [item('a')]),
        tripId: tripId,
      ) as CheckoutSaved;
      expect(names(backend), ['Item a', 'Item b']);
      expect(backend.insertedTrips.single['total_items'], 2);
      expect(result.trip.totalItems, 2);
      expect(result.trip.items, hasLength(2));
      expect(backend.removed, ['a'], reason: 'b stays on the list');
    });

    test('the market of the last resend wins, also back or "Kein Markt"', () async {
      final backend = FakeTripBackend(prodSchema: true)
        ..loseRemoveAnswer = true;
      final service = serviceOf(backend);
      await expectLater(
        service.completeTrip(request(), tripId: tripId),
        throwsException,
      );

      await service.completeTrip(request(chainId: 'rewe'), tripId: tripId);
      expect((await service.getTrip(tripId))!.storeChainId, 'rewe');

      final back =
          await service.completeTrip(request(), tripId: tripId) as CheckoutSaved;
      expect(back.trip.storeChainId, 'lidl');
      expect((await service.getTrip(tripId))!.storeChainId, 'lidl');

      final none = await service.completeTrip(
        request(chainId: null),
        tripId: tripId,
      ) as CheckoutSaved;
      expect(none.trip.storeChainId, isNull);
      expect(
        ShoppingHistory.fromJson(none.trip.toCacheJson()).storeChainId,
        isNull,
        reason: 'also after the history cache',
      );
      expect((await service.getTrip(tripId))!.storeChainId, isNull);
      expect(retailers(backend), ['Lidl', 'Lidl'], reason: 'rows unchanged');
    });

    test('a failing write is a failed send that leaves the list alone', () async {
      final backend = FakeTripBackend(prodSchema: true)
        ..removeError = Exception('connection lost');
      final service = serviceOf(backend);
      await expectLater(
        service.completeTrip(request(cents: 1000), tripId: tripId),
        throwsException,
      );

      backend.updateError = Exception('offline');
      await expectLater(
        service.completeTrip(changed, tripId: tripId),
        throwsException,
      );
      expect(backend.removed, isEmpty, reason: 'the items stay checked');

      final result = await service.completeTrip(changed, tripId: tripId);
      await expectNewContentOldRows(backend, service, result);
      expect(backend.removed, ['a', 'b']);
    });

    test('an unchanged resend writes nothing extra', () async {
      final backend = FakeTripBackend(prodSchema: true)
        ..removeError = Exception('connection lost');
      final service = serviceOf(backend);
      await expectLater(
        service.completeTrip(request(cents: 1000), tripId: tripId),
        throwsException,
      );
      final result = await service.completeTrip(
        request(cents: 1000),
        tripId: tripId,
      );
      expect(result, isA<CheckoutSaved>());
      expect((result as CheckoutSaved).trip.storeChainId, 'lidl');
      expect(backend.tripUpdates, isEmpty);
      expect(backend.insertedItems, hasLength(2));
      expect(
        prefs.getString(TripStoreOverrides.key('me')),
        isNull,
        reason: 'no market kept on the device',
      );
    });
  });

  group('on the production schema (no b_trip_checkout, A-V22)', () {
    const tripId = '7f9c2ba4-1e4b-4f0a-9d3c-2a1b0c9d8e7f';

    test('the fallback insert writes the client trip id and item ids', () async {
      final backend = FakeTripBackend(prodSchema: true);
      final saved = await ShoppingHistoryService(backend: backend)
          .completeTrip(request(cents: 1000), tripId: tripId) as CheckoutSaved;

      expect(saved.trip.id, tripId);
      expect(backend.insertedTrips.single['id'], tripId);
      final ids = [for (final i in backend.insertedItems) i['id'] as String];
      expect(ids, hasLength(2));
      expect(ids.every(_uuid.hasMatch), isTrue);
      expect(ids.toSet(), hasLength(2));
      expect(
        backend.insertedItems.every((i) => i['history_id'] == tripId),
        isTrue,
      );
    });

    test('a retry after the server saved everything is no second trip', () async {
      final backend = FakeTripBackend(prodSchema: true)..loseRemoveAnswer = true;
      final service = ShoppingHistoryService(backend: backend);
      await expectLater(
        service.completeTrip(request(), tripId: tripId),
        throwsException,
        reason: 'the answer of the last step is lost',
      );

      final again = await service.completeTrip(request(), tripId: tripId);
      expect(again, isA<CheckoutSaved>());
      expect((again as CheckoutSaved).trip.id, tripId);
      expect(again.legacy, isTrue);
      expect(again.restoreItems.map((i) => i.id), ['a', 'b']);
      expect(backend.insertedTrips, hasLength(1));
      expect(backend.insertedItems, hasLength(2));
    });

    test('a retry after only the trip row was stored adds the items once', () async {
      final backend = FakeTripBackend(prodSchema: true)
        ..itemsError = Exception('connection lost');
      final service = ShoppingHistoryService(backend: backend);
      await expectLater(
        service.completeTrip(request(), tripId: tripId),
        throwsException,
      );
      expect(backend.insertedTrips, hasLength(1));
      expect(backend.insertedItems, isEmpty);

      final again = await service.completeTrip(request(), tripId: tripId);
      expect(again, isA<CheckoutSaved>());
      expect(backend.insertedTrips, hasLength(1), reason: '23505 is success');
      expect(backend.insertedItems, hasLength(2));
      expect(backend.removed, ['a', 'b']);
    });

    test('a retry after trip and items, before the list removal', () async {
      final backend = FakeTripBackend(prodSchema: true)
        ..removeError = Exception('connection lost');
      final service = ShoppingHistoryService(backend: backend);
      await expectLater(
        service.completeTrip(request(), tripId: tripId),
        throwsException,
      );
      expect(backend.insertedItems, hasLength(2));

      final again = await service.completeTrip(request(), tripId: tripId);
      expect(again, isA<CheckoutSaved>());
      expect(backend.insertedTrips, hasLength(1));
      expect(backend.insertedItems, hasLength(2), reason: 'not twice');
      expect(backend.removed, ['a', 'b']);
    });

    test('a stored trip without items whose items are gone is cleaned up', () async {
      final backend = FakeTripBackend(prodSchema: true)
        ..itemsError = Exception('connection lost');
      final service = ShoppingHistoryService(backend: backend);
      await expectLater(
        service.completeTrip(request(), tripId: tripId),
        throwsException,
      );
      backend.uncheckedOnServer.addAll(['a', 'b']);

      expect(
        await service.completeTrip(request(), tripId: tripId),
        isA<CheckoutNothingChecked>(),
      );
      expect(backend.deleted, [tripId]);
      expect(backend.insertedTrips, isEmpty);
    });

    test('undo writes only existing columns and deletes the own trip', () async {
      final backend = FakeTripBackend(prodSchema: true);
      final service = ShoppingHistoryService(backend: backend);
      final saved = await service.completeTrip(
        request(),
        tripId: tripId,
      ) as CheckoutSaved;

      expect(await service.undoTrip(saved), UndoTripResult.undone);
      expect(backend.restored, ['Item a', 'Item b']);
      expect(backend.deleted, [tripId]);
      expect(backend.undoCalls, isEmpty, reason: 'no token without the RPC');
    });

    for (final code in ['42703', 'PGRST204']) {
      test('setTripAmount writes only total_cost ($code)', () async {
        final backend = FakeTripBackend(prodSchema: true)
          ..missingColumnCode = code;
        final service = ShoppingHistoryService(backend: backend);

        expect(await service.setTripAmount('t1', 1250), isFalse);
        expect(backend.tripUpdates.last.$1, 't1');
        expect(backend.tripUpdates.last.$2, {'total_cost': 12.5});

        expect(await service.setTripAmount('t1', null), isFalse);
        expect(backend.tripUpdates.last.$2, {'total_cost': null});
      });

      test('"Markt ändern" is kept on the device when the server cannot ($code)', () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final backend = FakeTripBackend(prodSchema: true)
          ..missingColumnCode = code
          ..trips = [
            ShoppingHistory.fromJson({
              'id': 't1',
              'user_id': 'me',
              'list_id': 'l1',
              'list_name': 'L',
              'total_items': 1,
              'completed_at': '2026-11-09T10:00:00Z',
              'items': [
                {
                  'id': 'i1',
                  'history_id': 't1',
                  'name': 'Milch',
                  'price_retailer': 'Lidl',
                },
              ],
            }),
          ];
        final service = ShoppingHistoryService(
          backend: backend,
          storeOverrides: TripStoreOverrides(prefs: () async => prefs),
        );
        expect((await service.getTrip('t1'))!.storeChainId, 'lidl');

        await service.setTripStore('t1', 'rewe');
        expect((await service.getHistoryPage()).single.storeChainId, 'rewe');
        expect((await service.getTrip('t1'))!.storeSource, 'user');
        expect((await service.getRecentHistory()).single.storeChainId, 'rewe');
        expect((await service.getShoppingHistory()).single.storeChainId, 'rewe');
        expect(
          (await service.getHistoryForList('l1')).single.storeChainId,
          'rewe',
        );

        await service.setTripStore('t1', null);
        final none = (await service.getTrip('t1'))!;
        expect(none.storeChainId, isNull, reason: '"Kein Markt" stays');
        expect(
          ShoppingHistory.fromJson(none.toCacheJson()).storeChainId,
          isNull,
          reason: 'also after the history cache',
        );

        // Another account on the device does not see it.
        backend.userId = 'lena';
        expect((await service.getTrip('t1'))!.storeChainId, 'lidl');
      });
    }

    test('with set_trip_store the device override is dropped again', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final overrides = TripStoreOverrides(prefs: () async => prefs);
      final backend = FakeTripBackend()
        ..trips = [
          ShoppingHistory(
            id: 't1',
            userId: 'me',
            listName: 'L',
            totalItems: 1,
            completedAt: DateTime(2026, 11, 9),
            storeChainId: 'aldi-sued', // from the items' retailer
          ),
        ];
      await overrides.set('me', 't1', 'rewe');
      final service = ShoppingHistoryService(
        backend: backend,
        storeOverrides: overrides,
      );
      expect((await service.getTrip('t1'))!.storeChainId, 'rewe');

      await service.setTripStore('t1', 'aldi-sued');
      expect(backend.storeCalls.single, ('t1', 'aldi-sued'));
      expect((await service.getTrip('t1'))!.storeChainId, 'aldi-sued');
    });

    test('a refusal of set_trip_store is thrown, nothing kept on the device', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final backend = _RefusingStoreBackend();
      final service = ShoppingHistoryService(
        backend: backend,
        storeOverrides: TripStoreOverrides(prefs: () async => prefs),
      );
      await expectLater(
        service.setTripStore('t1', 'rewe'),
        throwsA(isA<PostgrestException>()),
      );
      expect(prefs.getKeys(), isEmpty);
    });
  });

  group('ShoppingHistory.fromJson (L2)', () {
    Map<String, dynamic> row({
      String? chain,
      String? source,
      List<String?> retailers = const [],
    }) => {
      'id': 't',
      'user_id': 'me',
      'list_name': 'L',
      'total_items': retailers.length,
      'completed_at': '2026-11-09T10:00:00Z',
      'store_chain': chain,
      'store_source': source,
      'items': [
        for (var i = 0; i < retailers.length; i++)
          {
            'id': 'i$i',
            'history_id': 't',
            'name': 'n$i',
            'price_retailer': retailers[i],
          },
      ],
    };

    test('reads the stored chain id', () {
      expect(ShoppingHistory.fromJson(row(chain: 'rewe')).storeChainId, 'rewe');
    });

    test('normalises old OSM names through the chain directory', () {
      final trip = ShoppingHistory.fromJson(
        row(retailers: ['Lidl Freiburg-Haslach', 'LIDL', 'REWE']),
      );
      expect(trip.storeChainId, 'lidl');
    });

    test('round-trips through the cache json', () {
      final trip = ShoppingHistory.fromJson(row(chain: 'lidl', retailers: ['Lidl']));
      final again = ShoppingHistory.fromJson(trip.toCacheJson());
      expect(again, trip);
    });

    test('I2: "Kein Markt" stays without a market, also after the cache', () {
      final none = ShoppingHistory.fromJson(row(source: 'user', retailers: ['Lidl']));
      expect(none.storeChainId, isNull);
      final cleared = ShoppingHistory.fromJson(
        row(chain: 'lidl', retailers: ['Lidl']),
      ).copyWith(clearStore: true);
      expect(cleared.storeSource, 'user');
      expect(ShoppingHistory.fromJson(cleared.toCacheJson()).storeChainId, isNull);
    });
  });

  group('totalSavingsOf counts only offers of the trip\'s market (L4)', () {
    ShoppingHistory trip(String? chain, List<(String?, double, double)> items) =>
        ShoppingHistory(
          id: 't',
          userId: 'me',
          listName: 'L',
          totalItems: items.length,
          completedAt: DateTime(2026, 11, 9),
          storeChainId: chain,
          items: [
            for (final (retailer, price, old) in items)
              ShoppingHistoryItem(
                id: '$retailer$price',
                historyId: 't',
                name: 'x',
                price: price,
                priceOldValue: old,
                priceRetailer: retailer,
              ),
          ],
        );

    test('another chain\'s offer saves nothing at this market', () {
      final t = trip('lidl', [('Lidl', 1.0, 2.0), ('REWE', 1.0, 3.0)]);
      expect(totalSavingsOf([t]), closeTo(1.0, 0.001));
    });

    test('without a market every offer counts as before', () {
      final t = trip(null, [('Lidl', 1.0, 2.0), ('REWE', 1.0, 3.0)]);
      expect(totalSavingsOf([t]), closeTo(3.0, 0.001));
    });
  });
}

/// Fix round 1 of A-V22: nothing that is not a definite server answer may
/// drop a waiting trip.
void fixRound1() {
  group('A-V22 fix round 1', () {
    const tripId = '7f9c2ba4-1e4b-4f0a-9d3c-2a1b0c9d8e7f';

    group('SupabaseTripHistoryBackend.listExists', () {
      SupabaseTripHistoryBackend backend(MockClientHandler handle) =>
          SupabaseTripHistoryBackend(
            client: SupabaseClient(
              'http://localhost:54321',
              'anon',
              httpClient: MockClient(handle),
              authOptions: const AuthClientOptions(autoRefreshToken: false),
            ),
          );

      // Like a real answer: MockClient hands on `response.request`, and
      // postgrest reads the request's method from it.
      http.Response answer(http.Request request, Object body, int status) =>
          http.Response(
            jsonEncode(body),
            status,
            headers: {'content-type': 'application/json'},
            request: request,
          );

      test('a network error is thrown, never read as "list gone"', () async {
        final b = backend((request) async {
          throw http.ClientException('offline');
        });
        await expectLater(b.listExists('l1'), throwsA(isA<Exception>()));
      });

      test('a server error is thrown too', () async {
        final b = backend(
          (request) async => answer(request, {
            'code': '500',
            'message': 'upstream',
          }, 503),
        );
        await expectLater(
          b.listExists('l1'),
          throwsA(isA<PostgrestException>()),
        );
      });

      test('no visible row means gone, a row means there', () async {
        final asked = <Uri>[];
        var rows = <Map<String, Object?>>[];
        final b = backend((request) async {
          asked.add(request.url);
          return answer(request, rows, 200);
        });
        expect(await b.listExists('l1'), isFalse);
        rows = [
          {'id': 'l1'},
        ];
        expect(await b.listExists('l1'), isTrue);
        expect(asked.first.path, endsWith('/shopping_lists'));
        expect(asked.first.queryParameters['id'], 'eq.l1');
      });
    });

    test('a network error while checking the list keeps the checkout', () async {
      final backend = FakeTripBackend(prodSchema: true)
        ..listExistsError = Exception('offline');
      await expectLater(
        ShoppingHistoryService(backend: backend).completeTrip(
          request(),
          tripId: tripId,
        ),
        throwsException,
      );
      expect(backend.insertedTrips, isEmpty);
    });

    test('an unknown answer of the function is thrown, not "nothing checked"', () async {
      final unknown = FakeTripBackend(answer: {'status': 'maintenance'});
      await expectLater(
        ShoppingHistoryService(backend: unknown).completeTrip(request()),
        throwsA(isA<FormatException>()),
      );
      final none = FakeTripBackend(answer: {'status': 'nothing_checked'});
      expect(
        await ShoppingHistoryService(backend: none).completeTrip(request()),
        isA<CheckoutNothingChecked>(),
      );
    });

    test('a delayed trip keeps the time of "Einkauf speichern"', () async {
      final backend = FakeTripBackend(prodSchema: true);
      final at = DateTime.utc(2026, 11, 20, 9, 15);
      final saved = await ShoppingHistoryService(backend: backend).completeTrip(
        request(),
        tripId: tripId,
        completedAt: at.toLocal(),
      ) as CheckoutSaved;
      expect(
        backend.insertedTrips.single['completed_at'],
        '2026-11-20T09:15:00.000Z',
      );
      expect(saved.trip.completedAt.isAtSameMomentAs(at), isTrue);
    });

    test('an expired login is no refusal; a missing right is', () {
      for (final code in ['PGRST301', 'PGRST302', '401']) {
        expect(
          isPermanentRefusal(
            PostgrestException(message: 'JWT expired', code: code),
          ),
          isFalse,
          reason: code,
        );
      }
      for (final code in ['42501', '22023', 'P0001', '403']) {
        expect(
          isPermanentRefusal(PostgrestException(message: 'no', code: code)),
          isTrue,
          reason: code,
        );
      }
      expect(isPermanentRefusal(Exception('offline')), isFalse);
    });

    group('fix round 2: another account signs in during a send', () {
      test('the fallback stops instead of reading "list gone"', () async {
        final backend = FakeTripBackend(prodSchema: true)
          ..switchUserOnListCheck = 'lena'
          ..listThere = false; // Lena cannot see my list
        await expectLater(
          ShoppingHistoryService(backend: backend).completeTrip(
            request(),
            tripId: tripId,
            forUser: 'me',
          ),
          throwsA(isA<AccountChangedException>()),
        );
        expect(backend.insertedTrips, isEmpty);
      });

      test('nothing is sent for the old account once another is in', () async {
        final backend = FakeTripBackend()..userId = 'lena';
        await expectLater(
          ShoppingHistoryService(backend: backend).completeTrip(
            request(),
            forUser: 'me',
          ),
          throwsA(isA<AccountChangedException>()),
        );
        expect(backend.rpcCalls, isEmpty);
      });

      test('the function answering for the new account is no refusal', () async {
        final backend = _SwitchingRpcBackend();
        await expectLater(
          ShoppingHistoryService(backend: backend).completeTrip(
            request(),
            forUser: 'me',
          ),
          throwsA(isA<AccountChangedException>()),
        );
      });
    });

    test('a market the server keeps wins over the device and drops it', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final overrides = TripStoreOverrides(prefs: () async => prefs);
      await overrides.set('me', 't1', 'rewe');
      await overrides.set('me', 't2', null);
      final backend = FakeTripBackend()
        ..trips = [
          ShoppingHistory(
            id: 't1',
            userId: 'me',
            listName: 'L',
            totalItems: 1,
            completedAt: DateTime(2026, 11, 9),
            storeChainId: 'aldi-sued',
            storeSource: 'user', // set on the server (migration applied)
          ),
          ShoppingHistory(
            id: 't2',
            userId: 'me',
            listName: 'L',
            totalItems: 1,
            completedAt: DateTime(2026, 11, 8),
            storeChainId: 'lidl', // from the items, no server market
          ),
        ];
      final service = ShoppingHistoryService(
        backend: backend,
        storeOverrides: overrides,
      );

      final page = await service.getHistoryPage();
      expect(page.first.storeChainId, 'aldi-sued', reason: 'server wins');
      expect(page.last.storeChainId, isNull, reason: '"Kein Markt" stays');
      final later = await overrides.apply('me', [
        ShoppingHistory(
          id: 't1',
          userId: 'me',
          listName: 'L',
          totalItems: 1,
          completedAt: DateTime(2026, 11, 9),
        ),
      ]);
      expect(
        later.single.storeChainId,
        isNull,
        reason: 'the stale device choice is gone',
      );
    });
  });
}

/// `complete_shopping_trip` runs while another account signs in, so it
/// answers "list gone" for that account.
class _SwitchingRpcBackend extends FakeTripBackend {
  _SwitchingRpcBackend() : super(answer: {'status': 'list_gone'});

  @override
  Future<Map<String, dynamic>> completeTripRpc({
    required String listId,
    required List<String> itemIds,
    String? chainId,
    String? storeSource,
    double? totalCost,
    required bool splitPlanned,
  }) async {
    userId = 'lena';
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

/// `set_trip_store` exists, but the person may not change the market.
class _RefusingStoreBackend extends FakeTripBackend {
  @override
  Future<void> setTripStoreRpc(String tripId, String? chainId) async {
    throw const PostgrestException(message: 'not allowed', code: '42501');
  }
}
