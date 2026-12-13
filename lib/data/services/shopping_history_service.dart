import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import 'package:shoply/data/models/shopping_history.dart';
import 'package:shoply/data/models/shopping_item_model.dart';
import 'package:shoply/data/models/trip_checkout.dart';
import 'package:shoply/data/repositories/item_repository.dart';
import 'package:shoply/data/services/purchase_tracking_service.dart';
import 'package:shoply/data/services/store_chain_directory.dart';
import 'package:shoply/data/services/supabase_service.dart';
import 'package:shoply/data/services/trip_split_math.dart';
import 'package:shoply/data/services/trip_store_overrides.dart';

/// Whether [error] says a server function or column of a newer migration
/// is missing (`PGRST202` function not in the schema cache, `42883`
/// undefined function, `PGRST204` / `42703` unknown column). Then the
/// services fall back to today's writes, so saving never blocks on a
/// migration the owner has not applied yet.
bool isMissingServerFeature(Object error) {
  if (error is! PostgrestException) return false;
  const codes = {'PGRST202', '42883', 'PGRST204', '42703'};
  if (codes.contains(error.code)) return true;
  final message = error.message.toLowerCase();
  return message.contains('could not find the function') ||
      (message.contains('column') && message.contains('does not exist'));
}

/// An applied server function that fails at run time (a schema it does not
/// match, a bug): the database answered with an error that is neither a
/// permission, auth nor input error. The function ran in one transaction,
/// so nothing was written and the old path can take over (B8 final review
/// I3). Network errors are not [PostgrestException]s and stay errors.
bool isServerFunctionFault(Object error) {
  if (error is! PostgrestException) return false;
  const refusals = {'28000', '42501', '22023', 'P0001', 'PGRST301', '401', '403'};
  return !refusals.contains(error.code);
}

/// A refusal that trying again will not change (not allowed, invalid
/// input): the outbox waits for a tap or the next start instead of
/// retrying every minute (A-V22). An expired or missing login (`PGRST301`,
/// `PGRST302`, `401`, e.g. right after coming back online, before the
/// session refreshed) is no refusal: it is tried again with backoff.
bool isPermanentRefusal(Object error) =>
    error is PostgrestException &&
    !isServerFunctionFault(error) &&
    !_loginExpired.contains(error.code);

const Set<String> _loginExpired = {'PGRST301', 'PGRST302', '401'};

/// A row with this primary key is there already (`23505`): an earlier try
/// of the same insert got through and only its answer was lost (A-V22).
bool isDuplicateKey(Object error) =>
    error is PostgrestException && error.code == '23505';

/// A fresh client-made id for `shopping_history.id` (uuid v4), so a retry
/// of the same checkout writes the same row again (A-V22).
String newTripId() => const Uuid().v4();

/// The id of the history row of [itemId] in [tripId]: the same on every
/// retry, so items already stored are not written twice (A-V22).
String historyItemId(String tripId, String itemId) =>
    const Uuid().v5(Namespace.url.value, 'shoply:trip/$tripId/item/$itemId');

/// Another account signed in while a checkout of the previous one was on
/// its way: whatever the server said under the new session says nothing
/// about that trip, so it stays waiting for its own account (A-V22). It is
/// sent when that account signs in again on this device, unless signing
/// out deleted the outbox: "Abmelden" does that after warning about unsent
/// changes (`countPendingChanges` counts the waiting trips).
class AccountChangedException implements Exception {
  const AccountChangedException();

  @override
  String toString() => 'AccountChangedException';
}

/// A row update reached no row (not allowed, or the trip is gone): the
/// fallback writes must not say "gespeichert" then (W11 M9).
class TripNotWrittenException implements Exception {
  const TripNotWrittenException();

  @override
  String toString() => 'TripNotWrittenException';
}

/// The server calls of the history, behind an interface so the fallback
/// paths can be tested with a fake.
abstract interface class TripHistoryBackend {
  String? get currentUserId;

  /// `complete_shopping_trip` (migration `b_trip_checkout`); its jsonb.
  Future<Map<String, dynamic>> completeTripRpc({
    required String listId,
    required List<String> itemIds,
    String? chainId,
    String? storeSource,
    double? totalCost,
    required bool splitPlanned,
  });

  /// `undo_shopping_trip`; its `status`.
  Future<String> undoTripRpc(String tripId, String token);

