import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:shoply/core/localization/app_translations.dart';
import 'package:shoply/core/modules/app_modules.dart';
import 'package:shoply/core/services/shared_preferences_provider.dart';
import 'package:shoply/data/models/expense_split.dart';
import 'package:shoply/data/models/shopping_history.dart';
import 'package:shoply/data/models/trip_checkout.dart';
import 'package:shoply/data/services/connectivity_service.dart';
import 'package:shoply/data/services/expense_split_service.dart';
import 'package:shoply/data/services/push_notification_service.dart';
import 'package:shoply/data/services/shopping_history_service.dart';
import 'package:shoply/data/services/store_chain_directory.dart';
import 'package:shoply/data/services/trip_history_cache.dart';
import 'package:shoply/data/services/trip_money_format.dart';
import 'package:shoply/data/services/trip_outbox.dart';
import 'package:shoply/data/services/trip_push_queue.dart';
import 'package:shoply/data/services/trip_split_math.dart';
import 'package:shoply/presentation/screens/history/checkout/checkout_flow.dart'
    show showLateCheckoutRejection;
import 'package:shoply/presentation/state/auth_provider.dart';
import 'package:shoply/presentation/state/expense_split_provider.dart';
import 'package:shoply/presentation/state/items_provider.dart';
import 'package:shoply/presentation/state/shopping_history_provider.dart';

/// Prefix of trips that only exist on this device so far.
const String localTripPrefix = 'local-';

/// Whether [tripId] is a trip that has not reached the server yet.
bool isLocalTripId(String tripId) => tripId.startsWith(localTripPrefix);

/// How long trip pushes wait at most for "Widerrufen" (the chain V1 → V3 →
/// V7 can take a while); the toast releases them as soon as it is gone.
const Duration tripPushHold = Duration(minutes: 2);

/// How long V1 waits online for a synchronous "no" (list gone, a member was
/// faster) before it closes and the save continues behind the history row.
const Duration checkoutRejectWait = Duration(seconds: 2);

/// The server accepts "Widerrufen" this long (`undo_expires_at`, 15 min),
/// longer than any client window, so a late tap never fails for time.
const Duration tripUndoServerWindow = Duration(minutes: 15);

// ------------------------------------------------------------------ trips

/// The history as the app shows it: newest first, local first (L3).
@immutable
class TripHistoryState {
  const TripHistoryState({
    this.trips = const [],
    this.sending = const {},
    this.failed = const {},
    this.synced = false,
    this.loadingMore = false,
    this.hasMore = true,
    this.error,
  });

  /// Every known trip, newest first, including local ones not yet saved.
  final List<ShoppingHistory> trips;

  /// Trips on their way to the server (sync mark).
  final Set<String> sending;

  /// Trips that failed to save ("Nicht gespeichert", tap retries).
  final Set<String> failed;

  /// Whether the server answered at least once since the start.
  final bool synced;

  /// A further page is loading.
  final bool loadingMore;

  /// The server may have older trips than [trips].
  final bool hasMore;

  /// The last refresh failed (offline, server); [trips] stays the last state.
  final Object? error;

  /// Nothing to show yet: no cache and no server answer (skeleton).
  bool get isFirstLoad => trips.isEmpty && !synced && error == null;

  TripHistoryState copyWith({
    List<ShoppingHistory>? trips,
    Set<String>? sending,
    Set<String>? failed,
    bool? synced,
    bool? loadingMore,
    bool? hasMore,
    Object? error,
    bool clearError = false,
  }) => TripHistoryState(
    trips: trips ?? this.trips,
    sending: sending ?? this.sending,
    failed: failed ?? this.failed,
    synced: synced ?? this.synced,
    loadingMore: loadingMore ?? this.loadingMore,
    hasMore: hasMore ?? this.hasMore,
    error: clearError ? null : (error ?? this.error),
  );
}

/// Reads, extends and changes the history (L3) and runs "Einkauf speichern"
/// optimistically (V1): the trip is in the list at once, the server call
/// runs behind it, a failure marks it "Nicht gespeichert".
///
/// Every checkout the server has not confirmed is kept in the [TripOutbox]
/// of the account before its first send (A-V22). A restart shows these
/// trips again ("Nicht gespeichert") and sends them; network errors are
/// tried again after 2, 4, 8, 16, 30 s, then every 60 s, and at once when
/// the device is back online. An entry leaves the outbox only when the
/// server saved or refused it, or when it is undone or deleted; signing out
/// deletes the whole outbox (after the warning about unsent changes,
/// `countPendingChanges`).
///
/// Sends of one list run one after another (F3 I1): a trip waits while
/// its items stay checked, so a second checkout of the same list must not
/// read them before the first has removed them. A new checkout of a list
/// with a waiting trip completes that trip instead ([waitingTripOf], V1;
/// [checkoutOrResume], Avo).
class TripHistoryController extends StateNotifier<TripHistoryState> {
  TripHistoryController({
    required ShoppingHistoryService service,
    required this.userId,
    TripHistoryCache? cache,
    TripPushQueue? pushes,
    TripOutbox? outbox,
    TripRetryTimer? timerFactory,
    DateTime Function()? now,
    this.onLateRejection,
    this.beforeResend,
  }) : _service = service,
       _cache = cache,
       _pushes = pushes,
       _outbox = outbox,
       _timerFactory = timerFactory ?? Timer.new,
       _now = now ?? DateTime.now,
       super(
         TripHistoryState(
           trips: userId == null || cache == null
               ? const []
               : cache.readTrips(userId),
           synced: userId == null,
           hasMore: userId != null,
         ),
       ) {
    final uid = userId;
    if (uid != null) {
      _restore(uid);
      unawaited(refresh());
      unawaited(_pushes?.flushDue());
    }
  }

