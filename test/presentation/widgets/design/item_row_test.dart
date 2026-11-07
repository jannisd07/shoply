import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/presentation/widgets/design/check_circle.dart';
import 'package:shoply/presentation/widgets/design/inset_section.dart';
import 'package:shoply/presentation/widgets/design/item_row.dart';

import '../../../layout/layout_matrix.dart';

const _name = 'Laktosefreie Bio-Vollmilch';
const _meta = '2 × 1,5 l';

/// A 1 × 1 transparent PNG.
final _png = MemoryImage(
  Uint8List.fromList(const [
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
    0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
    0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
    0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
    0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
  ]),
);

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
    layoutHarness(layout, Align(alignment: Alignment.topCenter, child: child)),
  );
}

List<String> _haptics(WidgetTester tester) {
  final calls = <String>[];
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'HapticFeedback.vibrate') {
      calls.add(call.arguments as String);
    }
    return null;
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
  return calls;
}

/// An offer pill like Teil B's `ItemOfferBadge`.
class _Pill extends StatelessWidget {
  const _Pill(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(
      color: context.colors.tintSoft,
      shape: const StadiumBorder(),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AvoSpacing.s,
        vertical: 3,
      ),
      child: Text(
        text,
        style: context.text(
          AvoTextStyle.caption2,
          color: context.colors.tint,
          weight: FontWeight.w600,
          tabular: true,
        ),
      ),
    ),
  );
}

TextStyle _styleOf(WidgetTester tester, String text) =>
    tester.widget<Text>(find.text(text)).style!;