  /// Display name of the signed-in person, or null.
  Future<String?> currentUserName();

  Future<bool> listExists(String listId);

  /// Fallback: inserts a `shopping_history` row, returns its id.
  Future<String> insertTrip(Map<String, dynamic> row);

  /// Fallback: inserts `shopping_history_items` rows.
  Future<void> insertTripItems(List<Map<String, dynamic>> rows);

  /// Fallback: which of [itemIds] are still checked on [listId] on the
  /// server (a member may have taken one back meanwhile).
  Future<Set<String>> checkedItemIds(String listId, List<String> itemIds);

  /// Fallback: removes the finished items from the list, only while they
  /// are still checked.
  Future<void> removeListItems(String listId, List<String> itemIds);

  /// Fallback undo: puts [items] back on [listId], checked.
  Future<void> restoreListItems(String listId, List<ShoppingItemModel> items);

  /// Deletes a trip; false when no row was deleted (not one's own, Bug 4).
  Future<bool> deleteTrip(String tripId);

  /// One trip with its items, or null when it is gone or not visible.
  Future<ShoppingHistory?> fetchTrip(String tripId);

  /// Trips of the person and of every list they are a member of, newest
  /// first, at most [limit], completed before [before] when given.
  Future<List<ShoppingHistory>> fetchTrips({int? limit, DateTime? before});

  /// Trips of one list, newest first.
  Future<List<ShoppingHistory>> fetchTripsForList(String listId);

  /// Deletes every trip the person finished.
  Future<void> deleteOwnTrips();

  /// Purchase stats for recommendations ("du kaufst X alle N Tage").
  Future<void> trackPurchases(List<ShoppingItemModel> items);

  /// `set_trip_amount` (L6): the amount (null removes it) and, for an equal
  /// split, the shares in the same transaction.
  Future<void> setTripAmountRpc(String tripId, double? totalCost);

  /// `set_trip_store` ("Markt ändern" in V5): only the person who shopped.
  Future<void> setTripStoreRpc(String tripId, String? chainId);

  /// Fallback: writes [values] on the trip row.
  Future<void> updateTrip(String tripId, Map<String, dynamic> values);
}

/// Shopping history: finishing a trip ("Einkauf abschließen", V1), undoing
/// it (V3) and reading the history page by page (L3).
///
/// Finishing calls the atomic server function `complete_shopping_trip`
/// (L1). While that migration is not applied it falls back to today's
/// separate inserts, so trips keep saving on the current schema. The amount
/// is only ever what the person typed (Bug 7) and the market is a chain id
/// from `StoreChainDirectory` (L2).
class ShoppingHistoryService {
  ShoppingHistoryService({
    TripHistoryBackend? backend,
    TripStoreOverrides? storeOverrides,
  }) : _backend = backend ?? SupabaseTripHistoryBackend(),
       _overrides = storeOverrides ?? TripStoreOverrides();

  final TripHistoryBackend _backend;
  final TripStoreOverrides _overrides;

  /// Trips per page of the history (L3).
  static const int pageSize = 30;

  /// Finishes a trip. Throws only for network or server errors; a list that
  /// is gone, nothing checked or a member who was faster come back as
  /// [CheckoutResult]s.
  ///
  /// [tripId] is the client-made id of this checkout (one per outbox entry,
  /// A-V22): the fallback inserts it as the trip's id, so sending the same
  /// checkout again after a lost answer finds the stored trip instead of
  /// saving a second one. `complete_shopping_trip` makes its own id and
  /// has its own "already completed" check. Without one, a new id is made.
  ///
  /// [completedAt] is when "Einkauf speichern" was tapped, so a trip sent
  /// later from the outbox keeps its time (fallback only:
  /// `complete_shopping_trip` stamps its own `now()`). Default: now.
  ///
  /// Only a definite answer comes back as a result: an answer this app does
  /// not know is thrown, so the checkout stays in the outbox.
  ///
  /// [forUser] is the account the checkout belongs to. When another account
  /// is signed in (before or during the send), nothing is written for the
  /// old one and [AccountChangedException] is thrown instead of a refusal.
  Future<CheckoutResult> completeTrip(
    CheckoutRequest request, {
    String? tripId,
    DateTime? completedAt,
    String? forUser,
  }) async {
    final userId = _backend.currentUserId;
    if (userId == null) throw StateError('User not authenticated');
    if (forUser != null && forUser != userId) {
      throw const AccountChangedException();
    }
    final result = await _completeTrip(request, tripId, completedAt, userId);
    // A refusal under another account's session is none for this trip.
    if (result is! CheckoutSaved) _ensureUser(userId);
    return result;
  }

