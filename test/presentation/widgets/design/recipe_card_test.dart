import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/presentation/widgets/design/app_button.dart';
import 'package:shoply/presentation/widgets/design/avo_figure.dart';
import 'package:shoply/presentation/widgets/design/glass_surface.dart';
import 'package:shoply/presentation/widgets/design/pro_badge.dart';
import 'package:shoply/presentation/widgets/design/recipe_card.dart';

import '../../../layout/layout_matrix.dart';

const _title = 'Avocado-Pasta';
const _meta = '15 Min · ★ 4,5';
const _heroTitle = 'Shakshuka mit Feta';
const _heroMeta = '25 Min · ★ 4,8 (126) · vegetarisch';
const _action = 'Zutaten auf die Liste';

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
    layoutHarness(
      layout,
      Align(
        alignment: Alignment.topLeft,
        child: Padding(
          padding: const EdgeInsets.all(AvoSpacing.screen),
          child: child,
        ),
      ),
    ),
  );
}

double _scale(WidgetTester tester, Finder of) {
  final transform = tester.widget<Transform>(
    find.descendant(of: of, matching: find.byType(Transform)).first,
  );
  return transform.transform.storage[0];
}

/// A servings stepper stand-in for Teil B's trailing control.
class _Stepper extends StatelessWidget {
  const _Stepper({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Mehr Portionen',
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: const SizedBox.square(dimension: 44),
    ),
  );
}

/// D2 hero chip: small Avo and "4 von 6 Zutaten da".
class _HeroChip extends StatelessWidget {
  const _HeroChip();