  final ShoppingHistoryService _service;
  final TripHistoryCache? _cache;
  final TripPushQueue? _pushes;
  final TripOutbox? _outbox;
  final TripRetryTimer _timerFactory;
  final DateTime Function() _now;

  /// Whose history this is; null signed out.
  final String? userId;

  /// A trip V1 no longer waits for was refused by the server (a member was
  /// faster, the list is gone, nothing checked any more): the person must
  /// hear it, the entry is gone (spec §3.1, W10 M7).
  final void Function(CheckoutResult rejection)? onLateRejection;

  /// Runs before a trip is sent again: the list's check-offs that still wait
  /// go out first, so the server sees them (F1, `ItemWriteQueue.flush`).
  final Future<void> Function(String listId)? beforeResend;

  /// Local trips V1 handed over (closed with "pending") or that were
  /// retried later: a rejection of these is said with [onLateRejection].
  final Set<String> _handedOver = {};

  /// Checkouts not confirmed yet, by local id (mirrors the outbox).
  final Map<String, TripOutboxEntry> _pending = {};

  /// Failed trips V1 still shows ([hold]): V1 sends them again itself and
  /// shows the answer, so nothing retries them by itself and a refusal is
  /// no late toast, until [handOver] (V1 closes) or [undo].
  final Set<String> _held = {};

  /// The error of the last failed try, for the backoff once a held trip is
  /// handed over.
  final Map<String, Object> _lastError = {};

  /// The automatic next try of a failed checkout, by local id.
  final Map<String, Timer> _retryTimers = {};
  final Map<String, CheckoutSaved> _saved = {};
  final Set<String> _cancelled = {};

  /// Waiting trips deleted while a send was on its way.
  final Set<String> _deleted = {};

  /// Local id → server id once a late answer saved the trip, so the toast
  /// bound to the local id still undoes and releases the right trip.
  final Map<String, String> _localToServer = {};

  /// Trips whose toast is gone before they were saved: release at once.
  final Set<String> _releasedEarly = {};

  /// The last send of each list, by list id: the next one of that list
  /// starts only when it has ended (F3 I1).
  final Map<String, Future<void>> _lanes = {};

  /// The saved checkout of [tripId] while its undo is possible.
  CheckoutSaved? savedCheckout(String tripId) => _saved[tripId];

  /// The newest page from the server; keeps older cached trips and local
  /// ones. Never throws: a failure stays in [TripHistoryState.error].
  Future<void> refresh() async {
    if (userId == null) return;
    retryFailed();
    try {
      final page = await _service.getHistoryPage();
      if (!mounted) return;
      final ids = {for (final t in page) t.id};
      final oldest = page.isEmpty ? null : page.last.completedAt;
      // A waiting trip the server already has (an earlier try got through,
      // its answer was lost) shows only once: as the server's row. Its entry
      // stays until a send confirms it.
      final local = [
        for (final t in state.trips)
          if (isLocalTripId(t.id)) t,
      ];
      // Cached trips inside the page's time range that the server no longer
      // has were deleted elsewhere; older ones stay until the next page.
      final older = [
        for (final t in state.trips)
          if (!isLocalTripId(t.id) &&
              !ids.contains(t.id) &&
              oldest != null &&
              page.length >= ShoppingHistoryService.pageSize &&
              t.completedAt.isBefore(oldest))
            t,
      ];
      // Saved or upserted while the page was on its way (m6): keep them.
      final newest = page.isEmpty ? null : page.first.completedAt;
      final fresh = [
        for (final t in state.trips)
          if (!isLocalTripId(t.id) &&
              !ids.contains(t.id) &&
              (_saved.containsKey(t.id) ||
                  (newest != null && t.completedAt.isAfter(newest))))
            t,
      ];
      state = state.copyWith(
        trips: _sorted(_oneRowPerTrip({
          for (final t in [...local, ...page, ...older, ...fresh]) t.id: t,
        }.values.toList())),
        synced: true,
        hasMore: page.length >= ShoppingHistoryService.pageSize,
        clearError: true,
      );
      _persist();
    } catch (e) {
      debugPrint('⚠️ [HISTORY] Refresh failed: ${e.runtimeType}');
      if (mounted) state = state.copyWith(error: e);
    }
  }

  /// The next [ShoppingHistoryService.pageSize] older trips.
  Future<void> loadMore() async {
    if (userId == null || state.loadingMore || !state.hasMore) return;
    final saved = [
      for (final t in state.trips)
        if (!isLocalTripId(t.id)) t,
    ];
    state = state.copyWith(loadingMore: true);
    try {
      final page = await _service.getHistoryPage(
        before: saved.isEmpty ? null : saved.last.completedAt,
      );
      if (!mounted) return;
      final known = {for (final t in state.trips) t.id};
      state = state.copyWith(
        trips: _sorted(_oneRowPerTrip([
          ...state.trips,
          for (final t in page)
            if (!known.contains(t.id)) t,
        ])),
        loadingMore: false,
        hasMore: page.length >= ShoppingHistoryService.pageSize,
      );
    } catch (e) {
      debugPrint('⚠️ [HISTORY] Next page failed: ${e.runtimeType}');
      if (mounted) state = state.copyWith(loadingMore: false, error: e);
    }
  }

