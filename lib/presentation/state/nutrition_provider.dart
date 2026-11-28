import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shoply/core/services/shared_preferences_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'package:shoply/core/modules/app_modules.dart';
import 'package:shoply/data/models/calorie_day.dart';
import 'package:shoply/data/models/food_log_entry.dart';
import 'package:shoply/data/models/nutrition_goal.dart';
import 'package:shoply/data/models/user_food.dart';
import 'package:shoply/data/models/water_log_entry.dart';
import 'package:shoply/data/models/weekly_nutrition_summary.dart';
import 'package:shoply/data/models/weight_log_entry.dart';
import 'package:shoply/data/models/workout.dart';
import 'package:shoply/data/services/calorie_day_store.dart';
import 'package:shoply/data/services/calorie_write_queue.dart';
import 'package:shoply/data/services/connectivity_service.dart';
import 'package:shoply/data/services/food_log_service.dart';
import 'package:shoply/data/services/health_sync_service.dart';
import 'package:shoply/data/services/meal_photo_cleanup.dart';
import 'package:shoply/data/services/meal_photo_storage_service.dart';
import 'package:shoply/data/services/native/health_channel.dart';
import 'package:shoply/data/services/nutrition_goal_service.dart';
import 'package:shoply/data/services/open_food_facts_service.dart';
import 'package:shoply/data/services/user_food_service.dart';
import 'package:shoply/data/services/water_log_service.dart';
import 'package:shoply/data/services/weight_log_service.dart';
import 'package:shoply/data/services/workout_log_service.dart';
import 'package:shoply/presentation/state/auth_provider.dart';

// ── Services ────────────────────────────────────────────────────────────

final nutritionGoalServiceProvider = Provider<NutritionGoalService>((ref) {
  return NutritionGoalService.instance;
});

final foodLogServiceProvider = Provider<FoodLogService>((ref) {
  return FoodLogService.instance;
});

final weightLogServiceProvider = Provider<WeightLogService>((ref) {
  return WeightLogService.instance;
});

final waterLogServiceProvider = Provider<WaterLogService>((ref) {
  return WaterLogService.instance;
});

final workoutLogServiceProvider = Provider<WorkoutLogService>((ref) {
  return WorkoutLogService.instance;
});

final userFoodServiceProvider = Provider<UserFoodService>((ref) {
  return UserFoodService.instance;
});

final openFoodFactsServiceProvider = Provider<OpenFoodFactsService>((ref) {
  return OpenFoodFactsService.instance;
});

// ── Local-first day state (concept 15 2.1) ─────────────────────────────

/// Clock for day keys; override in tests.
final calorieClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// How often "today" is checked against the clock besides the midnight
/// timer and the return from the background (timers pause while iOS
/// suspends the app); a safety net for a missed lifecycle event.
const Duration _kTodayCheck = Duration(minutes: 1);

/// Today's day key (`YYYY-MM-DD`). Moves on by itself at the next local
/// midnight and when the app comes back from the background, so a screen
/// that stays open overnight shows the new day.
/// Writes meant for "today" read [calorieTodayKeyNow] at tap time instead.
final calorieTodayKeyProvider = Provider.autoDispose<String>((ref) {
  final clock = ref.watch(calorieClockProvider);
  final now = clock();
  final key = calorieDayKey(now);
  final midnight = DateTime(now.year, now.month, now.day + 1);
  final timers = [
    Timer(midnight.difference(now), ref.invalidateSelf),
    Timer.periodic(_kTodayCheck, (_) {
      if (calorieDayKey(clock()) != key) ref.invalidateSelf();
    }),
  ];
  // Back from the background: check at once, not at the next tick.
  final resume = AppLifecycleListener(onResume: () {
    if (calorieDayKey(clock()) != key) ref.invalidateSelf();
  });
  ref.onDispose(() {
    resume.dispose();
    for (final t in timers) {
      t.cancel();
    }
  });
  return key;
});

/// Today's key at this moment, for a write the person just tapped.
String calorieTodayKeyNow(WidgetRef ref) => calorieDayKey(ref.read(calorieClockProvider)());

final calorieRemoteProvider = Provider<CalorieRemote>((ref) => const SupabaseCalorieRemote());

/// SharedPreferences for the day store and the write queue. Override with an
/// already loaded instance (app start) so the diary has numbers in frame 1.
final calorieSharedPreferencesProvider = sharedPreferencesProvider;

/// Fires `true` when the connection is back; the queue then retries.
final calorieOnlineStreamProvider =
    Provider<Stream<bool>>((ref) => ConnectivityService.instance.onStatusChanged);

/// Store + queue of the signed-in account.
class CalorieBackend {
  final String userId;
  final CalorieDayStore store;
  final CalorieWriteQueue queue;
  final CalorieRemote remote;
  final DateTime Function() now;
  final SharedPreferences prefs;

  const CalorieBackend({
    required this.userId,
    required this.store,
    required this.queue,
    required this.remote,
    required this.now,
    required this.prefs,
  });

  String get todayKey => calorieDayKey(now());
}