  /// Throws when [userId] is no longer the signed-in account.
  void _ensureUser(String userId) {
    if (_backend.currentUserId != userId) {
      throw const AccountChangedException();
    }
  }

  Future<CheckoutResult> _completeTrip(
    CheckoutRequest request,
    String? tripId,
    DateTime? completedAt,
    String userId,
  ) async {
    final items = [
      for (final item in request.checkedItems)
        if (item.isChecked) item,
    ];
    if (items.isEmpty) return const CheckoutNothingChecked();
    final chainId = request.chainId != null &&
            StoreChainDirectory.byId(request.chainId!) != null
        ? request.chainId
        : null;
    final totalCost = request.totalCostCents == null
        ? null
        : centsToEuros(request.totalCostCents!);

    Map<String, dynamic> answer;
    try {
      answer = await _backend.completeTripRpc(
        listId: request.listId,
        itemIds: [for (final item in items) item.id],
        chainId: chainId,
        storeSource: chainId == null ? null : request.storeSource?.name,
        totalCost: totalCost,
        splitPlanned: request.splitPlanned,
      );
    } catch (e) {
      if (!isMissingServerFeature(e) && !isServerFunctionFault(e)) rethrow;
      debugPrint(
        '⚠️ [HISTORY] Checkout function missing or failing, using inserts',
      );
      return _completeLegacy(
        request,
        items,
        chainId,
        totalCost,
        userId,
        tripId ?? newTripId(),
        completedAt ?? DateTime.now(),
      );
    }

    final status = answer['status'] as String?;
    switch (status) {
      case 'saved':
        final tripId = answer['trip_id'] as String;
        _trackPurchases(items);
        return CheckoutSaved(
          trip: _localTrip(
            id: tripId,
            userId: userId,
            request: request,
            items: items,
            chainId: chainId,
            totalCost: totalCost,
            completedAt:
                DateTime.tryParse('${answer['completed_at']}')?.toLocal() ??
                DateTime.now(),
            completedByName: answer['completed_by_name'] as String?,
            count: (answer['total_items'] as num?)?.toInt(),
          ),
          undoToken: answer['undo_token'] as String?,
        );
      case 'already_completed':
        return CheckoutAlreadyCompleted(
          tripId: answer['trip_id'] as String?,
          byName: answer['completed_by_name'] as String?,
        );
      case 'list_gone':
        return const CheckoutListGone();
      case 'nothing_checked':
        return const CheckoutNothingChecked();
      default:
        throw FormatException('Unknown checkout status: $status');
    }
  }

  /// Today's separate writes, safe to repeat for the same [tripId]: a row
  /// or items an earlier try stored are found again (23505, or already
  /// gone from the list) instead of being saved twice (A-V22).
  Future<CheckoutResult> _completeLegacy(
    CheckoutRequest request,
    List<ShoppingItemModel> snapshot,
    String? chainId,
    double? totalCost,
    String userId,
    String tripId,
    DateTime checkedOutAt,
  ) async {
    if (!await _backend.listExists(request.listId)) {
      return const CheckoutListGone();
    }
    // Only what is still checked on the server goes into the trip (I1): an
    // item a member took back stays on the list.
    final stillChecked = await _backend.checkedItemIds(request.listId, [
      for (final item in snapshot) item.id,
    ]);
    final items = [
      for (final item in snapshot)
        if (stillChecked.contains(item.id)) item,
    ];
    if (items.isEmpty) {
      return _earlierTry(request, snapshot, chainId, userId, tripId);
    }
    final name = await _backend.currentUserName();
    var completedAt = checkedOutAt;
    ShoppingHistory? earlier;
    _ensureUser(userId);
    try {
      await _backend.insertTrip({
        'id': tripId,
        'user_id': userId,
        'list_id': request.listId,
        'list_name': request.listName,
        'total_items': items.length,
        'completed_at': completedAt.toUtc().toIso8601String(),
        'completed_by_name': name,
        'total_cost': ?totalCost,
      });
    } catch (e) {
      if (!isDuplicateKey(e)) rethrow;
      // An earlier try stored the row: complete it below.
      debugPrint('🔵 [HISTORY] Trip row already stored, completing it');
      earlier = await _backend.fetchTrip(tripId);
      if (earlier != null) completedAt = earlier.completedAt;
    }
    if (earlier != null) {
      // V1 may resend with another amount, market or cart than the try
      // that stored the row: add what is new, never take a row out.
      final saved = await _completeEarlier(
        earlier,
        request,
        snapshot,
        items,
        chainId,
        userId,
      );
      _ensureUser(userId);
      await _backend.removeListItems(request.listId, [
        for (final item in items) item.id,
      ]);
      _trackPurchases(items);
      return saved;
    }
    _ensureUser(userId);
    await _insertRows(tripId, _itemRows(tripId, items, chainId));
    _ensureUser(userId);
    await _backend.removeListItems(request.listId, [
      for (final item in items) item.id,
    ]);
    _trackPurchases(items);
    return CheckoutSaved(
      trip: _localTrip(
        id: tripId,
        userId: userId,
        request: request,
        items: items,
        chainId: chainId,
        totalCost: totalCost,
        completedAt: completedAt,
        completedByName: name,
      ),
      legacy: true,
      restoreItems: items,
    );
  }

