import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shoply/data/models/shopping_item_model.dart';
import 'package:shoply/data/repositories/item_repository.dart';
import 'package:shoply/data/services/item_write_queue.dart';
import 'package:shoply/data/services/offline_cache_service.dart';
import 'package:shoply/presentation/state/auth_provider.dart';
import 'package:shoply/presentation/state/items_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final _at = DateTime.utc(2026, 11, 27, 9);

ShoppingItemModel _item(
  String id,
  String listId,
  String name, {
  bool checked = false,
  double quantity = 1,
  String? unit,
  String? notes,
  int? order,
  String addedBy = 'u2',
}) => ShoppingItemModel(
  id: id,
  listId: listId,
  name: name,
  quantity: quantity,
  unit: unit,
  category: 'dairy',
  categoryId: 'dairy',
  notes: notes,
  isChecked: checked,
  orderIndex: order,
  addedBy: addedBy,
  createdAt: _at,
  updatedAt: _at,
);

const _noSignal = SocketException('Failed host lookup');
const _refused = PostgrestException(message: 'denied', code: '42501');

/// A server with rows in memory. [offline] makes every call fail like a
/// phone without signal; [refuse] (or [refuseIds]) makes writes fail like
/// an RLS refusal. Its [addItem] merges like the real one, so a test sees
/// when anything still goes that way.
class _Server extends Fake implements ItemRepository {
  _Server(this.rows);

  final Map<String, ShoppingItemModel> rows;
  bool offline = false;
  bool refuse = false;
  final Set<String> refuseIds = {};
  bool refuseRestore = false;
  bool refuseOwnIds = false;

  /// The next insert is stored, but its answer is lost on the way back.
  bool loseNextInsertAnswer = false;

  /// The next update is stored, but its answer is lost on the way back.
  bool loseNextUpdateAnswer = false;

  /// The next call fails like an expired session.
  Object? nextAuthError;
  String? user = 'u1';
  final calls = <String>[];
  final pushes = <String>[];
  int _ids = 0;

  /// The next update or insert waits for this (a slow answer).
  Future<void>? slow;

  /// Every load waits for this while it is set (a list not loaded yet).
  Future<void>? slowLoad;

  Future<void> _gate(String call, {String? id}) async {
    calls.add(call);
    final wait = slow;
    slow = null;
    if (wait != null) await wait;
    if (offline) throw _noSignal;
    final auth = nextAuthError;
    if (auth != null) {
      nextAuthError = null;
      throw auth;
    }
    if (refuse || (id != null && refuseIds.contains(id))) throw _refused;
  }

  @override
  String? get currentUserId => user;

  @override
  Future<String?> getListName(String listId) async => 'Wocheneinkauf';

  /// How often the list was read ([getListItems]).
  int loads = 0;

  /// The next read takes its snapshot at once but answers only when this
  /// completes (a slow answer while other things happen).
  Completer<void>? holdNextLoad;

  /// The realtime callback of the open list: a partner's change. Echoes of
  /// this device's own writes never come (the repository filters them).
  void Function()? realtime;

  @override
  Future<List<ShoppingItemModel>> getListItems(String listId) async {
    loads++;
    final wait = slowLoad;
    if (wait != null) await wait;
    if (offline) throw _noSignal;
    final snapshot = [
      for (final r in rows.values)
        if (r.listId == listId) r,
    ];
    final hold = holdNextLoad;
    holdNextLoad = null;
    if (hold != null) await hold.future;
    return snapshot;
  }

  @override
  Future<ShoppingItemModel?> getItem(String id) async {
    if (offline) throw _noSignal;
    return rows[id];
  }

  @override
  Future<ShoppingItemModel> updateItem(
    String itemId,
    Map<String, dynamic> updates,
  ) async {
    await _gate('update $itemId $updates', id: itemId);
    final row = rows[itemId];
    if (row == null) {
      throw const PostgrestException(message: 'no row', code: 'PGRST116');
    }
    final saved = rows[itemId] = ShoppingItemModel.fromJson({
      ...row.toJson(),
      ...updates,
    });
    if (loseNextUpdateAnswer) {
      loseNextUpdateAnswer = false;
      throw _noSignal;
    }
    return saved;
  }

  @override
  Future<PriceChangeResult> setItemPrice(String itemId, ItemPrice price) async {
    await _gate('price $itemId', id: itemId);
    final saved = rows[itemId] = ShoppingItemModel.fromJson({
      ...rows[itemId]!.toJson(),
      ...price.toColumns(),
    });
    return PriceChangeResult(token: 'p-$itemId', item: saved);
  }

  @override
  Future<void> deleteItem(String itemId) async {
    await _gate('delete $itemId', id: itemId);
    rows.remove(itemId);
  }

  @override
  Future<ShoppingItemModel> restoreItem(ShoppingItemModel item) async {
    await _gate('restore ${item.id}');
    if (refuseRestore) throw _refused;
    return rows[item.id] = item;
  }

  @override
  Future<ShoppingItemModel> insertItem({
    String? id,
    required String listId,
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
  }) async {
    await _gate('insert $name');
    if (id != null && refuseOwnIds) throw _refused;
    if (id != null && rows.containsKey(id)) {
      throw const PostgrestException(message: 'duplicate', code: '23505');
    }
    final rowId = id ?? 'srv-${++_ids}';
    final row = rows[rowId] = _item(
      rowId,
      listId,
      name,
      quantity: quantity,
      unit: unit,
      notes: notes,
      addedBy: user ?? 'u1',
    );
    if (loseNextInsertAnswer) {
      loseNextInsertAnswer = false;
      throw _noSignal;
    }
    return row;
  }

  @override
  Future<ShoppingItemModel> addItem({
    required String listId,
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
  }) async {
    calls.add('merge-add $name');
    final same = rows.values.where(
      (r) => r.listId == listId && !r.isChecked && r.name == name,
    );
    if (same.isNotEmpty) {
      final r = same.first;
      return rows[r.id] = r.copyWith(quantity: r.quantity + quantity);
    }
    final id = 'srv-${++_ids}';
    return rows[id] = _item(id, listId, name, quantity: quantity);
  }

  @override
  void sendItemAddedNotification({
    required String listId,
    required String itemName,
  }) => pushes.add('added $itemName');

  @override
  void sendItemToggledNotification(ShoppingItemModel item) =>
      pushes.add('toggled ${item.name}');

  /// An unfiltered DELETE event of `shopping_items` (only the id), through
  /// the repository's own listener (G12-B).
  void Function(String itemId)? deleteEvent;

  @override
  void subscribeToItemChanges(
    String listId,
    void Function() onUpdate, {
    bool Function(String itemId)? hasItem,
  }) {
    realtime = onUpdate;
    final listener = hasItem == null
        ? null
        : ItemRepository.deleteListener(
            hasItem: hasItem,
            isOwnEcho: (_) => false,
            onUpdate: onUpdate,
          );
    deleteEvent = listener == null
        ? null
        : (id) => listener(
            PostgresChangePayload(
              schema: 'public',
              table: 'shopping_items',
              commitTimestamp: DateTime.now(),
              eventType: PostgresChangeEvent.delete,
              newRecord: const {},
              oldRecord: {'id': id},
              errors: null,
            ),
          );
  }

