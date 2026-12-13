// Audit fix O2 (audit-ios P1-5): "Auf die Liste" out of the offers answers in
// the frame of the tap, not after the server. The row is optimistic, so the
// toast comes with it; its "Widerrufen" is always truthful: it waits for the
// save and removes the new row, puts back the quantity of a row the add
// joined (and says so), stops an add that has not been written yet, or says
// honestly that it could not undo. Which row that is comes from
// `ItemsNotifier.addItem` (G4 C1), never from the list. A failed save turns
// the toast into "Nicht hinzugefügt", unless she had already taken it back.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shoply/data/models/shopping_item_model.dart';
import 'package:shoply/data/models/store_offer.dart';
import 'package:shoply/data/repositories/item_batch.dart' show ItemPrice;
import 'package:shoply/presentation/screens/offers/offer_actions.dart';

import 'offer_test_harness.dart';

/// What the add turns out to be once [_SlowItems.release] completes.
enum _Save {
  /// A new row `saved-1`.
  fresh,

  /// The add joined `old-1`, a row the list had before the add (quantity
  /// 1, see [_oldOats]), which now has the added quantity on top.
  merge,

  /// Saved, but the notifier hands back no row.
  lost,

  /// The write fails (offline): the optimistic row goes again.
  fail,
}

/// The row a [_Save.merge] joins: on the list before the add. Ticked off,
/// so the offer still takes the add path (an open "Haferflocken" would get
/// the offer attached); this fake joins it anyway, as a stand-in for the
/// notifier joining an open row of the same name and unit.
ShoppingItemModel get _oldOats => ShoppingItemModel(
  id: 'old-1',
  listId: testListId,
  name: 'Haferflocken',
  isChecked: true,
  createdAt: DateTime(2026, 11, 1),
  updatedAt: DateTime(2026, 11, 1),
);

/// Puts the offer on the list like `ItemsNotifier.addItem`, but only once
/// [release] completes: the optimistic row first, then [save], and hands
/// back the row the add became.
class _SlowItems extends RecordingItemsNotifier {
  _SlowItems(super.items, {this.save = _Save.fresh, this.also = const []});

  final _Save save;

  /// Rows realtime brings together with the save (another member's), after
  /// the saved rows; one with an id already on the list replaces it.
  final List<ShoppingItemModel> also;
  final release = Completer<void>();

  /// Ends a load that was still running ([_LoadingItems]).
  void finishLoading(List<ShoppingItemModel> items) =>
      state = AsyncData(items);

  /// Like `ItemsNotifier.setPrice`: a placeholder `pending-…` row is not on
  /// the server yet, so its price cannot be saved.
  @override
  Future<String> setPrice(String itemId, ItemPrice price) async {
    if (itemId.startsWith('pending-')) throw Exception('row not saved yet');
    return super.setPrice(itemId, price);
  }

  List<ShoppingItemModel> _withRealtime(List<ShoppingItemModel> rows) => [
    for (final r in rows)
      if (!also.any((a) => a.id == r.id)) r,
    ...also,
  ];

  @override
  Future<ShoppingItemModel?> addItem({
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
    void Function(ShoppingItemModel shown)? onShown,
  }) async {
    added.add((
      name: name,
      quantity: quantity,
      unit: unit,
      price: price,
      retailer: priceRetailer,
    ));
    // Like `ItemsNotifier._mutate`: the optimistic row only on a list that
    // has loaded, and a failed write puts back only what was there.
    final before = state.valueOrNull;
    final base = before ?? const <ShoppingItemModel>[];
    final now = DateTime.now();
    ShoppingItemModel row(String id, double qty, DateTime created) =>
        ShoppingItemModel(
          id: id,
          listId: testListId,
          name: name,
          quantity: qty,
          unit: unit,
          createdAt: created,
          updatedAt: now,
        );
    if (before != null) {
      state = AsyncData([...before, row('pending-1', quantity, now)]);
    }
    await release.future;
    switch (save) {
      case _Save.fail:
        if (before != null) state = AsyncData(before);
        throw Exception('offline');
      case _Save.fresh:
        final saved = row('saved-1', quantity, now);
        state = AsyncData(_withRealtime([...base, saved]));
        return saved;
      case _Save.merge:
        final joined = row('old-1', 1 + quantity, DateTime(2026, 11, 1));
        state = AsyncData(
          _withRealtime([
            for (final r in base)
              if (r.id != joined.id) r,
            joined,
          ]),
        );
        return joined;
      case _Save.lost:
        state = AsyncData(_withRealtime(base));
        return null;
    }
  }
}

