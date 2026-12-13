import 'package:shoply/core/modules/app_modules.dart';
import 'package:shoply/data/models/recipe.dart';
import 'package:shoply/data/models/shopping_item_model.dart';
import 'package:shoply/data/models/shopping_list_model.dart';
import 'package:shoply/data/services/avo_card_data.dart';
import 'package:shoply/data/services/avo_conversation.dart';
import 'package:shoply/data/services/avo_consents.dart';

export 'package:shoply/data/services/avo_card_data.dart';

// ════════════════════════════════════════════════════════════════════
// RESPONSE / PAYLOAD MODELS
// ════════════════════════════════════════════════════════════════════

class AvoResponse {
  final String message;
  final List<AvoWidgetPayload> payloads;
  final AvoExpressionType expression;

  /// Why the answer failed (server code such as `quota_exceeded`,
  /// `rate_limited`, `network_error`, `timeout`, `refused`, `unauthorized`,
  /// `ai_disabled`, or `generic`); null for an answer. The tab picks its
  /// error state from it, [message] is only the fallback text.
  final String? errorCode;

  /// Seconds until "Erneut versuchen" makes sense again (`rate_limited`).
  final int? retryAfterS;

  const AvoResponse({
    required this.message,
    this.payloads = const [],
    this.expression = AvoExpressionType.happy,
    this.errorCode,
    this.retryAfterS,
  });
}

/// What a change Avo made on a list was (Kap. 5.1 answer cards).
enum AvoListChangeKind {
  /// `add_item_to_list`: "1 hinzugefügt".
  added,

  /// `check_items` and `complete_list`: "2 abgehakt".
  checked,

  /// `check_items` with `checked: false`: opened again.
  unchecked,

  /// `update_item`: "Milch: Menge 3, vorher 2".
  updated,

  /// `move_items`: "2 verschoben aus Wocheneinkauf" (card on the target).
  moved,

  /// `create_list`: "Neue Liste".
  created,

  /// `rename_list`: "Umbenannt, vorher Party".
  renamed,
}

/// How taking back one of Avo's changes went.
enum AvoUndoResult {
  /// The change is taken back.
  undone,

  /// The data changed since (by the person or someone else): nothing was
  /// touched, "Widerrufen" goes away.
  changedSince,

  /// It could not be taken back (network, rights).
  failed,
}

/// A change Avo made on a list, with the way back.
class AvoListChange {
  const AvoListChange({
    required this.kind,
    required this.listId,
    required this.listName,
    this.items = const [],
    this.count = 0,
    this.fromListName,
    this.previousName,
    this.itemName,
    this.previousQuantity,
    this.newQuantity,
    this.undo,
    this.pendingOffline = false,
    this.failedCount = 0,
    this.retryFailed,
    this.queuedWriteIds = const [],
    this.undoOnceSent,
    this.notSaved = false,
  });

  final AvoListChangeKind kind;

  /// The list the card is about (the target list of a move).
  final String listId;
  final String listName;

  /// The items as they are after the change (rows of the card).
  final List<ShoppingItemModel> items;

  /// How many items changed.
  final int count;

  /// [AvoListChangeKind.moved]: where the items came from.
  final String? fromListName;

  /// [AvoListChangeKind.renamed]: the old name.
  final String? previousName;

  /// [AvoListChangeKind.updated]: the item and its quantity before / after
  /// (null when the quantity did not change).
  final String? itemName;
  final double? previousQuantity;
  final double? newQuantity;

  /// Takes the change back if the data is unchanged since; null when it
  /// cannot be taken back.
  final Future<AvoUndoResult> Function()? undo;

  /// The change waits in the offline queue ("Wird noch gesendet"); it has
  /// no undo yet.
  final bool pendingOffline;

  /// Items that could not be changed ("2 Artikel nicht verschoben").
  final int failedCount;

  /// Tries the [failedCount] items again and returns the whole change after
  /// it (null when nothing could be done).
  final Future<AvoListChange?> Function()? retryFailed;

  /// While [pendingOffline]: the entries of the offline queue that carry
  /// this change (`ItemWrite.id`). The card follows them until they are
  /// sent ([sent]) or refused ([refused]).
  final List<String> queuedWriteIds;

  /// While [pendingOffline]: the "Widerrufen" the change gets once it is
  /// sent (before that the server does not have it, so nothing to undo).
  final Future<AvoUndoResult> Function()? undoOnceSent;

