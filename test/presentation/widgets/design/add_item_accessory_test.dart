import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/presentation/widgets/common/liquid_glass_container.dart';
import 'package:shoply/presentation/widgets/design/add_item_accessory.dart';
import 'package:shoply/presentation/widgets/design/glass_surface.dart';

import '../../../layout/layout_matrix.dart';

const _long = 'Laktosefreie Bio-Vollmilch 3,8 % für den Kaffee am Morgen';
const _sum = '≈ 23,80 €';

/// The D2 total next to the microphone.
class _Sum extends StatelessWidget {
  const _Sum();

  @override
  Widget build(BuildContext context) => Text(
    _sum,
    style: context.text(
      AvoTextStyle.footnote,
      weight: FontWeight.w600,
      tabular: true,
    ),
  );
}

class _Bar {
  _Bar(this.controller, this.focus);

  final TextEditingController controller;
  final FocusNode focus;
  final List<String> submitted = [];
  int addTaps = 0;
  int dictations = 0;
}

Future<_Bar> _pump(
  WidgetTester tester, {
  LayoutCase layout = const LayoutCase(width: 390, scale: 1),
  String text = '',
  bool withAddTap = false,
  bool withDictate = true,
  bool withTrailing = false,
  String? hint,
  String? addTapLabel,
  Widget? leadingOverride,
  double? width,
  TextDirection direction = TextDirection.ltr,
}) async {
  await loadLayoutFonts();
  tester.view.physicalSize = Size(layout.width * 3, kLayoutHeight * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final bar = _Bar(TextEditingController(text: text), FocusNode());
  addTearDown(bar.controller.dispose);
  addTearDown(bar.focus.dispose);

  Widget accessory = AddItemAccessory(
    controller: bar.controller,
    focusNode: bar.focus,
    onSubmit: bar.submitted.add,
    onAddTap: withAddTap ? () => bar.addTaps++ : null,
    onDictate: withDictate ? () => bar.dictations++ : null,
    trailing: withTrailing ? const _Sum() : null,
    hint: hint,
    addTapLabel: addTapLabel,
    leadingOverride: leadingOverride,
  );
  if (width != null) accessory = SizedBox(width: width, child: accessory);

  await tester.pumpWidget(
    layoutHarness(
      layout,
      Directionality(
        textDirection: direction,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            // D2: left/right 16 above the tab bar.
            padding: const EdgeInsets.fromLTRB(
              AvoSpacing.screen,
              0,
              AvoSpacing.screen,
              AvoSpacing.screen,
            ),
            child: accessory,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return bar;
}

Finder get _bar => find.byType(AddItemAccessory);
Finder get _field => find.byType(TextField);
Finder get _plus => find.bySemanticsLabel('Add');
Finder get _mic => find.bySemanticsLabel('Add by voice');

bool _isShown(WidgetTester tester, Finder finder) =>
    tester.getSize(finder).width > 0;

void main() {
  group('AddItemAccessory', () {
    testWidgets('one empty line is the D2 bar: 52 pt high, capsule radius 26', (
      tester,
    ) async {
      await _pump(tester);

      expect(tester.getSize(_bar), const Size(358, AvoSizes.accessoryHeight));
      final glass = tester.widget<GlassSurface>(find.byType(GlassSurface));
      expect(glass.shape, GlassShape.rounded);
      expect(glass.radius, AvoRadii.group);
      expect(tester.getSize(find.byType(GlassSurface)), tester.getSize(_bar));
      expect(find.text('Add Item'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Return adds the trimmed text, clears it and keeps focus', (
      tester,
    ) async {
      final bar = await _pump(tester);
      await tester.tap(_field);
      await tester.enterText(_field, '  2 Milch  ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      expect(bar.submitted, ['2 Milch']);
      expect(bar.controller.text, isEmpty);
      expect(bar.focus.hasFocus, isTrue);
    });

    testWidgets('Return on an empty entry does nothing and keeps focus', (
      tester,
    ) async {
      final bar = await _pump(tester);
      await tester.tap(_field);
      await tester.enterText(_field, '   ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      expect(bar.submitted, isEmpty);
      expect(bar.focus.hasFocus, isTrue);
    });

    testWidgets('the plus adds the typed text', (tester) async {
      final handle = tester.ensureSemantics();
      final bar = await _pump(tester, withAddTap: true);
      await tester.enterText(_field, 'Hafermilch');
      await tester.pump();
      await tester.tap(_plus);
      await tester.pump();

      expect(bar.submitted, ['Hafermilch']);
      expect(bar.addTaps, 0);
      expect(bar.controller.text, isEmpty);
      handle.dispose();
    });

    testWidgets('on an empty field the plus runs onAddTap with its label', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final bar = await _pump(
        tester,
        withAddTap: true,
        addTapLabel: 'Zettel importieren',
      );
      expect(_plus, findsNothing);
      await tester.tap(find.bySemanticsLabel('Zettel importieren'));
      await tester.pump();
      expect(bar.addTaps, 1);
      expect(bar.submitted, isEmpty);

      // With text the plus adds, and VoiceOver says so.
      await tester.enterText(_field, 'Eier');
      await tester.pump();
      expect(find.bySemanticsLabel('Zettel importieren'), findsNothing);
      expect(
        tester.getSemantics(_plus),
        isSemantics(label: 'Add', isButton: true, hasTapAction: true),
      );
      handle.dispose();
    });

    testWidgets('without onAddTap the plus focuses the empty field', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final bar = await _pump(tester);
      expect(bar.focus.hasFocus, isFalse);
      await tester.tap(_plus);
      await tester.pump();
      expect(bar.focus.hasFocus, isTrue);
      expect(bar.submitted, isEmpty);
      handle.dispose();
    });

    testWidgets('dictation button: labelled, 44 pt, calls onDictate', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final bar = await _pump(tester);
      expect(
        tester.getSemantics(_mic),
        isSemantics(label: 'Add by voice', isButton: true, hasTapAction: true),
      );
      final size = tester.getSemantics(_mic).rect.size;
      expect(size.width, greaterThanOrEqualTo(AvoSizes.hitTarget));
      expect(size.height, greaterThanOrEqualTo(AvoSizes.hitTarget));
      await tester.tap(_mic);
      expect(bar.dictations, 1);
      handle.dispose();
    });

    testWidgets('no microphone without onDictate', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, withDictate: false);
      expect(_mic, findsNothing);
      handle.dispose();
    });

    testWidgets('the field keeps one VoiceOver label (the hint), also typed', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, hint: 'Artikel hinzufügen');
      expect(
        tester.getSemantics(_field),
        isSemantics(label: 'Artikel hinzufügen', isTextField: true),
      );
      await tester.enterText(_field, 'Milch');
      await tester.pump();
      expect(
        tester.getSemantics(_field),
        isSemantics(
          label: 'Artikel hinzufügen',
          value: 'Milch',
          isTextField: true,
        ),
      );
      // The placeholder is not read a second time.
      expect(find.bySemanticsLabel('Artikel hinzufügen'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('plus and microphone meet the 44 pt tap target guideline', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, withTrailing: true);
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      final plus = tester.getSemantics(_plus).rect.size;
      expect(plus.width, greaterThanOrEqualTo(AvoSizes.hitTarget));
      expect(plus.height, greaterThanOrEqualTo(AvoSizes.hitTarget));
      handle.dispose();
    });

    testWidgets('pressed: the plus shrinks the moment a finger goes down', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(tester);
      final gesture = await tester.startGesture(tester.getCenter(_plus));
      // The tap-down arrives after the press timeout, the spring then runs.
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pump(const Duration(milliseconds: 300));
      final scale = tester
          .widgetList<Transform>(
            find.descendant(of: _bar, matching: find.byType(Transform)),
          )
          .map((t) => t.transform.storage[0]) // x scale
          .reduce((a, b) => a < b ? a : b);
      expect(scale, lessThan(1));
      expect(scale, greaterThanOrEqualTo(AvoMotion.pressedScale - 0.001));
      await gesture.up();
      await tester.pumpAndSettle();
      handle.dispose();
    });

    testWidgets('long entries wrap and grow the bar: 3 lines, then scroll', (
      tester,
    ) async {
      final bar = await _pump(tester);
      await tester.enterText(_field, '$_long $_long $_long');
      await tester.pump();

      expect(tester.widget<TextField>(_field).maxLines, 3);
      final height = tester.getSize(_bar).height;
      // 3 lines of 22 pt plus 15 pt above and below.
      expect(height, closeTo(3 * 22 + 30, 1));
      expect(tester.getSize(find.byType(GlassSurface)).height, height);
      // Wrapped text: a rounded rectangle with the D2 radius 26.
      expect(
        tester.widget<GlassSurface>(find.byType(GlassSurface)).radius,
        AvoRadii.group,
      );
      expectNoClippedText(tester);
      expect(bar.controller.text, startsWith('Laktosefreie'));
    });

    testWidgets('two lines at most from AX3 on', (tester) async {
      await _pump(tester, layout: const LayoutCase(width: 390, scale: 3.1));
      expect(tester.widget<TextField>(_field).maxLines, 2);
      await _pump(tester, layout: const LayoutCase(width: 390, scale: 2.0));
      expect(tester.widget<TextField>(_field).maxLines, 3);
    });

    testWidgets('one line at larger text stays a capsule (radius = h / 2)', (
      tester,
    ) async {
      await _pump(tester, layout: const LayoutCase(width: 390, scale: 1.35));
      final height = tester.getSize(_bar).height;
      expect(height, greaterThan(AvoSizes.accessoryHeight));
      expect(
        tester.widget<GlassSurface>(find.byType(GlassSurface)).radius,
        closeTo(height / 2, 0.01),
      );
    });

    testWidgets('trailing shows while the field keeps 200 pt', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(
        tester,
        layout: const LayoutCase(width: 440, scale: 1),
        withTrailing: true,
      );
      expect(_isShown(tester, find.text(_sum)), isTrue);
      expect(find.bySemanticsLabel(_sum), findsOneWidget);
      expect(tester.getSize(_field).width, greaterThanOrEqualTo(200));
      // The total sits after the microphone.
      expect(
        tester.getCenter(find.text(_sum)).dx,
        greaterThan(tester.getCenter(_mic).dx),
      );
      handle.dispose();
    });

    testWidgets('trailing disappears at 320 pt', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(
        tester,
        layout: const LayoutCase(width: 320, scale: 1),
        withTrailing: true,
      );
      expect(_isShown(tester, find.text(_sum)), isFalse);
      expect(find.bySemanticsLabel(_sum), findsNothing);
      expect(_mic, findsOneWidget);
      expect(tester.takeException(), isNull);
      handle.dispose();
    });

    testWidgets('trailing disappears at AX5', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(
        tester,
        layout: const LayoutCase(width: 440, scale: 3.1),
        withTrailing: true,
      );
      expect(_isShown(tester, find.text(_sum)), isFalse);
      expect(find.bySemanticsLabel(_sum), findsNothing);
      expect(tester.takeException(), isNull);
      handle.dispose();
    });

    testWidgets('the microphone goes before the field drops under 160 pt', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(
        tester,
        layout: const LayoutCase(width: 390, scale: 1.35),
        width: 260,
      );
      expect(_mic, findsNothing);
      expect(tester.getSize(_field).width, greaterThanOrEqualTo(160));
      expect(_plus, findsOneWidget);
      handle.dispose();
    });

    testWidgets('icons grow with the text up to xxxLarge, then stay', (
      tester,
    ) async {
      double circle() => tester
          .getSize(
            find.descendant(of: _bar, matching: find.byType(DecoratedBox)).last,
          )
          .width;
      await _pump(tester);
      expect(circle(), 32);
      await _pump(tester, layout: const LayoutCase(width: 390, scale: 1.35));
      final xxxl = circle();
      expect(xxxl, greaterThan(32));
      await _pump(tester, layout: const LayoutCase(width: 390, scale: 3.1));
      expect(circle(), xxxl);
    });

    testWidgets('leadingOverride replaces the plus', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(
        tester,
        leadingOverride: const SizedBox.square(
          key: ValueKey('status'),
          dimension: 20,
        ),
      );
      expect(_plus, findsNothing);
      expect(find.byKey(const ValueKey('status')), findsOneWidget);
      handle.dispose();
    });

    testWidgets('right to left: the plus sits on the right', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, direction: TextDirection.rtl);
      expect(
        tester.getCenter(_plus).dx,
        greaterThan(tester.getCenter(_field).dx),
      );
      expect(tester.getCenter(_mic).dx, lessThan(tester.getCenter(_field).dx));
      handle.dispose();
    });

    testWidgets('Reduce Transparency / Increase Contrast: opaque glass', (
      tester,
    ) async {
      await _pump(
        tester,
        layout: const LayoutCase(width: 390, scale: 1, highContrast: true),
      );
      final box = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find.byType(GlassSurface),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      final color = (box.decoration as ShapeDecoration).color!;
      expect(color, AvoColors.lightHighContrast.glassFallback);
      expect(color.a, 1.0);
    });

    testWidgets('dark mode: dark glass and tokens', (tester) async {
      await _pump(
        tester,
        layout: const LayoutCase(
          width: 390,
          scale: 1,
          brightness: Brightness.dark,
        ),
      );
      final box = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find.byType(GlassSurface),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      expect(
        (box.decoration as ShapeDecoration).color,
        AvoColors.dark.glassFill,
      );
      final hint = tester.widget<Text>(find.text('Add Item'));
      expect(hint.style!.color, AvoColors.dark.placeholder);
    });
  });

  // A3: the old composer clipped its text on iOS (iPhone 13 Pro "Larger
  // Text" display zoom = 320 pt, and larger text sizes at 390 pt). Same
  // matrix, on the iOS path (native glass branch of GlassSurface).
  group('A3 matrix (iOS)', () {
    final iOS = TargetPlatformVariant.only(TargetPlatform.iOS);
    for (final width in kLayoutWidths) {
      for (final scale in kLayoutTextScales) {
        final layout = LayoutCase(width: width, scale: scale);
        testWidgets('placeholder fits at $layout', (tester) async {
          await _pump(tester, layout: layout, withTrailing: true);
          expect(
            find.byType(LiquidGlassContainer),
            findsOneWidget,
            reason: 'the iOS glass path must be the one under test',
          );
          expect(tester.takeException(), isNull);
          expectNoClippedText(tester, reason: 'empty at $layout:');
        }, variant: iOS);

        testWidgets('long entry wraps instead of clipping at $layout', (
          tester,
        ) async {
          await _pump(tester, layout: layout, text: _long, withTrailing: true);
          expect(tester.takeException(), isNull);
          expectNoClippedText(tester, reason: 'long text at $layout:');
          final field = tester.renderObject<RenderBox>(_field);
          expect(
            field.size.height,
            greaterThanOrEqualTo(
              field.getMinIntrinsicHeight(field.size.width) - 0.5,
            ),
          );
        }, variant: iOS);
      }
    }
  });

  final empty = TextEditingController();
  final long = TextEditingController(text: _long);
  final focus = FocusNode();
  layoutMatrix(
    'AddItemAccessory (empty, with total)',
    (context) => Padding(
      padding: const EdgeInsets.all(AvoSpacing.screen),
      child: AddItemAccessory(
        controller: empty,
        focusNode: focus,
        onSubmit: (_) {},
        onAddTap: () {},
        onDictate: () {},
        trailing: const _Sum(),
        hint: 'Artikel hinzufügen',
      ),
    ),
    checkTapTargets: true,
  );
  layoutMatrix(
    'AddItemAccessory (long entry)',
    (context) => Padding(
      padding: const EdgeInsets.all(AvoSpacing.screen),
      child: AddItemAccessory(
        controller: long,
        focusNode: focus,
        onSubmit: (_) {},
        onDictate: () {},
        trailing: const _Sum(),
      ),
    ),
    checkTapTargets: true,
  );
}
