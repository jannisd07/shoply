import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import 'package:shoply/data/models/shopping_item_model.dart';

/// What a waiting list write does. [increase] is "Milch" typed while an
/// open "Milch" is on the list: it raises that row's amount by its delta,
/// decided with the server's amount when it is sent.
enum ItemWriteKind { add, update, delete, increase }

/// Which push a write sends to the other list members once it went
/// through, if it is still fresh then ([ItemWrite.pushFresh]).
enum ItemWritePush { none, added, toggled }

/// One change to a list item on its way to the server. Every list write
/// goes through the queue first (stored before it is sent), so nothing is
/// lost when the connection drops or the app is closed mid-request.
///
/// - [ItemWriteKind.add]: [columns] are the add arguments, [row] the row
///   shown meanwhile; [itemId] is the row's own id, made on the device and
///   sent with the insert, so a repeated insert finds it instead of adding
///   a second row.
/// - [ItemWriteKind.update]: [columns] are the changed columns.
/// - [ItemWriteKind.delete]: [row] is the row as it was, for "Widerrufen";
///   [notBefore] holds it back while the undo toast shows.
/// - [ItemWriteKind.increase]: [itemId] is the row to raise, [columns] hold
///   `delta`, a `marker` (the `updated_at` it writes, so a repeated try sees
///   it got through) and `add`, the arguments to add the item as a row of
///   its own ([row], with its own id) when that row is gone or done.
@immutable
class ItemWrite {
  const ItemWrite._({
    required this.id,
    required this.kind,
    required this.listId,
    required this.itemId,
    required this.createdAt,
    this.userId,
    this.columns = const {},
    this.row,
    this.notBefore,
    this.attempts = 0,
    this.nextAttemptAt,
    this.push = ItemWritePush.none,
  });

  factory ItemWrite.add({
    required ShoppingItemModel placeholder,
    required Map<String, dynamic> request,
    String? userId,
    ItemWritePush push = ItemWritePush.added,
    DateTime? now,
  }) => ItemWrite._(
    id: const Uuid().v4(),
    kind: ItemWriteKind.add,
    listId: placeholder.listId,
    itemId: placeholder.id,
    userId: userId,
    columns: Map.unmodifiable(request),
    row: Map.unmodifiable(placeholder.toJson()),
    push: push,
    createdAt: now ?? DateTime.now(),
  );

  factory ItemWrite.update({
    required String listId,
    required String itemId,
    required Map<String, dynamic> columns,
    String? userId,
    ItemWritePush push = ItemWritePush.none,
    DateTime? now,
  }) => ItemWrite._(
    id: const Uuid().v4(),
    kind: ItemWriteKind.update,
    listId: listId,
    itemId: itemId,
    userId: userId,
    columns: Map.unmodifiable(columns),
    push: push,
    createdAt: now ?? DateTime.now(),
  );

