import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/data/models/shopping_item_model.dart';
import 'package:shoply/presentation/screens/lists/widgets/shopping_mode_bars.dart';
import 'package:shoply/presentation/screens/lists/widgets/shopping_mode_view.dart';
import 'package:shoply/presentation/widgets/design/app_button.dart';
import 'package:shoply/presentation/widgets/design/item_row.dart';

import '../../layout/layout_matrix.dart';

// F1: the bottom of the shopping mode. The last row scrolls fully above the
// floating bar, the dimmed "Finish shopping" is solid and takes every tap on
// its shape (C1), and the computed bar height (toast clearance) matches the
// real bar, also in German.

final _at = DateTime(2026, 11, 27, 10, 42);

ShoppingItemModel _item(String name, {bool checked = false}) =>
    ShoppingItemModel(
      id: name,
      listId: 'l1',
      name: name,
      categoryId: 'dairy',
      quantity: 1,
      isChecked: checked,
      checkedAt: checked ? _at : null,
      createdAt: _at,
      updatedAt: _at,
    );

final _names = [
  'Milch',
  'Butter',
  'Joghurt',
  'Quark',
  'Sahne',
  'Käse',
  'Eier',
  'Kefir',
  'Schmand',
  'Ayran',
  'Feta',
  'Gouda',
];

Widget _view(
  List<ShoppingItemModel> items, {
  void Function(String id, bool checked)? onToggle,
}) => ProviderScope(
  child: SizedBox.expand(
    child: ShoppingModeView(
      listId: 'l1',
      title: 'Wocheneinkauf',
      items: items,
      onToggle: (item, checked) async => onToggle?.call(item.id, checked),
      onAdd: () {},
      onEdit: (_) {},
      onFinish: () async {},
      onClose: () {},
    ),
  ),
);

/// [child] in German (`context.tr` reads the locale).
Widget _german(Widget child) => Builder(
  builder: (context) => Localizations.override(
    context: context,
    locale: const Locale('de'),
    delegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    child: child,
  ),
);

