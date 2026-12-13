import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/data/services/expense_split_service.dart';
import 'package:shoply/presentation/state/trip_history_provider.dart';

import '../data/services/expense_split_service_test.dart' show FakeSplitBackend;
import '../screens/history/history_test_harness.dart' show histShare;

/// Each save waits for its own gate and then fails or succeeds.
class _GatedBackend extends FakeSplitBackend {
  final gates = <Completer<bool>>[];
  final calls = <bool>[];

  @override
  Future<Map<String, dynamic>> updatePaid(String splitId, bool isPaid) async {
    calls.add(isPaid);
    final gate = Completer<bool>();
    gates.add(gate);
    if (!await gate.future) throw Exception('offline');
    return super.updatePaid(splitId, isPaid);
  }
}

/// V8 "Bezahlt" (F11): only the newest save of a share decides its row, and
/// nothing is sent twice.
void main() {
  late _GatedBackend backend;
  late OpenSharesController controller;

  setUp(() {
    backend = _GatedBackend()..openRows = [histShare('s1').toJson()];
    controller = OpenSharesController(
      service: ExpenseSplitService.withBackend(backend),
      userId: 'me',
    );
  });

  tearDown(() => controller.dispose());

  bool paid() =>
      controller.state.shares.singleWhere((s) => s.splitId == 's1').isPaid;

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('older refused after the newer was saved: newest stands, one save '
      'each', () async {
    await settle();
    final first = controller.setPaid('s1', true);
    final second = controller.setPaid('s1', false);
    backend.gates[1].complete(true);
    expect(await second, isTrue);
    backend.gates[0].complete(false);
    expect(await first, isFalse);
    expect(paid(), isFalse);
    expect(controller.state.failed, isEmpty);
    expect(backend.calls, [true, false]);
  });

  test('newest refused: back to what the server confirmed', () async {
    await settle();
    final first = controller.setPaid('s1', true);
    backend.gates[0].complete(true);
    await first;
    final second = controller.setPaid('s1', false);
    backend.gates[1].complete(false);
    expect(await second, isFalse);
    expect(paid(), isTrue);
    expect(controller.state.failed, {'s1'});
  });

  test('newest refused first, then the older saved: the row shows what the '
      'server holds', () async {
    await settle();
    final first = controller.setPaid('s1', true);
    final second = controller.setPaid('s1', false);
    backend.gates[1].complete(false);
    expect(await second, isFalse);
    expect(paid(), isFalse);
    backend.gates[0].complete(true);
    expect(await first, isTrue);
    expect(paid(), isTrue);
    // "Nicht gespeichert" stays: the newest choice (open) was not saved.
    expect(controller.state.failed, {'s1'});
    expect(backend.calls, [true, false]);
  });

  test('both refused: back to the state before the first tap', () async {
    await settle();
    final first = controller.setPaid('s1', true);
    final second = controller.setPaid('s1', false);
    backend.gates[0].complete(false);
    backend.gates[1].complete(false);
    await first;
    await second;
    expect(paid(), isFalse);
    expect(controller.state.failed, {'s1'});
  });
}
