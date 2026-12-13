import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shoply/core/localization/app_translations.dart';
import 'package:shoply/data/models/shopping_item_model.dart';
import 'package:shoply/data/models/shopping_list_model.dart';
import 'package:shoply/data/repositories/item_repository.dart';
import 'package:shoply/data/services/connectivity_service.dart';
import 'package:shoply/data/services/item_write_queue.dart';
import 'package:shoply/presentation/screens/lists/list_detail_screen.dart';
import 'package:shoply/presentation/screens/lists/widgets/add_suggestions.dart';
import 'package:shoply/presentation/screens/lists/widgets/list_detail_data.dart';
import 'package:shoply/presentation/screens/lists/widgets/list_detail_parts.dart';
import 'package:shoply/presentation/screens/onboarding/onboarding_steps.dart';
import 'package:shoply/presentation/screens/profile/settings/data/list_preferences.dart';
import 'package:shoply/presentation/state/auth_provider.dart';
import 'package:shoply/presentation/state/items_provider.dart';
import 'package:shoply/presentation/widgets/design/add_item_accessory.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/empty_state.dart';
import 'package:shoply/presentation/widgets/design/item_row.dart';
import 'package:shoply/presentation/widgets/design/row_highlight.dart';
import 'package:shoply/presentation/widgets/design/skeleton.dart';
import 'package:shoply/presentation/widgets/design/status_row.dart';
import 'package:shoply/presentation/widgets/design/suggestion_chips.dart';
import 'package:shoply/presentation/widgets/design/undo_toast.dart';
import 'package:shoply/presentation/widgets/slots/b_slots.dart';

import '../../layout/layout_matrix.dart';

const _listId = 'l1';
final _at = DateTime(2026, 1, 1);

String _en(String key, [Map<String, String>? params]) =>
    AppTranslations.get(key, 'en', params: params);

ShoppingItemModel _item(
  String id,
  String name, {
  String category = 'other',
  double quantity = 1,
  String? unit,
  bool checked = false,
  double? price,
  String? notes,
  int? order,
  DateTime? checkedAt,
}) => ShoppingItemModel(
  id: id,
  listId: _listId,
  name: name,
  quantity: quantity,
  unit: unit,
  category: category,
  categoryId: category,
  isChecked: checked,
  price: price,
  notes: notes,
  orderIndex: order,
  createdAt: _at,
  checkedAt: checked ? (checkedAt ?? _at) : null,
  updatedAt: _at,
);

final _items = [
  _item(
    'a',
    'Avocados',
    category: 'fruits_vegetables',
    quantity: 3,
    price: 0.99,
    order: 0,
  ),
  _item('b', 'Bananen', category: 'fruits_vegetables', unit: 'bunch', order: 1),
  _item(
    'm',
    'Hafermilch',
    category: 'dairy',
    quantity: 2,
    unit: 'l',
    price: 1.29,
    notes: 'ungesüßt',
    order: 2,
  ),
  _item('f', 'Feta', category: 'dairy', quantity: 200, unit: 'g', order: 3),
  _item(
    'e',
    'Eier',
    category: 'dairy',
    checked: true,
    order: 4,
    checkedAt: DateTime(2026, 1, 2),
  ),
  _item('n', 'Nudeln', category: 'staples', checked: true, order: 5),
];

/// 40 open rows in one aisle, then "Zucchini" alone in the last one ("Other"):
/// that aisle starts far below the screen and is not built at first.
final _longList = [
  for (var i = 0; i < 40; i++)
    _item('v$i', 'Gemüse $i', category: 'fruits_vegetables', order: i),
  _item('z', 'Zucchini', order: 40),
];

ShoppingListModel _list({bool shared = true, String owner = 'u1'}) =>
    ShoppingListModel(
      id: _listId,
      name: 'Wocheneinkauf',
      ownerId: owner,
      isShared: shared,
      createdAt: _at,
      updatedAt: _at,
    );

class _FakeRepository extends Fake implements ItemRepository {
  final batches = <List<NewItem>>[];
  final undone = <String>[];

  /// What had been deleted for good when each batch arrived.
  final deletedAtAdd = <List<String>>[];
  List<String> Function()? deletedNow;

  @override
  Future<AddItemsResult> addItems(String listId, List<NewItem> items) async {
    deletedAtAdd.add(List.of(deletedNow?.call() ?? const []));
    batches.add(items);
    return AddItemsResult(token: 'token-${batches.length}', items: const []);
  }

  @override
  Future<void> undoAddItems(String token) async => undone.add(token);
}

typedef _Added = ({String name, double quantity, String? unit, bool autoParse});

/// Applies toggles, deletes and adds to its state; records adds; never
/// loads.
class _FakeItems extends ItemsNotifier {
  _FakeItems(
    ItemRepository repository,
    AsyncValue<List<ShoppingItemModel>> start,
  ) : super(repository, _listId) {
    state = start;
  }

  final toggles = <(String, bool)>[];
  final deleted = <String>[];
  final added = <_Added>[];
  int loads = 0;

  List<ShoppingItemModel> get _current => state.valueOrNull ?? const [];

  @override
  Future<void> loadItems() async => loads++;

  @override
  Future<void> toggleItemChecked(String itemId, bool isChecked) async {
    toggles.add((itemId, isChecked));
    state = AsyncData([
      for (final i in _current)
        i.id == itemId
            ? i.copyWith(isChecked: isChecked, checkedAt: DateTime.now())
            : i,
    ]);
  }

  @override
  Future<void> deleteItem(String itemId) async {
    deleted.add(itemId);
    state = AsyncData([
      for (final i in _current)
        if (i.id != itemId) i,
    ]);
  }

  final _rejected = StreamController<ItemWriteRejected>.broadcast();

  @override
  Stream<ItemWriteRejected> get rejectedWrites => _rejected.stream;

  /// A check-off that waited for the connection was refused later.
  void rejectLater() => _rejected.add(
    ItemWriteRejected(
      ItemWrite.update(
        listId: _listId,
        itemId: 'm',
        columns: {'is_checked': true},
      ),
      Exception('denied'),
    ),
  );

  /// Rows hidden by [deleteItemLater] with their place, by token.
  final held = <String, (int, ShoppingItemModel)>{};
  final holds = <Duration>[];

  @override
  String? deleteItemLater(
    String itemId, {
    Duration hold = ItemsNotifier.defaultDeleteHold,
  }) {
    final index = _current.indexWhere((i) => i.id == itemId);
    if (index < 0) return null;
    holds.add(hold);
    final token = 'held-$itemId';
    held[token] = (index, _current[index]);
    state = AsyncData([
      for (final i in _current)
        if (i.id != itemId) i,
    ]);
    return token;
  }

  /// The toast is gone: the delete "reaches the server".
  @override
  Future<void> releaseDelete(String token) async {
    final entry = held.remove(token);
    if (entry != null) deleted.add(entry.$2.id);
  }

