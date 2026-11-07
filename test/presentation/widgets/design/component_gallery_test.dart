import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/presentation/widgets/design/add_item_accessory.dart';
import 'package:shoply/presentation/widgets/design/app_button.dart';
import 'package:shoply/presentation/widgets/design/app_tab_bar.dart';
import 'package:shoply/presentation/widgets/design/avatar.dart';
import 'package:shoply/presentation/widgets/design/avo_figure.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/avo_menu.dart';
import 'package:shoply/presentation/widgets/design/check_circle.dart';
import 'package:shoply/presentation/widgets/design/empty_state.dart';
import 'package:shoply/presentation/widgets/design/filter_chip.dart';
import 'package:shoply/presentation/widgets/design/full_screen_editor.dart';
import 'package:shoply/presentation/widgets/design/gallery/component_gallery.dart';
import 'package:shoply/presentation/widgets/design/glass_icon_button.dart';
import 'package:shoply/presentation/widgets/design/glass_surface.dart';
import 'package:shoply/presentation/widgets/design/glass_toolbar.dart';
import 'package:shoply/presentation/widgets/design/hint_row.dart';
import 'package:shoply/presentation/widgets/design/inset_section.dart';
import 'package:shoply/presentation/widgets/design/item_row.dart';
import 'package:shoply/presentation/widgets/design/list_card.dart';
import 'package:shoply/presentation/widgets/design/pro_badge.dart';
import 'package:shoply/presentation/widgets/design/progress.dart';
import 'package:shoply/presentation/widgets/design/quick_add_tile.dart';
import 'package:shoply/presentation/widgets/design/recipe_card.dart';
import 'package:shoply/presentation/widgets/design/rolling_number.dart';
import 'package:shoply/presentation/widgets/design/search_field.dart';
import 'package:shoply/presentation/widgets/design/segmented_control.dart';
import 'package:shoply/presentation/widgets/design/settings_rows.dart';
import 'package:shoply/presentation/widgets/design/skeleton.dart';
import 'package:shoply/presentation/widgets/design/status_row.dart';
import 'package:shoply/presentation/widgets/design/value_stepper.dart';

import '../../../layout/layout_matrix.dart';

const _settle = Duration(milliseconds: 600);

/// Pumps the gallery like a route body (bounded: it scrolls by itself) or in
/// an unbounded scroll view (every section laid out at once).
Future<void> _pump(
  WidgetTester tester, {
  LayoutCase layout = const LayoutCase(width: 390, scale: 1),
  bool unbounded = false,
}) async {
  await loadLayoutFonts();
  tester.view.physicalSize = Size(layout.width * 3, kLayoutHeight * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    layoutHarness(
      layout,
      unbounded
          ? const SingleChildScrollView(child: ComponentGallery())
          : const ComponentGallery(),
    ),
  );
  await tester.pump(_settle);
}

/// An element in the content below the switches (the icon section).
Element _content(WidgetTester tester) =>
    tester.element(find.byType(InsetSection).first);

/// An element in the header, next to the switches.
Element _header(WidgetTester tester) =>
    tester.element(find.text('Erscheinungsbild'));

/// A segment label inside the gallery's switches.
Finder _segment(String label) => find.descendant(
  of: find.byWidgetPredicate((w) => w is AppSegmentedControl),
  matching: find.text(label),
);

Future<void> _tapSegment(WidgetTester tester, String label) async {
  await tester.tap(_segment(label).first);
  await tester.pump(_settle);
}

/// Lets a pushed route or overlay build (its first frame is laid out
/// offstage) and finish its entrance.
Future<void> _settleRoute(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(_settle);
  await tester.pump(_settle);
}

/// Scrolls to [finder] and taps it.
Future<void> _scrollAndTap(WidgetTester tester, Finder finder) async {
  await _scrollTo(tester, finder);
  await tester.tap(finder);
  await _settleRoute(tester);
}

double _scale(Element element) => MediaQuery.textScalerOf(element).scale(10);

/// Scrolls the gallery's own scroll view until [finder] is on screen.
Future<void> _scrollTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    300,
    scrollable: find.byType(Scrollable).first,
    maxScrolls: 200,
  );
  await tester.pump(_settle);
}

