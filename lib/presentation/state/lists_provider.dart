import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shoply/core/services/shared_preferences_provider.dart';
import 'package:shoply/data/models/shopping_list_model.dart';
import 'package:shoply/data/repositories/list_repository.dart';
import 'package:shoply/data/services/connectivity_service.dart';
import 'package:shoply/data/services/offline_cache_service.dart';
import 'package:shoply/data/services/purchase_tracking_service.dart';
import 'package:shoply/data/services/widget_service.dart';
import 'package:shoply/presentation/state/auth_provider.dart';

/// List repository provider
final listRepositoryProvider = Provider<ListRepository>((ref) {
  return ListRepository.instance;
});

/// All user lists as a one-shot future, for callers that just need the
/// current lists (Siri, pickers). Derived from [listsNotifierProvider], so
/// it shares its data and realtime updates instead of running its own query.
final userListsProvider = FutureProvider<List<ShoppingListModel>>((ref) async {
  final lists = ref.watch(listsNotifierProvider);
  if (lists.hasValue) return lists.requireValue;
  return ref.read(listRepositoryProvider).getUserLists();
});

/// State notifier for managing lists
class ListsNotifier extends StateNotifier<AsyncValue<List<ShoppingListModel>>> {
  final ListRepository _repository;
  final String? _userId;
  final DateTime Function() _clock;
  final Future<void> Function(List<Map<String, String>> lists)
  _updateWidgetLists;
  final Future<void> Function()? _refreshRecentItems;

  /// Created on first use: its constructor needs a live Supabase client.
  late final PurchaseTrackingService _trackingService =
      PurchaseTrackingService();
  Timer? _realtimeDebounce;
  StreamSubscription<bool>? _connectivity;

  /// The (id, name) pairs last sent to the widget's list picker.
  List<(String, String)>? _widgetLists;

  /// The lists the previous notifier instance loaded, so one re-created by
  /// `ref.invalidate` (or an auth rebuild for the same account) paints the
  /// known lists at once instead of flashing a spinner.
  static List<ShoppingListModel>? _lastKnown;
  static String? _lastKnownUserId;

  /// One reload for a burst of realtime events (a toggle emits an item and
  /// a list event, completing a trip one event per deleted row).
  static const _realtimeDebounceDelay = Duration(milliseconds: 400);

  /// A load that hangs (captive portal, dead socket) falls back to the
  /// cache after this instead of spinning forever; its answer still counts
  /// when it comes later and no newer load started meanwhile.
  static const _loadTimeout = Duration(seconds: 10);

  /// Loads started (and reorders made) so far: the answer of a load that
  /// is no longer the newest is dropped, so an older snapshot never
  /// replaces a newer one or a reorder made meanwhile.
  int _loadsStarted = 0;

  /// The widget's frequently-bought suggestions change with trips, not with
  /// every list reload: one network query per this interval is enough.
  static const _recentItemsInterval = Duration(minutes: 10);

  /// When the widget's suggestions were last refreshed, and for whom; kept
  /// across notifier instances (`ref.invalidate` creates new ones often).
  static DateTime? _recentItemsAt;
  static String? _recentItemsUserId;

  /// [connectivityChanges] (online yes/no) defaults to
  /// [ConnectivityService.instance]; [clock] and the two widget hooks are
  /// for tests.
  ListsNotifier(
    this._repository,
    this._userId, {
    Stream<bool>? connectivityChanges,
    DateTime Function()? clock,
    Future<void> Function(List<Map<String, String>> lists)? updateWidgetLists,
    Future<void> Function()? refreshRecentItems,
  }) : _clock = clock ?? DateTime.now,
       _updateWidgetLists =
           updateWidgetLists ?? WidgetService.updateAvailableLists,
       _refreshRecentItems = refreshRecentItems,
       super(_seed(_userId)) {
    if (_userId == null) return; // Signed out: nothing to load or watch.
    // Cold start: paint this account's lists from the device right away;
    // the network answer replaces them (Konzept 00: local state first).
    if (state is! AsyncData<List<ShoppingListModel>>) {
      unawaited(_seedFromDisk());
    }
    loadLists();
    _repository.subscribeToItemChanges(_onRemoteChange);
    // Back online: whatever changed meanwhile shows without a pull.
    _connectivity =
        (connectivityChanges ?? ConnectivityService.instance.onStatusChanged)
            .listen((online) {
              if (online && mounted) loadLists();
            });
  }

  Future<void> _seedFromDisk() async {
    final cached = await OfflineCacheService.instance.getCachedLists(
      userId: _userId,
    );
    if (!mounted || cached == null || cached.isEmpty) return;
    if (state is AsyncData<List<ShoppingListModel>>) return; // network won
    state = AsyncValue.data(cached);
    unawaited(
      OfflineCacheService.instance.warmListItems([
        for (final l in cached) l.id,
      ]),
    );
  }

