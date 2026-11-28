// O1 audit fixes on "Angebote der Woche" (S10): the search keeps its last
// hits while the next one loads (audit-ios P1-1), offer rows swipe and open
// their context menu through the house RowActions, also under Reduce
// Motion (P1-2, P2-9), "Nicht interessiert" folds the row away (P2-4), a
// skeleton while the region loads (P2-3), the one-day rhythm and the short
// "Oft gekauft" title (audit-mother P2-11, P3-19), and a word before the
// postcode screen when no location was found (audit-mother P3-12).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shoply/core/localization/app_translations.dart';
import 'package:shoply/data/models/store_offer.dart';
import 'package:shoply/presentation/providers/offer_lookup_provider.dart';
import 'package:shoply/presentation/providers/region_provider.dart';
import 'package:shoply/presentation/providers/weekly_offers_provider.dart';
import 'package:shoply/presentation/screens/offers/list_target_menu.dart';
import 'package:shoply/presentation/screens/offers/offer_detail_screen.dart';
import 'package:shoply/presentation/screens/offers/region_screen.dart';
import 'package:shoply/presentation/screens/offers/weekly_offers_screen.dart';
import 'package:shoply/presentation/screens/offers/widgets/offer_swipe.dart';
import 'package:shoply/presentation/screens/offers/widgets/spring_collapse.dart';
import 'package:shoply/presentation/widgets/design/row_actions.dart';
import 'package:shoply/presentation/widgets/design/skeleton.dart';

import 'offer_test_harness.dart';

final _milk = testItem('a', 'Milch');
final _offer = testOffer(product: 'Weidetrunk 1,5 %', brand: null);

WeeklyListSection _section() => WeeklyListSection(
  listId: testListId,
  listName: 'Wocheneinkauf',
  chainId: 'lidl',
  entries: [ListOfferEntry(item: _milk, offer: _offer)],
  complete: true,
  fetchedAt: DateTime(2026, 11, 7, 9, 30),
  itemNames: const ['Milch'],
);

RegularOffer _regular({int days = 10}) => RegularOffer(
  name: 'Haferflocken',
  offer: testOffer(id: 40, product: 'Zarte Haferflocken', brand: null),
  chainId: 'lidl',
  averageDays: days,
);

List<Override> _on({
  RecordingItemsNotifier? notifier,
  RegularOffers regulars = RegularOffers.none,
  List<StoreOffer> search = const [],
}) => [
  ...offersOn(items: [_milk], notifier: notifier),
  weeklyListSectionsProvider.overrideWith((ref) async => [_section()]),
  regularOffersProvider.overrideWith((ref) async => regulars),
  weeklyOfferSearchProvider.overrideWith((ref, key) async => search),
  offerTargetListsProvider.overrideWith(
    (ref) => const [OfferTargetList(id: testListId, name: 'Wocheneinkauf')],
  ),
  cachedStoreOfListProvider.overrideWith(
    (ref, id) => id == testListId ? 'lidl' : null,
  ),
];