  factory ItemWrite.increase({
    required String listId,
    required String itemId,
    required double delta,
    required ShoppingItemModel fallback,
    required Map<String, dynamic> request,
    Map<String, dynamic> priceColumns = const {},
    String? userId,
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    return ItemWrite._(
      id: const Uuid().v4(),
      kind: ItemWriteKind.increase,
      listId: listId,
      itemId: itemId,
      userId: userId,
      columns: Map.unmodifiable({
        'delta': delta,
        'marker': at.toUtc().toIso8601String(),
        'price': priceColumns,
        'add': request,
      }),
      row: Map.unmodifiable(fallback.toJson()),
      push: ItemWritePush.added,
      createdAt: at,
    );
  }

  factory ItemWrite.delete({
    required String listId,
    required String itemId,
    ShoppingItemModel? row,
    DateTime? notBefore,
    String? userId,
    DateTime? now,
  }) => ItemWrite._(
    id: const Uuid().v4(),
    kind: ItemWriteKind.delete,
    listId: listId,
    itemId: itemId,
    userId: userId,
    row: row == null ? null : Map.unmodifiable(row.toJson()),
    notBefore: notBefore,
    createdAt: now ?? DateTime.now(),
  );

  /// Queue entry id (also the token for [ItemWriteQueue.cancel]).
  final String id;
  final ItemWriteKind kind;
  final String listId;

  /// The row's id (made on the device for an add).
  final String itemId;

  /// The account that made the change; only that account sends it.
  final String? userId;
  final Map<String, dynamic> columns;
  final Map<String, dynamic>? row;
  final DateTime createdAt;

  /// Not sent before this moment (a delete that can still be undone).
  final DateTime? notBefore;
  final int attempts;
  final DateTime? nextAttemptAt;
  final ItemWritePush push;

  /// A push is only sent while it still says something: a change that
  /// waited longer (no signal in the shop) goes out without one, so the
  /// others do not get a burst of stale messages.
  static const Duration pushFresh = Duration(minutes: 2);

  /// [row] as a model, or null when there is none or it cannot be read.
  ShoppingItemModel? get rowModel {
    final json = row;
    if (json == null) return null;
    try {
      return ShoppingItemModel.fromJson(Map<String, dynamic>.of(json));
    } catch (_) {
      return null;
    }
  }

  ItemWrite _copy({
    String? itemId,
    Map<String, dynamic>? columns,
    bool clearNotBefore = false,
    int? attempts,
    DateTime? nextAttemptAt,
    bool clearNextAttempt = false,
    ItemWritePush? push,
  }) => ItemWrite._(
    id: id,
    kind: kind,
    listId: listId,
    itemId: itemId ?? this.itemId,
    userId: userId,
    columns: columns ?? this.columns,
    row: row,
    createdAt: createdAt,
    notBefore: clearNotBefore ? null : notBefore,
    attempts: attempts ?? this.attempts,
    nextAttemptAt: clearNextAttempt
        ? null
        : (nextAttemptAt ?? this.nextAttemptAt),
    push: push ?? this.push,
  );

  factory ItemWrite.fromJson(Map<String, dynamic> json) => ItemWrite._(
    id: json['id'] as String,
    kind: ItemWriteKind.values.byName(json['kind'] as String),
    listId: json['list'] as String,
    itemId: json['item'] as String,
    userId: json['user'] as String?,
    columns: Map<String, dynamic>.from(json['columns'] as Map? ?? const {}),
    row: json['row'] == null
        ? null
        : Map<String, dynamic>.from(json['row'] as Map),
    createdAt: DateTime.parse(json['created'] as String),
    notBefore: json['not_before'] == null
        ? null
        : DateTime.parse(json['not_before'] as String),
    attempts: json['attempts'] as int? ?? 0,
    nextAttemptAt: json['next'] == null
        ? null
        : DateTime.parse(json['next'] as String),
    push:
        ItemWritePush.values.where((p) => p.name == json['push']).firstOrNull ??
        ItemWritePush.none,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind.name,
    'list': listId,
    'item': itemId,
    'user': userId,
    'columns': columns,
    'row': row,
    'created': createdAt.toUtc().toIso8601String(),
    'not_before': notBefore?.toUtc().toIso8601String(),
    'attempts': attempts,
    'next': nextAttemptAt?.toUtc().toIso8601String(),
    'push': push.name,
  };
}

/// What happened to a write the queue sent.
sealed class ItemWriteEvent {
  const ItemWriteEvent(this.write);

  final ItemWrite write;
}

/// The server took [write]; [saved] is the row it answered with (null for a
/// delete).
class ItemWriteSent extends ItemWriteEvent {
  const ItemWriteSent(super.write, this.saved);

  final ShoppingItemModel? saved;
}

/// The server refused [write] for good; it and [dropped] (writes that
/// depended on it) left the queue. The list should show the server's state
/// again. [reported]: the caller that made the change got the error itself
/// (it was waiting for the first try), so nobody else needs to tell.
class ItemWriteRejected extends ItemWriteEvent {
  const ItemWriteRejected(
    super.write,
    this.error, {
    this.dropped = const [],
    this.reported = false,
  });