  /// The server refused the waiting write for good: none of it is on the
  /// list ("Nicht gespeichert", no undo).
  final bool notSaved;

  /// This change once its waiting writes went through: done, with
  /// [undoOnceSent] unless [undoable] is false (the row was saved under
  /// another id, so the undo would not find it).
  AvoListChange sent({bool undoable = true}) =>
      _settled(undo: undoable ? undoOnceSent : null);

  /// This change once the server refused a waiting write of it.
  AvoListChange refused() => _settled(undo: null, notSaved: true);

  /// A move or check-off whose waiting writes went through except those of
  /// [refusedItemIds]: the card names what went through and counts the rest
  /// ("nicht verschoben", "nicht abgehakt") instead of "Nicht gespeichert"
  /// for all (G12-B). No undo and no retry (the server refused them; an
  /// undo would find the items split). Other kinds, or nothing went
  /// through: [refused].
  AvoListChange partlyRefused(Set<String> refusedItemIds) {
    final kept = [
      for (final i in items)
        if (!refusedItemIds.contains(i.id)) i,
    ];
    // Every id is one of this move's items (from its queued writes), also
    // one the card could not name.
    final refusedCount = refusedItemIds.length;
    if (!keepsPartial || refusedCount == 0 || count - refusedCount <= 0) {
      return refused();
    }
    return AvoListChange(
      kind: kind,
      listId: listId,
      listName: listName,
      items: kept,
      count: count - refusedCount,
      fromListName: fromListName,
      failedCount: failedCount + refusedCount,
    );
  }

  /// Whether a refusal of some of its items leaves the rest standing
  /// ([partlyRefused]): one write per item, each on its own.
  bool get keepsPartial => switch (kind) {
    AvoListChangeKind.moved ||
    AvoListChangeKind.checked ||
    AvoListChangeKind.unchecked => true,
    _ => false,
  };

  AvoListChange _settled({
    required Future<AvoUndoResult> Function()? undo,
    bool notSaved = false,
  }) => AvoListChange(
    kind: kind,
    listId: listId,
    listName: listName,
    items: items,
    count: count,
    fromListName: fromListName,
    previousName: previousName,
    itemName: itemName,
    previousQuantity: previousQuantity,
    newQuantity: newQuantity,
    undo: undo,
    failedCount: notSaved ? 0 : failedCount,
    retryFailed: notSaved ? null : retryFailed,
    notSaved: notSaved,
  );
}

enum AvoExpressionType {
  happy,
  excited,
  thinking,
  confused,
  celebrating,
  waving,
}

/// Rich content the assistant wants rendered in the chat bubble.
/// The chat screen inspects [kind] and reads the matching fields.
enum AvoPayloadKind {
  listItems,
  lists,
  pickList,
  confirmDelete,
  consentRequest,

  /// A write outside a list's own changes, with its undo ([AvoRecord]).
  record,

  /// A read result or a question card ([AvoCardData]).
  card,

  /// A change Avo made on a list ([AvoListChange]).
  listChange,

  /// A tool needed a module that is switched off ([AvoWidgetPayload.module]).
  moduleOff,

  /// A tool wrote something that has no card of its own (recipe to list,
  /// food log, a module switched): shows nothing, but tells a retry that it
  /// is done ([AvoWidgetPayload.wroteTool]).
  wrote,

  /// A row to a settings page where the person does what Avo never does
  /// ([AvoWidgetPayload.settingsLink]).
  settingsLink,
}

/// Pages Avo links to instead of acting (Kap. 16 5.7: "Konto löschen",
/// "Abmelden" are never done through Avo).
enum AvoSettingsLink {
  /// Konto: sign out, email, password.
  account('account'),

  /// Konto löschen.
  accountDelete('account_delete');

  const AvoSettingsLink(this.id);

  /// The id of the `show_settings_link` tool.
  final String id;

  static AvoSettingsLink? fromId(String? id) {
    for (final link in values) {
      if (link.id == id) return link;
    }
    return null;
  }
}

class AvoWidgetPayload {
  final AvoPayloadKind kind;
  final List<ShoppingItemModel>? items;
  final String? listId;
  final String? listName;
  final List<ShoppingListModel>? lists;
  final AvoPickListData? pickListData;
  final AvoRecord? record;
  final AvoCardData? card;
  final AvoPendingDelete? pendingDelete;
  final AvoConsentKind? consentKind;
  final AvoListChange? listChange;
  final AppModule? module;

  /// [AvoPayloadKind.settingsLink]: the page.
  final AvoSettingsLink? settingsLink;