  /// The `shopping_history_items` rows of [items] in [tripId]. Today's
  /// schema has no store column: the market goes into the items' retailer
  /// (as before), where reading normalises it again.
  List<Map<String, dynamic>> _itemRows(
    String tripId,
    List<ShoppingItemModel> items,
    String? chainId,
  ) {
    final storeName = chainId == null
        ? null
        : StoreChainDirectory.byId(chainId)?.displayName;
    return [
      for (final item in items)
        {
          'id': historyItemId(tripId, item.id),
          'history_id': tripId,
          'name': item.name,
          'quantity': item.quantity,
          'unit': item.unit,
          'category': item.categoryId ?? item.category,
          'price': item.price,
          'price_retailer':
              (item.priceRetailer == null || item.priceRetailer!.isEmpty)
              ? storeName
              : item.priceRetailer,
          'price_old_value': item.priceOldValue,
        },
    ];
  }

  /// Inserts [rows] of [tripId]. A duplicate key means a try running
  /// alongside stored some of them and this statement wrote nothing: fine
  /// only once every row is stored. Otherwise it is thrown, so no item
  /// leaves the list without its row in the trip.
  Future<void> _insertRows(
    String tripId,
    List<Map<String, dynamic>> rows,
  ) async {
    if (rows.isEmpty) return;
    try {
      await _backend.insertTripItems(rows);
    } catch (e) {
      if (!isDuplicateKey(e)) rethrow;
      final trip = await _backend.fetchTrip(tripId);
      final stored = {
        for (final item in trip?.items ?? const <ShoppingHistoryItem>[])
          item.id,
      };
      if (!rows.every((row) => stored.contains(row['id']))) rethrow;
    }
  }

  /// Completes [stored], the trip an earlier try of the same id saved, with
  /// what is sent now (A-V22). A stored item row is never deleted or
  /// changed: a delete whose new row fails loses the item for good, and
  /// there is no UPDATE policy. So only [items] (still checked) without a
  /// row are added; the item count and the amount follow; another market
  /// than the stored one is kept as the device choice of "Markt ändern"
  /// ([setTripStore]) and goes into the added rows' retailer only. A cart
  /// that shrank keeps its stored rows. Every write throws on failure, so
  /// the checkout stays waiting and the next try goes on from what the
  /// server has. The result is the trip as the app reads it afterwards.
  Future<CheckoutSaved> _completeEarlier(
    ShoppingHistory stored,
    CheckoutRequest request,
    List<ShoppingItemModel> snapshot,
    List<ShoppingItemModel> items,
    String? chainId,
    String userId,
  ) async {
    final tripId = stored.id;
    final have = {for (final item in stored.items) item.id};
    final added = _itemRows(tripId, [
      for (final item in items)
        if (!have.contains(historyItemId(tripId, item.id))) item,
    ], chainId);
    final count = have.length + added.length;
    final cents = request.totalCostCents;
    if (added.isNotEmpty) {
      _ensureUser(userId);
      await _insertRows(tripId, added);
    }
    if (stored.totalItems != count) {
      _ensureUser(userId);
      await _backend.updateTrip(tripId, {'total_items': count});
    }
    if (stored.totalCostCents != cents) {
      _ensureUser(userId);
      await setTripAmount(tripId, cents);
    }
    final now = _withRows(stored, added, count, cents);
    var trip = (await _overrides.apply(userId, [now])).single;
    final otherMarket = trip.storeChainId != chainId;
    if (otherMarket) {
      _ensureUser(userId);
      await setTripStore(tripId, chainId);
      trip = chainId == null
          ? now.copyWith(clearStore: true)
          : now.copyWith(storeChainId: chainId);
    }
    if (added.isNotEmpty ||
        stored.totalItems != count ||
        stored.totalCostCents != cents ||
        otherMarket) {
      debugPrint('🔵 [HISTORY] Stored trip completed with the resend');
    }
    final rows = {...have, for (final row in added) row['id'] as String};
    return CheckoutSaved(
      trip: trip,
      legacy: true,
      // Its items left the list with this trip (now or in the earlier try).
      restoreItems: [
        for (final item in snapshot)
          if (rows.contains(historyItemId(tripId, item.id))) item,
      ],
    );
  }

