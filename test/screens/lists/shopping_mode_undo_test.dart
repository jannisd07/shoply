import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/data/models/shopping_item_model.dart';
import 'package:shoply/presentation/screens/lists/widgets/shopping_mode_bars.dart';
import 'package:shoply/presentation/screens/lists/widgets/shopping_mode_view.dart';
import 'package:shoply/presentation/widgets/design/undo_toast.dart';

import '../../layout/layout_matrix.dart';

// F1 P1: "Undo" in the toast of the shopping mode must put the item back and
// never check off the row that lies under the toast.

final _at = DateTime(2026, 11, 27, 10, 42);

ShoppingItemModel _item(String name) => ShoppingItemModel(
  id: name,
  listId: 'l1',
  name: name,
  categoryId: 'dairy',
  quantity: 1,
  createdAt: _at,
  updatedAt: _at,
);

/// Enough rows that some lie under the toast.
final _dairy = [
  for (final n in [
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
  ])
    _item(n),
];

class _Host extends StatefulWidget {
  const _Host({required this.items});

  final List<ShoppingItemModel> items;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  late List<ShoppingItemModel> items = widget.items;
  final saved = <String>[];

  Iterable<String> get checked =>
      items.where((i) => i.isChecked).map((i) => i.id);

  @override
  Widget build(BuildContext context) => ShoppingModeView(
    listId: 'l1',
    title: 'Wocheneinkauf',
    items: items,
    onToggle: (item, value) async {
      saved.add('${item.id}:$value');
      setState(() {
        items = [
          for (final i in items)
            i.id == item.id ? i.copyWith(isChecked: value, checkedAt: _at) : i,
        ];
      });
    },
    onAdd: () {},
    onEdit: (_) {},
    onFinish: () async {},
    onClose: () {},
  );
}

Future<_HostState> _pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      child: layoutHarness(
        const LayoutCase(width: 390, scale: 1),
        AvoToastHost(child: _Host(items: _dairy)),
      ),
    ),
  );
  await tester.pump();
  return tester.state<_HostState>(find.byType(_Host));
}

/// Checks off Milch and returns where "Undo" sits once the toast rests.
Future<Offset> _checkMilch(WidgetTester tester) async {
  await tester.tap(find.text('Milch'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  return tester.getCenter(find.text('Undo'));
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 11));
  await tester.pumpAndSettle();
}