  /// Held deletes of these names "reach the server" now.
  @override
  Future<void> releaseHeldDeletes({
    Iterable<String>? names,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final wanted = names?.map((n) => n.trim().toLowerCase()).toSet();
    for (final token in [...held.keys]) {
      final name = held[token]!.$2.name.trim().toLowerCase();
      if (wanted == null || wanted.contains(name)) await releaseDelete(token);
    }
  }

  @override
  Future<bool> undoDelete(String token) async {
    final entry = held.remove(token);
    if (entry == null) return false;
    state = AsyncData([..._current]..insert(entry.$1, entry.$2));
    return true;
  }

  /// While true, an add shows its row at once (`onShown`) but answers only
  /// when its completer in [answers] completes (a slow connection).
  bool holdAnswers = false;
  final answers = <Completer<void>>[];

  /// Names the server saves under its own id (`srv-<shown id>`): the answer
  /// replaces the shown row.
  final serverIds = <String>{};

  /// How many adds reported their shown row.
  int shownCalls = 0;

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
      autoParse: autoParse,
    ));
    // Like the notifier: an open row of that name and unit takes the
    // amount; else a new row at the end of "Other". Shown at once.
    final key = name.trim().toLowerCase();
    ShoppingItemModel? shown;
    for (final row in _current) {
      if (row.isChecked ||
          row.name.trim().toLowerCase() != key ||
          (row.unit ?? '') != (unit ?? '')) {
        continue;
      }
      shown = row.copyWith(quantity: row.quantity + quantity);
      final joined = shown;
      state = AsyncData([
        for (final i in _current) i.id == row.id ? joined : i,
      ]);
      break;
    }
    if (shown == null) {
      shown = _item(
        'new-${added.length}',
        name,
        category: category ?? 'other',
        quantity: quantity,
        unit: unit,
        notes: notes,
        order: _current.length,
      );
      state = AsyncData([..._current, shown]);
    }
    if (onShown != null) {
      shownCalls++;
      onShown(shown);
    }
    if (holdAnswers) {
      final answer = Completer<void>();
      answers.add(answer);
      await answer.future;
    }
    if (!serverIds.contains(name)) return shown;
    final saved = shown.copyWith(id: 'srv-${shown.id}');
    state = AsyncData([for (final i in _current) i.id == shown.id ? saved : i]);
    return saved;
  }
}

/// Records what the screen opens instead of navigating.
class _Actions extends ListDetailActions {
  final calls = <String>[];

  @override
  Future<void> openItem(
    BuildContext context, {
    required String listId,
    required ShoppingItemModel item,
  }) async => calls.add('item:${item.id}');

  @override
  Future<void> openShopping(BuildContext context, String listId) async =>
      calls.add('shopping:$listId');

  @override
  Future<void> share(
    BuildContext context,
    WidgetRef ref, {
    required String listId,
    required String listName,
  }) async => calls.add('share:$listName');

  @override
  Future<void> openInfo(
    BuildContext context, {
    required String listId,
    required String listName,
    String? ownerId,
  }) async => calls.add('info');

  @override
  Future<bool> openStoreOrder(
    BuildContext context, {
    required String listId,
    required String listName,
  }) async {
    calls.add('order');
    return false;
  }

  @override
  Future<void> importNote(
    BuildContext context, {
    required String listId,
    required GlobalKey anchorKey,
  }) async => calls.add('import:$listId');

  /// What Teil B's checkout returns (`true`: trip saved).
  bool checkoutResult = false;

  @override
  Future<bool> checkout(BuildContext context, String listId) async {
    calls.add('checkout');
    return checkoutResult;
  }

  @override
  Future<void> openListOffers(BuildContext context, String listId) async =>
      calls.add('offers:$listId');

  @override
  Future<void> renameList(WidgetRef ref, String listId, String name) async =>
      calls.add('rename:$name');

  @override
  Future<void> deleteList(WidgetRef ref, String listId) async =>
      calls.add('delete');

  @override
  Future<void> leaveList(WidgetRef ref, String listId) async =>
      calls.add('leave');

  @override
  Future<void> refreshLists(WidgetRef ref) async => calls.add('refresh');

  @override
  void back(BuildContext context) => calls.add('back');

  @override
  void openAllLists(BuildContext context) => calls.add('all');
}

class _Setup {
  _Setup({
    AsyncValue<List<ShoppingItemModel>>? items,
    this.list,
    this.offers = false,
    this.offline = false,
    this.arrival,
    this.restock = const [],
    this.frequent = const [],
    this.prefs = const ListPreferences(),
  }) : repository = _FakeRepository() {
    notifier = _FakeItems(repository, items ?? AsyncData(_items));
    repository.deletedNow = () => notifier.deleted;
  }

  final _FakeRepository repository;
  late final _FakeItems notifier;
  final actions = _Actions();
  final ShoppingListModel? list;
  final bool offers;
  final bool offline;
  final OnboardingArrival? arrival;

  /// Due rhythm items (Avo's restock), the first start chips.
  final List<String> restock;

  /// The person's most bought items (start chips and completions).
  final List<String> frequent;
  final ListPreferences prefs;
  final List<String> members = const ['Lena'];

  List<Override> get overrides => [
    itemsNotifierProvider.overrideWith((ref, id) => notifier),
    itemRepositoryProvider.overrideWithValue(repository),
    listDetailListProvider.overrideWith((ref, id) => list ?? _list()),
    listDetailMembersProvider.overrideWith((ref, id) async => members),
    authUserIdProvider.overrideWithValue('u1'),
    currentUserProvider.overrideWith((ref) async => null),
    isOfflineProvider.overrideWithValue(offline),
    offersAvailableProvider.overrideWithValue(offers),
    listDetailActionsProvider.overrideWithValue(actions),
    // The add field's chips: local sources only, no network.
    addRestockNamesProvider.overrideWithValue(restock),
    addFrequentItemNamesProvider.overrideWith((ref) async => frequent),
    addTripCandidatesProvider.overrideWithValue(const []),
    listPreferencesProvider.overrideWith(
      (ref) => ListPreferencesNotifier(null)..state = prefs,
    ),
  ];

  Widget screen({bool focusAdd = false}) => ListDetailScreen(
    listId: _listId,
    listName: 'Wocheneinkauf',
    focusAdd: focusAdd,
    arrival: arrival,
  );
}

Future<ProviderContainer> _pump(
  WidgetTester tester,
  _Setup setup, {
  LayoutCase layout = const LayoutCase(width: 390, scale: 1),
  bool focusAdd = false,
}) async {
  await loadLayoutFonts();
  tester.view.physicalSize = Size(layout.width * 3, kLayoutHeight * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: setup.overrides,
      child: layoutHarness(layout, setup.screen(focusAdd: focusAdd)),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  return ProviderScope.containerOf(
    tester.element(find.byType(ListDetailScreen)),
  );
}

/// Lets toasts, the row pause and pending deletes run out.
Future<void> _settleTimers(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 11));
  await tester.pump(const Duration(seconds: 1));
}

Finder _row(String name) => find.widgetWithText(ItemRow, name);

