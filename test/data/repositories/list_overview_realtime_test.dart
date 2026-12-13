import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/data/repositories/list_repository.dart';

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
  });
}