final calorieBackendProvider = FutureProvider<CalorieBackend?>((ref) async {
  final userId = ref.watch(authUserIdProvider);
  if (userId == null) return null;
  // Photo deletes left over from an earlier start (offline, app closed in
  // the undo window) run as soon as the calorie data starts, per account.
  ref.listen<MealPhotoCleanup?>(mealPhotoCleanupProvider, (_, __) {});
  final prefs = await ref.watch(calorieSharedPreferencesProvider.future);
  final remote = ref.watch(calorieRemoteProvider);
  final now = ref.watch(calorieClockProvider);
  final store = CalorieDayStore(prefs: prefs, userId: userId, now: now);
  final queue = CalorieWriteQueue(
    prefs: prefs,
    executor: remote.execute,
    storageKey: calorieWriteQueueKey(userId),
  );
  final online = ref.watch(calorieOnlineStreamProvider).listen((isOnline) {
    if (isOnline) unawaited(queue.retryAll());
  });
  ref.onDispose(() {
    online.cancel();
    queue.dispose();
  });
  unawaited(store.prune());
  return CalorieBackend(
    userId: userId,
    store: store,
    queue: queue,
    remote: remote,
    now: now,
    prefs: prefs,
  );
});

/// How long one fetch of a day may take before it counts as a network
/// error (the day keeps its local state and shows the error). Override in
/// tests.
final calorieFetchTimeoutProvider = Provider<Duration>((ref) => const Duration(seconds: 20));

/// One day as the diary shows it. [day] null = this device knows nothing
/// about the day yet (unknown, never "nothing eaten"); [error] is the last
/// failed refresh, shown as a status row while [day] stays visible.
class CalorieDayState {
  final String dateKey;
  final CalorieDay? day;
  final bool refreshing;
  final CalorieDataException? error;

  const CalorieDayState({
    required this.dateKey,
    this.day,
    this.refreshing = false,
    this.error,
  });

  bool get isUnknown => day == null;

  /// For widgets that render loading/error/data: local data always wins.
  AsyncValue<CalorieDay> get asAsync {
    if (day != null) return AsyncData(day!);
    if (error != null) return AsyncError(error!, StackTrace.empty);
    return const AsyncLoading();
  }

  CalorieDayState copyWith({
    CalorieDay? day,
    bool? refreshing,
    CalorieDataException? error,
    bool clearError = false,
  }) =>
      CalorieDayState(
        dateKey: dateKey,
        day: day ?? this.day,
        refreshing: refreshing ?? this.refreshing,
        error: clearError ? null : (error ?? this.error),
      );
}

class CalorieDayNotifier extends StateNotifier<CalorieDayState> {
  CalorieDayNotifier(
    this.dateKey,
    Future<CalorieBackend?> backend, {
    void Function()? onLocalChange,
    CalorieDay? initial,
    this.fetchTimeout = const Duration(seconds: 20),
  })  : _onLocalChange = onLocalChange,
        super(CalorieDayState(dateKey: dateKey, day: initial, refreshing: true)) {
    _init(backend);
  }

  final String dateKey;

  /// A fetch that has not answered by then fails as a network error.
  final Duration fetchTimeout;
  final void Function()? _onLocalChange;
  final Completer<void> _ready = Completer<void>();
  CalorieBackend? _backend;
  StreamSubscription<List<QueuedWrite>>? _queueSub;

  Future<void> _init(Future<CalorieBackend?> backendFuture) async {
    final CalorieBackend? backend;
    try {
      backend = await backendFuture;
    } catch (e) {
      _ready.complete();
      if (mounted) state = state.copyWith(refreshing: false, error: CalorieDataException.from(e));
      return;
    }
    if (!mounted || backend == null) {
      _ready.complete();
      if (mounted) {
        state = state.copyWith(
          refreshing: false,
          error: const CalorieDataException(CalorieErrorCode.notSignedIn),
        );
      }
      return;
    }
    _backend = backend;
    final local = backend.store.read(dateKey);
    if (local != null) {
      state = state.copyWith(day: local.copyWith(syncStates: backend.queue.syncStatesFor(dateKey)));
    }
    _queueSub = backend.queue.changes.listen((_) => _syncStatesChanged());
    _ready.complete();
    await refresh();
  }

  /// The refresh that is running, if any; [refresh] calls during it wait
  /// for it and then run once more, so two fetches never overlap.
  Future<void>? _refreshing;
  bool _refreshAgain = false;

  /// Merges the server's day with the waiting writes. Errors keep the local
  /// state and land in [CalorieDayState.error]. Calls while a refresh runs
  /// are folded into one more refresh after it (the returned future
  /// completes after that one).
  Future<void> refresh() {
    final running = _refreshing;
    if (running != null) {
      _refreshAgain = true;
      return running;
    }
    return _refreshing = _refreshLoop();
  }

  Future<void> _refreshLoop() async {
    try {
      do {
        _refreshAgain = false;
        await _refreshOnce();
      } while (_refreshAgain && mounted);
    } finally {
      _refreshing = null;
    }
  }

