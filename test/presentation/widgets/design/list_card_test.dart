import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/presentation/widgets/design/avatar.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/glass_surface.dart';
import 'package:shoply/presentation/widgets/design/inset_section.dart';
import 'package:shoply/presentation/widgets/design/list_card.dart';
import 'package:shoply/presentation/widgets/design/progress.dart';

import '../../../layout/layout_matrix.dart';

const _title = 'Wocheneinkauf';
const _meta = '4 offen · mit Lena · vor 2 Std.';
const _progress = '8/12 · ≈ 23,80 €';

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
        alignment: Alignment.topCenter,
        child: Padding(
          padding: const EdgeInsets.all(AvoSpacing.screen),
          child: child,
        ),
      ),
    ),
  );
}

/// "mit Lena" glass chip on the cover (D2-Komponenten).
class _SharedChip extends StatelessWidget {
  const _SharedChip();

  @override
  Widget build(BuildContext context) => ContentGlass(
    radius: 14,
    padding: const EdgeInsets.fromLTRB(4, 4, 10, 4),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Avatar(name: 'Lena', size: 20),
        const SizedBox(width: 6),
        Text(
          'mit Lena',
          style: context.text(AvoTextStyle.caption1, weight: FontWeight.w600),
        ),
      ],
    ),
  );
}

/// "2 Angebote" badge like Teil B's `ListOfferCountBadge`.
class _OfferBadge extends StatelessWidget {
  const _OfferBadge();

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(
      color: context.colors.surface,
      shape: const StadiumBorder(),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      child: Text(
        '2 Angebote',
        style: context.text(
          AvoTextStyle.caption2,
          color: context.colors.tint,
          weight: FontWeight.w600,
        ),
      ),
    ),
  );
}

ListCard _card({
  VoidCallback? onTap,
  String? progressLabel = _progress,
  String? semanticLabel,
}) => ListCard(
  title: _title,
  meta: _meta,
  done: 8,
  total: 12,
  cover: _png,
  coverBadge: const _OfferBadge(),
  sharedChip: const _SharedChip(),
  trailing: const Avatar(name: 'Lena', color: Color(0xFF5E5CE6)),
  progressLabel: progressLabel,
  semanticLabel: semanticLabel,
  onTap: onTap ?? () {},
);

double _scale(WidgetTester tester, Finder of) {
  final transform = tester.widget<Transform>(
    find.descendant(of: of, matching: find.byType(Transform)).first,
  );
  return transform.transform.storage[0];
}

