// Audit fixes O2 for "Markt wählen" (S2, /stores/pick): a search without a
// hit is never a dead end ("Kein Markt" stays below it and the message
// points to it), the screen is pushed from the right and has the back
// chevron in every mode, and the rows grey under the finger.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shoply/presentation/providers/store_choice_provider.dart';
import 'package:shoply/presentation/screens/offers/offer_paths.dart';
import 'package:shoply/presentation/screens/offers/store_picker_screen.dart';
import 'package:shoply/presentation/widgets/design/press_highlight.dart';

import 'offer_test_harness.dart';

/// Opens [location] from a button on `/`; what the screen pops lands in
/// the returned list.
Future<List<Object?>> _open(
  WidgetTester tester,
  String location, {
  List<Override> overrides = const [],
}) async {
  final results = <Object?>[];
  await pumpOffers(
    tester,
    Builder(
      builder: (context) => TextButton(
        onPressed: () async {
          final result = await context.push<Object?>(location);
          results.add(result);
        },
        child: const Text('open'),
      ),
    ),
    overrides: overrides,
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return results;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a search without a hit keeps "Kein Markt" and points to it', (
    tester,
  ) async {
    await _open(
      tester,
      storePickerLocation(listId: testListId),
      overrides: offersOn(),
    );
    await tester.enterText(find.byType(EditableText), 'Hofladen');
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Kein Markt mit „Hofladen“ gefunden. Du kannst auch „Kein Markt“ '
        'wählen.',
      ),
      findsOneWidget,
    );
    expect(find.text('Kein Markt'), findsOneWidget, reason: 'the way out');
    expect(
      find.textContaining('als eigenen Markt'),
      findsNothing,
      reason: 'a list stores chains only',
    );
  });

  testWidgets('"Kein Markt" stays while the search finds markets too', (
    tester,
  ) async {
    await _open(tester, storePickerLocation(), overrides: offersOn());
    await tester.enterText(find.byType(EditableText), 'rewe');
    await tester.pumpAndSettle();
    expect(find.text('REWE'), findsOneWidget);
    expect(find.text('Kein Markt', skipOffstage: false), findsOneWidget);
  });

  testWidgets('"Kein Markt" under an empty search picks no market', (
    tester,
  ) async {
    final results = await _open(
      tester,
      storePickerLocation(),
      overrides: offersOn(),
    );
    await tester.enterText(find.byType(EditableText), 'Hofladen');
    await tester.pumpAndSettle();
    expect(
      find.text('„Hofladen“ als eigenen Markt verwenden'),
      findsOneWidget,
      reason: 'without a list a market of one\'s own is offered too',
    );
    await tester.tap(find.text('Kein Markt'));
    await tester.pumpAndSettle();
    expect(find.byType(StorePickerScreen), findsNothing);
    expect(results.single, isA<NoStoreChoice>());
  });

  testWidgets('for a trip the message names its own row "Ohne Markt"', (
    tester,
  ) async {
    await _open(
      tester,
      '$storePickerPath?mode=trip&listId=$testListId',
      overrides: offersOn(),
    );
    await tester.enterText(find.byType(EditableText), 'Hofladen');
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Kein Markt mit „Hofladen“ gefunden. Du kannst auch „Ohne Markt“ '
        'wählen.',
      ),
      findsOneWidget,
    );
    expect(find.text('Ohne Markt'), findsOneWidget);
  });

  testWidgets('pushed from the right: the back chevron, never an xmark', (
    tester,
  ) async {
    await _open(
      tester,
      storePickerLocation(listId: testListId),
      overrides: offersOn(),
    );
    expect(find.bySemanticsLabel('Zurück'), findsOneWidget);
    expect(find.bySemanticsLabel('Schließen'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Zurück'));
    await tester.pumpAndSettle();
    expect(find.byType(StorePickerScreen), findsNothing);
  });

  testWidgets('every market row has the pressed highlight', (tester) async {
    final results = await _open(
      tester,
      storePickerLocation(),
      overrides: offersOn(),
    );
    final lidl = find.ancestor(
      of: find.text('Lidl'),
      matching: find.byType(PressHighlight),
    );
    expect(lidl, findsOneWidget);
    final gesture = await tester.startGesture(tester.getCenter(lidl));
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.byType(StorePickerScreen), findsOneWidget, reason: 'held');
    await gesture.up();
    await tester.pumpAndSettle();
    expect(results.single, isA<ChainStoreChoice>());
  });
}