  Future<void> _refreshOnce() async {
    final backend = _backend;
    if (backend == null || !mounted) return;
    state = state.copyWith(refreshing: true);
    // The server may read the day before a write commits, and that write
    // may be confirmed (and leave the queue) before the answer arrives.
    // Two cases, both covered:
    // - a write already waiting when the fetch starts (reconnect: the queue
    //   flushes while this fetch runs): it is applied on top of the answer
    //   even if it has left the queue meanwhile;
    // - a change made while the fetch runs: it wins over the answer.
    // Rows are matched by id, so nothing is lost, brought back or doubled.
    // The next refresh reads the server with those writes.
    final before = state.day;
    // All days: a move to another day is a write for that day that also
    // removes the row here.
    final startWrites = backend.queue.writes;
    try {
      // A fetch that never answers must not hold every later refresh of
      // this day (they wait for the running one).
      final server = await backend.remote.fetchDay(dateKey).timeout(fetchTimeout);
      if (!mounted) return;
      final now = backend.queue.writes;
      final nowIds = {for (final w in now) w.id};
      final merged = applyLocalChanges(
        mergeServerDay(
          server: server,
          // Confirmed since the start (older), then still waiting.
          writes: [...startWrites.where((w) => !nowIds.contains(w.id)), ...now],
          local: state.day,
          syncedAt: DateTime.now().toUtc(),
        ),
        before: before,
        after: state.day,
        // Only rows still waiting count as not synced.
      ).copyWith(syncStates: backend.queue.syncStatesFor(dateKey));
      state = CalorieDayState(dateKey: dateKey, day: merged);
      await backend.store.save(merged);
      _onLocalChange?.call();
    } catch (e) {
      if (!mounted) return;
      final error = CalorieDataException.from(e);
      debugPrint('⚠️ [CalorieDay] Refresh $dateKey failed: ${error.code.name}');
      state = state.copyWith(refreshing: false, error: error);
    }
  }

  /// Applies a local change (optimistic), stores it and tells the week.
  Future<CalorieDay> apply(CalorieDay Function(CalorieDay current) change) async {
    await _ready.future;
    final current = state.day ?? CalorieDay(dateKey: dateKey);
    var next = change(current);
    final backend = _backend;
    if (backend != null) next = next.copyWith(syncStates: backend.queue.syncStatesFor(dateKey));
    if (mounted) state = state.copyWith(day: next);
    await backend?.store.save(next);
    _onLocalChange?.call();
    return next;
  }

  /// Health workouts of this day (device only, never uploaded).
  Future<void> setHealthWorkouts(List<Workout> workouts) => apply(
        (d) => d.copyWith(workouts: [
          ...d.workouts.where((w) => !w.isReadOnly),
          ...workouts.where((w) => calorieDayKey(w.startedAt) == dateKey),
        ]),
      );

  void _syncStatesChanged() {
    final backend = _backend;
    final day = state.day;
    if (backend == null || day == null || !mounted) return;
    final states = backend.queue.syncStatesFor(dateKey);
    if (mapEquals(states, day.syncStates)) return;
    final next = day.copyWith(syncStates: states);
    state = state.copyWith(day: next);
    unawaited(backend.store.save(next));
  }

  @override
  void dispose() {
    _queueSub?.cancel();
    super.dispose();
  }
}

/// Bumped whenever a day of the week changed locally; the week recomputes
/// from local days without asking the server again.
final calorieWeekRevisionProvider = StateProvider.family<int, String>((ref, weekStartKey) => 0);

/// The state of one local day (`YYYY-MM-DD`). Stays alive once opened so
/// switching days never waits. Starts with the day stored on this device,
/// so a screen has its numbers in the first frame (§3.1).
final calorieDayProvider =
    StateNotifierProvider.family<CalorieDayNotifier, CalorieDayState, String>((ref, dateKey) {
  final backend = ref.watch(calorieBackendProvider.future);
  final week = calorieWeekStartKey(dateKey);
  return CalorieDayNotifier(
    dateKey,
    backend,
    initial: _storedDay(ref, dateKey),
    fetchTimeout: ref.read(calorieFetchTimeoutProvider),
    onLocalChange: () => ref.read(calorieWeekRevisionProvider(week).notifier).state++,
  );
});

CalorieDay? _storedDay(Ref ref, String dateKey) {
  final userId = ref.read(authUserIdProvider);
  final prefs = ref.read(calorieSharedPreferencesProvider).valueOrNull;
  if (userId == null || prefs == null) return null;
  return CalorieDayStore.readFrom(prefs, userId, dateKey);
}

/// What the diary screen watches: [dateKey] with the day before and (up to
/// today) the day after already loading, so swiping never waits. Only ±1
/// from the server, not the ±7 of concept §3.1: that would be 42 queries on
/// every open, and the 14 days kept by [CalorieDayStore] open with their
/// numbers in the first frame anyway.
final calorieDiaryDayProvider =
    Provider.autoDispose.family<CalorieDayState, String>((ref, dateKey) {
  final today = ref.watch(calorieTodayKeyProvider);
  ref.listen(calorieDayProvider(shiftCalorieDayKey(dateKey, -1)), (_, __) {});
  final next = shiftCalorieDayKey(dateKey, 1);
  if (next.compareTo(today) <= 0) ref.listen(calorieDayProvider(next), (_, __) {});
  return ref.watch(calorieDayProvider(dateKey));
});

