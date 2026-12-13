import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import 'package:shoply/core/localization/app_localizations.dart';
import 'package:shoply/core/localization/app_translations.dart';
import 'package:shoply/data/models/shopping_item_model.dart';
import 'package:shoply/data/repositories/item_repository.dart';
import 'package:shoply/data/services/connectivity_service.dart';
import 'package:shoply/data/services/item_write_queue.dart';
import 'package:shoply/data/services/offline_cache_service.dart';
import 'package:shoply/data/services/unread_service.dart';
import 'package:shoply/data/services/widget_service.dart';
import 'package:shoply/presentation/state/auth_provider.dart';

/// Item repository provider
final itemRepositoryProvider = Provider<ItemRepository>((ref) {
  return ItemRepository.instance;
});

/// The queue every list item write goes through: stored on the device
/// first, sent at once, and again when the connection is back, on the
/// backoff timer and after a restart.
final itemWriteQueueProvider = Provider<ItemWriteQueue>((ref) {
  final repository = ref.watch(itemRepositoryProvider);
  final connectivity = ConnectivityService.instance;
  final queue = ItemWriteQueue(
    send: (write) => sendItemWrite(repository, write),
    onSent: (write, saved) => sendItemPush(repository, write, saved),
    prefs: SharedPreferences.getInstance,
    currentUserId: () => _userIdOf(repository),
    isOnline: () => connectivity.isOnline,
  );
  final online = connectivity.onStatusChanged.listen((isOnline) {
    if (isOnline) unawaited(queue.retryAll());
  });
  unawaited(queue.processDue());
  ref.onDispose(() {
    unawaited(online.cancel());
    queue.dispose();
  });
  return queue;
});

/// Follows the sign-in for [itemWriteQueueProvider]: signed in, what an
/// earlier start (or session) left waiting goes out right away; signed out,
/// the queue forgets its entries in memory and stores nothing, so a
/// deliberate sign-out that removed them from the device (Konzept 18 §7.2)
/// does not bring them back. Signed out before the queue exists, nothing is
/// created. Listened to once by the app root (`AvoApp`).
final itemWriteQueueStarterProvider = Provider<void>((ref) {
  final userId = ref.watch(authUserIdProvider);
  if (userId == null) {
    if (ref.exists(itemWriteQueueProvider)) {
      unawaited(ref.read(itemWriteQueueProvider).accountChanged(null));
    }
    return;
  }
  final queue = ref.read(itemWriteQueueProvider);
  unawaited(queue.accountChanged(userId).then((_) => queue.processDue()));
});

String? _userIdOf(ItemRepository repository) {
  try {
    return repository.currentUserId;
  } catch (_) {
    return null; // A fake repository without a session.
  }
}

/// Ids of placeholders from builds before the queue made row ids on the
/// device; they never exist on the server.
bool _isLocalOnlyId(String id) => id.startsWith('pending-');

/// Sends one queued [write] through [repository]; pushes are not sent here
/// but by [sendItemPush] once the queue has the answer (an answer that came
/// after the try had given up must not push a second time).
///
/// - An add is inserted with its own row id, never merged into another row.
///   A 23505 for that id means an earlier try got through and only its
///   answer was lost: the row is read and counts as sent.
/// - An increase reads the row now and writes its amount plus the delta (so
///   a partner's change in between is kept). If the row is gone, done or
///   moved, the item is added as a row of its own instead of being lost.
Future<ShoppingItemModel?> sendItemWrite(
  ItemRepository repository,
  ItemWrite write,
) async {
  switch (write.kind) {
    case ItemWriteKind.add:
      return _insertOnce(
        repository,
        listId: write.listId,
        id: _isLocalOnlyId(write.itemId) ? null : write.itemId,
        request: write.columns,
      );
    case ItemWriteKind.increase:
      return _increaseOnce(repository, write);
    case ItemWriteKind.update:
      if (_isLocalOnlyId(write.itemId)) {
        throw ArgumentError('Row of an old placeholder');
      }
      return repository.updateItem(write.itemId, write.columns);
    case ItemWriteKind.delete:
      // Nothing on the server under a placeholder id.
      if (_isLocalOnlyId(write.itemId)) return null;
      await repository.deleteItem(write.itemId);
      return null;
  }
}

/// The push of a write that went through ([ItemWritePush]), only while the
/// change is fresh ([ItemWrite.pushFresh]): after a trip without signal the
/// others do not get a burst of old messages.
void sendItemPush(
  ItemRepository repository,
  ItemWrite write,
  ShoppingItemModel? saved,
) {
  if (saved == null) return;
  if (DateTime.now().difference(write.createdAt) >= ItemWrite.pushFresh) {
    return;
  }
  switch (write.push) {
    case ItemWritePush.added:
      repository.sendItemAddedNotification(
        listId: saved.listId,
        itemName: saved.name,
      );
    case ItemWritePush.toggled:
      repository.sendItemToggledNotification(saved);
    case ItemWritePush.none:
      break;
  }
}

/// Repositories whose server refused an id made by the app (42501): their
/// later adds let the server pick the id at once instead of failing first.
final Expando<bool> _ownIdsRefused = Expando<bool>('ownIdsRefused');

Future<ShoppingItemModel> _insertOnce(
  ItemRepository repository, {
  required String listId,
  required String? id,
  required Map<String, dynamic> request,
}) async {
  final r = request;
  Future<ShoppingItemModel> insert(String? id) => repository.insertItem(
    id: id,
    listId: listId,
    name: r['name'] as String,
    quantity: (r['quantity'] as num?)?.toDouble() ?? 1.0,
    unit: r['unit'] as String?,
    category: r['category'] as String?,
    notes: r['notes'] as String?,
    isDietWarning: r['is_diet_warning'] as bool? ?? false,
    barcode: r['barcode'] as String?,
    price: (r['price'] as num?)?.toDouble(),
    priceCurrency: r['price_currency'] as String?,
    priceRetailer: r['price_retailer'] as String?,
    priceUnit: r['price_unit'] as String?,
    priceOldValue: (r['price_old_value'] as num?)?.toDouble(),
    autoParse: r['auto_parse'] as bool? ?? true,
  );
  if (id == null || (_ownIdsRefused[repository] ?? false)) {
    return insert(null);
  }
  try {
    return await insert(id);
  } on PostgrestException catch (e) {
    if (isDuplicateItemError(e)) {
      final existing = await repository.getItem(id);
      if (existing != null) return existing;
      rethrow; // Another unique rule: a real refusal.
    }
    if (e.code == '42501') {
      // The policy may not take an id chosen by the app (OPEN-ISSUES): the
      // server picks one, from now on at once. A repeated try can then add
      // the item twice.
      debugPrint('⚠️ [ITEMS_PROVIDER] Own row ids refused, server ids now');
      _ownIdsRefused[repository] = true;
      return insert(null);
    }
    rethrow;
  }
}

