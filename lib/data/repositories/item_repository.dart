import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shoply/core/localization/app_translations.dart';
import 'package:shoply/data/models/shopping_item_model.dart';
import 'package:shoply/data/repositories/item_batch.dart';
import 'package:shoply/data/repositories/realtime_echo_filter.dart';
import 'package:shoply/data/services/ai_categorization_service.dart';
import 'package:shoply/data/services/language_detection_service.dart';
import 'package:shoply/data/services/push_notification_service.dart';
import 'package:shoply/data/services/supabase_service.dart';
import 'package:shoply/data/services/trip_money_format.dart'
    show pushLanguageCode;
import 'package:supabase_flutter/supabase_flutter.dart';

export 'package:shoply/data/repositories/item_batch.dart';

class ItemRepository {
  static final ItemRepository instance = ItemRepository();
  final SupabaseService _supabase;
  final AiCategorizationService _categories = AiCategorizationService.instance;
  final Map<String, RealtimeChannel> _channels = {};

  /// Rows this repository wrote whose Realtime echo needs no reload: only
  /// writes whose saved row the caller puts on screen itself (the write
  /// queue's insert/update/delete, restore and prices). Batch adds and
  /// [addItem] are left out on purpose: their callers (Avo, recipes, quick
  /// re-add) do not all update an open list and rely on the echo.
  final RealtimeEchoFilter _echoes;

  ItemRepository({SupabaseService? supabase, RealtimeEchoFilter? echoFilter})
    : _supabase = supabase ?? SupabaseService.instance,
      _echoes = echoFilter ?? RealtimeEchoFilter();

  /// Get current user ID
  String? get currentUserId => _supabase.currentUser?.id;

  /// Get the name of a shopping list
  Future<String?> getListName(String listId) async {
    try {
      final response = await _supabase
          .from('shopping_lists')
          .select('name')
          .eq('id', listId)
          .single();
      return response['name'] as String?;
    } catch (e) {
      debugPrint('⚠️ [ITEM_REPO] Failed to get list name: ${e.runtimeType}');
      return null;
    }
  }

  /// Get all items for a list: manually ordered items first (by
  /// `order_index`), then never-ordered ones in creation order. Sorted in SQL
  /// so the order is total and identical on every reload.
  Future<List<ShoppingItemModel>> getListItems(String listId) async {
    final response = await _supabase
        .from('shopping_items')
        .select()
        .eq('list_id', listId)
        .order('order_index', ascending: true, nullsFirst: false)
        .order('created_at', ascending: true);

    return (response as List)
        .map((json) => ShoppingItemModel.fromJson(json))
        .toList();
  }

  /// All items of several lists in one query (e.g. home-screen candidate
  /// scans), instead of one [getListItems] round trip per list.
  Future<List<ShoppingItemModel>> getItemsForLists(List<String> listIds) async {
    if (listIds.isEmpty) return const [];
    final response = await _supabase
        .from('shopping_items')
        .select()
        .inFilter('list_id', listIds)
        .order('order_index', ascending: true, nullsFirst: false)
        .order('created_at', ascending: true);

    return (response as List)
        .map((json) => ShoppingItemModel.fromJson(json))
        .toList();
  }

  /// Add a new item to a list.
  ///
  /// Merges into an existing unchecked item with the same name and unit,
  /// categorizes locally at once when [category] is null (Claude refines it
  /// in the background), and parses amount
  /// and unit out of the text (e.g. "2 cups flour") when none were given.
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
    debugPrint('🔵 [ITEM_REPO] addItem → list $listId');

    final userId = _supabase.currentUser?.id;
    if (userId == null) {
      debugPrint('❌ [ITEM_REPO] User not authenticated');
      throw Exception('User not authenticated');
    }

    // 🧠 AUTO-PARSE: only worth an LLM round trip when the text contains a
    // number at all — a plain name like "Milch" has nothing to parse.
    String parsedName = name;
    double parsedQuantity = quantity;
    String? parsedUnit = unit;

