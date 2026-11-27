// F3 task D: lists without a market get a clear "Markt wählen" row on the
// weekly offers page instead of a wrong "nothing on offer" line.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shoply/presentation/providers/app_flags_provider.dart';
import 'package:shoply/presentation/providers/list_offer_prefs_provider.dart';
import 'package:shoply/presentation/providers/offer_display_prefs_provider.dart';
import 'package:shoply/presentation/providers/offer_lookup_provider.dart';
import 'package:shoply/presentation/providers/price_comparison_provider.dart';
import 'package:shoply/presentation/providers/region_provider.dart';
import 'package:shoply/presentation/providers/store_for_list_provider.dart';
import 'package:shoply/presentation/providers/weekly_offers_provider.dart';
import 'package:shoply/presentation/screens/offers/store_picker_screen.dart';
import 'package:shoply/presentation/screens/offers/weekly_offers_screen.dart';

import 'offer_test_harness.dart';

const _emptyTitle = 'Gerade nichts von deinen Listen im Angebot.';
const _hintAll = 'Markt für Wocheneinkauf wählen, um Angebote zu sehen';

WeeklyListSection _section() => WeeklyListSection(
  listId: 'with-store',
  listName: 'Wocheneinkauf',
  chainId: 'lidl',
  entries: const [],
  complete: true,
  fetchedAt: DateTime(2026, 11, 7, 9, 30),
  itemNames: const ['Milch'],
);