/// Server sums of a calendar week (one query each for food and water).
final calorieWeekServerProvider = FutureProvider.autoDispose
    .family<({Map<String, DailyNutritionTotals> food, Map<String, int> water}), String>(
        (ref, weekStartKey) async {
  final remote = ref.watch(calorieRemoteProvider);
  final end = shiftCalorieDayKey(weekStartKey, 6);
  final food = remote.fetchFoodTotals(weekStartKey, end);
  final water = remote.fetchWaterTotals(weekStartKey, end);
  return (food: await food, water: await water);
});

/// Monday-to-Sunday week starting at [weekStartKey]: server sums with local
/// days on top (they contain waiting writes).
final calorieWeekProvider =
    Provider.autoDispose.family<AsyncValue<CalorieWeek>, String>((ref, weekStartKey) {
  ref.watch(calorieWeekRevisionProvider(weekStartKey));
  final backend = ref.watch(calorieBackendProvider).valueOrNull;
  final server = ref.watch(calorieWeekServerProvider(weekStartKey));
  final todayKey = ref.watch(calorieTodayKeyProvider);
  final local = <String, CalorieDay>{};
  if (backend != null) {
    for (var i = 0; i < 7; i++) {
      final key = shiftCalorieDayKey(weekStartKey, i);
      final day = backend.store.read(key);
      if (day != null) local[key] = day;
    }
  }
  CalorieWeek build(Map<String, DailyNutritionTotals> food, Map<String, int> water) =>
      buildCalorieWeek(
        weekStartKey: weekStartKey,
        todayKey: todayKey,
        serverFood: food,
        serverWater: water,
        localDays: local,
      );
  return server.when(
    data: (s) => AsyncData(build(s.food, s.water)),
    loading: () => local.isEmpty ? const AsyncLoading() : AsyncData(build(const {}, const {})),
    error: (e, st) => local.isEmpty ? AsyncError(e, st) : AsyncData(build(const {}, const {})),
  );
});

// ── Writes (optimistic, queued, written to Health) ─────────────────────

/// Calories module on and Health connected on this device (set by the
/// "Apple Health verbinden" screen through [setHealthConnected]).
const _healthConnectedKey = 'cal_health_connected_v1';

/// The native HealthKit bridge (`shoply/health`); null where Health does not
/// exist. Override in tests.
final healthBridgeProvider =
    Provider<HealthBridge?>((ref) => HealthChannelBridge(HealthChannel.instance));

final healthSyncServiceProvider = Provider<HealthSyncService?>((ref) {
  final bridge = ref.watch(healthBridgeProvider);
  final prefs = ref.watch(calorieSharedPreferencesProvider).valueOrNull;
  if (bridge == null || prefs == null) return null;
  final service = HealthSyncService(
    bridge: bridge,
    prefs: prefs,
    isActive: () =>
        (prefs.getBool(_healthConnectedKey) ?? false) &&
        ref.read(moduleEnabledProvider(AppModule.calories)),
  );
  unawaited(service.resumePendingDeletes());
  ref.onDispose(service.dispose);
  return service;
});

/// New entries are also written to Apple Health ("Wird auch in Apple Health
/// gespeichert", S5): Health exists here and the person connected it.
final calorieHealthWritesProvider = Provider<bool>((ref) {
  if (ref.watch(healthSyncServiceProvider) == null) return false;
  final prefs = ref.watch(calorieSharedPreferencesProvider).valueOrNull;
  return (prefs?.getBool(_healthConnectedKey) ?? false) && ref.watch(moduleEnabledProvider(AppModule.calories));
});

Future<void> setHealthConnected(WidgetRef ref, bool connected) async {
  final prefs = await ref.read(calorieSharedPreferencesProvider.future);
  await prefs.setBool(_healthConnectedKey, connected);
}

/// The private meal photo bucket (`meal-photos`); override in tests.
final mealPhotoStorageProvider = Provider<MealPhotoStorageService>((ref) => MealPhotoStorageService.instance);

/// How long a deleted entry's photo waits for "Widerrufen" before it is
/// deleted from the bucket; override in tests.
final mealPhotoDeleteDelayProvider = Provider<Duration>((ref) => const Duration(seconds: 10));

/// Deletes the photos of deleted entries after the undo window (per
/// account, kept on the device until done).
final mealPhotoCleanupProvider = Provider<MealPhotoCleanup?>((ref) {
  final userId = ref.watch(authUserIdProvider);
  final prefs = ref.watch(calorieSharedPreferencesProvider).valueOrNull;
  if (userId == null || prefs == null) return null;
  final storage = ref.watch(mealPhotoStorageProvider);
  final cleanup = MealPhotoCleanup(
    prefs: prefs,
    userId: userId,
    delete: storage.deletePhoto,
    undoWindow: ref.watch(mealPhotoDeleteDelayProvider),
  );
  unawaited(cleanup.resume());
  ref.onDispose(cleanup.dispose);
  return cleanup;
});

