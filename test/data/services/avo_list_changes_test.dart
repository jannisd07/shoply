// Avo's list changes and their "Widerrufen" (W1 review, Important 2):
// a fresh add is deleted on undo, a merged add only gets its old quantity
// back, changed data is never touched, failures are reported.
import 'package:flutter_test/flutter_test.dart';

import 'package:shoply/data/models/shopping_item_model.dart';
import 'package:shoply/data/models/shopping_list_model.dart';
import 'package:shoply/data/services/avo_assistant_models.dart';
import 'package:shoply/data/services/avo_assistant_service.dart'
    show
        avoAddItemResult,
        avoCheckItemsResult,
        avoMoveItemsResult,
        avoUpdateItemResult;
import 'package:shoply/data/services/avo_list_changes.dart';
import 'package:shoply/data/services/item_write_queue.dart';

final _t0 = DateTime(2026, 11, 8, 9);

/// Lists and items in memory; [addItem] merges like `ItemRepository.addItem`.
class _Writer implements AvoListWriter {
  final Map<String, List<ShoppingItemModel>> items = {};
  final Map<String, String> names = {'w': 'Wocheneinkauf', 'd': 'Drogerie'};
  final List<String> deleted = [];
  final List<String> deletedLists = [];
  bool failWrites = false;
  int _next = 0;
  int _clock = 0;
  Set<String> moveRefused = {};

  DateTime _tick() => _t0.add(Duration(minutes: ++_clock));

  ShoppingItemModel item(
    String id,
    String name, {
    String list = 'w',
    double quantity = 1,
    bool checked = false,
  }) {
    final i = ShoppingItemModel(
      id: id,
      listId: list,
      name: name,
      quantity: quantity,
      isChecked: checked,
      createdAt: _t0,
      updatedAt: _t0,
    );
    items.putIfAbsent(list, () => []).add(i);
    return i;
  }

  void _check() {
    if (failWrites) throw Exception('offline');
  }

  void _replace(String list, ShoppingItemModel next) {
    final l = items[list]!;
    l[l.indexWhere((i) => i.id == next.id)] = next;
  }

  @override
  Future<List<ShoppingItemModel>> itemsOf(String listId) async =>
      List.of(items[listId] ?? const []);

  @override
  List<ShoppingItemModel>? shownItems(String listId) => items[listId];

  @override
  Future<void> addItem(
    String listId, {
    required String name,
    required double quantity,
    String? unit,
  }) async {
    _check();
    final list = items.putIfAbsent(listId, () => []);
    final same = list
        .where((i) => !i.isChecked && i.name == name && i.unit == unit)
        .firstOrNull;
    if (same != null) {
      _replace(
        listId,
        same.copyWith(quantity: same.quantity + quantity, updatedAt: _tick()),
      );
      return;
    }
    final now = _tick();
    list.add(
      ShoppingItemModel(
        id: 'n${_next++}',
        listId: listId,
        name: name,
        quantity: quantity,
        unit: unit,
        createdAt: now,
        updatedAt: now,
      ),
    );
  }

  /// Merges like `ItemRepository.addItems`: same name and unit, unchecked.
  @override
  Future<List<ShoppingItemModel>> addItems(
    String listId,
    List<NewItem> batch,
  ) async {
    _check();
    final written = <ShoppingItemModel>[];
    for (final n in batch) {
      await addItem(listId, name: n.name, quantity: n.quantity, unit: n.unit);
      written.add(
        items[listId]!.lastWhere((i) => i.name == n.name && !i.isChecked),
      );
    }
    return written;
  }

  @override
  Future<void> deleteItem(String listId, String itemId) async {
    _check();
    deleted.add(itemId);
    items[listId]!.removeWhere((i) => i.id == itemId);
  }

  @override
  Future<void> updateItem(
    String listId,
    String itemId,
    Map<String, dynamic> updates,
  ) async {
    _check();
    final i = items[listId]!.firstWhere((i) => i.id == itemId);
    _replace(
      listId,
      i.copyWith(
        quantity: (updates['quantity'] as num?)?.toDouble() ?? i.quantity,
        name: updates['name'] as String? ?? i.name,
        updatedAt: _tick(),
      ),
    );
  }

