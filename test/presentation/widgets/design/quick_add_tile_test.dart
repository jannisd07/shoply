import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/item_row.dart';
import 'package:shoply/presentation/widgets/design/quick_add_tile.dart';

import '../../../layout/layout_matrix.dart';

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
    layoutHarness(layout, Align(alignment: Alignment.topLeft, child: child)),
  );
}

double _scale(WidgetTester tester, Finder of) {
  final transform = tester.widget<Transform>(
    find.descendant(of: of, matching: find.byType(Transform)).first,
  );
  return transform.transform.storage[0];
}

const _names = [
  'Eier',
  'Olivenöl',
  'Laktosefreie Bio-Vollmilch',
  'Bananen',
  'Feta',
  'Vollkorn-Dinkelbrot',
];

void main() {
  group('QuickAddTile', () {
    testWidgets('D2: 76 × 92, white, radius 20, 52 pt image, 12/16 name', (
      tester,
    ) async {
      await _pump(
        tester,
        QuickAddTile(name: 'Eier', image: _png, onTap: () {}),
      );
      expect(tester.getSize(find.byType(QuickAddTile)), const Size(76, 92));
      final box = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find.byType(QuickAddTile),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      final decoration = box.decoration as ShapeDecoration;
      expect(decoration.color, AvoColors.light.surface);
      expect(
        (decoration.shape as RoundedRectangleBorder).borderRadius,
        BorderRadius.circular(AvoRadii.card),
      );
      expect(tester.getSize(find.byType(ItemThumb)), const Size(52, 52));
      final thumb = tester.getRect(find.byType(ItemThumb));
      final tile = tester.getRect(find.byType(QuickAddTile));
      expect(thumb.top - tile.top, 10);
      expect(thumb.center.dx, tile.center.dx);
      final name = tester.widget<Text>(find.text('Eier'));
      expect(name.style!.fontSize, 12);
      expect(name.maxLines, 2);
      expect(name.overflow, TextOverflow.ellipsis);
    });

    testWidgets('plus badge: 20 pt tint disc, 4 pt from the corner', (
      tester,
    ) async {
      await _pump(tester, QuickAddTile(name: 'Eier', onTap: () {}));
      final tile = tester.getRect(find.byType(QuickAddTile));
      final plus = tester.getRect(find.byType(AvoIcon));
      expect(plus.size, const Size(10, 10));
      // Disc centre: 4 + 10 from the top and the end.
      expect(plus.center.dy - tile.top, 14);
      expect(tile.right - plus.center.dx, 14);
    });

    testWidgets('grows with the text, the name wraps to two lines', (
      tester,
    ) async {
      await _pump(
        tester,
        QuickAddTile(name: 'Laktosefreie Bio-Vollmilch', onTap: () {}),
        layout: const LayoutCase(width: 390, scale: 3.1),
      );
      final size = tester.getSize(find.byType(QuickAddTile));
      expect(size.width, 76);
      expect(size.height, greaterThan(92));
    });

    testWidgets('tap re-adds; press shrinks on touch down, no haptic', (
      tester,
    ) async {
      var taps = 0;
      await _pump(tester, QuickAddTile(name: 'Eier', onTap: () => taps++));
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(QuickAddTile)),
      );
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump(const Duration(milliseconds: 100));
      expect(_scale(tester, find.byType(QuickAddTile)), lessThan(1));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(taps, 1);
      expect(_scale(tester, find.byType(QuickAddTile)), 1);
    });

    testWidgets('VoiceOver: one button "Add Eier again"', (tester) async {
      final handle = tester.ensureSemantics();
      var taps = 0;
      await _pump(tester, QuickAddTile(name: 'Eier', onTap: () => taps++));
      final node = tester.getSemantics(find.byType(QuickAddTile));
      expect(
        node,
        matchesSemantics(
          label: 'Add Eier again',
          isButton: true,
          hasTapAction: true,
        ),
      );
      node.owner!.performAction(node.id, SemanticsAction.tap);
      expect(taps, 1);
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });
  });

  group('QuickAddStrip', () {
    testWidgets('16 pt from the edge, 10 pt apart, equal heights', (
      tester,
    ) async {
      await _pump(
        tester,
        SizedBox(
          width: 390,
          child: QuickAddStrip(
            tiles: [
              QuickAddTile(name: 'Eier', onTap: () {}),
              QuickAddTile(name: 'Laktosefreie Bio-Vollmilch', onTap: () {}),
              QuickAddTile(name: 'Feta', onTap: () {}),
            ],
          ),
        ),
      );
      final tiles = find.byType(QuickAddTile);
      final a = tester.getRect(tiles.at(0));
      final b = tester.getRect(tiles.at(1));
      final c = tester.getRect(tiles.at(2));
      expect(a.left, 16);
      expect(b.left - a.right, 10);
      expect(a.height, b.height);
      expect(c.height, b.height);
    });

    testWidgets('scrolls sideways', (tester) async {
      await _pump(
        tester,
        SizedBox(
          width: 390,
          child: QuickAddStrip(
            tiles: [
              for (final name in _names) QuickAddTile(name: name, onTap: () {}),
            ],
          ),
        ),
      );
      final scroll = tester.widget<SingleChildScrollView>(
        find.byType(SingleChildScrollView),
      );
      expect(scroll.scrollDirection, Axis.horizontal);
    });

    testWidgets('empty strip renders nothing', (tester) async {
      await _pump(tester, const QuickAddStrip(tiles: []));
      expect(find.byType(SingleChildScrollView), findsNothing);
    });
  });

  layoutMatrix(
    'QuickAddStrip',
    (context) => QuickAddStrip(
      tiles: [
        for (final name in _names)
          QuickAddTile(name: name, image: _png, onTap: () {}),
      ],
    ),
    checkTapTargets: true,
  );
}
