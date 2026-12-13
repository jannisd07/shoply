import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/data/models/shopping_item_model.dart';
import 'package:shoply/data/repositories/realtime_echo_filter.dart';

/// A row as PostgREST returns it after `.select()`.
Map<String, dynamic> _restRow({
  String id = 'i1',
  bool checked = true,
  double quantity = 2,
}) => {
  'id': id,
  'list_id': 'l1',
  'name': 'Milch',
  'quantity': quantity,
  'unit': null,
  'category': 'dairy',
  'category_id': 'dairy',
  'language': 'de',
  'notes': null,
  'is_checked': checked,
  'is_diet_warning': false,
  'barcode': null,
  'added_by': 'u1',
  'order_index': 3,
  'created_at': '2026-12-13T09:00:00.123456+00:00',
  'checked_at': checked ? '2026-12-13T10:15:30.5+00:00' : null,
  'updated_at': '2026-12-13T10:15:30.654321+00:00',
  'price': 1.29,
  'price_currency': 'EUR',
  'price_retailer': null,
  'price_unit': null,
  'price_updated_at': null,
  'price_old_value': null,
};

const _none = <String, dynamic>{};

void main() {
  late DateTime now;
  late RealtimeEchoFilter filter;

  setUp(() {
    now = DateTime(2026, 12, 13, 10);
    filter = RealtimeEchoFilter(clock: () => now);
  });

  test('echo of an own update is recognised once', () {
    filter.rememberRow(ShoppingItemModel.fromJson(_restRow()));

    expect(filter.isEcho(EchoEventType.update, _restRow(), _none), isTrue);
    // Used up: the same row again is not taken for an echo.
    expect(filter.isEcho(EchoEventType.update, _restRow(), _none), isFalse);
  });

  test('a foreign change of the same row is no echo', () {
    filter.rememberRow(ShoppingItemModel.fromJson(_restRow()));

    final foreign = _restRow(quantity: 3);
    expect(filter.isEcho(EchoEventType.update, foreign, _none), isFalse);
  });

  test('a foreign change drops what was remembered for that row', () {
    filter.rememberRow(ShoppingItemModel.fromJson(_restRow()));

    filter.isEcho(EchoEventType.update, _restRow(quantity: 5), _none);
    expect(filter.isEcho(EchoEventType.update, _restRow(), _none), isFalse);
  });

  test('two own writes of a row: each echo is used once', () {
    filter
      ..rememberRow(ShoppingItemModel.fromJson(_restRow()))
      ..rememberRow(ShoppingItemModel.fromJson(_restRow(checked: false)));

    expect(filter.isEcho(EchoEventType.update, _restRow(), _none), isTrue);
    expect(
      filter.isEcho(EchoEventType.update, _restRow(checked: false), _none),
      isTrue,
    );
    expect(filter.isEcho(EchoEventType.update, _restRow(), _none), isFalse);
  });

  test('insert echo', () {
    filter.rememberRow(ShoppingItemModel.fromJson(_restRow(checked: false)));
    expect(
      filter.isEcho(EchoEventType.insert, _restRow(checked: false), _none),
      isTrue,
    );
  });

  test('remembered rows expire', () {
    filter.rememberRow(ShoppingItemModel.fromJson(_restRow()));
    now = now.add(const Duration(seconds: 31));
    expect(filter.isEcho(EchoEventType.update, _restRow(), _none), isFalse);
  });

  test('delete echo by id, once, and expiring', () {
    filter.rememberDelete('i1');
    expect(filter.isEcho(EchoEventType.delete, _none, {'id': 'i1'}), isTrue);
    expect(filter.isEcho(EchoEventType.delete, _none, {'id': 'i1'}), isFalse);

    filter.rememberDelete('i2');
    expect(filter.isEcho(EchoEventType.delete, _none, {'id': 'i3'}), isFalse);
    now = now.add(const Duration(seconds: 30));
    expect(filter.isEcho(EchoEventType.delete, _none, {'id': 'i2'}), isFalse);
  });

  test('delete, undo, then a foreign delete: not swallowed (G10)', () {
    // My delete's echo came before the answer (counted as foreign) ...
    expect(filter.isEcho(EchoEventType.delete, _none, {'id': 'i1'}), isFalse);
    filter.rememberDelete('i1');
    // ... then "Widerrufen" puts the row back with the same id.
    filter.rememberRow(ShoppingItemModel.fromJson(_restRow()));
    expect(filter.isEcho(EchoEventType.insert, _restRow(), _none), isTrue);
    // A partner deletes it within the 30 s.
    expect(filter.isEcho(EchoEventType.delete, _none, {'id': 'i1'}), isFalse);
  });

  test('restore before the delete echo: reloads, swallows nothing', () {
    filter
      ..rememberDelete('i1')
      ..rememberRow(ShoppingItemModel.fromJson(_restRow()));
    // Rare and safe: both echoes count as foreign (one reload too many).
    expect(filter.isEcho(EchoEventType.delete, _none, {'id': 'i1'}), isFalse);
    expect(filter.isEcho(EchoEventType.insert, _restRow(), _none), isFalse);
  });

  test('update then delete of a row: both echoes recognised', () {
    filter
      ..rememberRow(ShoppingItemModel.fromJson(_restRow()))
      ..rememberDelete('i1');
    expect(filter.isEcho(EchoEventType.update, _restRow(), _none), isTrue);
    expect(filter.isEcho(EchoEventType.delete, _none, {'id': 'i1'}), isTrue);
  });

  test('delete without an id (RLS-trimmed old record) is no echo', () {
    filter.rememberDelete('i1');
    expect(filter.isEcho(EchoEventType.delete, _none, _none), isFalse);
  });

  test('a broken payload is no echo and does not throw', () {
    filter.rememberRow(ShoppingItemModel.fromJson(_restRow()));
    final broken = {..._restRow(), 'created_at': 'not a date'};
    expect(filter.isEcho(EchoEventType.update, broken, _none), isFalse);
    expect(filter.isEcho(EchoEventType.update, _none, _none), isFalse);
    expect(filter.isEcho(EchoEventType.other, _restRow(), _none), isFalse);
  });

  test('realtime timestamps in another format still match', () {
    filter.rememberRow(ShoppingItemModel.fromJson(_restRow()));
    // Postgres text output: space separator, short offset, trailing zeros;
    // int and numeric columns as realtime_client converts them.
    final realtime = {
      ..._restRow(),
      'quantity': 2,
      'created_at': '2026-12-13 09:00:00.123456+00',
      'checked_at': '2026-12-13 11:15:30.500000+01:00',
      'updated_at': '2026-12-13T10:15:30.654321Z',
    };
    expect(filter.isEcho(EchoEventType.update, realtime, _none), isTrue);
  });

  test('sameRow compares instants, not the UTC flag', () {
    final a = ShoppingItemModel.fromJson(_restRow());
    final b = a.copyWith(updatedAt: a.updatedAt.toLocal());
    // Equatable's == also compares isUtc, which is why sameRow exists.
    expect(a == b, isFalse);
    expect(RealtimeEchoFilter.sameRow(a, b), isTrue);
    expect(
      RealtimeEchoFilter.sameRow(
        a,
        a.copyWith(updatedAt: a.updatedAt.add(const Duration(microseconds: 1))),
      ),
      isFalse,
    );
  });

  test('keeps at most maxPerItem rows per item', () {
    final small = RealtimeEchoFilter(maxPerItem: 2, clock: () => now);
    small
      ..rememberRow(ShoppingItemModel.fromJson(_restRow(quantity: 1)))
      ..rememberRow(ShoppingItemModel.fromJson(_restRow(quantity: 2)))
      ..rememberRow(ShoppingItemModel.fromJson(_restRow(quantity: 3)));
    expect(
      small.isEcho(EchoEventType.update, _restRow(quantity: 3), _none),
      isTrue,
    );
    expect(
      small.isEcho(EchoEventType.update, _restRow(quantity: 2), _none),
      isTrue,
    );
    expect(
      small.isEcho(EchoEventType.update, _restRow(quantity: 1), _none),
      isFalse,
    );
  });
}