  /// [stored] with the [added] rows, [count] items and [cents], read like
  /// the server's trip: without a market column, the market comes from the
  /// retailer of all its rows.
  static ShoppingHistory _withRows(
    ShoppingHistory stored,
    List<Map<String, dynamic>> added,
    int count,
    int? cents,
  ) => ShoppingHistory.fromJson({
    ...stored.toJson(),
    if (stored.storeSource == null) 'store_chain': null,
    'total_items': count,
    'total_cost': cents == null ? null : centsToEuros(cents),
    'total_cost_source': cents == null ? null : 'user',
    'items': [for (final item in stored.items) item.toJson(), ...added],
  });

  /// Nothing of [snapshot] is checked any more. On a retry an earlier try
  /// may have saved the trip and removed the items, and only its answer
  /// was lost: then that trip, completed with what is sent now (amount,
  /// market; no row is taken out), is the result. A row without items (the
  /// try broke off before them, so none left the list) is taken out again.
  Future<CheckoutResult> _earlierTry(
    CheckoutRequest request,
    List<ShoppingItemModel> snapshot,
    String? chainId,
    String userId,
    String tripId,
  ) async {
    final trip = await _backend.fetchTrip(tripId);
    if (trip == null) return const CheckoutNothingChecked();
    if (trip.items.isEmpty) {
      _ensureUser(userId);
      await _backend.deleteTrip(tripId);
      return const CheckoutNothingChecked();
    }
    debugPrint('🔵 [HISTORY] Trip was saved by an earlier try');
    return _completeEarlier(trip, request, snapshot, const [], chainId, userId);
  }

  ShoppingHistory _localTrip({
    required String id,
    required String userId,
    required CheckoutRequest request,
    required List<ShoppingItemModel> items,
    required String? chainId,
    required double? totalCost,
    required DateTime completedAt,
    String? completedByName,
    int? count,
  }) => ShoppingHistory(
    id: id,
    userId: userId,
    listId: request.listId,
    listName: request.listName,
    totalItems: count ?? items.length,
    completedAt: completedAt,
    completedByName: completedByName,
    totalCost: totalCost,
    storeChainId: chainId,
    storeSource: chainId == null ? null : request.storeSource?.name,
    totalCostSource: totalCost == null ? null : 'user',
    completedBy: userId,
    items: [
      for (final item in items)
        ShoppingHistoryItem(
          id: item.id,
          historyId: id,
          name: item.name,
          quantity: item.quantity,
          unit: item.unit,
          category: item.categoryId ?? item.category,
          price: item.price,
          priceRetailer: item.priceRetailer,
          priceOldValue: item.priceOldValue,
        ),
    ],
  );

  void _trackPurchases(List<ShoppingItemModel> items) {
    // Purchase stats only feed recommendations; never make the person wait.
    unawaited(() async {
      try {
        await _backend.trackPurchases(items);
      } catch (e) {
        debugPrint('⚠️ [HISTORY] Purchase tracking failed: ${e.runtimeType}');
      }
    }());
  }