/// The one place that changes diary data: updates the local day at once,
/// queues the server write and mirrors it to Apple Health. Deletes return
/// the removed row for "Widerrufen"; Health deletes wait for the undo
/// window.
class CalorieDiary {
  CalorieDiary(this._ref);

  final Ref _ref;

  Future<CalorieBackend> _backend() async {
    final backend = await _ref.read(calorieBackendProvider.future);
    if (backend == null) throw const CalorieDataException(CalorieErrorCode.notSignedIn);
    return backend;
  }

  HealthSyncService? get _health => _ref.read(healthSyncServiceProvider);

  CalorieDayNotifier _day(String dateKey) => _ref.read(calorieDayProvider(dateKey).notifier);

  void _enqueue(CalorieBackend b, QueuedWrite w) => unawaited(b.queue.enqueue(w));

  /// Queues [w] and waits (at most a few seconds) for the first flush, so a
  /// screen that reloads right after sees the write; offline it stays queued.
  Future<void> _flushed(CalorieBackend b, QueuedWrite w) => b.queue
      .enqueue(w)
      .timeout(const Duration(seconds: 3), onTimeout: () {})
      .catchError((Object e) => debugPrint('⚠️ [CALORIES] Write stays queued: $e'));

  // Food

  Future<FoodLogEntry> addFood(FoodLogEntry entry) async {
    final b = await _backend();
    final now = DateTime.now().toUtc();
    final saved = FoodLogEntry.fromJson({
      ...entry.toJson(),
      'id': entry.id.isEmpty ? const Uuid().v4() : entry.id,
      'user_id': entry.userId.isEmpty ? b.userId : entry.userId,
      'logged_time': (entry.loggedTime ?? FoodLogTime.of(b.now())).toString(),
      'created_at': now.toIso8601String(),
      'updated_at': now.toIso8601String(),
    });
    _enqueue(b, QueuedWrite.upsert(
      kind: CalorieWriteKinds.food,
      entityId: saved.id,
      dateKey: saved.dateKey,
      payload: saved.toJson(),
      isCreate: true,
    ));
    await _day(saved.dateKey).apply((d) => d.copyWith(entries: [...d.entries, saved]));
    unawaited(_health?.foodLogged(saved));
    return saved;
  }

  /// Rows deleted in this session as they were last (a photo may have
  /// arrived after the delete), so "Widerrufen" brings back the whole row.
  final Map<String, FoodLogEntry> _deletedFood = {};
  static const _keepDeleted = 20;

  /// The day [updateFood] moved a row to, so a late photo or a delete
  /// handed the row of before still finds it.
  final Map<String, String> _movedFood = {};

  /// Row [id] as the diary holds it now: callers keep copies that miss a
  /// photo attached later. Null when the row is not in its day (deleted).
  FoodLogEntry? _liveFood(String id, String dateKey) {
    FoodLogEntry? inDay(String key) =>
        _ref.read(calorieDayProvider(key)).day?.entries.where((e) => e.id == id).firstOrNull;
    final moved = _movedFood[id];
    if (moved != null && moved != dateKey) return inDay(moved) ?? inDay(dateKey);
    return inDay(dateKey);
  }

  /// Saves an edit; moving to another day moves the row between days. A
  /// photo attached after [previous] was taken stays, unless [changed]
  /// changes the photo itself.
  Future<FoodLogEntry> updateFood(FoodLogEntry previous, FoodLogEntry changed) async {
    final b = await _backend();
    final live = _liveFood(previous.id, previous.dateKey);
    var next = changed;
    if (live != null && changed.photoPath == previous.photoPath) next = next.copyWith(photoPath: live.photoPath);
    final saved = next.copyWith(updatedAt: DateTime.now().toUtc());
    final fromKey = live?.dateKey ?? previous.dateKey;
    _enqueue(b, QueuedWrite.upsert(
      kind: CalorieWriteKinds.food,
      entityId: saved.id,
      dateKey: saved.dateKey,
      payload: saved.toJson(),
    ));
    if (fromKey != saved.dateKey) {
      _movedFood[saved.id] = saved.dateKey;
      await _day(fromKey).apply(
        (d) => d.copyWith(entries: d.entries.where((e) => e.id != saved.id).toList()),
      );
      await _day(saved.dateKey).apply((d) => d.copyWith(entries: [...d.entries, saved]));
    } else {
      await _day(saved.dateKey).apply((d) => d.copyWith(
            entries: [for (final e in d.entries) e.id == saved.id ? saved : e],
          ));
    }
    unawaited(_health?.foodLogged(saved));
    return saved;
  }

  /// Deletes the row with [entry]'s id as the diary holds it now and
  /// returns that row for "Widerrufen".
  Future<FoodLogEntry> deleteFood(FoodLogEntry entry) async {
    final b = await _backend();
    final row = _liveFood(entry.id, entry.dateKey) ?? entry;
    _enqueue(b, QueuedWrite.delete(kind: CalorieWriteKinds.food, entityId: row.id, dateKey: row.dateKey));
    await _day(row.dateKey).apply(
      (d) => d.copyWith(entries: d.entries.where((e) => e.id != row.id).toList()),
    );
    _deletedFood.remove(row.id);
    _deletedFood[row.id] = row;
    if (_deletedFood.length > _keepDeleted) _deletedFood.remove(_deletedFood.keys.first);
    unawaited(_health?.scheduleDelete(HealthSyncIds.food(row.id)));
    // The photo goes too, once "Widerrufen" is no longer possible.
    final photo = MealPhotoStorageService.pathOf(row.photoPath ?? row.photoUrl);
    if (photo != null) unawaited(_ref.read(mealPhotoCleanupProvider)?.schedule(photo));
    return row;
  }

