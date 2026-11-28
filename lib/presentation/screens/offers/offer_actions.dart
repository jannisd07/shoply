/// What a person does with an offer (S3–S6): take its price for an item,
/// remove that price again, hide the offer for the item, put it on a list.
/// Every write is optimistic through the list's items notifier (prices via
/// A's `setPrice` / `clearPrice` / `undoPrice`), shows an undo toast and, when it fails, rolls back with the error haptic and a
/// "Erneut versuchen" toast (`angebote.md` 3.6, 3.7). No success haptic:
/// money is no success moment.
library;

import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/localization/localization_helper.dart';
import 'package:shoply/data/models/shopping_item_model.dart';
import 'package:shoply/data/models/store_offer.dart';
import 'package:shoply/data/repositories/item_batch.dart' show ItemPrice;
import 'package:shoply/data/services/store_chain_directory.dart';
import 'package:shoply/presentation/providers/offer_display_prefs_provider.dart';
import 'package:shoply/presentation/providers/offer_lookup_provider.dart';
import 'package:shoply/presentation/screens/offers/offer_text.dart';
import 'package:shoply/presentation/state/items_provider.dart';
import 'package:shoply/presentation/widgets/design/undo_toast.dart';

/// How long an add waits for the items of a list that is not open yet.
const Duration _itemsWait = Duration(seconds: 3);

/// How long "Nicht dieses Angebot" holds for an offer without an end date.
const Duration _declineWithoutEnd = Duration(days: 7);

/// A row created this long before the add counts as the one just added
/// (server clocks drift a little).
const Duration _addedWindow = Duration(minutes: 1);

/// Quantities closer than this are the same (they are doubles).
const double _quantityTolerance = 0.0001;

/// The price an offer writes onto an item (A-D1 `ItemPrice`). The market is
/// stored in the directory's spelling ("Lidl", "Aldi Süd"), which the trip
/// history reads back as the chain.
ItemPrice offerItemPrice(StoreOffer offer) => ItemPrice(
  price: offer.price,
  retailer: offerStoreName(offer),
  unit: offer.unitSizeLabel ?? offer.unitShortName,
  oldValue: offer.regularPrice,
);

/// Whether [item] carries the price of [offer] ("Preis übernommen").
bool isOfferPriceTaken(ShoppingItemModel item, StoreOffer offer) {
  final price = item.price;
  if (price == null || (price - offer.price).abs() >= 0.005) return false;
  final retailer = item.priceRetailer?.trim() ?? '';
  final chain = offerChainId(offer);
  if (retailer.isEmpty || chain == null) return false;
  return matchChain(retailer) == chain || retailer.toLowerCase() == chain;
}

/// The root navigator's context: toasts outlive the screen that asked.
BuildContext _toastContext(BuildContext context) =>
    Navigator.of(context, rootNavigator: true).context;

/// Remembers [offer] for the detail screen; call before opening it.
void rememberOffer(BuildContext context, StoreOffer offer) =>
    ProviderScope.containerOf(
      context,
      listen: false,
    ).read(offerCacheProvider).remember(offer);

