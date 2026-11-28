// Audit fixes O2 for "Angebote bei {Markt}" (S9), "Angebote für {Rezept}"
// (S15), the market menu (S1), "Meine Märkte" (S13) and the offer routes:
// stable titles and skeletons instead of blank pages, long-press menus on
// the offer rows, the pressed highlight of text rows, the visible question
// of a suggested market, rows that move between the groups with motion, and
// a cross-fade with Reduce Motion.
import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shoply/data/models/recipe.dart';
import 'package:shoply/data/services/store_detection_service.dart';
import 'package:shoply/presentation/providers/offer_lookup_provider.dart';
import 'package:shoply/presentation/providers/store_for_list_provider.dart';
import 'package:shoply/presentation/providers/weekly_offers_provider.dart';
import 'package:shoply/presentation/screens/lists/widgets/store_chip.dart';
import 'package:shoply/presentation/screens/offers/favorite_markets_screen.dart';
import 'package:shoply/presentation/screens/offers/list_offers_screen.dart';
import 'package:shoply/presentation/screens/offers/offer_detail_screen.dart';
import 'package:shoply/presentation/screens/offers/offer_paths.dart';
import 'package:shoply/presentation/screens/offers/recipe_offers_screen.dart';
import 'package:shoply/presentation/screens/offers/region_screen.dart';
import 'package:shoply/presentation/screens/offers/store_picker_screen.dart';
import 'package:shoply/presentation/widgets/design/press_highlight.dart';
import 'package:shoply/presentation/widgets/design/skeleton.dart';

import 'offer_test_harness.dart';

final _milk = testItem('a', 'Milch', quantity: 2);
final _offer = testOffer();