  /// Uploads [photo] for the just logged [saved] entry and adds its path,
  /// in the background and independent of the screen that logged it (the
  /// row may have been edited or moved to another day meanwhile). When the
  /// row was deleted by then, the photo waits with it for "Widerrufen" and
  /// is deleted after the undo window. Never throws; logging never waits
  /// for it.
  Future<void> attachPhoto(FoodLogEntry saved, Uint8List photo) async {
    final storage = _ref.read(mealPhotoStorageProvider);
    try {
      final path = await storage.uploadPhoto(photo);
      if (path == null) return;
      final current = _liveFood(saved.id, saved.dateKey);
      if (current != null) {
        await updateFood(current, current.copyWith(photoPath: path));
        return;
      }
      final deleted = _deletedFood[saved.id];
      final cleanup = _ref.read(mealPhotoCleanupProvider);
      if (deleted != null && cleanup != null) {
        _deletedFood[saved.id] = deleted.copyWith(photoPath: path);
        await cleanup.schedule(path);
      } else {
        await storage.deletePhoto(path);
      }
    } catch (e) {
      debugPrint('⚠️ [CalorieDiary] Attaching a photo failed: ${e is CalorieDataException ? e.code.name : e.runtimeType}');
    }
  }

  /// "Widerrufen" after [deleteFood]: the row as it was deleted, with a
  /// photo that arrived after the delete.
  Future<void> restoreFood(FoodLogEntry removed) async {
    final b = await _backend();
    final entry = _deletedFood.remove(removed.id) ?? removed;
    _enqueue(b, QueuedWrite.upsert(
      kind: CalorieWriteKinds.food,
      entityId: entry.id,
      dateKey: entry.dateKey,
      payload: entry.toJson(),
    ));
    // Back at its old place: the day is in the order it was logged.
    await _day(entry.dateKey).apply((d) => d.copyWith(
          entries: insertByCreation(d.entries.where((e) => e.id != entry.id).toList(), entry, (e) => e.createdAt),
        ));
    unawaited(_health?.foodRestored(entry));
    final photo = MealPhotoStorageService.pathOf(entry.photoPath ?? entry.photoUrl);
    if (photo != null) unawaited(_ref.read(mealPhotoCleanupProvider)?.cancel(photo));
  }

  // Water

  Future<WaterLogEntry> addWater(int ml, {required String dateKey}) async {
    final b = await _backend();
    final entry = WaterLogEntry(
      id: const Uuid().v4(),
      userId: b.userId,
      loggedDate: parseCalorieDayKey(dateKey),
      amountMl: ml,
      createdAt: DateTime.now().toUtc(),
    );
    _enqueue(b, QueuedWrite.upsert(
      kind: CalorieWriteKinds.water,
      entityId: entry.id,
      dateKey: dateKey,
      payload: waterEntryToJson(entry),
      isCreate: true,
    ));
    await _day(dateKey).apply((d) => d.copyWith(water: [...d.water, entry]));
    unawaited(_health?.waterLogged(entry));
    return entry;
  }

  Future<WaterLogEntry> deleteWater(WaterLogEntry entry) async {
    final b = await _backend();
    final key = calorieDayKey(entry.loggedDate);
    _enqueue(b, QueuedWrite.delete(kind: CalorieWriteKinds.water, entityId: entry.id, dateKey: key));
    await _day(key).apply((d) => d.copyWith(water: d.water.where((w) => w.id != entry.id).toList()));
    unawaited(_health?.scheduleDelete(HealthSyncIds.water(entry.id)));
    return entry;
  }

  Future<void> restoreWater(WaterLogEntry entry) async {
    final b = await _backend();
    final key = calorieDayKey(entry.loggedDate);
    _enqueue(b, QueuedWrite.upsert(
      kind: CalorieWriteKinds.water,
      entityId: entry.id,
      dateKey: key,
      payload: waterEntryToJson(entry),
    ));
    await _day(key).apply((d) => d.copyWith(
          water: insertByCreation(d.water.where((w) => w.id != entry.id).toList(), entry, (w) => w.createdAt),
        ));
    await _health?.cancelDelete(HealthSyncIds.water(entry.id));
  }

  // Workouts

