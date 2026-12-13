import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/presentation/widgets/common/liquid_glass_container.dart';
import 'package:shoply/presentation/widgets/design/app_button.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/glass_surface.dart';
import 'package:shoply/presentation/widgets/design/suggestion_chips.dart';

import '../../../layout/layout_matrix.dart';

const _rowLabel = 'Vorschläge';

SuggestionChipData _chip(
  String label, {
  VoidCallback? onTap,
  VoidCallback? onLongPress,
  bool primary = false,
  String? badge,
}) => SuggestionChipData(
  label: label,
  semanticLabel: '$label hinzufügen',
  onTap: onTap ?? () {},
  onLongPress: onLongPress,
  primary: primary,
  badge: badge,
);

/// The row as the composer places it: 16 pt screen margin, some room above
/// for the badge.
Widget _frame(List<SuggestionChipData> chips) => Align(
  alignment: Alignment.topCenter,
  child: Padding(
    padding: const EdgeInsets.fromLTRB(
      AvoSpacing.screen,
      AvoSpacing.xxl,
      AvoSpacing.screen,
      0,
    ),
    child: SuggestionChipRow(chips: chips, semanticLabel: _rowLabel),
  ),
);

Future<void> _pump(
  WidgetTester tester,
  List<SuggestionChipData> chips, {
  LayoutCase layout = const LayoutCase(width: 390, scale: 1),
  bool settle = true,
}) async {
  await loadLayoutFonts();
  tester.view.physicalSize = Size(layout.width * 3, kLayoutHeight * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(layoutHarness(layout, _frame(chips)));
  if (settle) await tester.pumpAndSettle();
}

Finder _surfaceOf(String label) =>
    find.ancestor(of: find.text(label), matching: find.byType(GlassSurface));

Finder _slot(int index) => find.byKey(ValueKey<int>(index));

/// The appearance fade of a slot: the outermost Opacity inside it.
double _appearOpacity(WidgetTester tester, int slot) => tester
    .widget<Opacity>(
      find.descendant(of: _slot(slot), matching: find.byType(Opacity)).first,
    )
    .opacity;

const _many = [
  'Milch',
  'Brot',
  'Butter',
  'Bananen',
  'Joghurt',
  'Haferflocken',
  'Tomaten',
  'Paprika',
  'Mineralwasser',
];

void main() {
  group('SuggestionChipRow', () {
    testWidgets('shows each label after a plus glyph, in order', (
      tester,
    ) async {
      await _pump(tester, [_chip('Ei'), _chip('Tee'), _chip('Reis')]);

      for (final label in ['Ei', 'Tee', 'Reis']) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.byType(GlassSurface), findsNWidgets(3));
      expect(find.byType(AvoIcon), findsNWidgets(3));
      expect(
        tester.widget<AvoIcon>(find.byType(AvoIcon).first).icon,
        AvoIcons.plus,
      );
      final xs = [
        for (final label in ['Ei', 'Tee', 'Reis'])
          tester.getRect(_surfaceOf(label)).left,
      ];
      expect(xs, orderedEquals([...xs]..sort()));
      // Start-aligned at the margin, 8 pt apart.
      expect(xs.first, AvoSpacing.screen);
      expect(
        tester.getRect(_surfaceOf('Tee')).left -
            tester.getRect(_surfaceOf('Ei')).right,
        closeTo(AvoSpacing.s, 0.01),
      );
      for (final label in ['Ei', 'Tee', 'Reis']) {
        expect(
          tester.getSize(_surfaceOf(label)).height,
          greaterThanOrEqualTo(AvoSizes.hitTarget),
        );
      }
    });

    testWidgets('tap calls onTap; long press calls onLongPress only', (
      tester,
    ) async {
      final calls = <String>[];
      await _pump(tester, [
        _chip(
          'Gurke',
          onTap: () => calls.add('tap'),
          onLongPress: () => calls.add('long'),
        ),
        _chip('Tee', onTap: () => calls.add('tee')),
      ]);

      await tester.tap(find.text('Gurke'));
      await tester.pumpAndSettle();
      expect(calls, ['tap']);

      await tester.longPress(find.text('Gurke'));
      await tester.pumpAndSettle();
      expect(calls, ['tap', 'long']);

      await tester.tap(find.text('Tee'));
      await tester.pumpAndSettle();
      expect(calls, ['tap', 'long', 'tee']);
    });

    testWidgets('pressing scales the chip on touch down', (tester) async {
      await _pump(tester, [_chip('Gurke')]);

      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Gurke')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final scale = tester
          .widget<Transform>(
            find
                .descendant(
                  of: find.byType(PressableScale),
                  matching: find.byType(Transform),
                )
                .first,
          )
          .transform
          .storage[0];
      expect(scale, closeTo(AvoMotion.pressedScale, 0.002));
      await gesture.up();
      await tester.pumpAndSettle();
    });

    testWidgets('drops chips that do not fit at 320 pt and keeps the order', (
      tester,
    ) async {
      await _pump(tester, [
        for (final l in _many) _chip(l),
      ], layout: const LayoutCase(width: 320, scale: 1));

      expect(tester.takeException(), isNull);
      final shown = [
        for (final l in _many)
          if (find.text(l).evaluate().isNotEmpty) l,
      ];
      expect(shown, isNotEmpty);
      expect(shown.length, lessThan(_many.length));
      expect(shown, _many.take(shown.length).toList(), reason: 'a prefix');

      // Every shown chip lies completely inside the row.
      final row = tester.getRect(find.byType(SuggestionChipRow));
      expect(row.width, 320 - 2 * AvoSpacing.screen);
      for (final l in shown) {
        final chip = tester.getRect(_surfaceOf(l));
        expect(chip.left, greaterThanOrEqualTo(row.left - 0.01));
        expect(chip.right, lessThanOrEqualTo(row.right + 0.01));
      }

      // A wider phone shows at least as many.
      await _pump(tester, [
        for (final l in _many) _chip(l),
      ], layout: const LayoutCase(width: 440, scale: 1));
      final wide = _many.where((l) => find.text(l).evaluate().isNotEmpty);
      expect(wide.length, greaterThanOrEqualTo(shown.length));
    });

    testWidgets('a lone chip that does not fit wraps at full width', (
      tester,
    ) async {
      const long = 'Laktosefreie Bio-Vollmilch aus der Region, 3,8 % Fett';
      await _pump(tester, [
        _chip(long, primary: true),
        _chip('Milch'),
      ], layout: const LayoutCase(width: 320, scale: 1));

      expect(tester.takeException(), isNull);
      expect(find.text(long), findsOneWidget);
      expect(find.text('Milch'), findsNothing);
      final row = tester.getRect(find.byType(SuggestionChipRow));
      expect(tester.getSize(_surfaceOf(long)).width, closeTo(row.width, 0.01));
      final line = AvoTypography.forFactor(1).lineHeightOf(AvoTextStyle.body);
      expect(tester.getSize(find.text(long)).height, greaterThan(line * 1.5));
      expect(tester.getSize(_surfaceOf(long)).height, greaterThan(line * 2));
      expect(tester.widget<Text>(find.text(long)).maxLines, 2);
      expectNoClippedText(tester);
    });

    testWidgets('the primary chip is tinted glass with on-tint content', (
      tester,
    ) async {
      await _pump(tester, [_chip('Gurke', primary: true), _chip('Saft')]);

      expect(tester.widget<GlassSurface>(_surfaceOf('Gurke')).tinted, isTrue);
      expect(tester.widget<GlassSurface>(_surfaceOf('Saft')).tinted, isFalse);
      expect(
        tester.widget<Text>(find.text('Gurke')).style!.color,
        AvoColors.light.onTint,
      );
      expect(
        tester.widget<Text>(find.text('Saft')).style!.color,
        AvoColors.light.label,
      );
      final glyph = find.descendant(
        of: _surfaceOf('Gurke'),
        matching: find.byType(AvoIcon),
      );
      expect(tester.widget<AvoIcon>(glyph).color, AvoColors.light.onTint);
    });

    testWidgets('badge sits on the top trailing corner, size unchanged', (
      tester,
    ) async {
      await _pump(tester, [_chip('Gurke', primary: true), _chip('Tee')]);
      final rowSize = tester.getSize(find.byType(SuggestionChipRow));
      final chipBefore = tester.getRect(_surfaceOf('Gurke'));
      final teeBefore = tester.getRect(_surfaceOf('Tee'));

      await _pump(tester, [
        _chip('Gurke', primary: true, badge: '0,79 €'),
        _chip('Tee'),
      ]);

      expect(find.text('0,79 €'), findsOneWidget);
      expect(tester.getSize(find.byType(SuggestionChipRow)), rowSize);
      final chip = tester.getRect(_surfaceOf('Gurke'));
      expect(chip, chipBefore);
      expect(tester.getRect(_surfaceOf('Tee')), teeBefore);

      final pill = tester.getRect(
        find
            .ancestor(
              of: find.text('0,79 €'),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      expect(pill.top, lessThan(chip.top), reason: 'pokes out at the top');
      expect(pill.bottom, greaterThan(chip.top), reason: 'overlaps the edge');
      expect(pill.right, greaterThan(chip.right), reason: 'trailing corner');
      final badgeText = tester.widget<Text>(find.text('0,79 €'));
      expect(badgeText.style!.color, AvoColors.light.tint);
      expect(badgeText.style!.fontFeatures, isNotEmpty, reason: 'tabular');
      expectNoClippedText(tester);
    });

    testWidgets('semantics: a named container of labelled buttons', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, [
        _chip('Gurke', primary: true, badge: '0,79 €', onLongPress: () {}),
        _chip('Ei'),
      ]);

      expect(find.bySemanticsLabel(_rowLabel), findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Gurke hinzufügen, 0,79 €')),
        isSemantics(
          label: 'Gurke hinzufügen, 0,79 €',
          isButton: true,
          hasTapAction: true,
          hasLongPressAction: true,
        ),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Ei hinzufügen')),
        isSemantics(
          isButton: true,
          hasTapAction: true,
          hasLongPressAction: false,
        ),
      );
      // The visible text is read once, through the button label.
      expect(find.bySemanticsLabel('Gurke'), findsNothing);
      expect(find.bySemanticsLabel('0,79 €'), findsNothing);
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });

    testWidgets('VoiceOver lists the long press as a named action', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final calls = <String>[];
      await _pump(tester, [
        SuggestionChipData(
          label: 'Gurke',
          semanticLabel: 'Gurke hinzufügen',
          onTap: () => calls.add('tap'),
          onLongPress: () => calls.add('long'),
          longPressLabel: 'Angebot zeigen',
        ),
        // A long press without a label: no named action.
        _chip('Tee', onLongPress: () {}),
        // A label without a long press: nothing to offer.
        SuggestionChipData(
          label: 'Ei',
          semanticLabel: 'Ei hinzufügen',
          onTap: () {},
          longPressLabel: 'Angebot zeigen',
        ),
      ]);

      List<String> actionsOf(String label) => [
        for (final id
            in tester
                    .getSemantics(find.bySemanticsLabel(label))
                    .getSemanticsData()
                    .customSemanticsActionIds ??
                const <int>[])
          CustomSemanticsAction.getAction(id)!.label!,
      ];
      expect(actionsOf('Gurke hinzufügen'), ['Angebot zeigen']);
      expect(actionsOf('Tee hinzufügen'), isEmpty);
      expect(actionsOf('Ei hinzufügen'), isEmpty);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Gurke hinzufügen')),
        isSemantics(hasTapAction: true, hasLongPressAction: true),
      );

      final node = tester.getSemantics(
        find.bySemanticsLabel('Gurke hinzufügen'),
      );
      node.owner!.performAction(
        node.id,
        SemanticsAction.customAction,
        CustomSemanticsAction.getIdentifier(
          const CustomSemanticsAction(label: 'Angebot zeigen'),
        ),
      );
      await tester.pumpAndSettle();
      expect(calls, ['long']);
      handle.dispose();
    });

    testWidgets('VoiceOver reads the spoken price instead of the badge', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, [
        SuggestionChipData(
          label: 'Milch',
          semanticLabel: 'Milch hinzufügen',
          onTap: () {},
          primary: true,
          badge: '0,99 €',
          semanticBadge: 'im Angebot 0,99 Euro',
        ),
      ]);
      expect(
        find.bySemanticsLabel('Milch hinzufügen, im Angebot 0,99 Euro'),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel(RegExp('0,99 €')), findsNothing);
      handle.dispose();
    });

    testWidgets('an empty list renders nothing', (tester) async {
      await _pump(tester, const []);

      expect(tester.getSize(find.byType(SuggestionChipRow)), Size.zero);
      expect(find.byType(GlassSurface), findsNothing);
    });

    testWidgets('typing keeps each slot; only a new slot fades in', (
      tester,
    ) async {
      await _pump(tester, [_chip('G', primary: true)]);
      final slot0 = tester.state(
        find.descendant(of: _slot(0), matching: find.byType(PressableScale)),
      );

      await _pump(tester, [_chip('Gu', primary: true)], settle: false);
      expect(
        tester.state(
          find.descendant(of: _slot(0), matching: find.byType(PressableScale)),
        ),
        same(slot0),
        reason: 'keyed by slot, not by text',
      );
      expect(_appearOpacity(tester, 0), 1);

      await _pump(tester, [
        _chip('Gur', primary: true),
        _chip('Gurke'),
      ], settle: false);
      expect(_appearOpacity(tester, 0), 1, reason: 'no re-appearance');
      expect(_appearOpacity(tester, 1), lessThan(1), reason: 'new slot');

      await tester.pumpAndSettle();
      expect(_appearOpacity(tester, 1), 1);
      final transforms = find.descendant(
        of: find.byType(SuggestionChipRow),
        matching: find.byType(Transform),
      );
      for (final e in transforms.evaluate()) {
        expect((e.widget as Transform).transform.storage[0], 1);
      }
    });

    testWidgets('Reduce Motion: new chips only fade', (tester) async {
      await _pump(
        tester,
        [_chip('Gurke', primary: true), _chip('Tee')],
        layout: const LayoutCase(width: 390, scale: 1, reduceMotion: true),
        settle: false,
      );
      await tester.pump(const Duration(milliseconds: 80));

      final opacity = _appearOpacity(tester, 0);
      expect(opacity, greaterThan(0));
      expect(opacity, lessThan(1));
      final transforms = find.descendant(
        of: find.byType(SuggestionChipRow),
        matching: find.byType(Transform),
      );
      for (final e in transforms.evaluate()) {
        expect((e.widget as Transform).transform.storage[0], 1);
      }
      await tester.pumpAndSettle();
      expect(_appearOpacity(tester, 0), 1);
    });

    testWidgets('Reduce Transparency: opaque surfaces', (tester) async {
      await _pump(tester, [
        _chip('Gurke', primary: true),
        _chip('Tee'),
      ], layout: const LayoutCase(width: 390, scale: 1, highContrast: true));

      ShapeDecoration decorationOf(String label) =>
          tester
                  .widget<DecoratedBox>(
                    find
                        .descendant(
                          of: _surfaceOf(label),
                          matching: find.byType(DecoratedBox),
                        )
                        .first,
                  )
                  .decoration
              as ShapeDecoration;
      expect(decorationOf('Gurke').color!.a, 1.0);
      expect(decorationOf('Tee').color!.a, 1.0);
    });

    testWidgets(
      'on iOS each chip is native glass, kept while typing',
      (tester) async {
        await _pump(tester, [_chip('G', primary: true), _chip('Gurke')]);
        expect(tester.takeException(), isNull);
        expect(find.byType(LiquidGlassContainer), findsNWidgets(2));
        final glass = tester.element(find.byType(LiquidGlassContainer).first);

        await _pump(tester, [_chip('Gu', primary: true), _chip('Gurke')]);
        expect(
          tester.element(find.byType(LiquidGlassContainer).first),
          same(glass),
        );
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );
  });

  layoutMatrix(
    'SuggestionChipRow',
    (context) => Padding(
      padding: const EdgeInsets.fromLTRB(
        AvoSpacing.screen,
        AvoSpacing.xxl,
        AvoSpacing.screen,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // While typing: the typed text with an offer, two completions.
          SuggestionChipRow(
            semanticLabel: _rowLabel,
            chips: [
              _chip(
                'Gurke',
                primary: true,
                badge: '0,79 €',
                onLongPress: () {},
              ),
              _chip('Gurkensalat'),
              _chip('Gurkenwasser'),
            ],
          ),
          const SizedBox(height: AvoSpacing.xxxl),
          // A typed text longer than the line.
          SuggestionChipRow(
            semanticLabel: _rowLabel,
            chips: [
              _chip(
                'Laktosefreie Bio-Vollmilch aus der Region, 3,8 % Fett',
                primary: true,
                badge: '1,29 €',
              ),
              _chip('Milch'),
            ],
          ),
          const SizedBox(height: AvoSpacing.xxxl),
          // Before the first letter: frequent items.
          SuggestionChipRow(
            semanticLabel: _rowLabel,
            chips: [for (final l in _many) _chip(l)],
          ),
        ],
      ),
    ),
    checkTapTargets: true,
  );
}
