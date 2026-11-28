// Layout matrix (widths 320-440 pt, text 1.0-3.1, bold, dark, contrast) for
// the rows and states the O2 audit fixes changed, in German where the texts
// are longest: the text rows and "Standort verwenden" with their pressed
// highlight, "Markt wählen" with a search that finds nothing (the message
// and "Kein Markt" below it), "Postleitzahl" with the typing hint, and
// "Meine Märkte" with two markets and the sorting note.
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shoply/presentation/providers/offer_display_prefs_provider.dart';
import 'package:shoply/presentation/screens/offers/favorite_markets_screen.dart';
import 'package:shoply/presentation/screens/offers/list_offers_screen.dart';
import 'package:shoply/presentation/screens/offers/region_screen.dart';
import 'package:shoply/presentation/screens/offers/store_picker_screen.dart';
import 'package:shoply/presentation/screens/offers/widgets/region_rows.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/inset_section.dart';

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

void main() {
  setUp(
    () => SharedPreferences.setMockInitialValues({
      offerDisplayPrefsKeyFor(testAccount): jsonEncode({
        'favorites': ['lidl', 'aldi-sued'],
      }),
    }),
  );

  layoutMatrix('OfferTextRow and UseLocationRow', (context) {
    return _de(
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          InsetSection(
            children: [
              OfferTextRow(label: 'Alle Angebote der Woche', onTap: () {}),
              OfferTextRow(
                label: 'Angebote für diese Liste ausblenden',
                icon: AvoIcons.eyeSlash,
                onTap: () {},
              ),
            ],
          ),
          const SizedBox(height: 24),
          InsetSection(
            children: [
              UseLocationRow(
                title: 'Standort verwenden',
                subtitle:
                    'Fragt einmal nach deinem Standort. Gespeichert wird nur '
                    'die Postleitzahl.',
                onTap: () {},
              ),
              const UseLocationRow(
                title: 'Standort verwenden',
                subtitle: 'Aktuell: 79098 Freiburg im Breisgau',
                onTap: null,
                locating: true,
                locatingLabel: 'Standort wird ermittelt',
              ),
            ],
          ),
        ],
      ),
    );
  }, scrollable: true);

  layoutMatrix(
    'StorePickerScreen (S2), a search without a hit',
    (context) => SizedBox.expand(
      child: _de(
        const StorePickerScreen(listId: testListId),
        overrides: offersOn(),
      ),
    ),
    afterPump: (tester) async {
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText), 'Hofladen Sonnenhof');
      await tester.pumpAndSettle();
      expect(find.text('Kein Markt', skipOffstage: false), findsOneWidget);
      expect(
        find.textContaining('Du kannst auch „Kein Markt“ wählen.'),
        findsOneWidget,
      );
    },
  );

  layoutMatrix(
    'RegionScreen (S11) with the typing hint',
    (context) => SizedBox.expand(
      child: _de(
        const RegionScreen(fullScreen: true),
        overrides: offersWithRegion(FakeRegionLookup()),
      ),
    ),
    afterPump: (tester) async {
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText), '7909');
      await tester.pump();
      expect(find.text('Gib 5 Ziffern ein.', skipOffstage: false), findsOneWidget);
    },
  );

  layoutMatrix(
    'FavoriteMarketsScreen (S13) with two markets',
    (context) => SizedBox.expand(
      child: _de(const FavoriteMarketsScreen(), overrides: offersOn()),
    ),
    afterPump: (tester) async {
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Zum Sortieren', skipOffstage: false),
        findsOneWidget,
      );
    },
  );
}