  Future<Workout> saveWorkout(Workout workout, {Workout? previous}) async {
    final b = await _backend();
    final now = DateTime.now().toUtc();
    final saved = Workout.fromJson({
      ...workout.toJson(),
      'id': workout.id.isEmpty ? const Uuid().v4() : workout.id,
      'user_id': workout.userId.isEmpty ? b.userId : workout.userId,
      'created_at': (previous?.createdAt ?? now).toIso8601String(),
      'updated_at': now.toIso8601String(),
    });
    final key = calorieDayKey(saved.startedAt);
    _enqueue(b, QueuedWrite.upsert(
      kind: CalorieWriteKinds.workout,
      entityId: saved.id,
      dateKey: key,
      payload: saved.toJson(),
      isCreate: previous == null,
    ));
    final oldKey = previous == null ? null : calorieDayKey(previous.startedAt);
    if (oldKey != null && oldKey != key) {
      await _day(oldKey).apply((d) => d.copyWith(workouts: d.workouts.where((w) => w.id != saved.id).toList()));
    }
    await _day(key).apply((d) => d.copyWith(workouts: [...d.workouts.where((w) => w.id != saved.id), saved]));
    unawaited(_health?.workoutLogged(saved));
    return saved;
  }

  Future<Workout> deleteWorkout(Workout workout) async {
    final b = await _backend();
    final key = calorieDayKey(workout.startedAt);
    _enqueue(b, QueuedWrite.delete(kind: CalorieWriteKinds.workout, entityId: workout.id, dateKey: key));
    await _day(key).apply((d) => d.copyWith(workouts: d.workouts.where((w) => w.id != workout.id).toList()));
    unawaited(_health?.scheduleDelete(HealthSyncIds.workout(workout.id)));
    return workout;
  }

  Future<void> restoreWorkout(Workout workout) async {
    await saveWorkout(workout, previous: workout);
    await _health?.cancelDelete(HealthSyncIds.workout(workout.id));
  }

  // Weight, goal, challenges, own foods (queued; their screens keep their
  // own optimistic list)

  Future<void> logWeight(double kg, {required DateTime date, String? note}) async {
    final b = await _backend();
    final key = calorieDayKey(date);
    // A pending Health delete for this day (undo after a delete) is off.
    await _health?.cancelDelete(HealthSyncIds.weight(key));
    await _flushed(b, QueuedWrite.upsert(
      kind: CalorieWriteKinds.weight,
      entityId: key,
      dateKey: key,
      payload: {'weight_kg': kg, 'logged_date': key, 'note': note},
    ));
    unawaited(_health?.weightLogged(WeightLogEntry(
      id: key,
      userId: b.userId,
      loggedDate: date,
      weightKg: kg,
      createdAt: DateTime.now().toUtc(),
    )));
  }

  Future<void> deleteWeight(DateTime date) async {
    final b = await _backend();
    final key = calorieDayKey(date);
    await _flushed(b, QueuedWrite.delete(kind: CalorieWriteKinds.weight, entityId: key, dateKey: key));
    unawaited(_health?.scheduleDelete(HealthSyncIds.weight(key)));
  }

  /// Saves the goal locally (offline "Ziel einrichten" works) and queues it.
  Future<NutritionGoal> saveGoal(NutritionGoal goal) async {
    final b = await _backend();
    final json = {
      ...goal.toUpsertJson(schemaV2: true),
      'created_at': goal.createdAt.toIso8601String(),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    await b.prefs.setString(_goalCacheKey(b.userId), jsonEncode(json));
    _enqueue(b, QueuedWrite.upsert(kind: CalorieWriteKinds.goal, entityId: b.userId, dateKey: null, payload: json));
    _ref.invalidate(nutritionGoalProvider);
    return NutritionGoal.fromJson(json);
  }

  /// `kept` null clears the day ("Ändern").
  Future<void> setChallengeCheckIn(String challengeId, String dateKey, bool? kept) async {
    final b = await _backend();
    _enqueue(b, QueuedWrite.upsert(
      kind: CalorieWriteKinds.checkin,
      entityId: '$challengeId|$dateKey',
      dateKey: null,
      payload: {'challenge_id': challengeId, 'date': dateKey, 'kept': kept},
    ));
  }

  Future<UserFood> saveUserFood(UserFood food) async {
    final b = await _backend();
    final saved = food.id.isEmpty
        ? UserFood.fromJson({...food.toJson(), 'id': const Uuid().v4(), 'user_id': b.userId})
        : food;
    _enqueue(b, QueuedWrite.upsert(
      kind: CalorieWriteKinds.userFood,
      entityId: saved.id,
      dateKey: null,
      payload: saved.toJson(),
      isCreate: food.id.isEmpty,
    ));
    return saved;
  }

  /// Tap on a "Nicht gespeichert" row.
  Future<void> retry(String entityId) async {
    final b = await _backend();
    for (final w in b.queue.writes.where((w) => w.entityId == entityId)) {
      await b.queue.retry(w.id);
    }
  }
}

final calorieDiaryProvider = Provider<CalorieDiary>((ref) => CalorieDiary(ref));

// ── Goal ────────────────────────────────────────────────────────────────

String _goalCacheKey(String userId) => 'cal_goal_v1_$userId';

/// The current user's goal, or null if there really is none. Falls back to
/// the last known goal on this device when the server cannot be reached,
/// and throws (AsyncError) only without one — never "no goal" on error.
final nutritionGoalProvider = FutureProvider.autoDispose<NutritionGoal?>((ref) async {
  final userId = ref.watch(authUserIdProvider);
  if (userId == null) return null;
  final service = ref.watch(nutritionGoalServiceProvider);
  final prefs = await ref.watch(calorieSharedPreferencesProvider.future);
  final backend = ref.watch(calorieBackendProvider).valueOrNull;
  final pendingGoal = backend?.queue.writes
      .where((w) => w.kind == CalorieWriteKinds.goal)
      .lastOrNull;
  if (pendingGoal != null) return NutritionGoal.fromJson(pendingGoal.payload);
  try {
    final goal = await service.getGoal();
    if (goal == null) {
      await prefs.remove(_goalCacheKey(userId));
    } else {
      await prefs.setString(_goalCacheKey(userId), jsonEncode({
        ...goal.toUpsertJson(schemaV2: true),
        'created_at': goal.createdAt.toIso8601String(),
        'updated_at': goal.updatedAt.toIso8601String(),
      }));
    }
    return goal;
  } catch (e) {
    final cached = prefs.getString(_goalCacheKey(userId));
    if (cached == null) rethrow;
    return NutritionGoal.fromJson(jsonDecode(cached) as Map<String, dynamic>);
  }
});

/// What the diary and the Home card know about the goal in this frame.
enum CalorieGoalStatus {
  /// First start without a stored goal, the server has not answered yet.
  loading,