/// A phone-wide, very tall screen, so every section is laid out.
void _tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(390 * 3, 2400 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

List<Override> _s9({
  RecordingItemsNotifier? notifier,
  RegularOffers regulars = RegularOffers.none,
}) => [
  ...offersOn(
    snapshot: testSnapshot({'Milch': _offer}),
    items: [_milk],
    notifier: notifier,
  ),
  regularOffersAtProvider.overrideWith((ref, chain) async => regulars),
];

RegularOffer _oats() => RegularOffer(
  name: 'Haferflocken',
  offer: testOffer(
    id: 40,
    product: 'Zarte Haferflocken',
    brand: 'Crownfield',
    price: 0.59,
    oldPrice: null,
    volume: 0.5,
    unit: 'kg',
  ),
  chainId: 'lidl',
  averageDays: 10,
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('S9 Angebote bei Lidl', () {
    testWidgets('the title stands while the market loads, with a skeleton', (
      tester,
    ) async {
      final pending = Completer<StoreGuess?>();
      await pumpOfferScreen(
        tester,
        const ListOffersScreen(listId: testListId),
        overrides: [
          ..._s9(),
          storeGuessForListProvider.overrideWith((ref, id) => pending.future),
        ],
      );
      expect(find.text('Angebote für Wocheneinkauf'), findsOneWidget);
      expect(find.byType(SkeletonSection), findsOneWidget);

      pending.complete(
        const StoreGuess('lidl', StoreSource.user, confirmed: true),
      );
      await tester.pumpAndSettle();
      expect(find.text('Angebote bei Lidl'), findsOneWidget);
      expect(find.byType(SkeletonSection), findsNothing);
      expect(find.text('Milch · 2'), findsOneWidget);
    });

    testWidgets('a long press on an item offers its price and hiding', (
      tester,
    ) async {
      _tall(tester);
      final notifier = RecordingItemsNotifier([_milk]);
      await pumpOfferScreen(
        tester,
        const ListOffersScreen(listId: testListId),
        overrides: _s9(notifier: notifier),
      );
      await tester.longPress(find.text('Milch · 2'));
      await tester.pumpAndSettle();
      expect(find.text('Angebot ansehen'), findsOneWidget);
      expect(find.text('Preis bei Milch eintragen'), findsOneWidget);
      expect(find.text('Dieses Angebot ausblenden'), findsOneWidget);

      await tester.tap(find.text('Preis bei Milch eintragen'));
      await tester.pumpAndSettle();
      expect(notifier.updates.single.$1, 'a');
      expect(notifier.updates.single.$2['price'], 0.99);
      expect(find.text('Preis bei Milch eingetragen'), findsOneWidget);
    });

    testWidgets('a regular\'s long press puts it on the list', (tester) async {
      _tall(tester);
      final notifier = RecordingItemsNotifier([_milk]);
      await pumpOfferScreen(
        tester,
        const ListOffersScreen(listId: testListId),
        overrides: _s9(
          notifier: notifier,
          regulars: RegularOffers(hasStats: true, offers: [_oats()]),
        ),
      );
      await tester.longPress(find.text('Haferflocken'));
      await tester.pumpAndSettle();
      expect(find.text('Angebot ansehen'), findsOneWidget);
      await tester.tap(find.text('Auf die Liste'));
      await tester.pumpAndSettle();
      expect(notifier.added.single.name, 'Haferflocken');
      expect(notifier.added.single.price, 0.59);
      expect(find.text('Haferflocken auf Wocheneinkauf'), findsOneWidget);
    });

    testWidgets('text rows grey under the finger; hiding says the way back', (
      tester,
    ) async {
      _tall(tester);
      await pumpOfferScreen(
        tester,
        const ListOffersScreen(listId: testListId),
        overrides: _s9(),
      );
      for (final label in [
        'Alle Angebote der Woche',
        'Angebote für diese Liste ausblenden',
      ]) {
        expect(
          find.ancestor(
            of: find.text(label),
            matching: find.byType(PressHighlight),
          ),
          findsOneWidget,
          reason: label,
        );
      }
      await tester.tap(find.text('Angebote für diese Liste ausblenden'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Angebote für Wocheneinkauf ausgeblendet. Einblenden kannst du sie '
          'im Profil unter „Preise & Angebote“.',
        ),
        findsOneWidget,
      );
    });
  });

  group('S15 Angebote für ein Rezept', () {
    testWidgets('loading and gone speak of the recipe, not of one offer', (
      tester,
    ) async {
      final pending = Completer<Recipe?>();
      await pumpOfferScreen(
        tester,
        const RecipeOffersScreen(recipeId: 'r1', listId: testListId),
        overrides: [
          ...offersOn(),
          offerRecipeProvider.overrideWith((ref, id) => pending.future),
        ],
      );
      expect(find.text('Angebote fürs Rezept'), findsOneWidget);
      expect(find.byType(SkeletonSection), findsOneWidget);

      pending.complete(null);
      await tester.pumpAndSettle();
      expect(find.text('Angebote fürs Rezept'), findsOneWidget);
      expect(find.text('Dieses Rezept gibt es nicht mehr.'), findsOneWidget);
      expect(
        find.text('Dieses Angebot ist nicht mehr gespeichert.'),
        findsNothing,
      );
    });
  });

  group('S1 Markt-Menü', () {
    testWidgets('a suggested market shows its question visibly', (
      tester,
    ) async {
      await pumpOffers(
        tester,
        const StoreChip(listId: testListId),
        overrides: offersOn(confirmed: false),
      );
      await tester.tap(find.text('Lidl?'));
      await tester.pumpAndSettle();
      expect(find.text('Ist das deine Lidl-Liste?'), findsOneWidget);
      expect(find.text('Ja, Lidl'), findsOneWidget);
      expect(find.text('Nicht mehr nachfragen'), findsOneWidget);
    });

    testWidgets('a confirmed market offers "Kein Markt"', (tester) async {
      await pumpOffers(
        tester,
        const StoreChip(listId: testListId),
        overrides: offersOn(),
      );
      await tester.tap(find.text('Lidl'));
      await tester.pumpAndSettle();
      expect(find.text('Kein Markt'), findsOneWidget);
      expect(find.text('Kein fester Markt'), findsNothing);
    });
  });

  group('S13 Meine Märkte', () {
    testWidgets('a picked market folds away below and fades in above', (
      tester,
    ) async {
      _tall(tester);
      await pumpOfferScreen(
        tester,
        const FavoriteMarketsScreen(),
        overrides: offersOn(),
      );
      expect(find.text('Meine Märkte'), findsOneWidget);
      expect(find.text('Noch keine Märkte ausgewählt.'), findsOneWidget);
      expect(
        find.ancestor(
          of: find.text('Lidl'),
          matching: find.byType(PressHighlight),
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('Lidl'));
      var both = false;
      for (var i = 0; i < 20 && !both; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        both = find.text('Lidl').evaluate().length == 2;
      }
      expect(both, isTrue, reason: 'leaving below while arriving above');
      await tester.pumpAndSettle();
      expect(find.text('Lidl'), findsOneWidget);
      expect(find.text('AUSGEWÄHLT'), findsOneWidget);
      expect(find.textContaining('Zum Sortieren'), findsNothing, reason: 'one');

      await tester.tap(find.text('REWE'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining(
          'Zum Sortieren halte das Symbol rechts gedrückt und verschiebe die '
          'Zeile.',
        ),
        findsOneWidget,
      );
    });
  });

  group('routes of the full screens', () {
    Future<Route<dynamic>> openRoute(
      WidgetTester tester,
      String location,
      Type screen,
    ) async {
      final router = await pumpOfferScreen(
        tester,
        const Text('Start'),
        overrides: [
          ...offersOn(),
          offerByIdProvider.overrideWith((ref, key) => _offer),
          offerRecipeProvider.overrideWith((ref, id) async => null),
        ],
      );
      unawaited(router.push<void>(location));
      await tester.pumpAndSettle();
      return ModalRoute.of(tester.element(find.byType(screen)))!;
    }

    final targets = <(String, Type)>[
      (storePickerLocation(), StorePickerScreen),
      (storeRegionLocation(), RegionScreen),
      (offerDetailLocation(7, listId: testListId), OfferDetailScreen),
      (offerRecipeLocation('r1', listId: testListId), RecipeOffersScreen),
    ];

    testWidgets('pushed from the right with the back swipe', (tester) async {
      for (final (location, screen) in targets) {
        final route = await openRoute(tester, location, screen);
        expect(
          route,
          isA<CupertinoRouteTransitionMixin<dynamic>>(),
          reason: location,
        );
      }
    });

    testWidgets('Reduce Motion: a cross-fade instead', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      for (final (location, screen) in targets) {
        final route = await openRoute(tester, location, screen);
        expect(
          route,
          isNot(isA<CupertinoRouteTransitionMixin<dynamic>>()),
          reason: location,
        );
      }
    });
  });
}
