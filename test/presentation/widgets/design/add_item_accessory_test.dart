import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/presentation/widgets/common/liquid_glass_container.dart';
import 'package:shoply/presentation/widgets/design/add_item_accessory.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/avo_menu.dart';
import 'package:shoply/presentation/widgets/design/glass_surface.dart';

import '../../../layout/layout_matrix.dart';

const _placeholder = 'Artikel hinzufügen';
const _price = '≈ 23,80 €';
const _long =
    'Bio-Vollmilch 3,8 % Fett aus der Region, laktosefrei, dazu '
    'Haferflocken, Bananen, Vollkornbrot und Olivenöl für die ganze Woche';

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  LayoutCase layout = const LayoutCase(width: 390, scale: 1),
}) async {
  await loadLayoutFonts();
  tester.view.physicalSize = Size(layout.width * 3, kLayoutHeight * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    layoutHarness(
      layout,
      Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: const EdgeInsets.all(AvoSpacing.screen),
          child: child,
        ),
      ),
    ),
  );
}

/// The glass behind the capsule (sized like the capsule).
Finder _glass([Type of = AddItemAccessory]) => find
    .descendant(of: find.byType(of), matching: find.byType(GlassSurface))
    .first;

ShapeDecoration _glassDecoration(
  WidgetTester tester, [
  Type of = AddItemAccessory,
]) =>
    tester
            .widget<DecoratedBox>(
              find
                  .descendant(
                    of: _glass(of),
                    matching: find.byType(DecoratedBox),
                  )
                  .first,
            )
            .decoration
        as ShapeDecoration;

Finder get _tintCircles => find.byWidgetPredicate(
  (w) =>
      w is DecoratedBox &&
      w.decoration is ShapeDecoration &&
      (w.decoration as ShapeDecoration).shape is CircleBorder,
);

Finder get _field => find.byType(CupertinoTextField);

Finder get _plus => find.byKey(AddItemAccessory.plusKey);

/// The plus circle's opacity right now (it animates between states).
double _plusOpacity(WidgetTester tester) => tester
    .widget<Opacity>(
      find.descendant(of: _plus, matching: find.byType(Opacity)).first,
    )
    .opacity;

/// Records platform channel calls (haptics) for this test.
List<MethodCall> _recordPlatformCalls(WidgetTester tester) {
  final calls = <MethodCall>[];
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    calls.add(call);
    return null;
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
  return calls;
}

/// Focuses the field and lets the plus settle in its new state.
Future<void> _focusField(WidgetTester tester) async {
  await tester.showKeyboard(_field);
  await tester.pump(); // the frame that starts the change
  await tester.pump(const Duration(seconds: 1));
}

List<Object?> _haptics(List<MethodCall> calls) => [
  for (final c in calls)
    if (c.method == 'HapticFeedback.vibrate') c.arguments,
];

/// Text arriving from the keyboard connection, cursor at the end.
void _fromPlatform(WidgetTester tester, String text) =>
    tester.testTextInput.updateEditingValue(
      TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      ),
    );

/// The accessory as the list uses it: Return hands the text over and the
/// caller clears the field in the same call (unless [clear] is false).
/// Focused, with the keyboard connected.
Future<(TextEditingController, List<String>)> _pumpSubmitting(
  WidgetTester tester, {
  bool clear = true,
}) async {
  final controller = TextEditingController();
  addTearDown(controller.dispose);
  final submitted = <String>[];
  await _pump(
    tester,
    AddItemAccessory(
      placeholder: _placeholder,
      controller: controller,
      onSubmitted: (text) {
        submitted.add(text);
        if (clear) controller.clear();
      },
    ),
  );
  await tester.showKeyboard(_field);
  return (controller, submitted);
}

void _expectFieldNotClipped(WidgetTester tester, String label) {
  final box = tester.renderObject<RenderBox>(_field);
  final needed = box.getMinIntrinsicHeight(box.size.width);
  expect(
    box.size.height,
    greaterThanOrEqualTo(needed - 0.5),
    reason:
        '$label: field is ${box.size.height.toStringAsFixed(1)} pt tall '
        'but its text needs ${needed.toStringAsFixed(1)} pt',
  );
  final glass = tester.getSize(_glass(AddItemAccessory));
  expect(glass.height, greaterThanOrEqualTo(box.size.height - 0.5));
}