  /// Takes [saved] back ("Widerrufen" in V3): the items are checked on the
  /// list again and the trip with a split from the same chain is gone.
  Future<UndoTripResult> undoTrip(CheckoutSaved saved) async {
    try {
      final token = saved.undoToken;
      if (token != null && !saved.legacy) {
        final status = await _backend.undoTripRpc(saved.trip.id, token);
        return status == 'undone'
            ? UndoTripResult.undone
            : UndoTripResult.refused;
      }
      final listId = saved.trip.listId;
      if (listId != null && saved.restoreItems.isNotEmpty) {
        await _backend.restoreListItems(listId, saved.restoreItems);
      }
      final deleted = await _backend.deleteTrip(saved.trip.id);
      return deleted ? UndoTripResult.undone : UndoTripResult.refused;
    } catch (e) {
      debugPrint('❌ [HISTORY] Undo failed: ${e.runtimeType}');
      return UndoTripResult.failed;
    }
  }

  /// One page of the history (L3): trips of the person and of every list
  /// they are a member of, newest first, completed before [before].
  Future<List<ShoppingHistory>> getHistoryPage({DateTime? before}) =>
      _withDeviceStores(_backend.fetchTrips(limit: pageSize, before: before));

  /// The whole history (Avo tools, account deletion summary).
  Future<List<ShoppingHistory>> getShoppingHistory() =>
      _withDeviceStores(_backend.fetchTrips());

  /// The [limit] most recent entries of [getShoppingHistory].
  Future<List<ShoppingHistory>> getRecentHistory({int limit = 5}) =>
      _withDeviceStores(_backend.fetchTrips(limit: limit));

  /// One trip, or null when it is gone or the person is no member any more.
  Future<ShoppingHistory?> getTrip(String tripId) async {
    final trip = await _backend.fetchTrip(tripId);
    if (trip == null) return null;
    return (await _overrides.apply(_backend.currentUserId, [trip])).single;
  }

  /// Shopping history of one list.
  Future<List<ShoppingHistory>> getHistoryForList(String listId) =>
      _withDeviceStores(_backend.fetchTripsForList(listId));

  /// [trips] with the markets chosen on this device while the server had
  /// no market columns ([setTripStore]).
  Future<List<ShoppingHistory>> _withDeviceStores(
    Future<List<ShoppingHistory>> trips,
  ) async => _overrides.apply(_backend.currentUserId, await trips);

  /// Deletes a trip the person finished. Throws when nothing was deleted
  /// (someone else's trip: RLS lets the delete match no row, Bug 4; or no
  /// such trip, e.g. an id Avo got wrong).
  ///
  /// [goneIsDone] is for the history's own delete, which can run next to
  /// a late delete of the same trip (a send that was on its way): a trip
  /// already gone then counts as deleted. A trip that is still there (not
  /// one's own) still throws.
  Future<void> deleteHistory(
    String historyId, {
    bool goneIsDone = false,
  }) async {
    if (await _backend.deleteTrip(historyId)) return;
    if (goneIsDone && await _backend.fetchTrip(historyId) == null) return;
    throw StateError('Trip not deleted');
  }

  /// Deletes every trip the person finished.
  Future<void> clearAllHistory() => _backend.deleteOwnTrips();

  /// V6: sets or removes ([cents] null) the amount of [tripId], typed by
  /// the person (`total_cost_source = user`). True when the server also
  /// recomputed an equal split (L6); false on the fallback without the
  /// migration, where the caller saves the new equal shares itself.
  Future<bool> setTripAmount(String tripId, int? cents) async {
    final total = cents == null ? null : centsToEuros(cents);
    try {
      await _backend.setTripAmountRpc(tripId, total);
      return true;
    } catch (e) {
      if (!isMissingServerFeature(e)) rethrow;
      debugPrint('⚠️ [HISTORY] Amount function missing, writing the row');
    }
    try {
      await _backend.updateTrip(tripId, {
        'total_cost': total,
        'total_cost_source': total == null ? null : 'user',
      });
    } catch (e) {
      if (!isMissingServerFeature(e)) rethrow;
      await _backend.updateTrip(tripId, {'total_cost': total});
    }
    return false;
  }

