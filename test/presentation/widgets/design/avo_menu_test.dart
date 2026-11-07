import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/avo_menu.dart';

import '../../../layout/layout_matrix.dart';

/// Records which entries were chosen.
class _Log {
  final List<String> chosen = [];

  List<AvoMenuItem> items({bool withSubmenu = true}) => [
    AvoMenuItem(
      label: 'Teilen',
      icon: const AvoIcon(AvoIcons.share),
      onSelected: () => chosen.add('share'),
    ),
    AvoMenuItem(
      label: 'Umbenennen',
      icon: const AvoIcon(AvoIcons.keyboard),
      onSelected: () => chosen.add('rename'),
    ),
    const AvoMenuItem.divider(),
    if (withSubmenu)
      AvoMenuItem(
        label: 'Sortieren',
        subtitle: 'Kategorie',
        children: [
          AvoMenuItem(
            label: 'Kategorie',
            checked: true,
            onSelected: () => chosen.add('category'),
          ),
          AvoMenuItem(label: 'Laden', onSelected: () => chosen.add('store')),
        ],
      ),
    AvoMenuItem(
      label: 'Liste löschen',
      icon: const AvoIcon(AvoIcons.trash),
      destructive: true,
      onSelected: () => chosen.add('delete'),
    ),
    const AvoMenuItem(
      label: 'Zettel importieren',
      subtitle: 'Braucht eine Verbindung',
    ),
  ];
}

/// Many long entries: more than an AX5 screen can hold.
List<AvoMenuItem> _manyItems(List<String> chosen) => [
  for (final label in [
    'Laktosefreie Bio-Vollmilch',
    'Vollkorn-Dinkelbrötchen',
    'Zettel importieren',
    'Reihenfolge im Markt',
    'Erledigte ausblenden',
  ])
    AvoMenuItem(label: label, onSelected: () => chosen.add(label)),
  const AvoMenuItem.divider(),
  for (final label in ['Teilen', 'Umbenennen', 'Farbe und Symbol'])
    AvoMenuItem(label: label, onSelected: () => chosen.add(label)),
  AvoMenuItem(
    label: 'Liste löschen',
    destructive: true,
    onSelected: () => chosen.add('delete'),
  ),
];

Future<void> _pump(
  WidgetTester tester,
  List<AvoMenuItem> items, {
  LayoutCase layout = const LayoutCase(width: 390, scale: 1),
  Alignment alignment = Alignment.topRight,
}) async {
  await loadLayoutFonts();
  tester.view.physicalSize = Size(layout.width * 3, kLayoutHeight * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    layoutHarness(
      layout,
      SafeArea(
        child: Align(
          alignment: alignment,
          child: Padding(
            padding: const EdgeInsets.all(AvoSpacing.screen),
            child: AvoMenuButton(
              items: items,
              semanticLabel: 'Mehr',
              child: const AvoIcon(AvoIcons.more),
            ),
          ),
        ),
      ),
    ),
  );
}

Finder get _button => find.byType(AvoMenuButton);

Future<void> _open(WidgetTester tester) async {
  await tester.tap(_button);
  await tester.pumpAndSettle();
}

Future<void> _dismiss(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await tester.pumpAndSettle();
}

/// The menu surface (its rounded decoration).
Rect _panel(WidgetTester tester) => tester.getRect(
  find
      .ancestor(
        of: find.byType(SingleChildScrollView),
        matching: find.byType(DecoratedBox),
      )
      .first,
);