List<Override> _base({
  required List<ListWithoutStore> without,
  List<WeeklyListSection> sections = const [],
}) => [
  ...offersOn(),
  weeklyListSectionsProvider.overrideWith((ref) async => sections),
  weeklyListsWithoutStoreProvider.overrideWith((ref) => without),
];

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('weeklyListsWithoutStoreProvider', () {
    test('lists with open items, no market, not hidden', () async {
      SharedPreferences.setMockInitialValues({
        hiddenOfferListsKeyFor(testAccount): ['hidden'],
      });
      final c = ProviderContainer(
        overrides: [
          offersRemoteEnabledProvider.overrideWithValue(true),
          offersAvailableProvider.overrideWithValue(true),
          offerAccountIdProvider.overrideWithValue(testAccount),
          regionProvider.overrideWithValue(testRegion),
          offerDealListIdsProvider.overrideWith(
            (ref) => ['with-store', 'no-store', 'hidden'],
          ),
          storeForListProvider.overrideWith(
            (ref, id) => id == 'with-store' ? storeInfoForChain('lidl') : null,
          ),
          offerListNameProvider.overrideWith((ref, id) => 'Name $id'),
        ],
      );
      addTearDown(c.dispose);
      c.listen(weeklyListsWithoutStoreProvider, (_, __) {});
      expect(
        c.read(weeklyListsWithoutStoreProvider),
        isEmpty,
        reason: 'hidden lists still loading',
      );
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      final rows = c.read(weeklyListsWithoutStoreProvider);
      expect(rows.map((r) => r.listId), ['no-store']);
      expect(rows.single.listName, 'Name no-store');
    });
  });

  group('S10 "Deine Listen" without a market', () {
    testWidgets('hint row with the list name, no "nothing on offer"; tap '
        'opens the store picker for that list', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpOfferScreen(
        tester,
        const WeeklyOffersScreen(),
        overrides: _base(
          without: const [
            ListWithoutStore(listId: 'l-1', listName: 'Wocheneinkauf'),
          ],
        ),
      );
      expect(find.text(_hintAll), findsOneWidget);
      expect(find.text(_emptyTitle), findsNothing);
      expect(find.bySemanticsLabel(RegExp(_hintAll)), findsWidgets);
      await tester.tap(find.text(_hintAll));
      await tester.pumpAndSettle();
      expect(find.byType(StorePickerScreen), findsOneWidget);
      expect(
        tester.widget<StorePickerScreen>(find.byType(StorePickerScreen)).listId,
        'l-1',
      );
      handle.dispose();
    });

    testWidgets('one list with a market and no offers + one without: both '
        'the hint and the empty text', (tester) async {
      await pumpOfferScreen(
        tester,
        const WeeklyOffersScreen(),
        overrides: _base(
          sections: [_section()],
          without: const [
            ListWithoutStore(listId: 'l-2', listName: 'Drogerie'),
          ],
        ),
      );
      expect(
        find.text('Markt für Drogerie wählen, um Angebote zu sehen'),
        findsOneWidget,
      );
      expect(find.text(_emptyTitle), findsOneWidget);
    });

    testWidgets('no list at all keeps the empty text and shows no hint', (
      tester,
    ) async {
      await pumpOfferScreen(
        tester,
        const WeeklyOffersScreen(),
        overrides: _base(without: const []),
      );
      expect(find.text(_emptyTitle), findsOneWidget);
      expect(find.textContaining('Markt für'), findsNothing);
    });

    testWidgets('English wording', (tester) async {
      await pumpOfferScreen(
        tester,
        const WeeklyOffersScreen(),
        locale: const Locale('en'),
        overrides: _base(
          without: const [ListWithoutStore(listId: 'l-1', listName: 'Weekly')],
        ),
      );
      expect(
        find.text('Choose a store for Weekly to see its offers'),
        findsOneWidget,
      );
    });
    testWidgets('empty list name: generic sentence, no double space', (
      tester,
    ) async {
      await pumpOfferScreen(
        tester,
        const WeeklyOffersScreen(),
        overrides: _base(
          without: const [ListWithoutStore(listId: 'l-1', listName: ' ')],
        ),
      );
      expect(
        find.text('Markt für diese Liste wählen, um Angebote zu sehen'),
        findsOneWidget,
      );
    });

    group('with a market chip', () {
      setUp(
        () => SharedPreferences.setMockInitialValues({
          offerDisplayPrefsKeyFor(testAccount): jsonEncode({
            'favorites': ['rewe'],
          }),
        }),
      );

      testWidgets('chosen market has no sections, only no-market lists: the '
          'empty text, never a blank body', (tester) async {
        await pumpOfferScreen(
          tester,
          const WeeklyOffersScreen(),
          overrides: _base(
            without: const [
              ListWithoutStore(listId: 'l-1', listName: 'Wocheneinkauf'),
            ],
          ),
        );
        expect(find.text(_hintAll), findsOneWidget);
        await tester.tap(find.text('REWE'));
        await tester.pumpAndSettle();
        expect(find.text(_hintAll), findsNothing);
        expect(find.text(_emptyTitle), findsOneWidget);
      });

      testWidgets('lists with a market only at another chain: the empty '
          'text', (tester) async {
        await pumpOfferScreen(
          tester,
          const WeeklyOffersScreen(),
          overrides: _base(
            sections: [_section()],
            without: const [
              ListWithoutStore(listId: 'l-2', listName: 'Drogerie'),
            ],
          ),
        );
        await tester.tap(find.text('REWE'));
        await tester.pumpAndSettle();
        expect(find.text(_emptyTitle), findsOneWidget);
        expect(find.textContaining('Markt für'), findsNothing);
      });
    });

    testWidgets('a hidden list without a market shows no row (screen)', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        hiddenOfferListsKeyFor(testAccount): ['hidden'],
      });
      await pumpOfferScreen(
        tester,
        const WeeklyOffersScreen(),
        overrides: [
          ...offersOn(realNoStoreLists: true),
          weeklyListSectionsProvider.overrideWith((ref) async => const []),
          offerDealListIdsProvider.overrideWith((ref) => ['hidden', 'shown']),
          storeForListProvider.overrideWith((ref, id) => null),
          offerListNameProvider.overrideWith(
            (ref, id) => id == 'hidden' ? 'Versteckt' : 'Sichtbar',
          ),
        ],
      );
      expect(
        find.text('Markt für Sichtbar wählen, um Angebote zu sehen'),
        findsOneWidget,
      );
      expect(find.textContaining('Versteckt'), findsNothing);
    });
  });
}
