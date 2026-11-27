// Layout matrix for the "Markt wählen, um Angebote zu sehen" rows of S10
// (F3 task D): long list names wrap at AX sizes, nothing is clipped.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shoply/presentation/providers/weekly_offers_provider.dart';
import 'package:shoply/presentation/screens/offers/weekly_offers_screen.dart';

import '../../../screens/offers/offer_test_harness.dart';
import '../../layout_matrix.dart';

Widget _de(Widget child, {List<Override> overrides = const []}) =>
    ProviderScope(
      overrides: overrides,
      child: Builder(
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
      ),
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  layoutMatrix(
    'S10 hint rows for lists without a market',
    (context) => SizedBox.expand(
      child: _de(
        const WeeklyOffersScreen(),
        overrides: [
          ...offersOn(),
          weeklyListSectionsProvider.overrideWith((ref) async => const []),
          weeklyListsWithoutStoreProvider.overrideWith(
            (ref) => const [
              ListWithoutStore(
                listId: 'a',
                listName: 'Wocheneinkauf für das Wochenende mit der Familie',
              ),
              ListWithoutStore(listId: 'b', listName: 'Drogerie'),
            ],
          ),
        ],
      ),
    ),
    afterPump: (tester) async {
      await tester.pumpAndSettle();
      expect(
        find.textContaining('wählen, um Angebote zu sehen', skipOffstage: false),
        findsWidgets,
      );
    },
  );
}