    if (autoParse &&
        quantity == 1.0 &&
        unit == null &&
        _containsDigit.hasMatch(name)) {
      try {
        final parsed = await _categories.parseIngredient(name);
        parsedName = parsed['name'] as String? ?? name;
        parsedQuantity = (parsed['amount'] as num?)?.toDouble() ?? 1.0;
        parsedUnit = parsed['unit'] as String?;

        // Convert "pcs" to null for cleaner display
        if (parsedUnit == 'pcs' || parsedUnit == 'pc') {
          parsedUnit = null;
        }

        debugPrint('✅ [ITEM_REPO] Parsed the amount and unit');
      } catch (e) {
        debugPrint(
          '⚠️ [ITEM_REPO] Auto-parse failed, using original: ${e.runtimeType}',
        );
      }
    }

    // 🔍 MERGE: an unchecked item with the same name AND unit absorbs the new
    // quantity ("2 kg" + "500 g" must not become "502 kg").
    try {
      final existingItems = await _supabase
          .from('shopping_items')
          .select()
          .eq('list_id', listId)
          .eq('is_checked', false)
          .ilike('name', _escapeLikePattern(parsedName.trim()));

      final sameUnit = (existingItems as List)
          .map((json) => ShoppingItemModel.fromJson(json))
          .where((i) => _normalizeUnit(i.unit) == _normalizeUnit(parsedUnit));

      if (sameUnit.isNotEmpty) {
        final existingItem = sameUnit.first;
        final newQuantity = existingItem.quantity + parsedQuantity;

        debugPrint('🔄 [ITEM_REPO] Merging into an open item of the same name');

        final updatedResponse = await _supabase
            .from('shopping_items')
            .update({
              'quantity': newQuantity,
              'updated_at': DateTime.now().toIso8601String(),
              if (price != null)
                ..._priceFields(
                  price,
                  priceCurrency,
                  priceRetailer,
                  priceUnit,
                  priceOldValue,
                ),
            })
            .eq('id', existingItem.id)
            .select()
            .single();

        await _touchList(listId);
        return ShoppingItemModel.fromJson(updatedResponse);
      }
    } catch (e) {
      debugPrint(
        '⚠️ [ITEM_REPO] Error checking for existing item: $e - will create new item',
      );
    }

    // Without a category the item gets the local answer at once (never
    // waits for the network); Claude refines it in the background.
    final String finalCategory =
        category ?? _categories.categorizeLocal(parsedName);
    final refine = category == null;