/// A full swipe to the left, then the slide and the collapse run out.
Future<void> _swipeAway(WidgetTester tester, String name) async {
  await tester.drag(_row(name), const Offset(-500, 0));
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _tapCircle(WidgetTester tester, String name) async {
  final rect = tester.getRect(_row(name));
  await tester.tapAt(Offset(rect.left + 30, rect.center.dy));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

/// Types [text] into the add field and presses Return.
Future<void> _add(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(EditableText), text);
  await tester.testTextInput.receiveAction(TextInputAction.done);
}

/// Lets an add's reveal run: the frame with the row, a jump towards an
/// aisle off screen, the highlight's own scroll (0.2 s) and the lift above
/// the add field (0.5 s). The fill holds for 1 s after its scroll.
Future<void> _reveal(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The fill on the row of [id] while it is lit up ([HighlightableRow]).
Finder _highlightOf(String id) => find.descendant(
  of: find.byWidgetPredicate((w) => w is HighlightableRow && w.id == id),
  matching: find.byType(DecoratedBox),
);

/// The row [name] stands between the toolbar and the add field with its
/// chips, nothing covers it.
void _expectInView(WidgetTester tester, String name) {
  final row = tester.getRect(_row(name));
  final toolbar = tester.getRect(find.byType(ListDetailToolbar));
  var cover = tester
      .getRect(find.byKey(const ValueKey<String>('accessory-capsule')))
      .top;
  final chips = find.byType(SuggestionChipRow);
  if (chips.evaluate().isNotEmpty) {
    cover = math.min(cover, tester.getRect(chips).top);
  }
  expect(
    row.top,
    greaterThanOrEqualTo(toolbar.bottom - 0.5),
    reason: '$name starts at ${row.top}, the toolbar ends at ${toolbar.bottom}',
  );
  expect(
    row.bottom,
    lessThanOrEqualTo(cover + 0.5),
    reason: '$name ends at ${row.bottom}, the add field starts at $cover',
  );
}

/// The list's scroll position.
ScrollPosition _listPosition(WidgetTester tester) => tester
    .state<ScrollableState>(
      find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    )
    .position;

/// A suggestion chip by its text.
Finder _chipText(String label) => find.descendant(
  of: find.byType(SuggestionChipRow),
  matching: find.text(label),
);

/// A toast whose text contains [text] (the capsule is private to
/// `undo_toast.dart`). Before G4 a single add showed "Zucchini hinzugefügt".
Finder _toastWith(String text) => find.descendant(
  of: find.byWidgetPredicate((w) => '${w.runtimeType}' == '_ToastCapsule'),
  matching: find.textContaining(text),
);

/// Lets every held add answer.
Future<void> _answerAll(WidgetTester tester, _FakeItems notifier) async {
  for (final answer in notifier.answers) {
    if (!answer.isCompleted) answer.complete();
  }
  await tester.pump();
}

Finder get _more => find.byWidgetPredicate(
  (w) => w is AvoIcon && identical(w.icon, AvoIcons.more),
);

Finder get _cart => find.byWidgetPredicate(
  (w) => w is AvoIcon && identical(w.icon, AvoIcons.cart),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('header and aisles', () {
    testWidgets('title, members, progress, aisles with counts', (tester) async {
      await _pump(tester, _Setup());
      expect(find.text('Wocheneinkauf'), findsOneWidget);
      expect(
        find.text(_en('common_progress', {'done': '2', 'total': '6'})),
        findsOneWidget,
      );
      expect(_row('Avocados'), findsOneWidget);
      expect(_row('Feta'), findsOneWidget);
      // "3 pcs", "2 L · ungesüßt": quantity, unit and note.
      expect(find.text('3 pcs'), findsOneWidget);
      expect(find.text('2 L · ungesüßt'), findsOneWidget);
      expect(find.text('1 bunch'), findsOneWidget);
      // Avatar stack of the other member.
      expect(find.text('L'), findsOneWidget);
    });

    testWidgets('cart only while open items exist; starts shopping mode', (
      tester,
    ) async {
      final setup = _Setup();
      await _pump(tester, setup);
      expect(_cart, findsOneWidget);
      await tester.tap(_cart);
      await tester.pump();
      expect(setup.actions.calls, contains('shopping:$_listId'));
    });

    testWidgets('back and share go through the actions', (tester) async {
      final setup = _Setup();
      await _pump(tester, setup);
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is AvoIcon && identical(w.icon, AvoIcons.chevronBack),
        ),
      );
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is AvoIcon && identical(w.icon, AvoIcons.people),
        ),
      );
      await tester.pump();
      expect(setup.actions.calls, ['back', 'share:Wocheneinkauf']);
    });

    testWidgets('"Erledigt" collapsed to one row; tapping it expands', (
      tester,
    ) async {
      await _pump(tester, _Setup());
      expect(find.text('DONE'), findsOneWidget);
      expect(find.text('Eier, Nudeln'), findsOneWidget);
      expect(_row('Eier'), findsNothing);
      await tester.ensureVisible(find.text('DONE'));
      await tester.pump();
      await tester.tap(find.text('DONE'));
      await tester.pump();
      expect(_row('Eier'), findsOneWidget);
      expect(_row('Nudeln'), findsOneWidget);
      // Remembered for this list.
      await tester.pump();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('list_done_expanded_$_listId'), isTrue);
    });

    testWidgets('tapping a row opens the item full screen', (tester) async {
      final setup = _Setup();
      await _pump(tester, setup);
      await tester.tap(find.text('Feta'));
      await tester.pump();
      expect(setup.actions.calls, ['item:f']);
    });

    testWidgets('images off: no picture and no gap', (tester) async {
      SharedPreferences.setMockInitialValues({'show_article_images': false});
      await _pump(tester, _Setup());
      expect(find.byType(ArticleImage), findsNothing);
      final row = tester.widget<ItemRow>(_row('Avocados'));
      expect(row.thumb, isNull);
    });

    testWidgets('"Artikelbilder anzeigen" off in Listen: no picture', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'show_article_images': true});
      await _pump(
        tester,
        _Setup(prefs: const ListPreferences(showItemImages: false)),
      );
      await tester.pump();
      expect(tester.widget<ItemRow>(_row('Avocados')).thumb, isNull);
    });

    testWidgets('images on: Teil B picture in the row', (tester) async {
      SharedPreferences.setMockInitialValues({'show_article_images': true});
      await _pump(tester, _Setup());
      await tester.pump();
      expect(
        tester.widget<ItemRow>(_row('Avocados')).thumb,
        isA<ArticleImage>(),
      );
    });
  });

  group('check off and delete', () {
    testWidgets('check off: undo toast, row moves to "Erledigt" after 0.6 s', (
      tester,
    ) async {
      final setup = _Setup();
      await _pump(tester, setup);
      await _tapCircle(tester, 'Bananen');
      expect(setup.notifier.toggles, [('b', true)]);
      expect(
        find.text(_en('list_detail_checked', {'name': 'Bananen'})),
        findsOneWidget,
      );
      // Still in its aisle for a moment.
      expect(_row('Bananen'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 700));
      expect(_row('Bananen'), findsNothing);
      expect(find.text('Bananen, Eier, Nudeln'), findsOneWidget);

      await tester.tap(find.text(_en('common_undo')));
      await tester.pump();
      expect(setup.notifier.toggles.last, ('b', false));
      expect(_row('Bananen'), findsOneWidget);
      await _settleTimers(tester);
    });

    testWidgets('full swipe hides the row; it is deleted after the undo time', (
      tester,
    ) async {
      final setup = _Setup();
      await _pump(tester, setup);
      await _swipeAway(tester, 'Feta');
      expect(_row('Feta'), findsNothing);
      expect(
        find.text(_en('list_detail_deleted', {'name': 'Feta'})),
        findsOneWidget,
      );
      expect(setup.notifier.deleted, isEmpty, reason: 'undo is still possible');
      await _settleTimers(tester);
      expect(setup.notifier.deleted, ['f']);
    });

    testWidgets('"Widerrufen" brings a deleted row back unchanged', (
      tester,
    ) async {
      final setup = _Setup();
      await _pump(tester, setup);
      final feta = setup.notifier.state.value!.firstWhere((i) => i.id == 'f');
      await _swipeAway(tester, 'Feta');
      expect(setup.notifier.held.keys, ['held-f']);
      await tester.tap(find.text(_en('common_undo')));
      await tester.pump();
      expect(_row('Feta'), findsOneWidget);
      // The same row: same id and fields, nothing sent.
      expect(
        setup.notifier.state.value!.firstWhere((i) => i.id == 'f').toJson(),
        feta.toJson(),
      );
      await _settleTimers(tester);
      expect(setup.notifier.deleted, isEmpty);
    });

    testWidgets('the delete is held on the notifier, not by the screen', (
      tester,
    ) async {
      final setup = _Setup();
      await _pump(tester, setup);
      await _swipeAway(tester, 'Feta');
      // Long enough for a toast that VoiceOver paused; the toast's end
      // sends it earlier.
      expect(setup.notifier.holds.single, const Duration(minutes: 1));
      await _settleTimers(tester);
      expect(setup.notifier.deleted, ['f']);
    });

    testWidgets('leaving the list deletes a row once its toast is gone', (
      tester,
    ) async {
      final setup = _Setup();
      await _pump(tester, setup);
      await _swipeAway(tester, 'Feta');
      // Here the toast lives in the screen's overlay and goes with it; in
      // the app it stays (global host) and "Widerrufen" still works.
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(setup.notifier.deleted, ['f']);
      await _settleTimers(tester);
    });

    testWidgets('a waiting change the server refused later shows a toast', (
      tester,
    ) async {
      final setup = _Setup();
      await _pump(tester, setup);
      setup.notifier.rejectLater();
      // Event, then the toast's overlay, then the toast itself.
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text(_en('list_detail_action_failed')), findsOneWidget);
      await _settleTimers(tester);
    });

    testWidgets('long press without moving opens Bearbeiten / Löschen', (
      tester,
    ) async {
      final setup = _Setup();
      await _pump(tester, setup);
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Hafermilch')),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(_en('common_edit_item')), findsOneWidget);
      await tester.tap(find.text(_en('list_detail_delete_item')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(_row('Hafermilch'), findsNothing);
      await _settleTimers(tester);
      expect(setup.notifier.deleted, ['m']);
    });
  });

  group('toast above the add field', () {
    /// The screen under the app's toast host, optionally with the keyboard.
    Future<void> pumpWithHost(
      WidgetTester tester,
      _Setup setup,
      LayoutCase layout, {
      double keyboard = 0,
    }) async {
      await loadLayoutFonts();
      tester.view.physicalSize = Size(layout.width * 3, kLayoutHeight * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: setup.overrides,
          child: layoutHarness(
            layout,
            Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(viewInsets: EdgeInsets.only(bottom: keyboard)),
                child: AvoToastHost(child: setup.screen()),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    const long = 'Laktosefreie Bio-Vollmilch 3,8 % für den Kaffee am Morgen';
    final cases = <(LayoutCase, double, String)>[
      (const LayoutCase(width: 390, scale: 1), 0, ''),
      (const LayoutCase(width: 320, scale: 3.1), 0, ''),
      (const LayoutCase(width: 440, scale: 2, bold: true), 0, ''),
      (const LayoutCase(width: 390, scale: 1), 336, ''),
      (const LayoutCase(width: 320, scale: 3.1), 300, ''),
      (const LayoutCase(width: 390, scale: 1), 0, long),
      (const LayoutCase(width: 375, scale: 2), 0, long),
    ];
    for (final (layout, keyboard, typed) in cases) {
      final withKeyboard = keyboard > 0 ? ', keyboard open' : '';
      final withText = typed.isEmpty ? '' : ', long entry';
      testWidgets('rests 8 pt above the field at $layout$withKeyboard'
          '$withText', (tester) async {
        // With offers the field shows the sum (below it at large sizes).
        final setup = _Setup(offers: true);
        await pumpWithHost(tester, setup, layout, keyboard: keyboard);
        if (typed.isNotEmpty) {
          await tester.enterText(find.byType(EditableText), typed);
          await tester.pump();
        }
        setup.notifier.rejectLater();
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        final message = find.text(_en('list_detail_action_failed'));
        expect(message, findsOneWidget);
        final toast = tester.getRect(
          find
              .ancestor(
                of: message,
                matching: find.byWidgetPredicate(
                  (w) => w is GestureDetector && w.onVerticalDragStart != null,
                ),
              )
              .first,
        );
        final field = tester.getRect(
          find.byKey(const ValueKey<String>('accessory-capsule')),
        );
        expect(
          toast.bottom,
          lessThanOrEqualTo(field.top - 8 + 0.5),
          reason: 'toast ends at ${toast.bottom}, field starts at ${field.top}',
        );
        await _settleTimers(tester);
      });
    }
  });

  group('add field', () {
    testWidgets('"2 Milch" adds one item with quantity 2, parsed locally', (
      tester,
    ) async {
      final setup = _Setup();
      await _pump(tester, setup);
      await tester.enterText(find.byType(EditableText), '2 Milch');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(setup.notifier.added, [
        (name: 'Milch', quantity: 2.0, unit: null, autoParse: false),
      ]);
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        isEmpty,
      );
      // The new row's highlight runs out (its scroll, then 1 s).
      await _reveal(tester);
      await _settleTimers(tester);
    });

    testWidgets('"500 g Mehl" keeps the unit', (tester) async {
      final setup = _Setup();
      await _pump(tester, setup);
      await tester.enterText(find.byType(EditableText), '500 g Mehl');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(setup.notifier.added.single.unit, 'g');
      expect(setup.notifier.added.single.quantity, 500);
      await _reveal(tester);
      await _settleTimers(tester);
    });

    testWidgets('a batch with the name of a row just swiped away deletes that '
        'row first (it must not take the new one with it)', (tester) async {
      final setup = _Setup();
      await _pump(tester, setup);
      await _swipeAway(tester, 'Feta');
      expect(setup.notifier.deleted, isEmpty, reason: 'held for undo');
      await tester.enterText(find.byType(EditableText), 'Feta, Brot');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(setup.repository.deletedAtAdd.single, ['f']);
      expect(setup.repository.batches.single.map((i) => i.name), [
        'Feta',
        'Brot',
      ]);
      await _settleTimers(tester);
      expect(setup.notifier.deleted, ['f'], reason: 'deleted once');
    });

    testWidgets('"Milch, 6 Eier" goes in one batch with undo', (tester) async {
      final setup = _Setup();
      await _pump(tester, setup);
      await tester.enterText(find.byType(EditableText), 'Milch, 6 Eier');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final batch = setup.repository.batches.single;
      expect(batch.map((i) => i.name), ['Milch', 'Eier']);
      expect(batch.last.quantity, 6);
      expect(setup.notifier.added, isEmpty);
      expect(
        find.text(_en('list_detail_added_many', {'count': '2'})),
        findsOneWidget,
      );
      // The finder the single-add tests use to rule a toast out sees it.
      expect(
        _toastWith(_en('list_detail_added_many', {'count': '2'})),
        findsOneWidget,
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text(_en('common_undo')));
      await tester.pump();
      expect(setup.repository.undone, ['token-1']);
      await _settleTimers(tester);
    });

    testWidgets('sum of saved prices only with the offers module', (
      tester,
    ) async {
      await _pump(tester, _Setup(offers: true));
      // 3 × 0,99 + 1,29 (2 l count once) = 4,26.
      expect(find.text('≈ €4.26'), findsOneWidget);
    });

    testWidgets('no sum without the offers module', (tester) async {
      await _pump(tester, _Setup());
      expect(find.textContaining('≈'), findsNothing);
    });

    testWidgets('focusAdd focuses the field', (tester) async {
      await _pump(tester, _Setup(), focusAdd: true);
      await tester.pump();
      final field = tester.widget<EditableText>(find.byType(EditableText));
      expect(field.focusNode.hasFocus, isTrue);
    });

    testWidgets('no mic (owner: only with B speech service)', (tester) async {
      await _pump(tester, _Setup());
      expect(
        tester
            .widget<AddItemAccessory>(find.byType(AddItemAccessory))
            .onDictate,
        isNull,
      );
    });
  });

  group('added row (G4 §4.8)', () {
    testWidgets('Return: the new row is lit up above the field, the focus '
        'stays, no toast', (tester) async {
      final setup = _Setup();
      await _pump(tester, setup);
      await _add(tester, 'Zucchini');
      await _reveal(tester);
      final row = setup.notifier.state.value!.last;
      expect(row.name, 'Zucchini');
      expect(_highlightOf(row.id), findsOneWidget);
      _expectInView(tester, 'Zucchini');
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText))
            .focusNode
            .hasFocus,
        isTrue,
      );
      expect(_toastWith('Zucchini'), findsNothing);
      // The fill fades a second after its scroll.
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 300));
      expect(_highlightOf(row.id), findsNothing);
      await _settleTimers(tester);
    });

    testWidgets('VoiceOver hears the added item', (tester) async {
      final setup = _Setup();
      await _pump(tester, setup);
      tester.takeAnnouncements();
      await _add(tester, 'Zucchini');
      await _reveal(tester);
      expect(
        tester.takeAnnouncements().map((a) => a.message),
        contains(_en('item_added_announcement', {'name': 'Zucchini'})),
      );
      await _settleTimers(tester);
    });

    testWidgets('an add that joins an open row lights that row up, again on '
        'the next add', (tester) async {
      final setup = _Setup();
      await _pump(tester, setup);
      final rows = setup.notifier.state.value!.length;
      await _add(tester, '2 Avocados');
      await _reveal(tester);
      expect(setup.notifier.state.value!.length, rows, reason: 'no new row');
      expect(find.text('5 pcs'), findsOneWidget);
      expect(_highlightOf('a'), findsOneWidget);
      _expectInView(tester, 'Avocados');
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 300));
      expect(_highlightOf('a'), findsNothing);

      await _add(tester, 'Avocados');
      await _reveal(tester);
      expect(_highlightOf('a'), findsOneWidget, reason: 'lit up again');
      await _settleTimers(tester);
    });

    for (final layout in const [
      LayoutCase(width: 390, scale: 1),
      LayoutCase(width: 320, scale: 3.1),
    ]) {
      testWidgets('a row in an aisle far below is brought above the field at '
          '$layout', (tester) async {
        final setup = _Setup(items: AsyncData(_longList));
        await _pump(tester, setup, layout: layout);
        expect(_row('Zucchini'), findsNothing, reason: 'aisle not built yet');
        await _add(tester, 'Zucchini');
        await _reveal(tester);
        expect(
          setup.notifier.state.value!.singleWhere((i) => i.id == 'z').quantity,
          2,
        );
        expect(_row('Zucchini'), findsOneWidget);
        expect(_highlightOf('z'), findsOneWidget);
        _expectInView(tester, 'Zucchini');
        await _settleTimers(tester);
      });
    }

    testWidgets('Reduce Motion: no scroll animation, the row is in place at '
        'once', (tester) async {
      final setup = _Setup(items: AsyncData(_longList));
      await _pump(
        tester,
        setup,
        layout: const LayoutCase(width: 390, scale: 1, reduceMotion: true),
      );
      await _add(tester, 'Zucchini');
      // Frames only, no time: the row is found, jumped to and lifted.
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
      expect(_highlightOf('z'), findsOneWidget);
      _expectInView(tester, 'Zucchini');
      await _settleTimers(tester);
    });

    testWidgets('the row lights up and VoiceOver hears it before the server '
        'answers', (tester) async {
      final setup = _Setup()..notifier.holdAnswers = true;
      await _pump(tester, setup);
      tester.takeAnnouncements();
      await _add(tester, 'Zucchini');
      await _reveal(tester);
      expect(setup.notifier.answers.single.isCompleted, isFalse);
      final row = setup.notifier.state.value!.last;
      expect(_highlightOf(row.id), findsOneWidget);
      expect(tester.takeAnnouncements().map((a) => a.message), [
        _en('item_added_announcement', {'name': 'Zucchini'}),
      ]);
      _expectInView(tester, 'Zucchini');
      await _answerAll(tester, setup.notifier);
      expect(tester.takeAnnouncements(), isEmpty, reason: 'heard once');
      await _settleTimers(tester);
    });

    testWidgets('the server saves under its own id: the highlight moves to '
        'that row quietly', (tester) async {
      final setup = _Setup()
        ..notifier.holdAnswers = true
        ..notifier.serverIds.add('Zucchini');
      await _pump(tester, setup);
      tester.takeAnnouncements();
      await _add(tester, 'Zucchini');
      await tester.pump();
      final shown = setup.notifier.state.value!.last.id;
      expect(_highlightOf(shown), findsOneWidget);
      expect(tester.takeAnnouncements(), hasLength(1));

      await _answerAll(tester, setup.notifier);
      await tester.pump();
      expect(setup.notifier.state.value!.last.id, 'srv-$shown');
      expect(_highlightOf('srv-$shown'), findsOneWidget);
      expect(tester.takeAnnouncements(), isEmpty, reason: 'no second one');
      await _settleTimers(tester);
    });

    testWidgets('answers out of order: the newest add keeps the highlight', (
      tester,
    ) async {
      final setup = _Setup()
        ..notifier.holdAnswers = true
        // The older add's answer would move the highlight to its new id.
        ..notifier.serverIds.add('Zucchini');
      await _pump(tester, setup);
      tester.takeAnnouncements();
      await _add(tester, 'Zucchini');
      await tester.pump();
      await _add(tester, 'Tofu');
      await tester.pump();
      final tofu = setup.notifier.state.value!.last.id;
      expect(_highlightOf(tofu), findsOneWidget);

      // Tofu answers first, then Zucchini under the server's id.
      setup.notifier.answers[1].complete();
      await tester.pump();
      setup.notifier.answers[0].complete();
      await tester.pump();
      await tester.pump();
      expect(_highlightOf(tofu), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) => w is HighlightableRow && w.id.startsWith('srv-'),
        ),
        findsNothing,
      );
      expect(tester.takeAnnouncements().map((a) => a.message), [
        _en('item_added_announcement', {'name': 'Zucchini'}),
        _en('item_added_announcement', {'name': 'Tofu'}),
      ]);
      await _settleTimers(tester);
    });

    testWidgets('a row already in view lights up without moving the list', (
      tester,
    ) async {
      // Names without numbers: "Gemüse 4" would be 4 × "Gemüse".
      final setup = _Setup(
        items: AsyncData([
          for (var i = 0; i < 26; i++)
            _item(
              'w$i',
              'Gemüse ${String.fromCharCode(65 + i)}',
              category: 'fruits_vegetables',
              order: i,
            ),
        ]),
      );
      await _pump(tester, setup);
      await tester.tap(find.byType(EditableText));
      await tester.pump();
      await tester.pump();
      // Half way down the screen: the highlight's old scroll to a third of
      // the screen would have moved it.
      _expectInView(tester, 'Gemüse E');
      expect(tester.getRect(_row('Gemüse E')).top, greaterThan(400));
      final before = _listPosition(tester).pixels;
      await _add(tester, 'Gemüse E');
      await _reveal(tester);
      expect(setup.notifier.state.value!.length, 26, reason: 'joined');
      expect(_highlightOf('w4'), findsOneWidget);
      expect(_listPosition(tester).pixels, before, reason: 'no jump');
      await _settleTimers(tester);
    });

    testWidgets('a finger on the list: an add far below does not move it', (
      tester,
    ) async {
      final setup = _Setup(items: AsyncData(_longList));
      await _pump(tester, setup);
      final finger = await tester.startGesture(
        tester.getCenter(_row('Gemüse 2')),
      );
      await tester.pump();
      final before = _listPosition(tester).pixels;
      await _add(tester, 'Zucchini');
      await _reveal(tester);
      expect(_listPosition(tester).pixels, before, reason: 'held still');
      await finger.up();
      await _settleTimers(tester);
    });

    testWidgets('a long entry: the end of the list clears both chip lines and '
        'the taller field', (tester) async {
      final setup = _Setup(items: AsyncData(_longList));
      await _pump(tester, setup, focusAdd: true);
      await tester.pump();
      await tester.enterText(
        find.byType(EditableText),
        'Laktosefreie Bio-Vollmilch 3,8 % für den Kaffee am Morgen',
      );
      await tester.pump();
      await tester.pump();
      expect(
        tester.getSize(find.byType(SuggestionChipRow)).height,
        greaterThan(44),
        reason: 'the typed chip wraps',
      );
      // To the end; the first jump builds the last aisle, whose real
      // extent the next one reaches.
      final position = _listPosition(tester);
      for (var i = 0; i < 3; i++) {
        position.jumpTo(position.maxScrollExtent);
        await tester.pump();
      }
      _expectInView(tester, 'Zucchini');
    });

    testWidgets('a batch lights no row up (its toast says it)', (tester) async {
      final setup = _Setup();
      await _pump(tester, setup);
      tester.takeAnnouncements();
      await _add(tester, 'Milch, Eier');
      await _reveal(tester);
      expect(find.byType(HighlightableRow), findsNothing);
      expect(
        tester.takeAnnouncements().map((a) => a.message),
        isNot(contains(_en('item_added_announcement', {'name': 'Milch'}))),
      );
      await _settleTimers(tester);
    });
  });

  group('menu', () {
    Future<void> openMenu(WidgetTester tester) async {
      await tester.tap(_more);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    testWidgets('entries for the creator, offers entry only with the module', (
      tester,
    ) async {
      await _pump(tester, _Setup());
      await openMenu(tester);
      for (final key in [
        'list_detail_menu_shop',
        'list_detail_menu_checkout',
        'list_detail_share',
        'list_detail_menu_info',
        'list_detail_menu_rename',
        'list_detail_menu_order',
        'list_detail_menu_import',
        'list_detail_menu_delete',
      ]) {
        expect(find.text(_en(key)), findsOneWidget, reason: key);
      }
      expect(find.text(_en('list_detail_menu_hide_offers')), findsNothing);
      expect(find.text(_en('list_detail_menu_leave')), findsNothing);
    });

    testWidgets('member sees "Leave list"; hide offers with the module', (
      tester,
    ) async {
      await _pump(tester, _Setup(list: _list(owner: 'u2'), offers: true));
      await openMenu(tester);
      expect(find.text(_en('list_detail_menu_leave')), findsOneWidget);
      expect(find.text(_en('list_detail_menu_delete')), findsNothing);
      await tester.tap(find.text(_en('list_detail_menu_hide_offers')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ListDetailScreen)),
      );
      expect(container.read(offersHiddenForListProvider(_listId)), isTrue);
    });

    testWidgets('"Angebote dieser Liste" with the module, not while hidden', (
      tester,
    ) async {
      final setup = _Setup(offers: true);
      await _pump(tester, setup);
      await openMenu(tester);
      await tester.tap(find.text(_en('list_detail_menu_offers')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(setup.actions.calls, ['offers:$_listId']);

      await openMenu(tester);
      await tester.tap(find.text(_en('list_detail_menu_hide_offers')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await openMenu(tester);
      expect(find.text(_en('list_detail_menu_offers')), findsNothing);
      expect(find.text(_en('list_detail_menu_show_offers')), findsOneWidget);
    });

    testWidgets('delete list asks first, then goes to all lists', (
      tester,
    ) async {
      final setup = _Setup();
      await _pump(tester, setup);
      await openMenu(tester);
      await tester.tap(find.text(_en('list_detail_menu_delete')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        find.text(_en('list_detail_delete_title', {'name': 'Wocheneinkauf'})),
        findsOneWidget,
      );
      await tester.tap(find.text(_en('list_detail_delete_confirm')).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(setup.actions.calls, ['delete', 'all']);
    });

    testWidgets('shopping mode, store order and info from the menu', (
      tester,
    ) async {
      final setup = _Setup();
      await _pump(tester, setup);
      for (final key in [
        'list_detail_menu_shop',
        'list_detail_menu_order',
        'list_detail_menu_info',
      ]) {
        await openMenu(tester);
        await tester.tap(find.text(_en(key)));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(setup.actions.calls, ['shopping:$_listId', 'order', 'info']);
    });

    testWidgets('import runs Teil "item" for this list, then reloads', (
      tester,
    ) async {
      final setup = _Setup();
      await _pump(tester, setup);
      final loads = setup.notifier.loads;
      await openMenu(tester);
      await tester.tap(find.text(_en('list_detail_menu_import')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(setup.actions.calls, ['import:$_listId']);
      expect(setup.notifier.loads, loads + 1);
    });
  });

  group('states', () {
    testWidgets('empty list: empty state with import', (tester) async {
      final setup = _Setup(items: const AsyncData([]));
      await _pump(tester, setup);
      expect(find.text(_en('list_detail_empty_title')), findsOneWidget);
      expect(_cart, findsNothing);
      await tester.tap(find.text(_en('list_detail_menu_import')));
      await tester.pump();
      expect(setup.actions.calls, ['import:$_listId']);
    });

    testWidgets('empty after the onboarding: no empty state next to T1', (
      tester,
    ) async {
      await _pump(
        tester,
        _Setup(items: const AsyncData([]), arrival: OnboardingArrival.created),
      );
      expect(find.text(_en('list_detail_empty_title')), findsNothing);
      expect(find.byType(EmptyState), findsNothing);
    });

    testWidgets('no "Vielleicht auch" section in the list (G4)', (
      tester,
    ) async {
      await _pump(tester, _Setup(restock: const ['Kaffee']));
      // To the end, where the section stood (a drag would overscroll past
      // it with the bouncing physics).
      final position = tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.byType(CustomScrollView),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position;
      position.jumpTo(position.maxScrollExtent);
      await tester.pump();
      expect(find.text('DONE'), findsOneWidget, reason: 'scrolled to the end');
      // Its heading (the key went with the section) and its rhythm item.
      expect(find.text('MAYBE ALSO'), findsNothing);
      expect(find.text('Kaffee'), findsNothing);
    });

    testWidgets('rhythm items are the first start chip; a tap adds and shows '
        'the row', (tester) async {
      final setup = _Setup(
        restock: const [
          'Kaffee',
          // Open on the list already: left out.
          'Feta',
        ],
      );
      await _pump(tester, setup, focusAdd: true);
      await tester.pump();
      await tester.pump();
      final chip = find.descendant(
        of: find.byType(SuggestionChipRow),
        matching: find.text('Kaffee'),
      );
      expect(chip, findsOneWidget);
      expect(find.text('Kaffee'), findsOneWidget, reason: 'no row in the list');
      expect(
        find.descendant(
          of: find.byType(SuggestionChipRow),
          matching: find.text('Feta'),
        ),
        findsNothing,
      );
      await tester.tap(chip);
      await tester.pump();
      expect(setup.notifier.added.single.name, 'Kaffee');
      await _reveal(tester);
      expect(_row('Kaffee'), findsOneWidget);
      expect(_highlightOf(setup.notifier.state.value!.last.id), findsOneWidget);
      _expectInView(tester, 'Kaffee');
      // A single add keeps its feedback: no toast.
      expect(_toastWith('Kaffee'), findsNothing);
      await _settleTimers(tester);
    });

    testWidgets('a start chip with a comma adds one item, named as shown', (
      tester,
    ) async {
      final setup = _Setup(restock: const ['Zwiebel, fein gehackt']);
      await _pump(tester, setup, focusAdd: true);
      await tester.pump();
      await tester.pump();
      await tester.tap(_chipText('Zwiebel, fein gehackt'));
      await tester.pump();
      expect(setup.notifier.added, [
        (
          name: 'Zwiebel, fein gehackt',
          quantity: 1.0,
          unit: null,
          autoParse: false,
        ),
      ]);
      await _reveal(tester);
      expect(_row('Zwiebel, fein gehackt'), findsOneWidget);
      expect(_highlightOf(setup.notifier.state.value!.last.id), findsOneWidget);
      await _settleTimers(tester);
    });

    testWidgets('"2 Tom" + "Tomaten, passiert" adds 2 × "Tomaten, passiert"', (
      tester,
    ) async {
      final setup = _Setup(frequent: const ['Tomaten, passiert']);
      await _pump(tester, setup, focusAdd: true);
      await tester.pump();
      await tester.enterText(find.byType(EditableText), '2 Tom');
      await tester.pump();
      await tester.pump();
      await tester.tap(_chipText('2 Tomaten, passiert'));
      await tester.pump();
      expect(setup.notifier.added, [
        (
          name: 'Tomaten, passiert',
          quantity: 2.0,
          unit: null,
          autoParse: false,
        ),
      ]);
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        isEmpty,
      );
      await _reveal(tester);
      await _settleTimers(tester);
    });

    testWidgets('"Vorschläge" off in Listen: no rhythm chip', (tester) async {
      await _pump(
        tester,
        _Setup(
          restock: const ['Kaffee'],
          prefs: const ListPreferences(suggestions: false),
        ),
        focusAdd: true,
      );
      await tester.pump();
      await tester.pump();
      expect(
        find.byType(SuggestionChipRow),
        findsOneWidget,
        reason: 'the fixed start chips still show',
      );
      expect(find.text('Kaffee'), findsNothing);
    });

    testWidgets('all done: empty state with checkout, then "Erledigt"', (
      tester,
    ) async {
      final setup = _Setup(
        items: AsyncData([
          _item('e', 'Eier', checked: true, checkedAt: DateTime(2026, 1, 2)),
          _item('n', 'Nudeln', checked: true),
        ]),
      );
      await _pump(tester, setup);
      expect(find.text(_en('list_detail_all_done_title')), findsOneWidget);
      expect(
        find.text(_en('list_detail_all_done_message', {'count': '2'})),
        findsOneWidget,
      );
      expect(find.text('DONE'), findsOneWidget);
      expect(_cart, findsNothing);
      await tester.tap(find.text(_en('list_detail_menu_checkout')));
      await tester.pump();
      expect(setup.actions.calls, ['checkout']);
    });

    // A-V9: Teil B's checkout flow shows the success moment, not the list.
    testWidgets('a saved trip shows no second success moment', (tester) async {
      final setup = _Setup(
        items: AsyncData([
          _item('e', 'Eier', checked: true, checkedAt: DateTime(2026, 1, 2)),
          _item('n', 'Nudeln', checked: true),
        ]),
      );
      setup.actions.checkoutResult = true;
      await _pump(tester, setup);
      await tester.tap(find.text(_en('list_detail_menu_checkout')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      // The old moment said "Trip saved." (list_shop_saved_title, gone).
      expect(find.text('Trip saved.'), findsNothing);
      await tester.pumpAndSettle(const Duration(seconds: 5));
    });

    testWidgets('first load without local data: calm placeholders', (
      tester,
    ) async {
      await _pump(tester, _Setup(items: const AsyncLoading()));
      expect(find.byType(SkeletonSection), findsNWidgets(2));
      expect(find.byType(EmptyState), findsNothing);
    });

    testWidgets('load error without local data: status row with retry', (
      tester,
    ) async {
      final setup = _Setup(
        items: AsyncError(Exception('offline'), StackTrace.empty),
      );
      await _pump(tester, setup);
      expect(find.text(_en('list_detail_load_error')), findsOneWidget);
      final loads = setup.notifier.loads;
      await tester.tap(find.text(_en('common_try_again')));
      await tester.pump();
      expect(setup.notifier.loads, loads + 1);
    });

    testWidgets('offline: status row, list stays usable', (tester) async {
      await _pump(tester, _Setup(offline: true));
      final status = tester.widget<StatusRow>(find.byType(StatusRow));
      expect(status.kind, StatusKind.offline);
      expect(_row('Feta'), findsOneWidget);
    });
  });

  group('Avo context', () {
    testWidgets('set to the list while open, cleared when it is left', (
      tester,
    ) async {
      final container = await _pump(tester, _Setup());
      await tester.pump();
      expect(
        container.read(avoScreenContextProvider),
        const AvoScreenContext(
          screen: 'list',
          listId: _listId,
          listName: 'Wocheneinkauf',
        ),
      );
    });

    testWidgets('cleared after leaving', (tester) async {
      final setup = _Setup();
      final container = ProviderContainer(overrides: setup.overrides);
      addTearDown(container.dispose);
      await loadLayoutFonts();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: layoutHarness(
            const LayoutCase(width: 390, scale: 1),
            setup.screen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(container.read(avoScreenContextProvider)?.screen, 'list');
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const SizedBox(),
        ),
      );
      await tester.pump();
      expect(container.read(avoScreenContextProvider), isNull);
    });
  });

  group('empty list, add field focused (G11)', () {
    // With the keyboard open a touch on the list closes it, so the person
    // cannot move the empty state out from under the chips themselves.

    /// The empty list with the add field focused above a [keyboard].
    Future<void> pumpFocused(
      WidgetTester tester,
      _Setup setup,
      LayoutCase layout,
      double keyboard,
    ) async {
      await loadLayoutFonts();
      tester.view.physicalSize = Size(layout.width * 3, kLayoutHeight * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: setup.overrides,
          child: layoutHarness(
            layout,
            Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(viewInsets: EdgeInsets.only(bottom: keyboard)),
                child: setup.screen(focusAdd: true),
              ),
            ),
          ),
        ),
      );
      // Focus, the chips, the list moving clear of them.
      await _reveal(tester);
    }

    /// The link ends above the chip row and, if [whole], starts below the
    /// toolbar.
    void expectLinkClear(WidgetTester tester, {bool whole = true}) {
      final link = find.text(_en('list_detail_menu_import'));
      expect(link, findsOneWidget);
      final linkRect = tester.getRect(link);
      final chipRect = tester.getRect(find.byType(SuggestionChipRow));
      final toolbar = tester.getRect(find.byType(ListDetailToolbar));
      expect(
        linkRect.bottom,
        lessThanOrEqualTo(chipRect.top + 0.5),
        reason:
            'link ends at ${linkRect.bottom}, chips start at ${chipRect.top}',
      );
      if (!whole) return;
      // The whole link, also at AX5 on 320 pt above a keyboard (two lines
      // in the 152 pt between toolbar and chips).
      expect(
        linkRect.top,
        greaterThanOrEqualTo(toolbar.bottom - 0.5),
        reason:
            'link starts at ${linkRect.top}, the toolbar ends at '
            '${toolbar.bottom}',
      );
    }

    final cases = <(LayoutCase, double)>[
      (const LayoutCase(width: 390, scale: 1), 336),
      (
        const LayoutCase(width: 402, scale: 1.35, brightness: Brightness.dark),
        336,
      ),
      (const LayoutCase(width: 390, scale: 2), 336),
      (const LayoutCase(width: 402, scale: 3.1), 336),
      (const LayoutCase(width: 375, scale: 3.1, bold: true), 300),
      (const LayoutCase(width: 320, scale: 3.1), 300),
      (const LayoutCase(width: 320, scale: 3.1, reduceMotion: true), 300),
    ];
    for (final (layout, keyboard) in cases) {
      testWidgets('"Import a note" stands above the chips and takes the tap '
          'at $layout', (tester) async {
        final setup = _Setup(items: const AsyncData([]));
        await pumpFocused(tester, setup, layout, keyboard);
        expect(find.byType(SuggestionChipRow), findsOneWidget);
        expectLinkClear(tester);
        expect(tester.takeException(), isNull);

        await tester.tap(find.text(_en('list_detail_menu_import')));
        await tester.pump();
        expect(setup.actions.calls, ['import:$_listId']);
        expect(setup.notifier.added, isEmpty, reason: 'no chip took the tap');
        await _settleTimers(tester);
      });
    }

    testWidgets('typing a long entry at AX5: the link stays above the chips '
        'as they wrap', (tester) async {
      final setup = _Setup(items: const AsyncData([]));
      await pumpFocused(
        tester,
        setup,
        const LayoutCase(width: 402, scale: 3.1),
        336,
      );
      final before = tester.getRect(find.byType(SuggestionChipRow));
      await tester.enterText(find.byType(EditableText), 'Laktosefreie Milch');
      await _reveal(tester);
      final after = tester.getRect(find.byType(SuggestionChipRow));
      expect(after.height, greaterThan(before.height), reason: 'wrapped');
      // A taller field and two chip lines leave less room than the link's
      // two lines: its end stays above the chips, never under them.
      expectLinkClear(tester, whole: false);
      await _settleTimers(tester);
    });

    testWidgets('a start chip that comes later and wraps at AX5: the link '
        'moves clear of it', (tester) async {
      // Only the chip row grows: the add field's computed top already
      // counts two chip lines at AX sizes, so only its size says so.
      final frequent = <String>[];
      final setup = _Setup(items: const AsyncData([]), frequent: frequent);
      await pumpFocused(
        tester,
        setup,
        const LayoutCase(width: 402, scale: 3.1),
        336,
      );
      final before = tester.getRect(find.byType(SuggestionChipRow));
      frequent.add('Laktosefreie Bio-Vollmilch');
      ProviderScope.containerOf(
        tester.element(find.byType(ListDetailScreen)),
      ).invalidate(addFrequentItemNamesProvider);
      await _reveal(tester);
      expect(find.text('Laktosefreie Bio-Vollmilch'), findsOneWidget);
      final after = tester.getRect(find.byType(SuggestionChipRow));
      expect(after.height, greaterThan(before.height), reason: 'wrapped');
      expectLinkClear(tester, whole: false);
    });

    testWidgets('without focus the empty state stays where it is', (
      tester,
    ) async {
      final setup = _Setup(items: const AsyncData([]));
      await _pump(tester, setup);
      await _reveal(tester);
      expect(_listPosition(tester).pixels, 0);
    });
  });

  layoutMatrix('ListDetailScreen with aisles and "Erledigt"', (context) {
    final setup = _Setup(offers: true);
    return ProviderScope(
      overrides: setup.overrides,
      child: SizedBox(height: kLayoutHeight, child: setup.screen()),
    );
  }, checkTapTargets: true);

  layoutMatrix('ListDetailScreen empty', (context) {
    final setup = _Setup(items: const AsyncData([]));
    return ProviderScope(
      overrides: setup.overrides,
      child: SizedBox(height: kLayoutHeight, child: setup.screen()),
    );
  });

  layoutMatrix('ListDetailScreen all done, "Erledigt" open', (context) {
    final setup = _Setup(
      items: AsyncData([
        _item('e', 'Eier', checked: true),
        _item(
          'n',
          'Nudeln mit einem sehr langen Namen für die Probe',
          checked: true,
        ),
      ]),
    );
    return ProviderScope(
      overrides: setup.overrides,
      child: SizedBox(height: kLayoutHeight, child: setup.screen()),
    );
  });
}