/// Sets [price] on [item] (null removes it) through Teil A's optimistic
/// `ItemsNotifier.setPrice` / `clearPrice` and shows [message] with undo
/// (`undoPrice`, which puts the old price back only while the item still
/// has this one). On failure the row rolls back (the notifier does that),
/// the toast says "Preis nicht gespeichert" with a retry and the result is
/// false.
Future<bool> _writePrice(
  BuildContext context, {
  required String listId,
  required ShoppingItemModel item,
  required ItemPrice? price,
  required String message,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final notifier = container.read(itemsNotifierProvider(listId).notifier);
  final toastContext = _toastContext(context);
  final write = price == null
      ? notifier.clearPrice(item.id)
      : notifier.setPrice(item.id, price);
  AvoToast.show(
    toastContext,
    message: message,
    actionLabel: toastContext.tr('common_undo'),
    onAction: () =>
        unawaited(_quietly(write.then((token) => notifier.undoPrice(token)))),
  );
  try {
    await write;
    return true;
  } catch (e) {
    debugPrint('❌ [OFFERS] Price of an item not saved: $e');
    unawaited(AvoHaptics.error());
    if (!toastContext.mounted) return false;
    AvoToast.show(
      toastContext,
      message: toastContext.tr('offer_toast_price_failed'),
      actionLabel: toastContext.tr('common_try_again'),
      onAction: () {
        if (!toastContext.mounted) return;
        unawaited(
          _writePrice(
            toastContext,
            listId: listId,
            item: item,
            price: price,
            message: message,
          ),
        );
      },
    );
    return false;
  }
}

Future<void> _quietly(Future<void> write) async {
  try {
    await write;
  } catch (e) {
    debugPrint('❌ [OFFERS] Undo not saved: $e');
  }
}

/// "Preis bei Milch eintragen": [offer]'s price, market, pack and "statt"
/// price go onto [item]; toast "Preis bei Milch eingetragen · Widerrufen".
Future<void> takeOfferPrice(
  BuildContext context, {
  required String listId,
  required ShoppingItemModel item,
  required StoreOffer offer,
}) => _writePrice(
  context,
  listId: listId,
  item: item,
  price: offerItemPrice(offer),
  message: context.tr('offer_toast_price_taken', params: {'item': item.name}),
).then((_) {});

/// "Preis wieder entfernen"; toast "Preis bei Milch entfernt".
Future<void> removeOfferPrice(
  BuildContext context, {
  required String listId,
  required ShoppingItemModel item,
}) => _writePrice(
  context,
  listId: listId,
  item: item,
  price: null,
  message: context.tr('offer_toast_price_removed', params: {'item': item.name}),
).then((_) {});

/// "Dieses Angebot ausblenden": [offer] is hidden for [item] until it ends;
/// toast "Angebot für Milch ausgeblendet · Widerrufen".
Future<void> declineOffer(
  BuildContext context, {
  required ShoppingItemModel item,
  required StoreOffer offer,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final prefs = container.read(offerDisplayPrefsProvider.notifier);
  final now = container.read(offerClockProvider)();
  final toastContext = _toastContext(context);
  AvoToast.show(
    toastContext,
    message: toastContext.tr(
      'offer_toast_offer_hidden',
      params: {'item': item.name},
    ),
    actionLabel: toastContext.tr('common_undo'),
    onAction: () => unawaited(prefs.undecline(item.id)),
  );
  await prefs.decline(
    item.id,
    offer.id,
    offer.validTo ?? now.add(_declineWithoutEnd),
  );
}

/// Puts [offer] on [listId] as [name] ("Milch", as typed; not the product
/// name): an open item of that name gets the offer attached, otherwise a
/// new item with [quantity] and [unit] and the offer's price is added.
///
/// [listName] set: toast "Milch auf Wocheneinkauf · Widerrufen" for a new
/// item; an attached offer says "Angebot an Milch angehängt", or with
/// [otherList] (put on from outside the list, S10) "Angebot an Milch auf
/// Wocheneinkauf angehängt". A list whose items have not loaded yet is read
/// first (up to 3 s), so an open "Milch" is never added a second time.
///
/// The toast comes in the frame of the tap, never after the server: the row
/// is optimistic (`ItemsNotifier.addItem`), so the toast appears with it.
/// Its "Widerrufen" is always truthful ([_undoAdd]): tapped before the list
/// even loaded, nothing is written; tapped before or after the save, it
/// waits for the save and removes the new row, or, when the server merged
/// into a "Milch" that was already there, puts that row's quantity back and
/// says so. A list that still has to load first shows the toast at once too
/// and swaps it in place for the attach toast when "Milch" turns out to be
/// on it. Once saved, VoiceOver hears "Milch hinzugefügt, im Angebot" or
/// "Angebot an Milch angehängt" (not after an undo). Returns (once saved)
/// false when nothing was added: the write failed (the toast then turns
/// into "Nicht hinzugefügt" or "Preis nicht gespeichert", unless she had
/// already taken it back), she tapped "Widerrufen" while it saved, or the
/// same item is still being put on that list (a double tap: the first add
/// answers, the second is ignored). The caller then keeps what was typed
/// and builds nothing on it.
Future<bool> addOfferToList(
  BuildContext context, {
  required String listId,
  required String name,
  required StoreOffer offer,
  double quantity = 1,
  String? unit,
  String? listName,
  bool otherList = false,
}) => _once(
  context,
  listId,
  name,
  () => _addOfferToList(
    context,
    listId: listId,
    name: name,
    offer: offer,
    quantity: quantity,
    unit: unit,
    listName: listName,
    otherList: otherList,
  ),
);

/// The names being put on a list right now, per list (its items notifier).
final Expando<Set<String>> _addsInFlight = Expando('offer adds in flight');

/// Runs [add] unless [name] is already being put on [listId]: while the
/// first add saves, its optimistic `pending-…` row would count as the open
/// item, and a price cannot be saved on a row the server does not have yet
/// (a false "Preis nicht gespeichert" whose retry always fails). Ignored,
/// the second tap adds nothing and returns false; the first one's toast
/// stays.
Future<bool> _once(
  BuildContext context,
  String listId,
  String name,
  Future<bool> Function() add,
) async {
  final notifier = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(itemsNotifierProvider(listId).notifier);
  final inFlight = _addsInFlight[notifier] ??= <String>{};
  final key = name.trim().toLowerCase();
  if (!inFlight.add(key)) {
    debugPrint('🔵 [OFFERS] Second add of an item ignored, the first saves');
    return false;
  }
  try {
    return await add();
  } finally {
    inFlight.remove(key);
  }
}

Future<bool> _addOfferToList(
  BuildContext context, {
  required String listId,
  required String name,
  required StoreOffer offer,
  required double quantity,
  required String? unit,
  required String? listName,
  required bool otherList,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final notifier = container.read(itemsNotifierProvider(listId).notifier);
  final toastContext = _toastContext(context);
  final direction = Directionality.of(context);
  final trimmed = name.trim();
  final key = trimmed.toLowerCase();
  final addedMessage = listName == null
      ? null
      : toastContext.tr(
          'offer_toast_added_list',
          params: {'item': trimmed, 'list': listName},
        );
  final known = _knownItems(container, listId);
  // What the save turns out to be, for the toast's "Widerrufen".
  final outcome = Completer<_SavedAdd?>();
  outcome.future.ignore();
  _AddUndo? undo;
  void showToast() {
    if (addedMessage == null || undo != null) return;
    undo = _showAddedToast(
      toastContext,
      message: addedMessage,
      notifier: notifier,
      item: trimmed,
      listName: listName!,
      quantity: quantity,
      saved: outcome.future,
      // The offer's price was written onto the merged row and stays.
      mergedKey: 'offer_toast_undo_merged',
    );
  }

  // Feedback while the list's items still load (up to [_itemsWait]).
  if (known == null) showToast();
  final items = known ?? await _loadItems(container, listId);
  if (!toastContext.mounted || (undo?.undone ?? false)) {
    // Gone, or taken back before anything was written: add nothing.
    outcome.completeError(const _NotAdded());
    return false;
  }
  final open = items
      .where((i) => !i.isChecked && i.name.trim().toLowerCase() == key)
      .firstOrNull;

  if (open != null) {
    // The attach toast (with its own undo) replaces the first one.
    outcome.completeError(const _NotAdded());
    final attached = otherList && listName != null
        ? toastContext.tr(
            'offer_toast_attached_list',
            params: {'item': open.name, 'list': listName},
          )
        : toastContext.tr('offer_toast_attached', params: {'item': open.name});
    final saved = await _writePrice(
      toastContext,
      listId: listId,
      item: open,
      price: offerItemPrice(offer),
      message: attached,
    );
    // Said once it is saved: "Angebot an Milch angehängt".
    if (saved && toastContext.mounted) {
      _announce(toastContext, attached, direction);
    }
    return saved;
  }

  final started = DateTime.now();
  final before = _rowIds(container, listId);
  final price = offerItemPrice(offer);
  // Optimistic: the row is on the list from this call on, so the toast
  // says so now and does not wait for the server.
  final write = notifier.addItem(
    name: trimmed,
    quantity: quantity,
    unit: unit,
    price: price.price,
    priceCurrency: price.currency,
    priceRetailer: price.retailer,
    priceUnit: price.unit,
    priceOldValue: price.oldValue,
    autoParse: false,
  );
  showToast();
  unawaited(
    write.then(
      (_) => outcome.complete(
        _savedRow(
          container,
          listId,
          key: key,
          unit: unit,
          started: started,
          quantity: quantity,
          before: before,
        ),
      ),
      onError: (Object _) => outcome.completeError(const _NotAdded()),
    ),
  );
  try {
    await write;
  } catch (e) {
    debugPrint('❌ [OFFERS] Offer not put on the list: $e');
    // Taken back already: not added is what she asked for.
    if (undo?.undone ?? false) return false;
    unawaited(AvoHaptics.error());
    if (toastContext.mounted) {
      AvoToast.show(
        toastContext,
        message: toastContext.tr('offer_toast_add_failed'),
        actionLabel: toastContext.tr('common_try_again'),
        onAction: () {
          if (!toastContext.mounted) return;
          unawaited(
            addOfferToList(
              toastContext,
              listId: listId,
              name: name,
              offer: offer,
              quantity: quantity,
              unit: unit,
              listName: listName,
              otherList: otherList,
            ),
          );
        },
      );
    }
    return false;
  }
  // Taken back while it saved: the toast's undo removes it again, so
  // nothing may build on it (S9 would attach the offer to a gone row).
  if (undo?.undone ?? false) return false;
  if (!toastContext.mounted) return true;
  _announce(
    toastContext,
    toastContext.tr('offer_suggest_added_a11y', params: {'item': trimmed}),
    direction,
  );
  return true;
}

/// An add that wrote nothing: taken back before the list loaded, the list
/// had the item already (attach), or the write failed.
class _NotAdded implements Exception {
  const _NotAdded();
}

/// What a saved add turned out to be: a new [row], or, [merged], the
/// existing row the server added the quantity to.
typedef _SavedAdd = ({ShoppingItemModel row, bool merged});

/// The add's row in the list once it is saved, among the open rows with
/// that name and [unit] (the server merges by both): a row that was not
/// there [before] the add, made after [started] with exactly the added
/// [quantity], else one changed after [started] (the server merged into
/// it; it is found by name, unit and time, the notifier does not hand the
/// saved row out), one the device did not know before first. A row made a
/// moment ago with another quantity counts as merged too: it is someone
/// else's that realtime had not brought yet, and undo must only take back
/// the added quantity, never delete it. Null when neither is found.
_SavedAdd? _savedRow(
  ProviderContainer container,
  String listId, {
  required String key,
  required String? unit,
  required DateTime started,
  required double quantity,
  required Set<String> before,
}) {
  final since = started.subtract(_addedWindow);
  final unitKey = _unitKey(unit);
  final rows =
      (container.read(itemsNotifierProvider(listId)).valueOrNull ??
              const <ShoppingItemModel>[])
          .where(
            (i) =>
                i.name.trim().toLowerCase() == key &&
                _unitKey(i.unit) == unitKey &&
                !i.isChecked &&
                !i.id.startsWith('pending-'),
          )
          .toList();
  final fresh = rows
      .where(
        (i) =>
            !before.contains(i.id) &&
            !i.createdAt.isBefore(since) &&
            (i.quantity - quantity).abs() < _quantityTolerance,
      )
      .lastOrNull;
  if (fresh != null) return (row: fresh, merged: false);
  final changed = rows.where((i) => !i.updatedAt.isBefore(since));
  // An open row the device knew takes the attach path, so a merge goes
  // into one realtime had not brought yet, rarely into one ticked off here
  // and put back meanwhile.
  final merged =
      changed.where((i) => !before.contains(i.id)).lastOrNull ??
      changed.lastOrNull;
  return merged == null ? null : (row: merged, merged: true);
}

/// A unit as the server's merge compares it ("kg " and "KG" are one, no
/// unit is "").
String _unitKey(String? unit) => (unit ?? '').trim().toLowerCase();

/// The ids on [listId] right now; taken before an add, none of them is the
/// add's new row.
Set<String> _rowIds(ProviderContainer container, String listId) => {
  for (final i
      in container.read(itemsNotifierProvider(listId)).valueOrNull ??
          const <ShoppingItemModel>[])
    i.id,
};

/// The toast's state: [undone] once "Widerrufen" was tapped, [gone] once
/// the toast left (time, swipe, replaced).
class _AddUndo {
  bool undone = false;
  bool gone = false;
}

/// "Milch auf Wocheneinkauf · Widerrufen", shown with the optimistic row
/// (or while the list loads). "Widerrufen" runs [_undoAdd] on [saved];
/// [mergedKey] is the toast for an undone merge. When the save found no row
/// to take back, the toast, if still up, drops its action. A failed save
/// replaces the toast with the error toast (caller).
_AddUndo _showAddedToast(
  BuildContext toastContext, {
  required String message,
  required ItemsNotifier notifier,
  required String item,
  required String listName,
  required double quantity,
  required Future<_SavedAdd?> saved,
  required String mergedKey,
}) {
  final undo = _AddUndo();
  AvoToast.show(
    toastContext,
    message: message,
    actionLabel: toastContext.tr('common_undo'),
    onAction: () {
      undo.undone = true;
      unawaited(
        _undoAdd(
          toastContext,
          notifier,
          saved,
          item: item,
          listName: listName,
          quantity: quantity,
          mergedKey: mergedKey,
        ),
      );
    },
    onDismissed: () => undo.gone = true,
  );
  unawaited(
    saved.then((row) {
      if (row != null || undo.gone || undo.undone || !toastContext.mounted) {
        return;
      }
      AvoToast.show(toastContext, message: message);
    }, onError: (Object _) {}),
  );
  return undo;
}

/// "Widerrufen" of an add, never a silent no-op. It waits for the save:
/// nothing written (taken back early, failed) → nothing to do; a new row →
/// removed; merged into an existing row → that row's quantity goes back to
/// what it was and the toast [mergedKey] says the item was already there
/// (with an offer: its price stays on it); anything that cannot be undone,
/// or an undo that does not save → "Das Rückgängigmachen hat nicht
/// geklappt. Milch bleibt auf …".
Future<void> _undoAdd(
  BuildContext toastContext,
  ItemsNotifier notifier,
  Future<_SavedAdd?> saved, {
  required String item,
  required String listName,
  required double quantity,
  required String mergedKey,
}) async {
  final _SavedAdd? result;
  try {
    result = await saved;
  } catch (_) {
    return; // Nothing was added, which is what undo wants.
  }
  final params = {'item': item, 'list': listName};
  try {
    if (result == null) throw StateError('the added row is not found');
    if (!result.merged) {
      await notifier.deleteItem(result.row.id);
      return;
    }
    final previous = result.row.quantity - quantity;
    if (previous <= 0) throw StateError('no quantity to go back to');
    await notifier.updateItem(result.row.id, {'quantity': previous});
    if (!toastContext.mounted) return;
    AvoToast.show(
      toastContext,
      message: toastContext.tr(mergedKey, params: params),
    );
  } catch (e) {
    debugPrint('❌ [OFFERS] Undo of an add not done: $e');
    if (!toastContext.mounted) return;
    AvoToast.show(
      toastContext,
      message: toastContext.tr('offer_toast_undo_failed', params: params),
    );
  }
}

/// The items of [listId] when there is nothing to wait for: loaded (the
/// list is open, or its items are cached on the device) or failed to load
/// (waiting brings nothing; the server merges into a row it has). Null
/// while they still load ([_loadItems]). Decided by the state, never by
/// whether the provider exists: the caller has read its notifier already,
/// which creates it, so a list that still loads would never be waited for.
List<ShoppingItemModel>? _knownItems(
  ProviderContainer container,
  String listId,
) {
  final now = container.read(itemsNotifierProvider(listId));
  if (now.hasValue || now.hasError) return now.valueOrNull ?? const [];
  return null;
}

/// Loads the items of a list that was not open yet, waiting up to
/// [_itemsWait] (empty when it does not load).
Future<List<ShoppingItemModel>> _loadItems(
  ProviderContainer container,
  String listId,
) async {
  final provider = itemsNotifierProvider(listId);
  final notifier = container.read(provider.notifier);
  try {
    final loaded = await notifier.stream
        .firstWhere((s) => s.hasValue || s.hasError)
        .timeout(_itemsWait);
    return loaded.valueOrNull ?? const [];
  } catch (_) {
    return container.read(provider).valueOrNull ?? const [];
  }
}

/// Puts [name] on [listId] without the offer, because [offer] does not
/// apply at that list's market (S10 "Angebot gilt dort nicht"): an open
/// item of that name stays as it is; toast "Haferflocken auf Wocheneinkauf
/// · Angebot gilt nur bei Lidl · Widerrufen", in the frame of the tap like
/// [addOfferToList], and false like it when nothing was added.
Future<bool> addWithoutOffer(
  BuildContext context, {
  required String listId,
  required String listName,
  required String name,
  required StoreOffer offer,
  double quantity = 1,
}) => _once(
  context,
  listId,
  name,
  () => _addWithoutOffer(
    context,
    listId: listId,
    listName: listName,
    name: name,
    offer: offer,
    quantity: quantity,
  ),
);

Future<bool> _addWithoutOffer(
  BuildContext context, {
  required String listId,
  required String listName,
  required String name,
  required StoreOffer offer,
  required double quantity,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final notifier = container.read(itemsNotifierProvider(listId).notifier);
  final toastContext = _toastContext(context);
  final trimmed = name.trim();
  final key = trimmed.toLowerCase();
  final message = toastContext.tr(
    'offer_toast_added_no_offer',
    params: {
      'item': trimmed,
      'list': listName,
      'store': offerStoreName(offer),
    },
  );
  final known = _knownItems(container, listId);
  final outcome = Completer<_SavedAdd?>();
  outcome.future.ignore();
  _AddUndo? undo;
  void showToast() => undo ??= _showAddedToast(
    toastContext,
    message: message,
    notifier: notifier,
    item: trimmed,
    listName: listName,
    quantity: quantity,
    saved: outcome.future,
    // No price is written here: the merge toast says nothing about one.
    mergedKey: 'offer_toast_undo_merged_no_price',
  );

  // Feedback at once, also while the list's items still load.
  if (known == null) showToast();
  final items = known ?? await _loadItems(container, listId);
  if (!toastContext.mounted || (undo?.undone ?? false)) {
    // Gone, or taken back before anything was written: add nothing.
    outcome.completeError(const _NotAdded());
    return false;
  }
  if (items.any((i) => !i.isChecked && i.name.trim().toLowerCase() == key)) {
    // Already on the list: nothing to add and nothing to take back.
    outcome.completeError(const _NotAdded());
    AvoToast.show(toastContext, message: message);
    return true;
  }
  final started = DateTime.now();
  final before = _rowIds(container, listId);
  // Optimistic like [addOfferToList]: the toast comes with the row.
  final write = notifier.addItem(
    name: trimmed,
    quantity: quantity,
    autoParse: false,
  );
  showToast();
  unawaited(
    write.then(
      (_) => outcome.complete(
        _savedRow(
          container,
          listId,
          key: key,
          unit: null,
          started: started,
          quantity: quantity,
          before: before,
        ),
      ),
      onError: (Object _) => outcome.completeError(const _NotAdded()),
    ),
  );
  try {
    await write;
  } catch (e) {
    debugPrint('❌ [OFFERS] Item not put on the list: $e');
    // Taken back already: not added is what she asked for.
    if (undo?.undone ?? false) return false;
    unawaited(AvoHaptics.error());
    if (toastContext.mounted) {
      AvoToast.show(
        toastContext,
        message: toastContext.tr('offer_toast_add_failed'),
        actionLabel: toastContext.tr('common_try_again'),
        onAction: () {
          if (!toastContext.mounted) return;
          unawaited(
            addWithoutOffer(
              toastContext,
              listId: listId,
              listName: listName,
              name: name,
              offer: offer,
              quantity: quantity,
            ),
          );
        },
      );
    }
    return false;
  }
  // Taken back while it saved: nothing stays added. VoiceOver already
  // heard the toast with this sentence.
  return !(undo?.undone ?? false);
}

void _announce(BuildContext context, String message, TextDirection direction) {
  final view = View.maybeOf(context);
  if (view == null) return;
  unawaited(SemanticsService.sendAnnouncement(view, message, direction));
}