  /// "Einkauf speichern" (V1). The trip appears at once with the sync
  /// mark; the future ends when the server answered: [CheckoutSaved],
  /// a rejection (the entry disappears again) or [CheckoutPending] with
  /// `failed` after a network or server error.
  Future<CheckoutResult> checkout(CheckoutRequest request) {
    final uid = userId;
    if (uid == null) throw StateError('User not authenticated');
    final tripId = newTripId();
    final entry = TripOutboxEntry(
      localId: '$localTripPrefix$tripId',
      tripId: tripId,
      request: request,
      createdAt: _now(),
    );
    final localId = entry.localId;
    _pending[localId] = entry;
    state = state.copyWith(
      trips: _sorted([
        _preview(localId, uid, request, entry.createdAt),
        ...state.trips,
      ]),
      sending: {...state.sending, localId},
    );
    // On the device before the first try: a closed app loses nothing.
    _keep(entry);
    return _send(localId);
  }

  /// The local id of the trip [checkout] is saving for [request], for
  /// "Widerrufen" before the server answered.
  String? localIdOf(CheckoutRequest request) => _pending.entries
      .where((e) => identical(e.value.request, request))
      .map((e) => e.key)
      .firstOrNull;

  /// The trip of [listId] that waits for the server ("Nicht gespeichert",
  /// neither on its way nor held by V1), the oldest of several; null when
  /// none waits. Its items are still checked on the list, so the next
  /// checkout of that list completes this trip under its own id instead of
  /// saving them a second time (F3 I1). Only this account's trips are
  /// here: the outbox is per account.
  String? waitingTripOf(String listId) {
    if (userId == null) return null;
    for (final entry in _pending.values) {
      final id = entry.localId;
      if (entry.request.listId == listId &&
          state.failed.contains(id) &&
          !state.sending.contains(id) &&
          !_held.contains(id)) {
        return id;
      }
    }
    return null;
  }

  /// What the waiting trip [localTripId] sends (V1 shows its market,
  /// amount and split again); null when it is not waiting any more.
  CheckoutRequest? waitingRequest(String localTripId) =>
      _pending[localTripId]?.request;

  /// "Einkauf abschließen" from outside V1 (Avo's `complete_list`): like
  /// [checkout], but when [request]'s list has a waiting trip
  /// ([waitingTripOf]) that trip is completed under its own trip id, with
  /// the items checked now and the market, amount and split it already has
  /// (the caller knows none of them). The caller gets the answer itself, as
  /// after [checkout]: a refusal is no late toast.
  Future<CheckoutResult> checkoutOrResume(CheckoutRequest request) {
    final waiting = waitingTripOf(request.listId);
    final entry = waiting == null ? null : _pending[waiting];
    if (entry == null) return checkout(request);
    debugPrint('🔵 [HISTORY] Completing the waiting trip of this list');
    final earlier = entry.request;
    _handedOver.remove(entry.localId);
    // Its pushes wait their hold time again, as after a new checkout.
    _releasedEarly.remove(entry.localId);
    return _resend(
      entry.localId,
      CheckoutRequest(
        listId: request.listId,
        listName: request.listName.trim().isEmpty
            ? earlier.listName
            : request.listName,
        checkedItems: request.checkedItems,
        chainId: earlier.chainId,
        storeSource: earlier.storeSource,
        totalCostCents: earlier.totalCostCents,
        splitPlanned: earlier.splitPlanned,
        notifyUserIds: earlier.notifyUserIds,
        actorName: earlier.actorName,
      ),
    );
  }

  /// V1 closed while [localTripId] was still on its way, or closed while
  /// holding it ([hold]): a later rejection is said with a toast, and a
  /// failed trip is tried again by itself from now on.
  void handOver(String localTripId) {
    if (!_pending.containsKey(localTripId)) return;
    _handedOver.add(localTripId);
    if (!_held.remove(localTripId)) return;
    final error = _lastError[localTripId];
    if (error != null && state.failed.contains(localTripId)) {
      _scheduleRetry(localTripId, _pending[localTripId]!.attempts, error);
    }
  }

  /// V1 stays open after [localTripId] failed at once ("Nicht gespeichert"
  /// in V1), or V1 opened for a list whose trip [localTripId] still waits
  /// ([waitingTripOf], F3 I1): V1 sends it again with [retry] and shows the
  /// answer itself. Until [handOver] or [undo], nothing else sends it and a
  /// refusal is no late toast. Its pushes wait for V3's undo toast again.
  void hold(String localTripId) {
    if (!_pending.containsKey(localTripId)) return;
    _held.add(localTripId);
    _handedOver.remove(localTripId);
    _releasedEarly.remove(localTripId);
    _retryTimers.remove(localTripId)?.cancel();
  }

  /// Sends every trip marked "Nicht gespeichert" again (back online, pull
  /// to refresh), so nothing waits for a tap (B8 final review I4). Trips V1
  /// holds wait for V1.
  void retryFailed() {
    for (final id in [...state.failed]) {
      if (!_held.contains(id)) unawaited(retry(id));
    }
  }

  /// Saves a trip that failed again ("Nicht gespeichert", tap), always
  /// under its first trip id, so a try that reached the server is found
  /// instead of saved twice. [request] replaces what is sent (V1 after the
  /// person changed market, amount, split or cart); the history row and
  /// the outbox show it at once. A trip V1 holds is V1's own send: V1 gets
  /// the answer, as after [checkout]. Nothing is sent while the trip is on
  /// its way or saved already: the answer is then [CheckoutPending].
  Future<CheckoutResult> retry(
    String localTripId, {
    CheckoutRequest? request,
  }) {
    if (!_pending.containsKey(localTripId) ||
        userId == null ||
        !state.failed.contains(localTripId)) {
      return Future.value(CheckoutPending(localTripId: localTripId));
    }
    if (!_held.contains(localTripId)) _handedOver.add(localTripId);
    return _resend(localTripId, request);
  }