  static AsyncValue<List<ShoppingListModel>> _seed(String? userId) {
    if (userId == null) return const AsyncValue.data([]);
    final known = _lastKnownUserId == userId ? _lastKnown : null;
    if (known != null) return AsyncValue.data(known);
    // Cold start: this account's lists from the device, in the first frame.
    final cached = OfflineCacheService.instance.getCachedListsSync(
      userId: userId,
    );
    if (cached == null || cached.isEmpty) return const AsyncValue.loading();
    unawaited(
      OfflineCacheService.instance.warmListItems([
        for (final l in cached) l.id,
      ]),
    );
    return AsyncValue.data(cached);
  }

  void _onRemoteChange() {
    _realtimeDebounce?.cancel();
    _realtimeDebounce = Timer(_realtimeDebounceDelay, () {
      if (mounted) loadLists();
    });
  }

  Future<void> loadLists() async {
    if (_userId == null) return;
    // Only show loading spinner on first load (when no data exists yet)
    if (state is! AsyncData<List<ShoppingListModel>>) {
      state = const AsyncValue.loading();
    }
    final load = ++_loadsStarted;
    final request = _repository.getUserLists();
    final List<ShoppingListModel> lists;
    try {
      lists = await request.timeout(_loadTimeout);
    } on TimeoutException catch (error, stackTrace) {
      // No answer yet: fall back now, but keep waiting for it (G10 Abnahme 2).
      await _loadFailed(error, stackTrace);
      try {
        final late = await request;
        if (load != _loadsStarted) return; // A newer load answers instead.
        _show(late);
      } catch (_) {
        // Failed after all: the fallback already shows.
      }
      return;
    } catch (error, stackTrace) {
      await _loadFailed(error, stackTrace);
      return;
    }
    // Overtaken by a newer load, or the lists were reordered meanwhile (the
    // reorder's own realtime events load again after its writes).
    if (load != _loadsStarted) return;
    _show(lists);
  }

  /// Shows the loaded [lists] (nothing when they are the same again) and
  /// passes them on to the offline cache and the widget.
  void _show(List<ShoppingListModel> lists) {
    if (!mounted) return;
    _maybeRefreshRecentItems();
    final shown = state;
    if (shown is AsyncData<List<ShoppingListModel>> &&
        listEquals(shown.value, lists)) {
      // Nothing changed (most realtime reloads): no rebuild of every
      // watcher, no cache write, no widget update.
      _lastKnown = shown.value;
      _lastKnownUserId = _userId;
      return;
    }
    state = AsyncValue.data(lists);
    _lastKnown = lists;
    _lastKnownUserId = _userId;
    // Cache for offline use
    OfflineCacheService.instance.cacheLists(lists, userId: _userId);
    // Pull each list's cached items into memory while the user is still
    // looking at the overview, so tapping a list can paint its contents in
    // the first frame instead of waiting on SharedPreferences or Supabase.
    unawaited(
      OfflineCacheService.instance.warmListItems([for (final l in lists) l.id]),
    );
    // The widget's list picker only needs ids and names.
    final pairs = [for (final l in lists) (l.id, l.name)];
    if (!listEquals(pairs, _widgetLists)) {
      _widgetLists = pairs;
      unawaited(
        _updateWidgetLists([
          for (final l in lists) {'id': l.id, 'name': l.name},
        ]),
      );
    }
  }

  /// A load that failed or got no answer in time: lists on screen stay;
  /// an empty screen falls back to the offline cache or shows the error.
  Future<void> _loadFailed(Object error, StackTrace stackTrace) async {
    if (!mounted || state is AsyncData<List<ShoppingListModel>>) return;
    final cached = await OfflineCacheService.instance.getCachedLists(
      userId: _userId,
    );
    if (!mounted) return;
    state = cached != null && cached.isNotEmpty
        ? AsyncValue.data(cached)
        : AsyncValue.error(error, stackTrace);
  }

  /// Refreshes the Quick-Add widget's suggestions at most once per
  /// [_recentItemsInterval] and account.
  void _maybeRefreshRecentItems() {
    final now = _clock();
    final last = _recentItemsUserId == _userId ? _recentItemsAt : null;
    if (last != null && now.difference(last) < _recentItemsInterval) return;
    _recentItemsAt = now;
    _recentItemsUserId = _userId;
    unawaited((_refreshRecentItems ?? _updateWidgetRecentItems)());
  }

  /// Pushes the user's most frequently bought items to the App Group so the
  /// Quick-Add widget can offer one-tap suggestions. Best-effort: purchase
  /// stats are a nice-to-have for the widget, never worth failing list load
  /// over.
  Future<void> _updateWidgetRecentItems() async {
    try {
      final stats = await _trackingService.getFrequentItems(limit: 8);
      final items = stats
          .map(
            (s) => WidgetRecentItem(
              name: _titleCase(s.itemName),
              category: s.preferredCategory,
              quantity: s.preferredQuantity ?? 1.0,
            ),
          )
          .toList();
      await WidgetService.updateRecentItems(items);
    } catch (e) {
      debugPrint('⚠️ [Widget] Failed to refresh recent-items suggestions: $e');
    }
  }

