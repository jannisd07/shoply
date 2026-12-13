import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/data/repositories/list_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  // G11: a binding to a table outside the realtime publication fails its
  // whole channel. `shopping_lists` is not published, so with both tables on
  // one channel no item change ever reached the list overview.
  test('the overview listens to items on a channel of their own', () {
    const plan = ListRepository.overviewRealtimeTables;

    expect(plan.values, contains('shopping_items'));
    expect(plan.values, contains('shopping_lists'));
    // One table per channel: a missing table can only silence itself.
    expect(plan.values.toSet().length, plan.length);
    final itemChannel = plan.entries
        .firstWhere((e) => e.value == 'shopping_items')
        .key;
    final listChannel = plan.entries
        .firstWhere((e) => e.value == 'shopping_lists')
        .key;
    expect(itemChannel, isNot(listChannel));
    for (final table in plan.values) {
      expect(ListRepository.overviewRealtimeEvents[table], isNotEmpty);
    }
  });

  // W4: DELETE events are not filtered by RLS, so a DELETE binding would
  // bring every user's deletes to every open overview.
  test('the overview does not ask the server for item deletes', () {
    final events = ListRepository.overviewRealtimeEvents['shopping_items']!;

    expect(events, isNot(contains(PostgresChangeEvent.delete)));
    expect(events, isNot(contains(PostgresChangeEvent.all)));
    expect(
      events,
      containsAll([PostgresChangeEvent.insert, PostgresChangeEvent.update]),
    );
  });

  group('overview listener', () {
    PostgresChangePayload event(PostgresChangeEvent type) =>
        PostgresChangePayload(
          schema: 'public',
          table: 'shopping_items',
          commitTimestamp: DateTime.now(),
          eventType: type,
          newRecord: type == PostgresChangeEvent.delete
              ? const {}
              : const {'id': 'i1', 'list_id': 'l1'},
          oldRecord: const {'id': 'someone-elses-item'},
          errors: null,
        );

    test('a foreign delete does not load the lists', () {
      var loads = 0;
      ListRepository.overviewListener(() => loads++)(
        event(PostgresChangeEvent.delete),
      );
      expect(loads, 0);
    });

    test('a new or changed item loads the lists', () {
      var loads = 0;
      final listener = ListRepository.overviewListener(() => loads++);
      listener(event(PostgresChangeEvent.insert));
      listener(event(PostgresChangeEvent.update));
      expect(loads, 2);
    });
  });
}