  /// Sends the waiting trip [localTripId] again, with [request] in place of
  /// what it had when given; [retry] and [checkoutOrResume] checked that it
  /// waits.
  Future<CheckoutResult> _resend(
    String localTripId,
    CheckoutRequest? request,
  ) {
    final entry = _pending[localTripId]!;
    final uid = userId!;
    _retryTimers.remove(localTripId)?.cancel();
    var trips = state.trips;
    if (request != null) {
      final next = entry.withRequest(request);
      _pending[localTripId] = next;
      _keep(next);
      trips = _sorted(_oneRowPerTrip([
        _preview(localTripId, uid, request, next.createdAt),
        for (final t in trips)
          if (t.id != localTripId) t,
      ]));
    }
    state = state.copyWith(
      trips: trips,
      sending: {...state.sending, localTripId},
      failed: {...state.failed}..remove(localTripId),
    );
    // F1: the list's check-offs that still wait go out first, so the server
    // sees them before the trip is sent again.
    final before = beforeResend;
    if (before == null) return _send(localTripId);
    return before(entry.request.listId).then((_) => _send(localTripId));
  }

  /// Sends [localId] once the send before it of the same list has its
  /// answer (F3 I1): otherwise two waiting trips of one list (saved twice
  /// offline, say) both read the still-checked items before either removes
  /// them, and the same items are saved as two trips. The second one then
  /// finds them gone ("nothing checked") or only what was checked since.
  Future<CheckoutResult> _send(String localId) {
    final listId = _pending[localId]?.request.listId;
    if (listId == null) {
      return Future.value(CheckoutPending(localTripId: localId));
    }
    final before = _lanes[listId];
    final done = Completer<void>();
    _lanes[listId] = done.future;
    final result = before == null
        ? _sendNow(localId)
        : before.then((_) => _sendNow(localId));
    return result.whenComplete(() {
      if (identical(_lanes[listId], done.future)) _lanes.remove(listId);
      done.complete();
    });
  }

  Future<CheckoutResult> _sendNow(String localId) async {
    final entry = _pending[localId];
    if (entry == null) {
      // Undone or deleted while it waited for its turn: nothing was sent,
      // so nothing is to take back.
      _cancelled.remove(localId);
      _deleted.remove(localId);
      return CheckoutPending(localTripId: localId);
    }
    // Gone while it waited (signed out, the app section closed): it stays
    // in the outbox for the next start instead of starting a send here.
    if (!mounted) return CheckoutPending(localTripId: localId, failed: true);
    final request = entry.request;
    try {
      final result = await _service.completeTrip(
        request,
        tripId: entry.tripId,
        completedAt: entry.createdAt,
        forUser: userId,
      );
      // The server answered (saved or refused for good): out of the outbox,
      // also when this controller is gone meanwhile.
      _forget(localId);
      final deleted = _deleted.remove(localId);
      final cancelled = _cancelled.remove(localId);
      if (deleted || cancelled) {
        // Deleted or undone while it was on its way: take back what got
        // saved, also when this controller is gone meanwhile. A delete
        // keeps the items off the list, an undo puts them back.
        if (result is CheckoutSaved && deleted) {
          unawaited(
            _service.deleteHistory(result.trip.id, goneIsDone: true).catchError(
              (Object e) {
                debugPrint('⚠️ [HISTORY] Late delete failed: ${e.runtimeType}');
              },
            ),
          );
        } else if (result is CheckoutSaved) {
          unawaited(_service.undoTrip(result)); // never throws
        }
        if (mounted) _drop(localId);
        return result;
      }
      if (!mounted) return result;
      if (result is CheckoutSaved) {
        _pending.remove(localId);
        _held.remove(localId);
        _lastError.remove(localId);
        _saved[result.trip.id] = result;
        _localToServer[localId] = result.trip.id;
        final releaseNow = _releasedEarly.remove(localId);
        if (request.notifyUserIds.isNotEmpty) {
          unawaited(
            holdTripPush(
                  trip: result.trip,
                  recipients: request.notifyUserIds,
                  actorName: request.actorName,
                  languageCode: pushLanguageCode(),
                )
                .then((_) {
                  if (releaseNow) release(result.trip.id);
                })
                .catchError((Object e) {
                  debugPrint(
                    '⚠️ [HISTORY] Trip push not queued: ${e.runtimeType}',
                  );
                }),
          );
        }
        state = state.copyWith(
          trips: _sorted([
            result.trip,
            for (final t in state.trips)
              if (t.id != localId && t.id != result.trip.id) t,
          ]),
          sending: {...state.sending}..remove(localId),
        );
        _persist();
        _handedOver.remove(localId);
      } else {
        final late = _handedOver.remove(localId);
        _drop(localId);
        if (late) onLateRejection?.call(result);
      }
      return result;
    } catch (e) {
      debugPrint('❌ [HISTORY] Trip not saved: ${e.runtimeType}');
      if (!mounted) return CheckoutPending(localTripId: localId, failed: true);
      if (_deleted.remove(localId) || _cancelled.remove(localId)) {
        _drop(localId);
        return CheckoutPending(localTripId: localId, failed: true);
      }
      if (e is AccountChangedException) {
        // Another account signed in meanwhile: the outbox entry stays as it
        // is for its own account, which sends it when signed in again on
        // this device, unless signing out deleted that outbox (after the
        // warning about unsent changes, `countPendingChanges`).
        state = state.copyWith(
          sending: {...state.sending}..remove(localId),
          failed: {...state.failed, localId},
        );
        return CheckoutPending(localTripId: localId, failed: true);
      }
      // The newest content (a resend may have replaced the request).
      final next = (_pending[localId] ?? entry).withAttempt();
      if (_pending.containsKey(localId)) {
        _pending[localId] = next;
        _keep(next);
      }
      _lastError[localId] = e;
      state = state.copyWith(
        sending: {...state.sending}..remove(localId),
        failed: {...state.failed, localId},
      );
      // V1 holds it: V1 decides when to send again.
      if (!_held.contains(localId)) _scheduleRetry(localId, next.attempts, e);
      return CheckoutPending(localTripId: localId, failed: true);
    }
  }