  String _titleCase(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return trimmed;
    return trimmed
        .split(' ')
        .map(
          (word) => word.isEmpty
              ? word
              : '${word[0].toUpperCase()}${word.substring(1)}',
        )
        .join(' ');
  }

  @override
  void dispose() {
    _realtimeDebounce?.cancel();
    unawaited(_connectivity?.cancel());
    if (_userId != null) _repository.unsubscribeFromItemChanges();
    super.dispose();
  }

  Future<ShoppingListModel> createList(String name) async {
    final newList = await _repository.createList(name);
    await loadLists();
    return newList;
  }

  Future<void> updateList(String listId, Map<String, dynamic> updates) async {
    await _repository.updateList(listId, updates);
    await loadLists();
  }

  Future<void> deleteList(String listId) async {
    await _repository.deleteList(listId);
    await loadLists();
  }

  Future<String> generateShareCode(String listId) async {
    final code = await _repository.generateShareCode(listId);
    await loadLists();
    return code;
  }

  /// Joins by code and reloads the lists, so the new one shows at once.
  /// Null (and no reload) when the code is invalid or matches no list.
  Future<ShoppingListModel?> joinListWithCode(String shareCode) async =>
      (await joinListWithCodeResult(shareCode))?.list;

  /// [joinListWithCode] plus whether the person was added
  /// ([ListRepository.joinListWithCodeResult]).
  Future<ListJoin?> joinListWithCodeResult(String shareCode) async {
    final result = await _repository.joinListWithCodeResult(shareCode);
    if (result != null) await loadLists();
    return result;
  }

  /// [joinListWithCode] for a share link.
  Future<ShoppingListModel?> joinListWithLink(String shareLink) async {
    final list = await _repository.joinListWithLink(shareLink);
    if (list != null) await loadLists();
    return list;
  }

  Future<String?> getShareLink(String listId) {
    return _repository.getShareLink(listId);
  }

  /// Save background for a list (Prompt 5 - unified method)
  Future<void> saveBackground(
    String listId,
    String backgroundType,
    String? backgroundValue,
    String? imageUrl,
  ) async {
    await _repository.saveBackground(
      listId,
      backgroundType,
      backgroundValue,
      imageUrl,
    );
    await loadLists();
  }

  Future<void> reorderLists(int oldIndex, int newIndex) async {
    final current = state.valueOrNull;
    if (current == null) return;

    final lists = List<ShoppingListModel>.of(current);
    if (oldIndex < newIndex) newIndex -= 1;
    lists.insert(newIndex, lists.removeAt(oldIndex));

    // Update state immediately for smooth UI. A late answer of a load from
    // before (past its time limit) must not put the old order back.
    _loadsStarted++;
    state = AsyncValue.data(lists);

    // Persist only the positions that changed, concurrently.
    try {
      await Future.wait([
        for (int i = 0; i < lists.length; i++)
          if (lists[i].orderIndex != i)
            _repository.updateList(lists[i].id, {'order_index': i}),
      ]);
    } catch (error) {
      // Reload if update fails
      await loadLists();
      rethrow;
    }
  }
}

/// Lists state notifier provider. Rebuilt per signed-in account, so the
/// next user never sees the previous user's lists.
final listsNotifierProvider =
    StateNotifierProvider<ListsNotifier, AsyncValue<List<ShoppingListModel>>>((
      ref,
    ) {
      // The preferences main() loaded before runApp: lets the notifier
      // paint the cached lists in the first frame.
      final prefs = ref.read(sharedPreferencesProvider).valueOrNull;
      if (prefs != null) OfflineCacheService.instance.attachPreferences(prefs);
      return ListsNotifier(
        ref.watch(listRepositoryProvider),
        ref.watch(authUserIdProvider),
      );
    });

/// A running shopping mode: which list and since when (A-C3, "Einkaufsmodus
/// aktiv"). Value equality on both fields.
@immutable
class ShoppingModeSession {
  /// Creates a session.
  const ShoppingModeSession({required this.listId, required this.startedAt});

  /// The list that is being shopped.
  final String listId;

  /// When the shopping mode was opened.
  final DateTime startedAt;

  @override
  bool operator ==(Object other) =>
      other is ShoppingModeSession &&
      other.listId == listId &&
      other.startedAt == startedAt;

  @override
  int get hashCode => Object.hash(listId, startedAt);
}

/// The open shopping mode, or null. Set by `ShoppingModeScreen` when it
/// opens and cleared when it closes; screens read it to show "Einkaufsmodus
/// aktiv" for that list.
final shoppingModeSessionProvider = StateProvider<ShoppingModeSession?>(
  (ref) => null,
);
