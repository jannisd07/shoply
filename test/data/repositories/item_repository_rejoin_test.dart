import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/data/repositories/item_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('every join of the list channel reloads (G10)', () {
    var reloads = 0;
    final onStatus = ItemRepository.reloadOnJoin(() => reloads++);

    // The first join comes after the first load: a change in between only
    // shows through this reload.
    onStatus(RealtimeSubscribeStatus.subscribed, null);
    expect(reloads, 1);

    // App in the background, socket gone, back: missed events never come.
    onStatus(RealtimeSubscribeStatus.channelError, Exception('closed'));
    onStatus(RealtimeSubscribeStatus.timedOut, null);
    expect(reloads, 1);
    onStatus(RealtimeSubscribeStatus.subscribed, null);
    expect(reloads, 2);

    onStatus(RealtimeSubscribeStatus.closed, null);
    onStatus(RealtimeSubscribeStatus.subscribed, null);
    expect(reloads, 3);
  });
}