  @override
  Widget build(BuildContext context) => ContentGlass(
    radius: 16,
    padding: const EdgeInsets.fromLTRB(6, 2, 12, 2),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const AvoFigure(pose: AvoPose.excited, size: 27),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            '4 von 6 Zutaten da',
            style: context.text(AvoTextStyle.footnote, weight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}

void main() {
  group('RecipeCard small', () {
    testWidgets('D2: 148 wide, 4:3 photo, radius 20, two shadows', (
      tester,
    ) async {
      await _pump(
        tester,
        RecipeCard(title: _title, meta: _meta, image: _png, onTap: () {}),
      );
      expect(tester.getSize(find.byType(RecipeCard)).width, 148);
      final photo = tester.getSize(find.byType(AspectRatio));
      expect(photo.width, 148);
      expect(photo.height, 111);
      final box = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find.byType(RecipeCard),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      final decoration = box.decoration as ShapeDecoration;
      expect(
        (decoration.shape as RoundedRectangleBorder).borderRadius,
        BorderRadius.circular(AvoRadii.card),
      );
      expect(decoration.shadows, hasLength(2));
      expect(decoration.shadows!.first.spreadRadius, 0.5);
      expect(decoration.shadows!.last.offset, const Offset(0, 6));
      expect(decoration.shadows!.last.blurRadius, 18);
    });

    testWidgets('title 17/22 semibold one line, meta 13/18 tabular', (
      tester,
    ) async {
      await _pump(
        tester,
        RecipeCard(
          title: 'Laktosefreie Bio-Vollmilch-Pfannkuchen',
          meta: _meta,
          image: _png,
        ),
      );
      final title = tester.widget<Text>(
        find.text('Laktosefreie Bio-Vollmilch-Pfannkuchen'),
      );
      expect(title.style!.fontSize, 17);
      expect(title.style!.fontWeight, FontWeight.w600);
      expect(title.maxLines, 1);
      expect(title.overflow, TextOverflow.ellipsis);
      final meta = tester.widget<Text>(find.text(_meta)).style!;
      expect(meta.fontSize, 13);
      expect(meta.color, AvoColors.light.secondaryLabel);
      expect(meta.fontFeatures, contains(const FontFeature.tabularFigures()));
    });

    testWidgets('xxxL: two title lines; AX: free; AX3+: no photo', (
      tester,
    ) async {
      await _pump(
        tester,
        RecipeCard(title: _title, meta: _meta, image: _png),
        layout: const LayoutCase(width: 390, scale: 1.35),
      );
      expect(tester.widget<Text>(find.text(_title)).maxLines, 2);

      await _pump(
        tester,
        RecipeCard(title: _title, meta: _meta, image: _png),
        layout: const LayoutCase(width: 390, scale: 2),
      );
      expect(tester.widget<Text>(find.text(_title)).maxLines, isNull);
      expect(find.byType(AspectRatio), findsOneWidget);
      // Full width from AX1: 390 - 2 × 16.
      expect(tester.getSize(find.byType(RecipeCard)).width, 358);

      await _pump(
        tester,
        RecipeCard(title: _title, meta: _meta, image: _png),
        layout: const LayoutCase(width: 390, scale: 3.1),
      );
      expect(find.byType(AspectRatio), findsNothing);
      expect(find.byType(Image), findsNothing);
    });

    testWidgets('badge on the photo; after the meta without photo', (
      tester,
    ) async {
      await _pump(
        tester,
        RecipeCard(
          title: _title,
          meta: _meta,
          image: _png,
          badge: const ProBadge(),
        ),
      );
      final card = tester.getRect(find.byType(RecipeCard));
      final badge = tester.getRect(find.byType(ProBadge));
      expect(badge.left - card.left, 8);
      expect(badge.top - card.top, 8);

      await _pump(
        tester,
        RecipeCard(
          title: _title,
          meta: _meta,
          image: _png,
          badge: const ProBadge(),
        ),
        layout: const LayoutCase(width: 390, scale: 3.1),
      );
      expect(
        tester.getRect(find.byType(ProBadge)).top,
        greaterThan(tester.getRect(find.text(_meta)).top),
      );
    });

    testWidgets('tap, long press and the press scale', (tester) async {
      var taps = 0;
      var longPresses = 0;
      await _pump(
        tester,
        RecipeCard(
          title: _title,
          meta: _meta,
          image: _png,
          onTap: () => taps++,
          onLongPress: () => longPresses++,
        ),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.text(_title)),
      );
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump(const Duration(milliseconds: 100));
      expect(_scale(tester, find.byType(RecipeCard)), lessThan(1));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(taps, 1);

      await tester.longPress(find.text(_title));
      await tester.pumpAndSettle();
      expect(longPresses, 1);
      expect(taps, 1);
    });
  });

  group('RecipeCard row', () {
    testWidgets('56 pt thumbnail, radius 14, trailing at the end', (
      tester,
    ) async {
      await _pump(
        tester,
        SizedBox(
          width: 358,
          child: RecipeCard(
            title: _heroTitle,
            meta: '25 Min · alles auf der Liste',
            image: _png,
            style: RecipeCardStyle.row,
            trailing: _Stepper(onTap: () {}),
            onTap: () {},
          ),
        ),
      );
      final thumb = find.descendant(
        of: find.byType(RecipeCard),
        matching: find.byWidgetPredicate(
          (w) => w is ClipRRect && w.borderRadius == BorderRadius.circular(14),
        ),
      );
      expect(tester.getSize(thumb), const Size(56, 56));
      final card = tester.getRect(find.byType(RecipeCard));
      expect(tester.getRect(find.byType(_Stepper)).right, card.right);
      expect(tester.getTopLeft(find.text(_heroTitle)).dx - card.left, 56 + 12);
    });

    testWidgets('pressing the trailing control leaves the card still', (
      tester,
    ) async {
      var steps = 0;
      var taps = 0;
      await _pump(
        tester,
        SizedBox(
          width: 358,
          child: RecipeCard(
            title: _heroTitle,
            image: _png,
            style: RecipeCardStyle.row,
            trailing: _Stepper(onTap: () => steps++),
            onTap: () => taps++,
          ),
        ),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(_Stepper)),
      );
      // On a device the next frame comes within 16 ms, long before the
      // 100 ms tap-down deadline of the card.
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump(const Duration(milliseconds: 100));
      expect(_scale(tester, find.byType(RecipeCard)), 1);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(steps, 1);
      expect(taps, 0);
    });

    testWidgets('AX1: photo on top at full width; AX3: no photo', (
      tester,
    ) async {
      Widget row() => SizedBox(
        width: 288,
        child: RecipeCard(
          title: _heroTitle,
          meta: _heroMeta,
          image: _png,
          style: RecipeCardStyle.row,
          trailing: _Stepper(onTap: () {}),
        ),
      );
      await _pump(
        tester,
        row(),
        layout: const LayoutCase(width: 320, scale: 2),
      );
      final photo = tester.getRect(find.byType(AspectRatio));
      expect(photo.width, 288);
      expect(
        tester.getRect(find.text(_heroTitle)).top,
        greaterThan(photo.bottom),
      );
      expect(
        tester.getRect(find.byType(_Stepper)).top,
        greaterThan(tester.getRect(find.text(_heroMeta)).top),
      );

      await _pump(
        tester,
        row(),
        layout: const LayoutCase(width: 320, scale: 3.1),
      );
      expect(find.byType(AspectRatio), findsNothing);
    });
  });

