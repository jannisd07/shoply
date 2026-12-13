// The offer for the typed text (G4, decision 6): `typedOfferFor` gives the
// "as typed" chip a price badge only for an exact offer of the list's
// market, `addTypedOffer` / `openTypedOffer` act on it, and the postcode
// chip shows once per app session.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shoply/data/models/store_offer.dart';
import 'package:shoply/presentation/providers/offer_display_prefs_provider.dart';
import 'package:shoply/presentation/providers/price_comparison_provider.dart';
import 'package:shoply/presentation/providers/region_provider.dart';
import 'package:shoply/presentation/screens/lists/widgets/offer_suggestions_bar.dart';
import 'package:shoply/presentation/screens/offers/offer_detail_screen.dart';
import 'package:shoply/presentation/screens/offers/region_screen.dart';

import 'offer_test_harness.dart';
import 'typed_offer_probe.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final offer = testOffer();

  /// Offers on, with every question to the source recorded in [asked].
  List<Override> on(
    List<String> asked, {
    List<StoreOffer>? suggestions,
    bool confirmed = true,
    Region? region = testRegion,
    RecordingItemsNotifier? notifier,
  }) => [
    ...offersOn(confirmed: confirmed, region: region, notifier: notifier),
    offerSuggestionsProvider.overrideWith((ref, request) async {
      asked.add(request.query);
      return suggestions ?? [offer];
    }),
  ];

  /// The match for [typed], read the way a host's `build` reads it.
  Future<TypedOfferMatch?> matchFor(
    WidgetTester tester,
    String typed, {
    required List<Override> overrides,
    Locale locale = const Locale('de'),
  }) async {
    TypedOfferMatch? match;
    await pumpOffers(
      tester,
      Consumer(
        builder: (context, ref, _) {
          match = typedOfferFor(ref, listId: testListId, typed: typed);
          return const SizedBox.shrink();
        },
      ),
      overrides: overrides,
      locale: locale,
    );
    return match;
  }

  group('typedOfferFor: no badge', () {
    testWidgets('under two characters, and nothing is asked', (tester) async {
      final asked = <String>[];
      for (final typed in ['', 'M', '2 M', '  m  ']) {
        expect(
          await matchFor(tester, typed, overrides: on(asked)),
          isNull,
          reason: typed,
        );
      }
      expect(asked, isEmpty);
    });

    testWidgets('with "Vorschläge beim Tippen" off, and nothing is asked', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        offerDisplayPrefsKeyFor(testAccount): '{"off":["typingSuggestions"]}',
      });
      final asked = <String>[];
      expect(await matchFor(tester, 'Milch', overrides: on(asked)), isNull);
      expect(asked, isEmpty);
    });

    testWidgets('without a confirmed market, and nothing is asked', (
      tester,
    ) async {
      final asked = <String>[];
      expect(
        await matchFor(tester, 'Milch', overrides: on(asked, confirmed: false)),
        isNull,
      );
      expect(asked, isEmpty);
    });

    testWidgets('without a postcode, and nothing is asked', (tester) async {
      final asked = <String>[];
      expect(
        await matchFor(tester, 'Milch', overrides: on(asked, region: null)),
        isNull,
      );
      expect(asked, isEmpty);
    });

    testWidgets('without a hit', (tester) async {
      final asked = <String>[];
      expect(
        await matchFor(tester, 'Milch', overrides: on(asked, suggestions: [])),
        isNull,
      );
      expect(asked, ['Milch'], reason: 'the parsed name is searched');
    });

    testWidgets('for a similar product (broad match) only', (tester) async {
      expect(
        await matchFor(
          tester,
          'Milch',
          overrides: on([], suggestions: [testOffer(broad: true)]),
        ),
        isNull,
      );
    });

    testWidgets('when no offer contains the typed name', (tester) async {
      expect(
        await matchFor(
          tester,
          'Milch',
          overrides: on(
            [],
            suggestions: [testOffer(product: 'Haferdrink', brand: 'Milchhof')],
          ),
        ),
        isNull,
      );
    });
  });

  group('typedOfferFor: the match', () {
    testWidgets('the typed name, quantity and unit, the German badge', (
      tester,
    ) async {
      final flour = testOffer(
        id: 11,
        product: 'Weizenmehl Type 405',
        price: 0.79,
        oldPrice: null,
      );
      final match = await matchFor(
        tester,
        '500 g Mehl',
        overrides: on([], suggestions: [flour]),
      );
      expect(match, isNotNull);
      expect(match!.offer.id, 11);
      expect(match.name, 'Mehl');
      expect(match.quantity, 500);
      expect(match.unit, 'g');
      expect(match.badge, '0,79 €');
      expect(match.semanticBadge, 'im Angebot 0,79 Euro laut Händler');
    });

    testWidgets('no quantity typed: one piece', (tester) async {
      final match = await matchFor(tester, 'Milch', overrides: on([]));
      expect(match!.name, 'Milch');
      expect(match.quantity, 1);
      expect(match.unit, isNull);
    });

    testWidgets('the English badge', (tester) async {
      final match = await matchFor(
        tester,
        'milk',
        locale: const Locale('en'),
        overrides: on(
          [],
          suggestions: [testOffer(product: 'Fresh whole milk', price: 0.99)],
        ),
      );
      expect(match!.badge, '€0.99');
      expect(
        match.semanticBadge,
        'on offer, 99 cents as stated by the retailer',
      );
    });

    testWidgets('only the best offer: the first exact hit in the source\'s '
        'order, never the cheapest', (tester) async {
      await pumpOffers(
        tester,
        const TypedOfferProbe(listId: testListId, typed: 'Milch'),
        overrides: on(
          [],
          suggestions: [
            testOffer(id: 3, price: 0.49, broad: true),
            testOffer(id: 4, product: 'Haferdrink', price: 0.59),
            testOffer(id: 5, product: 'Bio-Vollmilch', price: 1.15),
            testOffer(id: 6, product: 'H-Milch', price: 0.79),
          ],
        ),
      );
      expect(find.text('1,15 €'), findsOneWidget);
      expect(find.textContaining('€'), findsOneWidget, reason: 'one badge');
    });
  });

  group('addTypedOffer', () {
    testWidgets('puts the item on its list under the typed name, quantity '
        'and unit, with the offer\'s price', (tester) async {
      final notifier = RecordingItemsNotifier(const []);
      var added = 0;
      await pumpOffers(
        tester,
        TypedOfferProbe(
          listId: testListId,
          typed: '2 Milch',
          onAdded: () => added++,
        ),
        overrides: on([], notifier: notifier),
      );
      await tester.tap(find.text('0,99 €'));
      await tester.pumpAndSettle();

      expect(notifier.added, hasLength(1));
      final item = notifier.added.single;
      expect(item.name, 'Milch', reason: 'not the product name');
      expect(item.quantity, 2);
      expect(item.unit, isNull);
      expect(item.price, 0.99);
      expect(item.retailer, 'Lidl');
      expect(added, 1, reason: 'true once saved');
    });

    testWidgets('keeps a typed unit', (tester) async {
      final notifier = RecordingItemsNotifier(const []);
      await pumpOffers(
        tester,
        const TypedOfferProbe(listId: testListId, typed: '500 g Mehl'),
        overrides: on(
          [],
          notifier: notifier,
          suggestions: [testOffer(product: 'Weizenmehl', price: 0.79)],
        ),
      );
      await tester.tap(find.text('0,79 €'));
      await tester.pumpAndSettle();
      expect(notifier.added.single.name, 'Mehl');
      expect(notifier.added.single.quantity, 500);
      expect(notifier.added.single.unit, 'g');
    });

    testWidgets('false when the add failed: the host keeps its text', (
      tester,
    ) async {
      final notifier = RecordingItemsNotifier(const [], fail: true);
      var added = 0;
      await pumpOffers(
        tester,
        TypedOfferProbe(
          listId: testListId,
          typed: 'Milch',
          onAdded: () => added++,
        ),
        overrides: on([], notifier: notifier),
      );
      await tester.tap(find.text('0,99 €'));
      await tester.pumpAndSettle();
      expect(find.text('Nicht hinzugefügt'), findsOneWidget);
      expect(added, 0);
    });
  });

  testWidgets('openTypedOffer opens the offer for "Auf die Liste" under the '
      'typed name', (tester) async {
    final router = await pumpOffers(
      tester,
      const TypedOfferProbe(listId: testListId, typed: '2 Milch'),
      overrides: on([]),
    );
    await tester.longPress(find.text('0,99 €'));
    await tester.pumpAndSettle();

    expect(find.byType(OfferDetailScreen), findsOneWidget);
    expect(find.text('Auf die Liste'), findsOneWidget);
    final uri = _topUri(router);
    expect(uri.path, endsWith('/offer/${offer.id}'));
    expect(uri.queryParameters['list'], testListId);
    expect(uri.queryParameters['mode'], 'add');
    expect(uri.queryParameters['name'], 'Milch');
  });

  group('postcodeHintVisible', () {
    testWidgets('once per app session: up while she types, then gone', (
      tester,
    ) async {
      final typed = ValueNotifier('Mi');
      addTearDown(typed.dispose);
      await pumpOffers(
        tester,
        TypingProbe(listId: testListId, typed: typed),
        overrides: offersOn(region: null),
      );
      expect(find.text(postcodeChipText), findsOneWidget);
      expect(find.textContaining('€'), findsNothing, reason: 'no offers');

      for (final next in ['Mil', 'Milch', '2 Milch']) {
        typed.value = next;
        await tester.pumpAndSettle();
        expect(find.text(postcodeChipText), findsOneWidget, reason: next);
      }

      // The field empties (the item was added): the stretch is over.
      typed.value = '';
      await tester.pumpAndSettle();
      expect(find.text(postcodeChipText), findsNothing);
      for (final next in ['Br', 'Brot']) {
        typed.value = next;
        await tester.pumpAndSettle();
        expect(find.text(postcodeChipText), findsNothing, reason: next);
      }
    });

    testWidgets('a new session (app start) shows it again', (tester) async {
      for (var i = 0; i < 2; i++) {
        await pumpOffers(
          tester,
          const TypedOfferProbe(listId: testListId, typed: 'Milch'),
          overrides: offersOn(region: null),
        );
        expect(find.text(postcodeChipText), findsOneWidget, reason: 'run $i');
      }
    });

    testWidgets('not under two characters, with a postcode, or with the '
        'switch off', (tester) async {
      await pumpOffers(
        tester,
        const TypedOfferProbe(listId: testListId, typed: 'M'),
        overrides: offersOn(region: null),
      );
      expect(find.text(postcodeChipText), findsNothing);

      await pumpOffers(
        tester,
        const TypedOfferProbe(listId: testListId, typed: 'Milch'),
        overrides: offersOn(suggestions: const []),
      );
      expect(find.text(postcodeChipText), findsNothing);

      SharedPreferences.setMockInitialValues({
        offerDisplayPrefsKeyFor(testAccount): '{"off":["typingSuggestions"]}',
      });
      await pumpOffers(
        tester,
        const TypedOfferProbe(listId: testListId, typed: 'Milch'),
        overrides: offersOn(region: null),
      );
      expect(find.text(postcodeChipText), findsNothing);
    });

    testWidgets('openPostcodeHint opens the region setting from the add '
        'field, and the chip is gone for the session', (tester) async {
      final router = await pumpOffers(
        tester,
        const TypedOfferProbe(listId: testListId, typed: 'Milch'),
        overrides: offersOn(region: null),
      );
      await tester.tap(find.text(postcodeChipText));
      await tester.pumpAndSettle();

      expect(find.byType(RegionScreen), findsOneWidget);
      expect(_topUri(router).queryParameters['from'], 'panel');

      router.pop();
      await tester.pumpAndSettle();
      expect(find.byType(RegionScreen), findsNothing);
      expect(find.text(postcodeChipText), findsNothing);
    });
  });
}

/// The uri of the page on top: a pushed page's own uri (go_router keeps the
/// base uri on the match list after an imperative push).
Uri _topUri(GoRouter router) {
  final config = router.routerDelegate.currentConfiguration;
  final last = config.last;
  return last is ImperativeRouteMatch ? last.matches.uri : config.uri;
}
