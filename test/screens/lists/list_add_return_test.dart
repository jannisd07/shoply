import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shoply/data/models/shopping_item_model.dart';
import 'package:shoply/presentation/screens/lists/widgets/add_suggestions.dart';
import 'package:shoply/presentation/screens/lists/widgets/list_detail_composer.dart';
import 'package:shoply/presentation/state/auth_provider.dart';
import 'package:shoply/presentation/state/items_provider.dart';
import 'package:shoply/presentation/widgets/design/add_item_accessory.dart';
import 'package:shoply/presentation/widgets/design/suggestion_chips.dart';
import 'package:shoply/presentation/widgets/slots/b_slots.dart';

import '../../layout/layout_matrix.dart';

/// F1 T4 a): Return in the list's add field. The field is typed into like
/// on the phone: a tap, then text from the keyboard (no `enterText`, which
/// would quietly reconnect the keyboard first).

/// The list's items without a server.
class _Items extends StateNotifier<AsyncValue<List<ShoppingItemModel>>>
    implements ItemsNotifier {
  _Items() : super(const AsyncValue.data([]));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Field {
  _Field(this.controller, this.focus, this.submitted);

  final TextEditingController controller;
  final FocusNode focus;
  final List<String> submitted;
}

/// The composer as the list uses it: Return hands the text over, the list
/// clears the field (like `_ListDetailScreenState._submit`).
Future<_Field> _pump(
  WidgetTester tester, {
  bool offers = true,
  ValueNotifier<String?>? total,
}) async {
  await loadLayoutFonts();
  tester.view.physicalSize = const Size(390 * 3, kLayoutHeight * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final controller = TextEditingController();
  final focus = FocusNode();
  addTearDown(controller.dispose);
  addTearDown(focus.dispose);
  final submitted = <String>[];
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        offersAvailableProvider.overrideWithValue(offers),
        authUserIdProvider.overrideWithValue(null),
        itemsNotifierProvider.overrideWith((ref, id) => _Items()),
        addFrequentItemNamesProvider.overrideWith((ref) async => const []),
        addRestockNamesProvider.overrideWithValue(const []),
        addTripCandidatesProvider.overrideWithValue(const []),
      ],
      child: layoutHarness(
        const LayoutCase(width: 390, scale: 1),
        Stack(
          children: [
            AccessoryDock(
              child: ValueListenableBuilder<String?>(
                valueListenable: total ?? ValueNotifier<String?>(null),
                builder: (context, sum, _) => ListDetailComposer(
                  listId: 'l1',
                  controller: controller,
                  focusNode: focus,
                  totalText: sum,
                  onSubmitted: (text) {
                    submitted.add(text);
                    controller.clear();
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pump();
  return _Field(controller, focus, submitted);
}

/// Types [text] through the keyboard connection only.
Future<void> _type(WidgetTester tester, String text) async {
  tester.testTextInput.updateEditingValue(
    TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    ),
  );
  await tester.pump();
  // Past the offers' typing pause, so the chips get their badge too.
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('the keyboard stays connected when the suggestions appear', (
    tester,
  ) async {
    final field = await _pump(tester);
    await tester.tap(find.byType(CupertinoTextField));
    await tester.pump();
    await tester.pump();
    expect(field.focus.hasFocus, isTrue);
    expect(
      find.byType(SuggestionChipRow),
      findsOneWidget,
      reason: 'the start chips show above the field',
    );
    expect(tester.testTextInput.hasAnyClients, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);

    await _type(tester, 'Milch');
    expect(field.controller.text, 'Milch');
    expect(tester.testTextInput.hasAnyClients, isTrue);
  });

  testWidgets('Return adds the item, empties the field, keeps the keyboard', (
    tester,
  ) async {
    final field = await _pump(tester);
    await tester.tap(find.byType(CupertinoTextField));
    await tester.pump();

    await _type(tester, '2 Milch');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.pump();
    expect(field.submitted, ['2 Milch']);
    expect(field.controller.text, isEmpty);
    expect(field.focus.hasFocus, isTrue);
    expect(tester.testTextInput.hasAnyClients, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);

    // Straight on with the next one, as in Reminders.
    await _type(tester, 'Brot');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(field.submitted, ['2 Milch', 'Brot']);
    expect(field.controller.text, isEmpty);
  });

  testWidgets('Return also works without offers (no badge while typing)', (
    tester,
  ) async {
    final field = await _pump(tester, offers: false);
    await tester.tap(find.byType(CupertinoTextField));
    await tester.pump();
    await _type(tester, 'Eier');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(field.submitted, ['Eier']);
    await _type(tester, 'Butter');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(field.submitted, ['Eier', 'Butter']);
  });

  testWidgets('the sum appearing while typing keeps the keyboard', (
    tester,
  ) async {
    final total = ValueNotifier<String?>(null);
    addTearDown(total.dispose);
    final field = await _pump(tester, total: total);
    await tester.tap(find.byType(CupertinoTextField));
    await tester.pump();
    await _type(tester, 'Kaffee');
    // The first price on the list: "≈ 4,99 €" shows at the end.
    total.value = '≈ 4,99 €';
    await tester.pump();
    expect(find.text('≈ 4,99 €'), findsOneWidget);
    expect(tester.testTextInput.hasAnyClients, isTrue);
    await _type(tester, 'Kaffee 500 g');
    expect(field.controller.text, 'Kaffee 500 g');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(field.submitted, ['Kaffee 500 g']);
  });

  testWidgets(
    'Return on a hardware keyboard goes through the platform and adds the '
    'item',
    (tester) async {
      final field = await _pump(tester);
      await tester.tap(find.byType(CupertinoTextField));
      await tester.pump();
      await _type(tester, 'Hafermilch');
      // The key is left to UIKit, which takes it after the last letter and
      // calls the field's "done" action. Read here, it could run ahead of
      // letters still on their way ("Apfe").
      expect(await tester.sendKeyEvent(LogicalKeyboardKey.enter), isFalse);
      expect(field.submitted, isEmpty);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(field.submitted, ['Hafermilch']);
      expect(field.controller.text, isEmpty);
      expect(field.focus.hasFocus, isTrue);

      await _type(tester, 'Tofu');
      expect(
        await tester.sendKeyEvent(LogicalKeyboardKey.numpadEnter),
        isFalse,
      );
      expect(field.submitted, ['Hafermilch']);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(field.submitted, ['Hafermilch', 'Tofu']);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    'hardware Return while a word is being composed is left to the input '
    'method',
    (tester) async {
      final field = await _pump(tester);
      await tester.tap(find.byType(CupertinoTextField));
      await tester.pump();
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'Mil',
          selection: TextSelection.collapsed(offset: 3),
          composing: TextRange(start: 0, end: 3),
        ),
      );
      await tester.pump();
      expect(await tester.sendKeyEvent(LogicalKeyboardKey.enter), isFalse);
      await tester.pump();
      expect(field.submitted, isEmpty);
    },
    variant: TargetPlatformVariant(const {
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );

  testWidgets(
    'Return on a hardware keyboard outside iOS adds the item in the app',
    (tester) async {
      final field = await _pump(tester);
      await tester.tap(find.byType(CupertinoTextField));
      await tester.pump();
      await _type(tester, 'Hafermilch');
      // Android's engine would put a line break into the multi-line field.
      expect(await tester.sendKeyEvent(LogicalKeyboardKey.enter), isTrue);
      await tester.pump();
      expect(field.submitted, ['Hafermilch']);
      expect(field.controller.text, isEmpty);
      expect(field.focus.hasFocus, isTrue);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets('Return with an empty field adds nothing', (tester) async {
    final field = await _pump(tester);
    await tester.tap(find.byType(CupertinoTextField));
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(field.submitted, isEmpty);
    expect(field.focus.hasFocus, isTrue);
  });
}