  final Object error;
  final List<ItemWrite> dropped;
  final bool reported;
}

/// [write] was taken back before it was sent ("Widerrufen" of a delete);
/// every view of the list shows the row again.
class ItemWriteCancelled extends ItemWriteEvent {
  const ItemWriteCancelled(super.write);
}

/// Sends one write; returns the saved row (null for a delete).
typedef ItemWriteSender = Future<ShoppingItemModel?> Function(ItemWrite write);

typedef ItemQueueTimerFactory =
    Timer Function(Duration delay, void Function() callback);

/// Whether [error] means "try again later" rather than "the server refused
/// this": no connection (socket, TLS, timeout, HTTP client errors), gateway
/// and rate-limit answers (5xx, 408, 429), Postgres connection classes (08,
/// 53, 57), and a missing or expired sign-in (any [AuthException], 401,
/// PGRST301-303), which comes back once the session is refreshed or the
/// person signs in again. RLS, constraint, type and "no row" errors (42501,
/// 23xxx, 22xxx, PGRST116) and anything unknown are a refusal, so a broken
/// write never loops forever.
bool isRetryableItemWriteError(Object error) {
  if (error is SocketException ||
      error is TimeoutException ||
      error is HttpException ||
      error is TlsException ||
      error is http.ClientException ||
      error is AuthException) {
    return true;
  }
  if (error is PostgrestException) {
    final code = error.code ?? '';
    if (code.isEmpty) return true;
    final status = code.length == 3 ? int.tryParse(code) : null;
    if (status != null) {
      return status >= 500 || status == 401 || status == 408 || status == 429;
    }
    // PGRST000-003: PostgREST cannot reach the database; PGRST301-303: the
    // JWT is missing, invalid or expired.
    if (RegExp(r'^PGRST(00[0-3]|30[1-3])$').hasMatch(code)) return true;
    return code.startsWith('08') ||
        code.startsWith('53') ||
        code.startsWith('57');
  }
  return false;
}

/// Whether [error] says the row already exists (unique violation 23505).
bool isDuplicateItemError(Object error) =>
    error is PostgrestException && error.code == '23505';

/// The queue every list item write goes through (A-F1, a5-stand
/// "Offline"), modelled on `CalorieWriteQueue`.
///
/// - Write-ahead: a change is stored first, then sent at once; without a
///   connection it waits. [enqueueAndWait] reports the first try to the
///   caller (sent, waiting, or refused).
/// - One row at a time and in order: only the first waiting write of a row
///   is ever sent or planned; the rest of the row waits behind it. Two
///   updates of the same row become one (newer columns win), a delete of an
///   add that never left the device removes both.
/// - A network or sign-in error waits 2, 4, 8, 16, 30 s, then every 60 s;
///   [retryAll] sends at once (connection back). A refusal by the server
///   drops the write and reports [ItemWriteRejected]; nothing else is ever
///   rolled back.
/// - Stored as JSON in SharedPreferences ([storageKey]), so writes survive a
///   restart; entries older than [maxAge] are dropped when loading. Only the
///   signed-in account that made a write shows, plans or sends it; signed
///   out, nothing happens. [accountChanged] forgets the entries in memory on
///   sign-out (a deliberate sign-out removes the stored ones, Konzept 18
///   §7.2) and reads them again on sign-in.
class ItemWriteQueue {
  ItemWriteQueue({
    required ItemWriteSender send,
    this.onSent,
    Future<SharedPreferences?> Function()? prefs,
    String? Function()? currentUserId,
    bool Function()? isOnline,
    DateTime Function()? now,
    ItemQueueTimerFactory? timerFactory,
    this.storageKey = defaultStorageKey,
    this.sendTimeout = const Duration(seconds: 15),
  }) : _send = send,
       _prefsLoader = prefs,
       _currentUserId = currentUserId,
       _isOnline = isOnline ?? (() => true),
       _now = now ?? DateTime.now,
       _timerFactory = timerFactory ?? Timer.new {
    _loadedFor = _readUserId();
    ready = _load();
  }

  static const String defaultStorageKey = 'item_write_queue_v1';
  static const Duration maxAge = Duration(days: 7);
  static const List<int> _backoffSeconds = [2, 4, 8, 16, 30];
  static const Duration maxDelay = Duration(seconds: 60);

  /// At most this many writes are on their way at once (after a long trip
  /// without signal, not one request per row at the same moment).
  static const int maxParallelSends = 4;

  /// Wait after the [attempts]-th failed try.
  static Duration delayAfterAttempt(int attempts) {
    if (attempts < 1) return Duration.zero;
    if (attempts > _backoffSeconds.length) return maxDelay;
    return Duration(seconds: _backoffSeconds[attempts - 1]);
  }

  final ItemWriteSender _send;

  /// Called once per write that really went through, after its own try
  /// (never for an answer that came after the try had given up): the place
  /// for the "added" or "checked off" push, so it is sent exactly once.
  final void Function(ItemWrite write, ShoppingItemModel? saved)? onSent;
  final Future<SharedPreferences?> Function()? _prefsLoader;

