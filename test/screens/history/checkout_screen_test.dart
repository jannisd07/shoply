// V1 "Einkauf abschließen" and V3 (verlauf-kosten.md): states, the save
// chain with the success moment and "Widerrufen", and semantics.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shoply/presentation/screens/history/checkout/checkout_data.dart';
import 'package:shoply/presentation/screens/history/checkout/checkout_screen.dart';
import 'package:shoply/presentation/state/trip_history_provider.dart';
import 'package:shoply/presentation/widgets/design/app_button.dart';
import 'package:shoply/presentation/widgets/design/undo_toast.dart';

import '../../data/services/shopping_history_service_test.dart'
    show FakeTripBackend;
import '../../state/trip_history_provider_test.dart' show SlowBackend;
import '../offers/offer_test_harness.dart' show testListId;
import 'checkout_test_harness.dart';

/// What V1 says after an immediate failure (B round 2, audit-mother P1-1):
/// the trip is in the history already and goes again by itself (F3 I3).
const _saveFailed =
    'Noch nicht gespeichert. Der Einkauf steht im Verlauf und wird '
    'automatisch noch einmal gesendet. Bis dahin bleiben deine Artikel '
    'abgehakt.';

/// What V1 says when it completes a trip of the list that still waits
/// (F3 I1).
const _resuming =
    'Ein früherer Einkauf dieser Liste ist noch nicht gespeichert. '
    'Speichern schließt ihn ab.';

/// The "Einkauf speichern" button.
AppButton _saveButton(WidgetTester tester) => tester.widget<AppButton>(
  find.ancestor(
    of: find.text('Einkauf speichern'),
    matching: find.byType(AppButton),
  ),
);

/// A [SlowBackend] that counts checkout calls when they start: the base
/// records them only once its gate opens.
class _CountingSlowBackend extends SlowBackend {
  int started = 0;

  @override
  Future<Map<String, dynamic>> completeTripRpc({
    required String listId,
    required List<String> itemIds,
    String? chainId,
    String? storeSource,
    double? totalCost,
    required bool splitPlanned,
  }) {
    started++;
    return super.completeTripRpc(
      listId: listId,
      itemIds: itemIds,
      chainId: chainId,
      storeSource: storeSource,
      totalCost: totalCost,
      splitPlanned: splitPlanned,
    );
  }
}

const _members = [
  SplitMember(userId: 'me', name: 'Jannis'),
  SplitMember(userId: 'lena', name: 'Lena'),
];

