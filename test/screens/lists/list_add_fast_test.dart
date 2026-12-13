// "10 schnelle Artikel" (review 2026-12-13): ten items typed and sent with
// Return back to back, faster than a frame, each land as their own row under
// their own name, and the field ends empty. Text and Return come over the
// keyboard connection only, the way UIKit sends them (Return as the field's
// "done" action, after the last letter).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shoply/data/models/shopping_item_model.dart';
import 'package:shoply/data/models/shopping_list_model.dart';
import 'package:shoply/data/repositories/item_repository.dart';
import 'package:shoply/data/services/connectivity_service.dart';
import 'package:shoply/presentation/screens/lists/list_detail_screen.dart';
import 'package:shoply/presentation/screens/lists/widgets/add_suggestions.dart';
import 'package:shoply/presentation/screens/lists/widgets/list_detail_data.dart';
import 'package:shoply/presentation/screens/profile/settings/data/list_preferences.dart';
import 'package:shoply/presentation/state/auth_provider.dart';
import 'package:shoply/presentation/state/items_provider.dart';
import 'package:shoply/presentation/widgets/slots/b_slots.dart';

import '../../layout/layout_matrix.dart';

const _listId = 'l1';
final _at = DateTime(2026, 1, 1);

ShoppingItemModel _row(String id, String name, int order) => ShoppingItemModel(
  id: id,
  listId: _listId,
  name: name,
  quantity: 1,
  category: 'other',
  categoryId: 'other',
  orderIndex: order,
  createdAt: _at,
  updatedAt: _at,
);

class _FakeRepository extends Fake implements ItemRepository {}

/// Shows every add as a new row at once (like the notifier's row before the
/// server answers) and answers with it; never loads.
class _Items extends ItemsNotifier {
  _Items() : super(_FakeRepository(), _listId) {
    state = AsyncData([_row('a', 'Avocados', 0), _row('m', 'Hafermilch', 1)]);
  }

  final added = <String>[];

  List<ShoppingItemModel> get rows => state.valueOrNull ?? const [];

  @override
  Future<void> loadItems() async {}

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
    added.add(name);
    final row = _row('new-${added.length}', name, rows.length);
    state = AsyncData([...rows, row]);
    onShown?.call(row);
    return row;
  }
}

/// The list with two rows, the add field focused and connected.
Future<_Items> _pumpList(WidgetTester tester) async {
  await loadLayoutFonts();
  tester.view.physicalSize = const Size(390 * 3, kLayoutHeight * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final items = _Items();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        itemsNotifierProvider.overrideWith((ref, id) => items),
        listDetailListProvider.overrideWith(
          (ref, id) => ShoppingListModel(
            id: _listId,
            name: 'Wocheneinkauf',
            ownerId: 'u1',
            createdAt: _at,
            updatedAt: _at,
          ),
        ),
        listDetailMembersProvider.overrideWith((ref, id) async => const []),
        authUserIdProvider.overrideWithValue('u1'),
        currentUserProvider.overrideWith((ref) async => null),
        isOfflineProvider.overrideWithValue(false),
        offersAvailableProvider.overrideWithValue(false),
        listDetailActionsProvider.overrideWithValue(const ListDetailActions()),
        addRestockNamesProvider.overrideWithValue(const []),
        addFrequentItemNamesProvider.overrideWith((ref) async => const []),
        addTripCandidatesProvider.overrideWithValue(const []),
        listPreferencesProvider.overrideWith(
          (ref) => ListPreferencesNotifier(null),
        ),
      ],
      child: layoutHarness(
        const LayoutCase(width: 390, scale: 1),
        const ListDetailScreen(listId: _listId, listName: 'Wocheneinkauf'),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await tester.showKeyboard(find.byType(EditableText));
  await tester.pump();
  return items;
}

/// Text arriving from the keyboard connection, cursor at the end.
void _fromKeyboard(WidgetTester tester, String text) =>
    tester.testTextInput.updateEditingValue(
      TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      ),
    );

TextEditingController _controller(WidgetTester tester) =>
    tester.widget<EditableText>(find.byType(EditableText)).controller;