void _tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(390 * 3, 1600 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

void _reduceMotion(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

/// The undo action of the toasts, whatever its wording.
final _undo = AppTranslations.get('common_undo', 'de');

/// The action surface a swiped-away row folds under.
final _leaving = find.byKey(const ValueKey('offer-row-leaving'));

/// Height of the one folding "Oft gekauft" row.
double _foldHeight(WidgetTester tester) =>
    tester.getSize(find.byType(SpringCollapse)).height;

/// Pumps frames until the swipe has run its action and the row leaves.
Future<void> _pumpUntilLeaving(WidgetTester tester) async {
  for (var i = 0; i < 120 && _leaving.evaluate().isEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
  expect(_leaving, findsOneWidget, reason: 'the swipe ran its action');
}

Set<String> _actionsOf(Pattern label) {
  final node = find.semantics.byLabel(label).evaluate().single;
  final ids = node.getSemanticsData().customSemanticsActionIds ?? const [];
  return {for (final id in ids) CustomSemanticsAction.getAction(id)!.label!};
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('search (audit-ios P1-1)', () {
    testWidgets('a new search keeps the last hits, dimmed, no skeleton', (
      tester,
    ) async {
      _tall(tester);
      final next = Completer<List<StoreOffer>>();
      await pumpOfferScreen(
        tester,
        const WeeklyOffersScreen(query: 'Milch'),
        overrides: [
          ..._on(),
          weeklyOfferSearchProvider.overrideWith(
            (ref, key) => key.query == 'Milch'
                ? Future.value([
                    testOffer(id: 2, product: 'Milch Lidl', brand: null),
                  ])
                : next.future,
          ),
        ],
      );
      expect(find.text('Milch Lidl'), findsOneWidget);
      SliverAnimatedOpacity fade() => tester.widget<SliverAnimatedOpacity>(
        find.byType(SliverAnimatedOpacity),
      );
      expect(fade().opacity, 1);

      await tester.enterText(find.byType(EditableText), 'Milchreis');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(SkeletonSection), findsNothing);
      expect(find.text('Milch Lidl'), findsOneWidget, reason: 'old hits stay');
      expect(fade().opacity, lessThan(1), reason: 'dimmed while it loads');

      next.complete([testOffer(id: 3, product: 'Milchreis Lidl', brand: null)]);
      await tester.pumpAndSettle();
      expect(find.text('Milch Lidl'), findsNothing);
      expect(find.text('Milchreis Lidl'), findsOneWidget);
      expect(fade().opacity, 1);
    });

    testWidgets('the very first search shows the skeleton', (tester) async {
      final pending = Completer<List<StoreOffer>>();
      await pumpOfferScreen(
        tester,
        const WeeklyOffersScreen(query: 'Milch'),
        overrides: [
          ..._on(),
          weeklyOfferSearchProvider.overrideWith((ref, key) => pending.future),
        ],
        settle: false,
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(SkeletonSection), findsOneWidget);
      pending.complete(const []);
      await tester.pumpAndSettle();
      expect(find.byType(SkeletonSection), findsNothing);
    });

    testWidgets('typing hides the segment; clearing brings the lists back', (
      tester,
    ) async {
      _tall(tester);
      await pumpOfferScreen(
        tester,
        const WeeklyOffersScreen(),
        overrides: _on(),
      );
      expect(find.text('Deine Listen'), findsOneWidget);
      expect(find.text('Weidetrunk 1,5 %'), findsOneWidget);
      await tester.enterText(find.byType(EditableText), 'Hu');
      await tester.pumpAndSettle();
      expect(find.text('Deine Listen'), findsNothing);
      expect(find.text('Weidetrunk 1,5 %'), findsNothing);
      await tester.enterText(find.byType(EditableText), '');
      await tester.pumpAndSettle();
      expect(find.text('Deine Listen'), findsOneWidget);
      expect(find.text('Weidetrunk 1,5 %'), findsOneWidget);
    });
  });

  group('swipe and menu (audit-ios P1-2, P2-9)', () {
    testWidgets('a short swipe leaves "Auf die Liste" open; a tap runs it', (
      tester,
    ) async {
      _tall(tester);
      final notifier = RecordingItemsNotifier([_milk]);
      await pumpOfferScreen(
        tester,
        const WeeklyOffersScreen(),
        overrides: _on(notifier: notifier),
      );
      expect(find.byType(Dismissible), findsNothing);
      expect(find.byType(RowActions), findsOneWidget);
      await tester.timedDrag(
        find.text('Weidetrunk 1,5 %'),
        const Offset(100, 0),
        const Duration(seconds: 1),
      );
      await tester.pumpAndSettle();
      expect(find.text('Auf die Liste'), findsOneWidget, reason: 'stays open');
      expect(notifier.updates, isEmpty);
      await tester.tap(find.text('Auf die Liste'));
      await tester.pumpAndSettle();
      expect(notifier.updates.single.$1, _milk.id);
    });

    testWidgets('a full swipe adds and the row springs back', (tester) async {
      _tall(tester);
      final notifier = RecordingItemsNotifier([_milk]);
      await pumpOfferScreen(
        tester,
        const WeeklyOffersScreen(),
        overrides: _on(notifier: notifier),
      );
      final start = tester.getTopLeft(find.text('Weidetrunk 1,5 %'));
      await tester.drag(find.text('Weidetrunk 1,5 %'), const Offset(600, 0));
      await tester.pumpAndSettle();
      expect(notifier.updates.single.$1, _milk.id);
      expect(
        find.text('Angebot an Milch auf Wocheneinkauf angehängt'),
        findsOneWidget,
      );
      expect(tester.getTopLeft(find.text('Weidetrunk 1,5 %')), start);
    });

    testWidgets('under Reduce Motion the swipe is still there', (tester) async {
      _tall(tester);
      _reduceMotion(tester);
      await pumpOfferScreen(
        tester,
        const WeeklyOffersScreen(regulars: true),
        overrides: _on(
          regulars: RegularOffers(hasStats: true, offers: [_regular()]),
        ),
      );
      await tester.timedDrag(
        find.text('Zarte Haferflocken'),
        const Offset(-100, 0),
        const Duration(seconds: 1),
      );
      await tester.pumpAndSettle();
      expect(find.text('Nicht interessiert'), findsOneWidget);

      await tester.tap(find.text('Nicht interessiert'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Zarte Haferflocken'), findsNothing);
      expect(find.textContaining('Ausgeblendet bis'), findsOneWidget);
    });

    testWidgets('"Deine Listen": long press opens the menu with the row', (
      tester,
    ) async {
      _tall(tester);
      await pumpOfferScreen(
        tester,
        const WeeklyOffersScreen(),
        overrides: _on(),
      );
      await tester.longPress(find.text('Weidetrunk 1,5 %'));
      await tester.pumpAndSettle();
      expect(find.text('Auf die Liste'), findsOneWidget);
      expect(find.text('Angebot ansehen'), findsOneWidget);
      expect(find.text('Nicht interessiert'), findsNothing);
      expect(
        find.text('Weidetrunk 1,5 %'),
        findsNWidgets(2),
        reason: 'the row lifted over the dimmed screen',
      );
      await tester.tap(find.text('Angebot ansehen'));
      await tester.pumpAndSettle();
      expect(find.byType(OfferDetailScreen), findsOneWidget);
    });

    testWidgets('"Oft gekauft": the menu has "Nicht interessiert"', (
      tester,
    ) async {
      _tall(tester);
      await pumpOfferScreen(
        tester,
        const WeeklyOffersScreen(regulars: true),
        overrides: _on(
          regulars: RegularOffers(hasStats: true, offers: [_regular()]),
        ),
      );
      await tester.longPress(find.text('Zarte Haferflocken'));
      await tester.pumpAndSettle();
      expect(find.text('Auf die Liste'), findsOneWidget);
      expect(find.text('Angebot ansehen'), findsOneWidget);
      await tester.tap(find.text('Nicht interessiert'));
      await tester.pumpAndSettle();
      expect(find.text('Zarte Haferflocken'), findsNothing);
      expect(find.textContaining('Ausgeblendet bis'), findsOneWidget);
    });

    testWidgets('VoiceOver keeps the same actions on the rows', (tester) async {
      _tall(tester);
      final handle = tester.ensureSemantics();
      await pumpOfferScreen(
        tester,
        const WeeklyOffersScreen(),
        overrides: _on(),
      );
      expect(_actionsOf(RegExp('^Weidetrunk')), {'Auf die Liste'});

      await pumpOfferScreen(
        tester,
        const WeeklyOffersScreen(regulars: true),
        overrides: _on(
          regulars: RegularOffers(hasStats: true, offers: [_regular()]),
        ),
      );
      expect(_actionsOf(RegExp('^Zarte Haferflocken')), {
        'Auf die Liste',
        'Nicht interessiert',
      });
      handle.dispose();
    });
  });

  group('"Nicht interessiert" folds the row away (audit-ios P2-4)', () {
    testWidgets('from VoiceOver: folds in place, then leaves; undo returns', (
      tester,
    ) async {
      _tall(tester);
      final handle = tester.ensureSemantics();
      await pumpOfferScreen(
        tester,
        const WeeklyOffersScreen(regulars: true),
        overrides: _on(
          regulars: RegularOffers(hasStats: true, offers: [_regular()]),
        ),
      );
      tester.semantics.customAction(
        find.semantics.byLabel(RegExp('^Zarte Haferflocken')),
        CustomSemanticsAction(label: 'Nicht interessiert'),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.text('Zarte Haferflocken'), findsOneWidget, reason: 'folds');
      final fade = tester.widget<FadeTransition>(
        find
            .descendant(
              of: find.byType(SpringCollapse),
              matching: find.byType(FadeTransition),
            )
            .first,
      );
      expect(fade.opacity.value, inExclusiveRange(0, 1));

      await tester.pumpAndSettle();
      expect(find.text('Zarte Haferflocken'), findsNothing);
      expect(find.byType(SpringCollapse), findsNothing, reason: 'dropped');

      await tester.tap(find.text(_undo));
      await tester.pumpAndSettle();
      expect(find.text('Zarte Haferflocken'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('full swipe: the action surface stays while the row folds', (
      tester,
    ) async {
      _tall(tester);
      await pumpOfferScreen(
        tester,
        const WeeklyOffersScreen(regulars: true),
        overrides: _on(
          regulars: RegularOffers(hasStats: true, offers: [_regular()]),
        ),
      );
      final full = _foldHeight(tester);
      await tester.drag(find.text('Zarte Haferflocken'), const Offset(-600, 0));
      // The row slides out, the action runs, then the fold starts.
      await _pumpUntilLeaving(tester);
      await tester.pump(const Duration(milliseconds: 60));
      expect(_foldHeight(tester), inExclusiveRange(0, full), reason: 'folds');
      expect(
        find.descendant(
          of: _leaving,
          matching: find.text('Nicht interessiert'),
        ),
        findsOneWidget,
        reason: 'the action surface covers the row, no empty gap',
      );
      final surface = tester.getRect(_leaving);
      final row = tester.getRect(find.byType(SpringCollapse));
      expect(surface.width, row.width, reason: 'over the whole row');

      await tester.pumpAndSettle();
      expect(_leaving, findsNothing);
      expect(find.text('Zarte Haferflocken'), findsNothing);
      expect(find.textContaining('Ausgeblendet bis'), findsOneWidget);

      await tester.tap(find.text(_undo));
      await tester.pumpAndSettle();
      expect(find.text('Zarte Haferflocken'), findsOneWidget);
      expect(_leaving, findsNothing);
    });

    testWidgets('a tap on the open "Nicht interessiert": same fold', (
      tester,
    ) async {
      _tall(tester);
      await pumpOfferScreen(
        tester,
        const WeeklyOffersScreen(regulars: true),
        overrides: _on(
          regulars: RegularOffers(hasStats: true, offers: [_regular()]),
        ),
      );
      final full = _foldHeight(tester);
      await tester.timedDrag(
        find.text('Zarte Haferflocken'),
        const Offset(-100, 0),
        const Duration(seconds: 1),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nicht interessiert'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(_leaving, findsOneWidget);
      expect(_foldHeight(tester), inExclusiveRange(0, full));
      await tester.pumpAndSettle();
      expect(_leaving, findsNothing);
      expect(find.text('Zarte Haferflocken'), findsNothing);
    });

    testWidgets('undo during the fold unfolds the row from where it is', (
      tester,
    ) async {
      _tall(tester);
      final handle = tester.ensureSemantics();
      await pumpOfferScreen(
        tester,
        const WeeklyOffersScreen(regulars: true),
        overrides: _on(
          regulars: RegularOffers(hasStats: true, offers: [_regular()]),
        ),
      );
      final full = _foldHeight(tester);
      tester.semantics.customAction(
        find.semantics.byLabel(RegExp('^Zarte Haferflocken')),
        CustomSemanticsAction(label: 'Nicht interessiert'),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(_foldHeight(tester), inExclusiveRange(0, full), reason: 'mid');
      await tester.tap(find.text(_undo));
      await tester.pumpAndSettle();
      expect(_foldHeight(tester), full);
      expect(find.text('Zarte Haferflocken'), findsOneWidget);
      handle.dispose();
    });

    testWidgets(
      'a leaving row: surface on top, row out of touch and VoiceOver',
      (tester) async {
        final handle = tester.ensureSemantics();
        var taps = 0;
        await pumpOffers(
          tester,
          SizedBox(
            width: 300,
            child: OfferRowActions(
              onAdd: () {},
              onView: () {},
              onNotInterested: (_) {},
              swipedAway: true,
              child: GestureDetector(
                onTap: () => taps++,
                child: const SizedBox(height: 60, child: Text('Zeile')),
              ),
            ),
          ),
        );
        expect(_leaving, findsOneWidget);
        expect(
          tester.getSize(_leaving),
          const Size(300, 60),
          reason: 'row size',
        );
        expect(find.bySemanticsLabel('Zeile'), findsNothing);
        await tester.tap(_leaving, warnIfMissed: false);
        expect(taps, 0);
        handle.dispose();
      },
    );
  });

  group('texts and states', () {
    testWidgets('while the region loads: a skeleton, not a blank page', (
      tester,
    ) async {
      await pumpOfferScreen(
        tester,
        const WeeklyOffersScreen(),
        overrides: [
          regionLoadedProvider.overrideWithValue(false),
          regionProvider.overrideWithValue(null),
        ],
        settle: false,
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Angebote der Woche'), findsOneWidget);
      expect(find.byType(SkeletonSection), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a one-day rhythm says "jeden Tag", not "alle 1 Tage"', (
      tester,
    ) async {
      _tall(tester);
      await pumpOfferScreen(
        tester,
        const WeeklyOffersScreen(regulars: true),
        overrides: _on(
          regulars: RegularOffers(hasStats: true, offers: [_regular(days: 1)]),
        ),
      );
      expect(find.text('Lidl · du kaufst das etwa jeden Tag'), findsOneWidget);
      expect(find.textContaining('alle 1 Tage'), findsNothing);
    });

    testWidgets('"Oft gekauft" without stats: short title, then the why', (
      tester,
    ) async {
      _tall(tester);
      await pumpOfferScreen(
        tester,
        const WeeklyOffersScreen(regulars: true),
        overrides: _on(),
      );
      expect(find.text('Noch zu wenig Einkäufe'), findsOneWidget);
      expect(
        find.textContaining('Nach ein paar Einkäufen siehst du hier'),
        findsOneWidget,
      );
    });

    testWidgets('no location found: it says so, then the postcode screen', (
      tester,
    ) async {
      _tall(tester);
      final lookup = FakeRegionLookup();
      await pumpOfferScreen(
        tester,
        const WeeklyOffersScreen(),
        overrides: offersWithRegion(lookup),
      );
      expect(find.text('Wo kaufst du ein?'), findsOneWidget);
      await tester.tap(find.text('Standort verwenden'));
      await tester.pumpAndSettle();
      expect(lookup.locates, 1);
      expect(find.byType(RegionScreen), findsOneWidget);
      expect(
        find.text(
          'Standort gerade nicht verfügbar. Gib deine Postleitzahl ein.',
        ),
        findsWidgets,
      );
    });
  });

  testWidgets('OfferRowActions: swipe only to the end without a hide', (
    tester,
  ) async {
    await pumpOffers(
      tester,
      Builder(
        builder: (context) => OfferRowActions(
          onAdd: () {},
          onView: () {},
          child: const SizedBox(height: 60, width: 300),
        ),
      ),
    );
    final actions = tester.widget<RowActions>(find.byType(RowActions));
    expect(
      [for (final a in actions.leadingActions) a.label],
      ['Auf die Liste'],
    );
    expect(actions.trailingActions, isEmpty);
    expect(actions.exposeSemantics, isFalse, reason: 'the row has them');
    expect(actions.menuPreview, isNotNull);
  });
}