  @override
  Future<void> setChecked(String listId, String itemId, bool checked) async {
    _check();
    final i = items[listId]!.firstWhere((i) => i.id == itemId);
    _replace(listId, i.copyWith(isChecked: checked));
  }

  @override
  Future<void> moveItem(
    String fromListId,
    String toListId,
    String itemId,
  ) async {
    _check();
    if (moveRefused.contains(itemId)) throw Exception('no rights');
    final i = items[fromListId]!.firstWhere((i) => i.id == itemId);
    items[fromListId]!.remove(i);
    items.putIfAbsent(toListId, () => []).add(i.copyWith(listId: toListId));
  }

  @override
  Future<void> deleteList(String listId) async {
    _check();
    deletedLists.add(listId);
  }

  @override
  Future<void> renameList(String listId, String name) async {
    _check();
    names[listId] = name;
  }

  @override
  Future<List<ShoppingListModel>> lists() async => [
    for (final e in names.entries)
      ShoppingListModel(
        id: e.key,
        name: e.value,
        ownerId: 'u1',
        createdAt: _t0,
        updatedAt: _t0,
      ),
  ];

  @override
  List<ShoppingListModel>? shownLists() => null;

  @override
  void changed(Iterable<String> listIds) {}

  /// Writes that wait in the offline queue (none: every write went out).
  final List<ItemWrite> queue = [];

  @override
  List<ItemWrite> waitingWrites(String listId) => [
    for (final w in queue)
      if (w.listId == listId) w,
  ];
}