  /// There really is no goal (or no calorie target in it).
  none,

  /// A goal with a calorie target ([CalorieGoalState.goal]).
  set,

  /// Loading failed and this device has no goal stored. Never shown as
  /// "no goal" (concept 15 2.1).
  error,
}

class CalorieGoalState {
  const CalorieGoalState(this.status, [this.goal]);

  final CalorieGoalStatus status;

  /// Set only for [CalorieGoalStatus.set].
  final NutritionGoal? goal;

  int? get kcal => goal?.dailyCalorieTarget;
}

CalorieGoalState _goalStateOf(NutritionGoal? goal) => goal != null && goal.isConfigured
    ? CalorieGoalState(CalorieGoalStatus.set, goal)
    : const CalorieGoalState(CalorieGoalStatus.none);

/// [nutritionGoalProvider] for the first frame: while the server answers,
/// the goal stored on this device stands in, so nothing jumps.
final calorieGoalStateProvider = Provider.autoDispose<CalorieGoalState>((ref) {
  final async = ref.watch(nutritionGoalProvider);
  CalorieGoalState? stored() {
    final userId = ref.watch(authUserIdProvider);
    final prefs = ref.watch(calorieSharedPreferencesProvider).valueOrNull;
    final raw = userId == null ? null : prefs?.getString(_goalCacheKey(userId));
    if (raw == null) return null;
    try {
      return _goalStateOf(NutritionGoal.fromJson(jsonDecode(raw) as Map<String, dynamic>));
    } catch (_) {
      return null;
    }
  }

  return async.when(
    data: _goalStateOf,
    loading: () => stored() ?? const CalorieGoalState(CalorieGoalStatus.loading),
    error: (_, __) => stored() ?? const CalorieGoalState(CalorieGoalStatus.error),
  );
});

// ── Old look-back and weight data (Avo tools, weight screen) ───────

/// The assembled weekly look-back, or null while no goal is configured.
/// Fetches its inputs in one go, so one change invalidates one provider.
final weeklyNutritionSummaryProvider =
    FutureProvider.autoDispose<WeeklyNutritionSummary?>((ref) async {
  final goal = await ref.watch(nutritionGoalProvider.future);
  if (goal == null || !goal.isConfigured) return null;
  final food = ref.watch(foodLogServiceProvider);
  final water = ref.watch(waterLogServiceProvider);
  final weight = ref.watch(weightLogServiceProvider);

  // Started together, awaited after: concurrent round trips.
  final dailyTotals = food.getWeeklyTotals();
  final waterTotals = water.getWeeklyTotals();
  final weightHistory = weight.getHistory();
  final loggedDates = food.getRecentLoggedDates();
  final recipeSourced = food.getWeeklyRecipeSourcedEntries();

  return WeeklyNutritionSummary.compute(
    dailyTotals: await dailyTotals,
    waterTotals: await waterTotals,
    weightHistory: await weightHistory,
    loggedDates: await loggedDates,
    goal: goal,
    today: ref.read(calorieClockProvider)(),
    recipeSourcedEntries: await recipeSourced,
  );
});

/// Weight history for the progress chart (last 90 days).
final weightHistoryProvider = FutureProvider.autoDispose<List<WeightLogEntry>>((ref) async {
  final service = ref.watch(weightLogServiceProvider);
  return service.getHistory();
});

/// For callers that wrote directly through a service (Avo, old sheets):
/// reloads today and the weekly views. New code writes
/// through [calorieDiaryProvider] and never needs this.
void invalidateNutritionLog(WidgetRef ref) {
  final today = calorieDayKey(ref.read(calorieClockProvider)());
  unawaited(ref.read(calorieDayProvider(today).notifier).refresh());
  ref.invalidate(calorieWeekServerProvider(calorieWeekStartKey(today)));
  ref.invalidate(weeklyNutritionSummaryProvider);
  ref.invalidate(weightHistoryProvider);
}