void main() {
  group('ListCard', () {
    testWidgets('D2: white, radius 26, soft shadow, 120 pt cover', (
      tester,
    ) async {
      await _pump(tester, _card());
      final box = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find.byType(ListCard),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      final decoration = box.decoration as ShapeDecoration;
      expect(decoration.color, AvoColors.light.surface);
      expect(
        (decoration.shape as RoundedRectangleBorder).borderRadius,
        BorderRadius.circular(AvoRadii.group),
      );
      expect(decoration.shadows!.single.offset, const Offset(0, 1));
      expect(decoration.shadows!.single.blurRadius, 2);
      expect(decoration.shadows!.single.color.a, closeTo(0.04, 0.005));

      final image = tester.getSize(
        find.descendant(
          of: find.byType(ListCard),
          matching: find.byType(Image),
        ),
      );
      expect(image.height, 120);
    });

    testWidgets('texts: 17/22 semibold title, 15/20 meta, 12/16 tabular', (
      tester,
    ) async {
      await _pump(tester, _card());
      final title = tester.widget<Text>(find.text(_title)).style!;
      expect(title.fontSize, 17);
      expect(title.fontWeight, FontWeight.w600);
      final meta = tester.widget<Text>(find.text(_meta)).style!;
      expect(meta.fontSize, 15);
      expect(meta.color, AvoColors.light.secondaryLabel);
      final progress = tester.widget<Text>(find.text(_progress)).style!;
      expect(progress.fontSize, 12);
      expect(
        progress.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );
      final line = tester.widget<ProgressLine>(find.byType(ProgressLine));
      expect(line.value, closeTo(8 / 12, 1e-9));
    });

    testWidgets('progress label defaults to done/total', (tester) async {
      await _pump(tester, _card(progressLabel: null));
      expect(find.text('8/12'), findsOneWidget);
    });

    testWidgets('badges sit on the cover: offer top left, chip top right', (
      tester,
    ) async {
      await _pump(tester, _card());
      final card = tester.getRect(find.byType(ListCard));
      final badge = tester.getRect(find.byType(_OfferBadge));
      final chip = tester.getRect(find.byType(_SharedChip));
      expect(badge.left - card.left, 10);
      expect(badge.top - card.top, 10);
      expect(card.right - chip.right, 10);
      expect(chip.top - card.top, 10);
    });

    testWidgets('AX1+: no cover; badges, avatar and label stack', (
      tester,
    ) async {
      await _pump(
        tester,
        _card(),
        layout: const LayoutCase(width: 320, scale: 2),
      );
      expect(find.byType(Image), findsNothing);
      final meta = tester.getRect(find.text(_meta));
      expect(
        tester.getRect(find.byType(_OfferBadge)).top,
        greaterThan(meta.top),
      );
      expect(
        tester.getRect(find.byType(Avatar).last).top,
        greaterThan(tester.getRect(find.text(_title)).top),
      );
      final bar = tester.getRect(find.byType(ProgressLine));
      expect(tester.getRect(find.text(_progress)).top, greaterThan(bar.top));
    });

    testWidgets('tap opens, press shrinks on touch down', (tester) async {
      var taps = 0;
      await _pump(tester, _card(onTap: () => taps++));
      final gesture = await tester.startGesture(
        tester.getCenter(find.text(_title)),
      );
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump(const Duration(milliseconds: 100));
      expect(_scale(tester, find.byType(ListCard)), lessThan(1));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(taps, 1);
    });

    testWidgets('semantics: one button with the sentence and chip text', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      var taps = 0;
      await _pump(tester, _card(onTap: () => taps++));
      final node = tester.getSemantics(find.byType(ListCard));
      expect(node.label, startsWith('$_title, $_meta, 8 of 12'));
      expect(node.label, contains('mit Lena'));
      expect(node.label, contains('2 Angebote'));
      expect(node.flagsCollection.isButton, isTrue);
      node.owner!.performAction(node.id, SemanticsAction.tap);
      expect(taps, 1);
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });

    testWidgets('semanticLabel replaces the default sentence', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(
        tester,
        ListCard(
          title: _title,
          done: 3,
          total: 9,
          semanticLabel: 'Wocheneinkauf, 6 offen, Lena kauft gerade ein',
          onTap: () {},
        ),
      );
      expect(
        tester.getSemantics(find.byType(ListCard)).label,
        'Wocheneinkauf, 6 offen, Lena kauft gerade ein',
      );
      handle.dispose();
    });
  });

  group('ListRow', () {
    Widget symbol() => const DecoratedBox(
      decoration: ShapeDecoration(
        color: Color(0xFFFF9F0A),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(12)),
        ),
      ),
      child: SizedBox.square(dimension: 44),
    );

    testWidgets('D2 row: min 60, 44 symbol, 17/22 semibold, chevron', (
      tester,
    ) async {
      await _pump(
        tester,
        ListRow(
          title: 'WG Küche',
          subtitle: '7 offen',
          leading: symbol(),
          onTap: () {},
        ),
      );
      expect(
        tester.getSize(find.byType(ListRow)).height,
        greaterThanOrEqualTo(60),
      );
      final title = tester.widget<Text>(find.text('WG Küche')).style!;
      expect(title.fontSize, 17);
      expect(title.fontWeight, FontWeight.w600);
      final sub = tester.widget<Text>(find.text('7 offen')).style!;
      expect(sub.color, AvoColors.light.secondaryLabel);
      final chevron = tester.widget<AvoIcon>(find.byType(AvoIcon));
      expect(chevron.icon, AvoIcons.chevronRight);
      // Text edge = separator indent (D2-Home 72).
      expect(
        tester.getTopLeft(find.text('WG Küche')).dx -
            tester.getTopLeft(find.byType(ListRow)).dx,
        ListRow.separatorIndent,
      );
    });

    testWidgets('all done: green subtitle with check disc and count', (
      tester,
    ) async {
      await _pump(
        tester,
        ListRow(
          title: 'Grillabend Samstag',
          subtitle: 'Alles erledigt',
          allDone: true,
          countLabel: '9/9',
          onTap: () {},
        ),
      );
      final sub = tester.widget<Text>(find.text('Alles erledigt')).style!;
      expect(sub.color, AvoColors.light.tint);
      expect(find.byType(AvoIcon), findsNWidgets(2));
      final count = tester.widget<Text>(find.text('9/9')).style!;
      expect(count.color, AvoColors.light.secondaryLabel);
      expect(count.fontFeatures, contains(const FontFeature.tabularFigures()));
    });

    testWidgets('tap opens and highlights; no onTap means disabled', (
      tester,
    ) async {
      var taps = 0;
      await _pump(
        tester,
        Column(
          children: [
            ListRow(title: 'WG Küche', onTap: () => taps++),
            const ListRow(title: 'Archiv'),
          ],
        ),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('WG Küche')),
      );
      await tester.pump(const Duration(milliseconds: 150));
      expect(
        find.descendant(
          of: find.byType(ListRow).first,
          matching: find.byWidgetPredicate(
            (w) => w is ColoredBox && w.color.a > 0,
          ),
        ),
        findsOneWidget,
      );
      await gesture.up();
      await tester.pumpAndSettle();
      expect(taps, 1);
      expect(
        tester.widget<Text>(find.text('Archiv')).style!.color,
        AvoColors.light.secondaryLabel,
      );
    });

    testWidgets('AX1+: avatars and count below, chevron on line one', (
      tester,
    ) async {
      await _pump(
        tester,
        ListRow(
          title: 'WG Küche mit Laktosefreie Bio-Vollmilch',
          subtitle: '7 offen',
          leading: symbol(),
          trailing: const AvatarStack(names: ['Jannis', 'Lena', 'Mia']),
          countLabel: '2/9',
          onTap: () {},
        ),
        layout: const LayoutCase(width: 320, scale: 2),
      );
      final title = tester.getRect(find.textContaining('WG Küche'));
      expect(
        tester.getRect(find.byType(AvatarStack)).top,
        greaterThan(title.bottom - 1),
      );
      final line = AvoTypography.forFactor(
        2,
      ).lineHeightOf(AvoTextStyle.headline);
      expect(
        tester.getCenter(find.byType(AvoIcon)).dy,
        closeTo(title.top + line / 2, 1),
      );
    });

    testWidgets('semantics: one button, the avatar stack label appended', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      var taps = 0;
      await _pump(
        tester,
        ListRow(
          title: 'WG Küche',
          subtitle: '7 offen',
          trailing: const AvatarStack(
            names: ['Jannis', 'Lena', 'Mia'],
            semanticLabel: 'Geteilt mit Jannis, Lena und Mia',
          ),
          onTap: () => taps++,
        ),
      );
      final node = tester.getSemantics(find.byType(ListRow));
      expect(node.label, startsWith('WG Küche, 7 offen'));
      expect(node.label, contains('Geteilt mit Jannis, Lena und Mia'));
      expect(node.flagsCollection.isButton, isTrue);
      node.owner!.performAction(node.id, SemanticsAction.tap);
      expect(taps, 1);
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });
  });

  layoutMatrix(
    'ListCard',
    (context) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: AvoSpacing.screen),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _card(),
          const SizedBox(height: AvoSpacing.m),
          ListCard(
            title: 'Laktosefreie Bio-Vollmilch und Grillabend Samstag',
            meta: '12 Artikel · 4 offen · mit Jannis, Lena und Mia',
            done: 3,
            total: 14,
            progressLabel: '3/14 · ≈ 123,45 €',
            trailing: const AvatarStack(names: ['Jannis', 'Lena', 'Mia']),
            onTap: () {},
          ),
        ],
      ),
    ),
    scrollable: true,
    checkTapTargets: true,
  );

  layoutMatrix(
    'ListRow',
    (context) => InsetSection(
      separatorIndent: ListRow.separatorIndent,
      children: [
        ListRow(
          title: 'WG Küche',
          subtitle: '7 offen',
          leading: const SizedBox.square(dimension: 44),
          trailing: const AvatarStack(
            names: ['Jannis', 'Lena', 'Mia', 'Ole'],
            semanticLabel: 'Geteilt mit Jannis, Lena, Mia und Ole',
          ),
          onTap: () {},
        ),
        ListRow(
          title: 'Grillabend Samstag mit Laktosefreie Bio-Vollmilch',
          subtitle: 'Alles erledigt',
          allDone: true,
          countLabel: '19/19',
          leading: const SizedBox.square(dimension: 44),
          onTap: () {},
        ),
      ],
    ),
    scrollable: true,
    checkTapTargets: true,
  );
}
