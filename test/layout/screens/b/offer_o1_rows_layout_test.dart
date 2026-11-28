// Layout matrix (widths 320-440 pt, text 1.0-3.1, bold, dark, contrast) for
// the rows and states O1 changed on "Angebote der Woche" (S10): offer rows
// with the plus on top of the pressable row inside RowActions, the
// "Oft gekauft" row with the one-day rhythm, the short title without
// stats, and the skeleton while the region loads. No overflow, no clipped
// text, in German.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shoply/presentation/providers/region_provider.dart';
import 'package:shoply/presentation/providers/weekly_offers_provider.dart';
import 'package:shoply/presentation/screens/offers/weekly_offers_screen.dart';
import 'package:shoply/presentation/screens/offers/widgets/offer_entry_row.dart';
import 'package:shoply/presentation/screens/offers/widgets/offer_swipe.dart';
import 'package:shoply/presentation/widgets/design/inset_section.dart';
import 'package:shoply/presentation/widgets/design/skeleton.dart';

import '../../../screens/offers/offer_test_harness.dart';
import '../../layout_matrix.dart';

/// [child] in German with the providers of [overrides].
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

/// Saved choices and providers load over a few frames; then [text] is there.
Future<void> Function(WidgetTester) _shows(String text) => (tester) async {
  await tester.pumpAndSettle();
  expect(find.textContaining(text, skipOffstage: false), findsWidgets);
};

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final long = testOffer(
    product: 'Haferdrink Barista Edition ungesüßt mit Calcium',
    brand: 'Vemondo',
    referencePrice: 1.29,
    price: 1.29,
    oldPrice: 1.79,
    validTo: DateTime.now().add(const Duration(days: 1)),
  );

  layoutMatrix(
    'O1 offer rows with a plus inside OfferRowActions',
    (context) {
      Widget row({required bool hide, bool plus = true}) => Builder(
        builder: (context) => OfferRowActions(
          onAdd: () {},
          onView: () {},
          onNotInterested: hide ? (_) {} : null,
          child: offerEntryRow(
            context,
            offer: long,
            title: 'Vemondo Haferdrink Barista Edition ungesüßt mit Calcium',
            lines: [
              OfferLines.details(long, 'de')!,
              OfferLines.flag(long, 'de')!,
            ],
            symbol: Icons.local_drink_outlined,
            onTap: () {},
            onAdd: plus ? (_) {} : null,
            addLabel: 'Haferdrink, Auf die Liste',
            actions: {'Auf die Liste': () {}},
          ),
        ),
      );
      return _de(
        InsetSection(
          children: [
            row(hide: false),
            row(hide: true),
            row(hide: false, plus: false),
          ],
        ),
      );
    },
    scrollable: true,
    afterPump: _shows('endet morgen'),
  );

  layoutMatrix('O1 S10 Oft gekauft, one-day rhythm', (context) {
    return SizedBox.expand(
      child: _de(
        const WeeklyOffersScreen(regulars: true),
        overrides: [
          ...offersOn(),
          weeklyListSectionsProvider.overrideWith((ref) async => const []),
          regularOffersProvider.overrideWith(
            (ref) async => RegularOffers(
              hasStats: true,
              offers: [
                RegularOffer(
                  name: 'Kichererbsen',
                  offer: testOffer(
                    id: 41,
                    product: 'Kichererbsen in Bio-Qualität, abgetropft',
                    brand: 'Freshona',
                    retailer: 'netto-marken-discount',
                  ),
                  chainId: 'netto-marken-discount',
                  averageDays: 1,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }, afterPump: _shows('jeden Tag'));

  layoutMatrix(
    'O1 S10 Oft gekauft without stats',
    (context) {
      return SizedBox.expand(
        child: _de(
          const WeeklyOffersScreen(regulars: true),
          overrides: [
            ...offersOn(),
            weeklyListSectionsProvider.overrideWith((ref) async => const []),
          ],
        ),
      );
    },
    afterPump: _shows('Nach ein paar Einkäufen'),
  );

  layoutMatrix(
    'O1 S10 while the region loads',
    (context) {
      return SizedBox.expand(
        child: _de(
          const WeeklyOffersScreen(),
          overrides: [
            regionLoadedProvider.overrideWithValue(false),
            regionProvider.overrideWithValue(null),
          ],
        ),
      );
    },
    afterPump: (tester) async {
      await tester.pump();
      expect(find.byType(SkeletonSection), findsOneWidget);
    },
  );
}
