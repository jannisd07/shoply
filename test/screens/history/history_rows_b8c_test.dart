// B8c (F3 Task B): the history screens on A's building blocks – AmountField
// instead of HistoryAmountField (a), the payer as a real row (d) and
// RowActions instead of SwipeActions + onLongPress (h). Swipe, long press
// and VoiceOver reach the same actions as before.
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shoply/presentation/screens/history/checkout/checkout_screen.dart';
import 'package:shoply/presentation/screens/history/history_paths.dart';
import 'package:shoply/presentation/screens/history/trip_amount_screen.dart';
import 'package:shoply/presentation/screens/history/widgets/trip_row.dart';
import 'package:shoply/presentation/widgets/design/amount_field.dart';
import 'package:shoply/presentation/widgets/design/app_button.dart';
import 'package:shoply/presentation/widgets/design/press_highlight.dart';
import 'package:shoply/presentation/widgets/design/row_actions.dart';
import 'package:shoply/presentation/widgets/design/settings_rows.dart';
import 'package:shoply/presentation/widgets/design/skeleton.dart';
import 'package:shoply/presentation/widgets/design/undo_toast.dart';

import '../../data/services/shopping_history_service_test.dart'
    show FakeTripBackend;
import '../offers/offer_test_harness.dart' show testListId;
import 'checkout_test_harness.dart';
import 'history_test_harness.dart';

/// The labels of the VoiceOver custom actions of the node [finder] finds.
List<String> _customActions(WidgetTester tester, Finder finder) {
  final data = tester.getSemantics(finder).getSemanticsData();
  return [
    for (final id in data.customSemanticsActionIds ?? const <int>[])
      CustomSemanticsAction.getAction(id)!.label!,
  ];
}

const _invalid = 'Gib den Betrag als Zahl ein, zum Beispiel 42,80.';