Future<void> _pump(WidgetTester tester, LayoutCase c, Widget child) async {
  await loadLayoutFonts();
  tester.view.physicalSize = Size(c.width * 3, kLayoutHeight * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(layoutHarness(c, child));
  await tester.pump();
}

/// The real (floating) bar, not the invisible twin at the end of the list.
Finder _realBar() => find.byType(ShoppingBottomBar).hitTestable().first;

/// The finish capsule inside the real bar (the label one or the AX3 mark).
Finder _capsule() =>
    find.descendant(of: _realBar(), matching: find.byType(PressableScale)).last;

const _cases = [
  LayoutCase(width: 390, scale: 1),
  LayoutCase(width: 320, scale: 1),
  LayoutCase(width: 320, scale: 1.35),
  LayoutCase(width: 375, scale: 1.35, bold: true),
  LayoutCase(width: 390, scale: 2),
  LayoutCase(width: 440, scale: 2),
  LayoutCase(width: 320, scale: 3.1),
];

void main() {
  setUp(
    () =>
        SharedPreferences.setMockInitialValues({'show_article_images': false}),
  );

  group('scrolled to the end, the last row clears the bar', () {
    for (final c in _cases) {
      testWidgets('$c', (tester) async {
        await _pump(tester, c, _view([for (final n in _names) _item(n)]));
        final scrollable = tester.state<ScrollableState>(
          find.byType(Scrollable).first,
        );
        scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
        await tester.pumpAndSettle();
        final bar = tester.getRect(_realBar());
        final last = tester.getRect(
          find.ancestor(
            of: find.text(_names.last),
            matching: find.byType(ItemRow),
          ),
        );
        expect(last.bottom, lessThanOrEqualTo(bar.top));
      });
    }
  });

  group('nothing checked: "Finish shopping" is dimmed, solid, takes taps', () {
    for (final c in const [
      LayoutCase(width: 390, scale: 1),
      LayoutCase(width: 390, scale: 2),
      LayoutCase(width: 390, scale: 3.1),
    ]) {
      testWidgets('$c', (tester) async {
        final toggles = <String>[];
        await _pump(
          tester,
          c,
          _view([
            for (final n in _names) _item(n),
          ], onToggle: (id, checked) => toggles.add('$id:$checked')),
        );
        final bar = _realBar();
        // No partial opacity over the capsule: the glass stays glass.
        for (final o in tester.widgetList<Opacity>(
          find.descendant(of: bar, matching: find.byType(Opacity)),
        )) {
          expect(o.opacity, 1, reason: 'dimmed by opacity at $c');
        }
        final handle = tester.ensureSemantics();
        await tester.pump();
        final node = tester.getSemantics(
          find
              .descendant(
                of: bar,
                matching: find.bySemanticsLabel('Finish shopping'),
              )
              .first,
        );
        expect(
          node,
          isSemantics(isButton: true, hasEnabledState: true, isEnabled: false),
        );
        handle.dispose();
        if (c.scale < 2) {
          final label = tester.widget<Text>(
            find.descendant(of: bar, matching: find.text('Finish shopping')),
          );
          expect(label.style?.color, AvoColors.light.tertiaryLabel);
        }

        // C1: on the device the native glass lets touches through; the
        // capsule's own opaque tap area must cover its whole shape. Rows lie
        // behind it (the list is long), yet taps on the padding, away from
        // the label, check nothing off.
        final capsule = tester.getRect(_capsule());
        final points = [
          Offset(capsule.right - 30, capsule.top + 4),
          Offset(capsule.left + 30, capsule.bottom - 4),
          Offset(capsule.center.dx, capsule.top + 2),
        ];
        final barBox = tester.renderObject(bar);
        for (final p in points) {
          final result = HitTestResult();
          tester.binding.hitTestInView(result, p, tester.view.viewId);
          final opaque = result.path.where(
            (e) =>
                e.target is RenderPointerListener &&
                (e.target as RenderPointerListener).behavior ==
                    HitTestBehavior.opaque,
          );
          bool inBar(Object target) {
            RenderObject? o = target as RenderObject;
            while (o != null) {
              if (identical(o, barBox)) return true;
              o = o.parent;
            }
            return false;
          }

          expect(
            opaque.any((e) => inBar(e.target)),
            isTrue,
            reason: 'no opaque tap area of the bar at $p ($c)',
          );
          expect(
            result.path.any((e) => e.target is RenderParagraph),
            isFalse,
            reason: 'the point should lie beside the label ($c)',
          );
          await tester.tapAt(p);
          await tester.pump();
        }
        expect(toggles, isEmpty);
      });
    }
  });

  group('the bar keeps its height when "Finish shopping" turns on', () {
    for (final german in [false, true]) {
      for (final c in [
        ..._cases,
        if (german) const LayoutCase(width: 320, scale: 1.35, bold: true),
      ]) {
        testWidgets('$c${german ? ' de' : ''}', (tester) async {
          late double computed;
          Widget bar(VoidCallback? onFinish) {
            final child = Builder(
              builder: (context) {
                computed = ShoppingBottomBar.height(context);
                return Align(
                  alignment: Alignment.bottomCenter,
                  child: ShoppingBottomBar(onAdd: () {}, onFinish: onFinish),
                );
              },
            );
            return german ? _german(child) : child;
          }

          await _pump(tester, c, bar(null));
          final dimmed = tester.getSize(find.byType(ShoppingBottomBar)).height;
          expect(computed, closeTo(dimmed, 0.5), reason: 'dimmed at $c');
          await _pump(tester, c, bar(() {}));
          final active = tester.getSize(find.byType(ShoppingBottomBar)).height;
          expect(active, closeTo(dimmed, 0.5), reason: 'no jump at $c');
          expect(computed, closeTo(active, 0.5), reason: 'active at $c');
        });
      }
    }
  });

  layoutMatrix(
    'ShoppingModeView nothing checked (dimmed finish)',
    (context) => _view([for (final n in _names.take(4)) _item(n)]),
    cases: [
      const LayoutCase(width: 320, scale: 1),
      const LayoutCase(width: 320, scale: 1.35),
      const LayoutCase(width: 390, scale: 2),
      const LayoutCase(width: 320, scale: 3.1),
      const LayoutCase(width: 390, scale: 1, brightness: Brightness.dark),
      const LayoutCase(width: 390, scale: 1, highContrast: true),
      const LayoutCase(
        width: 320,
        scale: 3.1,
        bold: true,
        brightness: Brightness.dark,
      ),
    ],
  );
}