  /// Tries [localId] again after the backoff of its [attempts]. A refusal
  /// waits for a tap, the next refresh or start instead.
  void _scheduleRetry(String localId, int attempts, Object error) {
    if (isPermanentRefusal(error)) return;
    _retryTimers.remove(localId)?.cancel();
    _retryTimers[localId] = _timerFactory(
      TripOutbox.delayAfterAttempt(attempts),
      () {
        _retryTimers.remove(localId);
        if (mounted &&
            state.failed.contains(localId) &&
            !_held.contains(localId)) {
          unawaited(retry(localId));
        }
      },
    );
  }

  /// Puts back what the outbox of the account kept (A-V22): the rows show
  /// "Nicht gespeichert" in the first frame and [refresh] sends them. V1 and
  /// the undo toast are long gone, so a refusal is said and the member
  /// pushes go as soon as the trip is saved.
  void _restore(String uid) {
    final entries = _outbox?.read(uid) ?? const <TripOutboxEntry>[];
    if (entries.isEmpty) return;
    for (final entry in entries) {
      _pending[entry.localId] = entry;
      _handedOver.add(entry.localId);
      _releasedEarly.add(entry.localId);
    }
    debugPrint('🔵 [HISTORY] ${entries.length} unsaved trip(s) restored');
    state = state.copyWith(
      trips: _sorted(_oneRowPerTrip([
        for (final e in entries)
          _preview(e.localId, uid, e.request, e.createdAt),
        for (final t in state.trips)
          if (!_pending.containsKey(t.id)) t,
      ])),
      failed: {...state.failed, for (final e in entries) e.localId},
    );
  }

  /// [trips] without the local rows of waiting trips the server already has
  /// (an earlier try got through, its answer was lost): such a trip shows
  /// once, as the server's row. Its entry stays until a send confirms it.
  List<ShoppingHistory> _oneRowPerTrip(List<ShoppingHistory> trips) {
    final saved = {
      for (final t in trips)
        if (!isLocalTripId(t.id)) t.id,
    };
    return [
      for (final t in trips)
        if (!isLocalTripId(t.id) || !saved.contains(_pending[t.id]?.tripId)) t,
    ];
  }

  void _keep(TripOutboxEntry entry) {
    final uid = userId;
    final outbox = _outbox;
    if (uid == null || outbox == null) return;
    unawaited(
      outbox.put(uid, entry).catchError((Object e) {
        debugPrint('⚠️ [HISTORY] Outbox not written: ${e.runtimeType}');
      }),
    );
  }

  void _forget(String localId) {
    final uid = userId;
    final outbox = _outbox;
    if (uid == null || outbox == null) return;
    unawaited(
      outbox.remove(uid, localId).catchError((Object e) {
        debugPrint('⚠️ [HISTORY] Outbox not written: ${e.runtimeType}');
      }),
    );
  }

  /// "Widerrufen" (V3): takes the trip back, with a split saved in the same
  /// chain, and drops its pushes. A trip still on its way is cancelled.
  Future<UndoTripResult> undo(String requestedId) async {
    // A late server answer replaced the local entry: undo the saved trip.
    final tripId = _localToServer[requestedId] ?? requestedId;
    if (isLocalTripId(tripId)) {
      if (state.sending.contains(tripId)) _cancelled.add(tripId);
      _drop(tripId);
      return UndoTripResult.undone;
    }
    final saved = _saved[tripId];
    if (saved == null) return UndoTripResult.refused;
    final result = await _service.undoTrip(saved);
    if (result == UndoTripResult.undone) {
      // Only now: a refused undo keeps the trip, and its push still goes.
      unawaited(_pushes?.cancel(tripId));
      _saved.remove(tripId);
      _localToServer.remove(requestedId);
      if (mounted) remove(tripId);
    }
    return result;
  }

  /// Puts [trip] in the history or replaces it (amount, market, split
  /// changed in V5 to V7).
  void upsert(ShoppingHistory trip) {
    state = state.copyWith(
      trips: _sorted([
        trip,
        for (final t in state.trips)
          if (t.id != trip.id) t,
      ]),
    );
    _persist();
  }

  /// Takes [tripId] out of the history (deleted, undone).
  void remove(String tripId) {
    if (!state.trips.any((t) => t.id == tripId)) return;
    state = state.copyWith(
      trips: [
        for (final t in state.trips)
          if (t.id != tripId) t,
      ],
    );
    _persist();
  }

  /// "Einkauf löschen" (V13): out of the list at once, back on failure (the
  /// error is rethrown for "Löschen hat nicht geklappt."). A trip not saved
  /// yet is dropped for good: it is never sent later. So is a waiting entry
  /// of a saved trip (its answer was lost), so no resend brings it back.
  Future<void> deleteTrip(String tripId) async {
    if (isLocalTripId(tripId)) {
      _dropForDelete(tripId);
      return;
    }
    // A waiting entry of this trip (its answer was lost) goes only once the
    // server deleted the trip: if the delete fails, the row comes back and
    // the entry still completes it.
    final waiting = [
      for (final e in _pending.values)
        if (e.tripId == tripId) e.localId,
    ];
    final before = state.trips;
    remove(tripId);
    try {
      // Already gone (a late delete of a send was faster) counts as done.
      await _service.deleteHistory(tripId, goneIsDone: true);
    } catch (e) {
      if (mounted) {
        state = state.copyWith(trips: before);
        _persist();
      }
      rethrow;
    }
    var savedMeanwhile = false;
    for (final id in waiting) {
      if (!_pending.containsKey(id)) {
        savedMeanwhile = true; // its send ended while the delete ran
      } else {
        // Still on its way: it deletes what it saves.
        if (!mounted || state.sending.contains(id)) _deleted.add(id);
        if (mounted) {
          _drop(id);
        } else {
          _forget(id);
        }
      }
    }
    // A send that saved it again while the delete ran: delete once more
    // (already gone counts as done).
    if (savedMeanwhile) {
      await _service.deleteHistory(tripId, goneIsDone: true);
    }
    if (!mounted) return;
    remove(tripId); // a save that landed while the delete was on its way
  }

