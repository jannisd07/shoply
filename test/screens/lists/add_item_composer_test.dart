import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shoply/data/models/shopping_item_model.dart';
import 'package:shoply/presentation/screens/lists/widgets/add_suggestions.dart';
import 'package:shoply/presentation/screens/lists/widgets/list_detail_composer.dart';
import 'package:shoply/presentation/screens/lists/widgets/list_maybe_also.dart';
import 'package:shoply/presentation/screens/offers/offer_detail_screen.dart';
import 'package:shoply/presentation/screens/offers/region_screen.dart';
import 'package:shoply/presentation/state/auth_provider.dart';
import 'package:shoply/presentation/state/items_provider.dart';
import 'package:shoply/presentation/widgets/common/liquid_glass_container.dart';
import 'package:shoply/presentation/widgets/design/add_item_accessory.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/glass_surface.dart';
import 'package:shoply/presentation/widgets/design/suggestion_chips.dart';
import 'package:shoply/presentation/widgets/slots/b_slots.dart';

import '../../layout/layout_matrix.dart';
import '../offers/offer_test_harness.dart';

/// A3 for the add field of the list: on iOS the old composer clipped its
/// text (owner's mother, iPhone 13 Pro, display zoom "Larger Text" =
/// 320 pt, and larger text sizes at 390 pt). The list's [ListDetailComposer]
/// must never be shorter than its text at any width from 320 to 440 pt and
/// any text size up to 3.1×, with and without the "≈ … €" sum.
///
/// G4: the glass suggestion chips above it (start chips, the typed text,
/// completions, the offer badge, the postcode chip).
const _long = 'Laktosefreie Bio-Vollmilch 3,8 % für den Kaffee am Morgen';
const _sum = '≈ 23,80 €';

