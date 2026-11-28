// Layout matrix (widths 320-440 pt, text 1.0-3.1, bold, dark, contrast) for
// the rows audit fix H changed (F3): TripRow on its own layout (amount
// beside or below, the retry line, the sync mark), V8 with "Erledigt"
// unfolded, and V5's share rows with "Bezahlt" and "Erinnern" plus the
// article rows with "+".
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shoply/data/models/shopping_history.dart';
import 'package:shoply/data/services/shopping_history_service.dart';
import 'package:shoply/presentation/screens/history/open_balances_screen.dart';
import 'package:shoply/presentation/screens/history/trip_detail_screen.dart';
import 'package:shoply/presentation/screens/history/widgets/trip_row.dart';
import 'package:shoply/presentation/state/auth_provider.dart';
import 'package:shoply/presentation/state/history_view_provider.dart';
import 'package:shoply/presentation/state/trip_history_provider.dart';
import 'package:shoply/presentation/widgets/design/inset_section.dart';

import '../../../data/services/shopping_history_service_test.dart'
    show FakeTripBackend;
import '../../../screens/history/history_test_harness.dart';
import '../../layout_matrix.dart';

Widget _de(Widget child, List<Override> overrides) => ProviderScope(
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

class _StatusController extends TripHistoryController {
  _StatusController(List<ShoppingHistory> trips)
    : super(
        service: ShoppingHistoryService(backend: FakeTripBackend()),
        userId: 'me',
        now: () => histNow,
      ) {
    state = state.copyWith(trips: trips, failed: {'f'}, sending: {'s'});
  }
}

final _rows = [
  histTrip(
    'f',
    histNow.subtract(const Duration(hours: 1)),
    cost: 1234.56,
    listName: 'Wocheneinkauf für die ganze Familie',
    chain: 'netto-marken-discount',
  ),
  histTrip('s', histNow.subtract(const Duration(hours: 2)), cost: 999.99),
  histTrip(
    'x',
    histNow.subtract(const Duration(days: 3)),
    cost: 1234.56,
    listName: 'Grillabend mit den Nachbarn',
    byName: 'Magdalena-Sophie',
    user: 'lena',
    items: 27,
  ),
  histTrip('n', histNow.subtract(const Duration(days: 5)), chain: null),
];

void main() {
  late List<Override> full;
  late List<Override> rows;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    full = await HistoryWorld(
      prefs: prefs,
      trips: [
        histTrip(
          't1',
          histNow.subtract(const Duration(hours: 2)),
          cost: 1234.56,
          listName: 'Wocheneinkauf für die ganze Familie',
          lines: const [
            ShoppingHistoryItem(
              id: 'i1',
              historyId: 't1',
              name: 'Gouda in Scheiben, mittelalt, laktosefrei',
              quantity: 2,
            ),
            ShoppingHistoryItem(id: 'i2', historyId: 't1', name: 'Brokkoli', unit: 'kg'),
          ],
        ),
      ],
      lists: [histList('l1', 'Wocheneinkauf für die ganze Familie'), histList('l2', 'Grillabend')],
      shares: [
        histShare('s1', name: 'Magdalena-Sophie'),
        histShare('s4', name: 'Tom', paid: true),
        histShare('s5', name: 'Ali', cents: 123456, paid: true),
      ],
      splits: {
        't1': [
          histSplit('a', user: 'me', name: 'Jannis', cents: 61728, paid: true),
          histSplit('b', user: 'lena', name: 'Magdalena-Sophie', cents: 61728, position: 1),
        ],
      },
    ).overrides();
    rows = [
      historyClockProvider.overrideWithValue(() => histNow),
      authUserIdProvider.overrideWithValue('me'),
      tripHistoryProvider.overrideWith((ref) => _StatusController(_rows)),
      tripSavingsCentsProvider.overrideWith((ref, id) => id == 'x' ? 320 : null),
      tripDebtProvider.overrideWith(
        (ref, id) => id == 'x'
            ? const TripDebt(owedToMe: true, cents: 61728, name: 'Magdalena-Sophie')
            : null,
      ),
    ];
  });

  layoutMatrix(
    'TripRow: retry line, sync mark, amount with savings and debt',
    (context) => _de(
      InsetSection(
        children: [
          for (final t in _rows)
            TripRow(trip: t, onTap: () {}, onRetry: () {}),
          TripRow(
            trip: _rows.first,
            onTap: () {},
            variant: TripRowVariant.compact,
          ),
        ],
      ),
      rows,
    ),
    scrollable: true,
    afterPump: (tester) async {
      expect(
        find.text('Nicht gespeichert. Zum Wiederholen tippen.'),
        findsOneWidget,
      );
    },
  );

  layoutMatrix(
    'V8 Offene Beträge with "Erledigt" unfolded',
    (context) => _de(const OpenBalancesScreen(showDone: true), full),
    afterPump: (tester) async {
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.textContaining('Erledigt', skipOffstage: false), findsWidgets);
    },
  );

  layoutMatrix(
    'V5 share row with "Bezahlt" and "Erinnern", article rows with "+"',
    (context) => _de(const TripDetailScreen(tripId: 't1'), full),
    afterPump: (tester) async {
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.textContaining('Erinnern', skipOffstage: false), findsWidgets);
    },
  );
}