  /// Queues the "{name} hat bei {store} eingekauft" push to [recipients]
  /// (V14) behind the undo window; [release] sends it earlier.
  Future<void> holdTripPush({
    required ShoppingHistory trip,
    required List<String> recipients,
    required String? actorName,
    required String languageCode,
  }) async {
    final queue = _pushes;
    final to = [
      for (final id in recipients)
        if (id != userId) id,
    ];
    if (queue == null || to.isEmpty) return;
    final name = (actorName == null || actorName.trim().isEmpty)
        ? AppTranslations.get('hist_member_unknown', languageCode)
        : actorName.trim();
    final store = trip.storeChainId == null
        ? null
        : StoreChainDirectory.byId(trip.storeChainId!)?.displayName;
    final n = trip.totalItems;
    final key = store == null ? 'notif_trip_done_no_store' : 'notif_trip_done';
    await queue.enqueue(
      DeferredTripPush(
        tripId: trip.id,
        userIds: to,
        title: trip.listName,
        body: AppTranslations.get(
          n == 1 ? '${key}_one' : key,
          languageCode,
          params: {'name': name, 'store': ?store, 'n': '$n'},
        ),
        data: {
          'type': 'shopping_complete',
          'listId': trip.listId,
          'history_id': trip.id,
        },
        notBefore: _now().add(tripPushHold),
      ),
    );
  }

  /// The undo toast of [tripId] is gone: its pushes go out now. A trip
  /// still on its way releases them as soon as it is saved. "Widerrufen"
  /// stays possible on the server ([tripUndoServerWindow]).
  void release(String requestedId) {
    final tripId = _localToServer[requestedId] ?? requestedId;
    if (isLocalTripId(tripId)) {
      _releasedEarly.add(tripId);
      return;
    }
    unawaited(_pushes?.release(tripId));
  }

  /// Drops [localId] for "Einkauf löschen"; a send on its way deletes what
  /// it saved.
  void _dropForDelete(String localId) {
    if (state.sending.contains(localId)) _deleted.add(localId);
    _drop(localId);
  }

  void _drop(String localId) {
    _pending.remove(localId);
    _held.remove(localId);
    _lastError.remove(localId);
    _retryTimers.remove(localId)?.cancel();
    _forget(localId);
    state = state.copyWith(
      trips: [
        for (final t in state.trips)
          if (t.id != localId) t,
      ],
      sending: {...state.sending}..remove(localId),
      failed: {...state.failed}..remove(localId),
    );
  }

  ShoppingHistory _preview(
    String id,
    String uid,
    CheckoutRequest r,
    DateTime at,
  ) => ShoppingHistory(
        id: id,
        userId: uid,
        listId: r.listId,
        listName: r.listName,
        totalItems: r.checkedItems.length,
        completedAt: at,
        totalCost: r.totalCostCents == null
            ? null
            : centsToEuros(r.totalCostCents!),
        storeChainId: r.chainId,
        storeSource: r.chainId == null ? null : r.storeSource?.name,
        totalCostSource: r.totalCostCents == null ? null : 'user',
        completedBy: uid,
        items: [
          for (final item in r.checkedItems)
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

  void _persist() {
    final uid = userId;
    final cache = _cache;
    if (uid == null || cache == null) return;
    unawaited(
      cache
          .writeTrips(uid, [
            for (final t in state.trips)
              if (!isLocalTripId(t.id)) t,
          ], now: _now())
          .catchError((Object e) {
            debugPrint('⚠️ [HISTORY] Cache not written: ${e.runtimeType}');
          }),
    );
  }

  static List<ShoppingHistory> _sorted(List<ShoppingHistory> trips) =>
      [...trips]..sort((a, b) => b.completedAt.compareTo(a.completedAt));

  @override
  void dispose() {
    for (final timer in _retryTimers.values) {
      timer.cancel();
    }
    _retryTimers.clear();
    super.dispose();
  }
}

/// The local history cache of the signed-in account; null until the
/// preferences are loaded (they are preloaded in `main`).
final tripHistoryCacheProvider = Provider<TripHistoryCache?>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider).valueOrNull;
  return prefs == null ? null : TripHistoryCache(prefs);
});

/// The checkouts of the signed-in account that wait for the server
/// (A-V22); null until the preferences are loaded.
final tripOutboxProvider = Provider<TripOutbox?>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider).valueOrNull;
  return prefs == null ? null : TripOutbox(prefs);
});

/// Trip pushes held behind the undo window.
final tripPushQueueProvider = Provider<TripPushQueue>((ref) {
  final queue = TripPushQueue(
    // Lazily: the push service reads Supabase when it is created.
    send: ({
      required List<String> userIds,
      required String title,
      required String body,
      Map<String, dynamic>? data,
    }) => PushNotificationService.instance.sendToUsers(
      userIds: userIds,
      title: title,
      body: body,
      data: data,
    ),
  );
  ref.onDispose(queue.dispose);
  return queue;
});

