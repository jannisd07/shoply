import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/services/shopping_history_service_test.dart'
    show FakeTripBackend;
import '../offers/offer_test_harness.dart' show RecordingItemsNotifier;
import 'checkout_test_harness.dart';

/// The list's notifier, recording when "Einkauf abschließen" sends what
/// still waits (F1: check-offs made without signal reach the server before
/// it reads the list).
class _FlushRecorder extends RecordingItemsNotifier {
  _FlushRecorder() : super(checkoutItems());

  final flushes = <Duration>[];

  @override
  Future<bool> flushWrites({Duration timeout = const Duration(seconds: 5)}) {
    flushes.add(timeout);
    return Future.value(false); // Still waiting (no signal): goes on anyway.
  }
}

void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  testWidgets('the checkout sends waiting check-offs first, at most 2 s', (
    tester,
  ) async {
    final notifier = _FlushRecorder();
    await pumpCheckout(
      tester,
      overrides: checkoutOverrides(
        backend: FakeTripBackend(),
        prefs: prefs,
        notifier: notifier,
      ),
    );
    expect(notifier.flushes, isEmpty);
    await openV1(tester);

    expect(notifier.flushes, [const Duration(seconds: 2)]);
    // Not through: V1 opens anyway, with what the app shows.
    expect(find.text('Einkauf abschließen'), findsOneWidget);
  });
}
