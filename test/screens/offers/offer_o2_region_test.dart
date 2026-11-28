// Audit fixes O2 for "Postleitzahl" (S11, /stores/region): the hint "Gib 5
// Ziffern ein." while typing (why "Fertig" waits), the back chevron instead
// of the xmark (it is pushed from the right), and a back swipe with an
// unsaved change that gives way and asks instead of standing still.
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shoply/presentation/providers/region_provider.dart';
import 'package:shoply/presentation/screens/offers/offer_paths.dart';
import 'package:shoply/presentation/screens/offers/region_screen.dart';

import 'offer_test_harness.dart';

const _freiburg = Region(
  zip: '79098',
  city: 'Freiburg',
  source: RegionSource.gps,
);

/// A phone: 390 pt wide, so a swipe of 300 pt crosses the screen.
void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Future<void> _openRegion(WidgetTester tester, FakeRegionLookup lookup) async {
  final router = await pumpOfferScreen(
    tester,
    const Text('Start'),
    overrides: offersWithRegion(lookup),
  );
  router.push(storeRegionLocation());
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('the hint key: only for one to four digits, before leaving', () {
    expect(postcodeHintKey('', left: false), isNull);
    expect(postcodeHintKey('7', left: false), 'offer_postcode_hint');
    expect(postcodeHintKey('7909', left: false), 'offer_postcode_hint');
    expect(postcodeHintKey('7909', left: true), isNull, reason: 'error then');
    expect(postcodeHintKey('79098', left: false), isNull);
  });

  testWidgets('typing four digits says why "Fertig" still waits', (
    tester,
  ) async {
    _phone(tester);
    await _openRegion(tester, FakeRegionLookup());
    expect(find.text('Postleitzahl'), findsWidgets, reason: 'the title');
    await tester.enterText(find.byType(CupertinoTextField), '7909');
    await tester.pump();
    expect(find.text('Gib 5 Ziffern ein.'), findsOneWidget);
    expect(find.text('Gib alle 5 Ziffern ein.'), findsNothing);

    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    expect(find.text('Gib alle 5 Ziffern ein.'), findsOneWidget);
    expect(find.text('Gib 5 Ziffern ein.'), findsNothing);
  });

  testWidgets('pushed from the right: the back chevron, never an xmark', (
    tester,
  ) async {
    _phone(tester);
    await _openRegion(tester, FakeRegionLookup(_freiburg));
    expect(find.bySemanticsLabel('Zurück'), findsOneWidget);
    expect(find.bySemanticsLabel('Schließen'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Zurück'));
    await tester.pumpAndSettle();
    expect(find.byType(RegionScreen), findsNothing);
  });

  testWidgets('a back swipe with an unsaved change gives way and asks', (
    tester,
  ) async {
    _phone(tester);
    await _openRegion(tester, FakeRegionLookup(_freiburg));
    await tester.enterText(find.byType(CupertinoTextField), '10115');
    await tester.pump();

    final field = find.byType(CupertinoTextField);
    final rest = tester.getTopLeft(field).dx;
    final gesture = await tester.startGesture(const Offset(4, 400));
    await gesture.moveBy(const Offset(40, 0));
    await gesture.moveBy(const Offset(120, 0));
    await tester.pump();
    final moved = tester.getTopLeft(field).dx - rest;
    expect(moved, greaterThan(0), reason: 'the page gives way');
    expect(moved, lessThan(100), reason: 'with resistance');
    await gesture.moveBy(const Offset(140, 0));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(find.text('Änderungen verwerfen?'), findsOneWidget);
    expect(find.byType(RegionScreen), findsOneWidget);
    await tester.tap(find.text('Weiter bearbeiten'));
    await tester.pumpAndSettle();
    expect(find.byType(RegionScreen), findsOneWidget);
    expect(find.text('10115'), findsOneWidget, reason: 'nothing is lost');
    expect(
      tester.getTopLeft(field).dx,
      closeTo(rest, 0.01),
      reason: 'the page sprang back, nothing stuck',
    );

    await tester.dragFrom(const Offset(4, 400), const Offset(300, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Verwerfen'));
    await tester.pumpAndSettle();
    expect(find.byType(RegionScreen), findsNothing);
  });

  testWidgets('without a change the back swipe simply goes back', (
    tester,
  ) async {
    _phone(tester);
    await _openRegion(tester, FakeRegionLookup(_freiburg));
    await tester.dragFrom(const Offset(4, 400), const Offset(320, 0));
    await tester.pumpAndSettle();
    expect(find.text('Änderungen verwerfen?'), findsNothing);
    expect(find.byType(RegionScreen), findsNothing);
  });
}