  /// Null: no accounts (tests); every write counts as the current one's.
  final String? Function()? _currentUserId;
  final bool Function() _isOnline;
  final DateTime Function() _now;
  final ItemQueueTimerFactory _timerFactory;
  final String storageKey;

  /// A send that takes longer counts as a network error (the HTTP client
  /// has no limit of its own). An update or delete answered late is
  /// harmless; an add is found again by its id.
  final Duration sendTimeout;

  /// Completes once the stored writes are loaded.
  late Future<void> ready;
  bool _loaded = false;

  /// The account whose writes are in memory (and in [storageKeyFor] of it).
  String? _loadedFor;

  /// Stores coalesce: a store asked for while one runs is written once
  /// after it, with everything up to then. Each request gets a number; it
  /// is done once a store that began at or after that number finished.
  Future<void>? _storing;
  int _storeRequested = 0;
  int _storeDone = 0;
  final List<(int, Completer<void>)> _storeWaiters = [];

  /// Whether [ready] has completed; until then [pendingFor] is empty.
  bool get isLoaded => _loaded;

  final List<ItemWrite> _writes = [];
  // Synchronous: a view hears about a sent write in the same step the write
  // leaves the queue, never a reload in between.
  final _events = StreamController<ItemWriteEvent>.broadcast(sync: true);
  final Map<String, List<Completer<void>>> _waiters = {};
  SharedPreferences? _prefs;
  Timer? _timer;

  /// Bumped by [retryAll]: a send that was under way when the connection
  /// came back and then fails is tried again at once, not after its backoff.
  int _retryEpoch = 0;
  bool _disposed = false;

  /// Signed out: nothing is stored, planned or sent ([accountChanged]).
  bool _suspended = false;

  /// Writes being sent (one per row at most), with what completes when
  /// their try is over.
  final Map<String, Completer<void>> _inFlight = {};

  /// What the device believes about the connection.
  bool get isOnline => _isOnline();

  /// All waiting writes, oldest first.
  List<ItemWrite> get writes => List.unmodifiable(_writes);

  bool get isEmpty => _writes.isEmpty;

  /// The signed-in account's waiting writes (for "3 Änderungen sind noch
  /// nicht gesendet" before signing out, Konzept 18 §7.2).
  int get pendingCount => _writes.where(_mine).length;

  Stream<ItemWriteEvent> get events => _events.stream;

  bool _mine(ItemWrite write) {
    final current = _currentUserId;
    if (current == null) return true;
    final user = current();
    if (user == null) return false;
    return write.userId == null || write.userId == user;
  }

  bool _sameAccount(ItemWrite a, ItemWrite b) => a.userId == b.userId;

  String? _readUserId() {
    try {
      return _currentUserId?.call();
    } catch (_) {
      return null;
    }
  }

  /// Where [userId]'s writes are stored: one key per account, so another
  /// account on the same iPhone never loads, sends or rewrites them.
  String storageKeyFor(String? userId) =>
      userId == null ? storageKey : '${storageKey}_$userId';

  /// Order is kept per row and account: another account's write that waits
  /// for its sign-in never holds up this one's.
  static String _rowKey(ItemWrite write) => '${write.userId}|${write.itemId}';

  /// The current account's waiting writes for [listId], oldest first: what
  /// the list must show on top of every server snapshot.
  List<ItemWrite> pendingFor(String listId) => [
    for (final w in _writes)
      if (w.listId == listId && _mine(w)) w,
  ];

  /// Whether a write of the current account for [itemId] still waits (or
  /// is being sent).
  bool hasPendingFor(String itemId) =>
      _writes.any((w) => w.itemId == itemId && _mine(w));

  /// Adds [write] (merged with earlier writes of the same row and account),
  /// stores the queue, then sends whatever is due.
  Future<void> enqueue(ItemWrite write) async {
    // Merged synchronously once loaded, so the next snapshot already sees it.
    if (!_loaded) await ready;
    if (_disposed) return;
    _merge(write);
    await _persist();
    unawaited(processDue());
  }