void main() {
  late _Writer writer;
  late AvoListChanges changes;

  setUp(() {
    writer = _Writer();
    changes = AvoListChanges(writer);
  });

  group('batch (recipe, trip, photo; W1b)', () {
    test('names what was on the list and takes the batch back', () async {
      writer.item('z', 'Zwiebeln', quantity: 1);
      writer.item('b', 'Brot');
      final record = await changes.addBatch(
        tool: 'add_recipe_to_list',
        source: AvoItemsSource.recipe,
        listId: 'w',
        items: const [
          NewItem(name: 'Zwiebeln', quantity: 2),
          NewItem(name: 'Feta', quantity: 1),
        ],
        recipeName: 'Ofengemüse',
        servings: 4,
      );
      expect(record.listName, 'Wocheneinkauf');
      expect(record.added, 2);
      expect(record.alreadyOn, ['Zwiebeln']);
      expect(record.servings, 4);
      expect(record.noteListName, 'Wocheneinkauf');
      expect(await record.undo!(), AvoUndoResult.undone);
      // The new row goes, the merged one gets its old quantity back.
      expect(writer.items['w']!.map((i) => i.name), ['Zwiebeln', 'Brot']);
      expect(writer.items['w']!.first.quantity, 1);
      expect(writer.deleted, hasLength(1));
    });

    test('changed since: nothing is touched', () async {
      final record = await changes.addBatch(
        tool: 'list_import',
        source: AvoItemsSource.photo,
        listId: 'w',
        items: const [
          NewItem(name: 'Milch'),
          NewItem(name: 'Eier'),
        ],
      );
      final milk = writer.items['w']!.firstWhere((i) => i.name == 'Milch');
      await writer.setChecked('w', milk.id, true);
      expect(await record.undo!(), AvoUndoResult.changedSince);
      expect(writer.deleted, isEmpty);
      expect(writer.items['w'], hasLength(2));
    });

    test('unknown before (read failed): no undo, a merge is never undone '
        'by deleting', () async {
      writer.item('m', 'Milch');
      final blind = _BlindBeforeWriter(writer);
      final record = await AvoListChanges(blind).addBatch(
        tool: 'add_history_items_to_list',
        source: AvoItemsSource.history,
        listId: 'w',
        items: const [NewItem(name: 'Milch')],
      );
      expect(record.undo, isNull);
      expect(record.added, 1);
    });

    test('a failing undo reports failed', () async {
      final record = await changes.addBatch(
        tool: 'list_import',
        source: AvoItemsSource.photo,
        listId: 'w',
        items: const [NewItem(name: 'Milch')],
      );
      writer.failWrites = true;
      expect(await record.undo!(), AvoUndoResult.failed);
    });
  });

  group('add', () {
    test('a fresh add is deleted on undo', () async {
      writer.item('a', 'Brot');
      final change = await changes.add(listId: 'w', name: 'Milch', quantity: 2);
      expect(change.listName, 'Wocheneinkauf');
      expect(change.items.single.name, 'Milch');
      expect(await change.undo!(), AvoUndoResult.undone);
      expect(writer.deleted, [change.items.single.id]);
      expect(writer.items['w']!.map((i) => i.name), ['Brot']);
    });

    test('a merged add restores the old quantity and never deletes', () async {
      writer.item('m', 'Milch', quantity: 1);
      final change = await changes.add(listId: 'w', name: 'Milch', quantity: 2);
      expect(change.items.single.id, 'm');
      expect(change.items.single.quantity, 3);
      expect(await change.undo!(), AvoUndoResult.undone);
      expect(writer.deleted, isEmpty);
      final milk = writer.items['w']!.single;
      expect(milk.id, 'm');
      expect(milk.quantity, 1);
    });

    test('changed since: nothing is touched', () async {
      writer.item('m', 'Milch', quantity: 1);
      final merged = await changes.add(listId: 'w', name: 'Milch');
      final fresh = await changes.add(listId: 'w', name: 'Eier');
      await writer.updateItem('w', 'm', {'quantity': 5});
      await writer.setChecked('w', fresh.items.single.id, true);
      expect(await merged.undo!(), AvoUndoResult.changedSince);
      expect(await fresh.undo!(), AvoUndoResult.changedSince);
      expect(writer.deleted, isEmpty);
      expect(writer.items['w']!.firstWhere((i) => i.id == 'm').quantity, 5);
    });

    test('the read before the add failed: no undo, never a delete '
        '(round 2, 1)', () async {
      writer.item('m', 'Milch', quantity: 1);
      final blind = _BlindBeforeWriter(writer);
      final change = await AvoListChanges(
        blind,
      ).add(listId: 'w', name: 'Milch');
      expect(change.items.single.id, 'm', reason: 'the add merged');
      expect(change.undo, isNull);
      expect(writer.deleted, isEmpty);
    });

    test('a merged add carries the quantity before and after', () async {
      writer.item('m', 'Milch', quantity: 1);
      final change = await changes.add(listId: 'w', name: 'Milch', quantity: 2);
      expect(change.itemName, 'Milch');
      expect(change.previousQuantity, 1);
      expect(change.newQuantity, 3);
      final fresh = await changes.add(listId: 'w', name: 'Eier');
      expect(fresh.previousQuantity, isNull);
    });

    test('a failing undo reports failed', () async {
      final change = await changes.add(listId: 'w', name: 'Milch');
      writer.failWrites = true;
      expect(await change.undo!(), AvoUndoResult.failed);
    });

    test('a pending (offline) row has no undo and says so', () async {
      final offline = _PendingWriter();
      final change = await AvoListChanges(
        offline,
      ).add(listId: 'w', name: 'Milch');
      expect(change.pendingOffline, isTrue);
      expect(change.undo, isNull);
    });
  });

  group('offline queue (G7, F1/F5)', () {
    test(
      'an add that waits in the queue: pending, no undo until sent',
      () async {
        final offline = _QueuedWriter();
        final change = await AvoListChanges(
          offline,
        ).add(listId: 'w', name: 'Milch', quantity: 2);
        expect(change.pendingOffline, isTrue);
        expect(change.undo, isNull);
        expect(change.items.single.id, 'local-0');
        expect(change.queuedWriteIds, [offline.queue.single.id]);

        final sent = change.sent();
        expect(sent.pendingOffline, isFalse);
        expect(sent.notSaved, isFalse);
        expect(sent.count, 1);
        expect(await sent.undo!(), AvoUndoResult.undone);
        expect(offline.deleted, ['local-0']);
      },
    );

    test('saved under another id: done, but without undo', () async {
      final change = await AvoListChanges(
        _QueuedWriter(),
      ).add(listId: 'w', name: 'Milch');
      final sent = change.sent(undoable: false);
      expect(sent.pendingOffline, isFalse);
      expect(sent.undo, isNull);
    });

    test('refused by the server: "not saved", no undo, no retry', () async {
      final change = await AvoListChanges(
        _QueuedWriter(),
      ).add(listId: 'w', name: 'Milch');
      final refused = change.refused();
      expect(refused.notSaved, isTrue);
      expect(refused.pendingOffline, isFalse);
      expect(refused.undo, isNull);
      expect(refused.retryFailed, isNull);
    });

    test('a list that is not loaded: the waiting row comes from the '
        'queue', () async {
      final change = await AvoListChanges(
        _HiddenQueuedWriter(),
      ).add(listId: 'w', name: 'Eier');
      expect(change.pendingOffline, isTrue);
      expect(change.items.single.id, 'local-0');
      expect(change.items.single.name, 'Eier');
      expect(change.undo, isNull);
    });

    test('a write that went through at once: done with undo', () async {
      // The base writer has nothing waiting.
      final change = await changes.add(listId: 'w', name: 'Milch');
      expect(change.pendingOffline, isFalse);
      expect(change.queuedWriteIds, isEmpty);
      expect(change.undo, isNotNull);
    });

    test('an update that waits: pending, undo once sent', () async {
      final offline = _QueuedWriter();
      final milk = offline.item('a', 'Milch', quantity: 2);
      await offline.updateItem('w', 'a', {'quantity': 3});
      final change = (await AvoListChanges(
        offline,
      ).updated(listId: 'w', before: milk, updates: {'quantity': 3.0}))!;
      expect(change.pendingOffline, isTrue);
      expect(change.undo, isNull);
      expect(change.queuedWriteIds, [offline.queue.single.id]);
      expect(await change.sent().undo!(), AvoUndoResult.undone);
      expect(offline.items['w']!.single.quantity, 2);
    });

    test('a move that waits follows every moved item', () async {
      final offline = _QueuedWriter()
        ..item('a', 'Zahnpasta')
        ..item('b', 'Seife');
      final result = await AvoListChanges(
        offline,
      ).move(fromListId: 'w', toListId: 'd', itemIds: ['a', 'b']);
      final change = result.change!;
      expect(change.pendingOffline, isTrue);
      expect(change.undo, isNull);
      expect(change.queuedWriteIds, hasLength(2));
      expect(change.sent().undo, isNotNull);
    });
  });

  // G7 open point (G12-B): "Milch" while an open "Milch" is on the list
  // waits offline as a raise of that row; the card says "Menge 3, vorher 1".
  group('a waiting raise is a merge, not "1 added"', () {
    test('list open, the rows before could not be read', () async {
      final offline = _RaisingWriter()..item('m', 'Milch');
      offline.failReads = true;
      final change = await AvoListChanges(
        offline,
      ).add(listId: 'w', name: 'Milch', quantity: 2);
      expect(change.pendingOffline, isTrue);
      expect(change.itemName, 'Milch');
      expect(change.previousQuantity, 1);
      expect(change.newQuantity, 3);
      expect(change.items.single.id, 'm');
      expect(change.undo, isNull);
      expect(change.queuedWriteIds, [offline.queue.single.id]);

      // Once sent, "Widerrufen" sets the old amount back.
      offline.failReads = false;
      expect(await change.sent().undo!(), AvoUndoResult.undone);
      expect(offline.items['w']!.single.quantity, 1);
      expect(offline.deleted, isEmpty);
    });

    test('list not loaded: the amount comes from the rows before', () async {
      final offline = _RaisingWriter(showsList: false)..item('m', 'Milch');
      final change = await AvoListChanges(
        offline,
      ).add(listId: 'w', name: 'Milch', quantity: 2);
      expect(change.pendingOffline, isTrue);
      expect(change.itemName, 'Milch');
      expect(change.previousQuantity, 1);
      expect(change.newQuantity, 3);
      expect(change.items.single.id, 'm');
    });

    test('a waiting add of a new item stays "added"', () async {
      final change = await AvoListChanges(
        _QueuedWriter(),
      ).add(listId: 'w', name: 'Eier');
      expect(change.itemName, isNull);
      expect(change.previousQuantity, isNull);
    });
  });

  // What the model hears (G7 review b): a waiting write says `pending: true`,
  // so Avo does not claim others see it yet; a sent one says false.
  group('tool results carry pending (G12-B)', () {
    test('add_item_to_list: waiting → true, sent → false', () async {
      final waiting = await AvoListChanges(
        _QueuedWriter(),
      ).add(listId: 'w', name: 'Milch');
      expect(avoAddItemResult(listId: 'w', name: 'Milch', change: waiting), {
        'success': true,
        'list_id': 'w',
        'name': 'Milch',
        'pending': true,
      });
      final sent = await changes.add(listId: 'w', name: 'Milch');
      expect(
        avoAddItemResult(listId: 'w', name: 'Milch', change: sent)['pending'],
        isFalse,
      );
      // After the queue sent it, the card's change says so too.
      expect(
        avoAddItemResult(
          listId: 'w',
          name: 'Milch',
          change: waiting.sent(),
        )['pending'],
        isFalse,
      );
    });

    test('update_item: waiting → true, sent → false', () async {
      final offline = _QueuedWriter();
      final milk = offline.item('a', 'Milch', quantity: 2);
      await offline.updateItem('w', 'a', {'quantity': 3});
      final waiting = await AvoListChanges(
        offline,
      ).updated(listId: 'w', before: milk, updates: {'quantity': 3.0});
      final result = avoUpdateItemResult(
        updates: {'quantity': 3.0},
        change: waiting,
      );
      expect(result['pending'], isTrue);
      expect(result['updated_fields'], ['quantity']);

      final bread = writer.item('b', 'Brot');
      await writer.updateItem('w', 'b', {'quantity': 2});
      final sent = await changes.updated(
        listId: 'w',
        before: bread,
        updates: {'quantity': 2.0},
      );
      expect(
        avoUpdateItemResult(
          updates: {'quantity': 2.0},
          change: sent,
        )['pending'],
        isFalse,
      );
      // No card (item not found): nothing waits either.
      expect(
        avoUpdateItemResult(
          updates: {'quantity': 2.0},
          change: null,
        )['pending'],
        isFalse,
      );
    });

    test('move_items: waiting → true, sent → false, failure → error', () async {
      final offline = _QueuedWriter()..item('a', 'Zahnpasta');
      final waiting = await AvoListChanges(
        offline,
      ).move(fromListId: 'w', toListId: 'd', itemIds: ['a']);
      expect(avoMoveItemsResult(waiting, toListId: 'd', requested: 1), {
        'success': true,
        'moved_count': 1,
        'to_list_id': 'd',
        'pending': true,
      });

      writer.item('s', 'Seife');
      final sent = await changes.move(
        fromListId: 'w',
        toListId: 'd',
        itemIds: ['s'],
      );
      expect(
        avoMoveItemsResult(sent, toListId: 'd', requested: 1)['pending'],
        isFalse,
      );

      final failed = avoMoveItemsResult(
        (change: null, moved: 1, failure: 'offline'),
        toListId: 'd',
        requested: 3,
      );
      expect(failed['error'], 'Move failed after 1 of 3 items: offline');
      expect(failed['pending'], isFalse);

      // Moved before the failure, still waiting offline: pending.
      final waitingThenFailed = avoMoveItemsResult(
        (change: waiting.change, moved: 1, failure: 'offline'),
        toListId: 'd',
        requested: 3,
      );
      expect(waitingThenFailed['pending'], isTrue);
    });
  });

  group('check, update, move, create, rename', () {
    test('check: undo sets the previous state back', () async {
      writer
        ..item('a', 'Milch')
        ..item('b', 'Brot', checked: true);
      final before = await writer.itemsOf('w');
      await writer.setChecked('w', 'a', true);
      final change = await changes.checked(
        listId: 'w',
        before: before,
        itemIds: ['a', 'b'],
        checked: true,
      );
      expect(change.count, 2);
      expect(await change.undo!(), AvoUndoResult.undone);
      final byId = {for (final i in writer.items['w']!) i.id: i.isChecked};
      expect(byId, {'a': false, 'b': true});
    });

    test('check offline: waits, undo only once sent, pending in the '
        'result (G12-B)', () async {
      final offline = _QueuedWriter()
        ..item('a', 'Milch')
        ..item('b', 'Brot');
      final queued = AvoListChanges(offline);
      final before = await offline.itemsOf('w');
      await offline.setChecked('w', 'a', true);
      await offline.setChecked('w', 'b', true);
      final change = await queued.checked(
        listId: 'w',
        before: before,
        itemIds: ['a', 'b'],
        checked: true,
      );
      expect(change.pendingOffline, isTrue);
      expect(change.queuedWriteIds, [for (final w in offline.queue) w.id]);
      expect(change.undo, isNull);
      expect(change.undoOnceSent, isNotNull);
      expect(avoCheckItemsResult(count: 2, checked: true, change: change), {
        'updated': 2,
        'checked': true,
        'pending': true,
      });

      final sent = change.sent();
      expect(sent.pendingOffline, isFalse);
      expect(await sent.undo!(), AvoUndoResult.undone);
      expect(offline.items['w']!.every((i) => !i.isChecked), isTrue);
    });

    test('check online: undo at once, not pending', () async {
      writer.item('a', 'Milch');
      final before = await writer.itemsOf('w');
      await writer.setChecked('w', 'a', true);
      final change = await changes.checked(
        listId: 'w',
        before: before,
        itemIds: ['a'],
        checked: true,
      );
      expect(change.pendingOffline, isFalse);
      expect(change.undo, isNotNull);
      expect(
        avoCheckItemsResult(count: 1, checked: true, change: change)['pending'],
        isFalse,
      );
    });

    test('update: undo restores the old quantity', () async {
      final milk = writer.item('a', 'Milch', quantity: 2);
      await writer.updateItem('w', 'a', {'quantity': 3});
      final change = (await changes.updated(
        listId: 'w',
        before: milk,
        updates: {'quantity': 3.0},
      ))!;
      expect(change.previousQuantity, 2);
      expect(change.newQuantity, 3);
      expect(await change.undo!(), AvoUndoResult.undone);
      expect(writer.items['w']!.single.quantity, 2);
    });

    test('move: a refused item is counted and can be tried again', () async {
      writer
        ..item('a', 'Zahnpasta')
        ..item('b', 'Seife');
      writer.moveRefused = {'b'};
      final result = await changes.move(
        fromListId: 'w',
        toListId: 'd',
        itemIds: ['a', 'b'],
      );
      final change = result.change!;
      expect(result.moved, 1);
      expect(change.count, 1);
      expect(change.failedCount, 1);
      expect(change.fromListName, 'Wocheneinkauf');

      writer.moveRefused = {};
      final retried = (await change.retryFailed!())!;
      expect(retried.count, 2);
      expect(retried.failedCount, 0);
      expect(await retried.undo!(), AvoUndoResult.undone);
      expect(writer.items['w']!.map((i) => i.id).toSet(), {'a', 'b'});
    });

    test('create: undo only while the list is empty', () async {
      final list = ShoppingListModel(
        id: 'p',
        name: 'Party',
        ownerId: 'u1',
        createdAt: _t0,
        updatedAt: _t0,
      );
      final change = changes.created(list);
      writer.item('x', 'Chips', list: 'p');
      expect(await change.undo!(), AvoUndoResult.changedSince);
      writer.items['p']!.clear();
      expect(await change.undo!(), AvoUndoResult.undone);
      expect(writer.deletedLists, ['p']);
    });

    test('rename: undo restores the old name unless renamed again', () async {
      writer.names['w'] = 'Grillabend';
      final change = changes.renamed('w', 'Party', 'Grillabend');
      expect(await change.undo!(), AvoUndoResult.undone);
      expect(writer.names['w'], 'Party');

      writer.names['w'] = 'Etwas anderes';
      final again = changes.renamed('w', 'Party', 'Grillabend');
      expect(await again.undo!(), AvoUndoResult.changedSince);
    });
  });
}