void main() {
  group('AddItemAccessory D2', () {
    testWidgets('glass capsule 52 high, radius 26, translucent glass', (
      tester,
    ) async {
      await _pump(tester, const AddItemAccessory(placeholder: _placeholder));
      expect(tester.getSize(_glass()).height, AvoSizes.accessoryHeight);
      final decoration = _glassDecoration(tester);
      expect(decoration.shape, isA<StadiumBorder>());
      expect(decoration.color, AvoColors.light.glassFill);
    });

    testWidgets('tinted 32 pt plus circle, 10 pt from the leading edge', (
      tester,
    ) async {
      await _pump(tester, const AddItemAccessory(placeholder: _placeholder));
      final circle = tester.getRect(_tintCircles.first);
      final glass = tester.getRect(_glass());
      expect(circle.size, const Size(32, 32));
      expect(circle.left - glass.left, closeTo(10, 0.01));
      expect(circle.center.dy, closeTo(glass.center.dy, 0.01));
      final decoration =
          tester.widget<DecoratedBox>(_tintCircles.first).decoration
              as ShapeDecoration;
      expect(decoration.color, AvoColors.light.glassTintFill);
    });

    testWidgets('field 17/22, placeholder in the placeholder colour', (
      tester,
    ) async {
      await _pump(tester, const AddItemAccessory(placeholder: _placeholder));
      final style = tester.widget<CupertinoTextField>(_field).style!;
      expect(style.fontSize, 17);
      expect(style.fontSize! * style.height!, closeTo(22, 0.01));
      final hint = tester.widget<Text>(find.text(_placeholder)).style!;
      expect(hint.fontSize, 17);
      expect(hint.color, AvoColors.light.placeholder);
    });

    testWidgets('mic: 44 pt, labelled, runs onDictate; price 13/18 semibold', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      var dictated = 0;
      await _pump(
        tester,
        AddItemAccessory(
          placeholder: _placeholder,
          onDictate: () => dictated++,
          trailingText: _price,
        ),
      );
      final mic = find.bySemanticsLabel('Add by voice');
      expect(mic, findsOneWidget);
      expect(tester.getSize(mic), const Size(44, 44));
      await tester.tap(mic);
      expect(dictated, 1);

      final price = tester.widget<Text>(find.text(_price)).style!;
      expect(price.fontSize, 13);
      expect(price.fontWeight, FontWeight.w600);
      expect(price.fontFeatures, contains(const FontFeature.tabularFigures()));
      final priceRect = tester.getRect(find.text(_price));
      final glass = tester.getRect(_glass());
      expect(priceRect.right, closeTo(glass.right - 14, 0.5));
      expect(tester.getRect(mic).right, lessThan(priceRect.left));
      handle.dispose();
    });

    testWidgets('no mic without onDictate', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, const AddItemAccessory(placeholder: _placeholder));
      expect(find.bySemanticsLabel('Add by voice'), findsNothing);
      handle.dispose();
    });

    testWidgets('price moves under the field when the field would be narrow', (
      tester,
    ) async {
      await _pump(
        tester,
        AddItemAccessory(
          placeholder: _placeholder,
          onDictate: () {},
          trailingText: _price,
        ),
        layout: const LayoutCase(width: 320, scale: 1),
      );
      final field = tester.getRect(_field);
      final price = tester.getRect(find.text(_price));
      expect(price.top, greaterThanOrEqualTo(field.bottom - 0.5));
      // Two rows: the glass becomes a rounded rectangle.
      final shape = _glassDecoration(tester).shape as RoundedRectangleBorder;
      expect(shape.borderRadius, BorderRadius.circular(26));
    });
  });

  group('AddItemAccessory behaviour', () {
    testWidgets('Return submits the trimmed text, keeps text and focus', (
      tester,
    ) async {
      final submitted = <String>[];
      final controller = TextEditingController();
      final focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      await _pump(
        tester,
        AddItemAccessory(
          placeholder: _placeholder,
          controller: controller,
          focusNode: focus,
          onSubmitted: submitted.add,
        ),
      );
      await tester.showKeyboard(_field);
      await tester.enterText(_field, '  2 Milch ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(submitted, ['2 Milch']);
      expect(controller.text, '  2 Milch ', reason: 'the caller clears');
      expect(focus.hasFocus, isTrue, reason: 'keeps the keyboard up');
    });

    testWidgets('Return with only spaces does not submit', (tester) async {
      final submitted = <String>[];
      await _pump(
        tester,
        AddItemAccessory(placeholder: _placeholder, onSubmitted: submitted.add),
      );
      await tester.showKeyboard(_field);
      await tester.enterText(_field, '   ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(submitted, isEmpty);
    });

    group('hardware Return', () {
      testWidgets(
        'the key is left to the platform; its "done" action submits',
        (tester) async {
          final (_, submitted) = await _pumpSubmitting(tester);
          // Multi-line (up to three lines), yet Return is "done": UIKit turns
          // it into the action instead of a line break.
          final config = tester.testTextInput.setClientArgs!;
          expect(config['inputAction'], 'TextInputAction.done');
          expect(
            (config['inputType'] as Map<String, dynamic>)['name'],
            'TextInputType.multiline',
          );

          _fromPlatform(tester, 'Apfe');
          await tester.pump();
          // Return pressed before UIKit delivered the "l": read here, the key
          // would add "Apfe".
          expect(
            await tester.sendKeyEvent(LogicalKeyboardKey.enter),
            isFalse,
            reason: 'not consumed in the framework',
          );
          expect(submitted, isEmpty);
          // UIKit: the last letter, then Return as the field's action.
          _fromPlatform(tester, 'Apfel');
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pump();
          expect(submitted, ['Apfel']);
        },
        variant: TargetPlatformVariant.only(TargetPlatform.iOS),
      );

      testWidgets('a late update with the sent text and the next letter keeps '
          'only the next letter', (tester) async {
        final (controller, submitted) = await _pumpSubmitting(tester);
        _fromPlatform(tester, 'Apfel');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        expect(submitted, ['Apfel']);
        expect(controller.text, isEmpty, reason: 'the caller cleared');

        // UIKit had not seen the clear yet and went on from "Apfel".
        _fromPlatform(tester, 'ApfelB');
        await tester.pump();
        expect(
          controller.value,
          const TextEditingValue(
            text: 'B',
            selection: TextSelection.collapsed(offset: 1),
          ),
        );
        expect(tester.testTextInput.editingState!['text'], 'B');
        expect(submitted, ['Apfel']);

        // Typing on is taken as it comes.
        _fromPlatform(tester, 'Birne');
        await tester.pump();
        expect(controller.text, 'Birne');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        expect(submitted, ['Apfel', 'Birne']);
      });

      testWidgets('the same text put back after a failed add stays', (
        tester,
      ) async {
        final (controller, submitted) = await _pumpSubmitting(tester);
        _fromPlatform(tester, 'Apfel');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        expect(submitted, ['Apfel']);
        // Like the list's `_addFailed`: the typed text comes back.
        controller.value = const TextEditingValue(
          text: 'Apfel',
          selection: TextSelection.collapsed(offset: 5),
        );
        await tester.pump();
        expect(controller.text, 'Apfel');
        // The watch ended with that: a letter typed on stays with it.
        _fromPlatform(tester, 'Apfels');
        await tester.pump();
        expect(controller.text, 'Apfels');
      });

      testWidgets('a caller that keeps the text gets every update', (
        tester,
      ) async {
        final (controller, submitted) = await _pumpSubmitting(
          tester,
          clear: false,
        );
        _fromPlatform(tester, 'Apfel');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        expect(submitted, ['Apfel']);
        _fromPlatform(tester, 'ApfelB');
        await tester.pump();
        expect(controller.text, 'ApfelB');
      });

      testWidgets('selection and composing move with the cut', (tester) async {
        final (controller, _) = await _pumpSubmitting(tester);
        _fromPlatform(tester, 'Apfel');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        tester.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: 'ApfelBe',
            selection: TextSelection.collapsed(offset: 7),
            composing: TextRange(start: 5, end: 7),
          ),
        );
        await tester.pump();
        expect(
          controller.value,
          const TextEditingValue(
            text: 'Be',
            selection: TextSelection.collapsed(offset: 2),
            composing: TextRange(start: 0, end: 2),
          ),
        );
      });

      testWidgets('a longer edit that starts with the sent text stays '
          '("Milchreis" pasted or dictated after "Milch")', (tester) async {
        final (controller, submitted) = await _pumpSubmitting(tester);
        _fromPlatform(tester, 'Milch');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        expect(submitted, ['Milch']);
        _fromPlatform(tester, 'Milchreis');
        await tester.pump();
        expect(controller.text, 'Milchreis');
      });

      testWidgets('after the short window the field takes the update as it '
          'is', (tester) async {
        final (controller, _) = await _pumpSubmitting(tester);
        _fromPlatform(tester, 'Apfel');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump(const Duration(milliseconds: 1100));
        _fromPlatform(tester, 'ApfelB');
        await tester.pump();
        expect(controller.text, 'ApfelB');
      });

      /// Feeds [updates] from the keyboard, then its Return.
      Future<void> burst(WidgetTester tester, List<String> updates) async {
        for (final u in updates) {
          _fromPlatform(tester, u);
        }
        await tester.testTextInput.receiveAction(TextInputAction.done);
      }

      testWidgets('a keyboard several letters behind: every update with the '
          'old text is cut until it catches up', (tester) async {
        // As logged in the simulator: UIKit applies the clear only after the
        // keys it already had, so it goes on from "Kiwi", then "KiwiPlum".
        final (controller, submitted) = await _pumpSubmitting(tester);
        await burst(tester, ['Kiwi']);
        _fromPlatform(tester, 'KiwiP');
        expect(controller.text, 'P');
        await burst(tester, ['KiwiPl', 'KiwiPlu', 'KiwiPlum']);
        await burst(tester, ['KiwiPlumF', 'KiwiPlumFi', 'KiwiPlumFig']);
        await tester.pump();
        expect(submitted, ['Kiwi', 'Plum', 'Fig']);
        expect(controller.text, isEmpty);
      });

      testWidgets('once the keyboard caught up, typing passes untouched', (
        tester,
      ) async {
        final (controller, _) = await _pumpSubmitting(tester);
        await burst(tester, ['Kiwi']);
        _fromPlatform(tester, 'KiwiP');
        expect(controller.text, 'P');
        // UIKit took the "P": it goes on from there.
        _fromPlatform(tester, 'Pl');
        expect(controller.text, 'Pl');
        // The watch is over: even the old text is taken now (a paste).
        _fromPlatform(tester, 'KiwiPl');
        await tester.pump();
        expect(controller.text, 'KiwiPl');
      });

      testWidgets('the next item may start like the last one ("Ei", then '
          '"Eier")', (tester) async {
        final (controller, submitted) = await _pumpSubmitting(tester);
        await burst(tester, ['Ei']);
        _fromPlatform(tester, 'EiE');
        _fromPlatform(tester, 'EiEi');
        expect(controller.text, 'Ei');
        // Caught up: UIKit goes on from "Ei", not from "EiEi".
        await burst(tester, ['Eie', 'Eier']);
        expect(submitted, ['Ei', 'Eier']);
      });

      testWidgets('autocorrect on the old text ("LimePear" → "Lime pear") '
          'still leaves only the new word', (tester) async {
        final (controller, submitted) = await _pumpSubmitting(tester);
        await burst(tester, ['Lime']);
        _fromPlatform(tester, 'LimeP');
        _fromPlatform(tester, 'LimePe');
        expect(controller.text, 'Pe');
        await burst(tester, ['Lime pear']);
        expect(submitted, ['Lime', 'pear']);
      });

      testWidgets('text set in code during the watch ends it', (tester) async {
        final (controller, _) = await _pumpSubmitting(tester);
        await burst(tester, ['Kiwi']);
        _fromPlatform(tester, 'KiwiP');
        expect(controller.text, 'P');
        // A chip or the screen puts its own text in.
        controller.value = const TextEditingValue(
          text: 'Pfirsich',
          selection: TextSelection.collapsed(offset: 8),
        );
        await tester.pump();
        _fromPlatform(tester, 'KiwiPl');
        await tester.pump();
        expect(controller.text, 'KiwiPl');
      });

      testWidgets('losing the focus ends the watch', (tester) async {
        final (controller, _) = await _pumpSubmitting(tester);
        _fromPlatform(tester, 'Apfel');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        FocusManager.instance.primaryFocus!.unfocus();
        await tester.pump();
        await tester.showKeyboard(_field);
        _fromPlatform(tester, 'ApfelB');
        await tester.pump();
        expect(controller.text, 'ApfelB');
      });

      testWidgets(
        'outside iOS the key submits here (Android would put a line break '
        'into the multi-line field)',
        (tester) async {
          final (controller, submitted) = await _pumpSubmitting(tester);
          _fromPlatform(tester, 'Apfel');
          await tester.pump();
          expect(await tester.sendKeyEvent(LogicalKeyboardKey.enter), isTrue);
          expect(submitted, ['Apfel']);
          expect(controller.text, isEmpty);
          _fromPlatform(tester, 'Birne');
          await tester.pump();
          expect(
            await tester.sendKeyEvent(LogicalKeyboardKey.numpadEnter),
            isTrue,
          );
          expect(submitted, ['Apfel', 'Birne']);
        },
        variant: TargetPlatformVariant.only(TargetPlatform.android),
      );
    });

    // G11: the list's field had no limit (the Avo composer has one).
    group('200 characters by default', () {
      testWidgets('typing stops at 200; the counter shows near the limit', (
        tester,
      ) async {
        final controller = TextEditingController();
        addTearDown(controller.dispose);
        await _pump(
          tester,
          AddItemAccessory(placeholder: _placeholder, controller: controller),
        );
        await tester.enterText(_field, 'a' * 185);
        await tester.pump();
        expect(find.textContaining('characters left'), findsNothing);
        await tester.enterText(_field, 'a' * 195);
        await tester.pump();
        expect(find.text('5 characters left'), findsOneWidget);
        await tester.enterText(_field, 'a' * 199);
        await tester.pump();
        expect(find.text('1 character left'), findsOneWidget);
        await tester.enterText(_field, 'a' * 200);
        await tester.pump();
        // One more letter at the limit is refused.
        _fromPlatform(tester, '${'a' * 200}b');
        await tester.pump();
        expect(controller.text, 'a' * 200);
        expect(tester.testTextInput.editingState!['text'], 'a' * 200);
        expect(find.text('0 characters left'), findsOneWidget);
        await tester.enterText(_field, 'a' * 20);
        await tester.pump();
        expect(find.textContaining('characters left'), findsNothing);
      });

      testWidgets('a 200-character paste is kept, 201 are cut to 200', (
        tester,
      ) async {
        final controller = TextEditingController();
        addTearDown(controller.dispose);
        await _pump(
          tester,
          AddItemAccessory(placeholder: _placeholder, controller: controller),
        );
        final paste = List.generate(200, (i) => 'abcdefghij'[i % 10]).join();
        await tester.enterText(_field, paste);
        await tester.pump();
        expect(controller.text, paste);
        controller.clear();
        await tester.pump();
        await tester.enterText(_field, '${paste}Z');
        await tester.pump();
        expect(controller.text, paste);
        expect(tester.testTextInput.editingState!['text'], paste);
      });

      testWidgets('an own maxLength replaces the default', (tester) async {
        final controller = TextEditingController();
        addTearDown(controller.dispose);
        await _pump(
          tester,
          AddItemAccessory(
            placeholder: _placeholder,
            controller: controller,
            maxLength: 20,
          ),
        );
        await tester.enterText(_field, 'a' * 30);
        await tester.pump();
        expect(controller.text, 'a' * 20);
      });

      testWidgets('a late update with 200 sent characters and the next letter '
          'keeps only the letter', (tester) async {
        // The limit must not cut the 201 characters to the old 200 before
        // the late-update watch sees them.
        final (controller, submitted) = await _pumpSubmitting(tester);
        final long = 'x' * 200;
        _fromPlatform(tester, long);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        expect(submitted, [long]);
        expect(controller.text, isEmpty);
        _fromPlatform(tester, '${long}B');
        await tester.pump();
        expect(controller.text, 'B');
        expect(tester.testTextInput.editingState!['text'], 'B');
        _fromPlatform(tester, 'Bi');
        await tester.pump();
        expect(controller.text, 'Bi');
        expect(submitted, [long]);
      });

      testWidgets('a letter refused at the limit does not count as the '
          "keyboard's text at Return", (tester) async {
        final (controller, submitted) = await _pumpSubmitting(tester);
        final long = List.generate(200, (i) => 'abcdefghij'[i % 10]).join();
        _fromPlatform(tester, long);
        await tester.pump();
        // Cursor at the start, one more letter: refused, and the field sends
        // its 200 characters back to the keyboard.
        tester.testTextInput.updateEditingValue(
          TextEditingValue(
            text: 'Q$long',
            selection: const TextSelection.collapsed(offset: 1),
          ),
        );
        await tester.pump();
        expect(controller.text, long);
        expect(tester.testTextInput.editingState!['text'], long);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        expect(submitted, [long]);
        _fromPlatform(tester, '${long}B');
        await tester.pump();
        expect(
          controller.text,
          'B',
          reason: 'the sent text does not come back',
        );
      });
    });

    testWidgets('plus is decorative when empty, "Add" button with text', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final submitted = <String>[];
      await _pump(
        tester,
        AddItemAccessory(placeholder: _placeholder, onSubmitted: submitted.add),
      );
      expect(find.bySemanticsLabel('Add'), findsNothing);
      await tester.enterText(_field, 'Hafermilch');
      await tester.pump();
      final add = find.bySemanticsLabel('Add');
      expect(add, findsOneWidget);
      expect(tester.getSize(add), const Size(44, 44));
      await tester.tap(add);
      await tester.pump();
      expect(submitted, ['Hafermilch']);
      expect(find.text('Hafermilch'), findsOneWidget);
      handle.dispose();
    });

    // G4 C2 ("das Plus geht nicht"): the plus shows what a tap does. Empty
    // and focused it is dimmed; a tap there only ticks.
    group('plus states', () {
      testWidgets('empty, not focused: a tap on the plus focuses the field', (
        tester,
      ) async {
        final calls = _recordPlatformCalls(tester);
        final focus = FocusNode();
        addTearDown(focus.dispose);
        final submitted = <String>[];
        await _pump(
          tester,
          AddItemAccessory(
            placeholder: _placeholder,
            focusNode: focus,
            onSubmitted: submitted.add,
          ),
        );
        expect(_plusOpacity(tester), 1, reason: 'full plus');
        await tester.tap(_plus);
        await tester.pump();
        expect(focus.hasFocus, isTrue, reason: 'keyboard comes up');
        expect(submitted, isEmpty);
        expect(_haptics(calls), isEmpty, reason: 'focusing does not tick');
      });

      testWidgets('empty, focused: dimmed; a tap ticks and keeps focus', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        final calls = _recordPlatformCalls(tester);
        final focus = FocusNode();
        addTearDown(focus.dispose);
        final submitted = <String>[];
        await _pump(
          tester,
          AddItemAccessory(
            placeholder: _placeholder,
            focusNode: focus,
            onSubmitted: submitted.add,
          ),
        );
        await _focusField(tester);
        expect(focus.hasFocus, isTrue);
        expect(_plusOpacity(tester), closeTo(0.4, 0.001), reason: 'dimmed');
        expect(
          find.bySemanticsLabel('Add'),
          findsNothing,
          reason: 'decorative for VoiceOver, the field is the target',
        );

        await tester.tap(_plus);
        await tester.pump();
        expect(submitted, isEmpty, reason: 'nothing to add');
        expect(focus.hasFocus, isTrue, reason: 'keeps the keyboard up');
        expect(_haptics(calls), ['HapticFeedbackType.selectionClick']);
        handle.dispose();
      });

      testWidgets('with text: full plus, a tap adds the trimmed text', (
        tester,
      ) async {
        final focus = FocusNode();
        addTearDown(focus.dispose);
        final submitted = <String>[];
        await _pump(
          tester,
          AddItemAccessory(
            placeholder: _placeholder,
            focusNode: focus,
            onSubmitted: submitted.add,
          ),
        );
        await _focusField(tester);
        await tester.enterText(_field, '  Hafermilch ');
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(_plusOpacity(tester), 1, reason: 'full again');

        await tester.tap(_plus);
        await tester.pump();
        expect(submitted, ['Hafermilch']);
        expect(focus.hasFocus, isTrue, reason: 'ready for the next one');
      });

      testWidgets('the dimming is a spring, not a jump', (tester) async {
        await _pump(tester, const AddItemAccessory(placeholder: _placeholder));
        await tester.showKeyboard(_field);
        await tester.pump(); // the frame that starts it
        await tester.pump(const Duration(milliseconds: 60));
        expect(_plusOpacity(tester), inExclusiveRange(0.4, 1));
        await tester.pump(const Duration(seconds: 1));
        expect(_plusOpacity(tester), closeTo(0.4, 0.001));
      });

      testWidgets('Reduce Motion: a short fade', (tester) async {
        await _pump(
          tester,
          const AddItemAccessory(placeholder: _placeholder),
          layout: const LayoutCase(width: 390, scale: 1, reduceMotion: true),
        );
        await tester.showKeyboard(_field);
        await tester.pump(); // the frame that starts it
        await tester.pump(AvoMotion.fadeReduced);
        expect(_plusOpacity(tester), closeTo(0.4, 0.001));
      });
    });

    testWidgets('custom submit label', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(
        tester,
        AddItemAccessory(
          placeholder: _placeholder,
          submitLabel: 'Auf die Liste',
          controller: TextEditingController(text: 'Eier'),
        ),
      );
      expect(find.bySemanticsLabel('Auf die Liste'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('placeholder hides with text, returns when cleared', (
      tester,
    ) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await _pump(
        tester,
        AddItemAccessory(placeholder: _placeholder, controller: controller),
      );
      expect(find.text(_placeholder), findsOneWidget);
      controller.text = 'Eier';
      await tester.pump();
      expect(find.text(_placeholder), findsNothing);
      controller.clear();
      await tester.pump();
      expect(find.text(_placeholder), findsOneWidget);
    });

    testWidgets('tapping the capsule beside the text focuses the field', (
      tester,
    ) async {
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await _pump(
        tester,
        AddItemAccessory(
          placeholder: _placeholder,
          focusNode: focus,
          trailingText: _price,
        ),
      );
      final glass = tester.getRect(_glass());
      // On the price, which is not part of the field.
      await tester.tap(find.text(_price));
      await tester.pump();
      expect(focus.hasFocus, isTrue);
      expect(glass.height, AvoSizes.accessoryHeight);
    });

    testWidgets('onChanged reports every edit', (tester) async {
      final changes = <String>[];
      await _pump(
        tester,
        AddItemAccessory(placeholder: _placeholder, onChanged: changes.add),
      );
      await tester.enterText(_field, 'Mi');
      expect(changes.last, 'Mi');
    });

    testWidgets('grows to three lines, then scrolls; then a 26 pt rectangle', (
      tester,
    ) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await _pump(
        tester,
        AddItemAccessory(placeholder: _placeholder, controller: controller),
      );
      controller.text = 'Milch';
      await tester.pump();
      expect(tester.getSize(_field).height, 52);
      expect(_glassDecoration(tester).shape, isA<StadiumBorder>());

      controller.text = '$_long $_long';
      await tester.pump();
      expect(tester.getSize(_field).height, closeTo(3 * 22 + 30, 0.5));
      final shape = _glassDecoration(tester).shape as RoundedRectangleBorder;
      expect(shape.borderRadius, BorderRadius.circular(26));
      expect(tester.getSize(_glass()).height, closeTo(96, 0.5));
    });

    testWidgets('maxLines is honoured', (tester) async {
      await _pump(
        tester,
        AddItemAccessory(
          placeholder: _placeholder,
          maxLines: 1,
          controller: TextEditingController(text: _long),
        ),
      );
      expect(tester.getSize(_field).height, 52);
    });

    testWidgets('AX5: at most two lines, never shorter than its text', (
      tester,
    ) async {
      await _pump(
        tester,
        AddItemAccessory(
          placeholder: _placeholder,
          controller: TextEditingController(text: _long),
        ),
        layout: const LayoutCase(width: 390, scale: 3.1),
      );
      final line = AvoTypography.forFactor(3.1).lineHeightOf(AvoTextStyle.body);
      expect(tester.getSize(_field).height, closeTo(2 * line + 30, 0.5));
      _expectFieldNotClipped(tester, 'AX5');
    });

    testWidgets('above: the panel sits 8 pt above the capsule', (tester) async {
      await _pump(
        tester,
        const AddItemAccessory(
          placeholder: _placeholder,
          above: SizedBox(key: Key('panel'), height: 120),
        ),
      );
      final panel = tester.getRect(find.byKey(const Key('panel')));
      final glass = tester.getRect(_glass());
      expect(glass.top - panel.bottom, closeTo(8, 0.01));
      expect(panel.width, glass.width);
    });

    testWidgets('leading replaces the plus circle', (tester) async {
      await _pump(
        tester,
        const AddItemAccessory(
          placeholder: 'Zettel wird gelesen …',
          leading: CupertinoActivityIndicator(),
        ),
      );
      expect(_tintCircles, findsNothing);
      expect(find.byType(CupertinoActivityIndicator), findsOneWidget);
    });

    testWidgets('VoiceOver: field labelled with placeholder and hint', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(
        tester,
        const AddItemAccessory(
          placeholder: _placeholder,
          semanticHint: 'Zum Beispiel 2 Milch',
        ),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel(_placeholder)),
        isSemantics(
          isTextField: true,
          hint: 'Zum Beispiel 2 Milch',
          label: _placeholder,
        ),
      );
      handle.dispose();
    });

    testWidgets('dark mode uses the dark glass token', (tester) async {
      await _pump(
        tester,
        const AddItemAccessory(placeholder: _placeholder),
        layout: const LayoutCase(
          width: 390,
          scale: 1,
          brightness: Brightness.dark,
        ),
      );
      await tester.pumpAndSettle();
      expect(_glassDecoration(tester).color, AvoColors.dark.glassFill);
    });

    testWidgets('Increase Contrast: opaque glass and tint circle', (
      tester,
    ) async {
      await _pump(
        tester,
        const AddItemAccessory(placeholder: _placeholder),
        layout: const LayoutCase(width: 390, scale: 1, highContrast: true),
      );
      expect(
        _glassDecoration(tester).color,
        AvoColors.lightHighContrast.glassFallback,
      );
      final circle =
          tester.widget<DecoratedBox>(_tintCircles.first).decoration
              as ShapeDecoration;
      expect(circle.color, AvoColors.lightHighContrast.tintFill);
    });
  });

  group('AccessoryDock', () {
    /// The docked box and the width [AccessoryDock.widthOf] computes for it.
    Future<(Rect, double)> dock(
      WidgetTester tester, {
      double keyboard = 0,
      bool aboveTabBar = true,
      double? systemBarSide,
    }) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      var computed = 0.0;
      Widget stack = Stack(
        children: [
          AccessoryDock(
            aboveTabBar: aboveTabBar,
            child: Builder(
              builder: (context) {
                computed = AccessoryDock.widthOf(
                  context,
                  aboveTabBar: aboveTabBar,
                );
                return const SizedBox(key: Key('acc'), height: 52);
              },
            ),
          ),
        ],
      );
      if (systemBarSide != null) {
        // The shell with the iOS 26 system bar, as UIKit measured it.
        stack = TabBarGeometry(
          capsuleBottom: 21,
          capsuleHeight: 62,
          capsuleSide: systemBarSide,
          child: stack,
        );
      }
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(
            size: const Size(390, 844),
            padding: const EdgeInsets.only(top: 47, bottom: 34),
            viewPadding: const EdgeInsets.only(top: 47, bottom: 34),
            viewInsets: EdgeInsets.only(bottom: keyboard),
          ),
          child: Directionality(textDirection: TextDirection.ltr, child: stack),
        ),
      );
      return (tester.getRect(find.byKey(const Key('acc'))), computed);
    }

    testWidgets('above the D2 tab bar: bottom at 96 pt, flush with its '
        'capsule (12 pt sides)', (tester) async {
      final (rect, width) = await dock(tester);
      expect(844 - rect.bottom, 96);
      expect(rect.left, AvoSizes.tabBarSide);
      expect(rect.right, 390 - AvoSizes.tabBarSide);
      expect(width, rect.width);
    });

    testWidgets('above the system tab bar: flush with the measured capsule', (
      tester,
    ) async {
      final (rect, width) = await dock(tester, systemBarSide: 21);
      expect(844 - rect.bottom, 21 + 62 + AvoSizes.accessoryGap);
      expect(rect.left, 21);
      expect(rect.right, 390 - 21);
      expect(width, rect.width);
    });

    testWidgets('8 pt above the keyboard with the 16 pt screen margin', (
      tester,
    ) async {
      for (final side in [null, 21.0]) {
        final (rect, width) = await dock(
          tester,
          keyboard: 336,
          systemBarSide: side,
        );
        expect(844 - rect.bottom, 344);
        expect(rect.left, AvoSpacing.screen);
        expect(rect.right, 390 - AvoSpacing.screen);
        expect(width, rect.width);
      }
    });

    testWidgets('without tab bar: 8 pt above the home indicator, 16 pt '
        'sides', (tester) async {
      final (rect, width) = await dock(tester, aboveTabBar: false);
      expect(844 - rect.bottom, 42);
      expect(rect.left, AvoSpacing.screen);
      expect(width, rect.width);
    });
  });

  group('AvoComposerField', () {
    Widget composer({
      TextEditingController? controller,
      ValueChanged<String>? onSubmitted,
      VoidCallback? onVoice,
      VoidCallback? onCamera,
    }) => AvoComposerField(
      placeholder: 'Frag Avo oder suche',
      shortPlaceholder: 'Frag Avo',
      sendLabel: 'Senden',
      voiceLabel: 'Sprachmodus starten',
      cameraLabel: 'Foto aufnehmen',
      controller: controller,
      onSubmitted: onSubmitted,
      onVoice: onVoice,
      onCamera: onCamera ?? () {},
    );

    testWidgets(
      'D2: camera left, tinted 40 pt voice circle 6 pt from the end',
      (tester) async {
        final handle = tester.ensureSemantics();
        var photos = 0;
        await _pump(tester, composer(onCamera: () => photos++, onVoice: () {}));
        final glass = tester.getRect(_glass(AvoComposerField));
        expect(glass.height, 52);
        final camera = find.bySemanticsLabel('Foto aufnehmen');
        expect(tester.getSize(camera), const Size(44, 44));
        // D2: 32 wide button 14 from the edge; its 44 pt target overlaps by 6.
        expect(tester.getRect(camera).left - glass.left, closeTo(8, 0.01));
        await tester.tap(camera);
        expect(photos, 1);
        final circle = tester.getRect(_tintCircles.first);
        expect(circle.size, const Size(40, 40));
        expect(glass.right - circle.right, closeTo(6, 0.01));
        handle.dispose();
      },
    );

    testWidgets('voice while empty, "Senden" with text', (tester) async {
      final handle = tester.ensureSemantics();
      var voice = 0;
      final sent = <String>[];
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await _pump(
        tester,
        composer(
          controller: controller,
          onVoice: () => voice++,
          onSubmitted: sent.add,
        ),
      );
      await tester.tap(find.bySemanticsLabel('Sprachmodus starten'));
      expect(voice, 1);
      expect(find.bySemanticsLabel('Senden'), findsNothing);

      controller.text = 'Was koche ich mit Feta?';
      await tester.pumpAndSettle();
      final send = find.bySemanticsLabel('Senden');
      expect(send, findsOneWidget);
      await tester.tap(send);
      expect(sent, ['Was koche ich mit Feta?']);
      expect(voice, 1);
      expect(controller.text, 'Was koche ich mit Feta?');
      handle.dispose();
    });

    testWidgets('Return sends', (tester) async {
      final sent = <String>[];
      await _pump(tester, composer(onSubmitted: sent.add));
      await tester.showKeyboard(_field);
      await tester.enterText(_field, 'Plan für Freitag');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pump();
      expect(sent, ['Plan für Freitag']);
    });

    testWidgets(
      'hardware Return goes through the platform as "send"; a late update '
      'after sending keeps only the new letters',
      (tester) async {
        final controller = TextEditingController();
        addTearDown(controller.dispose);
        final sent = <String>[];
        await _pump(
          tester,
          composer(
            controller: controller,
            onSubmitted: (text) {
              sent.add(text);
              controller.clear();
            },
          ),
        );
        await tester.showKeyboard(_field);
        expect(
          tester.testTextInput.setClientArgs!['inputAction'],
          'TextInputAction.send',
        );
        _fromPlatform(tester, 'Was koche ich');
        await tester.pump();
        expect(await tester.sendKeyEvent(LogicalKeyboardKey.enter), isFalse);
        expect(sent, isEmpty);
        tester.testTextInput.log.clear();
        await tester.testTextInput.receiveAction(TextInputAction.send);
        await tester.pump();
        expect(sent, ['Was koche ich']);
        expect(
          tester.testTextInput.log.map((c) => c.method),
          isNot(contains('TextInput.clearClient')),
          reason: 'the keyboard stays connected, no key typed next is lost',
        );
        _fromPlatform(tester, 'Was koche ichH');
        await tester.pump();
        expect(controller.text, 'H');
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );

    testWidgets('text set in code after sending stays ("Bearbeiten" on an '
        'older question)', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      final sent = <String>[];
      await _pump(
        tester,
        composer(
          controller: controller,
          onSubmitted: (text) {
            sent.add(text);
            controller.clear();
          },
        ),
      );
      await tester.showKeyboard(_field);
      _fromPlatform(tester, 'Pasta');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      expect(sent, ['Pasta']);
      // Like the Avo tab's `_edit`: the older question goes into the field.
      controller.value = const TextEditingValue(
        text: 'Pasta mit Pesto?',
        selection: TextSelection.collapsed(offset: 16),
      );
      await tester.pump();
      expect(controller.text, 'Pasta mit Pesto?');
      _fromPlatform(tester, 'Pasta mit Pesto?!');
      await tester.pump();
      expect(controller.text, 'Pasta mit Pesto?!');
    });

    testWidgets('without onVoice the empty button is dimmed', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, composer());
      expect(
        tester.getSemantics(find.bySemanticsLabel('Sprachmodus starten')),
        isSemantics(isButton: true, isEnabled: false, hasEnabledState: true),
      );
      handle.dispose();
    });

    testWidgets('the glyph swap springs: arrow grows from 0.6', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await _pump(tester, composer(controller: controller, onVoice: () {}));
      controller.text = 'Feta';
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      final scales = tester
          .widgetList<Transform>(
            find.descendant(
              of: _tintCircles.first,
              matching: find.byType(Transform),
            ),
          )
          .map((t) => t.transform.storage[0])
          .toList();
      expect(scales.any((s) => s > 0.6 && s < 1), isTrue);
      await tester.pumpAndSettle();
    });

    testWidgets('Reduce Motion: the glyphs cross-fade without scaling', (
      tester,
    ) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await _pump(
        tester,
        composer(controller: controller, onVoice: () {}),
        layout: const LayoutCase(width: 390, scale: 1, reduceMotion: true),
      );
      controller.text = 'Feta';
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      final scales = tester
          .widgetList<Transform>(
            find.descendant(
              of: _tintCircles.first,
              matching: find.byType(Transform),
            ),
          )
          .map((t) => t.transform.storage[0]);
      expect(scales, everyElement(1.0));
      await tester.pumpAndSettle();
    });

    testWidgets('short placeholder from AX1, full label for VoiceOver', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(
        tester,
        composer(),
        layout: const LayoutCase(width: 390, scale: 2),
      );
      expect(find.text('Frag Avo'), findsOneWidget);
      expect(find.bySemanticsLabel('Frag Avo oder suche'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('no camera without onCamera', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(
        tester,
        const AvoComposerField(
          placeholder: 'Suchen',
          sendLabel: 'Senden',
          voiceLabel: 'Sprachmodus starten',
        ),
      );
      expect(find.bySemanticsLabel('Foto aufnehmen'), findsNothing);
      handle.dispose();
    });
  });

  // A3: the old composer clipped its text on iOS (320 pt display zoom and
  // larger text sizes). Same cases on the native glass path here.
  group('A3 regression on the iOS glass path', () {
    final iOS = TargetPlatformVariant.only(TargetPlatform.iOS);
    for (final width in kLayoutWidths) {
      for (final scale in kLayoutTextScales) {
        final layout = LayoutCase(width: width, scale: scale);
        testWidgets('placeholder fits at $width pt, text x$scale', (
          tester,
        ) async {
          await _pump(
            tester,
            AddItemAccessory(
              placeholder: _placeholder,
              onDictate: () {},
              trailingText: _price,
            ),
            layout: layout,
          );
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
            'text x$scale', (tester) async {
          await _pump(
            tester,
            AddItemAccessory(
              placeholder: _placeholder,
              onDictate: () {},
              trailingText: _price,
              controller: TextEditingController(
                text:
                    'Laktosefreie Bio-Vollmilch 3,8 % für den Kaffee am Morgen',
              ),
            ),
            layout: layout,
          );
          _expectFieldNotClipped(tester, 'long text');
          expectNoClippedText(tester, reason: 'long at $layout');
          expect(tester.takeException(), isNull);
        }, variant: iOS);
      }
    }
  });

  layoutMatrix(
    'AddItemAccessory empty, mic and price',
    (context) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: AvoSpacing.screen),
      child: AddItemAccessory(
        placeholder: _placeholder,
        onDictate: () {},
        trailingText: _price,
      ),
    ),
    checkTapTargets: true,
  );

  layoutMatrix(
    'AddItemAccessory long entry',
    (context) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: AvoSpacing.screen),
      child: AddItemAccessory(
        placeholder: _placeholder,
        onDictate: () {},
        trailingText: _price,
        controller: TextEditingController(text: _long),
      ),
    ),
    checkTapTargets: true,
  );

  layoutMatrix(
    'AddItemAccessory with suggestion panel above',
    (context) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: AvoSpacing.screen),
      child: AddItemAccessory(
        placeholder: _placeholder,
        controller: TextEditingController(text: '2 Paprika'),
        above: ColoredBox(
          color: context.colors.surface,
          child: Padding(
            padding: const EdgeInsets.all(AvoSpacing.l),
            child: Text(
              'Paprika · Menge 2 · Obst & Gemüse',
              style: context.text(AvoTextStyle.body),
            ),
          ),
        ),
      ),
    ),
  );

  group('AvoComposerField AB1', () {
    Widget composer({
      TextEditingController? controller,
      ValueChanged<String>? onSubmitted,
      VoidCallback? onVoice,
      VoidCallback? onStop,
      bool responding = false,
      bool enabled = true,
      int? maxLength,
      List<AvoMenuEntry>? photoMenuItems,
      VoidCallback? onCamera,
      String? semanticLabel,
    }) => AvoComposerField(
      placeholder: 'Frag Avo …',
      semanticLabel: semanticLabel,
      sendLabel: 'Senden',
      voiceLabel: 'Sprachmodus starten',
      stopLabel: 'Antwort anhalten',
      cameraLabel: 'Foto hinzufügen',
      controller: controller,
      onSubmitted: onSubmitted,
      onVoice: onVoice,
      onStop: onStop,
      responding: responding,
      enabled: enabled,
      maxLength: maxLength,
      photoMenuItems: photoMenuItems,
      onCamera: onCamera,
    );

    testWidgets('stop state replaces voice and send while responding', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      var stops = 0;
      var voice = 0;
      final controller = TextEditingController(text: 'Noch eine Frage');
      addTearDown(controller.dispose);
      await _pump(
        tester,
        composer(
          controller: controller,
          responding: true,
          onStop: () => stops++,
          onVoice: () => voice++,
          onSubmitted: (_) {},
        ),
      );
      expect(find.bySemanticsLabel('Senden'), findsNothing);
      expect(find.bySemanticsLabel('Sprachmodus starten'), findsNothing);
      await tester.tap(find.bySemanticsLabel('Antwort anhalten'));
      expect(stops, 1);
      expect(voice, 0);
      expect(tester.getSize(_tintCircles.first), const Size(40, 40));

      // Answer over: back to "Senden", then to voice when empty.
      await _pump(
        tester,
        composer(
          controller: controller,
          responding: false,
          onStop: () => stops++,
          onSubmitted: (_) {},
        ),
      );
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Senden'), findsOneWidget);
      expect(find.bySemanticsLabel('Antwort anhalten'), findsNothing);
      handle.dispose();
    });

    testWidgets('Return does not send while "Antwort anhalten" is offered', (
      tester,
    ) async {
      final sent = <String>[];
      final controller = TextEditingController(text: 'Folgefrage');
      addTearDown(controller.dispose);
      Widget build(bool responding) => composer(
        controller: controller,
        responding: responding,
        onStop: () {},
        onSubmitted: sent.add,
      );
      await _pump(tester, build(true));
      await tester.tap(_field);
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pump();
      expect(sent, isEmpty);

      await _pump(tester, build(false));
      await tester.tap(_field);
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pump();
      expect(sent, ['Folgefrage']);
    });

    testWidgets('disabled: the round button is dimmed once, not twice', (
      tester,
    ) async {
      await _pump(
        tester,
        AvoComposerField(
          placeholder: 'Frag Avo …',
          sendLabel: 'Senden',
          voiceLabel: 'Sprachmodus starten',
          enabled: false,
          onVoice: () {},
        ),
      );
      final dims = find.ancestor(
        of: _tintCircles.first,
        matching: find.byWidgetPredicate(
          (w) => w is Opacity && w.opacity == 0.4,
        ),
      );
      expect(dims, findsNWidgets(1));
    });

    testWidgets('no stop state without onStop', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, composer(responding: true, onVoice: () {}));
      expect(find.bySemanticsLabel('Antwort anhalten'), findsNothing);
      expect(find.bySemanticsLabel('Sprachmodus starten'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('disabled: no focus, no taps, dimmed', (tester) async {
      final handle = tester.ensureSemantics();
      var voice = 0;
      var photos = 0;
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await _pump(
        tester,
        AvoComposerField(
          placeholder: 'Frag Avo …',
          sendLabel: 'Senden',
          voiceLabel: 'Sprachmodus starten',
          cameraLabel: 'Foto hinzufügen',
          focusNode: focus,
          enabled: false,
          onVoice: () => voice++,
          onCamera: () => photos++,
        ),
      );
      await tester.tap(_field, warnIfMissed: false);
      await tester.pump();
      expect(focus.hasFocus, isFalse);
      await tester.tap(find.bySemanticsLabel('Sprachmodus starten'));
      await tester.tap(find.bySemanticsLabel('Foto hinzufügen'));
      expect(voice, 0);
      expect(photos, 0);
      expect(tester.widget<CupertinoTextField>(_field).enabled, isFalse);
      handle.dispose();
    });

    testWidgets('maxLength: counter shows near the limit, input stops', (
      tester,
    ) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await _pump(tester, composer(controller: controller, maxLength: 200));
      expect(find.textContaining('characters left'), findsNothing);
      await tester.enterText(_field, 'a' * 185);
      await tester.pump();
      expect(find.textContaining('characters left'), findsNothing);
      await tester.enterText(_field, 'a' * 195);
      await tester.pump();
      expect(find.text('5 characters left'), findsOneWidget);
      await tester.enterText(_field, 'a' * 199);
      await tester.pump();
      expect(find.text('1 character left'), findsOneWidget);
      await tester.enterText(_field, 'a' * 230);
      await tester.pump();
      expect(controller.text.length, 200);
      expect(find.text('0 characters left'), findsOneWidget);
      await tester.enterText(_field, 'a' * 20);
      await tester.pump();
      expect(find.textContaining('characters left'), findsNothing);
    });

    testWidgets('own semanticLabel names the field', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, composer(semanticLabel: 'Avo fragen'));
      expect(find.bySemanticsLabel('Avo fragen'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('photoMenuItems: the camera button opens a pull-down', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      var photos = 0;
      var taken = 0;
      await _pump(
        tester,
        composer(
          onCamera: () => photos++,
          photoMenuItems: [
            AvoMenuItem(
              label: 'Foto aufnehmen',
              icon: AvoIcons.camera,
              onSelected: () => taken++,
            ),
            AvoMenuItem(
              label: 'Foto auswählen',
              icon: AvoIcons.photo,
              onSelected: () {},
            ),
          ],
        ),
      );
      expect(
        tester.getSize(find.bySemanticsLabel('Foto hinzufügen')),
        const Size(44, 44),
      );
      await tester.tap(find.bySemanticsLabel('Foto hinzufügen'));
      await tester.pumpAndSettle();
      expect(photos, 0);
      expect(find.text('Foto auswählen'), findsOneWidget);
      await tester.tap(find.text('Foto aufnehmen'));
      await tester.pumpAndSettle();
      expect(taken, 1);
      handle.dispose();
    });

    testWidgets('photoMenuItems alone show the camera button', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(
        tester,
        AvoComposerField(
          placeholder: 'Frag Avo …',
          sendLabel: 'Senden',
          voiceLabel: 'Sprachmodus starten',
          photoMenuItems: [
            AvoMenuItem(label: 'Foto aufnehmen', onSelected: () {}),
          ],
        ),
      );
      expect(find.bySemanticsLabel('Add photo'), findsOneWidget);
      handle.dispose();
    });
  });

  layoutMatrix(
    'AvoComposerField empty',
    (context) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: AvoSpacing.screen),
      child: AvoComposerField(
        placeholder: 'Frag Avo oder suche',
        shortPlaceholder: 'Frag Avo',
        sendLabel: 'Senden',
        voiceLabel: 'Sprachmodus starten',
        cameraLabel: 'Foto aufnehmen',
        onCamera: () {},
        onVoice: () {},
      ),
    ),
    checkTapTargets: true,
  );

  layoutMatrix(
    'AvoComposerField long question',
    (context) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: AvoSpacing.screen),
      child: AvoComposerField(
        placeholder: 'Frag Avo oder suche',
        sendLabel: 'Senden',
        voiceLabel: 'Sprachmodus starten',
        cameraLabel: 'Foto aufnehmen',
        onCamera: () {},
        onVoice: () {},
        controller: TextEditingController(
          text:
              'Setz die Zutaten für Ofengemüse mit Feta auf die Liste, '
              'für 4 Personen, und sag mir, was bei Lidl im Angebot ist.',
        ),
      ),
    ),
    checkTapTargets: true,
  );

  layoutMatrix(
    'AvoComposerField stop, counter, menu',
    (context) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: AvoSpacing.screen),
      child: AvoComposerField(
        placeholder: 'Frag Avo oder suche',
        sendLabel: 'Senden',
        voiceLabel: 'Sprachmodus starten',
        stopLabel: 'Antwort anhalten',
        cameraLabel: 'Foto hinzufügen',
        photoMenuItems: [
          AvoMenuItem(label: 'Foto aufnehmen', onSelected: () {}),
        ],
        responding: true,
        onStop: () {},
        maxLength: 60,
        controller: TextEditingController(
          text: 'Setz die Zutaten für Ofengemüse auf die Liste, bitte',
        ),
      ),
    ),
    checkTapTargets: true,
  );
}