Future<ShoppingItemModel> _increaseOnce(
  ItemRepository repository,
  ItemWrite write,
) async {
  final c = write.columns;
  final delta = (c['delta'] as num?)?.toDouble() ?? 0;
  final marker = c['marker'] as String;
  final price = Map<String, dynamic>.from(c['price'] as Map? ?? const {});
  final target = await repository.getItem(write.itemId);
  final joinable =
      target != null && target.listId == write.listId && !target.isChecked;
  if (joinable) {
    // A repeated try whose first one got through: the row carries our mark.
    if (target.updatedAt.isAtSameMomentAs(DateTime.parse(marker))) {
      return target;
    }
    try {
      return await repository.updateItem(write.itemId, {
        'quantity': target.quantity + delta,
        'updated_at': marker,
        ...price,
      });
    } on PostgrestException catch (e) {
      // Gone between reading and writing: add it as a row of its own.
      if (e.code != 'PGRST116') rethrow;
    }
  }
  final own = write.rowModel;
  return _insertOnce(
    repository,
    listId: write.listId,
    id: own?.id,
    request: Map<String, dynamic>.from(c['add'] as Map? ?? const {}),
  );
}

/// State notifier for managing items in a list.
///
/// Every add, check-off, edit and delete shows at once and goes through the
/// [ItemWriteQueue] (stored first, then sent): without a connection it
/// stays and is sent later, also after a restart; every server snapshot is
/// shown with the waiting writes on top, so a reload never undoes them. A
/// row's writes go out in the order of the taps. Only a refusal by the
/// server rolls the row back. Prices, reordering and the undo of a price
/// still write directly ([_mutate]). Remote changes arrive through a
/// realtime channel that is only open while something watches this list
/// (see [itemsNotifierProvider]) and are debounced into one reload.
class ItemsNotifier extends StateNotifier<AsyncValue<List<ShoppingItemModel>>> {
  final ItemRepository _repository;
  final String listId;

  /// The shared queue from [itemWriteQueueProvider], or one of this
  /// notifier's own (in memory) when none is given.
  final ItemWriteQueue _queue;
  final bool _ownsQueue;
  StreamSubscription<ItemWriteEvent>? _queueEvents;
  final _rejections = StreamController<ItemWriteRejected>.broadcast();

  /// How long [deleteItemLater] holds a delete when its toast never reports
  /// back (the app was closed): long enough for a toast VoiceOver paused.
  static const Duration defaultDeleteHold = Duration(minutes: 1);

  /// Rows hidden by [deleteItemLater], with their place, for [undoDelete].
  final Map<String, ({ShoppingItemModel row, int index})> _heldDeletes = {};

  /// The rows as the server last answered (snapshots and sent writes): the
  /// base an increase is shown on, so showing it twice never adds twice.
  Map<String, ShoppingItemModel> _serverRows = {};

  /// The offline cache and the home screen widget follow the list with a
  /// short pause: a burst of taps is one save, not one per tap.
  Timer? _localSave;
  static const _localSaveDelay = Duration(milliseconds: 300);

  /// Bumped by every load and every mutation; a load whose number is no
  /// longer current finished after newer data and is dropped.
  int _generation = 0;

  /// Loads started so far. A load dropped for a write of this device (not
  /// overtaken by a newer load) is followed by another one: its snapshot
  /// may carry a partner's change, and the echo of the own write that used
  /// to reload the list is filtered now (G10 Abnahme 1).
  int _loadsStarted = 0;

  /// The list may be behind the server: the newest load failed or got no
  /// answer in time, or a reload was cancelled with the realtime channel.
  /// While someone looks at the list it loads again with a backoff
  /// ([retryDelays]); a sent write, the connection coming back and opening
  /// the list again load at once.
  bool _behind = false;
  Timer? _retry;
  int _retries = 0;

  /// Pauses between the loads after a failed one (the last one repeats).
  static const defaultRetryDelays = [
    Duration(seconds: 2),
    Duration(seconds: 5),
    Duration(seconds: 15),
    Duration(seconds: 60),
  ];
  final List<Duration> _retryDelays;

  /// Direct writes in flight ([_mutate]). Realtime echoes are held back
  /// until all of them landed, so a reload never shows a half-written state.
  int _pendingWrites = 0;
  bool _reloadWanted = false;

  bool _realtimeActive = false;
  Timer? _realtimeDebounce;
  DateTime? _lastSyncedAt;
  String? _listName;

  static const _realtimeDebounceDelay = Duration(milliseconds: 300);

  /// A load that gets no answer (Wi-Fi without throughput in the shop)
  /// falls back after this like any other failed load; its answer still
  /// counts when it comes later and no newer load started meanwhile.
  static const defaultLoadTimeout = Duration(seconds: 10);
  final Duration _loadTimeout;

  /// Back online: catch up with what changed meanwhile (G10).
  StreamSubscription<bool>? _connectivity;

  /// Seeds from the warmed in-memory cache when one exists, so the detail
  /// screen's very first frame is already populated instead of showing a
  /// spinner until Supabase answers (stale-while-revalidate). [loadItems]
  /// then reconciles with the server.
  ItemsNotifier(
    ItemRepository repository,
    this.listId, {
    ItemWriteQueue? queue,
    Stream<bool>? connectivityChanges,
    Duration loadTimeout = defaultLoadTimeout,
    List<Duration> retryDelays = defaultRetryDelays,
  }) : _repository = repository,
       _loadTimeout = loadTimeout,
       _retryDelays = retryDelays,
       _queue = queue ?? _memoryQueue(repository),
       _ownsQueue = queue == null,
       super(_seed(listId)) {
    _queueEvents = _queue.events.listen(_onQueueEvent);
    _connectivity =
        (connectivityChanges ?? ConnectivityService.instance.onStatusChanged)
            .listen(_onConnectivity);
    loadItems();
  }

  /// Reloads when the connection is back while someone looks at the list
  /// (realtime on); otherwise [startRealtime] catches up later.
  void _onConnectivity(bool online) {
    if (online && mounted && _realtimeActive) _loadUnlessWriting();
  }

