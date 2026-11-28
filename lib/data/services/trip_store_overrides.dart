import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shoply/data/models/shopping_history.dart';

/// "Markt ändern" (V5) on a server without the trip's market columns
/// (`store_chain`, `store_source` and `set_trip_store` come with the
/// migration `b_trip_checkout`, which is not applied). The items' retailer
/// cannot be changed either (no UPDATE policy on `shopping_history_items`),
/// so the choice is kept on this device, per account: trip id → chain id,
/// or null for "Kein Markt". Applied whenever trips are read; written only
/// when the server lacks the feature, dropped once the server saved it, and
/// ignored (and dropped) as soon as a read trip carries a market the server
/// keeps (`store_source` set, migration applied), so it never masks a later
/// change by another member. Other members and other devices keep seeing
/// the market of the items.
class TripStoreOverrides {
  TripStoreOverrides({Future<SharedPreferences> Function()? prefs})
    : _prefs = prefs ?? SharedPreferences.getInstance;

  final Future<SharedPreferences> Function() _prefs;

  /// The newest choices kept; older ones fall out.
  static const int maxEntries = 300;

  static String key(String userId) => 'trip_store_override_v1_$userId';

  /// Keeps [chainId] (null: "Kein Markt") as the market of [tripId].
  Future<void> set(String userId, String tripId, String? chainId) async {
    final prefs = await _prefs();
    final all = _read(prefs, userId)..remove(tripId);
    all[tripId] = chainId;
    final kept = all.length <= maxEntries
        ? all
        : Map.fromEntries(all.entries.skip(all.length - maxEntries));
    await prefs.setString(key(userId), jsonEncode(kept));
  }

  /// Forgets the choice for [tripId] (the server has it now).
  Future<void> clear(String userId, String tripId) async {
    final prefs = await _prefs();
    final all = _read(prefs, userId);
    if (!all.containsKey(tripId)) return;
    all.remove(tripId);
    await _write(prefs, userId, all);
  }

  Future<void> _write(
    SharedPreferences prefs,
    String userId,
    Map<String, String?> all,
  ) => all.isEmpty
      ? prefs.remove(key(userId))
      : prefs.setString(key(userId), jsonEncode(all));

  /// [trips] with the market [userId] chose on this device. A trip whose
  /// market the server keeps (`storeSource` read from the server) wins, and
  /// its device choice is dropped. Never throws: without readable choices
  /// the trips come back as they are.
  Future<List<ShoppingHistory>> apply(
    String? userId,
    List<ShoppingHistory> trips,
  ) async {
    if (userId == null || trips.isEmpty) return trips;
    try {
      final prefs = await _prefs();
      final all = _read(prefs, userId);
      if (all.isEmpty) return trips;
      final stale = {
        for (final trip in trips)
          if (all.containsKey(trip.id) && trip.storeSource != null) trip.id,
      };
      if (stale.isNotEmpty) {
        all.removeWhere((id, _) => stale.contains(id));
        await _write(prefs, userId, all);
      }
      return [
        for (final trip in trips)
          if (!all.containsKey(trip.id))
            trip
          else if (all[trip.id] case final chain?)
            trip.copyWith(storeChainId: chain)
          else
            trip.copyWith(clearStore: true),
      ];
    } catch (e) {
      debugPrint('⚠️ [HISTORY] Market choices unreadable: ${e.runtimeType}');
      return trips;
    }
  }

  Map<String, String?> _read(SharedPreferences prefs, String userId) {
    final raw = prefs.getString(key(userId));
    if (raw == null) return {};
    try {
      return {
        for (final MapEntry(key: id, value: chain)
            in (jsonDecode(raw) as Map).entries)
          if (id is String && (chain == null || chain is String))
            id: chain as String?,
      };
    } catch (e) {
      debugPrint('⚠️ [HISTORY] Market choices unreadable: ${e.runtimeType}');
      return {};
    }
  }
}