  /// V5 "Markt ändern": sets or removes the trip's market (a chain id).
  /// Without `set_trip_store` and the market columns (migration
  /// `b_trip_checkout` not applied) the choice is kept on this device for
  /// the person and shows wherever trips are read ([TripStoreOverrides]);
  /// the items' retailer cannot be rewritten (no UPDATE policy). A refusal
  /// is thrown.
  Future<void> setTripStore(String tripId, String? chainId) async {
    final userId = _backend.currentUserId;
    if (await _saveStoreOnServer(tripId, chainId)) {
      if (userId != null) await _forgetDeviceStore(userId, tripId);
      return;
    }
    if (userId == null) throw StateError('User not authenticated');
    debugPrint('⚠️ [HISTORY] No market columns on the server, kept on device');
    await _overrides.set(userId, tripId, chainId);
  }

  /// True when the server saved the market; false when it lacks the
  /// feature. Throws its refusals and network errors.
  Future<bool> _saveStoreOnServer(String tripId, String? chainId) async {
    try {
      await _backend.setTripStoreRpc(tripId, chainId);
      return true;
    } catch (e) {
      if (!isMissingServerFeature(e)) rethrow;
      debugPrint('⚠️ [HISTORY] Store function missing, writing the row');
    }
    try {
      await _backend.updateTrip(tripId, {
        'store_chain': chainId,
        'store_source': 'user',
      });
      return true;
    } catch (e) {
      if (!isMissingServerFeature(e)) rethrow;
      return false;
    }
  }

  Future<void> _forgetDeviceStore(String userId, String tripId) async {
    try {
      await _overrides.clear(userId, tripId);
    } catch (e) {
      debugPrint('⚠️ [HISTORY] Device market not cleared: ${e.runtimeType}');
    }
  }
}

/// [TripHistoryBackend] on Supabase.
class SupabaseTripHistoryBackend implements TripHistoryBackend {
  SupabaseTripHistoryBackend({ItemRepository? items, SupabaseClient? client})
    : _itemsOverride = items,
      _client = client;

  final ItemRepository? _itemsOverride;
  final SupabaseClient? _client;

  ItemRepository get _items => _itemsOverride ?? ItemRepository.instance;

  SupabaseClient get _db => _client ?? Supabase.instance.client;

  static const String _select = '*, items:shopping_history_items(*)';

  @override
  String? get currentUserId => _db.auth.currentUser?.id;

  @override
  Future<Map<String, dynamic>> completeTripRpc({
    required String listId,
    required List<String> itemIds,
    String? chainId,
    String? storeSource,
    double? totalCost,
    required bool splitPlanned,
  }) async {
    final answer = await _db.rpc<dynamic>(
      'complete_shopping_trip',
      params: {
        'p_list_id': listId,
        'p_checked_item_ids': itemIds,
        'p_chain_id': chainId,
        'p_store_source': storeSource,
        'p_total_cost': totalCost,
        'p_split_planned': splitPlanned,
      },
    );
    return Map<String, dynamic>.from(answer as Map);
  }

  @override
  Future<String> undoTripRpc(String tripId, String token) async {
    final answer = await _db.rpc<dynamic>(
      'undo_shopping_trip',
      params: {'p_trip_id': tripId, 'p_token': token},
    );
    return (answer as Map)['status'] as String? ?? 'failed';
  }

  @override
  Future<String?> currentUserName() async {
    final id = currentUserId;
    if (id == null) return null;
    try {
      final row = await _db
          .from('users')
          .select('display_name')
          .eq('id', id)
          .maybeSingle();
      return row?['display_name'] as String?;
    } catch (_) {
      return null; // A missing name is fine.
    }
  }

  /// Its own query, not `ItemRepository.getListName`: that one answers
  /// null for every error, and a network error read as "list gone" would
  /// drop a waiting trip for good (A-V22). Null here is only "no row, or
  /// not visible to the person"; network and server errors are thrown.
  @override
  Future<bool> listExists(String listId) async {
    final row = await _db
        .from('shopping_lists')
        .select('id')
        .eq('id', listId)
        .maybeSingle();
    return row != null;
  }