/// The history (L3): the cache in the first frame, then the newest page
/// from the server; appended on checkout instead of reloaded (Bug 3).
/// Synchronous for W11's screens, Home and Teil A.
final tripHistoryProvider =
    StateNotifierProvider<TripHistoryController, TripHistoryState>((ref) {
      final controller = TripHistoryController(
        service: ref.watch(shoppingHistoryServiceProvider),
        userId: ref.watch(authUserIdProvider),
        cache: ref.watch(tripHistoryCacheProvider),
        pushes: ref.watch(tripPushQueueProvider),
        outbox: ref.watch(tripOutboxProvider),
        onLateRejection: showLateCheckoutRejection,
        beforeResend: (listId) => ref
            .read(itemWriteQueueProvider)
            .flush(listId, timeout: const Duration(seconds: 3)),
      );
      // Back online: trips that failed go out again at once (I4, A-V22).
      ref.listen<bool>(isOfflineProvider, (was, offline) {
        if (was == true && !offline) controller.retryFailed();
      });
      return controller;
    });

/// One trip from [tripHistoryProvider], or null when it is not known here.
final historyTripProvider = Provider.family<ShoppingHistory?, String>(
  (ref, tripId) => ref.watch(
    tripHistoryProvider.select(
      (s) => s.trips.where((t) => t.id == tripId).firstOrNull,
    ),
  ),
);

// ------------------------------------------------------------------ summaries

/// What the list overview row "Einkäufe" shows (A-V12): "November · 6".
@immutable
class HistoryEntrySummary {
  const HistoryEntrySummary({
    required this.month,
    required this.tripsThisMonth,
    required this.hasTrips,
  });

  /// The current month (day 1).
  final DateTime month;

  /// Trips completed in [month] (local ones included).
  final int tripsThisMonth;

  /// Whether there is any trip at all (else the row can say nothing).
  final bool hasTrips;

  @override
  bool operator ==(Object other) =>
      other is HistoryEntrySummary &&
      other.month == month &&
      other.tripsThisMonth == tripsThisMonth &&
      other.hasTrips == hasTrips;

  @override
  int get hashCode => Object.hash(month, tripsThisMonth, hasTrips);
}

/// The clock of the summaries; override in tests.
final historyClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// Synchronous summary for the row "Einkäufe" (A-V12), from the history in
/// the first frame.
final historyEntrySummaryProvider = Provider<HistoryEntrySummary>((ref) {
  final now = ref.watch(historyClockProvider)();
  final trips = ref.watch(tripHistoryProvider.select((s) => s.trips));
  final month = DateTime(now.year, now.month);
  return HistoryEntrySummary(
    month: month,
    tripsThisMonth: tripsInMonth(
      trips,
      year: now.year,
      month: now.month,
    ).length,
    hasTrips: trips.isNotEmpty,
  );
});

// ------------------------------------------------------------------ open shares

/// Open shares of Kosten teilen (V8, L8): the cache first, then the server.
@immutable
class OpenSharesState {
  const OpenSharesState({
    this.shares = const [],
    this.synced = false,
    this.failed = const {},
    this.error,
  });

  /// Open shares that involve the person, plus those settled in the last
  /// 30 days, newest trip first.
  final List<OpenShare> shares;
  final bool synced;

  /// Shares whose paid change was not saved ("Nicht gespeichert").
  final Set<String> failed;
  final Object? error;

  OpenSharesState copyWith({
    List<OpenShare>? shares,
    bool? synced,
    Set<String>? failed,
    Object? error,
    bool clearError = false,
  }) => OpenSharesState(
    shares: shares ?? this.shares,
    synced: synced ?? this.synced,
    failed: failed ?? this.failed,
    error: clearError ? null : (error ?? this.error),
  );
}

/// Reads the open shares and marks them paid optimistically.
class OpenSharesController extends StateNotifier<OpenSharesState> {
  OpenSharesController({
    required ExpenseSplitService service,
    required this.userId,
    TripHistoryCache? cache,
  }) : _service = service,
       _cache = cache,
       super(
         OpenSharesState(
           shares: userId == null || cache == null
               ? const []
               : cache.readShares(userId),
           synced: userId == null,
         ),
       ) {
    if (userId != null) unawaited(refresh());
  }

  final ExpenseSplitService _service;
  final TripHistoryCache? _cache;
  final String? userId;

  /// Counts the saves per share: only the newest one decides its row.
  final Map<String, int> _paidTurn = {};

  /// The last paid state the server confirmed per share (or the state
  /// before the first tap), where a refused newest save goes back to.
  final Map<String, OpenShare> _confirmed = {};

  /// Saves per share still waiting for the server.
  final Map<String, int> _pending = {};

  /// Reads the shares again. Never throws.
  Future<void> refresh() async {
    final uid = userId;
    if (uid == null) return;
    try {
      final shares = await _service.getOpenShares();
      if (!mounted) return;
      for (final s in shares) {
        if (_confirmed.containsKey(s.splitId)) _confirmed[s.splitId] = s;
      }
      state = state.copyWith(shares: shares, synced: true, clearError: true);
      unawaited(_cache?.writeShares(uid, shares));
    } catch (e) {
      debugPrint('⚠️ [SPLIT] Open shares not read: ${e.runtimeType}');
      if (mounted) state = state.copyWith(error: e);
    }
  }