  group('RecipeCard wide', () {
    testWidgets('fills the width with a 16:10 photo', (tester) async {
      await _pump(
        tester,
        SizedBox(
          width: 358,
          child: RecipeCard(
            title: _title,
            meta: _meta,
            image: _png,
            style: RecipeCardStyle.wide,
          ),
        ),
      );
      final photo = tester.getSize(find.byType(AspectRatio));
      expect(photo.width, 358);
      expect(photo.height, closeTo(358 / 1.6, 0.01));
    });
  });

  group('RecipeCard semantics', () {
    testWidgets('one button with title, meta and the badge', (tester) async {
      final handle = tester.ensureSemantics();
      var taps = 0;
      var longPresses = 0;
      await _pump(
        tester,
        RecipeCard(
          title: _title,
          meta: _meta,
          image: _png,
          badge: const ProBadge(),
          onTap: () => taps++,
          onLongPress: () => longPresses++,
        ),
      );
      final node = tester.getSemantics(find.byType(RecipeCard));
      expect(node.label, startsWith('$_title, $_meta'));
      expect(node.label, contains('Pro feature'));
      expect(node.flagsCollection.isButton, isTrue);
      node.owner!.performAction(node.id, SemanticsAction.tap);
      node.owner!.performAction(node.id, SemanticsAction.longPress);
      expect(taps, 1);
      expect(longPresses, 1);
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });
  });