  @override
  Future<String> insertTrip(Map<String, dynamic> row) async {
    final inserted = await _db
        .from('shopping_history')
        .insert(row)
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Future<void> insertTripItems(List<Map<String, dynamic>> rows) async {
    if (rows.isEmpty) return;
    await _db.from('shopping_history_items').insert(rows);
  }

  @override
  Future<void> removeListItems(String listId, List<String> itemIds) async {
    // Only until `complete_shopping_trip` is applied (it removes them in its
    // transaction). ItemRepository has no batch delete without a push per
    // item yet (request to Teil A), so this is today's single delete.
    await SupabaseService.instance
        .from('shopping_items')
        .delete()
        .eq('list_id', listId)
        .eq('is_checked', true)
        .inFilter('id', itemIds);
  }

  @override
  Future<Set<String>> checkedItemIds(String listId, List<String> itemIds) async {
    if (itemIds.isEmpty) return const {};
    final rows = await _db
        .from('shopping_items')
        .select('id')
        .eq('list_id', listId)
        .eq('is_checked', true)
        .inFilter('id', itemIds);
    return {for (final row in rows) row['id'] as String};
  }

  @override
  Future<void> restoreListItems(
    String listId,
    List<ShoppingItemModel> items,
  ) async {
    final added = await _items.addItems(listId, [
      for (final item in items)
        NewItem(
          name: item.name,
          quantity: item.quantity,
          unit: item.unit,
          category: item.categoryId ?? item.category,
          notes: item.notes,
        ),
    ]);
    final now = DateTime.now().toIso8601String();
    await Future.wait([
      for (final item in added.items)
        // No notifier puts these rows on screen: keep the Realtime echo.
        _items.updateItemKeepingEcho(item.id, {
          'is_checked': true,
          'checked_at': now,
        }),
    ]);
  }

  @override
  Future<void> setTripAmountRpc(String tripId, double? totalCost) =>
      _db.rpc<dynamic>(
        'set_trip_amount',
        params: {'p_trip_id': tripId, 'p_total_cost': totalCost},
      );

  @override
  Future<void> setTripStoreRpc(String tripId, String? chainId) =>
      _db.rpc<dynamic>(
        'set_trip_store',
        params: {'p_trip_id': tripId, 'p_chain': chainId},
      );

  @override
  Future<void> updateTrip(String tripId, Map<String, dynamic> values) async {
    final rows = await _db
        .from('shopping_history')
        .update(values)
        .eq('id', tripId)
        .select('id');
    // RLS answers a forbidden update with 0 rows, not an error (W11 M9).
    if ((rows as List).isEmpty) throw const TripNotWrittenException();
  }

  @override
  Future<bool> deleteTrip(String tripId) async {
    final rows = await _db
        .from('shopping_history')
        .delete()
        .eq('id', tripId)
        .select('id');
    return (rows as List).isNotEmpty;
  }

  @override
  Future<ShoppingHistory?> fetchTrip(String tripId) async {
    final row = await _db
        .from('shopping_history')
        .select(_select)
        .eq('id', tripId)
        .maybeSingle();
    return row == null ? null : ShoppingHistory.fromJson(row);
  }

  @override
  Future<List<ShoppingHistory>> fetchTrips({
    int? limit,
    DateTime? before,
  }) async {
    final userId = currentUserId;
    if (userId == null) throw StateError('User not authenticated');

    final memberships = await _db
        .from('list_members')
        .select('list_id')
        .eq('user_id', userId);
    final listIds = [for (final m in memberships) m['list_id'] as String];

    var query = _db.from('shopping_history').select(_select);
    query = listIds.isEmpty
        ? query.eq('user_id', userId)
        : query.or('user_id.eq.$userId,list_id.in.(${listIds.join(',')})');
    if (before != null) {
      query = query.lt('completed_at', before.toUtc().toIso8601String());
    }
    final ordered = query.order('completed_at', ascending: false);
    final response = limit != null ? await ordered.limit(limit) : await ordered;
    return [for (final json in response) ShoppingHistory.fromJson(json)];
  }

  @override
  Future<List<ShoppingHistory>> fetchTripsForList(String listId) async {
    final response = await _db
        .from('shopping_history')
        .select(_select)
        .eq('list_id', listId)
        .order('completed_at', ascending: false);
    return [for (final json in response) ShoppingHistory.fromJson(json)];
  }

  @override
  Future<void> trackPurchases(List<ShoppingItemModel> items) =>
      PurchaseTrackingService().trackPurchases(items);

  @override
  Future<void> deleteOwnTrips() async {
    final userId = currentUserId;
    if (userId == null) throw StateError('User not authenticated');
    await _db.from('shopping_history').delete().eq('user_id', userId);
  }
}