/// The first read (before the add) fails, everything else works.
class _BlindBeforeWriter extends _Writer {
  _BlindBeforeWriter(this.inner);

  final _Writer inner;
  bool _first = true;

  @override
  Future<List<ShoppingItemModel>> itemsOf(String listId) {
    if (_first) {
      _first = false;
      throw Exception('timeout');
    }
    return inner.itemsOf(listId);
  }

  @override
  List<ShoppingItemModel>? shownItems(String listId) =>
      inner.shownItems(listId);

  @override
  Future<void> addItem(
    String listId, {
    required String name,
    required double quantity,
    String? unit,
  }) => inner.addItem(listId, name: name, quantity: quantity, unit: unit);

  @override
  Future<List<ShoppingItemModel>> addItems(
    String listId,
    List<NewItem> batch,
  ) => inner.addItems(listId, batch);

  @override
  Future<List<ShoppingListModel>> lists() => inner.lists();
}

/// Offline: the add only shows a pending row.
class _PendingWriter extends _Writer {
  @override
  Future<void> addItem(
    String listId, {
    required String name,
    required double quantity,
    String? unit,
  }) async {
    items
        .putIfAbsent(listId, () => [])
        .add(
          ShoppingItemModel(
            id: 'pending-1',
            listId: listId,
            name: name,
            quantity: quantity,
            createdAt: _t0,
            updatedAt: _t0,
          ),
        );
  }