/// The last add's scroll and highlight, then its timers run out.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pump(const Duration(seconds: 11));
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('ten items sent with Return faster than a frame: ten rows, '
      'each under its own name, the field empty', (tester) async {
    final items = await _pumpList(tester);
    final start = items.rows.length;
    const names = [
      'Apfel',
      'Birne',
      'Brot',
      'Butter',
      'Käse',
      'Joghurt',
      'Tomaten',
      'Gurke',
      'Reis',
      'Tee',
    ];
    // No frame in between: each word, then its Return.
    for (final name in names) {
      _fromKeyboard(tester, name);
      await tester.testTextInput.receiveAction(TextInputAction.done);
    }

    expect(items.added, names);
    expect(items.rows.skip(start).map((i) => i.name), names);
    expect(_controller(tester).text, isEmpty);
    expect(
      tester.testTextInput.editingState!['text'],
      isEmpty,
      reason: 'the keyboard heard the clear',
    );

    await tester.pump();
    expect(_controller(tester).text, isEmpty);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
      isTrue,
    );
    await _settle(tester);
  });

  testWidgets('ten items with a frame after each Return: the field keeps its '
      'focus and the same keyboard connection throughout', (tester) async {
    final items = await _pumpList(tester);
    const names = [
      'Apfel',
      'Birne',
      'Brot',
      'Butter',
      'Käse',
      'Joghurt',
      'Tomaten',
      'Gurke',
      'Reis',
      'Tee',
    ];
    final focus = tester
        .widget<EditableText>(find.byType(EditableText))
        .focusNode;
    tester.testTextInput.log.clear();
    for (final name in names) {
      _fromKeyboard(tester, name);
      expect(_controller(tester).text, name, reason: '"$name" landed');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(focus.hasFocus, isTrue, reason: 'after "$name"');
      expect(tester.testTextInput.hasAnyClients, isTrue);
    }
    // Flutter reconnects the keyboard after an action when the field has
    // onSubmitted; keys typed on a hardware keyboard meanwhile are lost.
    final calls = tester.testTextInput.log.map((c) => c.method).toSet();
    expect(
      calls,
      isNot(
        anyOf(
          contains('TextInput.clearClient'),
          contains('TextInput.setClient'),
          contains('TextInput.hide'),
        ),
      ),
      reason: 'the same connection throughout',
    );
    expect(items.added, names);
    expect(_controller(tester).text, isEmpty);
    await _settle(tester);
  });

  testWidgets('a keyboard several letters behind (simulator log): rows Kiwi, '
      'Plum, Fig, the field empty', (tester) async {
    final items = await _pumpList(tester);
    final start = items.rows.length;
    Future<void> burst(List<String> updates) async {
      for (final u in updates) {
        _fromKeyboard(tester, u);
      }
      await tester.testTextInput.receiveAction(TextInputAction.done);
    }

    await burst(['Kiwi']);
    await burst(['KiwiP', 'KiwiPl', 'KiwiPlu', 'KiwiPlum']);
    await burst(['KiwiPlumF', 'KiwiPlumFi', 'KiwiPlumFig']);
    await tester.pump();
    expect(items.added, ['Kiwi', 'Plum', 'Fig']);
    expect(items.rows.skip(start).map((i) => i.name), ['Kiwi', 'Plum', 'Fig']);
    expect(_controller(tester).text, isEmpty);
    await _settle(tester);
  });

  testWidgets('a keyboard update that still carries the added text does not '
      'bring it back ("ApfelB" after "Apfel": only "B")', (tester) async {
    final items = await _pumpList(tester);
    _fromKeyboard(tester, 'Apfel');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    expect(_controller(tester).text, isEmpty);
    // UIKit had not seen the clear yet and went on from "Apfel".
    _fromKeyboard(tester, 'ApfelB');
    await tester.pump();
    expect(_controller(tester).text, 'B');
    _fromKeyboard(tester, 'Birne');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    expect(items.added, ['Apfel', 'Birne']);
    await _settle(tester);
  });
}