  /// Like [enqueue], and completes when the first try of the write has an
  /// answer: sent, waiting (no connection, held, or behind an earlier write
  /// of the row), or at most [sendTimeout] later. Throws when the server
  /// refuses it at once; the write is then gone.
  Future<void> enqueueAndWait(ItemWrite write) async {
    if (!_loaded) await ready;
    if (_disposed) return;
    final target = _merge(write);
    final done = Completer<void>();
    if (target != null) (_waiters[target] ??= []).add(done);
    await _persist();
    unawaited(processDue());
    if (target == null) return;
    await done.future.timeout(
      sendTimeout + const Duration(seconds: 1),
      onTimeout: () {},
    );
  }

  /// Merges [write] into the queue; returns the id of the entry that now
  /// carries it, or null when nothing is left to send.
  String? _merge(ItemWrite write) {
    final earlier = [
      for (var i = 0; i < _writes.length; i++)
        if (_writes[i].itemId == write.itemId &&
            !_inFlight.containsKey(_writes[i].id) &&
            _sameAccount(_writes[i], write))
          i,
    ];
    switch (write.kind) {
      case ItemWriteKind.add:
      case ItemWriteKind.increase:
        _writes.add(write);
        return write.id;
      case ItemWriteKind.update:
        final last = earlier.isEmpty ? null : _writes[earlier.last];
        if (last != null && last.kind == ItemWriteKind.update) {
          _writes[earlier.last] = last._copy(
            columns: {...last.columns, ...write.columns},
            push: write.push == ItemWritePush.none ? last.push : write.push,
          );
          return last.id;
        }
        _writes.add(write);
        return write.id;
      case ItemWriteKind.delete:
        if (write.notBefore == null && _dropUnsentAdd(write.itemId)) {
          return null;
        }
        _writes.add(write);
        return write.id;
    }
  }

  /// When the add of [itemId] never left the device (not tried, not being
  /// sent), removes it with every write of that row and returns true.
  bool _dropUnsentAdd(String itemId) {
    final rows = _writes.where((w) => w.itemId == itemId).toList();
    if (rows.isEmpty) return false;
    final first = rows.first;
    if (first.kind != ItemWriteKind.add ||
        first.attempts > 0 ||
        _inFlight.containsKey(first.id)) {
      return false;
    }
    for (final w in rows) {
      _resolveWaiters(w.id);
    }
    _writes.removeWhere((w) => w.itemId == itemId);
    return true;
  }

  /// Takes a write back before it is sent (a delete's "Widerrufen").
  /// Returns false when it is gone already or reached the server; when it
  /// was being sent, waits for that try first (a failed try leaves it in
  /// the queue, and it is taken back then).
  Future<bool> cancel(String writeId) async {
    if (!_loaded) await ready;
    final sending = _inFlight[writeId];
    if (sending != null) await sending.future;
    final index = _writes.indexWhere((w) => w.id == writeId);
    if (index < 0) return false;
    final write = _writes.removeAt(index);
    _resolveWaiters(write.id);
    _emit(ItemWriteCancelled(write));
    await _persist();
    _schedule();
    return true;
  }

  /// Sends a held-back write now (its undo toast is gone). A delete of an
  /// add that never left the device removes both instead.
  Future<void> release(String writeId) async {
    if (!_loaded) await ready;
    final index = _writes.indexWhere((w) => w.id == writeId);
    if (index < 0) return;
    final write = _writes[index];
    if (write.kind == ItemWriteKind.delete && _dropUnsentAdd(write.itemId)) {
      await _persist();
      _schedule();
      return;
    }
    _writes[index] = write._copy(clearNotBefore: true);
    await _persist();
    await processDue();
  }

  /// Sends every due write of the current account: the first waiting write
  /// of each row, rows side by side, so one slow row never holds up the
  /// others; a row's next write starts when the one before it is answered.
  /// While the device reports no connection, or nobody is signed in,
  /// nothing is tried. Completes when the sends it started are answered.
  /// Returns how many sends it started; completes when they are answered.
  Future<int> processDue() async {
    if (!_loaded) await ready;
    if (_disposed || _suspended) {
      _resolveIdleWaiters();
      return 0;
    }
    if (!_isOnline()) {
      _resolveIdleWaiters();
      _schedule(offline: true);
      return 0;
    }
    _dropDueUnsentDeletes();
    final started = <Future<void>>[];
    final seen = <String>{};
    for (final write in List.of(_writes)) {
      final first = seen.add(_rowKey(write));
      if (_inFlight.containsKey(write.id)) continue;
      // Only the first write of a row; the rest waits behind it.
      if (!first || !_mine(write) || !_due(write)) {
        _resolveWaiters(write.id);
        continue;
      }
      // Full: it goes when a send before it is answered (its caller keeps
      // waiting, at most until its own time limit).
      if (_inFlight.length >= maxParallelSends) continue;
      started.add(_sendOne(write));
    }
    _schedule();
    await Future.wait(started);
    return started.length;
  }