void main() {
  group('AvoMenuButton', () {
    testWidgets('44 pt target, a labelled button with the entries as actions', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, _Log().items());

      expect(tester.getSize(_button).width, greaterThanOrEqualTo(44));
      expect(tester.getSize(_button).height, greaterThanOrEqualTo(44));
      expect(
        tester.getSemantics(_button),
        isSemantics(
          label: 'Mehr',
          isButton: true,
          hasTapAction: true,
          isEnabled: true,
          customActions: const [
            CustomSemanticsAction(label: 'Teilen'),
            CustomSemanticsAction(label: 'Umbenennen'),
            CustomSemanticsAction(label: 'Liste löschen'),
          ],
        ),
      );
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });

    testWidgets('a VoiceOver action runs the entry without opening the menu', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final log = _Log();
      await _pump(tester, log.items());
      final node = tester.getSemantics(_button);
      node.owner!.performAction(
        node.id,
        SemanticsAction.customAction,
        CustomSemanticsAction.getIdentifier(
          const CustomSemanticsAction(label: 'Teilen'),
        ),
      );
      await tester.pumpAndSettle();
      expect(log.chosen, ['share']);
      expect(find.text('Umbenennen'), findsNothing);
      handle.dispose();
    });

    testWidgets('pressed: shrinks on touch down', (tester) async {
      await _pump(tester, _Log().items());
      final gesture = await tester.startGesture(tester.getCenter(_button));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final transform = tester.widget<Transform>(
        find.descendant(of: _button, matching: find.byType(Transform)).first,
      );
      expect(
        transform.transform.storage[0],
        closeTo(AvoMotion.pressedScale, 0.002),
      );
      await gesture.up();
      await tester.pumpAndSettle();
      // Releasing opened the menu.
      expect(find.text('Teilen'), findsOneWidget);
    });

    testWidgets('disabled without any enabled entry', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, const [AvoMenuItem(label: 'Teilen')]);
      expect(
        tester.getSemantics(_button),
        isSemantics(isButton: true, hasEnabledState: true, isEnabled: false),
      );
      await tester.tap(_button);
      await tester.pumpAndSettle();
      expect(find.text('Teilen'), findsNothing);
      handle.dispose();
    });
  });

  group('showAvoMenu', () {
    testWidgets('opens with every entry as a VoiceOver button', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, _Log().items());
      expect(find.text('Teilen'), findsNothing);
      await _open(tester);

      for (final label in ['Teilen', 'Umbenennen', 'Liste löschen']) {
        expect(
          tester.getSemantics(find.text(label)),
          isSemantics(isButton: true, hasTapAction: true, isEnabled: true),
          reason: label,
        );
      }
      // Rows are at least 44 pt.
      for (final label in ['Teilen', 'Umbenennen', 'Sortieren']) {
        expect(
          tester.getSemantics(find.text(label)).rect.height,
          greaterThanOrEqualTo(AvoSizes.hitTarget),
        );
      }
      // Subtitle is read with its title.
      expect(
        tester.getSemantics(find.text('Sortieren')),
        isSemantics(label: 'Sortieren\nKategorie', isButton: true),
      );
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });

    testWidgets('choosing an entry closes the menu, then runs it once', (
      tester,
    ) async {
      final log = _Log();
      var menuGoneWhenRun = false;
      await _pump(tester, [
        AvoMenuItem(
          label: 'Teilen',
          onSelected: () {
            menuGoneWhenRun = !Navigator.of(
              tester.element(_button),
              rootNavigator: true,
            ).canPop();
            log.chosen.add('share');
          },
        ),
      ]);
      await _open(tester);
      await tester.tap(find.text('Teilen'));
      await tester.pumpAndSettle();

      expect(log.chosen, ['share']);
      expect(menuGoneWhenRun, isTrue);
      expect(find.text('Teilen'), findsNothing);
    });

    testWidgets('the future completes once the menu is gone', (tester) async {
      final log = _Log();
      await _pump(tester, log.items());
      var done = false;
      final context = tester.element(_button);
      showAvoMenu(
        context,
        anchor: tester.getRect(_button),
        items: log.items(),
      ).then((_) => done = true);
      await tester.pumpAndSettle();
      expect(done, isFalse);
      await tester.tap(find.text('Umbenennen'));
      await tester.pumpAndSettle();
      expect(done, isTrue);
      expect(log.chosen, ['rename']);
    });

    testWidgets('tapping outside closes it without choosing', (tester) async {
      final log = _Log();
      await _pump(tester, log.items());
      await _open(tester);
      await tester.tapAt(const Offset(20, 800));
      await tester.pumpAndSettle();
      expect(find.text('Teilen'), findsNothing);
      expect(log.chosen, isEmpty);
    });

    testWidgets('Escape closes it', (tester) async {
      final log = _Log();
      await _pump(tester, log.items());
      await _open(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Teilen'), findsNothing);
      expect(log.chosen, isEmpty);
    });

    testWidgets('the system back action closes it', (tester) async {
      await _pump(tester, _Log().items());
      await _open(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Teilen'), findsNothing);
    });

    testWidgets('a submenu opens in place with a back row', (tester) async {
      final handle = tester.ensureSemantics();
      final log = _Log();
      await _pump(tester, log.items());
      await _open(tester);
      await tester.tap(find.text('Sortieren'));
      await tester.pumpAndSettle();

      expect(find.text('Teilen'), findsNothing);
      expect(find.text('Laden'), findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Back to Sortieren')),
        isSemantics(isButton: true, hasTapAction: true),
      );
      expect(log.chosen, isEmpty);

      await tester.tap(find.bySemanticsLabel('Back to Sortieren'));
      await tester.pumpAndSettle();
      expect(find.text('Teilen'), findsOneWidget);
      expect(find.text('Laden'), findsNothing);

      await tester.tap(find.text('Sortieren'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Laden'));
      await tester.pumpAndSettle();
      expect(log.chosen, ['store']);
      expect(find.text('Laden'), findsNothing);
      handle.dispose();
    });

    testWidgets('a checked entry shows a check mark and reads selected', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, _Log().items());
      await _open(tester);
      await tester.tap(find.text('Sortieren'));
      await tester.pumpAndSettle();

      expect(
        tester.getSemantics(find.text('Kategorie')),
        isSemantics(isSelected: true, hasSelectedState: true, isButton: true),
      );
      expect(
        tester.getSemantics(find.text('Laden')),
        isSemantics(isSelected: false, hasSelectedState: true),
      );
      final checks = tester.widgetList<AvoIcon>(
        find.byWidgetPredicate(
          (w) => w is AvoIcon && identical(w.icon, AvoIcons.check),
        ),
      );
      expect(checks, hasLength(1));
      // The check column also indents the unchecked entry.
      expect(
        tester.getTopLeft(find.text('Laden')).dx,
        tester.getTopLeft(find.text('Kategorie')).dx,
      );
      handle.dispose();
    });

    testWidgets('destructive entries go last, in red', (tester) async {
      final colors = AvoColors.light;
      await _pump(tester, [
        AvoMenuItem(
          label: 'Liste löschen',
          destructive: true,
          onSelected: () {},
        ),
        AvoMenuItem(label: 'Teilen', onSelected: () {}),
        AvoMenuItem(label: 'Umbenennen', onSelected: () {}),
      ]);
      await _open(tester);
      final delete = tester.getTopLeft(find.text('Liste löschen')).dy;
      expect(delete, greaterThan(tester.getTopLeft(find.text('Teilen')).dy));
      expect(
        delete,
        greaterThan(tester.getTopLeft(find.text('Umbenennen')).dy),
      );
      final text = tester.widget<Text>(find.text('Liste löschen'));
      expect(text.style!.color, colors.destructive);
      // An 8 pt band separates the destructive group.
      expect(
        find.byWidgetPredicate((w) => w is SizedBox && w.height == 8),
        findsOneWidget,
      );
    });

    testWidgets('a disabled entry is dimmed and does nothing', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, _Log().items());
      await _open(tester);
      expect(
        tester.getSemantics(find.text('Zettel importieren')),
        isSemantics(isButton: true, hasEnabledState: true, isEnabled: false),
      );
      await tester.tap(find.text('Zettel importieren'));
      await tester.pumpAndSettle();
      // Still open.
      expect(find.text('Teilen'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('opens below a top anchor and above a bottom anchor', (
      tester,
    ) async {
      await _pump(tester, _Log().items());
      await _open(tester);
      final top = tester.getRect(_button);
      expect(_panel(tester).top, greaterThan(top.bottom));
      // Aligned to the trailing edge of a button on the right.
      expect(_panel(tester).right, closeTo(top.right, 0.5));
      await _dismiss(tester);

      await _pump(tester, _Log().items(), alignment: Alignment.bottomLeft);
      await _open(tester);
      final bottom = tester.getRect(_button);
      expect(_panel(tester).bottom, lessThan(bottom.top));
      expect(_panel(tester).left, closeTo(bottom.left, 0.5));
    });

    testWidgets('width: at least 250, at most min(320, screen - 32)', (
      tester,
    ) async {
      await _pump(tester, [AvoMenuItem(label: 'Eier', onSelected: () {})]);
      await _open(tester);
      expect(_panel(tester).width, 250);
      await _dismiss(tester);

      final long = [
        AvoMenuItem(
          label: 'Laktosefreie Bio-Vollmilch für den Kaffee am Morgen',
          onSelected: () {},
        ),
      ];
      await _pump(tester, long);
      await _open(tester);
      expect(_panel(tester).width, 320);
      await _dismiss(tester);

      await _pump(tester, long, layout: const LayoutCase(width: 320, scale: 1));
      await _open(tester);
      expect(_panel(tester).width, 320 - 32);
      expectNoClippedText(tester);
    });

    testWidgets('grows out of the anchor on a spring', (tester) async {
      await _pump(tester, _Log().items());
      await tester.tap(_button);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 32));
      final early = _panel(tester);
      await tester.pumpAndSettle();
      final settled = _panel(tester);
      expect(early.width, lessThan(settled.width));
      expect(early.width, greaterThanOrEqualTo(settled.width * 0.6 - 0.5));
      // Scaled towards the anchor's corner (top right), not the centre.
      expect(early.top, closeTo(settled.top, settled.height * 0.05));
      expect(early.right, closeTo(settled.right, settled.width * 0.05));
    });

    testWidgets('closing mid-way starts from where it is (interruptible)', (
      tester,
    ) async {
      await _pump(tester, _Log().items());
      await tester.tap(_button);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      final midway = _panel(tester).width;
      await tester.tapAt(const Offset(20, 800));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final settledWidth = 250.0;
      expect(_panel(tester).width, lessThan(settledWidth - 1));
      expect(_panel(tester).width, closeTo(midway, 25));
      await tester.pumpAndSettle();
      expect(find.text('Teilen'), findsNothing);
    });

    testWidgets('Reduce Motion: no scaling, only a fade', (tester) async {
      await _pump(
        tester,
        _Log().items(),
        layout: const LayoutCase(width: 390, scale: 1, reduceMotion: true),
      );
      await tester.tap(_button);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final early = _panel(tester);
      final opacity = tester.layers.whereType<OpacityLayer>().last.alpha!;
      expect(opacity, lessThan(255));
      await tester.pumpAndSettle();
      expect(_panel(tester), early);
    });

    testWidgets('fits at 320 pt and AX5: inside the screen and scrolls', (
      tester,
    ) async {
      final chosen = <String>[];
      await _pump(
        tester,
        _manyItems(chosen),
        layout: const LayoutCase(width: 320, scale: 3.1, bold: true),
      );
      await _open(tester);
      expect(tester.takeException(), isNull);
      expectNoClippedText(tester);

      final panel = _panel(tester);
      expect(panel.left, greaterThanOrEqualTo(AvoSpacing.screen - 0.5));
      expect(panel.right, lessThanOrEqualTo(320 - AvoSpacing.screen + 0.5));
      expect(panel.top, greaterThanOrEqualTo(47));
      expect(panel.bottom, lessThanOrEqualTo(kLayoutHeight - 34));

      final scrollable = tester.state<ScrollableState>(
        find.descendant(
          of: find.byType(SingleChildScrollView),
          matching: find.byType(Scrollable),
        ),
      );
      expect(scrollable.position.maxScrollExtent, greaterThan(0));

      // The last entry can be scrolled to and chosen.
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -3000),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Liste löschen'));
      await tester.pumpAndSettle();
      expect(chosen, ['delete']);
    });

    testWidgets('icons are dropped at accessibility sizes', (tester) async {
      await _pump(
        tester,
        _Log().items(),
        layout: const LayoutCase(width: 390, scale: 2.0),
      );
      await _open(tester);
      expect(
        find.byWidgetPredicate(
          (w) => w is AvoIcon && identical(w.icon, AvoIcons.share),
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('dark mode uses the raised surface', (tester) async {
      await _pump(
        tester,
        _Log().items(),
        layout: const LayoutCase(
          width: 390,
          scale: 1,
          brightness: Brightness.dark,
        ),
      );
      await _open(tester);
      final box = tester.widget<DecoratedBox>(
        find
            .ancestor(
              of: find.byType(SingleChildScrollView),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      expect(
        (box.decoration as ShapeDecoration).color,
        AvoColors.dark.surfaceRaised,
      );
    });
  });

  layoutMatrix(
    'AvoMenuButton',
    (context) => Padding(
      padding: const EdgeInsets.all(AvoSpacing.screen),
      child: AvoMenuButton(
        items: _Log().items(),
        semanticLabel: 'Mehr',
        child: const AvoIcon(AvoIcons.more),
      ),
    ),
    checkTapTargets: true,
  );

  layoutMatrix(
    'showAvoMenu (open)',
    (context) => Padding(
      padding: const EdgeInsets.all(AvoSpacing.screen),
      child: AvoMenuButton(
        items: _manyItems([]),
        semanticLabel: 'Mehr',
        child: const AvoIcon(AvoIcons.more),
      ),
    ),
    checkTapTargets: true,
    afterPump: (tester) async {
      await tester.tap(find.byType(AvoMenuButton));
      await tester.pumpAndSettle();
      expect(find.text('Liste löschen'), findsOneWidget);
    },
  );
}
