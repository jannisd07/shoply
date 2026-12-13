import 'package:shoply/data/models/shopping_item_model.dart';

/// The kind of a Realtime row event, without the Supabase types.
enum EchoEventType { insert, update, delete, other }

/// Recognises Realtime events that only echo a row this device just wrote
/// through [ItemRepository] and whose saved row the caller already has.
///
/// Remembers, per item id, the last rows the server returned for own writes
/// (at most [maxPerItem]) and own deletes, each for [ttl]. When in doubt an
/// event is never an echo: the list then reloads as before, which is always
/// correct, only slower.
class RealtimeEchoFilter {
  RealtimeEchoFilter({
    this.ttl = const Duration(seconds: 30),
    this.maxPerItem = 4,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final Duration ttl;
  final int maxPerItem;
  final DateTime Function() _clock;

  final Map<String, List<_Remembered>> _rows = {};
  final Map<String, DateTime> _deletes = {};

  /// Remembers [row] as written by this device. An own delete of the same
  /// id remembered before is over (the row is back, "Widerrufen"): a later
  /// delete event of that id is someone else's, unless it is remembered
  /// again. Its own echo, if still on the way, then only reloads once.
  void rememberRow(ShoppingItemModel row) {
    final now = _clock();
    _purge(now);
    _deletes.remove(row.id);
    final rows = _rows.putIfAbsent(row.id, () => []);
    rows.add(_Remembered(row, now));
    while (rows.length > maxPerItem) {
      rows.removeAt(0);
    }
  }

  /// Remembers that this device deleted the row [id].
  void rememberDelete(String id) {
    final now = _clock();
    _purge(now);
    _deletes[id] = now;
  }

  /// Whether this event is the echo of a remembered own write. A matching
  /// entry is used up, so a second identical event counts as foreign.
  bool isEcho(
    EchoEventType type,
    Map<String, dynamic> newRecord,
    Map<String, dynamic> oldRecord,
  ) {
    _purge(_clock());
    switch (type) {
      case EchoEventType.insert:
      case EchoEventType.update:
        final ShoppingItemModel row;
        try {
          row = ShoppingItemModel.fromJson(newRecord);
        } catch (_) {
          _forget(newRecord['id']);
          return false;
        }
        final remembered = _rows[row.id];
        final index = remembered?.indexWhere((r) => sameRow(r.row, row)) ?? -1;
        if (index < 0) {
          _forget(row.id);
          return false;
        }
        remembered!.removeAt(index);
        if (remembered.isEmpty) _rows.remove(row.id);
        return true;
      case EchoEventType.delete:
        final id = oldRecord['id'];
        if (id is String && _deletes.remove(id) != null) {
          _rows.remove(id);
          return true;
        }
        _forget(id);
        return false;
      case EchoEventType.other:
        return false;
    }
  }

  /// Field-by-field equality of two rows. Equatable's `==` compares
  /// DateTimes with `==`, which also compares `isUtc`; the same instant can
  /// come as `+00:00` from PostgREST and differently from Realtime, so dates
  /// are compared as instants. Numbers already arrive as num on both paths
  /// (realtime_client converts numeric/int columns).
  static bool sameRow(ShoppingItemModel a, ShoppingItemModel b) {
    final pa = a.props;
    final pb = b.props;
    if (pa.length != pb.length) return false;
    for (var i = 0; i < pa.length; i++) {
      final x = pa[i];
      final y = pb[i];
      if (x is DateTime && y is DateTime) {
        if (!x.isAtSameMomentAs(y)) return false;
      } else if (x != y) {
        return false;
      }
    }
    return true;
  }

  /// A foreign change of [id]: what is remembered for it is outdated (its
  /// echo, delivered in commit order, can no longer come).
  void _forget(Object? id) {
    if (id is! String) return;
    _rows.remove(id);
    _deletes.remove(id);
  }

  void _purge(DateTime now) {
    _rows.removeWhere((_, rows) {
      rows.removeWhere((r) => now.difference(r.at) >= ttl);
      return rows.isEmpty;
    });
    _deletes.removeWhere((_, at) => now.difference(at) >= ttl);
  }
}

class _Remembered {
  _Remembered(this.row, this.at);

  final ShoppingItemModel row;
  final DateTime at;
}