  /// A held delete whose time has come, of an add that never left the
  /// device: both go, nothing is sent.
  void _dropDueUnsentDeletes() {
    for (final w in List.of(_writes)) {
      if (w.kind == ItemWriteKind.delete &&
          w.notBefore != null &&
          _due(w) &&
          _mine(w)) {
        _dropUnsentAdd(w.itemId);
      }
    }
  }

  /// Sends [write] once and files the answer. Everything about this try is
  /// settled in one step (no longer on its way, the event out, the row's
  /// next write started or the next try planned) before any caller waiting
  /// for it goes on; only the store of the new state comes after.
  Future<void> _sendOne(ItemWrite write) async {
    final done = Completer<void>();
    _inFlight[write.id] = done;
    final epoch = _retryEpoch;
    ShoppingItemModel? saved;
    Object? error;
    var ok = false;
    try {
      saved = await _send(write).timeout(sendTimeout);
      ok = true;
    } catch (e) {
      error = e;
    }
    _inFlight.remove(write.id);
    if (!done.isCompleted) done.complete();

    var continueRow = false;
    final at = _writes.indexWhere((w) => w.id == write.id);
    final failure = error ?? StateError('no answer');
    if (ok) {
      if (at >= 0) _writes.removeAt(at);
      if ((write.kind == ItemWriteKind.add ||
              write.kind == ItemWriteKind.increase) &&
          saved != null &&
          saved.id != write.itemId) {
        // Saved under another id: the server would not take ours, or the
        // row to raise was gone and the item became a row of its own.
        _moveToServerId(write.itemId, saved.id);
      }
      _emit(ItemWriteSent(write, saved));
      _resolveWaiters(write.id);
      try {
        onSent?.call(write, saved);
      } catch (e) {
        debugPrint('⚠️ [ITEM_QUEUE] After-send step failed: ${e.runtimeType}');
      }
      continueRow = true;
    } else if (at < 0) {
      // Taken back while it was on its way.
      _resolveWaiters(write.id);
    } else if (isRetryableItemWriteError(failure)) {
      final attempts = write.attempts + 1;
      debugPrint(
        '⚠️ [ITEM_QUEUE] ${write.kind.name} not sent (attempt $attempts, '
        '${failure.runtimeType}), retrying later',
      );
      // The connection came back while this try was under way: again now.
      final again = epoch != _retryEpoch;
      _writes[at] = again
          ? _writes[at]._copy(attempts: attempts, clearNextAttempt: true)
          : _writes[at]._copy(
              attempts: attempts,
              nextAttemptAt: _now().add(delayAfterAttempt(attempts)),
            );
      _resolveWaiters(write.id);
      continueRow = again;
    } else {
      debugPrint(
        '❌ [ITEM_QUEUE] ${write.kind.name} refused by the server '
        '(${_describe(failure)})',
      );
      _writes.removeAt(at);
      final dropped = <ItemWrite>[];
      if (write.kind == ItemWriteKind.add) {
        // Writes for a row that never came to be cannot be sent.
        _writes.removeWhere((w) {
          final depends = w.itemId == write.itemId;
          if (depends) dropped.add(w);
          return depends;
        });
      }
      final reported = _failWaiters(write.id, failure);
      for (final w in dropped) {
        _resolveWaiters(w.id);
      }
      _emit(
        ItemWriteRejected(write, failure, dropped: dropped, reported: reported),
      );
      continueRow = true;
    }

    if (!_disposed && !_suspended) {
      if (continueRow) {
        // The row's next write (if any) may go now.
        unawaited(processDue());
      } else {
        _schedule();
      }
    }
    await _persist();
  }

  static String _describe(Object error) => error is PostgrestException
      ? 'PostgrestException ${error.code}'
      : '${error.runtimeType}';

  bool _due(ItemWrite write) {
    final now = _now();
    final notBefore = write.notBefore;
    if (notBefore != null && notBefore.isAfter(now)) return false;
    final next = write.nextAttemptAt;
    return next == null || !next.isAfter(now);
  }