  @override
  Future<List<ShoppingItemModel>> itemsOf(String listId) async => const [];
}

/// Offline with the F1 queue: an add shows a row with a device-made id and
/// its write waits; updates and moves wait too.
class _QueuedWriter extends _Writer {
  @override
  Future<void> addItem(
    String listId, {
    required String name,
    required double quantity,
    String? unit,
  }) async {
    final row = item(
      'local-${queue.length}',
      name,
      list: listId,
      quantity: quantity,
    );
    queue.add(
      ItemWrite.add(
        placeholder: row,
        request: {'name': name, 'quantity': quantity},
      ),
    );
  }

  @override
  Future<void> updateItem(
    String listId,
    String itemId,
    Map<String, dynamic> updates,
  ) async {
    await super.updateItem(listId, itemId, updates);
    queue.add(
      ItemWrite.update(listId: listId, itemId: itemId, columns: updates),
    );
  }

  @override
  Future<void> setChecked(String listId, String itemId, bool checked) async {
    await super.setChecked(listId, itemId, checked);
    queue.add(
      ItemWrite.update(
        listId: listId,
        itemId: itemId,
        columns: {'is_checked': checked},
      ),
    );
  }

  @override
  Future<void> moveItem(
    String fromListId,
    String toListId,
    String itemId,
  ) async {
    await super.moveItem(fromListId, toListId, itemId);
    queue.add(
      ItemWrite.update(
        listId: fromListId,
        itemId: itemId,
        columns: {'list_id': toListId},
      ),
    );
  }
}