  @override
  void unsubscribeFromItemChanges(String listId) {
    realtime = null;
    deleteEvent = null;
  }
}

var _lists = 0;

void main() {
  late String listId;
  late _Server server;
  late bool online;
  late ItemWriteQueue queue;

  ItemWriteQueue makeQueue({
    Duration sendTimeout = const Duration(seconds: 15),
  }) => ItemWriteQueue(
    send: (write) => sendItemWrite(server, write),
    onSent: (write, saved) => sendItemPush(server, write, saved),
    prefs: SharedPreferences.getInstance,
    currentUserId: () => server.user,
    isOnline: () => online,
    storageKey: 'items_offline_test',
    sendTimeout: sendTimeout,
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    // The offline cache is a singleton: a new list per test keeps them apart.
    listId = 'offline-${++_lists}';
    server = _Server({
      'm': _item('m', listId, 'Milch', order: 0),
      'b': _item('b', listId, 'Brot', order: 1),
      'e': _item('e', listId, 'Eier', quantity: 6, notes: 'Bio', order: 2),
    });
    online = true;
    queue = makeQueue();
  });

  tearDown(() => queue.dispose());

  Future<ItemsNotifier> notifier() async {
    final n = ItemsNotifier(server, listId, queue: queue);
    addTearDown(() {
      if (n.mounted) n.dispose();
    });
    await pumpEventQueue();
    return n;
  }

  ShoppingItemModel row(ItemsNotifier n, String id) =>
      n.state.value!.firstWhere((i) => i.id == id);

  List<String> ids(ItemsNotifier n) => [for (final i in n.state.value!) i.id];

  Iterable<ShoppingItemModel> named(ItemsNotifier n, String name) =>
      n.state.value!.where((i) => i.name == name);

  group('without a connection', () {
    test('a check-off stays, is not rolled back and goes out later', () async {
      final n = await notifier();
      server.offline = true;

      await n.toggleItemChecked('m', true);
      expect(row(n, 'm').isChecked, isTrue, reason: 'no rollback');
      expect(queue.pendingFor(listId), hasLength(1));

      server.offline = false;
      await queue.retryAll();
      await pumpEventQueue();
      expect(queue.isEmpty, isTrue);
      expect(server.rows['m']!.isChecked, isTrue);
      expect(row(n, 'm').isChecked, isTrue);
    });

    test(
      'a reload or realtime snapshot does not undo a waiting change',
      () async {
        final n = await notifier();
        online = false;
        await n.toggleItemChecked('m', true);
        await n.toggleItemChecked('b', true);
        await n.toggleItemChecked('b', false);
        await n.updateItem('e', {'quantity': 12});
        expect(
          server.calls,
          isEmpty,
          reason: 'known offline: nothing is tried',
        );

        // The server still has the old rows; the snapshot gets them.
        await n.loadItems();
        expect(row(n, 'm').isChecked, isTrue);
        expect(row(n, 'b').isChecked, isFalse);
        expect(row(n, 'e').quantity, 12);

        online = true;
        await queue.retryAll();
        await pumpEventQueue();
        expect(server.rows['m']!.isChecked, isTrue);
        expect(server.rows['e']!.quantity, 12);
        expect(
          server.calls.where((c) => c.startsWith('update b')),
          hasLength(1),
          reason: 'on and off again is one write',
        );
      },
    );

    test(
      'an added item keeps its id from the first frame to the server',
      () async {
        final n = await notifier();
        online = false;
        await n.addItem(name: 'Hafermilch', quantity: 2, autoParse: false);
        final placeholder = named(n, 'Hafermilch').single;
        expect(placeholder.id, isNot(startsWith('pending-')));

        await n.loadItems();
        expect(named(n, 'Hafermilch').single.id, placeholder.id);

        online = true;
        await queue.retryAll();
        await pumpEventQueue();
        expect(named(n, 'Hafermilch').single.id, placeholder.id);
        expect(server.rows[placeholder.id]!.quantity, 2);
        expect(server.pushes, ['added Hafermilch']);
      },
    );

    test('checking off an item that is still waiting to be added', () async {
      final n = await notifier();
      online = false;
      await n.addItem(name: 'Tofu', autoParse: false);
      final id = named(n, 'Tofu').single.id;
      await n.toggleItemChecked(id, true);
      expect(row(n, id).isChecked, isTrue);

      online = true;
      await queue.retryAll();
      await pumpEventQueue();
      expect(server.rows[id]!.isChecked, isTrue);
    });

    test('a delete stays gone after a reload and goes out later', () async {
      final n = await notifier();
      server.offline = true;
      await n.deleteItem('b');
      server.offline = false;
      online = false;
      await n.loadItems();
      expect(ids(n), isNot(contains('b')));

      online = true;
      await queue.retryAll();
      expect(server.rows.containsKey('b'), isFalse);
    });

    test(
      'a waiting change the server refuses later comes back and is reported',
      () async {
        final n = await notifier();
        final rejected = <ItemWriteRejected>[];
        n.rejectedWrites.listen(rejected.add);
        online = false;
        await n.toggleItemChecked('m', true);

        online = true;
        server.refuse = true;
        await queue.retryAll();
        await pumpEventQueue();
        expect(rejected.single.write.itemId, 'm');
        expect(row(n, 'm').isChecked, isFalse, reason: "the server's state");
        expect(queue.isEmpty, isTrue);
      },
    );

    test('waiting changes are stored and sent after a restart', () async {
      final n = await notifier();
      online = false;
      await n.toggleItemChecked('m', true);
      n.dispose();
      queue.dispose();
      final stored = (await SharedPreferences.getInstance()).getString(
        'items_offline_test_u1',
      );
      expect(stored, contains('"m"'));

      online = true;
      queue = makeQueue();
      await queue.processDue();
      expect(server.rows['m']!.isChecked, isTrue);
    });
  });

  group('C2 / I1: adds', () {
    test('an add never merges into a row the person did not see', () async {
      final n = await notifier();
      // Meanwhile a partner put "Milch" on the list too (not shown here yet).
      server.rows['partner'] = _item('partner', listId, 'Hafermilch');
      server.offline = true;
      await n.addItem(name: 'Hafermilch', autoParse: false);
      final mine = named(n, 'Hafermilch').single;
      expect(mine.id, isNot('partner'));
      // Swiped away, the toast ran out.
      final token = n.deleteItemLater(mine.id)!;
      await n.releaseDelete(token);

      server.offline = false;
      await queue.retryAll();
      await pumpEventQueue();
      expect(server.rows['partner']!.quantity, 1, reason: 'untouched');
      expect(server.rows.containsKey(mine.id), isFalse);
      expect(server.calls.where((c) => c.startsWith('merge-add')), isEmpty);
      expect(server.calls.where((c) => c.startsWith('delete')), [
        'delete ${mine.id}',
      ]);
    });

    test('an add that never left the device goes with its delete', () async {
      final n = await notifier();
      online = false;
      await n.addItem(name: 'Tofu', autoParse: false);
      final token = n.deleteItemLater(named(n, 'Tofu').single.id)!;
      await n.releaseDelete(token);
      online = true;
      await queue.retryAll();
      expect(server.calls, isEmpty);
      expect(named(n, 'Tofu'), isEmpty);
    });

    test('a name already open on the list joins that row, as shown', () async {
      final n = await notifier();
      await n.addItem(name: 'milch ', autoParse: false);
      expect(named(n, 'Milch').single.quantity, 2);
      expect(n.state.value, hasLength(3), reason: 'no second row');
      expect(server.rows['m']!.quantity, 2);
      expect(server.pushes, ['added Milch']);
    });

    test('an add whose answer got lost is not added twice (I1)', () async {
      final n = await notifier();
      server.loseNextInsertAnswer = true;
      await n.addItem(name: 'Tofu', autoParse: false);
      expect(named(n, 'Tofu'), hasLength(1), reason: 'waits, shown once');

      await queue.retryAll();
      await pumpEventQueue();
      expect(server.rows.values.where((r) => r.name == 'Tofu'), hasLength(1));
      expect(named(n, 'Tofu'), hasLength(1));
      expect(queue.isEmpty, isTrue);
      expect(server.pushes, ['added Tofu'], reason: 'one push');
    });

    test(
      'a server that will not take an id of the app picks its own',
      () async {
        final n = await notifier();
        server.refuseOwnIds = true;
        await n.addItem(name: 'Tofu', autoParse: false);
        final tofu = named(n, 'Tofu').single;
        expect(tofu.id, startsWith('srv-'));
        expect(server.rows.values.where((r) => r.name == 'Tofu'), hasLength(1));
      },
    );
  });

  // Review G4 (2026-12-13): before the first load there was no row to join,
  // so "Milch" tapped twice quickly became two rows instead of "2 Milch".
  group('adds before the list has loaded once', () {
    test('offline: the same name twice is one row with the amount 2', () async {
      final load = Completer<void>();
      server.slowLoad = load.future;
      online = false;
      final n = await notifier();
      expect(n.state.valueOrNull, isNull, reason: 'not loaded yet');
      final first = await n.addItem(name: 'Tofu', autoParse: false);
      final shown = <ShoppingItemModel>[];
      final second = await n.addItem(
        name: 'tofu ',
        autoParse: false,
        onShown: shown.add,
      );
      expect(second!.id, first!.id, reason: 'joined the waiting row');
      expect(second.quantity, 2);
      expect(shown.single.quantity, 2);

      // The first load began before the adds and is dropped when it ends
      // (every queued write bumps the generation, older than this change).
      // The next snapshot (back online, realtime) shows the waiting row
      // with the joined amount.
      server.slowLoad = null;
      load.complete();
      await n.loadItems();
      expect(named(n, 'Tofu').single.quantity, 2);

      online = true;
      await queue.retryAll();
      await pumpEventQueue();
      expect(server.rows.values.where((r) => r.name == 'Tofu'), hasLength(1));
      expect(server.rows[first.id]!.quantity, 2);
      expect(named(n, 'Tofu').single.quantity, 2);
      expect(queue.isEmpty, isTrue);
    });

    test(
      'online: a second tap while the first is on its way joins it',
      () async {
        final load = Completer<void>();
        server.slowLoad = load.future;
        final n = await notifier();
        final answer = Completer<void>();
        server.slow = answer.future;
        final first = n.addItem(name: 'Tofu', autoParse: false);
        // The first is on its way (slow) when the second tap comes.
        await pumpEventQueue();
        final second = n.addItem(name: 'Tofu', autoParse: false);
        answer.complete();
        await first;
        await second;

        server.slowLoad = null;
        load.complete();
        await pumpEventQueue();
        final saved = server.rows.values.where((r) => r.name == 'Tofu');
        expect(saved, hasLength(1));
        expect(saved.single.quantity, 2);
        expect(named(n, 'Tofu').single.quantity, 2);
        expect(queue.isEmpty, isTrue);
      },
    );

    test('a waiting row that is checked off is not joined', () async {
      final load = Completer<void>();
      server.slowLoad = load.future;
      online = false;
      final n = await notifier();
      final first = await n.addItem(name: 'Tofu', autoParse: false);
      await n.toggleItemChecked(first!.id, true);
      final second = await n.addItem(name: 'Tofu', autoParse: false);
      expect(second!.id, isNot(first.id));
      expect(second.quantity, 1);
    });

    test(
      'a write during the first load (no offline cache) still shows the list',
      () async {
        final load = Completer<void>();
        server.slowLoad = load.future;
        online = false;
        final n = await notifier();
        expect(n.state, isA<AsyncLoading<List<ShoppingItemModel>>>());
        final tofu = await n.addItem(name: 'Tofu', autoParse: false);

        server.slowLoad = null;
        load.complete();
        // The load is dropped for the write; G10 reloads it after the
        // realtime debounce (300 ms).
        await Future<void>.delayed(const Duration(milliseconds: 400));
        await pumpEventQueue();
        expect(n.state, isA<AsyncData<List<ShoppingItemModel>>>());
        expect(ids(n), ['m', 'b', 'e', tofu!.id]);
      },
    );
  });

  // G4 C1: callers (offer undo, scrolling to the new row) get the row the
  // add became instead of guessing it from the list.
  group('G4 C1: addItem hands back the row', () {
    test('a new item: its row, as the list shows it', () async {
      final n = await notifier();
      final row = await n.addItem(name: 'Tofu', autoParse: false);
      expect(row, isNotNull);
      expect(row!.name, 'Tofu');
      expect(row.quantity, 1);
      expect(ids(n), contains(row.id));
      expect(server.rows.containsKey(row.id), isTrue, reason: 'saved');
    });

    test('the same name and unit again: the joined row, raised', () async {
      final n = await notifier();
      final row = await n.addItem(name: 'milch ', autoParse: false);
      expect(row!.id, 'm', reason: 'the row that was there');
      expect(row.quantity, 2);
      expect(n.state.value, hasLength(3), reason: 'no second row');
    });

    test('offline: the waiting row, with the id it will keep', () async {
      final n = await notifier();
      online = false;
      final row = await n.addItem(
        name: 'Hafermilch',
        quantity: 2,
        autoParse: false,
      );
      expect(row!.id, named(n, 'Hafermilch').single.id);
      expect(row.quantity, 2);
      expect(queue.pendingFor(listId), hasLength(1), reason: 'still waits');

      online = true;
      await queue.retryAll();
      await pumpEventQueue();
      expect(server.rows[row.id]!.name, 'Hafermilch');
    });

    test('offline join: the shown row with the raised amount', () async {
      final n = await notifier();
      online = false;
      final row = await n.addItem(name: 'Milch', autoParse: false);
      expect(row!.id, 'm');
      expect(row.quantity, 2);
    });

    test('a server that picks its own id: the row under that id', () async {
      final n = await notifier();
      server.refuseOwnIds = true;
      final row = await n.addItem(name: 'Tofu', autoParse: false);
      expect(row!.id, startsWith('srv-'));
      expect(row.id, named(n, 'Tofu').single.id);
    });

    test('the joined row is gone on the server: the row of its own', () async {
      final n = await notifier();
      // The partner bought and removed "Milch"; this device still shows it.
      server.rows.remove('m');
      final row = await n.addItem(name: 'Milch', autoParse: false);
      expect(row!.id, isNot('m'));
      expect(row.quantity, 1);
      expect(server.rows.containsKey(row.id), isTrue);
      expect(ids(n), contains(row.id));
    });

    test('a refusal still rolls back and rethrows', () async {
      final n = await notifier();
      server.refuse = true;
      await expectLater(
        n.addItem(name: 'Tofu', autoParse: false),
        throwsA(_refused),
      );
      expect(named(n, 'Tofu'), isEmpty);
    });
  });

  // G4 review: the list lights the row up when it shows, not when the
  // server answered (up to 16 s on a weak connection).
  group('G4: onShown hears the shown row at once', () {
    test('a new item: during the call, before the server answers', () async {
      final n = await notifier();
      final answer = Completer<void>();
      server.slow = answer.future;
      ShoppingItemModel? shown;
      final adding = n.addItem(
        name: 'Tofu',
        autoParse: false,
        onShown: (row) => shown = row,
      );
      expect(shown, isNotNull, reason: 'synchronously, inside the call');
      expect(shown!.name, 'Tofu');
      expect(ids(n), contains(shown!.id), reason: 'on the list already');
      expect(server.rows.values.where((r) => r.name == 'Tofu'), isEmpty);

      answer.complete();
      final row = await adding;
      expect(row!.id, shown!.id, reason: 'the same row once saved');
    });

    test('a join: the open row with its raised amount', () async {
      final n = await notifier();
      server.offline = true;
      final shown = <ShoppingItemModel>[];
      final row = await n.addItem(
        name: 'Milch',
        autoParse: false,
        onShown: shown.add,
      );
      expect(shown.single.id, 'm');
      expect(shown.single.quantity, 2);
      expect(row!.id, 'm');
    });

    test('offline: shown and handed back as the same waiting row', () async {
      final n = await notifier();
      online = false;
      final shown = <ShoppingItemModel>[];
      final row = await n.addItem(
        name: 'Hafermilch',
        autoParse: false,
        onShown: shown.add,
      );
      expect(shown.single.id, row!.id);
    });

    test('the server picks its own id: the answer is another row', () async {
      final n = await notifier();
      server.refuseOwnIds = true;
      final shown = <ShoppingItemModel>[];
      final row = await n.addItem(
        name: 'Tofu',
        autoParse: false,
        onShown: shown.add,
      );
      expect(row!.id, startsWith('srv-'));
      expect(shown.single.id, isNot(row.id));
      expect(named(n, 'Tofu').single.id, row.id);
    });

    test('a refusal: shown first, then gone again with the error', () async {
      final n = await notifier();
      server.refuse = true;
      final shown = <ShoppingItemModel>[];
      await expectLater(
        n.addItem(name: 'Tofu', autoParse: false, onShown: shown.add),
        throwsA(_refused),
      );
      expect(shown.single.name, 'Tofu');
      expect(named(n, 'Tofu'), isEmpty);
    });

    test('a failing onShown does not fail the add', () async {
      final n = await notifier();
      final row = await n.addItem(
        name: 'Tofu',
        autoParse: false,
        onShown: (_) => throw StateError('screen gone'),
      );
      expect(row!.name, 'Tofu');
      expect(server.rows.containsKey(row.id), isTrue);
    });
  });

  group('N2: joining an open row', () {
    test("a partner's change to the amount in between is kept", () async {
      final n = await notifier();
      server.offline = true;
      await n.addItem(name: 'Milch', autoParse: false);
      expect(row(n, 'm').quantity, 2, reason: 'shown at once');
      // Meanwhile the partner raised it to 3 on the server; a reload gets
      // that while the raise still waits.
      online = false;
      server.offline = false;
      server.rows['m'] = server.rows['m']!.copyWith(quantity: 3);
      await n.loadItems();
      expect(row(n, 'm').quantity, 4, reason: "the server's 3 plus mine");
      await n.loadItems();
      expect(row(n, 'm').quantity, 4, reason: 'shown twice, counted once');
      expect(named(n, 'Milch'), hasLength(1));

      online = true;
      await queue.retryAll();
      await pumpEventQueue();
      expect(server.rows['m']!.quantity, 4);
      expect(row(n, 'm').quantity, 4);
    });

    test(
      'the row is gone on the server: the item is added as its own row',
      () async {
        final n = await notifier();
        server.offline = true;
        await n.addItem(name: 'Milch', autoParse: false);
        // The partner bought and removed it meanwhile.
        server.rows.remove('m');

        server.offline = false;
        await queue.retryAll();
        await pumpEventQueue();
        final milk = server.rows.values.where((r) => r.name == 'Milch');
        expect(milk, hasLength(1), reason: 'not lost');
        expect(milk.single.quantity, 1);
        expect(milk.single.id, isNot('m'));
        await n.loadItems();
        expect(named(n, 'Milch').single.id, milk.single.id);
      },
    );

    test('the row was checked off meanwhile: a new open row', () async {
      final n = await notifier();
      server.offline = true;
      await n.addItem(name: 'Milch', autoParse: false);
      server.rows['m'] = server.rows['m']!.copyWith(isChecked: true);
      server.offline = false;
      await queue.retryAll();
      await pumpEventQueue();
      expect(server.rows['m']!.quantity, 1, reason: 'the bought one stays');
      expect(
        server.rows.values.where((r) => r.name == 'Milch' && !r.isChecked),
        hasLength(1),
      );
    });

    test('a raise whose answer got lost is not counted twice', () async {
      final n = await notifier();
      server.loseNextUpdateAnswer = true;
      await n.addItem(name: 'Milch', autoParse: false);
      expect(server.rows['m']!.quantity, 2, reason: 'landed, answer lost');
      await queue.retryAll();
      await pumpEventQueue();
      expect(server.rows['m']!.quantity, 2);
      expect(row(n, 'm').quantity, 2);
      expect(queue.isEmpty, isTrue);
    });
  });

  group('round 2', () {
    test('an answer after the time limit does not push twice', () async {
      queue.dispose();
      queue = makeQueue(sendTimeout: const Duration(milliseconds: 50));
      final n = await notifier();
      final answer = Completer<void>();
      server.slow = answer.future;
      await n.addItem(name: 'Tofu', autoParse: false);
      expect(server.pushes, isEmpty, reason: 'the try gave up');
      answer.complete(); // The first try lands after all.
      await pumpEventQueue();
      expect(server.pushes, isEmpty);

      await queue.retryAll();
      await pumpEventQueue();
      expect(server.rows.values.where((r) => r.name == 'Tofu'), hasLength(1));
      expect(server.pushes, ['added Tofu']);
    });

    test(
      'cache and widget follow a burst of taps once, a moment later',
      () async {
        final n = await notifier();
        await Future<void>.delayed(const Duration(milliseconds: 350));
        for (final id in ['m', 'b', 'e']) {
          await n.toggleItemChecked(id, true);
        }
        final cachedNow = OfflineCacheService.instance.getCachedListItemsSync(
          listId,
        )!;
        expect(cachedNow.where((i) => i.isChecked), isEmpty, reason: 'not yet');
        await Future<void>.delayed(const Duration(milliseconds: 350));
        final cachedLater = OfflineCacheService.instance.getCachedListItemsSync(
          listId,
        )!;
        expect(cachedLater.where((i) => i.isChecked), hasLength(3));
      },
    );

    test(
      'check off, delete with undo, restart, undo: all without signal',
      () async {
        final n = await notifier();
        online = false;
        await n.toggleItemChecked('m', true);
        final token = n.deleteItemLater('m')!;
        await pumpEventQueue();
        n.dispose();
        queue.dispose();

        queue = makeQueue();
        final again = await notifier();
        expect(ids(again), isNot(contains('m')), reason: 'still deleted');
        expect(await again.undoDelete(token), isTrue);
        expect(row(again, 'm').isChecked, isTrue, reason: 'the same row');

        online = true;
        await queue.retryAll();
        await pumpEventQueue();
        expect(server.rows['m']!.isChecked, isTrue);
        expect(server.calls.where((c) => c.startsWith('delete')), isEmpty);
      },
    );
  });

  group('final I3: adding the name of a row just swiped away', () {
    test('a single add is a row of its own and survives the delete', () async {
      final n = await notifier();
      final token = n.deleteItemLater('m')!;
      await n.addItem(name: 'Milch', autoParse: false);
      final fresh = named(n, 'Milch').single;
      expect(fresh.id, isNot('m'), reason: 'never joins the hidden row');
      await n.releaseDelete(token);
      await pumpEventQueue();
      expect(server.rows.containsKey('m'), isFalse);
      expect(server.rows[fresh.id]!.name, 'Milch');
      expect(named(n, 'Milch').single.id, fresh.id);
    });

    test('releaseHeldDeletes sends the named held deletes and waits', () async {
      final n = await notifier();
      n.deleteItemLater('m');
      n.deleteItemLater('b');
      await pumpEventQueue();
      await n.releaseHeldDeletes(names: [' milch']);
      expect(server.rows.containsKey('m'), isFalse, reason: 'sent, awaited');
      expect(server.rows.containsKey('b'), isTrue, reason: 'still held');
      expect(ids(n), ['e']);
      await n.releaseHeldDeletes();
      expect(server.rows.containsKey('b'), isFalse);
    });
  });

  group('I2: delete while the add is on its way', () {
    test('the delete goes after the add, to the same row', () async {
      final n = await notifier();
      final answer = Completer<void>();
      server.slow = answer.future;
      final adding = n.addItem(name: 'Tofu', autoParse: false);
      await pumpEventQueue();
      final id = named(n, 'Tofu').single.id;
      final token = n.deleteItemLater(id)!;
      expect(named(n, 'Tofu'), isEmpty);
      answer.complete();
      await adding;
      await pumpEventQueue();
      expect(named(n, 'Tofu'), isEmpty, reason: 'stays deleted');

      await n.releaseDelete(token);
      await pumpEventQueue();
      expect(server.rows.containsKey(id), isFalse);
      expect(server.calls.any((c) => c.contains('pending-')), isFalse);
    });

    test('undo then brings back that very row', () async {
      final n = await notifier();
      final answer = Completer<void>();
      server.slow = answer.future;
      final adding = n.addItem(name: 'Tofu', autoParse: false);
      await pumpEventQueue();
      final id = named(n, 'Tofu').single.id;
      final token = n.deleteItemLater(id)!;
      answer.complete();
      await adding;
      expect(await n.undoDelete(token), isTrue);
      await pumpEventQueue();
      expect(named(n, 'Tofu').single.id, id);
      expect(server.rows[id]!.name, 'Tofu');
    });
  });

  group('I3: sign-in', () {
    test('signed out: nothing is sent, nothing is lost', () async {
      final n = await notifier();
      server.user = null;
      await n.toggleItemChecked('m', true);
      await queue.retryAll();
      expect(server.calls, isEmpty);

      server.user = 'u1';
      await queue.retryAll();
      await pumpEventQueue();
      expect(server.rows['m']!.isChecked, isTrue);
    });

    test(
      'an expired session keeps the change instead of rolling back',
      () async {
        final n = await notifier();
        server.nextAuthError = const PostgrestException(
          message: 'JWT expired',
          code: 'PGRST301',
        );
        await n.toggleItemChecked('m', true);
        expect(row(n, 'm').isChecked, isTrue);
        expect(queue.pendingFor(listId), hasLength(1));
        await queue.retryAll();
        expect(server.rows['m']!.isChecked, isTrue);
      },
    );

    test('"not signed in" on an add keeps it too', () async {
      final n = await notifier();
      server.nextAuthError = const AuthException('User not authenticated');
      await n.addItem(name: 'Tofu', autoParse: false);
      expect(named(n, 'Tofu'), hasLength(1));
      await queue.retryAll();
      expect(server.rows.values.where((r) => r.name == 'Tofu'), hasLength(1));
    });
  });

  group('I4: the way to the server', () {
    test('a write is stored before its answer', () async {
      final n = await notifier();
      final answer = Completer<void>();
      server.slow = answer.future;
      final checking = n.toggleItemChecked('m', true);
      await pumpEventQueue();
      final stored = (await SharedPreferences.getInstance()).getString(
        'items_offline_test_u1',
      );
      expect(stored, contains('"m"'), reason: 'survives closing the app');
      answer.complete();
      await checking;
    });

    test('a hanging write holds neither the caller nor other rows', () async {
      queue.dispose();
      queue = makeQueue(sendTimeout: const Duration(milliseconds: 50));
      final n = await notifier();
      server.slow = Completer<void>().future; // Never answers.
      await n.toggleItemChecked('m', true);
      expect(row(n, 'm').isChecked, isTrue);
      await n.toggleItemChecked('b', true);
      expect(server.rows['b']!.isChecked, isTrue, reason: 'b went past m');
      expect(queue.pendingFor(listId).single.itemId, 'm');
    });
  });

  group('I5: before reading the server state', () {
    test(
      'flushWrites sends what waits and says whether it is through',
      () async {
        final n = await notifier();
        online = false;
        await n.toggleItemChecked('m', true);
        expect(await n.flushWrites(), isFalse, reason: 'no connection');
        online = true;
        expect(await n.flushWrites(), isTrue);
        expect(server.rows['m']!.isChecked, isTrue);
      },
    );
  });

  group('quick taps on one row', () {
    test(
      'go out in the order of the taps when the first answer is slow',
      () async {
        final n = await notifier();
        final answer = Completer<void>();
        server.slow = answer.future;
        final first = n.toggleItemChecked('m', true);
        // The first is on its way (slow) when the second tap comes.
        await pumpEventQueue();
        final second = n.toggleItemChecked('m', false);
        expect(row(n, 'm').isChecked, isFalse, reason: 'shows the last tap');
        answer.complete();
        await first;
        await second;
        await pumpEventQueue();
        final updates = server.calls.where((c) => c.startsWith('update m'));
        expect(updates.first, contains('is_checked: true'));
        expect(updates.last, contains('is_checked: false'));
        expect(server.rows['m']!.isChecked, isFalse);
        expect(row(n, 'm').isChecked, isFalse);
      },
    );

    test(
      'keep their order when the slow first one fails without signal',
      () async {
        final n = await notifier();
        final answer = Completer<void>();
        server.slow = answer.future;
        final first = n.toggleItemChecked('m', true);
        // The first is on its way (slow) when the second tap comes.
        await pumpEventQueue();
        final second = n.toggleItemChecked('m', false);
        server.offline = true;
        answer.complete();
        await first;
        await second;
        expect(row(n, 'm').isChecked, isFalse);

        server.offline = false;
        await queue.retryAll();
        await pumpEventQueue();
        expect(server.rows['m']!.isChecked, isFalse);
        expect(row(n, 'm').isChecked, isFalse);
      },
    );

    test('a refused check-off rolls back only its own row', () async {
      final n = await notifier();
      server.refuseIds.add('m');
      final refused = n.toggleItemChecked('m', true);
      final other = n.updateItem('e', {'quantity': 12});
      await expectLater(refused, throwsA(_refused));
      await other;
      expect(row(n, 'm').isChecked, isFalse);
      expect(row(n, 'e').quantity, 12, reason: 'not part of the rollback');
    });
  });

  group('with a connection', () {
    test('a refusal still rolls back and rethrows', () async {
      final n = await notifier();
      server.refuse = true;
      await expectLater(n.toggleItemChecked('m', true), throwsA(_refused));
      expect(row(n, 'm').isChecked, isFalse);
      expect(queue.isEmpty, isTrue);
    });

    test('a check-off goes out at once, with its push', () async {
      final n = await notifier();
      await n.toggleItemChecked('m', true);
      expect(server.calls.single, startsWith('update m'));
      expect(server.pushes, ['toggled Milch']);
      expect(queue.isEmpty, isTrue);
      expect(row(n, 'm').isChecked, isTrue);
    });
  });

  group('delete with "Widerrufen"', () {
    test(
      'hidden at once, nothing sent, undo brings back the same row',
      () async {
        final n = await notifier();
        final before = row(n, 'e');
        final token = n.deleteItemLater('e')!;
        expect(ids(n), ['m', 'b']);

        // A realtime reload meanwhile does not bring it back.
        await n.loadItems();
        expect(ids(n), ['m', 'b']);
        expect(server.calls, isEmpty);

        expect(await n.undoDelete(token), isTrue);
        expect(ids(n), ['m', 'b', 'e']);
        final back = row(n, 'e');
        expect(back.id, before.id);
        expect(back.toJson(), before.toJson(), reason: 'every field unchanged');
        expect(server.calls, isEmpty);
        expect(queue.isEmpty, isTrue);
      },
    );

    test('undo puts the row back at its place', () async {
      final n = await notifier();
      final token = n.deleteItemLater('m')!;
      await n.undoDelete(token);
      expect(ids(n), ['m', 'b', 'e']);
    });

    test('release sends the delete', () async {
      final n = await notifier();
      final token = n.deleteItemLater('b')!;
      await n.releaseDelete(token);
      expect(server.calls, ['delete b']);
      expect(server.rows.containsKey('b'), isFalse);
      expect(await n.undoDelete(token), isFalse, reason: 'nothing kept');
    });

    test(
      'an undo after the delete went out writes the same row back',
      () async {
        final n = await notifier();
        final before = row(n, 'e');
        final token = n.deleteItemLater('e')!;
        await queue.release(token);
        expect(server.rows.containsKey('e'), isFalse);

        expect(await n.undoDelete(token), isTrue);
        expect(server.calls.last, 'restore e');
        expect(server.rows['e']!.toJson(), before.toJson());
        expect(row(n, 'e').id, 'e');
      },
    );

    test('a refused restore adds the item again, without a push', () async {
      final n = await notifier();
      final token = n.deleteItemLater('e')!;
      await queue.release(token);
      server.refuseRestore = true;
      expect(await n.undoDelete(token), isTrue);
      await pumpEventQueue();
      expect(server.calls.last, 'insert Eier');
      expect(named(n, 'Eier'), hasLength(1));
      expect(server.pushes, isEmpty);
    });

    test('a refused delete comes back, and undo then adds no copy', () async {
      final n = await notifier();
      final token = n.deleteItemLater('e')!;
      server.refuse = true;
      await queue.release(token);
      await pumpEventQueue();
      server.refuse = false;
      expect(ids(n), contains('e'), reason: "the server's state");
      expect(await n.undoDelete(token), isFalse);
      await pumpEventQueue();
      expect(named(n, 'Eier'), hasLength(1));
      expect(server.calls.where((c) => c.startsWith('insert')), isEmpty);
    });

    test('a held delete survives the notifier (leaving the list)', () async {
      final n = await notifier();
      final token = n.deleteItemLater('b')!;
      n.dispose();
      final again = await notifier();
      expect(ids(again), isNot(contains('b')));
      expect(await again.undoDelete(token), isTrue);
      expect(ids(again), contains('b'));
    });

    test('undo on one view shows the row on another view too (M5)', () async {
      final first = await notifier();
      final token = first.deleteItemLater('b')!;
      final second = await notifier();
      expect(ids(second), isNot(contains('b')));
      expect(await first.undoDelete(token), isTrue);
      expect(ids(second), contains('b'));
      expect(ids(first), ['m', 'b', 'e']);
    });
  });

  group('back online (G10)', () {
    test('reloads while the list is open', () async {
      final changes = StreamController<bool>.broadcast();
      addTearDown(changes.close);
      final n = ItemsNotifier(
        server,
        listId,
        queue: queue,
        connectivityChanges: changes.stream,
      );
      addTearDown(() {
        if (n.mounted) n.dispose();
      });
      await pumpEventQueue();
      n.startRealtime();
      // Someone else added a row while this device was offline.
      server.rows['k'] = _item('k', listId, 'Käse', order: 3);
      expect(ids(n), isNot(contains('k')));

      changes.add(true);
      await pumpEventQueue();
      expect(ids(n), contains('k'));
    });

    test('nobody looking: no reload (startRealtime catches up)', () async {
      final changes = StreamController<bool>.broadcast();
      addTearDown(changes.close);
      final n = ItemsNotifier(
        server,
        listId,
        queue: queue,
        connectivityChanges: changes.stream,
      );
      addTearDown(() {
        if (n.mounted) n.dispose();
      });
      await pumpEventQueue();
      server.rows['k'] = _item('k', listId, 'Käse', order: 3);

      changes.add(true);
      await pumpEventQueue();
      expect(ids(n), isNot(contains('k')));
    });
  });

  group('partner changes are never lost (G10 Abnahme 1)', () {
    /// Longer than the realtime debounce (300 ms) of a reload.
    const settle = Duration(milliseconds: 400);

    Future<(ItemsNotifier, StreamController<bool>)> openList({
      List<Duration> retryDelays = ItemsNotifier.defaultRetryDelays,
      Duration loadTimeout = ItemsNotifier.defaultLoadTimeout,
    }) async {
      final changes = StreamController<bool>.broadcast();
      addTearDown(changes.close);
      final n = ItemsNotifier(
        server,
        listId,
        queue: queue,
        connectivityChanges: changes.stream,
        retryDelays: retryDelays,
        loadTimeout: loadTimeout,
      );
      addTearDown(() {
        if (n.mounted) n.dispose();
      });
      await pumpEventQueue();
      n.startRealtime();
      return (n, changes);
    }

    test(
      "partner checks off, I check off while the reload runs: both show",
      () async {
        final (n, _) = await openList();
        final hold = server.holdNextLoad = Completer<void>();

        // The partner checks off Milch; its realtime event starts a reload.
        server.rows['m'] = server.rows['m']!.copyWith(isChecked: true);
        server.realtime!();
        await Future<void>.delayed(settle);
        expect(hold.isCompleted, isFalse, reason: 'the reload is running');

        // Meanwhile I check off Brot (its echo is filtered, never comes).
        await n.toggleItemChecked('b', true);
        await pumpEventQueue();

        hold.complete();
        await pumpEventQueue();
        await Future<void>.delayed(settle);
        await pumpEventQueue();
        expect(row(n, 'b').isChecked, isTrue);
        expect(
          row(n, 'm').isChecked,
          isTrue,
          reason: "the partner's check-off must not wait for the next change",
        );
      },
    );

    test('partner adds, I add while the reload runs: both show', () async {
      final (n, _) = await openList();
      final hold = server.holdNextLoad = Completer<void>();

      server.rows['k'] = _item('k', listId, 'Käse', order: 3);
      server.realtime!();
      await Future<void>.delayed(settle);

      await n.addItem(name: 'Butter', autoParse: false);
      await pumpEventQueue();

      hold.complete();
      await pumpEventQueue();
      await Future<void>.delayed(settle);
      await pumpEventQueue();
      expect(named(n, 'Butter'), hasLength(1));
      expect(ids(n), contains('k'));
    });

    test(
      "back online with waiting writes: the partner's offline changes show",
      () async {
        final (n, changes) = await openList();
        online = false;
        await n.toggleItemChecked('b', true);
        expect(queue.pendingFor(listId), hasLength(1));

        // While this phone had no signal the partner checked off Milch and
        // added Käse; no realtime event reaches a phone without signal.
        server.rows['m'] = server.rows['m']!.copyWith(isChecked: true);
        server.rows['k'] = _item('k', listId, 'Käse', order: 3);

        online = true;
        final hold = server.holdNextLoad = Completer<void>();
        changes.add(true); // the list reloads ...
        await pumpEventQueue();
        await queue.retryAll(); // ... and the waiting check-off goes out
        await pumpEventQueue();

        hold.complete();
        await pumpEventQueue();
        await Future<void>.delayed(settle);
        await pumpEventQueue();
        expect(server.rows['b']!.isChecked, isTrue);
        expect(row(n, 'b').isChecked, isTrue);
        expect(row(n, 'm').isChecked, isTrue);
        expect(ids(n), contains('k'));
      },
    );

    test('my own check-off alone loads nothing (the G10 gain)', () async {
      final (n, _) = await openList();
      final before = server.loads;

      for (final id in ['m', 'b', 'e']) {
        await n.toggleItemChecked(id, true);
      }
      await pumpEventQueue();
      await Future<void>.delayed(settle);
      await pumpEventQueue();
      expect(server.loads, before, reason: 'no reload for own writes');
      expect(
        [
          for (final id in ['m', 'b', 'e']) row(n, id).isChecked,
        ],
        [true, true, true],
      );
    });

    test('a reload that a newer reload overtook loads no third time', () async {
      final (n, _) = await openList();
      final before = server.loads;
      final hold = server.holdNextLoad = Completer<void>();
      final first = n.loadItems();
      await pumpEventQueue();
      final second = n.loadItems();
      hold.complete();
      await Future.wait([first, second]);
      await Future<void>.delayed(settle);
      await pumpEventQueue();
      expect(server.loads, before + 2);
    });

    Future<void> settleAll() async {
      await pumpEventQueue();
      await Future<void>.delayed(settle);
      await pumpEventQueue();
    }

    test('partner deletes, I check off while the reload runs', () async {
      final (n, _) = await openList();
      final hold = server.holdNextLoad = Completer<void>();
      server.rows.remove('e');
      server.realtime!();
      await Future<void>.delayed(settle);

      await n.toggleItemChecked('b', true);
      hold.complete();
      await settleAll();
      expect(ids(n), isNot(contains('e')));
      expect(row(n, 'b').isChecked, isTrue);
    });

    test('dropped while a price is being written: reload after it', () async {
      final (n, _) = await openList();
      final hold = server.holdNextLoad = Completer<void>();
      server.rows['k'] = _item('k', listId, 'Käse', order: 3);
      server.realtime!();
      await Future<void>.delayed(settle);

      final gate = Completer<void>();
      server.slow = gate.future;
      final price = n.setPrice('m', const ItemPrice(price: 1.29));
      hold.complete();
      await pumpEventQueue();
      gate.complete();
      await price;
      await settleAll();
      expect(ids(n), contains('k'));
      expect(row(n, 'm').price, 1.29);
    });

    test('a load that read before my price landed does not undo it', () async {
      final (n, _) = await openList();
      final gate = Completer<void>();
      server.slow = gate.future;
      final price = n.setPrice('m', const ItemPrice(price: 1.29));
      await pumpEventQueue();
      // A reload reads the server before the price is written ...
      final hold = server.holdNextLoad = Completer<void>();
      final load = n.loadItems();
      await pumpEventQueue();
      gate.complete();
      await price; // ... the price lands ...
      hold.complete();
      await load; // ... and the old snapshot answers last.
      await settleAll();
      expect(row(n, 'm').price, 1.29);
    });

    test('the newer load fails: caught up at the next sent write', () async {
      final (n, _) = await openList();
      final hold = server.holdNextLoad = Completer<void>();
      server.rows['k'] = _item('k', listId, 'Käse', order: 3);
      final first = n.loadItems(); // has Käse, answers late
      await pumpEventQueue();
      server.offline = true;
      await n.loadItems(); // fails
      hold.complete();
      await first; // overtaken: dropped
      expect(ids(n), isNot(contains('k')));

      server.offline = false;
      await n.toggleItemChecked('b', true);
      await settleAll();
      expect(ids(n), contains('k'));
    });

    test('a reload cut off by leaving the list runs on return', () async {
      final (n, _) = await openList();
      server.rows['k'] = _item('k', listId, 'Käse', order: 3);
      server.realtime!(); // the debounced reload is armed ...
      n.stopRealtime(); // ... and cancelled at once
      await Future<void>.delayed(settle);
      expect(ids(n), isNot(contains('k')));

      n.startRealtime();
      await settleAll();
      expect(ids(n), contains('k'));
    });

    test('the newest load fails on a working socket: tried again', () async {
      const retry = [Duration(milliseconds: 100), Duration(milliseconds: 200)];
      final (n, _) = await openList(retryDelays: retry);
      final hold = server.holdNextLoad = Completer<void>();
      server.rows['k'] = _item('k', listId, 'Käse', order: 3);
      final first = n.loadItems(); // has Käse, answers late
      await pumpEventQueue();
      server.offline = true; // like a 5xx: connectivity says nothing
      await n.loadItems();
      hold.complete();
      await first; // overtaken: dropped
      expect(ids(n), isNot(contains('k')));

      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(ids(n), isNot(contains('k')), reason: 'still failing');
      server.offline = false;
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await pumpEventQueue();
      expect(ids(n), contains('k'));

      final loads = server.loads;
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(server.loads, loads, reason: 'caught up: no more retries');
    });

    test('a load past the time limit is tried again', () async {
      const retry = [Duration(milliseconds: 100)];
      final (n, _) = await openList(
        retryDelays: retry,
        loadTimeout: const Duration(milliseconds: 50),
      );
      server.holdNextLoad = Completer<void>(); // hangs for good
      server.rows['k'] = _item('k', listId, 'Käse', order: 3);
      unawaited(n.loadItems());
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await pumpEventQueue();
      expect(ids(n), contains('k'));
    });

    // G12-B: a DELETE filtered on list_id never arrives; the unfiltered one
    // carries only the id.
    test("partner deletes: gone without any own change", () async {
      final (n, _) = await openList();
      server.rows.remove('e');
      server.deleteEvent!('e');
      await settleAll();
      expect(ids(n), isNot(contains('e')));
    });

    test('a delete of another list loads nothing', () async {
      final (n, _) = await openList();
      final loads = server.loads;
      server.deleteEvent!('item-of-another-list');
      await settleAll();
      expect(server.loads, loads);
      expect(ids(n), contains('e'));
    });

    test('my own delete loads nothing when its event comes', () async {
      final (n, _) = await openList();
      await n.deleteItem('b');
      await settleAll();
      final loads = server.loads;
      server.deleteEvent!('b');
      await settleAll();
      expect(server.loads, loads);
    });

    test('a retry waits for a direct write in flight', () async {
      const retry = [Duration(milliseconds: 50)];
      final (n, _) = await openList(retryDelays: retry);
      server.offline = true;
      await n.loadItems(); // fails: tried again in 50 ms
      server.offline = false;
      final gate = Completer<void>();
      server.slow = gate.future;
      final price = n.setPrice('m', const ItemPrice(price: 1.29));
      await pumpEventQueue();
      final loads = server.loads;
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(server.loads, loads, reason: 'no load while the price is written');

      gate.complete();
      await price;
      await settleAll();
      expect(server.loads, greaterThan(loads));
      expect(row(n, 'm').price, 1.29);
    });

    test('leaving the list starts the retries over', () async {
      const retry = [Duration(milliseconds: 50), Duration(seconds: 30)];
      final (n, _) = await openList(retryDelays: retry);
      server.offline = true;
      await n.loadItems(); // fails: next try after 50 ms
      await Future<void>.delayed(const Duration(milliseconds: 120));
      // That one failed too: the next would come after 30 s.
      n.stopRealtime();
      n.startRealtime(); // behind: loads at once, fails again
      await pumpEventQueue();
      server.offline = false;
      server.rows['k'] = _item('k', listId, 'Käse', order: 3);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await pumpEventQueue();
      expect(ids(n), contains('k'), reason: 'the short pause again');
    });

    test('nobody looking: a failed load waits for the list to open', () async {
      const retry = [Duration(milliseconds: 50)];
      final (n, _) = await openList(retryDelays: retry);
      n.stopRealtime();
      server.offline = true;
      await n.loadItems();
      server.offline = false;
      server.rows['k'] = _item('k', listId, 'Käse', order: 3);
      final loads = server.loads;
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(server.loads, loads, reason: 'no retries while closed');

      n.startRealtime();
      await pumpEventQueue();
      expect(ids(n), contains('k'));
    });
  });

  group('a slow answer past the time limit (G10 Abnahme 2)', () {
    const limit = Duration(milliseconds: 50);

    ItemsNotifier slowList() {
      final n = ItemsNotifier(server, listId, queue: queue, loadTimeout: limit);
      addTearDown(() {
        if (n.mounted) n.dispose();
      });
      return n;
    }

    test('a later answer still shows when no newer load started', () async {
      final n = slowList();
      await pumpEventQueue();
      final hold = server.holdNextLoad = Completer<void>();
      server.rows['k'] = _item('k', listId, 'Käse', order: 3);
      final load = n.loadItems();
      await Future<void>.delayed(limit * 3);
      expect(ids(n), ['m', 'b', 'e'], reason: 'past the limit: as it was');

      hold.complete();
      await load;
      expect(ids(n), contains('k'));
    });

    test('first load past the limit: error first, then the rows', () async {
      final hold = server.holdNextLoad = Completer<void>();
      final n = slowList();
      await Future<void>.delayed(limit * 3);
      expect(n.state.hasError, isTrue, reason: 'no cache for this list');

      hold.complete();
      await pumpEventQueue();
      expect(ids(n), ['m', 'b', 'e']);
    });

    test(
      'a later answer after my check-off: loaded again, both show',
      () async {
        final n = slowList();
        await pumpEventQueue();
        final hold = server.holdNextLoad = Completer<void>();
        server.rows['k'] = _item('k', listId, 'Käse', order: 3);
        final load = n.loadItems();
        await Future<void>.delayed(limit * 3);
        await n.toggleItemChecked('b', true);
        hold.complete();
        await load;
        await Future<void>.delayed(const Duration(milliseconds: 400));
        await pumpEventQueue();
        expect(ids(n), contains('k'));
        expect(row(n, 'b').isChecked, isTrue);
      },
    );

    test('a later answer a newer load overtook is dropped', () async {
      final n = slowList();
      await pumpEventQueue();
      final hold = server.holdNextLoad = Completer<void>();
      final slow = n.loadItems(); // snapshot without Käse, answers late
      await Future<void>.delayed(limit * 3);
      server.rows['k'] = _item('k', listId, 'Käse', order: 3);
      await n.loadItems();
      expect(ids(n), contains('k'));

      hold.complete();
      await slow;
      expect(ids(n), contains('k'), reason: 'the older snapshot never wins');
    });
  });

  group('start', () {
    /// A check-off an earlier start could not send, stored for u1.
    Future<void> leaveOneWaiting() async {
      final prefs = await SharedPreferences.getInstance();
      final waiting = ItemWrite.update(
        listId: listId,
        itemId: 'm',
        columns: {'is_checked': true},
        userId: 'u1',
      );
      await prefs.setString(
        '${ItemWriteQueue.defaultStorageKey}_u1',
        '[${jsonEncode(waiting.toJson())}]',
      );
    }

    test('signed out: the queue is not even created', () async {
      await leaveOneWaiting();
      final container = ProviderContainer(
        overrides: [
          itemRepositoryProvider.overrideWithValue(server),
          authUserIdProvider.overrideWithValue(null),
        ],
      );
      addTearDown(container.dispose);
      container.listen(itemWriteQueueStarterProvider, (_, _) {});
      await pumpEventQueue();
      expect(container.exists(itemWriteQueueProvider), isFalse);
      expect(server.calls, isEmpty);
    });

    test('signed in: what an earlier start left goes out at once', () async {
      await leaveOneWaiting();
      final container = ProviderContainer(
        overrides: [
          itemRepositoryProvider.overrideWithValue(server),
          authUserIdProvider.overrideWithValue('u1'),
        ],
      );
      addTearDown(container.dispose);
      container.listen(itemWriteQueueStarterProvider, (_, _) {});
      await pumpEventQueue();
      expect(server.rows['m']!.isChecked, isTrue);
      expect(container.read(itemWriteQueueProvider).isEmpty, isTrue);
    });
  });

  test('the provider hands the shared queue to every list', () async {
    final container = ProviderContainer(
      overrides: [itemRepositoryProvider.overrideWithValue(server)],
    );
    addTearDown(container.dispose);
    final shared = container.read(itemWriteQueueProvider);
    final n = container.read(itemsNotifierProvider(listId).notifier);
    await pumpEventQueue();
    server.offline = true;
    await n.toggleItemChecked('m', true);
    expect(shared.pendingFor(listId), hasLength(1));
  });
}