  void _moveToServerId(String localId, String serverId) {
    for (var i = 0; i < _writes.length; i++) {
      if (_writes[i].itemId == localId) {
        _writes[i] = _writes[i]._copy(itemId: serverId);
      }
    }
  }

  void _resolveWaiters(String writeId) {
    final waiters = _waiters.remove(writeId);
    if (waiters == null) return;
    for (final w in waiters) {
      if (!w.isCompleted) w.complete();
    }
  }

  /// Hands [error] to whoever waits for [writeId]; true when somebody did.
  bool _failWaiters(String writeId, Object error) {
    final waiters = _waiters.remove(writeId);
    if (waiters == null || waiters.isEmpty) return false;
    for (final w in waiters) {
      if (!w.isCompleted) w.completeError(error);
    }
    return true;
  }

  void _resolveAllWaiters() {
    for (final id in List.of(_waiters.keys)) {
      _resolveWaiters(id);
    }
  }

  /// Callers of writes nobody is sending right now stop waiting.
  void _resolveIdleWaiters() {
    for (final id in List.of(_waiters.keys)) {
      if (!_inFlight.containsKey(id)) _resolveWaiters(id);
    }
  }

  /// The connection is back: every waiting write is due now (held-back
  /// deletes keep their time).
  Future<void> retryAll() async {
    if (!_loaded) await ready;
    for (var i = 0; i < _writes.length; i++) {
      _writes[i] = _writes[i]._copy(clearNextAttempt: true);
    }
    _retryEpoch++;
    await processDue();
  }

  /// Sends the waiting writes of [listId] now and waits for them, at most
  /// [timeout] ("Einkauf abschließen" reads the server's state next).
  /// Held deletes are not waited for. Returns whether nothing of the list
  /// is left waiting.
  Future<bool> flush(
    String listId, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    if (!_loaded) await ready;
    bool waits() => _writes.any(
      (w) =>
          w.listId == listId &&
          _mine(w) &&
          !(w.notBefore != null && w.notBefore!.isAfter(_now())),
    );
    if (!waits()) return true;
    if (_suspended || !_isOnline()) return false;
    for (var i = 0; i < _writes.length; i++) {
      if (_writes[i].listId == listId) {
        _writes[i] = _writes[i]._copy(clearNextAttempt: true);
      }
    }

    Future<void> drain() async {
      while (waits() && !_disposed && !_suspended && _isOnline()) {
        final started = await processDue();
        // A try failed (it waits for its backoff now): give up here.
        if (_writes.any((w) => w.listId == listId && w.nextAttemptAt != null)) {
          return;
        }
        if (started == 0) {
          // Nothing could start. Wait for a send on its way (all slots
          // full) or give up: what is left waits behind something that is
          // not due (a held delete, another account, a backoff elsewhere).
          final sending = [for (final c in _inFlight.values) c.future];
          if (sending.isEmpty) return;
          await Future.any(sending);
        }
        // Let timers (and this flush's own time limit) run between rounds.
        await Future<void>.delayed(Duration.zero);
      }
    }

    try {
      await drain().timeout(timeout);
    } on TimeoutException {
      return false;
    }
    return !waits();
  }

  /// Plans the next pass: only for the first write of each row of the
  /// current account (a write behind it can never go first, so planning
  /// for it would just spin), at the later of its backoff and hold.
  void _schedule({bool offline = false}) {
    _timer?.cancel();
    _timer = null;
    if (_disposed || _suspended) return;
    // Full: the next answer plans again.
    if (_inFlight.length >= maxParallelSends) return;
    final firsts = <String, ItemWrite>{};
    for (final w in _writes) {
      firsts.putIfAbsent(_rowKey(w), () => w);
    }
    // A row being sent continues when its answer is in.
    final mine = [
      for (final w in firsts.values)
        if (_mine(w) && !_inFlight.containsKey(w.id)) w,
    ];
    if (mine.isEmpty) return;
    if (offline) {
      // In case the "offline" report is stale.
      _timer = _timerFactory(maxDelay, () => unawaited(processDue()));
      return;
    }
    DateTime? next;
    for (final w in mine) {
      var at = w.nextAttemptAt ?? _now();
      final notBefore = w.notBefore;
      if (notBefore != null && notBefore.isAfter(at)) at = notBefore;
      if (next == null || at.isBefore(next)) next = at;
    }
    var delay = next!.difference(_now());
    if (delay.isNegative) delay = Duration.zero;
    _timer = _timerFactory(delay, () => unawaited(processDue()));
  }

