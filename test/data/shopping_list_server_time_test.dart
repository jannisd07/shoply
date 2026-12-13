import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/data/models/shopping_item_model.dart';
import 'package:shoply/data/models/shopping_list_model.dart';

/// `shopping_lists` stores `timestamp` without a zone, filled with UTC by
/// `now()`. Read as local time, a list made a minute ago said "vor 1 Std."
/// in Germany (G11, Simulator 13.12.2026).
void main() {
  String noZone(DateTime utc) => utc.toIso8601String().replaceAll('Z', '');

  Map<String, dynamic> row(String createdAt, String updatedAt) => {
    'id': 'l1',
    'name': 'Avo-Test',
    'owner_id': 'u1',
    'created_at': createdAt,
    'updated_at': updatedAt,
  };

  test('text without an offset is UTC', () {
    final t = ShoppingListModel.serverTime('2026-12-13T03:00:12.123456');
    expect(t.isUtc, isFalse);
    expect(
      t.isAtSameMomentAs(DateTime.utc(2026, 12, 13, 3, 0, 12, 123, 456)),
      isTrue,
    );
  });

  test('text with an offset keeps it', () {
    final z = ShoppingListModel.serverTime('2026-12-13T03:00:00Z');
    final plus = ShoppingListModel.serverTime('2026-12-13T04:00:00+01:00');
    final space = ShoppingListModel.serverTime('2026-12-13 03:00:00+00');
    final expected = DateTime.utc(2026, 12, 13, 3);
    expect(z.isAtSameMomentAs(expected), isTrue);
    expect(plus.isAtSameMomentAs(expected), isTrue);
    expect(space.isAtSameMomentAs(expected), isTrue);
  });

  test('a list the server just made is not an hour old', () {
    final nowUtc = DateTime.now().toUtc();
    final list = ShoppingListModel.fromJson(
      row(noZone(nowUtc), noZone(nowUtc)),
    );
    expect(DateTime.now().difference(list.updatedAt).inMinutes, 0);
    expect(DateTime.now().difference(list.createdAt).inMinutes, 0);
  });

  test('the offline cache gives back the same moment', () {
    final server = ShoppingListModel.fromJson(
      row('2026-12-13T03:00:00.5', '2026-12-13T03:05:00'),
    );
    final cached = ShoppingListModel.fromJson(server.toJson());
    expect(cached.createdAt.isAtSameMomentAs(server.createdAt), isTrue);
    expect(cached.updatedAt.isAtSameMomentAs(server.updatedAt), isTrue);
  });

  test('an item added at 4:01 says 4:01, not 3:01', () {
    final nowUtc = DateTime.now().toUtc();
    final item = ShoppingItemModel.fromJson({
      'id': 'i1',
      'list_id': 'l1',
      'name': 'Brot',
      'created_at': noZone(nowUtc),
      'updated_at': noZone(nowUtc),
    });
    expect(DateTime.now().difference(item.createdAt).inMinutes, 0);
    // Cache and restoreItem send the same moment back (UTC with "Z").
    final again = ShoppingItemModel.fromJson(item.toJson());
    expect(again.createdAt.isAtSameMomentAs(item.createdAt), isTrue);
    expect(item.toJson()['created_at'], endsWith('Z'));
  });
}