  static ItemWriteQueue _memoryQueue(ItemRepository repository) =>
      ItemWriteQueue(
        send: (write) => sendItemWrite(repository, write),
        onSent: (write, saved) => sendItemPush(repository, write, saved),
      );

  static AsyncValue<List<ShoppingItemModel>> _seed(String listId) {
    final cached = OfflineCacheService.instance.getCachedListItemsSync(listId);
    if (cached == null) return const AsyncValue.loading();
    return AsyncValue.data(cached);
  }

  /// Changes of this list that the server refused later, when nobody was
  /// waiting for them any more (they had waited for the connection). The
  /// list already shows the server's state again; the screen only tells the
  /// person. A refusal at once comes as the error of the call instead.
  Stream<ItemWriteRejected> get rejectedWrites => _rejections.stream;

  /// Sends this list's waiting changes now and waits for them, at most
  /// [timeout]: before something reads the server's state of the list
  /// ("Einkauf abschließen"). Returns whether nothing is left waiting (held
  /// deletes aside).
  Future<bool> flushWrites({Duration timeout = const Duration(seconds: 5)}) =>
      _queue.flush(listId, timeout: timeout);

  String? get _userId => _userIdOf(_repository);

  // ---------------------------------------------------------------------------
  // Realtime
  // ---------------------------------------------------------------------------

  /// Opens the realtime channel (idempotent). Catches up with a reload when
  /// the data may have gone stale while nobody was listening.
  void startRealtime() {
    if (_realtimeActive || !mounted) return;
    _realtimeActive = true;
    _repository.subscribeToItemChanges(
      listId,
      _onRemoteChange,
      hasItem: _hasItem,
    );
    final lastSync = _lastSyncedAt;
    if (_behind ||
        lastSync != null &&
            DateTime.now().difference(lastSync) > const Duration(seconds: 2)) {
      _loadUnlessWriting();
    }
  }

  /// Whether [itemId] is on this list as shown (for the unfiltered delete
  /// events of the realtime channel; an own delete is gone from it).
  /// A channel still leaving after [dispose] may deliver one more event.
  bool _hasItem(String itemId) =>
      mounted && (state.valueOrNull?.any((i) => i.id == itemId) ?? false);

  void stopRealtime() {
    if (!_realtimeActive) return;
    _realtimeActive = false;
    // A reload that was about to run is owed when the list opens again.
    if (_realtimeDebounce?.isActive ?? false) _behind = true;
    _realtimeDebounce?.cancel();
    _retry?.cancel();
    // Opened again later, it starts with the short pause.
    _retries = 0;
    _repository.unsubscribeFromItemChanges(listId);
  }

  /// Loads at once, unless direct writes are in flight: then once they
  /// landed (a load meanwhile could show a half-written state).
  void _loadUnlessWriting() {
    if (_pendingWrites > 0) {
      _reloadWanted = true;
      return;
    }
    loadItems();
  }

  /// A change of the list on the server (a partner's realtime event, or a
  /// dropped load that may have carried one): one debounced reload, after
  /// the direct writes in flight.
  void _onRemoteChange() {
    if (_pendingWrites > 0) {
      _reloadWanted = true;
      return;
    }
    _realtimeDebounce?.cancel();
    _realtimeDebounce = Timer(_realtimeDebounceDelay, () {
      if (!mounted) return;
      // A direct write started meanwhile: reload after it landed.
      if (_pendingWrites > 0) {
        _reloadWanted = true;
        return;
      }
      loadItems();
    });
  }

