import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shoply/data/models/shopping_item_model.dart';
import 'package:shoply/data/models/trip_checkout.dart';
import 'package:shoply/data/services/trip_outbox.dart';

TripOutboxEntry entry(String n, {int attempts = 0}) => TripOutboxEntry(
  localId: 'local-$n',
  tripId: 'trip-$n',
  createdAt: DateTime.utc(2026, 11, 27, 9, 30),
  attempts: attempts,
  request: CheckoutRequest(
    listId: 'l1',
    listName: 'Wocheneinkauf',
    checkedItems: [
      ShoppingItemModel(
        id: 'a',
        listId: 'l1',
        name: 'Milch',
        quantity: 2,
        unit: 'l',
        categoryId: 'dairy',
        isChecked: true,
        createdAt: DateTime.utc(2026, 11, 27),
        updatedAt: DateTime.utc(2026, 11, 27),
        price: 1.19,
        priceOldValue: 1.49,
        priceRetailer: 'Lidl',
      ),
    ],
    chainId: 'lidl',
    storeSource: TripStoreSource.learned,
    totalCostCents: 4280,
    splitPlanned: true,
    notifyUserIds: const ['lena'],
    actorName: 'Mama',
  ),
);

void main() {
  late SharedPreferences prefs;
  late TripOutbox outbox;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    outbox = TripOutbox(prefs);
  });

  test('keeps every field of the checkout across a restart', () async {
    await outbox.put('me', entry('1', attempts: 3));

    final restored = TripOutbox(prefs).read('me').single;
    expect(restored.localId, 'local-1');
    expect(restored.tripId, 'trip-1');
    expect(restored.attempts, 3);
    expect(
      restored.createdAt.isAtSameMomentAs(DateTime.utc(2026, 11, 27, 9, 30)),
      isTrue,
    );
    expect(restored.createdAt.isUtc, isFalse, reason: 'shown in local time');
    final r = restored.request;
    expect(r.listId, 'l1');
    expect(r.listName, 'Wocheneinkauf');
    expect(r.chainId, 'lidl');
    expect(r.storeSource, TripStoreSource.learned);
    expect(r.totalCostCents, 4280);
    expect(r.splitPlanned, isTrue);
    expect(r.notifyUserIds, ['lena']);
    expect(r.actorName, 'Mama');
    final item = r.checkedItems.single;
    expect(item.id, 'a');
    expect(item.name, 'Milch');
    expect(item.quantity, 2);
    expect(item.unit, 'l');
    expect(item.categoryId, 'dairy');
    expect(item.isChecked, isTrue);
    expect(item.price, 1.19);
    expect(item.priceOldValue, 1.49);
    expect(item.priceRetailer, 'Lidl');
  });

  test('one key per account, versioned', () async {
    await outbox.put('me', entry('1'));
    await outbox.put('lena', entry('2'));
    expect(TripOutbox.key('me'), 'trip_outbox_v1_me');
    expect(prefs.getString('trip_outbox_v1_me'), isNotNull);
    expect(outbox.read('me').map((e) => e.localId), ['local-1']);
    expect(outbox.read('lena').map((e) => e.localId), ['local-2']);
    expect(outbox.read('tom'), isEmpty);
  });

  test('put replaces the entry of the same trip, remove takes it out', () async {
    await outbox.put('me', entry('1'));
    await outbox.put('me', entry('2'));
    await outbox.put('me', entry('1', attempts: 1));
    expect(
      [for (final e in outbox.read('me')) (e.localId, e.attempts)],
      [('local-1', 1), ('local-2', 0)],
      reason: 'oldest first, the place stays',
    );

    await outbox.remove('me', 'local-1');
    expect(outbox.read('me').map((e) => e.localId), ['local-2']);
    await outbox.remove('me', 'local-2');
    expect(prefs.getString(TripOutbox.key('me')), isNull);
  });

  test('an unreadable store reads as empty, a broken entry is skipped', () async {
    await prefs.setString(TripOutbox.key('me'), 'not json');
    expect(outbox.read('me'), isEmpty);

    await prefs.setString(
      TripOutbox.key('me'),
      '[{"local":"local-x"},${_json(entry('1'))}]',
    );
    expect(outbox.read('me').map((e) => e.localId), ['local-1']);
  });

  test('backoff: 2, 4, 8, 16, 30 s, then every 60 s', () {
    expect(
      [for (var i = 1; i <= 8; i++) TripOutbox.delayAfterAttempt(i).inSeconds],
      [2, 4, 8, 16, 30, 60, 60, 60],
    );
    expect(TripOutbox.delayAfterAttempt(0), Duration.zero);
  });
}

String _json(TripOutboxEntry e) => TripOutbox.encodeEntry(e);