Future<void> _pump(
  WidgetTester tester, {
  required LayoutCase layout,
  String text = '',
  String? sum,
  TextEditingController? controller,
  FocusNode? focus,
  ValueChanged<String>? onSubmitted,
  ValueChanged<ComposerItem>? onAddItem,
  List<Override>? chips,
  bool Function()? refocusAllowed,
}) async {
  await loadLayoutFonts();
  tester.view.physicalSize = Size(layout.width * 3, kLayoutHeight * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final field = controller ?? TextEditingController(text: text);
  final node = focus ?? FocusNode();
  if (controller == null) addTearDown(field.dispose);
  if (focus == null) addTearDown(node.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        offersAvailableProvider.overrideWithValue(false),
        offersRemoteEnabledProvider.overrideWithValue(false),
        authUserIdProvider.overrideWithValue(null),
        // Typing focuses the field, and the chips read the list's items.
        ...chips ?? _chipOverrides(),
      ],
      child: layoutHarness(
        layout,
        Stack(
          children: [
            AccessoryDock(
              child: ListDetailComposer(
                listId: 'l1',
                controller: field,
                focusNode: node,
                onSubmitted: onSubmitted ?? (_) {},
                onAddItem: onAddItem,
                totalText: sum,
                refocusAllowed: refocusAllowed,
              ),
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pump();
}

final _at = DateTime(2026, 11, 9, 10);

ShoppingItemModel _item(String name, {bool checked = false}) =>
    ShoppingItemModel(
      id: name,
      listId: 'l1',
      name: name,
      isChecked: checked,
      createdAt: _at,
      updatedAt: _at,
    );

/// The list's items without a server.
class _Items extends StateNotifier<AsyncValue<List<ShoppingItemModel>>>
    implements ItemsNotifier {
  _Items(List<ShoppingItemModel> items) : super(AsyncValue.data(items));

  /// [item] is open on the list now (as after an add).
  void putForTest(ShoppingItemModel item) =>
      state = AsyncValue.data([...?state.valueOrNull, item]);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// "Nicht mehr vorschlagen" without storage: records every hidden name.
class _RecordingHidden extends MaybeAlsoHiddenNotifier {
  _RecordingHidden(Ref ref, this.log) : super(ref, null);

  final List<String> log;

  @override
  void hide(String name) {
    log.add(name);
    super.hide(name);
  }
}

/// Teil B's recording list whose adds answer only on [release] (a slow
/// save), failing then when [fail] is set.
class _HeldItems extends RecordingItemsNotifier {
  _HeldItems({super.fail}) : super(const []);

  final _answer = Completer<void>();

  void release() => _answer.complete();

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
    await _answer.future;
    return super.addItem(
      name: name,
      quantity: quantity,
      unit: unit,
      price: price,
      priceCurrency: priceCurrency,
      priceRetailer: priceRetailer,
      autoParse: autoParse,
    );
  }
}

/// The chip sources (B's providers) without a server.
List<Override> _chipOverrides({
  List<ShoppingItemModel> items = const [],
  List<String> frequent = const [],
  List<String> restock = const [],
  List<String>? hiddenLog,
  ValueChanged<_Items>? onList,
}) => [
  itemsNotifierProvider.overrideWith((ref, id) {
    final list = _Items(items);
    onList?.call(list);
    return list;
  }),
  addFrequentItemNamesProvider.overrideWith((ref) async => frequent),
  addRestockNamesProvider.overrideWithValue(restock),
  addTripCandidatesProvider.overrideWithValue(const []),
  maybeAlsoHiddenProvider.overrideWith(
    (ref) => _RecordingHidden(ref, hiddenLog ?? <String>[]),
  ),
];

/// The chips the row was given (in order; the row shows those that fit).
List<SuggestionChipData> _chips(WidgetTester tester) {
  final row = find.byType(SuggestionChipRow);
  if (row.evaluate().isEmpty) return const [];
  return tester.widget<SuggestionChipRow>(row).chips;
}

List<String> _labels(WidgetTester tester) => [
  for (final chip in _chips(tester)) chip.label,
];

/// A visible chip by its text (not the field's own text).
Finder _chip(String label) => find.descendant(
  of: find.byType(SuggestionChipRow),
  matching: find.text(label),
);

/// The composer on a stand-in list in Teil B's offer harness (router,
/// toasts, German), focused. Offers come from [overrides] (`offersOn`).
Future<
  ({TextEditingController controller, FocusNode focus, List<String> submitted})
>
_pumpWithOffers(WidgetTester tester, List<Override> overrides) async {
  final controller = TextEditingController();
  final focus = FocusNode();
  addTearDown(controller.dispose);
  addTearDown(focus.dispose);
  final submitted = <String>[];
  await pumpOffers(
    tester,
    SizedBox(
      width: 390,
      height: 520,
      child: Stack(
        children: [
          AccessoryDock(
            child: ListDetailComposer(
              listId: testListId,
              controller: controller,
              focusNode: focus,
              onSubmitted: submitted.add,
            ),
          ),
        ],
      ),
    ),
    overrides: [
      ...overrides,
      authUserIdProvider.overrideWithValue(null),
      addFrequentItemNamesProvider.overrideWith((ref) async => const []),
      addRestockNamesProvider.overrideWithValue(const []),
      addTripCandidatesProvider.overrideWithValue(const []),
    ],
  );
  focus.requestFocus();
  await tester.pumpAndSettle();
  return (controller: controller, focus: focus, submitted: submitted);
}

void _expectFieldNotClipped(WidgetTester tester, String label) {
  final box = tester.renderObject<RenderBox>(find.byType(CupertinoTextField));
  final needed = box.getMinIntrinsicHeight(box.size.width);
  expect(
    box.size.height,
    greaterThanOrEqualTo(needed - 0.5),
    reason:
        '$label: field is ${box.size.height.toStringAsFixed(1)} pt tall '
        'but its text needs ${needed.toStringAsFixed(1)} pt',
  );
  final glass = tester.getSize(
    find
        .descendant(
          of: find.byType(AddItemAccessory),
          matching: find.byType(GlassSurface),
        )
        .first,
  );
  expect(
    glass.height,
    greaterThanOrEqualTo(box.size.height - 0.5),
    reason: '$label: the glass must be as tall as the field',
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('A3 on the iOS glass path (list add field)', () {
    final iOS = TargetPlatformVariant.only(TargetPlatform.iOS);
    for (final width in kLayoutWidths) {
      for (final scale in kLayoutTextScales) {
        final layout = LayoutCase(width: width, scale: scale);
        for (final sum in [null, _sum]) {
          final withSum = sum == null ? '' : ', with sum';
          testWidgets('placeholder fits at $width pt, text x$scale$withSum', (
            tester,
          ) async {
            await _pump(tester, layout: layout, sum: sum);
            expect(
              find.byType(LiquidGlassContainer),
              findsOneWidget,
              reason: 'the iOS glass path must be the one under test',
            );
            _expectFieldNotClipped(tester, 'empty');
            expectNoClippedText(tester, reason: 'empty at $layout');
            expect(tester.takeException(), isNull);
          }, variant: iOS);

          testWidgets('long entry wraps instead of clipping at $width pt, '
              'text x$scale$withSum', (tester) async {
            await _pump(tester, layout: layout, text: _long, sum: sum);
            _expectFieldNotClipped(tester, 'long text');
            expectNoClippedText(tester, reason: 'long at $layout');
            expect(tester.takeException(), isNull);
          }, variant: iOS);
        }
      }
    }

    testWidgets('bold text at 320 pt and AX5 is not clipped either', (
      tester,
    ) async {
      await _pump(
        tester,
        layout: const LayoutCase(width: 320, scale: 3.1, bold: true),
        text: _long,
        sum: _sum,
      );
      _expectFieldNotClipped(tester, 'bold AX5');
      expectNoClippedText(tester);
    }, variant: iOS);
  });

  group('ListDetailComposer', () {
    const layout = LayoutCase(width: 390, scale: 1);

    testWidgets('placeholder "Add item", sum at the end, no mic', (
      tester,
    ) async {
      await _pump(tester, layout: layout, sum: _sum);
      expect(find.text('Add item'), findsOneWidget);
      expect(find.text(_sum), findsOneWidget);
      expect(find.bySemanticsLabel('Dictate'), findsNothing);
      expect(
        tester
            .widget<AddItemAccessory>(find.byType(AddItemAccessory))
            .onDictate,
        isNull,
      );
    });

    testWidgets('no sum without a total', (tester) async {
      await _pump(tester, layout: layout);
      expect(find.textContaining('≈'), findsNothing);
    });

    testWidgets('Return hands the text over', (tester) async {
      final submitted = <String>[];
      await _pump(tester, layout: layout, onSubmitted: submitted.add);
      await tester.enterText(find.byType(CupertinoTextField), ' 2 Milch ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(submitted, ['2 Milch']);
    });
  });

  group('G4 suggestion chips', () {
    const layout = LayoutCase(width: 390, scale: 1);

    testWidgets('before the first letter: own items, then the fixed ones, '
        'none open on the list', (tester) async {
      final submitted = <String>[];
      final focus = FocusNode();
      final controller = TextEditingController();
      addTearDown(focus.dispose);
      addTearDown(controller.dispose);
      await _pump(
        tester,
        layout: layout,
        focus: focus,
        controller: controller,
        onSubmitted: submitted.add,
        chips: _chipOverrides(
          items: [_item('Eggs'), _item('Bread', checked: true)],
          frequent: ['Tofu'],
        ),
      );
      expect(
        find.byType(SuggestionChipRow),
        findsNothing,
        reason: 'no keyboard, no chips',
      );
      focus.requestFocus();
      await tester.pumpAndSettle();

      // "Eggs" is open on the list already; a checked "Bread" is not.
      expect(_labels(tester), ['Tofu', 'Milk', 'Bread', 'Bananas', 'Butter']);
      final first = _chips(tester).first;
      expect(first.primary, isFalse);
      expect(first.badge, isNull);
      expect(first.semanticLabel, 'Add Tofu');
      expect(first.onLongPress, isNotNull);
      expect(
        first.longPressLabel,
        'Don’t suggest again',
        reason: 'VoiceOver lists the long press as an action',
      );
      expect(
        tester
            .widget<SuggestionChipRow>(find.byType(SuggestionChipRow))
            .semanticLabel,
        'Suggestions',
      );

      await tester.tap(_chip('Tofu'));
      await tester.pump();
      expect(submitted, ['Tofu']);
      expect(controller.text, isEmpty, reason: 'the empty field stays');
      expect(focus.hasFocus, isTrue, reason: 'the keyboard stays');
    });

    testWidgets('rhythm and own items replace the fixed ones from five', (
      tester,
    ) async {
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await _pump(
        tester,
        layout: layout,
        focus: focus,
        chips: _chipOverrides(
          restock: ['Joghurt'],
          frequent: ['Hafermilch', 'Tofu', 'Äpfel', 'Kaffee'],
        ),
      );
      focus.requestFocus();
      await tester.pumpAndSettle();
      expect(_labels(tester), [
        'Joghurt',
        'Hafermilch',
        'Tofu',
        'Äpfel',
        'Kaffee',
      ]);
    });

    testWidgets('typing: the typed text first and tinted, then at most two '
        'completions with the quantity kept', (tester) async {
      final submitted = <String>[];
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await _pump(
        tester,
        layout: layout,
        focus: focus,
        onSubmitted: submitted.add,
        chips: _chipOverrides(
          frequent: ['Milchreis', 'Milchschnitte', 'Milchbrötchen', 'Mehl'],
        ),
      );
      focus.requestFocus();
      await tester.pump();

      // Slot 0 is always exactly the typed text: nothing moves under the
      // finger while typing.
      for (final typed in ['2', '2 M', '2 Mi', '2 Mil']) {
        await tester.enterText(find.byType(CupertinoTextField), typed);
        await tester.pump();
        final first = _chips(tester).first;
        expect(first.label, typed);
        expect(first.primary, isTrue, reason: typed);
        expect(first.semanticLabel, 'Add $typed');
        expect(first.badge, isNull, reason: 'no offers');
        expect(first.onLongPress, isNull, reason: 'no offer to open');
        expect(first.longPressLabel, isNull);
      }
      expect(_labels(tester), ['2 Mil', '2 Milchreis', '2 Milchschnitte']);
      expect(_chips(tester).skip(1).any((c) => c.primary), isFalse);
      expect(_chips(tester)[1].semanticLabel, 'Add 2 Milchreis');

      await tester.pumpAndSettle();
      await tester.tap(_chip('2 Milchreis'));
      await tester.pump();
      expect(submitted, ['2 Milchreis']);

      await tester.tap(_chip('2 Mil'));
      await tester.pump();
      expect(submitted, ['2 Milchreis', '2 Mil'], reason: 'same as Return');
      expect(focus.hasFocus, isTrue);

      focus.unfocus();
      // Focus changes apply after the next frame, the row goes one later.
      await tester.pump();
      await tester.pump();
      expect(find.byType(SuggestionChipRow), findsNothing);
    });

    // Review 2026-12-13 (Funde, row 2): an added item leaves the start chips
    // at once; quick taps must still add what the finger was on.
    testWidgets('quick taps on start chips add what was aimed at; after a '
        'rest the chips move up', (tester) async {
      final focus = FocusNode();
      addTearDown(focus.dispose);
      _Items? list;
      final added = <String>[];
      await _pump(
        tester,
        layout: layout,
        focus: focus,
        // Like the screen: the item is open on the list at once.
        onAddItem: (item) {
          added.add(item.name);
          list!.putForTest(_item(item.name));
        },
        chips: _chipOverrides(onList: (l) => list = l),
      );
      focus.requestFocus();
      await tester.pumpAndSettle();
      expect(_labels(tester), ['Milk', 'Bread', 'Eggs', 'Bananas', 'Butter']);
      final bread = tester.getCenter(_chip('Bread'));
      final eggs = tester.getCenter(_chip('Eggs'));

      await tester.tapAt(bread);
      await tester.pump();
      expect(_labels(tester), isNot(contains('Bread')), reason: 'on the list');
      await tester.tapAt(eggs);
      await tester.pump();
      expect(added, ['Bread', 'Eggs']);
      expect(_chip('Bread'), findsOneWidget, reason: 'held while tapping');
      expect(focus.hasFocus, isTrue);

      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(_chip('Bread'), findsNothing);
      expect(_chip('Eggs'), findsNothing);
      expect(_chip('Milk'), findsOneWidget);
      expect(_chip('Bananas'), findsOneWidget);
    });

    testWidgets('typing right after a chip tap shows the typed chip at once', (
      tester,
    ) async {
      final focus = FocusNode();
      addTearDown(focus.dispose);
      _Items? list;
      await _pump(
        tester,
        layout: layout,
        focus: focus,
        onAddItem: (item) => list!.putForTest(_item(item.name)),
        chips: _chipOverrides(onList: (l) => list = l),
      );
      focus.requestFocus();
      await tester.pumpAndSettle();

      await tester.tap(_chip('Bread'));
      await tester.pump();
      expect(_chip('Bread'), findsOneWidget, reason: 'held');

      await tester.enterText(find.byType(CupertinoTextField), 'T');
      await tester.pump();
      expect(_chip('T'), findsOneWidget, reason: 'no wait for the rest');
      expect(_chip('Bread'), findsNothing);
      await tester.pumpAndSettle();
    });

    testWidgets('a start chip is one item with its name as shown, never '
        'parsed ("Zwiebel, fein gehackt" stays one)', (tester) async {
      final submitted = <String>[];
      final items = <ComposerItem>[];
      final focus = FocusNode();
      final controller = TextEditingController();
      addTearDown(focus.dispose);
      addTearDown(controller.dispose);
      await _pump(
        tester,
        layout: layout,
        focus: focus,
        controller: controller,
        onSubmitted: submitted.add,
        onAddItem: items.add,
        chips: _chipOverrides(frequent: ['Zwiebel, fein gehackt']),
      );
      focus.requestFocus();
      await tester.pumpAndSettle();
      expect(_labels(tester).first, 'Zwiebel, fein gehackt');

      await tester.tap(_chip('Zwiebel, fein gehackt'));
      await tester.pump();
      expect(items, [
        (name: 'Zwiebel, fein gehackt', quantity: 1.0, unit: null, note: null),
      ]);
      expect(submitted, isEmpty, reason: 'not typed text');
      expect(focus.hasFocus, isTrue);
    });

    testWidgets('a completion keeps the typed quantity and takes its name as '
        'it is; the typed chip stays typed text', (tester) async {
      final submitted = <String>[];
      final items = <ComposerItem>[];
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await _pump(
        tester,
        layout: layout,
        focus: focus,
        onSubmitted: submitted.add,
        onAddItem: items.add,
        chips: _chipOverrides(frequent: ['Tomaten, passiert']),
      );
      focus.requestFocus();
      await tester.pump();
      await tester.enterText(find.byType(CupertinoTextField), '2 Tom');
      await tester.pumpAndSettle();
      expect(_labels(tester).take(2), ['2 Tom', '2 Tomaten, passiert']);

      await tester.tap(_chip('2 Tomaten, passiert'));
      await tester.pump();
      expect(items, [
        (name: 'Tomaten, passiert', quantity: 2.0, unit: null, note: null),
      ]);
      expect(submitted, isEmpty);

      await tester.tap(_chip('2 Tom'));
      await tester.pump();
      expect(submitted, ['2 Tom'], reason: 'the typed chip is like Return');
      expect(items, hasLength(1));
    });

    testWidgets('long press on a start chip: "Don’t suggest again" hides it', (
      tester,
    ) async {
      final hidden = <String>[];
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await _pump(
        tester,
        layout: layout,
        focus: focus,
        chips: _chipOverrides(hiddenLog: hidden),
      );
      focus.requestFocus();
      await tester.pumpAndSettle();
      expect(_labels(tester), contains('Milk'));

      await tester.longPress(_chip('Milk'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Don’t suggest again'));
      await tester.pumpAndSettle();

      expect(hidden, ['Milk']);
      expect(focus.hasFocus, isTrue, reason: 'the keyboard comes back');
      expect(_labels(tester), isNot(contains('Milk')));
      expect(_labels(tester), contains('Bread'));
    });

    testWidgets('focus comes back after a route opened from the add field', (
      tester,
    ) async {
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await _pump(
        tester,
        layout: layout,
        focus: focus,
        chips: _chipOverrides(),
      );
      focus.requestFocus();
      await tester.pump();
      final context = tester.element(find.byType(ListDetailComposer));
      // Like the postcode chip: keyboard down, then the route.
      focus.unfocus();
      Navigator.of(
        context,
      ).push(CupertinoPageRoute<void>(builder: (_) => const Text('Region')));
      await tester.pumpAndSettle();
      expect(focus.hasFocus, isFalse);
      Navigator.of(context).pop();
      await tester.pumpAndSettle();
      expect(focus.hasFocus, isTrue);
    });

    testWidgets(
      'no focus after a route when the keyboard was closed on purpose',
      (tester) async {
        final focus = FocusNode();
        addTearDown(focus.dispose);
        await _pump(
          tester,
          layout: layout,
          focus: focus,
          chips: _chipOverrides(),
          refocusAllowed: () => false,
        );
        focus.requestFocus();
        await tester.pump();
        final context = tester.element(find.byType(ListDetailComposer));
        focus.unfocus();
        Navigator.of(
          context,
        ).push(CupertinoPageRoute<void>(builder: (_) => const Text('Item')));
        await tester.pumpAndSettle();
        Navigator.of(context).pop();
        await tester.pumpAndSettle();
        expect(focus.hasFocus, isFalse);
      },
    );

    testWidgets('a route opened long after the keyboard closed: no focus', (
      tester,
    ) async {
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await _pump(
        tester,
        layout: layout,
        focus: focus,
        chips: _chipOverrides(),
      );
      final context = tester.element(find.byType(ListDetailComposer));
      Navigator.of(
        context,
      ).push(CupertinoPageRoute<void>(builder: (_) => const Text('Item')));
      await tester.pumpAndSettle();
      Navigator.of(context).pop();
      await tester.pumpAndSettle();
      expect(focus.hasFocus, isFalse);
    });
  });

  group('G4 offers on the typed chip', () {
    final offer = testOffer();

    testWidgets('the badge follows the typed text; a tap adds the item with '
        'the offer and empties the field', (tester) async {
      final notifier = RecordingItemsNotifier(const []);
      final field = await _pumpWithOffers(
        tester,
        offersOn(notifier: notifier, suggestions: [offer]),
      );
      final input = find.byType(CupertinoTextField);

      await tester.enterText(input, 'Milch');
      await tester.pumpAndSettle();
      expect(_chips(tester).first.badge, '0,99 €');
      expect(_chips(tester).first.onLongPress, isNotNull);
      expect(_chips(tester).first.longPressLabel, 'Angebot ansehen');

      // Only for an offer of this text.
      await tester.enterText(input, 'Brot');
      await tester.pumpAndSettle();
      expect(_chips(tester).first.label, 'Brot');
      expect(_chips(tester).first.badge, isNull);
      expect(_chips(tester).first.longPressLabel, isNull);

      await tester.enterText(input, '2 Milch');
      await tester.pumpAndSettle();
      expect(_chips(tester).first.label, '2 Milch');
      expect(_chips(tester).first.badge, '0,99 €');

      await tester.tap(_chip('2 Milch'));
      await tester.pumpAndSettle();
      final added = notifier.added.single;
      expect(added.name, 'Milch');
      expect(added.quantity, 2);
      expect(added.price, 0.99);
      expect(field.submitted, isEmpty, reason: 'added by Teil B, not Return');
      expect(field.controller.text, isEmpty);
    });

    for (final fail in [false, true]) {
      testWidgets(
        'the typed chip with an offer empties the field at once; '
        '${fail ? 'nothing added: the text comes back' : 'added: it stays empty'}',
        (tester) async {
          final notifier = _HeldItems(fail: fail);
          final field = await _pumpWithOffers(
            tester,
            offersOn(notifier: notifier, suggestions: [offer]),
          );
          await tester.enterText(find.byType(CupertinoTextField), '2 Milch');
          await tester.pumpAndSettle();
          expect(_chips(tester).first.badge, '0,99 €');

          await tester.tap(_chip('2 Milch'));
          await tester.pump();
          expect(field.controller.text, isEmpty, reason: 'before the save');
          expect(field.focus.hasFocus, isTrue, reason: 'the keyboard stays');

          notifier.release();
          await tester.pumpAndSettle();
          expect(notifier.added.single.name, 'Milch');
          expect(
            field.controller.text,
            fail ? '2 Milch' : isEmpty,
            reason: 'nothing typed is lost',
          );
          expect(field.focus.hasFocus, isTrue);
          // The toast runs out.
          await tester.pump(const Duration(seconds: 11));
          await tester.pumpAndSettle();
        },
      );
    }

    testWidgets('typed on while the offer saves: a failure keeps the new '
        'text', (tester) async {
      final notifier = _HeldItems(fail: true);
      final field = await _pumpWithOffers(
        tester,
        offersOn(notifier: notifier, suggestions: [offer]),
      );
      final input = find.byType(CupertinoTextField);
      await tester.enterText(input, 'Milch');
      await tester.pumpAndSettle();
      await tester.tap(_chip('Milch'));
      await tester.pump();
      await tester.enterText(input, 'Brot');
      await tester.pump();
      notifier.release();
      await tester.pumpAndSettle();
      expect(field.controller.text, 'Brot');
      await tester.pump(const Duration(seconds: 11));
      await tester.pumpAndSettle();
    });

    testWidgets('a long press on the typed chip opens the offer', (
      tester,
    ) async {
      await _pumpWithOffers(tester, offersOn(suggestions: [offer]));
      await tester.enterText(find.byType(CupertinoTextField), 'Milch');
      await tester.pumpAndSettle();
      await tester.longPress(_chip('Milch'));
      await tester.pumpAndSettle();
      expect(find.byType(OfferDetailScreen), findsOneWidget);
    });

    testWidgets('without a postcode: the postcode chip once, after the '
        'typed text', (tester) async {
      await _pumpWithOffers(tester, offersOn(region: null));
      final input = find.byType(CupertinoTextField);

      await tester.enterText(input, 'Mi');
      await tester.pumpAndSettle();
      final chips = _chips(tester);
      expect(chips.first.label, 'Mi');
      expect(chips.first.badge, isNull);
      expect(chips.where((c) => c.label == 'PLZ für Angebote'), hasLength(1));
      expect(chips[1].label, 'PLZ für Angebote');
      expect(chips[1].icon, AvoIcons.location);
      expect(chips[1].primary, isFalse);

      await tester.enterText(input, 'Milch');
      await tester.pumpAndSettle();
      expect(_labels(tester), contains('PLZ für Angebote'));

      // The field empties (the item was added): the chip is done.
      await tester.enterText(input, '');
      await tester.pumpAndSettle();
      expect(_labels(tester), isNot(contains('PLZ für Angebote')));
      await tester.enterText(input, 'Brot');
      await tester.pumpAndSettle();
      expect(_labels(tester), isNot(contains('PLZ für Angebote')));
    });

    testWidgets('the postcode chip opens the region setting', (tester) async {
      await _pumpWithOffers(tester, offersOn(region: null));
      await tester.enterText(find.byType(CupertinoTextField), 'Mi');
      await tester.pumpAndSettle();
      await tester.tap(_chip('PLZ für Angebote'));
      await tester.pumpAndSettle();
      expect(find.byType(RegionScreen), findsOneWidget);
    });
  });

  layoutMatrix(
    'ListDetailComposer with sum',
    (context) => ProviderScope(
      overrides: [
        offersAvailableProvider.overrideWithValue(false),
        offersRemoteEnabledProvider.overrideWithValue(false),
        authUserIdProvider.overrideWithValue(null),
      ],
      child: SizedBox(
        height: kLayoutHeight,
        child: Stack(
          children: [
            AccessoryDock(
              child: ListDetailComposer(
                listId: 'l1',
                controller: TextEditingController(text: _long),
                focusNode: FocusNode(),
                onSubmitted: (_) {},
                totalText: _sum,
              ),
            ),
          ],
        ),
      ),
    ),
    checkTapTargets: true,
  );
}