  void _emit(ItemWriteEvent event) {
    if (!_events.isClosed) _events.add(event);
  }

  /// Sign-in changed to [userId]. Signed out (null): the entries in memory
  /// are forgotten and nothing is stored any more, so a deliberate sign-out
  /// that removed them from the device (Konzept 18 §7.2) does not bring
  /// them back; after a sign-out nobody asked for they are still stored.
  /// Signed in (also straight from another account): that account's stored
  /// writes are read and sent; the other account's stay in its own key
  /// until it signs in again.
  Future<void> accountChanged(String? userId) async {
    if (_disposed) return;
    if (userId == null) {
      _suspended = true;
      _timer?.cancel();
      _timer = null;
      _writes.clear();
      _resolveAllWaiters();
      return;
    }
    if (!_suspended && _loaded && userId == _loadedFor) return;
    _suspended = false;
    _loaded = false;
    _writes.clear();
    _resolveAllWaiters();
    _loadedFor = userId;
    ready = _load();
    await ready;
    await processDue();
  }

  Future<void> _load() async {
    try {
      await _read();
    } finally {
      _loaded = true;
    }
  }

  Future<void> _read() async {
    final loader = _prefsLoader;
    if (loader == null) return;
    try {
      _prefs ??= await loader();
    } catch (e) {
      debugPrint(
        '⚠️ [ITEM_QUEUE] No device storage, queue lives in memory only: '
        '${e.runtimeType}',
      );
      return;
    }
    final raw = _prefs?.getString(storageKeyFor(_loadedFor));
    if (raw == null) return;
    try {
      final cutoff = _now().subtract(maxAge);
      final stored = [
        for (final json in jsonDecode(raw) as List)
          ItemWrite.fromJson(Map<String, dynamic>.from(json as Map)),
      ];
      final fresh = stored.where((w) => w.createdAt.isAfter(cutoff)).toList();
      if (fresh.length < stored.length) {
        debugPrint(
          '⚠️ [ITEM_QUEUE] Dropped ${stored.length - fresh.length} writes '
          'older than ${maxAge.inDays} days',
        );
      }
      _writes.insertAll(0, fresh);
      if (fresh.isNotEmpty) {
        debugPrint('🔵 [ITEM_QUEUE] ${fresh.length} waiting writes loaded');
      }
    } catch (e) {
      debugPrint(
        '❌ [ITEM_QUEUE] Stored queue unreadable, starting empty: '
        '${e.runtimeType}',
      );
    }
  }

  /// Stores the writes of [_loadedFor] under its key. Calls coalesce (a
  /// burst of taps is one or two stores, not one per tap); the returned
  /// future completes once a store that includes this call's state is done.
  Future<void> _persist() {
    if (_disposed || _suspended || _prefs == null) return Future<void>.value();
    final number = ++_storeRequested;
    final done = Completer<void>();
    _storeWaiters.add((number, done));
    _storing ??= _storeLoop();
    return done.future;
  }

  Future<void> _storeLoop() async {
    // [_storing] is set before this loop can end.
    await Future<void>.value();
    try {
      while (_storeDone < _storeRequested && !_disposed && !_suspended) {
        // Everything merged up to this number is in the JSON below.
        final number = _storeRequested;
        final prefs = _prefs;
        if (prefs == null) break;
        final key = storageKeyFor(_loadedFor);
        try {
          if (_writes.isEmpty) {
            await prefs.remove(key);
          } else {
            await prefs.setString(
              key,
              jsonEncode([for (final w in _writes) w.toJson()]),
            );
          }
        } catch (e) {
          debugPrint('⚠️ [ITEM_QUEUE] Queue not stored: ${e.runtimeType}');
        }
        _storeDone = number;
        _completeStores((n) => n <= number);
      }
    } finally {
      _storing = null;
      // Disposed or signed out meanwhile: nobody waits for a store forever.
      if (_disposed || _suspended) _completeStores((_) => true);
    }
  }

  void _completeStores(bool Function(int number) which) {
    _storeWaiters.removeWhere((entry) {
      if (!which(entry.$1)) return false;
      if (!entry.$2.isCompleted) entry.$2.complete();
      return true;
    });
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _resolveAllWaiters();
    _events.close();
  }
}
