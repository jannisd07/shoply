import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:shoply/data/models/shopping_list_model.dart';
import 'package:shoply/data/repositories/item_batch.dart';
import 'package:shoply/data/repositories/list_repository.dart';
import 'package:shoply/presentation/screens/lists/widgets/all_lists_data.dart';
import 'package:shoply/presentation/screens/lists/widgets/share_members.dart';
import 'package:shoply/presentation/state/items_provider.dart';
import 'package:shoply/presentation/state/lists_provider.dart';

/// Everything the list overview, Neue Liste, Teilen, Beitreten and
/// Listen-Info write, in one place so the screens stay testable
/// ([listActionsProvider] is overridden in tests). All writes go through
/// [ListsNotifier], [ListRepository] and [ItemRepository].
class ListActions {
  ListActions(this._ref);

  final Ref _ref;

  ListsNotifier get _lists => _ref.read(listsNotifierProvider.notifier);

  /// Reloads the lists (pull to refresh).
  Future<void> refreshLists() => _lists.loadLists();

  /// Creates a list and gives it [colorHex] (`#RRGGBB`). The colour is
  /// best effort: a failure there keeps the new list.
  Future<ShoppingListModel> createList(String name, {String? colorHex}) async {
    final list = await _lists.createList(name);
    if (colorHex == null) return list;
    try {
      await _lists.saveBackground(list.id, 'color', colorHex, null);
    } catch (e) {
      debugPrint('⚠️ [LIST_ACTIONS] Colour of the new list not saved: $e');
    }
    return list;
  }

  Future<void> rename(String listId, String name) =>
      _lists.updateList(listId, {'name': name});

  /// Gives the list a palette colour; the photo, if any, is dropped.
  Future<void> setColor(String listId, String colorHex) =>
      _lists.saveBackground(listId, 'color', colorHex, null);

  Future<void> deleteList(String listId) => _lists.deleteList(listId);

  Future<void> leaveList(String listId) async {
    await _ref.read(listRepositoryProvider).leaveList(listId);
    await _lists.loadLists();
  }

  /// The owner takes [userId] off [listId]; the member list reloads.
  /// Throws when that did not happen ([ListRepository.removeMember]).
  Future<void> removeMember(String listId, String userId) async {
    await _ref.read(listRepositoryProvider).removeMember(listId, userId);
    _ref.invalidate(listMembersProvider(listId));
  }

  /// A new share code (the old code and links stop working).
  Future<String> generateShareCode(String listId) =>
      _lists.generateShareCode(listId);

  /// Joins by code (normalised by [ListRepository.normalizeShareCode]);
  /// null when it is no valid code or no list has it. The lists reload.
  Future<ShoppingListModel?> joinWithCode(String code) =>
      _lists.joinListWithCode(code);

  /// [joinWithCode] plus whether the person was added (false: already on
  /// the list), for the join link screen.
  Future<ListJoin?> joinWithCodeResult(String code) =>
      _lists.joinListWithCodeResult(code);

  /// Puts a quick re-add item on [listId]; returns the undo token.
  Future<String> addItem(String listId, QuickAddSuggestion suggestion) async {
    final result = await _ref.read(itemRepositoryProvider).addItems(listId, [
      NewItem(
        name: suggestion.name,
        quantity: suggestion.quantity,
        category: suggestion.categoryId,
      ),
    ]);
    unawaited(_lists.loadLists());
    return result.token;
  }

  Future<void> undoAdd(String token) async {
    await _ref.read(itemRepositoryProvider).undoAddItems(token);
    unawaited(_lists.loadLists());
  }
}

/// The writes of the list screens; overridden in tests.
final listActionsProvider = Provider<ListActions>((ref) => ListActions(ref));
