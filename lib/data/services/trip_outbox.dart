import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shoply/data/models/shopping_item_model.dart';
import 'package:shoply/data/models/trip_checkout.dart';

/// Starts the timer of the next automatic retry; `Timer.new` in the app,
/// a recording fake in tests.
typedef TripRetryTimer =
    Timer Function(Duration delay, void Function() callback);

/// One "Einkauf speichern" the server has not confirmed yet (A-V22): what
/// V1 sent, kept on the device until the server saved or refused it.
@immutable
class TripOutboxEntry {
  const TripOutboxEntry({
    required this.localId,
    required this.tripId,
    required this.request,
    required this.createdAt,
    this.attempts = 0,
  });

  /// Id of the history row while it is not saved (`local-…`).
  final String localId;

  /// Client-made uuid the fallback insert writes as `shopping_history.id`,
  /// so a retry after a lost answer finds the trip instead of saving it a
  /// second time.
  final String tripId;
  final CheckoutRequest request;

  /// When "Einkauf speichern" was tapped (the row's time).
  final DateTime createdAt;

  /// Failed send attempts so far (backoff).
  final int attempts;

  /// The same trip (ids, time, attempts) with what V1 sends now.
  TripOutboxEntry withRequest(CheckoutRequest next) => TripOutboxEntry(
    localId: localId,
    tripId: tripId,
    request: next,
    createdAt: createdAt,
    attempts: attempts,
  );

  TripOutboxEntry withAttempt() => TripOutboxEntry(
    localId: localId,
    tripId: tripId,
    request: request,
    createdAt: createdAt,
    attempts: attempts + 1,
  );

  Map<String, dynamic> toJson() => {
    'local': localId,
    'trip': tripId,
    'at': createdAt.toUtc().toIso8601String(),
    'attempts': attempts,
    'list': request.listId,
    'list_name': request.listName,
    'items': [for (final item in request.checkedItems) item.toJson()],
    'chain': request.chainId,
    'source': request.storeSource?.name,
    'cents': request.totalCostCents,
    'split': request.splitPlanned,
    'notify': request.notifyUserIds,
    'actor': request.actorName,
  };

  factory TripOutboxEntry.fromJson(Map<String, dynamic> json) =>
      TripOutboxEntry(
        localId: json['local'] as String,
        tripId: json['trip'] as String,
        createdAt: DateTime.parse(json['at'] as String).toLocal(),
        attempts: (json['attempts'] as num?)?.toInt() ?? 0,
        request: CheckoutRequest(
          listId: json['list'] as String,
          listName: json['list_name'] as String,
          checkedItems: [
            for (final item in json['items'] as List)
              ShoppingItemModel.fromJson(
                Map<String, dynamic>.from(item as Map),
              ),
          ],
          chainId: json['chain'] as String?,
          storeSource: TripStoreSource.values.asNameMap()[json['source']],
          totalCostCents: (json['cents'] as num?)?.toInt(),
          splitPlanned: json['split'] as bool? ?? false,
          notifyUserIds: [
            for (final id in json['notify'] as List? ?? const []) id as String,
          ],
          actorName: json['actor'] as String?,
        ),
      );
}

/// The device's list of trips waiting for the server, one key per account
/// (A-V22). Without it a trip saved offline lived only in memory: closing
/// the app lost the trip, its amount, market and split, while the items
/// stayed checked. Modelled on `CalorieWriteQueue` (per-account key,
/// backoff capped at 60 s), stored as JSON in SharedPreferences. Signing
/// out deletes it with every account-bound key, after the warning about
/// unsent changes that counts its entries (`countPendingChanges`, F3 I2).
class TripOutbox {
  const TripOutbox(this._prefs);

  final SharedPreferences _prefs;

  static const List<int> _backoffSeconds = [2, 4, 8, 16, 30];

  /// The longest wait between two automatic tries.
  static const Duration maxDelay = Duration(seconds: 60);

  /// Bump the version whenever [TripOutboxEntry.toJson] or a model it
  /// stores (`ShoppingItemModel.toJson`) changes in a way the old JSON no
  /// longer reads: [read] skips entries that do not parse, and the next
  /// [put] or [remove] would drop them for good. Read the old key once
  /// when bumping, so waiting trips move over.
  static String key(String userId) => 'trip_outbox_v1_$userId';

  /// Wait after the [attempts]-th failed try: 2, 4, 8, 16, 30 s, then 60 s.
  static Duration delayAfterAttempt(int attempts) {
    if (attempts < 1) return Duration.zero;
    if (attempts > _backoffSeconds.length) return maxDelay;
    return Duration(seconds: _backoffSeconds[attempts - 1]);
  }

  /// One entry as stored.
  @visibleForTesting
  static String encodeEntry(TripOutboxEntry entry) => jsonEncode(entry.toJson());

  /// The waiting trips of [userId], oldest first. An unreadable store reads
  /// as empty, an unreadable entry is left out.
  List<TripOutboxEntry> read(String userId) {
    final String? raw;
    final List<Object?> list;
    try {
      raw = _prefs.getString(key(userId));
      if (raw == null) return const [];
      list = jsonDecode(raw) as List;
    } catch (e) {
      debugPrint('⚠️ [TRIP] Outbox unreadable: ${e.runtimeType}');
      return const [];
    }
    // An entry that no longer parses is left out (see [key] before changing
    // the stored model).
    final entries = <TripOutboxEntry>[];
    for (final item in list) {
      try {
        entries.add(
          TripOutboxEntry.fromJson(Map<String, dynamic>.from(item! as Map)),
        );
      } catch (e) {
        debugPrint('⚠️ [TRIP] Outbox entry unreadable: ${e.runtimeType}');
      }
    }
    return entries;
  }

  /// Keeps [entry], in place of an earlier one of the same trip.
  Future<void> put(String userId, TripOutboxEntry entry) {
    final all = read(userId);
    final i = all.indexWhere((e) => e.localId == entry.localId);
    final next = [...all];
    if (i < 0) {
      next.add(entry);
    } else {
      next[i] = entry;
    }
    return _write(userId, next);
  }

  /// Forgets the trip [localId] (saved, refused, undone or deleted).
  Future<void> remove(String userId, String localId) {
    final all = read(userId);
    if (!all.any((e) => e.localId == localId)) return Future.value();
    return _write(userId, [
      for (final e in all)
        if (e.localId != localId) e,
    ]);
  }

  Future<void> _write(String userId, List<TripOutboxEntry> entries) async {
    if (entries.isEmpty) {
      await _prefs.remove(key(userId));
      return;
    }
    await _prefs.setString(
      key(userId),
      jsonEncode([for (final e in entries) e.toJson()]),
    );
  }
}