void main() {
  group('look', () {
    testWidgets('open: 17/22 name in label, 15/20 meta in secondaryLabel', (
      tester,
    ) async {
      await _pump(
        tester,
        ItemRow(name: _name, meta: _meta, checked: false, onTap: () {}),
      );
      final name = _styleOf(tester, _name);
      expect(name.fontSize, 17);
      expect(name.color, AvoColors.light.label);
      expect(name.decoration, isNot(TextDecoration.lineThrough));
      final meta = _styleOf(tester, _meta);
      expect(meta.fontSize, 15);
      expect(meta.color, AvoColors.light.secondaryLabel);
      expect(meta.fontFeatures, contains(const FontFeature.tabularFigures()));
    });

    testWidgets('done: name secondary and struck through, image at 50 %', (
      tester,
    ) async {
      await _pump(
        tester,
        ItemRow(
          name: _name,
          checked: true,
          thumbnail: ItemThumb(image: _png),
          onCheckedChanged: (_) {},
        ),
      );
      final name = _styleOf(tester, _name);
      expect(name.color, AvoColors.light.secondaryLabel);
      expect(name.decoration, TextDecoration.lineThrough);
      final opacity = tester.widget<Opacity>(
        find.ancestor(
          of: find.byType(ItemThumb),
          matching: find.byType(Opacity),
        ),
      );
      expect(opacity.opacity, 0.5);
    });

    testWidgets('D2 sizes: circle 26 in 44, thumbnail 44 with radius 10', (
      tester,
    ) async {
      await _pump(
        tester,
        ItemRow(
          name: _name,
          meta: _meta,
          checked: false,
          thumbnail: ItemThumb(image: _png),
          onCheckedChanged: (_) {},
        ),
      );
      expect(tester.getSize(find.byType(CheckCircle)), const Size(44, 44));
      // The hit square starts 7 pt in, so the visible circle sits at 16.
      expect(tester.getTopLeft(find.byType(CheckCircle)).dx, 7);
      expect(tester.getSize(find.byType(ItemThumb)), const Size(44, 44));
      // Thumbnail 12 pt after the visible circle: 16 + 26 + 12.
      expect(tester.getTopLeft(find.byType(ItemThumb)).dx, 54);
      final clip = tester.widget<ClipRRect>(
        find
            .ancestor(
              of: find.byType(ItemThumb),
              matching: find.byType(ClipRRect),
            )
            .first,
      );
      expect(clip.borderRadius, BorderRadius.circular(AvoRadii.imageSmall));
      expect(
        tester.getSize(find.byType(ItemRow)).height,
        greaterThanOrEqualTo(60),
      );
    });

    testWidgets('shopping mode: 36 pt circle, 52 pt image, 20/25 name', (
      tester,
    ) async {
      await _pump(
        tester,
        ItemRow(
          name: _name,
          meta: _meta,
          checked: false,
          shoppingMode: true,
          thumbnail: ItemThumb(image: _png),
          onCheckedChanged: (_) {},
        ),
      );
      final circle = tester.widget<CheckCircle>(find.byType(CheckCircle));
      expect(circle.size, CheckCircleSize.large);
      expect(tester.getSize(find.byType(ItemThumb)), const Size(52, 52));
      final name = _styleOf(tester, _name);
      expect(name.fontSize, 20);
      expect(name.fontWeight, FontWeight.w600);
      expect(
        tester.getSize(find.byType(ItemRow)).height,
        greaterThanOrEqualTo(76),
      );
    });

    testWidgets('failed: "Not saved" line in the destructive colour', (
      tester,
    ) async {
      await _pump(
        tester,
        ItemRow(
          name: _name,
          checked: false,
          state: ItemRowState.failed,
          onCheckedChanged: (_) {},
          onTap: () {},
        ),
      );
      expect(_styleOf(tester, 'Not saved').color, AvoColors.light.destructive);
      final circle = tester.widget<CheckCircle>(find.byType(CheckCircle));
      expect(circle.state, CheckState.failed);
    });

    testWidgets('pending and changed-by-other reach the check circle', (
      tester,
    ) async {
      await _pump(
        tester,
        Column(
          children: [
            ItemRow(
              name: 'Hafermilch',
              checked: false,
              state: ItemRowState.pending,
              onCheckedChanged: (_) {},
            ),
            ItemRow(
              name: 'Feta',
              checked: true,
              state: ItemRowState.changedByOther,
              byName: 'Lena',
              onCheckedChanged: (_) {},
            ),
          ],
        ),
      );
      final circles = tester
          .widgetList<CheckCircle>(find.byType(CheckCircle))
          .toList();
      expect(circles[0].state, CheckState.pending);
      expect(circles[1].state, CheckState.doneByOther);
      expect(circles[1].byName, 'Lena');
    });

    testWidgets('dark mode uses the dark tokens', (tester) async {
      await _pump(
        tester,
        ItemRow(name: _name, checked: false, onTap: () {}),
        layout: const LayoutCase(
          width: 390,
          scale: 1,
          brightness: Brightness.dark,
        ),
      );
      expect(_styleOf(tester, _name).color, AvoColors.dark.label);
    });
  });

  group('interaction', () {
    testWidgets('tapping the circle checks off with a light haptic', (
      tester,
    ) async {
      final haptics = _haptics(tester);
      final changes = <bool>[];
      var taps = 0;
      await _pump(
        tester,
        ItemRow(
          name: _name,
          checked: false,
          onCheckedChanged: changes.add,
          onTap: () => taps++,
        ),
      );
      await tester.tap(find.byType(CheckCircle));
      expect(changes, [true]);
      expect(taps, 0);
      expect(haptics, ['HapticFeedbackType.lightImpact']);
    });

    testWidgets('normal: tapping the name opens the editor (onTap)', (
      tester,
    ) async {
      final haptics = _haptics(tester);
      final changes = <bool>[];
      var taps = 0;
      await _pump(
        tester,
        ItemRow(
          name: _name,
          meta: _meta,
          checked: false,
          onCheckedChanged: changes.add,
          onTap: () => taps++,
        ),
      );
      await tester.tap(find.text(_name));
      expect(taps, 1);
      expect(changes, isEmpty);
      expect(haptics, isEmpty);
    });

    testWidgets('normal: the leading margin outside the circle checks off', (
      tester,
    ) async {
      final changes = <bool>[];
      var taps = 0;
      await _pump(
        tester,
        ItemRow(
          name: _name,
          checked: true,
          onCheckedChanged: changes.add,
          onTap: () => taps++,
        ),
      );
      final row = tester.getRect(find.byType(ItemRow));
      await tester.tapAt(Offset(row.left + 3, row.top + 4));
      expect(changes, [false]);
      expect(taps, 0);
    });

    testWidgets('shopping mode: tapping the name checks off', (tester) async {
      final haptics = _haptics(tester);
      final changes = <bool>[];
      var taps = 0;
      await _pump(
        tester,
        ItemRow(
          name: _name,
          meta: _meta,
          checked: false,
          shoppingMode: true,
          onCheckedChanged: changes.add,
          onTap: () => taps++,
        ),
      );
      await tester.tap(find.text(_name));
      expect(changes, [true]);
      expect(taps, 0);
      expect(haptics, ['HapticFeedbackType.lightImpact']);
    });

    testWidgets('failed: tapping the row retries via onTap, also shopping', (
      tester,
    ) async {
      final changes = <bool>[];
      var taps = 0;
      await _pump(
        tester,
        ItemRow(
          name: _name,
          checked: false,
          shoppingMode: true,
          state: ItemRowState.failed,
          onCheckedChanged: changes.add,
          onTap: () => taps++,
        ),
      );
      await tester.tap(find.text('Not saved'));
      expect(taps, 1);
      expect(changes, isEmpty);
    });

    testWidgets('disabled check: circle dimmed, the name still opens', (
      tester,
    ) async {
      var taps = 0;
      await _pump(
        tester,
        ItemRow(name: _name, checked: false, onTap: () => taps++),
      );
      final circle = tester.widget<CheckCircle>(find.byType(CheckCircle));
      expect(circle.onChanged, isNull);
      await tester.tap(find.byType(CheckCircle));
      await tester.tap(find.text(_name));
      expect(taps, 1);
    });

    testWidgets('the row highlights on touch down, not on the circle', (
      tester,
    ) async {
      await _pump(
        tester,
        ItemRow(
          name: _name,
          checked: false,
          onCheckedChanged: (_) {},
          onTap: () {},
        ),
      );
      Finder highlight() => find.descendant(
        of: find.byType(ItemRow),
        matching: find.byWidgetPredicate(
          (w) =>
              w is ColoredBox &&
              w.color.toARGB32() != 0 &&
              w.color.r == AvoColors.light.fillStrong.r &&
              w.color.a > 0,
        ),
      );

      final body = await tester.startGesture(
        tester.getCenter(find.text(_name)),
      );
      await tester.pump(const Duration(milliseconds: 150));
      expect(highlight(), findsOneWidget);
      await body.up();
      await tester.pumpAndSettle();
      expect(highlight(), findsNothing);

      final circle = await tester.startGesture(
        tester.getCenter(find.byType(CheckCircle)),
      );
      await tester.pump(const Duration(milliseconds: 150));
      expect(highlight(), findsNothing);
      await circle.up();
      await tester.pumpAndSettle();
    });
  });

  group('accessibility text sizes', () {
    testWidgets('AX1+: no image, trailing below the name, circle on line 1', (
      tester,
    ) async {
      await _pump(
        tester,
        ItemRow(
          name: _name,
          meta: _meta,
          checked: false,
          thumbnail: ItemThumb(image: _png),
          trailing: const _Pill('0,99 € · Lidl'),
          onCheckedChanged: (_) {},
        ),
        layout: const LayoutCase(width: 320, scale: 2),
      );
      expect(find.byType(ItemThumb), findsNothing);
      final nameRect = tester.getRect(find.text(_name));
      final pillRect = tester.getRect(find.byType(_Pill));
      expect(pillRect.top, greaterThan(nameRect.top));
      expect(pillRect.left, closeTo(nameRect.left, 0.5));
      // The circle's centre sits on the first text line, not the middle.
      final circle = tester.getCenter(find.byType(CheckCircle));
      final line = AvoTypography.forFactor(2).lineHeightOf(AvoTextStyle.body);
      expect(circle.dy, closeTo(nameRect.top + line / 2, 1));
    });

    testWidgets('separator indent follows the text edge', (tester) async {
      late BuildContext ctx;
      await _pump(
        tester,
        Builder(
          builder: (context) {
            ctx = context;
            return const SizedBox();
          },
        ),
      );
      expect(ItemRow.separatorIndent(ctx), 110);
      expect(ItemRow.separatorIndent(ctx, withThumbnail: false), 54);
      expect(ItemRow.separatorIndent(ctx, shoppingMode: true), 132);

      await _pump(
        tester,
        Builder(
          builder: (context) {
            ctx = context;
            return const SizedBox();
          },
        ),
        layout: const LayoutCase(width: 390, scale: 2),
      );
      expect(ItemRow.separatorIndent(ctx), 54);
    });
  });

  group('semantics', () {
    testWidgets('one sentence, checkbox state, check off and edit actions', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final changes = <bool>[];
      var taps = 0;
      await _pump(
        tester,
        ItemRow(
          name: _name,
          meta: _meta,
          checked: false,
          trailing: const _Pill('0,99 € · Lidl'),
          semanticExtra: 'on offer 0,99 €',
          onCheckedChanged: changes.add,
          onTap: () => taps++,
        ),
      );
      final node = tester.getSemantics(find.byType(ItemRow));
      expect(
        node,
        matchesSemantics(
          label: '$_name, $_meta, on offer 0,99 €',
          isButton: true,
          hasCheckedState: true,
          isChecked: false,
          hasEnabledState: true,
          isEnabled: true,
          hasTapAction: true,
          customActions: const [
            CustomSemanticsAction(label: 'Check off $_name'),
            CustomSemanticsAction(label: 'Edit'),
          ],
        ),
      );

      // Double tap checks off.
      node.owner!.performAction(node.id, SemanticsAction.tap);
      expect(changes, [true]);

      // The edit action opens the editor.
      node.owner!.performAction(
        node.id,
        SemanticsAction.customAction,
        CustomSemanticsAction.getIdentifier(
          const CustomSemanticsAction(label: 'Edit'),
        ),
      );
      expect(taps, 1);
      handle.dispose();
    });

    testWidgets('done and failed states are part of the sentence', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      var taps = 0;
      await _pump(
        tester,
        Column(
          children: [
            ItemRow(name: 'Eier', checked: true, onCheckedChanged: (_) {}),
            ItemRow(
              name: 'Feta',
              checked: false,
              state: ItemRowState.failed,
              onCheckedChanged: (_) {},
              onTap: () => taps++,
            ),
          ],
        ),
      );
      final done = tester.getSemantics(find.byType(ItemRow).first);
      expect(
        done,
        matchesSemantics(
          label: 'Eier, done',
          isButton: true,
          hasCheckedState: true,
          isChecked: true,
          hasEnabledState: true,
          isEnabled: true,
          hasTapAction: true,
          customActions: const [CustomSemanticsAction(label: 'Uncheck Eier')],
        ),
      );
      final failed = tester.getSemantics(find.byType(ItemRow).last);
      expect(failed.label, 'Feta, Not saved');
      // Double tap on a failed row retries.
      failed.owner!.performAction(failed.id, SemanticsAction.tap);
      expect(taps, 1);
      handle.dispose();
    });

    testWidgets('44 pt targets with labels', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(
        tester,
        Column(
          children: [
            ItemRow(
              name: 'Eier',
              meta: '10 St.',
              checked: false,
              onCheckedChanged: (_) {},
              onTap: () {},
            ),
            ItemRow(
              name: 'Feta',
              checked: true,
              shoppingMode: true,
              onCheckedChanged: (_) {},
            ),
          ],
        ),
      );
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });
  });

  layoutMatrix(
    'ItemRow',
    (context) => InsetSection(
      header: 'Kühlregal',
      separatorIndent: ItemRow.separatorIndent(context),
      children: [
        ItemRow(
          name: _name,
          meta: _meta,
          checked: false,
          thumbnail: ItemThumb(image: _png),
          trailing: const _Pill('0,99 € · Lidl'),
          onCheckedChanged: (_) {},
          onTap: () {},
        ),
        ItemRow(
          name: 'Cherrytomaten',
          meta: '500 g',
          checked: true,
          thumbnail: const ItemThumb(),
          onCheckedChanged: (_) {},
          onTap: () {},
        ),
        ItemRow(
          name: 'Glutenfreies Vollkorn-Dinkelbrot',
          meta: '1 Laib · 2,49 €',
          checked: false,
          state: ItemRowState.failed,
          thumbnail: const ItemThumb(),
          onCheckedChanged: (_) {},
          onTap: () {},
        ),
        ItemRow(
          name: 'Spülmittel',
          checked: false,
          state: ItemRowState.pending,
          onCheckedChanged: (_) {},
          onTap: () {},
        ),
      ],
    ),
    scrollable: true,
    checkTapTargets: true,
  );

  layoutMatrix(
    'ItemRow shopping mode',
    (context) => InsetSection(
      header: 'Obst & Gemüse · Gang 1',
      separatorIndent: ItemRow.separatorIndent(context, shoppingMode: true),
      children: [
        ItemRow(
          name: _name,
          meta: _meta,
          checked: false,
          shoppingMode: true,
          thumbnail: const ItemThumb(size: AvoSizes.thumbMedium),
          trailing: const _Pill('0,99 €'),
          onCheckedChanged: (_) {},
        ),
        ItemRow(
          name: 'Feta',
          meta: 'gerade von Lena',
          checked: true,
          shoppingMode: true,
          state: ItemRowState.changedByOther,
          byName: 'Lena',
          thumbnail: const ItemThumb(size: AvoSizes.thumbMedium),
          onCheckedChanged: (_) {},
        ),
      ],
    ),
    scrollable: true,
    checkTapTargets: true,
  );
}