    try {
      final response = await _supabase
          .from('shopping_items')
          .insert({
            'list_id': listId,
            'name': parsedName,
            'quantity': parsedQuantity,
            'unit': parsedUnit,
            'category':
                finalCategory, // Legacy field - kept for backward compatibility
            'category_id': finalCategory,
            'language': LanguageDetectionService.detectLanguage(parsedName),
            'notes': notes,
            'is_diet_warning': isDietWarning,
            'barcode': barcode,
            'added_by': userId,
            if (price != null)
              ..._priceFields(
                price,
                priceCurrency,
                priceRetailer,
                priceUnit,
                priceOldValue,
              ),
          })
          .select()
          .single();

      await _touchList(listId);
      final model = ShoppingItemModel.fromJson(response);
      if (refine) {
        unawaited(_refineInBackground(model.id, parsedName, finalCategory));
      }

      // 🔔 The "item added" notification is sent by the caller
      // (ItemsNotifier.addItem → sendItemAddedNotification), not from here,
      // to avoid duplicates when other addItem() callers exist.
      return model;
    } catch (e) {
      debugPrint('❌ [ITEM_REPO] Database insert failed: ${e.runtimeType}');
      rethrow;
    }
  }

  /// Inserts one item as a row of its own, with the row id [id] made on the
  /// device (the write queue's adds): never merged into an existing item,
  /// so later writes of the queue reach exactly this row, and a repeated
  /// insert of the same [id] fails with 23505 instead of adding a second
  /// row or doubling an amount. [id] null lets the server pick one.
  ///
  /// Like [addItem] it parses amount and unit out of the text when none
  /// were given and [autoParse] is set, categorizes locally at once when
  /// [category] is null and refines it in the background. Sends no push.
  /// Throws an [AuthException] when nobody is signed in.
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
    final userId = _supabase.currentUser?.id;
    if (userId == null) throw const AuthException('User not authenticated');

    var parsedName = name;
    var parsedQuantity = quantity;
    var parsedUnit = unit;
    if (autoParse &&
        quantity == 1.0 &&
        unit == null &&
        _containsDigit.hasMatch(name)) {
      try {
        final parsed = await _categories.parseIngredient(name);
        parsedName = parsed['name'] as String? ?? name;
        parsedQuantity = (parsed['amount'] as num?)?.toDouble() ?? 1.0;
        parsedUnit = parsed['unit'] as String?;
        if (parsedUnit == 'pcs' || parsedUnit == 'pc') parsedUnit = null;
      } catch (e) {
        debugPrint('⚠️ [ITEM_REPO] Auto-parse failed: ${e.runtimeType}');
      }
    }

    final finalCategory = category ?? _categories.categorizeLocal(parsedName);
    final response = await _supabase
        .from('shopping_items')
        .insert({
          'id': ?id,
          'list_id': listId,
          'name': parsedName,
          'quantity': parsedQuantity,
          'unit': parsedUnit,
          'category': finalCategory,
          'category_id': finalCategory,
          'language': LanguageDetectionService.detectLanguage(parsedName),
          'notes': notes,
          'is_diet_warning': isDietWarning,
          'barcode': barcode,
          'added_by': userId,
          if (price != null)
            ..._priceFields(
              price,
              priceCurrency,
              priceRetailer,
              priceUnit,
              priceOldValue,
            ),
        })
        .select()
        .single();
    final model = ShoppingItemModel.fromJson(response);
    _echoes.rememberRow(model);
    await _touchList(listId);
    if (category == null) {
      unawaited(_refineInBackground(model.id, parsedName, finalCategory));
    }
    return model;
  }

  /// The row [id], or null when it does not exist (or is not visible).
  Future<ShoppingItemModel?> getItem(String id) async {
    final row = await _supabase
        .from('shopping_items')
        .select()
        .eq('id', id)
        .maybeSingle();
    return row == null ? null : ShoppingItemModel.fromJson(row);
  }

  /// Puts several items on [listId] at once, in one insert plus one update
  /// per merged item (Wochenplan, "Zutaten auf die Liste", import).
  ///
  /// Items with the same name and unit as an unchecked item on the list are
  /// merged into it; the batch itself is combined first. Missing categories
  /// are set in the background, so the call returns as soon as the rows are
  /// written. Keep the returned token to offer "Widerrufen".
  Future<AddItemsResult> addItems(String listId, List<NewItem> items) =>
      _addItems(listId, items, skipOpenDuplicates: false);

  /// Like [addItems], but items that already stand open on the list are
  /// left out instead of merged ("Alle wieder auf die Liste", A-V19); the
  /// result names them in `skipped`. A separate method so the fakes that
  /// override [addItems] keep compiling.
  Future<AddItemsResult> addItemsSkippingOpen(
    String listId,
    List<NewItem> items,
  ) => _addItems(listId, items, skipOpenDuplicates: true);

  Future<AddItemsResult> _addItems(
    String listId,
    List<NewItem> items, {
    required bool skipOpenDuplicates,
  }) async {
    final userId = _supabase.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    final existing = await _supabase
        .from('shopping_items')
        .select()
        .eq('list_id', listId)
        .eq('is_checked', false);
    final existingItems = (existing as List)
        .map((json) => ShoppingItemModel.fromJson(json))
        .toList();
    final plan = AddItemsPlan.of(
      existingItems,
      items,
      skipOpenDuplicates: skipOpenDuplicates,
    );

    final changed = <ShoppingItemModel>[];
    final previousQuantities = <String, double>{};
    final previousPrices = <String, Map<String, dynamic>>{};
    for (final entry in plan.merges.entries) {
      final item = existingItems.firstWhere((i) => i.id == entry.key);
      previousQuantities[item.id] = item.quantity;
      final mergePrice = plan.mergePrices[item.id];
      if (mergePrice != null) {
        previousPrices[item.id] = ItemPrice.columnsOf(item);
      }
      final updated = await _supabase
          .from('shopping_items')
          .update({
            'quantity': item.quantity + entry.value,
            'updated_at': DateTime.now().toIso8601String(),
            if (mergePrice != null) ...mergePrice.toColumns(),
          })
          .eq('id', item.id)
          .select()
          .single();
      changed.add(ShoppingItemModel.fromJson(updated));
    }

    final insertedIds = <String>[];
    if (plan.inserts.isNotEmpty) {
      final rows = await _supabase.from('shopping_items').insert([
        for (final item in plan.inserts)
          {
            'list_id': listId,
            'name': item.name,
            'quantity': item.quantity,
            'unit': item.unit,
            'category': item.category ?? _categories.categorizeLocal(item.name),
            'category_id':
                item.category ?? _categories.categorizeLocal(item.name),
            'language': LanguageDetectionService.detectLanguage(item.name),
            'notes': item.notes,
            'added_by': userId,
            if (item.price != null) ...item.price!.toColumns(),
          },
      ]).select();
      for (final json in rows as List) {
        final model = ShoppingItemModel.fromJson(json);
        insertedIds.add(model.id);
        changed.add(model);
      }
    }
    await _touchList(listId);

    final token =
        '${DateTime.now().microsecondsSinceEpoch}-${insertedIds.length}';
    _batches[token] = _AddBatch(
      listId,
      insertedIds,
      previousQuantities,
      previousPrices,
    );
    while (_batches.length > _maxUndoBatches) {
      _batches.remove(_batches.keys.first);
    }

    final uncategorized = [
      for (final m in changed)
        if (insertedIds.contains(m.id) &&
            plan.inserts.any((i) => i.name == m.name && i.category == null))
          m,
    ];
    if (uncategorized.isNotEmpty) {
      unawaited(_categorizeInBackground(uncategorized));
    }
    return AddItemsResult(token: token, items: changed, skipped: plan.skipped);
  }

  /// Takes back a batch from [addItems]: deletes its new rows and restores
  /// merged quantities. Does nothing for an unknown or already used token.
  Future<void> undoAddItems(String token) async {
    final batch = _batches.remove(token);
    if (batch == null) return;
    if (batch.insertedIds.isNotEmpty) {
      await _supabase
          .from('shopping_items')
          .delete()
          .inFilter('id', batch.insertedIds);
    }
    for (final entry in batch.previousQuantities.entries) {
      await _supabase
          .from('shopping_items')
          .update({
            'quantity': entry.value,
            'updated_at': DateTime.now().toIso8601String(),
            ...?batch.previousPrices[entry.key],
          })
          .eq('id', entry.key);
    }
    await _touchList(batch.listId);
  }

  /// Attaches [price] (an offer or a manual price) to the item [itemId],
  /// replacing any price it has. One write through the same path as
  /// [updateItem]; list members see it through Realtime. Keep the returned
  /// token to offer "Widerrufen" ([undoPriceChange]).
  Future<PriceChangeResult> setItemPrice(String itemId, ItemPrice price) =>
      _changePrice(itemId, price.toColumns());

  /// Removes the price from the item [itemId] (all six price columns become
  /// null). Keep the returned token to offer "Widerrufen".
  Future<PriceChangeResult> clearItemPrice(String itemId) =>
      _changePrice(itemId, ItemPrice.clearedColumns);

  /// Restores the price an item had before [setItemPrice] or
  /// [clearItemPrice].
  ///
  /// Writes only while the item still carries the price that change set (or
  /// still has none, after a clear): a later price change by this person or
  /// another member is never overwritten. Returns whether the old price was
  /// restored; false for an unknown or already used token, a deleted item or
  /// a price that changed in between.
  Future<bool> undoPriceChange(String token) async {
    final change = _priceChanges.remove(token);
    if (change == null) return false;
    final current = await _supabase
        .from('shopping_items')
        .select()
        .eq('id', change.itemId)
        .maybeSingle();
    if (current == null) return false;
    if (!change.stillApplies(ShoppingItemModel.fromJson(current))) return false;
    final restored = await _supabase
        .from('shopping_items')
        .update({
          ...change.previous,
          'updated_at': DateTime.now().toIso8601String(),
        })
        .eq('id', change.itemId)
        .select('list_id')
        .maybeSingle();
    if (restored == null) return false;
    await _touchList(restored['list_id'] as String);
    return true;
  }

  Future<PriceChangeResult> _changePrice(
    String itemId,
    Map<String, dynamic> columns,
  ) async {
    final before = await _supabase
        .from('shopping_items')
        .select()
        .eq('id', itemId)
        .single();
    final previous = ItemPrice.columnsOf(ShoppingItemModel.fromJson(before));

    final item = await updateItem(itemId, {
      ...columns,
      'updated_at': DateTime.now().toIso8601String(),
    });

    final token = '${DateTime.now().microsecondsSinceEpoch}-price-$itemId';
    _priceChanges[token] = _PriceChange(itemId, previous, item);
    while (_priceChanges.length > _maxUndoBatches) {
      _priceChanges.remove(_priceChanges.keys.first);
    }
    return PriceChangeResult(token: token, item: item);
  }

  static final Map<String, _PriceChange> _priceChanges = {};

  static const _maxUndoBatches = 10;
  static final Map<String, _AddBatch> _batches = {};

  Future<void> _categorizeInBackground(List<ShoppingItemModel> items) async {
    final categories = await _categories.categorizeBatch([
      for (final item in items) item.name,
    ]);
    for (final item in items) {
      final category = categories[item.name];
      if (category == null || category == item.category) continue;
      await _saveCategory(item.id, item.name, category);
    }
  }

  /// Stores Claude's better answer for one item when it differs from the
  /// local one the item was saved with.
  Future<void> _refineInBackground(
    String itemId,
    String name,
    String localCategory,
  ) async {
    final refined = await _categories.refineCategory(name);
    if (refined == null || refined == localCategory) return;
    await _saveCategory(itemId, name, refined);
  }

  Future<void> _saveCategory(
    String itemId,
    String name,
    String category,
  ) async {
    try {
      await _supabase
          .from('shopping_items')
          .update({'category': category, 'category_id': category})
          .eq('id', itemId);
    } catch (e) {
      debugPrint('⚠️ [ITEM_REPO] Background category failed: ${e.runtimeType}');
    }
  }

  static final _containsDigit = RegExp(r'\d');

  static String _normalizeUnit(String? unit) =>
      (unit ?? '').trim().toLowerCase();

  /// `ilike` treats `%` and `_` as wildcards; escape them so a name is
  /// matched literally (still case-insensitively).
  static String _escapeLikePattern(String value) =>
      value.replaceAllMapped(RegExp(r'[\\%_]'), (m) => '\\${m[0]}');

  static Map<String, dynamic> _priceFields(
    double price,
    String? currency,
    String? retailer,
    String? unit,
    double? oldValue,
  ) => {
    'price': price,
    'price_currency': currency ?? 'EUR',
    'price_retailer': retailer,
    'price_unit': unit,
    'price_updated_at': DateTime.now().toIso8601String(),
    'price_old_value': oldValue,
  };

  /// Update an item. Its Realtime echo triggers no reload: the caller (the
  /// write queue, prices) puts the returned row on screen itself. A move to
  /// another list keeps the echo: the target list's notifier never sees
  /// the write and learns of the row only through it.
  Future<ShoppingItemModel> updateItem(
    String itemId,
    Map<String, dynamic> updates,
  ) => _update(itemId, updates, rememberEcho: !updates.containsKey('list_id'));

  /// [updateItem] for callers that do not put the row on screen themselves
  /// (an open list then reloads on the Realtime echo, as before).
  Future<ShoppingItemModel> updateItemKeepingEcho(
    String itemId,
    Map<String, dynamic> updates,
  ) => _update(itemId, updates, rememberEcho: false);

  Future<ShoppingItemModel> _update(
    String itemId,
    Map<String, dynamic> updates, {
    required bool rememberEcho,
  }) async {
    final response = await _supabase
        .from('shopping_items')
        .update(updates)
        .eq('id', itemId)
        .select()
        .single();

    final item = ShoppingItemModel.fromJson(response);
    if (rememberEcho) _echoes.rememberRow(item);
    await _touchList(item.listId);
    return item;
  }

  /// Toggle item checked status. Other list members are notified in the
  /// background; the caller never waits on the push fan-out.
  Future<ShoppingItemModel> toggleItemChecked(
    String itemId,
    bool isChecked,
  ) async {
    // Direct callers (Avo) do not update an open list: keep the echo.
    final updatedItem = await _update(itemId, {
      'is_checked': isChecked,
      'checked_at': isChecked ? DateTime.now().toIso8601String() : null,
    }, rememberEcho: false);

    _notifyListMembers(
      listId: updatedItem.listId,
      textKey: isChecked ? 'notif_item_checked' : 'notif_item_unchecked',
      itemName: updatedItem.name,
      data: {
        'type': 'item_toggled',
        'listId': updatedItem.listId,
        'isChecked': isChecked,
      },
    );
    return updatedItem;
  }

  /// Delete an item. One round trip returns the deleted row's list and name
  /// for the list timestamp and the (background) member notification.
  Future<void> deleteItem(String itemId) async {
    final deleted = await _supabase
        .from('shopping_items')
        .delete()
        .eq('id', itemId)
        .select('list_id, name')
        .maybeSingle();
    // Already gone (e.g. removed by another member).
    if (deleted == null) return;
    _echoes.rememberDelete(itemId);

    final listId = deleted['list_id'] as String;
    final itemName = deleted['name'] as String;
    await _touchList(listId);

    _notifyListMembers(
      listId: listId,
      textKey: 'notif_item_removed',
      itemName: itemName,
      data: {'type': 'item_deleted', 'listId': listId},
    );
  }

  /// Puts a deleted row back with its own id and every column it had
  /// (name, amount, unit, category, note, position, checked state, price,
  /// `created_at`, `added_by`): "Widerrufen" after the delete already
  /// reached the server. Sends no push. Throws when the server refuses it
  /// (for example a policy that does not allow the id or `added_by`); the
  /// caller then adds the item as a new row instead.
  Future<ShoppingItemModel> restoreItem(ShoppingItemModel item) async {
    final row = {
      ...item.toJson(),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    // Only sent when the row had it: the column is not in every schema.
    if (row['sort_order'] == null) row.remove('sort_order');
    final response = await _supabase
        .from('shopping_items')
        .insert(row)
        .select()
        .single();
    final restored = ShoppingItemModel.fromJson(response);
    _echoes.rememberRow(restored);
    await _touchList(item.listId);
    return restored;
  }

  /// Deletes the items [ids] of [listId] in one call, touches the list once
  /// and sends no push per item (A-V23: the checked items after a trip;
  /// the trip push says enough). Ids of other lists are never touched.
  Future<void> removeItems(String listId, Iterable<String> ids) async {
    final unique = ids.toSet().toList();
    if (unique.isEmpty) return;
    await _supabase
        .from('shopping_items')
        .delete()
        .eq('list_id', listId)
        .inFilter('id', unique);
    await _touchList(listId);
  }

  /// Persist new `order_index` values ({itemId: index}) concurrently, then
  /// touch the list once. Callers pass only the rows whose index changed.
  Future<void> updateOrderIndexes(
    String listId,
    Map<String, int> orderById,
  ) async {
    if (orderById.isEmpty) return;
    await Future.wait([
      for (final entry in orderById.entries)
        _supabase
            .from('shopping_items')
            .update({'order_index': entry.value})
            .eq('id', entry.key),
    ]);
    await _touchList(listId);
  }

  /// Updates the updated_at timestamp of the list
  Future<void> _touchList(String listId) async {
    try {
      await _supabase
          .from('shopping_lists')
          .update({'updated_at': DateTime.now().toUtc().toIso8601String()})
          .eq('id', listId);
    } catch (e) {
      debugPrint('⚠️ [ITEM_REPO] Failed to touch list: ${e.runtimeType}');
    }
  }

  /// Subscribe to item changes for a specific list.
  ///
  /// [hasItem] says whether an item id is on the open list. With it the
  /// channel also hears deletes of `shopping_items` without a filter:
  /// Postgres Changes cannot filter DELETE events (Supabase docs,
  /// "Delete events are not filterable", whatever the replica identity), so
  /// a partner's delete stayed on screen (G12-B). Such an event comes for
  /// every deleted item (RLS does not apply to DELETE events, they carry
  /// only the id); only ids of this list count, see [deleteListener].
  void subscribeToItemChanges(
    String listId,
    void Function() onUpdate, {
    bool Function(String itemId)? hasItem,
  }) {
    // Don't create duplicate subscriptions
    if (_channels.containsKey(listId)) return;

    var channel = _supabase.client.channel('shopping_items_$listId');
    if (hasItem != null) {
      channel = channel.onPostgresChanges(
        event: PostgresChangeEvent.delete,
        schema: 'public',
        table: 'shopping_items',
        callback: deleteListener(
          hasItem: hasItem,
          isOwnEcho: _isOwnEcho,
          onUpdate: onUpdate,
        ),
      );
    }
    _channels[listId] = channel
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'shopping_items',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'list_id',
            value: listId,
          ),
          callback: (payload) {
            if (_isOwnEcho(payload)) {
              debugPrint('🔵 [ITEM_REPO] Skipped realtime echo of own write');
              return;
            }
            onUpdate();
          },
        )
        .subscribe(reloadOnJoin(onUpdate));
    debugPrint('✅ [ITEM_REPO] Realtime subscription opened for list $listId');
  }

  /// The callback for unfiltered DELETE events of `shopping_items`: only an
  /// id on the open list ([hasItem]) that this device did not delete itself
  /// ([isOwnEcho]) reloads ([onUpdate]). Ids of other lists are ignored
  /// without a log line.
  @visibleForTesting
  static void Function(PostgresChangePayload payload) deleteListener({
    required bool Function(String itemId) hasItem,
    required bool Function(PostgresChangePayload payload) isOwnEcho,
    required void Function() onUpdate,
  }) => (payload) {
    final id = payload.oldRecord['id'];
    if (id is! String || !hasItem(id)) return;
    if (isOwnEcho(payload)) return;
    onUpdate();
  };

  /// The status callback of a list channel: every `subscribed` counts as a
  /// change ([onUpdate] reloads). Realtime delivers only what happens after
  /// the join, which comes some 100 ms after the list's first load, and
  /// after a rejoin (app back from the background, network back) it does
  /// not replay what was missed. Until G10 the echo of the next own write
  /// covered both by chance. Costs one load per opening of a list.
  @visibleForTesting
  static void Function(RealtimeSubscribeStatus status, Object? error)
  reloadOnJoin(void Function() onUpdate) => (status, _) {
    if (status != RealtimeSubscribeStatus.subscribed) return;
    debugPrint('🔵 [ITEM_REPO] Realtime joined, reloading the list');
    onUpdate();
  };

  /// Whether [payload] only echoes a row this repository just wrote and
  /// remembered. Any doubt (unknown event, unreadable row) means no.
  bool _isOwnEcho(PostgresChangePayload payload) {
    try {
      final type = switch (payload.eventType) {
        PostgresChangeEvent.insert => EchoEventType.insert,
        PostgresChangeEvent.update => EchoEventType.update,
        PostgresChangeEvent.delete => EchoEventType.delete,
        PostgresChangeEvent.all => EchoEventType.other,
      };
      return _echoes.isEcho(type, payload.newRecord, payload.oldRecord);
    } catch (e) {
      debugPrint('⚠️ [ITEM_REPO] Echo check failed: ${e.runtimeType}');
      return false;
    }
  }

  /// Unsubscribe from item changes for a specific list
  void unsubscribeFromItemChanges(String listId) {
    final channel = _channels.remove(listId);
    if (channel != null) {
      channel.unsubscribe();
      debugPrint(
        '🔵 [ITEM_REPO] Realtime subscription closed for list $listId',
      );
    }
  }

  /// Notify the other list members that [item] was checked off or opened
  /// again (a check-off sent by the write queue). Fire-and-forget.
  void sendItemToggledNotification(ShoppingItemModel item) {
    _notifyListMembers(
      listId: item.listId,
      textKey: item.isChecked ? 'notif_item_checked' : 'notif_item_unchecked',
      itemName: item.name,
      data: {
        'type': 'item_toggled',
        'listId': item.listId,
        'isChecked': item.isChecked,
      },
    );
  }

  /// Notify the other list members that an item was added. Fire-and-forget.
  void sendItemAddedNotification({
    required String listId,
    required String itemName,
  }) {
    _notifyListMembers(
      listId: listId,
      textKey: 'notif_item_added',
      itemName: itemName,
      data: {'type': 'list_update', 'listId': listId},
    );
  }

  /// Text of an item push ("Kim hat „Milch“ abgehakt"): [textKey] with
  /// `{name}` and `{item}`, in [language] (the sender's app language, like
  /// the other pushes from this device). A name that is empty or an e-mail
  /// address becomes "Jemand"/"Someone".
  @visibleForTesting
  static String itemPushBody({
    required String language,
    required String textKey,
    required String? actorName,
    required String itemName,
  }) => AppTranslations.get(
    textKey,
    language,
    params: {
      'name':
          PushNotificationService.personNameForPush(actorName) ??
          AppTranslations.get('notif_someone', language),
      'item': itemName,
    },
  );

  /// Push "[actor] did X" ([textKey], see [itemPushBody]) to every member of
  /// [listId] except the current user, titled with the list name. Runs in
  /// the background and never throws: a failed notification must not fail
  /// or delay the item write.
  void _notifyListMembers({
    required String listId,
    required String textKey,
    required String itemName,
    required Map<String, dynamic> data,
  }) {
    if (!(Platform.isIOS || Platform.isAndroid)) return;
    final userId = currentUserId;
    if (userId == null) return;

    unawaited(() async {
      try {
        final results = await Future.wait([
          _supabase
              .from('shopping_lists')
              .select('name')
              .eq('id', listId)
              .single(),
          _supabase
              .from('users')
              .select('display_name')
              .eq('id', userId)
              .maybeSingle(),
        ]);
        final listName = results[0]!['name'] as String;

        await PushNotificationService.instance.sendToListMembers(
          listId: listId,
          excludeUserId: userId,
          title: listName,
          body: itemPushBody(
            language: pushLanguageCode(),
            textKey: textKey,
            actorName: results[1]?['display_name'] as String?,
            itemName: itemName,
          ),
          data: data,
        );
      } catch (e) {
        debugPrint(
          '❌ [ITEM_REPO] Failed to notify list members: ${e.runtimeType}',
        );
      }
    }());
  }
}

class _AddBatch {
  _AddBatch(
    this.listId,
    this.insertedIds,
    this.previousQuantities,
    this.previousPrices,
  );

  final String listId;
  final List<String> insertedIds;
  final Map<String, double> previousQuantities;

  /// Price columns of merged items whose price the batch replaced.
  final Map<String, Map<String, dynamic>> previousPrices;
}

class _PriceChange {
  _PriceChange(this.itemId, this.previous, this.applied);

  final String itemId;

  /// The item as the change left it.
  final ShoppingItemModel applied;

  /// Whether [now] still has the price this change set.
  bool stillApplies(ShoppingItemModel now) {
    if (now.price != applied.price ||
        now.priceRetailer != applied.priceRetailer ||
        now.priceOldValue != applied.priceOldValue) {
      return false;
    }
    final a = applied.priceUpdatedAt;
    final b = now.priceUpdatedAt;
    if (a == null || b == null) return a == b;
    return a.isAtSameMomentAs(b);
  }

  /// The six price columns before the change (all null for "no price").
  final Map<String, dynamic> previous;
}
