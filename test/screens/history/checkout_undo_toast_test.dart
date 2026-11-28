// V3 "Einkauf gespeichert · Widerrufen": the held member pushes go out when
// the toast is gone for any reason (AvoToast's onDismissed, A-V24), never
// after "Widerrufen".
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:shoply/data/models/trip_checkout.dart';
import 'package:shoply/data/services/shopping_history_service.dart';
import 'package:shoply/presentation/screens/history/checkout/checkout_flow.dart';
import 'package:shoply/presentation/state/trip_history_provider.dart';
import 'package:shoply/presentation/widgets/design/undo_toast.dart';

import '../../data/services/shopping_history_service_test.dart'
    show FakeTripBackend;

/// Records what the toast asks of the history.
class _RecordingController extends TripHistoryController {
  _RecordingController()
    : super(
        service: ShoppingHistoryService(backend: FakeTripBackend()),
        userId: null,
      );

  final released = <String>[];
  final undone = <String>[];
  UndoTripResult undoResult = UndoTripResult.undone;

  @override
  void release(String requestedId) => released.add(requestedId);

  @override
  Future<UndoTripResult> undo(String requestedId) async {
    undone.add(requestedId);
    return undoResult;
  }
}

Future<BuildContext> _pump(WidgetTester tester, {bool voiceOver = false}) async {
  late BuildContext below;
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('de'),
      supportedLocales: const [Locale('de'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(accessibleNavigation: voiceOver),
        child: AvoToastHost(child: child!),
      ),
      home: Builder(
        builder: (context) {
          below = context;
          return const SizedBox.expand();
        },
      ),
    ),
  );
  return below;
}

Future<void> _wait(WidgetTester tester, double seconds) async {
  for (var i = 0; i < (seconds * 10).round(); i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  late _RecordingController controller;
  late int reloads;

  setUp(() {
    controller = _RecordingController();
    reloads = 0;
  });

  void show(BuildContext context) => showCheckoutUndoToast(
    context,
    controller: controller,
    tripId: 'trip-1',
    reloadItems: () async => reloads++,
  );

  testWidgets('the pushes go once the toast is gone by itself', (tester) async {
    show(await _pump(tester));
    await tester.pump();
    expect(find.text('Einkauf gespeichert'), findsOneWidget);

    await _wait(tester, 3);
    expect(controller.released, isEmpty, reason: 'still visible');
    await _wait(tester, 2);
    expect(controller.released, ['trip-1']);
    await _wait(tester, 10);
    expect(controller.released, ['trip-1'], reason: 'exactly once');
  });

  testWidgets('with VoiceOver they go when the toast is gone, not after 2 min', (
    tester,
  ) async {
    show(await _pump(tester, voiceOver: true));
    await tester.pump();

    await _wait(tester, 9);
    expect(controller.released, isEmpty, reason: '10 s with VoiceOver');
    await _wait(tester, 2);
    expect(controller.released, ['trip-1']);
  });

  testWidgets('a newer toast replacing it releases the pushes', (tester) async {
    final context = await _pump(tester);
    show(context);
    await tester.pump();
    AvoToast.show(context, message: 'Milch gelöscht');
    await tester.pump();
    expect(controller.released, ['trip-1']);
    await _wait(tester, 6);
  });

  testWidgets('"Widerrufen" takes the trip back and never releases', (
    tester,
  ) async {
    show(await _pump(tester));
    await _wait(tester, 0.5); // in place, it takes taps
    await tester.tap(find.text('Widerrufen'));
    await _wait(tester, 0.5);

    expect(controller.undone, ['trip-1']);
    expect(reloads, 1);
    expect(
      find.text('Einkauf widerrufen. Die Artikel sind wieder abgehakt.'),
      findsOneWidget,
    );
    await _wait(tester, 12);
    expect(controller.released, isEmpty);
  });

  testWidgets('a refused undo keeps the trip and releases once', (tester) async {
    controller.undoResult = UndoTripResult.refused;
    show(await _pump(tester));
    await _wait(tester, 0.5); // in place, it takes taps
    await tester.tap(find.text('Widerrufen'));
    await _wait(tester, 0.5);

    expect(controller.released, ['trip-1']);
    expect(reloads, 0);
    await _wait(tester, 12);
    expect(controller.released, ['trip-1'], reason: 'not a second time');
  });
}