/// Offline, and the list is not open: nothing shows the new row, the
/// server does not have it yet, only the queue knows it.
class _HiddenQueuedWriter extends _Writer {
  @override
  List<ShoppingItemModel>? shownItems(String listId) => null;

  @override
  Future<void> addItem(
    String listId, {
    required String name,
    required double quantity,
    String? unit,
  }) async {
    final now = _t0;
    queue.add(
      ItemWrite.add(
        placeholder: ShoppingItemModel(
          id: 'local-${queue.length}',
          listId: listId,
          name: name,
          quantity: quantity,
          createdAt: now,
          updatedAt: now,
        ),
        request: {'name': name, 'quantity': quantity},
      ),
    );
  }
}

/// Offline with the F1 queue: an item whose open row is on the list raises
/// that row (`ItemWrite.increase`). [showsList] false: the list is not
/// loaded on the device; [failReads]: the rows cannot be read.
class _RaisingWriter extends _Writer {
  _RaisingWriter({this.showsList = true});

  final bool showsList;
  bool failReads = false;

  @override
  Future<List<ShoppingItemModel>> itemsOf(String listId) async {
    if (failReads) throw Exception('offline');
    return super.itemsOf(listId);
  }

  @override
  List<ShoppingItemModel>? shownItems(String listId) =>
      showsList ? items[listId] : null;

  @override
  Future<void> addItem(
    String listId, {
    required String name,
    required double quantity,
    String? unit,
  }) async {
    final target = items[listId]!.firstWhere(
      (i) => !i.isChecked && i.name == name,
    );
    if (showsList) {
      _replace(listId, target.copyWith(quantity: target.quantity + quantity));
    }
    queue.add(
      ItemWrite.increase(
        listId: listId,
        itemId: target.id,
        delta: quantity,
        fallback: ShoppingItemModel(
          id: 'fallback-1',
          listId: listId,
          name: name,
          quantity: quantity,
          createdAt: _t0,
          updatedAt: _t0,
        ),
        request: {'name': name, 'quantity': quantity},
      ),
    );
  }
}