void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  final trip = histTrip('t1', histNow.subtract(const Duration(hours: 2)), cost: 42.80);

  group('a. AmountField', () {
    testWidgets('V6: the large field, the error under it', (tester) async {
      final handle = tester.ensureSemantics();
      final world = HistoryWorld(prefs: prefs, trips: [trip]);
      final router = await pumpHistory(tester, '/history/t1', await world.overrides());
      router.push(historyAmountLocation('t1'));
      await tester.pumpAndSettle();
      final field = tester.widget<AmountField>(find.byType(AmountField));
      expect(field.size, AmountFieldSize.large);
      expect(field.initialCents, 4280);
      expect(find.text('Gesamtbetrag'), findsOneWidget);
      // The field is optional (empty removes the amount), and says so.
      expect(find.bySemanticsLabel('Gesamtbetrag, optional'), findsOneWidget);

      await tester.enterText(find.byType(EditableText), '4,2,1');
      await tester.pump();
      expect(tester.widget<AmountField>(find.byType(AmountField)).errorText, _invalid);
      expect(find.text(_invalid), findsOneWidget);
      handle.dispose();
    });

    testWidgets('V7: a large total, compact share capsules', (tester) async {
      final world = HistoryWorld(prefs: prefs, trips: [histTrip('t1', histNow, cost: 10)]);
      final router = await pumpHistory(tester, '/history/t1', await world.overrides());
      router.push(historySplitLocation('t1'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<AmountField>(find.byType(AmountField)).size,
        AmountFieldSize.large,
      );
      await tester.tap(find.text('Individuell'));
      await tester.pumpAndSettle();
      final fields = tester.widgetList<AmountField>(find.byType(AmountField)).toList();
      expect(fields, hasLength(3));
      expect([for (final f in fields.skip(1)) f.size], [
        AmountFieldSize.compact,
        AmountFieldSize.compact,
      ]);

      await tester.enterText(find.byType(EditableText).first, '4,2,1');
      await tester.pump();
      expect(tester.widget<AmountField>(find.byType(AmountField).first).errorText, _invalid);
    });

    testWidgets('V1: a compact row "Betrag" with the error in the field', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: checkoutOverrides(backend: FakeTripBackend(), prefs: prefs),
          child: MaterialApp(
            locale: const Locale('de'),
            supportedLocales: const [Locale('de'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: ThemeData(platform: TargetPlatform.iOS),
            builder: (context, child) => AvoToastHost(child: child!),
            home: const CheckoutScreen(listId: testListId),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final field = tester.widget<AmountField>(find.byType(AmountField));
      expect(field.size, AmountFieldSize.compact);
      expect(field.label, 'Betrag');
      expect(field.placeholder, 'optional');
      expect(field.semanticHint, 'Für deinen Monatsrückblick.');

      await tester.enterText(find.byType(EditableText), '4,567');
      await tester.pump();
      final invalid = tester.widget<AmountField>(find.byType(AmountField));
      expect(invalid.errorText, _invalid);
      expect(invalid.semanticHint, isNull, reason: 'the error is read once');
      expect(find.text(_invalid), findsOneWidget);
    });
  });

  group('d. the payer as a row', () {
    testWidgets('V7: "Bezahlt von" is a MenuValueRow; choosing moves "hat bezahlt"', (
      tester,
    ) async {
      final world = HistoryWorld(prefs: prefs, trips: [histTrip('t1', histNow, cost: 10)]);
      final router = await pumpHistory(tester, '/history/t1', await world.overrides());
      router.push(historySplitLocation('t1'));
      await tester.pumpAndSettle();
      final row = tester.widget<MenuValueRow>(find.byType(MenuValueRow));
      expect(row.title, 'Bezahlt von');
      expect(row.value, 'Du');
      expect([for (final i in row.items.whereType<AvoMenuItem>()) i.label], ['Du', 'Lena']);
      expect(
        [for (final i in row.items.whereType<AvoMenuItem>()) i.checked],
        [true, false],
      );

      expect(row.semanticHint, 'Öffnet ein Menü.');

      await tester.tap(find.byType(MenuValueRow));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lena').last);
      await tester.pumpAndSettle();
      expect(tester.widget<MenuValueRow>(find.byType(MenuValueRow)).value, 'Lena');
      expect(find.text('hat bezahlt'), findsOneWidget);
    });

    testWidgets('V7: the chosen payer is what gets saved', (tester) async {
      final world = HistoryWorld(prefs: prefs, trips: [histTrip('t1', histNow, cost: 10)]);
      // The fallback without `save_trip_split` writes the payer on the trip.
      world.splitBackend.rpcMissing = true;
      final router = await pumpHistory(tester, '/history/t1', await world.overrides());
      router.push(historySplitLocation('t1'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(MenuValueRow));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lena').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Aufteilung speichern'));
      await tester.pumpAndSettle();
      expect(world.splitBackend.paymentWrites.last['paid_by_user_id'], 'lena');
    });

    testWidgets('V5: "Bezahlt von" is a read-only ValueRow with the summary', (
      tester,
    ) async {
      final world = HistoryWorld(
        prefs: prefs,
        trips: [trip],
        splits: {
          't1': [
            histSplit('a', user: 'me', name: 'Jannis', cents: 2140, paid: true),
            histSplit('b', user: 'lena', name: 'Lena', cents: 2140, position: 1),
          ],
        },
      );
      await pumpHistory(tester, '/history/t1', await world.overrides());
      final row = tester.widget<ValueRow>(find.byType(ValueRow));
      expect(row.title, 'Bezahlt von');
      expect(row.value, 'Du');
      expect(row.subtitle, '42,80\u00a0€ · gleich aufgeteilt');
      expect(find.textContaining('Bezahlt von dir'), findsNothing);
      expect(find.byType(MenuValueRow), findsNothing);
    });

    testWidgets('V5: someone else paid, no name stored: "Ein Mitglied", split individually', (
      tester,
    ) async {
      final world = HistoryWorld(
        prefs: prefs,
        trips: [
          histTrip('t3', histNow, user: 'lena', byName: 'Lena', cost: 30),
        ],
        splits: {
          't3': [
            histSplit('a', user: 'lena', name: 'Lena', cents: 2000, mode: 'custom'),
            histSplit('b', user: 'me', name: 'Jannis', cents: 1000, position: 1, mode: 'custom'),
          ],
        },
      );
      final overrides = await world.overrides();
      await pumpHistory(tester, '/history/t3', overrides);
      final row = tester.widget<ValueRow>(find.byType(ValueRow));
      expect(row.subtitle, '30,00\u00a0€ · individuell aufgeteilt');
      // The trip has no paid_by_name: the neutral fallback, never "Du".
      expect(row.value, 'Ein Mitglied');
    });
  });

  group('h. RowActions', () {
    testWidgets('V4: a trip row swipes "Löschen", long-presses the menu, VoiceOver gets both once', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final world = HistoryWorld(
        prefs: prefs,
        trips: [trip],
        lists: [histList('l1', 'Wocheneinkauf', shared: false)],
      );
      await pumpHistory(tester, '/history', await world.overrides());
      expect(
        find.descendant(of: find.byType(TripRow), matching: find.byType(RowActions)),
        findsOneWidget,
      );
      final labels = _customActions(
        tester,
        find.bySemanticsLabel(RegExp(r'^Lidl, Wocheneinkauf, Heute, 10:00')),
      );
      expect(labels, contains('Alle wieder auf die Liste'));
      expect(labels.where((l) => l == 'Löschen'), hasLength(1));

      // The month card shows the same sum: the row's amount.
      final amount = find.descendant(
        of: find.byType(TripRow),
        matching: find.text('42,80\u00a0€'),
      );
      await tester.longPress(amount);
      await tester.pumpAndSettle();
      expect(find.text('Alle wieder auf die Liste'), findsOneWidget);
      await tester.tapAt(const Offset(4, 4)); // closes the menu
      await tester.pumpAndSettle();

      await tester.drag(amount, const Offset(-80, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Löschen'));
      await tester.pumpAndSettle();
      expect(find.text('Einkauf vom 9. Nov. löschen?'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('V5: share rows – swipe "Erinnern", long press "wieder offen"', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final world = HistoryWorld(
        prefs: prefs,
        trips: [trip],
        splits: {
          't1': [
            histSplit('a', user: 'me', name: 'Jannis', cents: 1428, paid: true),
            histSplit('b', user: 'lena', name: 'Lena', cents: 1426, position: 1),
            histSplit('c', user: 'tom', name: 'Tom', cents: 1426, position: 2, paid: true),
          ],
        },
      );
      await pumpHistory(tester, '/history/t1', await world.overrides());
      expect(
        find.ancestor(of: find.text('Lena'), matching: find.byType(RowActions)),
        findsOneWidget,
      );
      expect(
        _customActions(tester, find.bySemanticsLabel(RegExp(r'^Lena, 14,26 Euro'))),
        ['Bezahlt', 'Erinnern'],
      );
      expect(
        _customActions(tester, find.bySemanticsLabel(RegExp(r'^Tom, 14,26 Euro'))),
        ['Wieder als offen markieren'],
      );

      // "Erinnern" is also a visible button in the row (audit-mother P2-4);
      // the swipe action is the "Erinnern" outside any button.
      final remindButton = find.descendant(
        of: find.byType(AppButton),
        matching: find.text('Erinnern'),
      );
      final remindAction = find.byElementPredicate(
        (e) =>
            e.widget is Text &&
            (e.widget as Text).data == 'Erinnern' &&
            e.findAncestorWidgetOfExactType<AppButton>() == null,
      );
      expect(remindButton, findsOneWidget);
      await tester.drag(find.text('Lena'), const Offset(-80, 0));
      await tester.pumpAndSettle();
      expect(remindAction, findsOneWidget);
      expect(remindButton, findsOneWidget);
      await tester.tap(find.text('Lena'), warnIfMissed: false); // closes the row
      await tester.pumpAndSettle();

      await tester.longPress(find.text('Tom'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Wieder als offen markieren'));
      await tester.pumpAndSettle();
      expect(find.text('Tom: wieder offen'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('V5: item rows swipe and long-press "Auf die Liste"', (tester) async {
      final handle = tester.ensureSemantics();
      final world = HistoryWorld(
        prefs: prefs,
        trips: [trip],
        splitModule: false,
        lists: [histList('l1', 'Wocheneinkauf'), histList('l2', 'Grillabend')],
      );
      await pumpHistory(tester, '/history/t1', await world.overrides());
      await tester.scrollUntilVisible(find.text('Brot'), 200);
      await tester.pumpAndSettle();
      expect(
        find.ancestor(of: find.text('Brot'), matching: find.byType(RowActions)),
        findsOneWidget,
      );
      expect(
        _customActions(tester, find.bySemanticsLabel(RegExp(r'^Brot'))),
        ['Auf die Liste', 'Auf Grillabend'],
      );

      await tester.longPress(find.text('Brot'));
      await tester.pumpAndSettle();
      expect(find.text('Auf Grillabend'), findsOneWidget);
      await tester.tap(find.text('Auf Grillabend'));
      await tester.pumpAndSettle();
      expect(world.repo.added.last.$1, 'l2');

      await tester.drag(find.text('Brot'), const Offset(80, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Auf die Liste'));
      await tester.pumpAndSettle();
      expect(world.repo.added.last.$1, 'l1');
      expect([for (final i in world.repo.added.last.$2) i.name], ['Brot']);
      handle.dispose();
    });

    testWidgets('V8: a balance row swipes "Bezahlt" and long-presses its menu', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final world = HistoryWorld(prefs: prefs, trips: [trip], shares: [histShare('s1')]);
      await pumpHistory(tester, '/splits', await world.overrides());
      expect(
        find.ancestor(of: find.text('Lena'), matching: find.byType(RowActions)),
        findsOneWidget,
      );
      expect(
        _customActions(tester, find.bySemanticsLabel(RegExp(r'^Lena schuldet dir'))),
        ['Als bezahlt markieren', 'Erinnern', 'Einkauf ansehen'],
      );

      await tester.longPress(find.text('Lena'));
      await tester.pumpAndSettle();
      expect(find.text('Als bezahlt markieren'), findsOneWidget);
      expect(find.text('Einkauf ansehen'), findsOneWidget);
      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();

      final before = find.text('Bezahlt').evaluate().length;
      await tester.drag(find.text('Lena'), const Offset(-80, 0));
      await tester.pumpAndSettle();
      expect(find.text('Bezahlt').evaluate().length, before + 1);
      // The surface behind the row comes first; the row's own button last.
      await tester.tap(find.text('Bezahlt').first);
      await tester.pumpAndSettle();
      expect(find.text('Lena: bezahlt'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('V7: a person without an account swipes "Entfernen"', (tester) async {
      final world = HistoryWorld(prefs: prefs, trips: [histTrip('t1', histNow, cost: 10)]);
      final router = await pumpHistory(tester, '/history/t1', await world.overrides());
      router.push(historySplitLocation('t1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Person hinzufügen'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText).last, 'Tom');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(
        find.ancestor(of: find.text('Tom'), matching: find.byType(RowActions)),
        findsOneWidget,
      );
      await tester.drag(find.text('Tom'), const Offset(-80, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Entfernen'));
      await tester.pumpAndSettle();
      expect(find.text('ohne Konto'), findsNothing);
      expect(find.text('Widerrufen'), findsOneWidget);
    });

    testWidgets('V7: VoiceOver removes a person without an account with "Entfernen"', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final world = HistoryWorld(prefs: prefs, trips: [histTrip('t1', histNow, cost: 10)]);
      final router = await pumpHistory(tester, '/history/t1', await world.overrides());
      router.push(historySplitLocation('t1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Person hinzufügen'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText).last, 'Tom');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      final tom = find.bySemanticsLabel(RegExp(r'^Tom, ohne Konto'));
      expect(_customActions(tester, tom), ['Entfernen']);
      // Members with an account cannot be removed.
      expect(_customActions(tester, find.bySemanticsLabel(RegExp(r'^Lena'))), isEmpty);

      final node = tester.getSemantics(tom);
      node.owner!.performAction(
        node.id,
        SemanticsAction.customAction,
        CustomSemanticsAction.getIdentifier(
          const CustomSemanticsAction(label: 'Entfernen'),
        ),
      );
      await tester.pumpAndSettle();
      // The undo toast names him ("Tom · Widerrufen"), so check the row.
      expect(find.bySemanticsLabel(RegExp(r'^Tom, ohne Konto')), findsNothing);
      expect(find.text('ohne Konto'), findsNothing);
      expect(find.text('Widerrufen'), findsOneWidget);
      handle.dispose();
    });
  });

  testWidgets('V5: "Andere Liste wählen" opens the lists at large text too', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.24; // xxLarge
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final world = HistoryWorld(
      prefs: prefs,
      trips: [trip],
      splitModule: false,
      lists: [histList('l1', 'Wocheneinkauf'), histList('l2', 'Grillabend')],
    );
    await pumpHistory(tester, '/history/t1', await world.overrides());
    await tester.tap(find.text('Andere Liste wählen'));
    await tester.pumpAndSettle();
    expect(find.text('Grillabend'), findsOneWidget);
    await tester.tap(find.text('Grillabend'));
    await tester.pumpAndSettle();
    expect(find.text('Auf Grillabend.'), findsOneWidget);
  });

  group('round 2 (audits)', () {
    testWidgets('V6 and V7 are pushed from the right: a back chevron', (tester) async {
      final world = HistoryWorld(prefs: prefs, trips: [trip]);
      final router = await pumpHistory(tester, '/history/t1', await world.overrides());
      router.push(historyAmountLocation('t1'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Zurück'), findsOneWidget);
      expect(find.bySemanticsLabel('Schließen'), findsNothing);
      router.pop();
      await tester.pumpAndSettle();
      router.push(historySplitLocation('t1'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Zurück'), findsOneWidget);
      expect(find.bySemanticsLabel('Schließen'), findsNothing);
    });

    testWidgets("V6 of someone else's trip keeps the loading frame until it goes back", (
      tester,
    ) async {
      final world = HistoryWorld(
        prefs: prefs,
        trips: [histTrip('t3', histNow, user: 'lena', byName: 'Lena', cost: 30)],
      );
      final router = await pumpHistory(tester, '/history/t3', await world.overrides());
      router.push(historyAmountLocation('t3'));
      await tester.pump();
      // In its first frame a pushed page is built offstage (the hero
      // controller measures it), so look at what was built, not at what is
      // on stage: the loading frame, never an empty body.
      expect(
        find.descendant(
          of: find.byType(TripAmountScreen, skipOffstage: false),
          matching: find.byType(SkeletonSection, skipOffstage: false),
          skipOffstage: false,
        ),
        findsOneWidget,
      );
      await tester.pumpAndSettle();
      expect(find.byType(TripAmountScreen), findsNothing);
      expect(find.text('Nur Lena kann den Betrag ändern.'), findsOneWidget);
    });

    testWidgets('V7 rows show the pressed fill; a tap on the row toggles it', (tester) async {
      final handle = tester.ensureSemantics();
      final world = HistoryWorld(prefs: prefs, trips: [histTrip('t1', histNow, cost: 10)]);
      final router = await pumpHistory(tester, '/history/t1', await world.overrides());
      router.push(historySplitLocation('t1'));
      await tester.pumpAndSettle();
      expect(
        find.ancestor(of: find.text('Lena'), matching: find.byType(PressHighlight)),
        findsOneWidget,
      );
      expect(
        find.ancestor(of: find.text('Person hinzufügen'), matching: find.byType(PressHighlight)),
        findsOneWidget,
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Person hinzufügen')),
        isSemantics(isButton: true, hasTapAction: true),
      );
      await tester.tap(find.text('Lena'));
      await tester.pump();
      expect(find.text('Wähl mindestens zwei Personen aus.'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('V7: "Hinzufügen" next to the name field takes the name', (tester) async {
      final world = HistoryWorld(prefs: prefs, trips: [histTrip('t1', histNow, cost: 10)]);
      final router = await pumpHistory(tester, '/history/t1', await world.overrides());
      router.push(historySplitLocation('t1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Person hinzufügen'));
      await tester.pumpAndSettle();
      AppButton add() => tester.widget<AppButton>(
        find.ancestor(of: find.text('Hinzufügen'), matching: find.byType(AppButton)),
      );
      expect(add().onPressed, isNull, reason: 'off while the field is empty');
      await tester.enterText(find.byType(EditableText).last, 'Tom');
      await tester.pump();
      expect(add().onPressed, isNotNull);
      await tester.tap(find.text('Hinzufügen'));
      await tester.pumpAndSettle();
      expect(find.text('Tom'), findsOneWidget);
      expect(find.text('ohne Konto'), findsOneWidget);
      expect(find.text('Hinzufügen'), findsNothing, reason: 'the field closed');
    });
  });
}