/// A list that was never open: its items are still loading.
class _LoadingItems extends _SlowItems {
  _LoadingItems() : super(const []) {
    state = const AsyncLoading();
  }
}

final StoreOffer _oats = testOffer(
  id: 40,
  product: 'Zarte Haferflocken',
  brand: 'Crownfield',
  price: 0.59,
  oldPrice: null,
  volume: 0.5,
  unit: 'kg',
);

const _added = 'Haferflocken auf Wocheneinkauf';
const _merged =
    'Haferflocken stand schon auf Wocheneinkauf. Die Menge ist wieder wie '
    'vorher, der Angebotspreis bleibt eingetragen.';
const _undoFailed =
    'Das Rückgängigmachen hat nicht geklappt. Haferflocken bleibt auf '
    'Wocheneinkauf.';

/// A button on `/` that runs [action] with its context.
Future<void> _pumpButton(
  WidgetTester tester,
  RecordingItemsNotifier notifier,
  void Function(BuildContext context) action,
) => pumpOffers(
  tester,
  Builder(
    builder: (context) => TextButton(
      onPressed: () => action(context),
      child: const Text('add'),
    ),
  ),
  overrides: offersOn(notifier: notifier),
);

void _addOats(BuildContext context) => unawaited(
  addOfferToList(
    context,
    listId: testListId,
    name: 'Haferflocken',
    offer: _oats,
    listName: 'Wocheneinkauf',
    otherList: true,
  ),
);

/// [_addOats] that keeps what each add returns in [results].
void Function(BuildContext context) _addOatsInto(List<bool> results) =>
    (context) => unawaited(
      addOfferToList(
        context,
        listId: testListId,
        name: 'Haferflocken',
        offer: _oats,
        listName: 'Wocheneinkauf',
        otherList: true,
      ).then(results.add),
    );

/// Another "Haferflocken" row, changed just now (made now unless
/// [created]).
ShoppingItemModel _oatsRow(
  String id, {
  double quantity = 1,
  String? unit,
  bool checked = false,
  DateTime? created,
}) {
  final now = DateTime.now();
  return ShoppingItemModel(
    id: id,
    listId: testListId,
    name: 'Haferflocken',
    quantity: quantity,
    unit: unit,
    isChecked: checked,
    createdAt: created ?? now,
    updatedAt: now,
  );
}

/// Lets the save land and taps "Widerrufen" on the toast that is still up.
Future<void> _saveThenUndo(WidgetTester tester, _SlowItems notifier) async {
  notifier.release.complete();
  await tester.pump();
  await tester.pump();
  await tester.tap(find.text('Widerrufen'));
  await tester.pumpAndSettle();
}