  /// [AvoPayloadKind.wrote]: the tool and the list it wrote to, if any.
  final String? wroteTool;
  final String? wroteListName;

  const AvoWidgetPayload._({
    required this.kind,
    this.items,
    this.listId,
    this.listName,
    this.lists,
    this.pickListData,
    this.record,
    this.card,
    this.pendingDelete,
    this.consentKind,
    this.listChange,
    this.module,
    this.settingsLink,
    this.wroteTool,
    this.wroteListName,
  });

  /// A row that opens [page]; nothing is changed.
  factory AvoWidgetPayload.settingsLinkTo(AvoSettingsLink page) =>
      AvoWidgetPayload._(kind: AvoPayloadKind.settingsLink, settingsLink: page);

  /// [tool] wrote something without a card of its own.
  factory AvoWidgetPayload.wrote(String tool, {String? listName}) =>
      AvoWidgetPayload._(
        kind: AvoPayloadKind.wrote,
        wroteTool: tool,
        wroteListName: listName,
      );

  /// Something this payload stands for is already done (a retry must not
  /// do it again): a list change, a record (setting, log, plan, items), a
  /// card-less write.
  bool get isDoneChange => switch (kind) {
    AvoPayloadKind.listChange ||
    AvoPayloadKind.record ||
    AvoPayloadKind.wrote => true,
    _ => false,
  };

  /// A write with its card and undo (Kap. 5.2–5.7).
  factory AvoWidgetPayload.record(AvoRecord record) =>
      AvoWidgetPayload._(kind: AvoPayloadKind.record, record: record);

  /// A read result or a question card (Kap. 5.2–5.7, 7).
  factory AvoWidgetPayload.card(AvoCardData card) =>
      AvoWidgetPayload._(kind: AvoPayloadKind.card, card: card);

  /// A change on a list, shown as a result card with "Widerrufen".
  factory AvoWidgetPayload.listChange(AvoListChange change) =>
      AvoWidgetPayload._(kind: AvoPayloadKind.listChange, listChange: change);

  /// [module] is switched off; the card offers to switch it on.
  factory AvoWidgetPayload.moduleOff(AppModule module) =>
      AvoWidgetPayload._(kind: AvoPayloadKind.moduleOff, module: module);

  factory AvoWidgetPayload.listItems({
    required String listId,
    required String listName,
    required List<ShoppingItemModel> items,
  }) => AvoWidgetPayload._(
    kind: AvoPayloadKind.listItems,
    listId: listId,
    listName: listName,
    items: items,
  );

  factory AvoWidgetPayload.lists(List<ShoppingListModel> lists) =>
      AvoWidgetPayload._(kind: AvoPayloadKind.lists, lists: lists);

  factory AvoWidgetPayload.pickList({
    required String itemName,
    required double quantity,
    String? unit,
  }) => AvoWidgetPayload._(
    kind: AvoPayloadKind.pickList,
    pickListData: AvoPickListData(
      itemName: itemName,
      quantity: quantity,
      unit: unit,
    ),
  );

  /// A deletion Avo proposed; only a tap on this card deletes.
  factory AvoWidgetPayload.confirmDelete(AvoPendingDelete pending) =>
      AvoWidgetPayload._(
        kind: AvoPayloadKind.confirmDelete,
        pendingDelete: pending,
      );

  /// Asks to share data with Avo before a tool can use it.
  factory AvoWidgetPayload.consentRequest(AvoConsentKind kind) =>
      AvoWidgetPayload._(
        kind: AvoPayloadKind.consentRequest,
        consentKind: kind,
      );
}

class AvoPickListData {
  final String itemName;
  final double quantity;
  final String? unit;
  const AvoPickListData({required this.itemName, this.quantity = 1, this.unit});
}

class AvoContext {
  final List<ShoppingListModel>? lists;
  final List<ShoppingItemModel>? currentListItems;
  final String? currentListId;
  final List<Recipe>? recentRecipes;
  final List<String>? recentHistoryItems;
  final Map<String, List<ShoppingItemModel>>? allListItems;
  final List<String>? dietPreferences;
  final List<String>? allergies;
  final String? userName;
  final List<String>? appPriorities;

  AvoContext({
    this.lists,
    this.currentListItems,
    this.currentListId,
    this.recentRecipes,
    this.recentHistoryItems,
    this.allListItems,
    this.dietPreferences,
    this.allergies,
    this.userName,
    this.appPriorities,
  });
}