void main() {
  setUp(
    () =>
        SharedPreferences.setMockInitialValues({'show_article_images': false}),
  );

  // While the row still stands in its aisle, after it moved into the cart,
  // shortly before the time runs out, and while the toast is leaving.
  for (final wait in const [
    Duration.zero,
    Duration(milliseconds: 600),
    Duration(milliseconds: 1500),
    Duration(milliseconds: 3500),
  ]) {
    testWidgets('Undo after ${wait.inMilliseconds + 300} ms: Milch is back, '
        'nothing else checked', (tester) async {
      final host = await _pump(tester);
      final undo = await _checkMilch(tester);
      await tester.pump(wait);
      expect(find.text('Undo'), findsOneWidget);
      await tester.tapAt(undo);
      await tester.pumpAndSettle();
      expect(host.saved, ['Milch:true', 'Milch:false']);
      expect(host.checked, isEmpty);
      await _settle(tester);
    });
  }

  testWidgets('Undo while the toast is already fading out still undoes', (
    tester,
  ) async {
    final host = await _pump(tester);
    await _checkMilch(tester);
    // 4 s are up: the toast springs away but is still on screen.
    await tester.pump(const Duration(milliseconds: 3750));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Undo'), findsOneWidget);
    await tester.tapAt(tester.getCenter(find.text('Undo')));
    await tester.pumpAndSettle();
    expect(host.saved, ['Milch:true', 'Milch:false']);
    expect(host.checked, isEmpty);
    await _settle(tester);
  });

  testWidgets('a late tap on Undo just after the toast left still undoes', (
    tester,
  ) async {
    final host = await _pump(tester);
    final undo = await _checkMilch(tester);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle(); // gone
    expect(find.text('Undo'), findsNothing);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tapAt(undo);
    await tester.pumpAndSettle();
    // The person meant "Undo": Milch is back, no row below was checked.
    expect(host.saved, ['Milch:true', 'Milch:false']);
    expect(host.checked, isEmpty);
    await _settle(tester);
  });

  testWidgets('a late tap beside Undo reaches the row below at once', (
    tester,
  ) async {
    final host = await _pump(tester);
    await tester.tap(find.text('Milch'));
    await tester.pump();
    await tester.pumpAndSettle();
    final message = tester.getCenter(find.text('Checked off: Milch'));
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    await tester.tapAt(message);
    await tester.pump();
    expect(host.saved.length, 2);
    expect(host.saved.last, endsWith(':true'));
    expect(host.saved.last, isNot('Milch:true'));
    await _settle(tester);
  });

  testWidgets('after the guard, the row under the old place works again', (
    tester,
  ) async {
    final host = await _pump(tester);
    final undo = await _checkMilch(tester);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    await tester.tapAt(undo);
    await tester.pump();
    // The tap reached the row under the old toast (the reported symptom
    // when the tap comes seconds late): it is a deliberate tap by now.
    expect(host.saved.length, 2);
    expect(host.saved.last, endsWith(':true'));
    expect(host.saved.last, isNot('Milch:true'));
    await _settle(tester);
  });

  testWidgets('the toast rests 8 pt above the bottom bar', (tester) async {
    await _pump(tester);
    await tester.tap(find.text('Milch'));
    await tester.pump();
    await tester.pumpAndSettle();
    final bar = tester.getRect(
      find.byType(ShoppingBottomBar).hitTestable().first,
    );
    final toast = tester.getRect(
      find
          .ancestor(
            of: find.text('Checked off: Milch'),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    expect(toast.bottom, closeTo(bar.top - 8, 0.5));
    await _settle(tester);
  });

  // F1 I1: where the coordinator taps in the simulator (iPhone 17 Pro,
  // 402 × 874 pt, home indicator 34 pt, text 1.0, nothing checked before).
  testWidgets('iPhone 17 Pro: toast at y 740–784, Undo on its right end', (
    tester,
  ) async {
    await loadLayoutFonts();
    tester.view.physicalSize = const Size(402 * 3, 874 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MediaQuery(
          data: const MediaQueryData(
            size: Size(402, 874),
            devicePixelRatio: 3,
            padding: EdgeInsets.only(top: 62, bottom: 34),
            viewPadding: EdgeInsets.only(top: 62, bottom: 34),
          ),
          child: MaterialApp(
            theme: ThemeData(
              platform: TargetPlatform.iOS,
              fontFamily: 'CupertinoSystemText',
            ),
            home: AvoDesignScope(
              child: AvoToastHost(child: _Host(items: _dairy)),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('Milch'));
    await tester.pump();
    await tester.pumpAndSettle();

    final bar = tester.getRect(
      find.byType(ShoppingBottomBar).hitTestable().first,
    );
    expect(bar.top, closeTo(792, 0.5)); // 874 - 28 - 54
    final toast = tester.getRect(
      find
          .ancestor(
            of: find.text('Checked off: Milch'),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    expect(toast.top, closeTo(740, 0.5));
    expect(toast.bottom, closeTo(784, 0.5));
    expect(toast.center.dx, closeTo(201, 0.5));
    final undo = tester.getCenter(find.text('Undo'));
    expect(undo.dy, closeTo(762, 0.5));
    // About 270–280 with this name; the action ends 4 pt inside the capsule.
    expect(undo.dx, greaterThan(250));
    expect(undo.dx, lessThan(toast.right - 4));
    debugPrint('🔵 [T1] toast $toast, Undo at $undo');
    await _settle(tester);
  });
}