/// Taps "add" and lets the toast come in (the server has not answered).
/// The toast's spring starts outside a frame, so its clock starts at the
/// next one: one frame to start it, then time to come to rest. Until then
/// the toast is still transparent and a tab bar lower, where a tap on
/// "Widerrufen" lands on the page behind it.
Future<void> _tapAdd(WidgetTester tester) async {
  await tester.tap(find.text('add'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  // A tap that misses fails right there, never later as a wrong result.
  setUpAll(() => WidgetController.hitTestWarningShouldBeFatal = true);
  tearDownAll(() => WidgetController.hitTestWarningShouldBeFatal = false);

  testWidgets('the toast comes in the frame of the tap, before the server', (
    tester,
  ) async {
    final notifier = _SlowItems(const []);
    await _pumpButton(tester, notifier, _addOats);
    await tester.tap(find.text('add'));
    await tester.pump();
    expect(notifier.added.single.name, 'Haferflocken');
    expect(find.text(_added), findsOneWidget);
    expect(find.text('Widerrufen'), findsOneWidget);

    notifier.release.complete();
    await tester.pumpAndSettle();
    expect(find.text(_added), findsOneWidget);
    expect(notifier.deleted, isEmpty);
  });

  testWidgets('"Widerrufen" before the save waits and then removes the row', (
    tester,
  ) async {
    final notifier = _SlowItems(const []);
    await _pumpButton(tester, notifier, _addOats);
    await _tapAdd(tester);
    await tester.tap(find.text('Widerrufen'));
    await tester.pump();
    expect(notifier.deleted, isEmpty, reason: 'the row is not saved yet');

    notifier.release.complete();
    await tester.pumpAndSettle();
    expect(notifier.deleted, ['saved-1']);
    expect(find.text(_undoFailed), findsNothing);
  });

  testWidgets('a merge, undone after the save: the quantity goes back', (
    tester,
  ) async {
    final notifier = _SlowItems([_oldOats], save: _Save.merge);
    await _pumpButton(tester, notifier, _addOats);
    await _tapAdd(tester);
    notifier.release.complete();
    await tester.pump();
    await tester.pump();
    expect(find.text('Widerrufen'), findsOneWidget, reason: 'still truthful');

    await tester.tap(find.text('Widerrufen'));
    await tester.pumpAndSettle();
    expect(notifier.deleted, isEmpty, reason: 'never the row that was there');
    expect(notifier.updates.single.$1, 'old-1');
    expect(notifier.updates.single.$2, {'quantity': 1.0});
    expect(find.text(_merged), findsOneWidget);
  });

  testWidgets('a merge, undone before the save: the quantity goes back too', (
    tester,
  ) async {
    final notifier = _SlowItems([_oldOats], save: _Save.merge);
    await _pumpButton(tester, notifier, _addOats);
    await _tapAdd(tester);
    await tester.tap(find.text('Widerrufen'));
    await tester.pump();
    expect(notifier.updates, isEmpty, reason: 'waits for the save');

    notifier.release.complete();
    await tester.pumpAndSettle();
    expect(notifier.deleted, isEmpty);
    expect(notifier.updates.single.$1, 'old-1');
    expect(notifier.updates.single.$2, {'quantity': 1.0});
    expect(find.text(_merged), findsOneWidget);
  });

  // G4 C1: the row comes from the notifier. Guessed by name, unit, time and
  // quantity, the other member's identical row (arriving last) was taken.
  testWidgets("another member's identical row made a moment ago stays", (
    tester,
  ) async {
    final notifier = _SlowItems(const [], also: [_oatsRow('other-1')]);
    await _pumpButton(tester, notifier, _addOats);
    await _tapAdd(tester);
    await _saveThenUndo(tester, notifier);
    expect(
      notifier.deleted,
      ['saved-1'],
      reason: 'the other member\'s Haferflocken stays',
    );
    expect(notifier.updates, isEmpty);
  });

  testWidgets('a merge is told by the row the notifier hands back', (
    tester,
  ) async {
    // Realtime brings another member's row with the joined row's quantity:
    // still the joined row "old-1" is the one that goes back.
    final notifier = _SlowItems(
      [_oldOats],
      save: _Save.merge,
      also: [_oatsRow('other-1', quantity: 2)],
    );
    await _pumpButton(tester, notifier, _addOats);
    await _tapAdd(tester);
    await _saveThenUndo(tester, notifier);
    expect(notifier.deleted, isEmpty);
    expect(notifier.updates.single.$1, 'old-1');
    expect(notifier.updates.single.$2, {'quantity': 1.0});
    expect(find.text(_merged), findsOneWidget);
  });

  testWidgets('no row to take back: the toast drops "Widerrufen"', (
    tester,
  ) async {
    final notifier = _SlowItems(const [], save: _Save.lost);
    await _pumpButton(tester, notifier, _addOats);
    await _tapAdd(tester);
    notifier.release.complete();
    await tester.pump();
    await tester.pump();
    expect(find.text(_added), findsOneWidget);
    expect(find.text('Widerrufen'), findsNothing, reason: 'nothing to undo');
  });

  testWidgets('no row to take back after an early undo: said honestly', (
    tester,
  ) async {
    final notifier = _SlowItems(const [], save: _Save.lost);
    await _pumpButton(tester, notifier, _addOats);
    await _tapAdd(tester);
    await tester.tap(find.text('Widerrufen'));
    await tester.pump();
    notifier.release.complete();
    await tester.pumpAndSettle();
    expect(find.text(_undoFailed), findsOneWidget, reason: 'never silent');
    expect(notifier.deleted, isEmpty);
    expect(notifier.updates, isEmpty);
  });

  testWidgets('a failed save turns the toast into "Nicht hinzugefügt"', (
    tester,
  ) async {
    final notifier = _SlowItems(const [], save: _Save.fail);
    await _pumpButton(tester, notifier, _addOats);
    await tester.tap(find.text('add'));
    await tester.pump();
    expect(find.text(_added), findsOneWidget);

    notifier.release.complete();
    await tester.pumpAndSettle();
    expect(find.text('Nicht hinzugefügt'), findsOneWidget);
    expect(find.text('Erneut versuchen'), findsOneWidget);
    expect(find.text(_added), findsNothing);
  });

  testWidgets('a failed save after an early undo needs no error', (
    tester,
  ) async {
    final notifier = _SlowItems(const [], save: _Save.fail);
    await _pumpButton(tester, notifier, _addOats);
    await _tapAdd(tester);
    await tester.tap(find.text('Widerrufen'));
    await tester.pump();
    notifier.release.complete();
    await tester.pumpAndSettle();
    expect(find.text('Nicht hinzugefügt'), findsNothing, reason: 'as asked');
    expect(find.text(_undoFailed), findsNothing);
  });

  testWidgets('a list that still loads says so at once, then attaches', (
    tester,
  ) async {
    final notifier = _LoadingItems();
    await _pumpButton(tester, notifier, _addOats);
    await tester.tap(find.text('add'));
    await tester.pump();
    expect(
      find.text(_added),
      findsOneWidget,
      reason: 'feedback while the list loads',
    );
    expect(notifier.added, isEmpty, reason: 'waits for the list first');

    notifier.finishLoading([testItem('h', 'Haferflocken')]);
    await tester.pumpAndSettle();
    expect(notifier.added, isEmpty, reason: 'never a second Haferflocken');
    expect(notifier.updates.single.$1, 'h');
    expect(
      find.text('Angebot an Haferflocken auf Wocheneinkauf angehängt'),
      findsOneWidget,
    );
  });

  testWidgets('"Widerrufen" while the list still loads adds nothing', (
    tester,
  ) async {
    final notifier = _LoadingItems();
    await _pumpButton(tester, notifier, _addOats);
    await _tapAdd(tester);
    await tester.tap(find.text('Widerrufen'));
    await tester.pump();

    notifier.finishLoading(const []);
    await tester.pumpAndSettle();
    expect(notifier.added, isEmpty);
    expect(notifier.updates, isEmpty);
    expect(find.text(_undoFailed), findsNothing);
  });

  testWidgets('"Angebot gilt dort nicht" answers at once as well', (
    tester,
  ) async {
    final notifier = _SlowItems(const []);
    await _pumpButton(
      tester,
      notifier,
      (context) => unawaited(
        addWithoutOffer(
          context,
          listId: testListId,
          listName: 'Wocheneinkauf',
          name: 'Haferflocken',
          offer: testOffer(retailer: 'rewe'),
        ),
      ),
    );
    await tester.tap(find.text('add'));
    await tester.pump();
    const message = 'Haferflocken auf Wocheneinkauf · Angebot gilt nur bei REWE';
    expect(find.text(message), findsOneWidget);
    expect(find.text('Widerrufen'), findsOneWidget);

    notifier.release.complete();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Widerrufen'));
    await tester.pumpAndSettle();
    expect(notifier.deleted, ['saved-1']);
  });

  testWidgets('"Angebot gilt dort nicht", merged: no word about a price', (
    tester,
  ) async {
    final notifier = _SlowItems([_oldOats], save: _Save.merge);
    await _pumpButton(
      tester,
      notifier,
      (context) => unawaited(
        addWithoutOffer(
          context,
          listId: testListId,
          listName: 'Wocheneinkauf',
          name: 'Haferflocken',
          offer: testOffer(retailer: 'rewe'),
        ),
      ),
    );
    await _tapAdd(tester);
    notifier.release.complete();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Widerrufen'));
    await tester.pumpAndSettle();
    expect(notifier.deleted, isEmpty);
    expect(notifier.updates.single.$1, 'old-1');
    expect(notifier.updates.single.$2, {'quantity': 1.0});
    expect(
      find.text(
        'Haferflocken stand schon auf Wocheneinkauf. Die Menge ist wieder wie '
        'vorher.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Angebotspreis'), findsNothing);
  });

  // Final review F3, minor 1: undo never touches a row that was there
  // before, is ticked off or belongs to someone else.
  group('undo finds the right row', () {
    testWidgets('a row of another unit made a moment ago stays', (
      tester,
    ) async {
      final notifier = _SlowItems(
        const [],
        also: [_oatsRow('other-g', unit: 'g')],
      );
      await _pumpButton(tester, notifier, _addOats);
      await _tapAdd(tester);
      await _saveThenUndo(tester, notifier);
      expect(
        notifier.deleted,
        ['saved-1'],
        reason: 'the other member\'s Haferflocken in g stay',
      );
      expect(notifier.updates, isEmpty);
    });

    testWidgets('a merge never shrinks a row of another unit', (tester) async {
      final notifier = _SlowItems(
        [_oldOats],
        save: _Save.merge,
        also: [
          _oatsRow(
            'other-g',
            quantity: 500,
            unit: 'g',
            created: DateTime(2026, 11, 1),
          ),
        ],
      );
      await _pumpButton(tester, notifier, _addOats);
      await _tapAdd(tester);
      await _saveThenUndo(tester, notifier);
      expect(notifier.deleted, isEmpty);
      expect(notifier.updates.single.$1, 'old-1');
      expect(notifier.updates.single.$2, {'quantity': 1.0});
      expect(find.text(_merged), findsOneWidget);
    });

    testWidgets('a row ticked off a moment ago stays', (tester) async {
      final notifier = _SlowItems(
        const [],
        also: [_oatsRow('other-done', checked: true)],
      );
      await _pumpButton(tester, notifier, _addOats);
      await _tapAdd(tester);
      await _saveThenUndo(tester, notifier);
      expect(notifier.deleted, ['saved-1']);
    });

    testWidgets('a row that was on the list before the add stays', (
      tester,
    ) async {
      // Ticked off when she tapped (so the add is a new row); another
      // member puts it back while the add saves.
      final notifier = _SlowItems(
        [_oatsRow('h', checked: true)],
        also: [_oatsRow('h')],
      );
      await _pumpButton(tester, notifier, _addOats);
      await _tapAdd(tester);
      expect(notifier.added, hasLength(1), reason: 'a ticked row is not open');
      await _saveThenUndo(tester, notifier);
      expect(notifier.deleted, ['saved-1'], reason: 'never the row "h"');
    });
  });

  // Final review F3, minor 3: an add taken back while it saved is no add,
  // so S9 does not attach the offer to a row that is gone.
  group('"Widerrufen" during the save', () {
    testWidgets('"Auf die Liste" reports nothing added', (tester) async {
      final notifier = _SlowItems(const []);
      final results = <bool>[];
      await _pumpButton(tester, notifier, _addOatsInto(results));
      await _tapAdd(tester);
      await tester.tap(find.text('Widerrufen'));
      await tester.pump();
      notifier.release.complete();
      await tester.pumpAndSettle();
      expect(notifier.deleted, ['saved-1']);
      expect(results, [false]);
    });

    testWidgets('"Angebot gilt dort nicht" reports nothing added', (
      tester,
    ) async {
      final notifier = _SlowItems(const []);
      final results = <bool>[];
      await _pumpButton(
        tester,
        notifier,
        (context) => unawaited(
          addWithoutOffer(
            context,
            listId: testListId,
            listName: 'Wocheneinkauf',
            name: 'Haferflocken',
            offer: testOffer(retailer: 'rewe'),
          ).then(results.add),
        ),
      );
      await _tapAdd(tester);
      await tester.tap(find.text('Widerrufen'));
      await tester.pump();
      notifier.release.complete();
      await tester.pumpAndSettle();
      expect(notifier.deleted, ['saved-1']);
      expect(results, [false]);
    });
  });

  // Final review F3, minor 4: a double tap found the first tap's
  // `pending-…` row, took the attach path and said "Preis nicht
  // gespeichert" with a retry that always failed.
  testWidgets('a second tap while the first add saves is ignored', (
    tester,
  ) async {
    final notifier = _SlowItems(const []);
    final results = <bool>[];
    await _pumpButton(tester, notifier, _addOatsInto(results));
    await _tapAdd(tester);
    await _tapAdd(tester);
    expect(notifier.added, hasLength(1), reason: 'one Haferflocken');
    expect(results, [false], reason: 'the second tap added nothing');
    expect(find.text(_added), findsOneWidget, reason: 'the first toast stays');

    notifier.release.complete();
    await tester.pumpAndSettle();
    expect(find.text('Preis nicht gespeichert'), findsNothing);
    expect(notifier.updates, isEmpty, reason: 'no price on a pending row');
    expect(results, [false, true]);
    expect(find.text('Widerrufen'), findsOneWidget, reason: 'still undoable');

    // Once saved, the next tap attaches the offer to the saved row.
    await _tapAdd(tester);
    await tester.pumpAndSettle();
    expect(notifier.added, hasLength(1));
    expect(notifier.updates.single.$1, 'saved-1');
    expect(
      find.text('Angebot an Haferflocken auf Wocheneinkauf angehängt'),
      findsOneWidget,
    );
  });
}