  @override
  void dispose() {
    if (_localSave?.isActive ?? false) {
      _localSave!.cancel();
      _saveLocal();
    }
    stopRealtime();
    unawaited(_connectivity?.cancel());
    unawaited(_queueEvents?.cancel());
    unawaited(_rejections.close());
    if (_ownsQueue) _queue.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Loading
  // ---------------------------------------------------------------------------

  Future<void> loadItems() async {
    final generation = ++_generation;
    final load = ++_loadsStarted;
    if (state is! AsyncData) {
      state = const AsyncValue.loading();
    }
    final request = _repository.getListItems(listId);
    List<ShoppingItemModel> items;
    try {
      items = await request.timeout(_loadTimeout);
    } on TimeoutException catch (error, stackTrace) {
      // No answer yet: fall back now, but keep waiting for it (G10 Abnahme 2).
      if (load == _loadsStarted) _markBehind();
      if (mounted && generation == _generation) {
        await _loadFailed(error, stackTrace);
      }
      try {
        items = await request;
      } catch (_) {
        return; // Failed after all: behind already, the fallback shows.
      }
      if (load != _loadsStarted) return; // A newer load answers instead.
    } catch (error, stackTrace) {
      if (load == _loadsStarted) _markBehind();
      if (!mounted || generation != _generation) return;
      await _loadFailed(error, stackTrace);
      return;
    }
    // The waiting writes go on top, so they must be read from disk first.
    if (!_queue.isLoaded) await _queue.ready;
    if (!mounted) return;
    if (generation != _generation) {
      // A write of this device came in between, so the snapshot may predate
      // it and is dropped. It may also carry a partner's change whose only
      // trigger was this load: load again (a newer load does that itself).
      if (load == _loadsStarted) _onRemoteChange();
      return;
    }
    _behind = false;
    _retries = 0;
    _retry?.cancel();
    _lastSyncedAt = DateTime.now();
    _serverRows = {for (final i in items) i.id: i};
    _commit(items);
  }

  /// The newest load failed: load again after a pause while someone looks
  /// at the list (an older load it overtook may have carried a partner's
  /// change, and a server error does not change the connectivity).
  void _markBehind() {
    _behind = true;
    if (!mounted || !_realtimeActive || (_retry?.isActive ?? false)) return;
    final delay = _retryDelays[_retries.clamp(0, _retryDelays.length - 1)];
    _retries++;
    _retry = Timer(delay, () {
      if (mounted && _behind && _realtimeActive) _loadUnlessWriting();
    });
  }

  /// A load that failed or got no answer in time: whatever is on screen
  /// stays; only an empty screen falls back to the offline cache or shows
  /// the error.
  Future<void> _loadFailed(Object error, StackTrace stackTrace) async {
    debugPrint(
      '⚠️ [ITEMS_PROVIDER] Reload failed, keeping current items: '
      '${error.runtimeType}',
    );
    if (state is AsyncData) return;
    final cached = await OfflineCacheService.instance.getCachedListItems(
      listId,
    );
    if (!mounted) return;
    state = cached != null && cached.isNotEmpty
        ? AsyncValue.data(_withPending(cached))
        : AsyncValue.error(error, stackTrace);
  }

  /// Publishes [items] with the waiting writes on top; the offline cache and
  /// the home screen widget follow shortly after ([_localSaveDelay]).
  void _commit(List<ShoppingItemModel> items) {
    state = AsyncValue.data(_withPending(items));
    if (!(_localSave?.isActive ?? false)) {
      _localSave = Timer(_localSaveDelay, _saveLocal);
    }
  }

  void _saveLocal() {
    final shown = state.valueOrNull;
    if (shown == null) return;
    OfflineCacheService.instance.cacheListItems(listId, shown);
    unawaited(_updateWidget(shown));
  }

  /// [items] as this device last changed them: waiting adds appended,
  /// waiting updates applied, waiting (and held) deletes hidden. Applying it
  /// twice changes nothing.
  List<ShoppingItemModel> _withPending(List<ShoppingItemModel> items) {
    final pending = _queue.pendingFor(listId);
    if (pending.isEmpty) return items;
    var result = items;
    final raised = <String>{};
    for (final write in pending) {
      switch (write.kind) {
        case ItemWriteKind.add:
          final row = write.rowModel;
          if (row != null && !result.any((i) => i.id == write.itemId)) {
            result = [...result, row];
          }
        case ItemWriteKind.update:
          result = [
            for (final i in result)
              i.id == write.itemId ? _patched(i, write.columns) : i,
          ];
        case ItemWriteKind.delete:
          result = [
            for (final i in result)
              if (i.id != write.itemId) i,
          ];
        case ItemWriteKind.increase:
          if (result.any((i) => i.id == write.itemId)) {
            raised.add(write.itemId);
          } else {
            // The row to raise is gone: it will be a row of its own.
            final own = write.rowModel;
            if (own != null && !result.any((i) => i.id == own.id)) {
              result = [...result, own];
            }
          }
      }
    }
    if (raised.isNotEmpty) {
      result = [
        for (final i in result)
          if (raised.contains(i.id))
            i.copyWith(quantity: _raisedQuantity(i, pending))
          else
            i,
      ];
    }
    return [
      for (final i in result)
        if (i.listId == listId) i,
    ];
  }

  /// [row]'s amount with its waiting increases, replayed from the server's
  /// amount (never from a shown one, which may hold them already). Before
  /// the first answer of the server the row is shown as it is.
  double _raisedQuantity(ShoppingItemModel row, List<ItemWrite> pending) {
    double? quantity = _serverRows[row.id]?.quantity;
    for (final w in pending) {
      if (w.itemId != row.id) continue;
      switch (w.kind) {
        case ItemWriteKind.add:
          quantity = w.rowModel?.quantity ?? quantity;
        case ItemWriteKind.update:
          final value = w.columns['quantity'];
          if (value is num) quantity = value.toDouble();
        case ItemWriteKind.increase:
          if (quantity == null) return row.quantity;
          quantity += (w.columns['delta'] as num?)?.toDouble() ?? 0;
        case ItemWriteKind.delete:
          break;
      }
    }
    return quantity ?? row.quantity;
  }

  /// Update the home screen widget with current list items
  Future<void> _updateWidget(List<ShoppingItemModel> items) async {
    try {
      _listName ??= await _repository.getListName(listId);
      await WidgetService.updateShoppingListWidget(
        listId: listId,
        listName:
            _listName ??
            AppTranslations.get(
              'list_fallback_title',
              AppLocalizations.currentLanguageCode,
            ),
        items: [
          for (final item in items)
            WidgetItem(
              id: item.id,
              name: item.name,
              quantity: item.quantity.toInt(),
              isChecked: item.isChecked,
            ),
        ],
      );
    } catch (e) {
      debugPrint('⚠️ [Widget] Failed to update widget: ${e.runtimeType}');
    }
  }

  // ---------------------------------------------------------------------------
  // Queue
  // ---------------------------------------------------------------------------

  void _onQueueEvent(ItemWriteEvent event) {
    if (!mounted || event.write.listId != listId) return;
    final write = event.write;
    switch (event) {
      case ItemWriteSent(:final saved):
        // A load that started before this send may predate it.
        _generation++;
        // The server answers again: catch up after a failed load.
        if (_behind) _onRemoteChange();
        final current = state.valueOrNull;
        if (current == null || _lastSyncedAt == null) {
          // Never synced (only the offline seed): read the real rows.
          unawaited(loadItems());
          return;
        }
        if (saved != null) {
          _serverRows[saved.id] = saved;
        } else if (write.kind == ItemWriteKind.delete) {
          _serverRows.remove(write.itemId);
        }
        var items = current;
        if (saved != null) {
          final added =
              write.kind == ItemWriteKind.add ||
              (write.kind == ItemWriteKind.increase &&
                  saved.id != write.itemId);
          items = added
              ? _upsert([
                  for (final i in items)
                    if (i.id != write.itemId && i.id != write.rowModel?.id) i,
                ], saved)
              : _replace(items, saved);
        }
        _commit(items);
      case ItemWriteRejected(:final reported):
        // A refused delete leaves the row; "Widerrufen" has nothing to do.
        _heldDeletes.remove(write.id);
        final current = state.valueOrNull;
        if (current != null && write.kind == ItemWriteKind.add) {
          _commit([
            for (final i in current)
              if (i.id != write.itemId) i,
          ]);
        } else if (current != null && write.kind == ItemWriteKind.increase) {
          _commit([
            for (final i in current)
              if (i.id != write.rowModel?.id) i,
          ]);
        } else if (current != null) {
          _commit(current);
        }
        // The server's state wins again.
        unawaited(loadItems());
        if (!reported && !_rejections.isClosed) _rejections.add(event);
      case ItemWriteCancelled():
        // "Widerrufen" on another view of this list (a notifier that was
        // replaced meanwhile): show the row again here too. The notifier
        // that holds it puts it back at its old place itself.
        final row = write.rowModel;
        final current = state.valueOrNull;
        if (write.kind != ItemWriteKind.delete ||
            row == null ||
            current == null ||
            _heldDeletes.containsKey(write.id) ||
            current.any((i) => i.id == row.id)) {
          return;
        }
        _generation++;
        _commit([...current, row]);
    }
  }

  /// Puts a write into the queue without waiting for it (a held delete).
  Future<void> _enqueue(ItemWrite write) async {
    await _queue.enqueue(write);
    // Gone (left the list): the queue still sends it.
    if (!mounted) return;
    final current = state.valueOrNull;
    if (current != null) _commit(current);
  }

  // ---------------------------------------------------------------------------
  // Mutations
  // ---------------------------------------------------------------------------

  /// A direct optimistic mutation (prices, reordering): applies [optimistic]
  /// right away, awaits [write], then applies [reconcile] with the server
  /// result. On failure the pre-mutation items come back, a reload
  /// reconciles with the server and the error is rethrown.
  Future<T> _mutate<T>({
    required List<ShoppingItemModel> Function(List<ShoppingItemModel> items)
    optimistic,
    required Future<T> Function() write,
    List<ShoppingItemModel> Function(List<ShoppingItemModel> items, T result)?
    reconcile,
  }) async {
    final before = state.valueOrNull;
    _generation++; // A load started before this change must not undo it.
    if (before != null) state = AsyncValue.data(optimistic(before));

    _pendingWrites++;
    try {
      final result = await write();
      // A load that read the server before this write landed is outdated
      // (its echo is filtered, so nothing else would correct it).
      _generation++;
      if (mounted) {
        final current = state.valueOrNull;
        if (current == null || _lastSyncedAt == null) {
          // Never synced with the server yet: fetch the real rows instead
          // of patching possibly stale ones.
          await loadItems();
        } else {
          _commit(reconcile == null ? current : reconcile(current, result));
        }
      }
      unawaited(UnreadService().markAsRead(listId));
      return result;
    } catch (error) {
      debugPrint(
        '❌ [ITEMS_PROVIDER] Write failed (${error.runtimeType}), rolling back',
      );
      if (mounted) {
        if (before != null) state = AsyncValue.data(before);
        unawaited(loadItems());
      }
      rethrow;
    } finally {
      _pendingWrites--;
      if (_pendingWrites == 0 && _reloadWanted && mounted) {
        _reloadWanted = false;
        _onRemoteChange();
      }
    }
  }

  /// A queued mutation of row [itemId]: shows [optimistic] at once, stores
  /// [write] in the queue (before anything is sent) and waits for its first
  /// try. Without a connection, or when the try fails on the network, the
  /// change simply stays and goes out later. Only a refusal by the server
  /// puts this row back as it was (other rows keep their newer state) and
  /// rethrows.
  Future<void> _queued({
    required String itemId,
    required ItemWrite write,
    required List<ShoppingItemModel> Function(List<ShoppingItemModel> items)
    optimistic,
  }) async {
    final before = state.valueOrNull;
    _generation++; // A load started before this change must not undo it.
    // Into the queue first (merged at once once it is loaded), so the
    // overlay already holds it; then shown, with cache and widget following.
    final waiting = _queue.enqueueAndWait(write);
    if (before != null) _commit(optimistic(before));
    try {
      await waiting;
    } catch (error) {
      debugPrint(
        '❌ [ITEMS_PROVIDER] ${write.kind.name} refused '
        '(${error.runtimeType}), rolling back',
      );
      _rollBackRow(before, itemId);
      rethrow;
    }
    unawaited(UnreadService().markAsRead(listId));
  }

  /// Puts row [itemId] back as it was in [before] (gone again for an add),
  /// leaving every other row's newer state alone. The refusal's event
  /// reloads the list already.
  void _rollBackRow(List<ShoppingItemModel>? before, String itemId) {
    if (!mounted) return;
    final current = state.valueOrNull;
    if (before != null && current != null) {
      final index = before.indexWhere((i) => i.id == itemId);
      final rows = [
        for (final i in current)
          if (i.id != itemId) i,
      ];
      if (index >= 0) rows.insert(index.clamp(0, rows.length), before[index]);
      state = AsyncValue.data(rows);
    } else if (before != null) {
      state = AsyncValue.data(before);
    }
  }

  /// [item] with the column [updates] applied (same keys as the DB row).
  static ShoppingItemModel _patched(
    ShoppingItemModel item,
    Map<String, dynamic> updates,
  ) {
    try {
      return ShoppingItemModel.fromJson({...item.toJson(), ...updates});
    } catch (_) {
      return item; // Unusual value types: wait for the server row instead.
    }
  }

  /// Replace the row with [updated]'s id, or drop it when it moved to
  /// another list.
  List<ShoppingItemModel> _replace(
    List<ShoppingItemModel> items,
    ShoppingItemModel updated,
  ) => [
    for (final i in items)
      if (i.id != updated.id) i else if (updated.listId == listId) updated,
  ];

  /// [_replace] when [saved] is already listed, otherwise append it.
  List<ShoppingItemModel> _upsert(
    List<ShoppingItemModel> items,
    ShoppingItemModel saved,
  ) => items.any((i) => i.id == saved.id)
      ? _replace(items, saved)
      : [...items, saved];

  ShoppingItemModel? _row(String itemId) {
    for (final i in state.valueOrNull ?? const <ShoppingItemModel>[]) {
      if (i.id == itemId) return i;
    }
    return null;
  }

  static final _containsDigit = RegExp(r'\d');

  static String _key(String? text) => (text ?? '').trim().toLowerCase();

  /// The open row an add of [name] in [unit] joins, like the server did
  /// before ("Milch" twice is "2 Milch", same unit only), decided here on
  /// the rows the person sees, so the write is a plain update of that row.
  /// Before the list's first load those are only the rows of waiting adds
  /// ([_waitingAddRows]). None when the server would still parse the text
  /// ("2 Liter Milch").
  ShoppingItemModel? _mergeTarget(
    String name,
    double quantity,
    String? unit, {
    required bool autoParse,
  }) {
    final parses =
        autoParse &&
        quantity == 1.0 &&
        unit == null &&
        _containsDigit.hasMatch(name);
    if (parses) return null;
    for (final i in state.valueOrNull ?? _waitingAddRows()) {
      if (!i.isChecked &&
          i.listId == listId &&
          _key(i.name) == _key(name) &&
          _key(i.unit) == _key(unit)) {
        return i;
      }
    }
    return null;
  }

  /// Before the first load: the rows this device's waiting adds put on the
  /// list, with their own waiting changes (raised, checked off, deleted), as
  /// the list will show them. "Milch" tapped twice before the server
  /// answered is then "2 Milch", not two rows. Rows the person never saw
  /// (the server's) stay out.
  List<ShoppingItemModel> _waitingAddRows() {
    final adds = {
      for (final w in _queue.pendingFor(listId))
        if (w.kind == ItemWriteKind.add) w.itemId,
    };
    if (adds.isEmpty) return const [];
    return [
      for (final i in _withPending(const []))
        if (adds.contains(i.id)) i,
    ];
  }

  /// Puts [name] on the list, or raises the open row of the same name and
  /// unit by [quantity].
  ///
  /// [onShown] gets the row as the list shows it at once, before anything is
  /// sent: the new row, or the joined one with its raised amount. It runs
  /// synchronously, inside this call, so a screen can light the row up and
  /// announce it without waiting for the connection.
  ///
  /// Completes once the first try is answered with the row the add became:
  /// the server's row once sent, the row the list shows while it waits
  /// offline. A joined row keeps its id; a new row's id was not on the list
  /// before the call. Its id differs from the one [onShown] got only when
  /// the server picked its own id or the joined row was gone and the add
  /// became a row of its own. This notifier never completes with null (the
  /// type is nullable for stand-ins that add without a row). Rethrows when
  /// the server refuses the add; the shown row is then gone again.
  Future<ShoppingItemModel?> addItem({
    required String name,
    double quantity = 1.0,
    String? unit,
    String? category,
    String? notes,
    bool isDietWarning = false,
    String? barcode,
    double? price,
    String? priceCurrency,
    String? priceRetailer,
    String? priceUnit,
    double? priceOldValue,
    bool autoParse = true,
    void Function(ShoppingItemModel shown)? onShown,
  }) => _add(
    name: name,
    quantity: quantity,
    unit: unit,
    category: category,
    notes: notes,
    isDietWarning: isDietWarning,
    barcode: barcode,
    price: price,
    priceCurrency: priceCurrency,
    priceRetailer: priceRetailer,
    priceUnit: priceUnit,
    priceOldValue: priceOldValue,
    autoParse: autoParse,
    push: ItemWritePush.added,
    onShown: onShown,
  );

  Future<ShoppingItemModel> _add({
    required String name,
    required double quantity,
    String? unit,
    String? category,
    String? notes,
    required bool isDietWarning,
    String? barcode,
    double? price,
    String? priceCurrency,
    String? priceRetailer,
    String? priceUnit,
    double? priceOldValue,
    required bool autoParse,
    required ItemWritePush push,
    bool merge = true,
    void Function(ShoppingItemModel shown)? onShown,
  }) async {
    final now = DateTime.now();
    final priceColumns = <String, dynamic>{
      if (price != null) ...{
        'price': price,
        'price_currency': priceCurrency ?? 'EUR',
        'price_retailer': priceRetailer,
        'price_unit': priceUnit,
        'price_updated_at': now.toIso8601String(),
        'price_old_value': priceOldValue,
      },
    };
    final target = merge
        ? _mergeTarget(name, quantity, unit, autoParse: autoParse)
        : null;
    final request = {
      'name': name,
      'quantity': quantity,
      'unit': unit,
      'category': category,
      'notes': notes,
      'is_diet_warning': isDietWarning,
      'barcode': barcode,
      'price': price,
      'price_currency': priceCurrency,
      'price_retailer': priceRetailer,
      'price_unit': priceUnit,
      'price_old_value': priceOldValue,
      'auto_parse': autoParse,
    };
    final placeholder = ShoppingItemModel(
      id: const Uuid().v4(),
      listId: listId,
      name: name,
      quantity: quantity,
      unit: unit,
      category: category,
      categoryId: category,
      notes: notes,
      isDietWarning: isDietWarning,
      barcode: barcode,
      price: price,
      priceCurrency: price == null ? null : (priceCurrency ?? 'EUR'),
      priceRetailer: priceRetailer,
      priceUnit: priceUnit,
      priceOldValue: priceOldValue,
      addedBy: _userId,
      createdAt: now,
      updatedAt: now,
    );
    if (target != null) {
      // "Milch" while an open "Milch" is on the list: that row's amount
      // goes up by [quantity], counted on the server's amount when sent;
      // [placeholder] is the row it becomes should that row be gone.
      return _queuedAdd(
        write: ItemWrite.increase(
          listId: listId,
          itemId: target.id,
          delta: quantity,
          fallback: placeholder,
          request: request,
          priceColumns: priceColumns,
          userId: _userId,
        ),
        optimistic: (items) => [
          for (final i in items)
            i.id == target.id
                ? _patched(i, {
                    'quantity': i.quantity + quantity,
                    ...priceColumns,
                  })
                : i,
        ],
        shown: _patched(target, {
          'quantity': target.quantity + quantity,
          ...priceColumns,
        }),
        onShown: onShown,
      );
    }

    // The row's id is made here and sent with the insert: a repeated try
    // finds the row instead of adding it twice, and every later write of
    // the queue reaches exactly this row.
    return _queuedAdd(
      write: ItemWrite.add(
        placeholder: placeholder,
        userId: _userId,
        push: push,
        request: request,
      ),
      optimistic: (items) => [...items, placeholder],
      shown: placeholder,
      onShown: onShown,
    );
  }

  /// [_queued] for an add or increase, returning the row it became: the
  /// server's row once sent (its id may be the server's own), else the row
  /// the list shows (raised, or its own row when the raised one is gone),
  /// else [shown], the optimistic row (list not loaded, or left meanwhile).
  /// [onShown] hears the row as shown right away, before the first try.
  Future<ShoppingItemModel> _queuedAdd({
    required ItemWrite write,
    required List<ShoppingItemModel> Function(List<ShoppingItemModel> items)
    optimistic,
    required ShoppingItemModel shown,
    void Function(ShoppingItemModel shown)? onShown,
  }) async {
    ShoppingItemModel? saved;
    // Sync broadcast: the answer arrives before the first try's waiter.
    final sent = _queue.events.listen((event) {
      if (event is ItemWriteSent && event.write.id == write.id) {
        saved = event.saved;
      }
    });
    try {
      // [_queued] shows the row before its first wait: it is on the list
      // once this call returns, so [onShown] hears it at once.
      final waiting = _queued(
        itemId: write.itemId,
        write: write,
        optimistic: optimistic,
      );
      if (onShown != null) {
        _tellShown(onShown, (mounted ? _row(write.itemId) : null) ?? shown);
      }
      await waiting;
    } finally {
      unawaited(sent.cancel());
    }
    final server = saved;
    if (server != null) return (mounted ? _row(server.id) : null) ?? server;
    if (mounted) {
      for (final id in [write.itemId, ?write.rowModel?.id]) {
        final row = _row(id);
        if (row != null) return row;
      }
    }
    return shown;
  }

  /// Hands [row] to a caller's [onShown]; its failure never turns the add,
  /// which is on its way already, into an error.
  static void _tellShown(
    void Function(ShoppingItemModel shown) onShown,
    ShoppingItemModel row,
  ) {
    try {
      onShown(row);
    } catch (e) {
      debugPrint('⚠️ [ITEMS_PROVIDER] onShown failed (${e.runtimeType})');
    }
  }

  /// Puts reviewed items (photo import) on the list one after the other,
  /// each like [addItem] without parsing (quantity and unit were reviewed);
  /// an item like an earlier one joins it. Rethrows when the server
  /// refuses one; the ones before it stay.
  Future<void> importItems(
    List<({String name, double quantity, String? unit})> items,
  ) async {
    for (final item in items) {
      await addItem(
        name: item.name,
        quantity: item.quantity,
        unit: item.unit,
        autoParse: false,
      );
    }
  }

  /// Applies column [updates] to one row; a changed `list_id` (moving the
  /// item to another list) removes it from this one.
  Future<void> updateItem(String itemId, Map<String, dynamic> updates) {
    return _queued(
      itemId: itemId,
      write: ItemWrite.update(
        listId: listId,
        itemId: itemId,
        columns: updates,
        userId: _userId,
      ),
      optimistic: (items) => [
        for (final i in items) i.id == itemId ? _patched(i, updates) : i,
      ].where((i) => i.listId == listId).toList(),
    );
  }

  /// Checks [itemId] off or opens it again; the others get "X checked off
  /// Y" while the change is fresh.
  Future<void> toggleItemChecked(String itemId, bool isChecked) {
    final updates = {
      'is_checked': isChecked,
      'checked_at': isChecked ? DateTime.now().toIso8601String() : null,
    };
    return _queued(
      itemId: itemId,
      write: ItemWrite.update(
        listId: listId,
        itemId: itemId,
        columns: updates,
        userId: _userId,
        push: ItemWritePush.toggled,
      ),
      optimistic: (items) => [
        for (final i in items) i.id == itemId ? _patched(i, updates) : i,
      ],
    );
  }

  /// What each price token of [setPrice] and [clearPrice] must put back:
  /// the item and its price columns before the change.
  final Map<String, ({String itemId, Map<String, dynamic> columns})>
  _priceUndo = {};

  /// Attaches [price] to an item at once (the row shows it immediately) and
  /// writes it. Returns the token for [undoPrice]. A failed write rolls the
  /// row back and rethrows.
  Future<String> setPrice(String itemId, ItemPrice price) => _changePrice(
    itemId,
    price.toColumns(),
    (id) => _repository.setItemPrice(id, price),
  );

  /// Removes the price of an item at once and writes it. Returns the token
  /// for [undoPrice].
  Future<String> clearPrice(String itemId) => _changePrice(
    itemId,
    ItemPrice.clearedColumns,
    _repository.clearItemPrice,
  );

  Future<String> _changePrice(
    String itemId,
    Map<String, dynamic> columns,
    Future<PriceChangeResult> Function(String itemId) write,
  ) async {
    final before = state.valueOrNull?.where((i) => i.id == itemId);
    final previous = before == null || before.isEmpty
        ? null
        : ItemPrice.columnsOf(before.first);
    final result = await _mutate<PriceChangeResult>(
      optimistic: (items) => [
        for (final i in items) i.id == itemId ? _patched(i, columns) : i,
      ],
      write: () => write(itemId),
      reconcile: (items, r) => _replace(items, r.item),
    );
    if (previous != null) {
      _priceUndo[result.token] = (itemId: itemId, columns: previous);
      while (_priceUndo.length > 10) {
        _priceUndo.remove(_priceUndo.keys.first);
      }
    }
    return result.token;
  }

  /// Takes back a [setPrice] or [clearPrice]: the old price shows at once.
  /// The repository restores it only if the item still has the price that
  /// change set; otherwise the list is reloaded and shows what is there.
  Future<void> undoPrice(String token) async {
    final undo = _priceUndo.remove(token);
    await _mutate<bool>(
      optimistic: (items) => undo == null
          ? items
          : [
              for (final i in items)
                i.id == undo.itemId ? _patched(i, undo.columns) : i,
            ],
      write: () => _repository.undoPriceChange(token),
      reconcile: (items, restored) {
        if (!restored) unawaited(loadItems());
        return items;
      },
    );
  }

  /// Deletes [itemId] now (no undo). Without a connection the row stays
  /// gone and the delete waits in the queue.
  Future<void> deleteItem(String itemId) {
    final row = _row(itemId);
    return _queued(
      itemId: itemId,
      write: ItemWrite.delete(
        listId: listId,
        itemId: itemId,
        row: row,
        userId: _userId,
      ),
      optimistic: (items) => items.where((i) => i.id != itemId).toList(),
    );
  }

  /// Deletes [itemId] with "Widerrufen" (Konzept 11 §4): the row is gone at
  /// once, everywhere this list is shown, but the delete reaches the server
  /// only after [hold] or [releaseDelete] (the undo toast went away), and
  /// always after the row's earlier writes (an add still on its way comes
  /// first; one that never left the device is dropped with it). The delete
  /// addresses exactly the row the person saw (its id). [undoDelete] with
  /// the returned token brings back the very same row (same id, every
  /// field). The held delete is stored with the queue, so it still happens
  /// after a restart. Returns null when the row is not on the list.
  String? deleteItemLater(String itemId, {Duration hold = defaultDeleteHold}) {
    final items = state.valueOrNull ?? const <ShoppingItemModel>[];
    final index = items.indexWhere((i) => i.id == itemId);
    if (index < 0) return null;
    final row = items[index];
    final write = ItemWrite.delete(
      listId: listId,
      itemId: itemId,
      row: row,
      notBefore: DateTime.now().add(hold),
      userId: _userId,
    );
    _heldDeletes[write.id] = (row: row, index: index);
    while (_heldDeletes.length > 20) {
      _heldDeletes.remove(_heldDeletes.keys.first);
    }
    _generation++; // A load started before this change must not undo it.
    state = AsyncValue.data([
      for (final i in items)
        if (i.id != itemId) i,
    ]);
    unawaited(_enqueue(write));
    return write.id;
  }

  /// Sends a [deleteItemLater] delete now (its toast is gone, nothing can
  /// undo it any more).
  Future<void> releaseDelete(String token) async {
    _heldDeletes.remove(token);
    await _queue.release(token);
  }

  /// Sends the held deletes of this list now ([deleteItemLater]), all of
  /// them or only those of rows named like one of [names], and waits for
  /// them, at most [timeout]. Call it before an add the server may merge
  /// into an open row of the same name ([ItemRepository.addItems]: "Milch,
  /// Brot", "Vielleicht auch"): the row that is about to be deleted still
  /// stands there and would take the new item with it. [addItem] needs it
  /// not, it never merges into a hidden row.
  Future<void> releaseHeldDeletes({
    Iterable<String>? names,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final wanted = names?.map(_key).toSet();
    final tokens = [
      for (final w in _queue.pendingFor(listId))
        if (w.kind == ItemWriteKind.delete &&
            w.notBefore != null &&
            (wanted == null || wanted.contains(_key(w.rowModel?.name))))
          w.id,
    ];
    if (tokens.isEmpty) return;
    await Future.wait([
      for (final token in tokens) releaseDelete(token),
    ]).timeout(timeout, onTimeout: () => const []);
  }

  /// Takes back a [deleteItemLater]: the same row (same id and fields) is
  /// back at its place at once. When the delete already reached the server,
  /// the row is written back with its id ([ItemRepository.restoreItem]),
  /// and only if the server refuses that, added again as a new item
  /// (without an "added" push). Returns false when there was nothing to
  /// restore.
  Future<bool> undoDelete(String token) async {
    final held = _heldDeletes[token];
    final stored = _queue.writes.where((w) => w.id == token).firstOrNull;
    final row = held?.row ?? stored?.rowModel;
    final cancelled = await _queue.cancel(token);
    _heldDeletes.remove(token);
    if (row == null) return false;
    if (cancelled) {
      if (!mounted) return true;
      _generation++;
      final current = state.valueOrNull;
      if (current != null && !current.any((i) => i.id == row.id)) {
        final at = (held?.index ?? current.length).clamp(0, current.length);
        _commit([...current]..insert(at, row));
      }
      return true;
    }
    debugPrint('🔵 [ITEMS_PROVIDER] Delete already sent, writing the row back');
    try {
      await _mutate<ShoppingItemModel>(
        optimistic: (items) =>
            items.any((i) => i.id == row.id) ? items : [...items, row],
        write: () => _repository.restoreItem(row),
        reconcile: _upsert,
      );
    } catch (e) {
      if (isRetryableItemWriteError(e)) rethrow;
      if (isDuplicateItemError(e)) {
        // The row is still there (the delete never happened): show it.
        unawaited(loadItems());
        return true;
      }
      debugPrint(
        '⚠️ [ITEMS_PROVIDER] Row not restored with its id, adding it again',
      );
      await _add(
        name: row.name,
        quantity: row.quantity,
        unit: row.unit,
        category: row.categoryId ?? row.category,
        notes: row.notes,
        isDietWarning: row.isDietWarning,
        barcode: row.barcode,
        price: row.price,
        priceCurrency: row.priceCurrency,
        priceRetailer: row.priceRetailer,
        priceUnit: row.priceUnit,
        priceOldValue: row.priceOldValue,
        autoParse: false,
        push: ItemWritePush.none,
        merge: false,
      );
    }
    return true;
  }

  /// Core helper used by all reorder operations.
  ///
  /// Stamps every item in [reorderedItems] with its index as `orderIndex`,
  /// shows that order immediately, then persists the indexes that changed.
  ///
  /// Every row gets an index (not just the moved one): never-ordered items
  /// carry a null `order_index` and sort after all ordered ones, so leaving
  /// them unwritten would snap them to the end on the next reload.
  Future<void> _applyReorder(List<ShoppingItemModel> reorderedItems) async {
    final previousIndex = {
      for (final i in state.valueOrNull ?? const <ShoppingItemModel>[])
        i.id: i.orderIndex,
    };
    final stamped = [
      for (int i = 0; i < reorderedItems.length; i++)
        reorderedItems[i].copyWith(orderIndex: i),
    ];
    final changed = {
      for (final item in stamped)
        if (previousIndex[item.id] != item.orderIndex)
          item.id: item.orderIndex!,
    };

    try {
      await _mutate<void>(
        optimistic: (_) => stamped,
        write: () => _repository.updateOrderIndexes(listId, changed),
      );
    } catch (e) {
      // Already rolled back and reloading; a failed reorder is not worth
      // surfacing to the drag gesture.
      debugPrint('⚠️ [ITEMS_PROVIDER] Reorder failed: ${e.runtimeType}');
    }
  }

  /// Move [fromItemId] just before [toItemId] in the global list.
  Future<void> reorderItemToPosition(String fromItemId, String toItemId) async {
    final items = List<ShoppingItemModel>.of(state.valueOrNull ?? const []);
    final fromIndex = items.indexWhere((i) => i.id == fromItemId);
    var toIndex = items.indexWhere((i) => i.id == toItemId);
    if (fromIndex == -1 || toIndex == -1 || fromIndex == toIndex) return;

    final item = items.removeAt(fromIndex);
    if (fromIndex < toIndex) toIndex -= 1;
    items.insert(toIndex, item);

    await _applyReorder(items);
  }

  /// Move [fromItemId] right AFTER [afterItemId] in the global list.
  Future<void> reorderItemAfter(String fromItemId, String afterItemId) async {
    final items = List<ShoppingItemModel>.of(state.valueOrNull ?? const []);
    final fromIndex = items.indexWhere((i) => i.id == fromItemId);
    var afterIndex = items.indexWhere((i) => i.id == afterItemId);
    if (fromIndex == -1 || afterIndex == -1 || fromIndex == afterIndex) return;

    final item = items.removeAt(fromIndex);
    if (fromIndex < afterIndex) afterIndex -= 1;
    items.insert((afterIndex + 1).clamp(0, items.length), item);

    await _applyReorder(items);
  }
}

/// Items state notifier provider factory.
///
/// Not autoDispose: Avo, Siri and the scanner borrow notifiers through
/// `ref.read(...notifier)` and await long writes on them. Instead, the
/// realtime channel is tied to listeners — open while something watches the
/// items (the list screen, a dependent provider), closed when the last
/// watcher leaves — so visiting many lists no longer keeps one live channel
/// per list for the whole session.
final itemsNotifierProvider =
    StateNotifierProvider.family<
      ItemsNotifier,
      AsyncValue<List<ShoppingItemModel>>,
      String
    >((ref, listId) {
      final notifier = ItemsNotifier(
        ref.watch(itemRepositoryProvider),
        listId,
        queue: ref.watch(itemWriteQueueProvider),
      );
      ref.onAddListener(notifier.startRealtime);
      ref.onCancel(notifier.stopRealtime);
      return notifier;
    });