  /// "Bezahlt" / "Wieder offen": at once, back with "Nicht gespeichert"
  /// when the server refuses. True when saved.
  ///
  /// Only the newest save of a share decides its row: a late refusal of an
  /// older one ("Bezahlt", then "Widerrufen") changes nothing, so nobody
  /// has to send the newest choice again (that sent the other person a
  /// second push, F11). A refused newest save goes back to the last state
  /// the server confirmed (answers count in the order they arrive). When an
  /// older save succeeds after the newest was refused, the row follows it
  /// once no save of the share is waiting any more.
  Future<bool> setPaid(String splitId, bool isPaid) async {
    final turn = (_paidTurn[splitId] ?? 0) + 1;
    _paidTurn[splitId] = turn;
    for (final s in state.shares) {
      if (s.splitId == splitId) _confirmed.putIfAbsent(splitId, () => s);
    }
    state = state.copyWith(
      shares: [
        for (final s in state.shares)
          s.splitId == splitId
              ? s.copyWith(isPaid: isPaid, paidAt: DateTime.now())
              : s,
      ],
      failed: {...state.failed}..remove(splitId),
    );
    _pending[splitId] = (_pending[splitId] ?? 0) + 1;
    final saved = await _service.setPaid(splitId, isPaid);
    final waiting = (_pending[splitId] ?? 1) - 1;
    _pending[splitId] = waiting;
    if (saved != null) {
      final row = _confirmed[splitId];
      if (row != null) {
        _confirmed[splitId] = row.copyWith(
          isPaid: saved.isPaid,
          paidAt: saved.paidAt,
        );
      }
    }
    if (!mounted) return saved != null;
    if (_paidTurn[splitId] != turn) {
      // Superseded. Only when the newest was refused and nothing waits any
      // more does the row show what the server now holds (this save).
      if (saved != null && waiting == 0 && state.failed.contains(splitId)) {
        _showConfirmed(splitId);
      }
      return saved != null;
    }
    if (saved == null) {
      _showConfirmed(splitId);
      state = state.copyWith(failed: {...state.failed, splitId});
      return false;
    }
    final uid = userId;
    if (uid != null) unawaited(_cache?.writeShares(uid, state.shares));
    return true;
  }

  /// Puts the last confirmed paid state of [splitId] on its row.
  void _showConfirmed(String splitId) {
    final confirmed = _confirmed[splitId];
    if (confirmed == null) return;
    state = state.copyWith(
      shares: [
        for (final s in state.shares)
          s.splitId == splitId
              ? s.copyWith(isPaid: confirmed.isPaid, paidAt: confirmed.paidAt)
              : s,
      ],
    );
  }
}

/// Open shares of the signed-in person (V8, Home hints).
final openSharesProvider =
    StateNotifierProvider<OpenSharesController, OpenSharesState>((ref) {
      return OpenSharesController(
        service: ref.watch(expenseSplitServiceProvider),
        userId: ref.watch(authUserIdProvider),
        cache: ref.watch(tripHistoryCacheProvider),
      );
    });

/// What the list overview row "Offene Beträge" shows (A-V12, A-V13).
@immutable
class OpenBalancesSummary {
  const OpenBalancesSummary({
    required this.openCount,
    required this.owedToMeCents,
    required this.iOweCents,
    required this.people,
  });

  /// Unpaid shares that involve the person.
  final int openCount;

  /// What others still owe the person.
  final int owedToMeCents;

  /// What the person still owes others.
  final int iOweCents;

  /// How many different people are involved (names, for "mehrere").
  final int people;

  /// Both directions together, for the row value ("34,60 €").
  int get totalOpenCents => owedToMeCents + iOweCents;

  @override
  bool operator ==(Object other) =>
      other is OpenBalancesSummary &&
      other.openCount == openCount &&
      other.owedToMeCents == owedToMeCents &&
      other.iOweCents == iOweCents &&
      other.people == people;

  @override
  int get hashCode => Object.hash(openCount, owedToMeCents, iOweCents, people);
}

/// Synchronous open amounts for the row "Offene Beträge" (A-V12); null
/// while the module Kosten teilen is off, signed out or nothing is open.
final openBalancesSummaryProvider = Provider<OpenBalancesSummary?>((ref) {
  final me = ref.watch(authUserIdProvider);
  if (me == null) return null;
  if (!ref.watch(moduleEnabledProvider(AppModule.costSplit))) return null;
  final shares = ref.watch(openSharesProvider.select((s) => s.shares));
  var owed = 0;
  var owe = 0;
  var count = 0;
  final people = <String>{};
  for (final share in shares) {
    if (share.isPaid) continue;
    if (share.isOwedTo(me)) {
      owed += share.amountCents;
      people.add(share.userId ?? 'name:${share.participantName}');
    } else if (share.isOwedBy(me)) {
      owe += share.amountCents;
      people.add(share.paidByUserId ?? 'name:${share.paidByName}');
    } else {
      continue;
    }
    count++;
  }
  if (count == 0) return null;
  return OpenBalancesSummary(
    openCount: count,
    owedToMeCents: owed,
    iOweCents: owe,
    people: people.length,
  );
});

/// Members of a list for "Kosten teilen" (V1, V7): account ids and names,
/// the person first. Empty while loading or failing.
@immutable
class SplitMember {
  const SplitMember({required this.userId, required this.name});

  final String userId;

  /// Display name; empty when unknown.
  final String name;
}

/// [splitCandidateMembersProvider] as [SplitMember]s; null while loading.
final splitMembersProvider =
    Provider.autoDispose.family<List<SplitMember>?, String>((ref, listId) {
      final me = ref.watch(authUserIdProvider);
      final raw = ref.watch(splitCandidateMembersProvider(listId));
      final rows = raw.valueOrNull;
      if (rows == null) return raw.hasError ? const [] : null;
      final members = <SplitMember>[];
      for (final row in rows) {
        final id = row['user_id'] as String?;
        if (id == null || members.any((m) => m.userId == id)) continue;
        final user = row['user'] as Map<String, dynamic>?;
        members.add(
          SplitMember(
            userId: id,
            name: (user?['display_name'] as String?)?.trim() ?? '',
          ),
        );
      }
      members.sort((a, b) {
        if (a.userId == me) return -1;
        if (b.userId == me) return 1;
        return 0;
      });
      return members;
    });