  group('RecipeHeroCard', () {
    Widget hero({VoidCallback? onTap, VoidCallback? onAction}) => SizedBox(
      width: 358,
      child: RecipeHeroCard(
        title: _heroTitle,
        meta: _heroMeta,
        image: _png,
        topChip: const _HeroChip(),
        actionLabel: _action,
        onAction: onAction ?? () {},
        onTap: onTap ?? () {},
      ),
    );

    testWidgets('D2: at least 270 high, radius 26, glass panel 12 inside', (
      tester,
    ) async {
      await _pump(tester, hero());
      final card = tester.getRect(find.byType(RecipeHeroCard));
      expect(card.height, greaterThanOrEqualTo(RecipeHeroCard.minHeight));
      final clip = tester.widget<ClipRRect>(
        find
            .descendant(
              of: find.byType(RecipeHeroCard),
              matching: find.byType(ClipRRect),
            )
            .first,
      );
      expect(clip.borderRadius, BorderRadius.circular(AvoRadii.group));
      final panel = tester.getRect(find.byType(GlassInfoPanel));
      expect(panel.left - card.left, 12);
      expect(card.bottom - panel.bottom, 12);
      final chip = tester.getRect(find.byType(_HeroChip));
      expect(chip.left - card.left, 12);
      expect(chip.top - card.top, 12);
    });

    testWidgets('title 22/28 bold, meta 13/18 tertiary, full-width button', (
      tester,
    ) async {
      await _pump(tester, hero());
      final title = tester.widget<Text>(find.text(_heroTitle)).style!;
      expect(title.fontSize, 22);
      expect(title.fontWeight, FontWeight.w700);
      final meta = tester.widget<Text>(find.text(_heroMeta)).style!;
      expect(meta.fontSize, 13);
      expect(meta.color, AvoColors.light.tertiaryLabel);
      final panel = tester.getRect(find.byType(GlassInfoPanel));
      final button = tester.getRect(find.byType(AppButton));
      expect(button.width, panel.width - 32);
      expect(button.height, greaterThanOrEqualTo(44));
    });

    testWidgets('the action does not open the recipe or shrink the card', (
      tester,
    ) async {
      var taps = 0;
      var actions = 0;
      await _pump(tester, hero(onTap: () => taps++, onAction: () => actions++));
      final gesture = await tester.startGesture(
        tester.getCenter(find.text(_action)),
      );
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump(const Duration(milliseconds: 100));
      expect(_scale(tester, find.byType(RecipeHeroCard)), 1);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(actions, 1);
      expect(taps, 0);

      await tester.tap(find.text(_heroTitle));
      await tester.pumpAndSettle();
      expect(taps, 1);
    });

    testWidgets('AX1+: the text moves below the photo', (tester) async {
      await _pump(
        tester,
        SizedBox(
          width: 288,
          child: RecipeHeroCard(
            title: _heroTitle,
            meta: _heroMeta,
            image: _png,
            topChip: const _HeroChip(),
            actionLabel: _action,
            onAction: () {},
          ),
        ),
        layout: const LayoutCase(width: 320, scale: 2),
      );
      expect(find.byType(GlassInfoPanel), findsNothing);
      final chip = tester.getRect(find.byType(_HeroChip));
      expect(
        tester.getRect(find.text(_heroTitle)).top,
        greaterThan(chip.bottom),
      );
    });

    testWidgets('semantics: card button with chip text, separate action', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, hero());
      final card = tester.getSemantics(find.byType(RecipeHeroCard));
      expect(card.label, startsWith('$_heroTitle, $_heroMeta'));
      expect(card.label, contains('4 von 6 Zutaten da'));
      expect(card.flagsCollection.isButton, isTrue);
      expect(
        tester.getSemantics(find.byType(AppButton)),
        matchesSemantics(
          label: _action,
          isButton: true,
          hasTapAction: true,
          hasEnabledState: true,
          isEnabled: true,
        ),
      );
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });
  });

  group('GlassInfoPanel', () {
    testWidgets('content glass with radius 20 and D2 padding', (tester) async {
      await _pump(
        tester,
        const GlassInfoPanel(child: SizedBox(width: 100, height: 20)),
      );
      final glass = tester.widget<ContentGlass>(find.byType(ContentGlass));
      expect(glass.radius, AvoRadii.card);
      expect(glass.padding, GlassInfoPanel.defaultPadding);
      expect(
        tester.getSize(find.byType(GlassInfoPanel)),
        const Size(100 + 32, 20 + 14 + 16),
      );
    });
  });

  layoutMatrix(
    'RecipeCard small and wide',
    (context) => Padding(
      padding: const EdgeInsets.all(AvoSpacing.screen),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            spacing: AvoSpacing.m,
            runSpacing: AvoSpacing.m,
            children: [
              RecipeCard(
                title: 'Laktosefreie Bio-Vollmilch-Pfannkuchen',
                meta: '35 Min · ★ 4,6 · 2,49 €',
                image: _png,
                badge: const ProBadge(),
                onTap: () {},
              ),
              RecipeCard(title: _title, meta: _meta, onTap: () {}),
            ],
          ),
          const SizedBox(height: AvoSpacing.m),
          RecipeCard(
            title: 'Ofengemüse mit Halloumi und Laktosefreie Bio-Vollmilch',
            meta: '35 Min · ★ 4,6',
            image: _png,
            style: RecipeCardStyle.wide,
            onTap: () {},
          ),
        ],
      ),
    ),
    scrollable: true,
    checkTapTargets: true,
  );

  layoutMatrix(
    'RecipeCard row',
    (context) => Padding(
      padding: const EdgeInsets.all(AvoSpacing.screen),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          RecipeCard(
            title: 'Rotes Linsen-Dal mit Laktosefreie Bio-Vollmilch',
            meta: '2 Zutaten fehlen · 3,49 €',
            image: _png,
            style: RecipeCardStyle.row,
            trailing: _Stepper(onTap: () {}),
            onTap: () {},
          ),
          const SizedBox(height: AvoSpacing.m),
          RecipeCard(
            title: _title,
            meta: _meta,
            image: _png,
            style: RecipeCardStyle.row,
            badge: const ProBadge(),
            onTap: () {},
          ),
        ],
      ),
    ),
    scrollable: true,
    checkTapTargets: true,
  );

  layoutMatrix(
    'RecipeHeroCard',
    (context) => Padding(
      padding: const EdgeInsets.all(AvoSpacing.screen),
      child: RecipeHeroCard(
        title: 'Shakshuka mit Feta und Laktosefreie Bio-Vollmilch',
        meta: _heroMeta,
        image: _png,
        topChip: const _HeroChip(),
        actionLabel: _action,
        onAction: () {},
        onTap: () {},
      ),
    ),
    scrollable: true,
    checkTapTargets: true,
  );
}