/// Frames for [seconds], so springs and timers both run.
Future<void> pumpFor(WidgetTester tester, double seconds) async {
  for (var i = 0; i < (seconds * 10).round(); i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  testWidgets('shows the cart, the preselected market and the savings', (
    tester,
  ) async {
    final backend = FakeTripBackend();
    await pumpCheckout(
      tester,
      overrides: checkoutOverrides(backend: backend, prefs: prefs),
    );
    await openV1(tester);

    expect(find.text('Einkauf abschließen'), findsOneWidget);
    expect(find.text('2 Artikel im Wagen'), findsOneWidget);
    expect(find.text('1 bleibt auf Wocheneinkauf: Gurken'), findsOneWidget);
    expect(find.text('Lidl'), findsOneWidget);
    expect(find.text('REWE'), findsOneWidget, reason: 'a favourite market');
    expect(find.text('Anderer Markt …'), findsOneWidget);
    expect(find.text('Markt dieser Liste'), findsOneWidget);
    expect(
      find.text('Ca. 3,20 € durch Angebote gespart, laut Händler'),
      findsOneWidget,
    );
    expect(find.text('Einkauf speichern'), findsOneWidget);
    expect(find.text('Kosten teilen'), findsNothing, reason: 'only me');

    // Another market: the offers did not count there.
    await tester.tap(find.text('REWE'));
    await tester.pumpAndSettle();
    expect(find.textContaining('durch Angebote gespart'), findsNothing);
  });

  testWidgets('saving closes V1, shows V3 and offers "Widerrufen"', (
    tester,
  ) async {
    final backend = FakeTripBackend();
    await pumpCheckout(
      tester,
      overrides: checkoutOverrides(backend: backend, prefs: prefs),
    );
    await openV1(tester);

    await tester.enterText(find.byType(EditableText), '42,8');
    await tester.tap(find.text('Einkauf speichern'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Einkauf gespeichert.'), findsOneWidget);
    expect(
      find.text(
        '2 Artikel bei Lidl · ca. 3,20 € durch Angebote gespart, laut Händler',
      ),
      findsOneWidget,
    );
    final call = backend.rpcCalls.single;
    expect(call['items'], ['c0', 'c1']);
    expect(call['chain'], 'lidl');
    expect(call['cost'], 42.8);

    await pumpFor(tester, 2.5); // the moment ends
    expect(CheckoutLaunch.result, isTrue);
    expect(find.text('Einkauf gespeichert'), findsOneWidget);

    await tester.tap(find.text('Widerrufen'));
    await pumpFor(tester, 0.5);
    expect(backend.undoCalls.single, ('trip-1', 'tok'));
    expect(
      find.text('Einkauf widerrufen. Die Artikel sind wieder abgehakt.'),
      findsOneWidget,
    );
    await pumpFor(tester, 12);
  });

  testWidgets('closing without changes returns false at once', (tester) async {
    await pumpCheckout(
      tester,
      overrides: checkoutOverrides(backend: FakeTripBackend(), prefs: prefs),
    );
    await openV1(tester);
    await tester.tap(find.bySemanticsLabel('Zurück'));
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
    expect(CheckoutLaunch.result, isFalse);
  });

  testWidgets('a typed amount asks before closing', (tester) async {
    await pumpCheckout(
      tester,
      overrides: checkoutOverrides(backend: FakeTripBackend(), prefs: prefs),
    );
    await openV1(tester);
    await tester.enterText(find.byType(EditableText), '12');
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Zurück'));
    await tester.pumpAndSettle();
    expect(find.text('Änderungen verwerfen?'), findsOneWidget);
  });

  testWidgets('an invalid amount says why and dims the capsule', (
    tester,
  ) async {
    final backend = FakeTripBackend();
    await pumpCheckout(
      tester,
      overrides: checkoutOverrides(backend: backend, prefs: prefs),
    );
    await openV1(tester);
    await tester.enterText(find.byType(EditableText), '4,567');
    await tester.pump();
    expect(
      find.text('Gib den Betrag als Zahl ein, zum Beispiel 42,80.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Einkauf speichern'));
    await tester.pumpAndSettle();
    expect(backend.rpcCalls, isEmpty);

    await tester.enterText(find.byType(EditableText), '1428');
    await tester.pump();
    expect(find.text('Stimmt der Betrag? 1.428,00 €'), findsOneWidget);
  });

  testWidgets('nothing checked: no trip, back to the list', (tester) async {
    final backend = FakeTripBackend();
    await pumpCheckout(
      tester,
      overrides: checkoutOverrides(
        backend: backend,
        prefs: prefs,
        items: checkoutItems(checked: 0),
      ),
    );
    await openV1(tester);
    expect(find.text('Noch nichts im Wagen.'), findsOneWidget);
    await tester.tap(find.text('Zurück zur Liste'));
    await tester.pumpAndSettle();
    expect(CheckoutLaunch.result, isFalse);
    expect(backend.rpcCalls, isEmpty);
  });

  testWidgets('a member who was faster: V1 stays open and says so', (
    tester,
  ) async {
    final backend = FakeTripBackend(
      answer: {
        'status': 'already_completed',
        'trip_id': 'lena-trip',
        'completed_by_name': 'Lena',
      },
    );
    await pumpCheckout(
      tester,
      overrides: checkoutOverrides(backend: backend, prefs: prefs),
    );
    await openV1(tester);
    await tester.tap(find.text('Einkauf speichern'));
    await tester.pumpAndSettle();
    expect(
      find.text('Lena hat diesen Einkauf gerade abgeschlossen.'),
      findsOneWidget,
    );
    expect(find.text('Zurück zur Liste'), findsOneWidget);
    await tester.tap(find.text('Zum Verlauf'));
    await tester.pumpAndSettle();
    // With W11's routes "Zum Verlauf" opens Lena's trip (V5).
    expect(find.text('Einkauf lena-trip'), findsOneWidget);
  });

  testWidgets('the list was deleted meanwhile', (tester) async {
    final backend = FakeTripBackend(answer: {'status': 'list_gone'});
    await pumpCheckout(
      tester,
      overrides: checkoutOverrides(backend: backend, prefs: prefs),
    );
    await openV1(tester);
    await tester.tap(find.text('Einkauf speichern'));
    await tester.pumpAndSettle();
    expect(find.text('Diese Liste gibt es nicht mehr.'), findsOneWidget);
    await tester.tap(find.text('Zu den Listen'));
    await tester.pumpAndSettle();
    expect(find.text('Listen'), findsOneWidget);
  });

  testWidgets('offline it closes at once; the trip waits with the sync mark', (
    tester,
  ) async {
    final backend = SlowBackend();
    late ProviderContainer container;
    await pumpCheckout(
      tester,
      overrides: checkoutOverrides(
        backend: backend,
        prefs: prefs,
        offline: true,
      ),
    );
    await openV1(tester);
    container = ProviderScope.containerOf(
      tester.element(find.text('Einkauf abschließen')),
    );
    await tester.tap(find.text('Einkauf speichern'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Einkauf gespeichert.'), findsOneWidget);
    final state = container.read(tripHistoryProvider);
    expect(state.sending, hasLength(1));
    expect(isLocalTripId(state.trips.first.id), isTrue);
    backend.gate.complete();
    await pumpFor(tester, 15);
    expect(container.read(tripHistoryProvider).trips.first.id, 'trip-1');
  });

  testWidgets('a server error keeps V1 open with "Nicht gespeichert"', (
    tester,
  ) async {
    final backend = FakeTripBackend()..rpcError = Exception('500');
    await pumpCheckout(
      tester,
      overrides: checkoutOverrides(backend: backend, prefs: prefs),
    );
    await openV1(tester);
    await tester.tap(find.text('Einkauf speichern'));
    await tester.pumpAndSettle();
    expect(find.text(_saveFailed), findsOneWidget);
    expect(find.text('Erneut versuchen'), findsOneWidget);
    expect(find.text('Einkauf abschließen'), findsOneWidget);
  });

  testWidgets('says what saving does: the checked items go to the history', (
    tester,
  ) async {
    await pumpCheckout(
      tester,
      overrides: checkoutOverrides(backend: FakeTripBackend(), prefs: prefs),
    );
    await openV1(tester);
    expect(
      find.text(
        'Die abgehakten Artikel verschwinden von der Liste und stehen danach '
        'im Verlauf.',
      ),
      findsOneWidget,
    );

    await pumpCheckout(
      tester,
      overrides: checkoutOverrides(
        backend: FakeTripBackend(),
        prefs: prefs,
        items: checkoutItems(checked: 1),
      ),
    );
    await openV1(tester);
    expect(
      find.text(
        'Der abgehakte Artikel verschwindet von der Liste und steht danach '
        'im Verlauf.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('while it waits for the server the button works, not dimmed', (
    tester,
  ) async {
    final backend = _CountingSlowBackend();
    await pumpCheckout(
      tester,
      overrides: checkoutOverrides(backend: backend, prefs: prefs),
    );
    await openV1(tester);
    expect(_saveButton(tester).working, isFalse);
    await tester.tap(find.text('Einkauf speichern'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final button = _saveButton(tester);
    expect(button.working, isTrue);
    expect(button.onPressed, isNotNull, reason: 'full opacity, not disabled');
    // A second tap while it works sends nothing more.
    await tester.tap(find.text('Einkauf speichern'), warnIfMissed: false);
    await tester.pump();
    expect(backend.started, 1);

    backend.gate.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Einkauf gespeichert.'), findsOneWidget);
    expect(backend.rpcCalls, hasLength(1));
    await pumpFor(tester, 12);
  });

  testWidgets('pushed from the right: a back chevron, not an X', (
    tester,
  ) async {
    await pumpCheckout(
      tester,
      overrides: checkoutOverrides(backend: FakeTripBackend(), prefs: prefs),
    );
    await openV1(tester);
    expect(find.bySemanticsLabel('Zurück'), findsOneWidget);
    expect(find.bySemanticsLabel('Schließen'), findsNothing);
  });

  group('after "Nicht gespeichert"', () {
    Future<void> failOnce(WidgetTester tester) async {
      await tester.tap(find.text('Einkauf speichern'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text(_saveFailed), findsOneWidget);
    }

    testWidgets('the next tap resends the same trip, never a second one', (
      tester,
    ) async {
      // The trip row reached the server, then the connection was lost
      // before the items (production schema, no checkout function).
      final backend = FakeTripBackend(prodSchema: true)
        ..itemsError = Exception('connection lost');
      await pumpCheckout(
        tester,
        overrides: checkoutOverrides(backend: backend, prefs: prefs),
      );
      await openV1(tester);
      await failOnce(tester);
      expect(backend.insertedTrips, hasLength(1));
      final tripId = backend.insertedTrips.single['id'];

      await tester.tap(find.text('Einkauf speichern'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Einkauf gespeichert.'), findsOneWidget);
      expect(backend.insertedTrips, hasLength(1), reason: 'no second trip');
      expect({for (final i in backend.insertedItems) i['history_id']}, {
        tripId,
      });
      await pumpFor(tester, 12);
    });

    testWidgets('"Erneut versuchen" in the row sends the same trip too', (
      tester,
    ) async {
      final backend = FakeTripBackend(prodSchema: true)
        ..itemsError = Exception('connection lost');
      await pumpCheckout(
        tester,
        overrides: checkoutOverrides(backend: backend, prefs: prefs),
      );
      await openV1(tester);
      await failOnce(tester);
      await tester.tap(find.text('Erneut versuchen'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Einkauf gespeichert.'), findsOneWidget);
      expect(backend.insertedTrips, hasLength(1), reason: 'no second trip');
      expect(backend.insertedItems, hasLength(2));
      await pumpFor(tester, 12);
    });

    testWidgets('a changed amount goes out with the same trip, not a second one', (
      tester,
    ) async {
      // Refused before anything reached the server (offline at the list
      // check), then the amount is typed: one trip, under the first id,
      // with the new amount.
      final backend = FakeTripBackend(prodSchema: true)
        ..listExistsError = Exception('offline');
      await pumpCheckout(
        tester,
        overrides: checkoutOverrides(backend: backend, prefs: prefs),
      );
      await openV1(tester);
      await failOnce(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.text('Einkauf abschließen')),
      );
      final localId = container.read(tripHistoryProvider).failed.single;

      backend.listExistsError = null;
      await tester.enterText(find.byType(EditableText), '12');
      await tester.pump();
      await tester.tap(find.text('Einkauf speichern'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Einkauf gespeichert.'), findsOneWidget);
      expect(backend.insertedTrips, hasLength(1), reason: 'no second trip');
      final row = backend.insertedTrips.single;
      expect(localId, '$localTripPrefix${row['id']}', reason: 'same trip id');
      expect(row['total_cost'], 12.0);
      await pumpFor(tester, 12);
    });

    testWidgets('while V1 stays open nothing resends the trip by itself', (
      tester,
    ) async {
      final backend = FakeTripBackend()..rpcError = Exception('500');
      await pumpCheckout(
        tester,
        overrides: checkoutOverrides(backend: backend, prefs: prefs),
      );
      await openV1(tester);
      await failOnce(tester);
      backend.rpcError = null;
      await pumpFor(tester, 5); // past the 2 s backoff of a handed-over trip
      expect(backend.rpcCalls, hasLength(1), reason: 'V1 holds it');
      expect(find.text(_saveFailed), findsOneWidget);

      await tester.tap(find.text('Einkauf speichern'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(backend.rpcCalls, hasLength(2));
      expect(find.text('Einkauf gespeichert.'), findsOneWidget);
      await pumpFor(tester, 12);
    });

    testWidgets('closing V1 hands the trip over: it is sent later, not lost', (
      tester,
    ) async {
      final backend = FakeTripBackend()..rpcError = Exception('500');
      await pumpCheckout(
        tester,
        overrides: checkoutOverrides(backend: backend, prefs: prefs),
      );
      await openV1(tester);
      await failOnce(tester);
      await tester.tap(find.bySemanticsLabel('Zurück'));
      await tester.pumpAndSettle();
      expect(find.text('open'), findsOneWidget);
      expect(CheckoutLaunch.result, isFalse);
      final container = ProviderScope.containerOf(
        tester.element(find.text('open')),
      );
      expect(
        container.read(tripHistoryProvider).failed,
        hasLength(1),
        reason: 'kept as "Nicht gespeichert"',
      );

      backend.rpcError = null;
      await pumpFor(tester, 5); // the automatic resend after 2 s
      expect(backend.rpcCalls, hasLength(2));
      final state = container.read(tripHistoryProvider);
      expect(state.failed, isEmpty);
      expect([for (final t in state.trips) t.id], ['trip-1']);
    });

    testWidgets('F3 I3: with a typed amount closing asks nothing, the trip goes on', (
      tester,
    ) async {
      // "Verwerfen" would discard nothing: the trip is in the history.
      final backend = FakeTripBackend()..rpcError = Exception('500');
      await pumpCheckout(
        tester,
        overrides: checkoutOverrides(backend: backend, prefs: prefs),
      );
      await openV1(tester);
      await tester.enterText(find.byType(EditableText), '42,8');
      await tester.pump();
      await failOnce(tester);

      await tester.tap(find.bySemanticsLabel('Zurück'));
      await tester.pumpAndSettle();
      expect(find.text('Änderungen verwerfen?'), findsNothing);
      expect(find.text('open'), findsOneWidget);
      final container = ProviderScope.containerOf(
        tester.element(find.text('open')),
      );
      expect(container.read(tripHistoryProvider).trips.single.totalCost, 42.8);

      backend.rpcError = null;
      await pumpFor(tester, 5); // the automatic resend after 2 s
      expect(backend.rpcCalls.last['cost'], 42.8);
      expect(container.read(tripHistoryProvider).failed, isEmpty);
    });
  });

  group('F3 I1: a trip of this list still waits', () {
    /// Saves 42,80 € while the list check fails (offline, nothing reached
    /// the server), closes V1 and returns the waiting trip's id.
    Future<String> leaveWaiting(WidgetTester tester) async {
      await openV1(tester);
      expect(find.text(_resuming), findsNothing, reason: 'nothing waits yet');
      await tester.enterText(find.byType(EditableText), '42,8');
      await tester.pump();
      await tester.tap(find.text('Einkauf speichern'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text(_saveFailed), findsOneWidget);
      final container = ProviderScope.containerOf(
        tester.element(find.text('Einkauf abschließen')),
      );
      final localId = container.read(tripHistoryProvider).failed.single;
      await tester.tap(find.bySemanticsLabel('Zurück'));
      await tester.pumpAndSettle();
      expect(find.text('open'), findsOneWidget);
      return localId;
    }

    testWidgets('V1 says so and completes that trip, never a second one', (
      tester,
    ) async {
      final backend = FakeTripBackend(prodSchema: true)
        ..listExistsError = Exception('offline');
      await pumpCheckout(
        tester,
        overrides: checkoutOverrides(backend: backend, prefs: prefs),
      );
      final localId = await leaveWaiting(tester);

      // The items are still checked; she opens V1 again.
      await openV1(tester);
      expect(find.text(_resuming), findsOneWidget);
      backend.listExistsError = null;
      await tester.tap(find.text('Einkauf speichern'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Einkauf gespeichert.'), findsOneWidget);
      expect(backend.insertedTrips, hasLength(1), reason: 'no second trip');
      final row = backend.insertedTrips.single;
      expect('$localTripPrefix${row['id']}', localId, reason: 'the same trip');
      expect(row['total_cost'], 42.8, reason: 'what she typed the first time');
      final container = ProviderScope.containerOf(
        tester.element(find.text('open')),
      );
      final state = container.read(tripHistoryProvider);
      expect(state.failed, isEmpty);
      expect([for (final t in state.trips) t.id], [row['id']]);
      await pumpFor(tester, 12);
    });

    testWidgets('closing it unchanged asks nothing and the trip keeps waiting', (
      tester,
    ) async {
      final backend = FakeTripBackend(prodSchema: true)
        ..listExistsError = Exception('offline');
      await pumpCheckout(
        tester,
        overrides: checkoutOverrides(backend: backend, prefs: prefs),
      );
      final localId = await leaveWaiting(tester);

      await openV1(tester);
      expect(find.text(_resuming), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Zurück'));
      await tester.pumpAndSettle();
      expect(find.text('Änderungen verwerfen?'), findsNothing);
      expect(find.text('open'), findsOneWidget);
      final container = ProviderScope.containerOf(
        tester.element(find.text('open')),
      );
      expect(container.read(tripHistoryProvider).failed, {localId});
      expect(backend.insertedTrips, isEmpty);

      // Handed back: it is sent again by itself.
      backend.listExistsError = null;
      await pumpFor(tester, 5);
      expect(backend.insertedTrips, hasLength(1));
      expect('$localTripPrefix${backend.insertedTrips.single['id']}', localId);
      expect(container.read(tripHistoryProvider).failed, isEmpty);
    });
  });

  group('Kosten teilen (V1 group 5)', () {
    Widget screen(List<Override> overrides) => ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        locale: const Locale('de'),
        supportedLocales: const [Locale('de'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: ThemeData(platform: TargetPlatform.iOS),
        builder: (context, child) => AvoToastHost(child: child!),
        home: const CheckoutScreen(
          listId: testListId,
          splitStepAvailable: true,
        ),
      ),
    );

    testWidgets('with a member: the switch names them', (tester) async {
      await tester.pumpWidget(
        screen(
          checkoutOverrides(
            backend: FakeTripBackend(),
            prefs: prefs,
            members: _members,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Kosten teilen'), findsOneWidget);
      expect(
        find.text('Mit Lena. Danach legst du die Anteile fest.'),
        findsOneWidget,
      );
      expect(
        find.text('Für deinen Monatsrückblick und zum Teilen.'),
        findsOneWidget,
      );
    });

    testWidgets('module off: no switch, no gap, the plain note', (
      tester,
    ) async {
      await tester.pumpWidget(
        screen(
          checkoutOverrides(
            backend: FakeTripBackend(),
            prefs: prefs,
            members: _members,
            splitModule: false,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Kosten teilen'), findsNothing);
      expect(find.text('Für deinen Monatsrückblick.'), findsOneWidget);
    });

    testWidgets('starts on when the last trip of this list was split', (
      tester,
    ) async {
      await prefs.setBool('hist_split_last_v1_$testListId', true);
      await tester.pumpWidget(
        screen(
          checkoutOverrides(
            backend: FakeTripBackend(),
            prefs: prefs,
            members: _members,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final handle = tester.ensureSemantics();
      await tester.pump();
      expect(
        tester.getSemantics(find.bySemanticsLabel(RegExp('^Kosten teilen')).first),
        isSemantics(isToggled: true),
      );
      handle.dispose();
    });
  });

  testWidgets('without a preselection the store "here" is chosen', (
    tester,
  ) async {
    await pumpCheckout(
      tester,
      overrides: checkoutOverrides(
        backend: FakeTripBackend(),
        prefs: prefs,
        preselected: null,
        here: 'rewe',
      ),
    );
    await openV1(tester);
    expect(find.text('REWE (hier)'), findsOneWidget);
    expect(find.text('Erkannt über deinen Standort'), findsOneWidget);
  });

  testWidgets('the location hint shows once and never asks on open', (
    tester,
  ) async {
    await pumpCheckout(
      tester,
      overrides: checkoutOverrides(
        backend: FakeTripBackend(),
        prefs: prefs,
        preselected: null,
        hint: CheckoutLocationAccess.notAsked,
      ),
    );
    await openV1(tester);
    expect(find.text('Standort verwenden'), findsOneWidget);
    expect(prefs.getBool('hist_checkout_location_hint_v1'), isTrue);
    await tester.tap(find.text('Standort verwenden'));
    await tester.pumpAndSettle();
    expect(find.text('Markt per Standort erkennen?'), findsOneWidget);
    await tester.tap(find.text('Nicht jetzt'));
    await tester.pumpAndSettle();
  });

  testWidgets('semantics: summary sentence and the chip group', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpCheckout(
      tester,
      overrides: checkoutOverrides(backend: FakeTripBackend(), prefs: prefs),
    );
    await openV1(tester);
    expect(
      find.bySemanticsLabel(
        '2 Artikel im Wagen. 1 bleibt auf Wocheneinkauf: Gurken.',
      ),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Wo warst du?'), findsWidgets);
    expect(
      find.bySemanticsLabel(
        'Circa 3,20 Euro durch Angebote gespart, laut Händler',
      ),
      findsOneWidget,
    );
    handle.dispose();
  });
}
