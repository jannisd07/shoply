import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/data/repositories/item_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('the first join loads nothing, every rejoin reloads (G10)', () {
    var reloads = 0;
    final onStatus = ItemRepository.reloadOnRejoin(() => reloads++);

    onStatus(RealtimeSubscribeStatus.subscribed, null);
    expect(reloads, 0, reason: 'the list was just loaded');

    // App in the background, socket gone, back: missed events never come.
    onStatus(RealtimeSubscribeStatus.channelError, Exception('closed'));
    onStatus(RealtimeSubscribeStatus.timedOut, null);
    expect(reloads, 0);
    onStatus(RealtimeSubscribeStatus.subscribed, null);
    expect(reloads, 1);

    onStatus(RealtimeSubscribeStatus.closed, null);
    onStatus(RealtimeSubscribeStatus.subscribed, null);
    expect(reloads, 2);
  });
}