void main() {
  group('switches', () {
    testWidgets('start from the device: system look, its text size and '
        'contrast', (tester) async {
      await _pump(
        tester,
        layout: const LayoutCase(
          width: 390,
          scale: 3.1,
          brightness: Brightness.dark,
          highContrast: true,
        ),
        unbounded: true,
      );
      final content = _content(tester);
      expect(_scale(content), closeTo(31, 0.01));
      expect(MediaQuery.highContrastOf(content), isTrue);
      expect(AvoColors.of(content), same(AvoColors.darkHighContrast));
    });

    testWidgets('default device: light, text size 1.0, no contrast', (
      tester,
    ) async {
      await _pump(tester);
      final content = _content(tester);
      expect(_scale(content), 10);
      expect(MediaQuery.highContrastOf(content), isFalse);
      expect(AvoDesignScope.reduceTransparencyOf(content), isFalse);
      expect(AvoColors.of(content), same(AvoColors.light));
      expect(Theme.of(content).brightness, Brightness.light);
    });

    testWidgets('appearance switches the content, not the header', (
      tester,
    ) async {
      await _pump(tester);

      await _tapSegment(tester, 'Dunkel');
      expect(AvoColors.of(_content(tester)), same(AvoColors.dark));
      expect(Theme.of(_content(tester)).brightness, Brightness.dark);
      expect(
        CupertinoTheme.brightnessOf(_content(tester)),
        Brightness.dark,
        reason: 'Cupertino widgets (switch, dialog) follow too',
      );
      expect(
        MediaQuery.platformBrightnessOf(_content(tester)),
        Brightness.dark,
      );
      expect(AvoColors.of(_header(tester)), same(AvoColors.light));

      await _tapSegment(tester, 'Hell');
      expect(AvoColors.of(_content(tester)), same(AvoColors.light));

      await _tapSegment(tester, 'System');
      expect(AvoColors.of(_content(tester)), same(AvoColors.light));
    });

    testWidgets('text size scales the content, not the header', (tester) async {
      await _pump(tester);
      const expected = {
        'xxxL': 13.5,
        'AX3': 23.5,
        'AX5': 31.0,
        'Standard': 10.0,
      };
      for (final entry in expected.entries) {
        await _tapSegment(tester, entry.key);
        expect(
          _scale(_content(tester)),
          closeTo(entry.value, 0.01),
          reason: entry.key,
        );
        expect(_scale(_header(tester)), 10, reason: entry.key);
        expect(tester.takeException(), isNull, reason: entry.key);
      }
      await _tapSegment(tester, 'AX5');
      expect(
        AvoTypography.of(_content(tester)).category,
        ContentSizeCategory.ax5,
      );
      expect(_content(tester).isAccessibilityText, isTrue);
    });

    testWidgets('contrast turns on Increase Contrast and Reduce '
        'Transparency below it', (tester) async {
      await _pump(tester);

      await _tapSegment(tester, 'An');
      final content = _content(tester);
      expect(MediaQuery.highContrastOf(content), isTrue);
      expect(AvoDesignScope.reduceTransparencyOf(content), isTrue);
      expect(content.reduceTransparency, isTrue);
      expect(AvoColors.of(content), same(AvoColors.lightHighContrast));
      expect(MediaQuery.highContrastOf(_header(tester)), isFalse);
      expect(AvoDesignScope.reduceTransparencyOf(_header(tester)), isFalse);

      await _tapSegment(tester, 'Dunkel');
      expect(AvoColors.of(_content(tester)), same(AvoColors.darkHighContrast));

      await _tapSegment(tester, 'Aus');
      expect(MediaQuery.highContrastOf(_content(tester)), isFalse);
      expect(AvoDesignScope.reduceTransparencyOf(_content(tester)), isFalse);
      expect(AvoColors.of(_content(tester)), same(AvoColors.dark));
    });

    testWidgets('a selection keeps the state of the examples', (tester) async {
      await _pump(tester, unbounded: true);
      final stepper = find.byWidgetPredicate(
        (w) => w is ValueStepper && w.semanticLabel == 'Menge',
      );
      await tester.ensureVisible(stepper);
      await tester.tap(find.bySemanticsLabel('Increase').first);
      await tester.pump(_settle);
      expect(tester.widget<ValueStepper>(stepper).value, 3);

      await tester.ensureVisible(_segment('AX3'));
      await _tapSegment(tester, 'AX3');
      expect(tester.widget<ValueStepper>(stepper).value, 3);
    });
  });

  group('header', () {
    testWidgets('title is a header, switches are labelled and selected', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester);

      expect(
        tester.getSemantics(find.text('Komponenten')),
        isSemantics(label: 'Komponenten', isHeader: true),
      );
      for (final label in ['Erscheinungsbild', 'Textgröße']) {
        expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
      }
      expect(find.bySemanticsLabel('Kontrast erhöhen'), findsOneWidget);
      expect(
        tester.getSemantics(_segment('System')),
        isSemantics(
          label: 'System',
          isButton: true,
          isSelected: true,
          isInMutuallyExclusiveGroup: true,
        ),
      );
      expect(
        tester.getSemantics(_segment('Dunkel')),
        isSemantics(label: 'Dunkel', isButton: true, isSelected: false),
      );

      await _tapSegment(tester, 'Dunkel');
      expect(
        tester.getSemantics(_segment('Dunkel')),
        isSemantics(isSelected: true),
      );
      expect(
        tester.getSemantics(_segment('System')),
        isSemantics(isSelected: false),
      );
      semantics.dispose();
    });

    testWidgets('every tap target on screen is at least 44 pt and labelled', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester);
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semantics.dispose();
    });

    testWidgets('switch segments have a 44 pt hit height', (tester) async {
      await _pump(tester);
      for (final label in ['Hell', 'Standard', 'AX5', 'An']) {
        final segment = find.ancestor(
          of: _segment(label),
          matching: find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.label == label,
          ),
        );
        expect(
          tester.getSize(segment.first).height,
          greaterThanOrEqualTo(AvoSizes.hitTarget),
          reason: label,
        );
      }
    });

    testWidgets('no back button as the first route', (tester) async {
      await _pump(tester);
      expect(find.text('Back'), findsNothing);
    });

    testWidgets('back button when pushed, and it pops', (tester) async {
      await loadLayoutFonts();
      const layout = LayoutCase(width: 390, scale: 1);
      tester.view.physicalSize = Size(layout.width * 3, kLayoutHeight * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        layoutHarness(
          layout,
          Builder(
            builder: (context) => Center(
              child: AppButton.plain(
                label: 'Galerie öffnen',
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const ComponentGallery(),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Galerie öffnen'));
      await _settleRoute(tester);
      expect(find.byType(ComponentGallery), findsOneWidget);
      expect(find.text('Back'), findsOneWidget);

      await tester.tap(find.text('Back'));
      await _settleRoute(tester);
      expect(find.byType(ComponentGallery), findsNothing);
    });
  });

  group('content', () {
    testWidgets('shows every component of the library', (tester) async {
      await _pump(tester, unbounded: true);
      final components = <String, bool Function(Widget)>{
        'AvoIcon': (w) => w is AvoIcon,
        'AppButton': (w) => w is AppButton,
        'PressableScale': (w) => w is PressableScale,
        'GlassSurface': (w) => w is GlassSurface,
        'ContentGlass': (w) => w is ContentGlass,
        'GlassIconButton': (w) => w is GlassIconButton,
        'GlassButtonGroup': (w) => w is GlassButtonGroup,
        'GlassToolbar': (w) => w is GlassToolbar,
        'ScrollEdgeFade': (w) => w is ScrollEdgeFade,
        'AppTabBar': (w) => w is AppTabBar,
        'CheckCircle': (w) => w is CheckCircle,
        'RollingNumber': (w) => w is RollingNumber,
        'ValueStepper': (w) => w is ValueStepper,
        'AppSegmentedControl': (w) => w is AppSegmentedControl,
        'AppFilterChip': (w) => w is AppFilterChip,
        'ChipRow': (w) => w is ChipRow,
        'ProgressLine': (w) => w is ProgressLine,
        'ProgressRing': (w) => w is ProgressRing,
        'AvoSearchField': (w) => w is AvoSearchField,
        'SectionCaps': (w) => w is SectionCaps,
        'InsetSection': (w) => w is InsetSection,
        'NavRow': (w) => w is NavRow,
        'ToggleRow': (w) => w is ToggleRow,
        'ValueRow': (w) => w is ValueRow,
        'DestructiveRow': (w) => w is DestructiveRow,
        'HintRow': (w) => w is HintRow,
        'StatusRow': (w) => w is StatusRow,
        'AvoFigure': (w) => w is AvoFigure,
        'EmptyState': (w) => w is EmptyState,
        'SkeletonSection': (w) => w is SkeletonSection,
        'ProBadge': (w) => w is ProBadge,
        'ItemRow': (w) => w is ItemRow,
        'ItemThumb': (w) => w is ItemThumb,
        'ListCard': (w) => w is ListCard,
        'ListRow': (w) => w is ListRow,
        'Avatar': (w) => w is Avatar,
        'AvatarStack': (w) => w is AvatarStack,
        'PresenceDot': (w) => w is PresenceDot,
        'QuickAddTile': (w) => w is QuickAddTile,
        'QuickAddStrip': (w) => w is QuickAddStrip,
        'RecipeCard': (w) => w is RecipeCard,
        'GlassInfoPanel': (w) => w is GlassInfoPanel,
        'RecipeHeroCard': (w) => w is RecipeHeroCard,
        'AddItemAccessory': (w) => w is AddItemAccessory,
        'AvoMenuButton': (w) => w is AvoMenuButton,
      };
      for (final entry in components.entries) {
        expect(
          find.byWidgetPredicate(entry.value),
          findsWidgets,
          reason: entry.key,
        );
      }
      for (final style in RecipeCardStyle.values) {
        expect(
          find.byWidgetPredicate((w) => w is RecipeCard && w.style == style),
          findsWidgets,
          reason: '$style',
        );
      }
      for (final kind in StatusKind.values) {
        expect(
          find.byWidgetPredicate((w) => w is StatusRow && w.kind == kind),
          findsOneWidget,
          reason: '$kind',
        );
      }
      for (final state in ItemRowState.values) {
        if (state == ItemRowState.changedByOther) continue; // on demand
        expect(
          find.byWidgetPredicate((w) => w is ItemRow && w.state == state),
          findsWidgets,
          reason: '$state',
        );
      }
      for (final pose in AvoPose.values) {
        expect(
          find.byWidgetPredicate((w) => w is AvoFigure && w.pose == pose),
          findsWidgets,
          reason: '$pose',
        );
      }
    });

    testWidgets('icon grid names every icon and shows filled variants', (
      tester,
    ) async {
      await _pump(tester, unbounded: true);
      for (final entry in AvoIcons.all.entries) {
        expect(find.text(entry.key), findsWidgets, reason: entry.key);
        final filled = find.byWidgetPredicate(
          (w) => w is AvoIcon && w.icon == entry.value && w.filled,
        );
        expect(
          filled,
          entry.value.hasFilledVariant ? findsWidgets : findsNothing,
          reason: entry.key,
        );
      }
    });

    testWidgets('button states: pressed, disabled and working', (tester) async {
      await _pump(tester, unbounded: true);
      final disabled = find.byWidgetPredicate(
        (w) => w is AppButton && w.label == 'Speichern' && w.onPressed == null,
      );
      expect(disabled, findsOneWidget);
      final working = find.byWidgetPredicate(
        (w) => w is AppButton && w.label == 'Speichern' && w.working,
      );
      expect(working, findsOneWidget);

      await tester.ensureVisible(find.text('Arbeitet-Zustand'));
      await tester.tap(find.text('Arbeitet-Zustand'));
      await tester.pump(_settle);
      expect(working, findsNothing);
    });

    testWidgets('the quantity stepper fits up to its maximum at 320 pt AX5', (
      tester,
    ) async {
      await _pump(
        tester,
        layout: const LayoutCase(width: 320, scale: 3.1, bold: true),
        unbounded: true,
      );
      final stepper = find.byWidgetPredicate(
        (w) => w is ValueStepper && w.semanticLabel == 'Menge',
      );
      final plus = find.descendant(
        of: stepper,
        matching: find.bySemanticsLabel('Increase'),
      );
      await tester.ensureVisible(stepper);
      for (var i = 0; i < 12; i++) {
        await tester.tap(plus.first);
        await tester.pump(_settle);
      }
      expect(tester.widget<ValueStepper>(stepper).value, 12);
      expect(tester.takeException(), isNull);
      expectNoClippedText(tester);
    });

    testWidgets('the check circle shows Lena on demand', (tester) async {
      await _pump(tester, unbounded: true);
      // The first one is the check circle demo, the second sits in a row.
      final bananas = find
          .byWidgetPredicate((w) => w is CheckCircle && w.itemName == 'Bananen')
          .first;
      expect(tester.widget<CheckCircle>(bananas).state, isNull);

      await tester.ensureVisible(find.text('Lena hakt ab'));
      await tester.tap(find.text('Lena hakt ab'));
      await tester.pump(_settle);
      final circle = tester.widget<CheckCircle>(bananas);
      expect(circle.state, CheckState.doneByOther);
      expect(circle.checked, isTrue);
      await tester.pump(const Duration(seconds: 3));
    });
  });

  group('scrolling', () {
    for (final layout in const [
      LayoutCase(width: 390, scale: 1),
      LayoutCase(width: 320, scale: 3.1, bold: true),
    ]) {
      testWidgets('scrolls to the end by itself at $layout', (tester) async {
        await _pump(tester, layout: layout);
        await _scrollTo(tester, find.text('Zuletzt gewählt'));
        expect(tester.takeException(), isNull);
        expectNoClippedText(tester);
        expect(find.byType(ComponentGallery), findsOneWidget);
      });
    }
  });

  group('overlays', () {
    testWidgets('confirm dialog reports its result', (tester) async {
      await _pump(tester);
      await _scrollAndTap(tester, find.text('Bestätigungsdialog'));
      expect(find.byType(CupertinoAlertDialog), findsOneWidget);
      expect(find.text('Liste löschen?'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await _settleRoute(tester);
      expect(find.byType(CupertinoAlertDialog), findsNothing);
      expect(find.text('Abgebrochen'), findsOneWidget);
    });

    testWidgets('module alert reports "Nicht jetzt"', (tester) async {
      await _pump(tester);
      await _scrollAndTap(tester, find.text('Modul ausgeschaltet'));
      expect(find.text('Not now'), findsOneWidget);

      await tester.tap(find.text('Not now'));
      await _settleRoute(tester);
      expect(find.text('Nicht jetzt'), findsOneWidget);
    });

    testWidgets('success moment shows and leaves by itself', (tester) async {
      await _pump(tester);
      await _scrollAndTap(tester, find.text('Erfolgsmoment'));
      expect(find.text('Einkauf gespeichert'), findsOneWidget);

      await tester.pump(const Duration(seconds: 2));
      await _settleRoute(tester);
      expect(find.text('Einkauf gespeichert'), findsNothing);
    });

    testWidgets('undo toast shows with its action and hides again', (
      tester,
    ) async {
      await _pump(tester);
      await _scrollAndTap(tester, find.text('Rückgängig-Hinweis'));
      expect(find.text('„Hafermilch“ gelöscht'), findsOneWidget);
      expect(find.text('Undo'), findsOneWidget);

      await tester.pump(const Duration(seconds: 4));
      await _settleRoute(tester);
      expect(find.text('„Hafermilch“ gelöscht'), findsNothing);
    });

    testWidgets('menu button opens the menu and reports the choice', (
      tester,
    ) async {
      await _pump(tester);
      final more = find.byWidgetPredicate(
        (w) => w is AvoMenuButton && w.semanticLabel == 'More',
      );
      await _scrollAndTap(tester, more);
      expect(find.text('Anheften'), findsOneWidget);
      expect(find.text('Liste löschen'), findsOneWidget);

      await tester.tap(find.text('Anheften'));
      await _settleRoute(tester);
      expect(find.text('Liste löschen'), findsNothing);
      expect(find.text('Anheften'), findsOneWidget, reason: 'last choice');
    });

    testWidgets('full-screen editor opens with the gallery settings and asks '
        'before discarding', (tester) async {
      await _pump(tester);
      await _tapSegment(tester, 'Dunkel');
      await _scrollAndTap(tester, find.text('Artikel bearbeiten'));

      final editor = find.byType(FullScreenEditor);
      expect(editor, findsOneWidget);
      expect(AvoColors.of(tester.element(editor)), same(AvoColors.dark));

      final increase = find.descendant(
        of: editor,
        matching: find.bySemanticsLabel('Increase'),
      );
      await tester.tap(increase.first);
      await tester.pump(_settle);
      await tester.tap(find.bySemanticsLabel('Close').first);
      await _settleRoute(tester);
      expect(find.byType(CupertinoAlertDialog), findsOneWidget);
      expect(find.text('Discard changes?'), findsOneWidget);

      await tester.tap(find.text('Discard'));
      await _settleRoute(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(FullScreenEditor), findsNothing);
    });
  });

  layoutMatrix(
    'ComponentGallery',
    (context) => const ComponentGallery(),
    scrollable: true,
    cases: const [
      LayoutCase(width: 390, scale: 1.0),
      LayoutCase(width: 320, scale: 3.1),
    ],
  );

  // Rule: every public component passes all standard cases as well.
  layoutMatrix(
    'ComponentGallery, all standard cases',
    (context) => const ComponentGallery(),
    scrollable: true,
  );
}
