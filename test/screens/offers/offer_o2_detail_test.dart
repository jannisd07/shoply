// Audit fixes O2 for "Angebot" (S5): a skeleton while the offer is read,
// "Weitere Angebote" glides back to the top and fades the new offer in,
// the main action keeps its glass only while it floats (inline from AX3 it
// is opaque), an ended offer shows a grey dimmed capsule, and the texts say
// what happens ("Preis bei Milch eintragen", "Dieses Angebot ausblenden").
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shoply/data/models/store_offer.dart';
import 'package:shoply/presentation/providers/offer_lookup_provider.dart';
import 'package:shoply/presentation/screens/offers/offer_detail_screen.dart';
import 'package:shoply/presentation/screens/offers/offer_paths.dart';
import 'package:shoply/presentation/widgets/design/app_button.dart';
import 'package:shoply/presentation/widgets/design/skeleton.dart';

import 'offer_test_harness.dart';

final _milk = testItem('a', 'Milch');

List<Override> _withOffer(
  StoreOffer offer, {
  List<StoreOffer> more = const [],
  RecordingItemsNotifier? notifier,
}) => [
  ...offersOn(
    snapshot: testSnapshot({'Milch': offer}),
    items: [_milk],
    notifier: notifier,
  ),
  cachedMoreOffersProvider.overrideWith((ref, key) => more),
  offerByIdProvider.overrideWith(
    (ref, key) => key.offerId == offer.id ? offer : null,
  ),
];

String _take(StoreOffer offer) => offerDetailLocation(
  offer.id,
  listId: testListId,
  itemId: 'a',
  mode: OfferDetailMode.take,
);

Future<void> _open(
  WidgetTester tester,
  String location, {
  List<Override> overrides = const [],
}) async {
  await pumpOffers(
    tester,
    Builder(
      builder: (context) => TextButton(
        onPressed: () => context.push(location),
        child: const Text('open'),
      ),
    ),
    overrides: overrides,
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

/// A phone, 390 × 844 pt.
void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

AppButton _button(WidgetTester tester, String label) => tester.widget<AppButton>(
  find.ancestor(
    of: find.text(label, skipOffstage: false),
    matching: find.byType(AppButton),
  ),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('while the offer is read a skeleton stands, never a blank page', (
    tester,
  ) async {
    final pending = Completer<StoreOffer?>();
    await _open(
      tester,
      _take(testOffer()),
      overrides: [
        ...offersOn(items: [_milk]),
        offerByIdProvider.overrideWith((ref, key) => pending.future),
      ],
    );
    expect(find.byType(OfferDetailScreen), findsOneWidget);
    expect(find.byType(SkeletonSection), findsOneWidget);
    pending.complete(testOffer());
    await tester.pumpAndSettle();
    expect(find.byType(SkeletonSection), findsNothing);
    expect(find.text('Milbona Frische Vollmilch 3,5 %'), findsOneWidget);
  });

  testWidgets('the texts say what happens to the item', (tester) async {
    final offer = testOffer();
    await _open(tester, _take(offer), overrides: _withOffer(offer));
    expect(find.text('Preis bei Milch eintragen'), findsOneWidget);
    expect(find.text('Dieses Angebot ausblenden'), findsOneWidget);
    expect(find.text('Gilt für'), findsOneWidget);
    expect(_button(tester, 'Preis bei Milch eintragen').floating, isTrue);
  });

  testWidgets('without an item there is no hide button (it would not hold)', (
    tester,
  ) async {
    _phone(tester);
    final offer = testOffer();
    await _open(
      tester,
      offerDetailLocation(
        offer.id,
        listId: testListId,
        mode: OfferDetailMode.add,
        name: 'Milch',
      ),
      overrides: _withOffer(offer),
    );
    expect(find.text('Auf die Liste'), findsOneWidget);
    expect(find.text('Dieses Angebot ausblenden'), findsNothing);
  });

  testWidgets('"Weitere Angebote" glides to the top and shows the new head', (
    tester,
  ) async {
    _phone(tester);
    final offer = testOffer();
    final other = testOffer(id: 9, product: 'Weidemilch', price: 1.09);
    await _open(
      tester,
      _take(offer),
      overrides: _withOffer(offer, more: [offer, other]),
    );
    await tester.drag(find.byType(ListView), const Offset(0, -2000));
    await tester.pumpAndSettle();
    final list = tester.widget<ListView>(find.byType(ListView));
    expect(list.controller!.offset, greaterThan(0));

    await tester.tap(find.text('Milbona Weidemilch'));
    await tester.pumpAndSettle();
    expect(list.controller!.offset, closeTo(0, 0.5), reason: 'at the top');
    expect(find.text('Milbona Weidemilch'), findsOneWidget, reason: 'head');
    expect(find.text('1,09 €'), findsOneWidget, reason: 'the big price');
  });

  testWidgets('an ended offer shows a grey capsule that cannot be tapped', (
    tester,
  ) async {
    final offer = testOffer(validTo: DateTime.utc(2026, 1, 2));
    await _open(tester, _take(offer), overrides: _withOffer(offer));
    final ended = _button(tester, 'Angebot abgelaufen');
    expect(ended.onPressed, isNull);
    expect(ended.floating, isFalse, reason: 'filledNeutral, no glass');
  });

  testWidgets('from AX3 the action sits in the content without glass', (
    tester,
  ) async {
    _phone(tester);
    tester.platformDispatcher.textScaleFactorTestValue = 2.4;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final offer = testOffer();
    await _open(tester, _take(offer), overrides: _withOffer(offer));
    await tester.drag(find.byType(ListView), const Offset(0, -6000));
    await tester.pumpAndSettle();
    expect(_button(tester, 'Preis bei Milch eintragen').floating, isFalse);
  });
}
