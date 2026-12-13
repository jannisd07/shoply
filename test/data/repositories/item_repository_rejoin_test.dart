import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/data/repositories/item_repository.dart';
import 'package:shoply/data/repositories/realtime_echo_filter.dart';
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

  // G12-B: a DELETE filtered on list_id never arrives (default replica
  // identity), so the channel also hears unfiltered deletes and keeps only
  // those of the open list that this device did not do itself.
  group('unfiltered deletes', () {
    PostgresChangePayload deleted(Object? id) => PostgresChangePayload(
      schema: 'public',
      table: 'shopping_items',
      commitTimestamp: DateTime(2026, 12, 13),
      eventType: PostgresChangeEvent.delete,
      newRecord: const {},
      oldRecord: {'id': ?id},
      errors: null,
    );

    test("a partner's delete on the open list reloads", () {
      var reloads = 0;
      ItemRepository.deleteListener(
        hasItem: (id) => id == 'm',
        isOwnEcho: (_) => false,
        onUpdate: () => reloads++,
      )(deleted('m'));
      expect(reloads, 1);
    });

    test('an id of another list does nothing (no echo check either)', () {
      var reloads = 0;
      var echoChecks = 0;
      final listener = ItemRepository.deleteListener(
        hasItem: (id) => id == 'm',
        isOwnEcho: (_) {
          echoChecks++;
          return false;
        },
        onUpdate: () => reloads++,
      );
      listener(deleted('other-list-item'));
      listener(deleted(null));
      listener(deleted(42));
      expect(reloads, 0);
      expect(echoChecks, 0);
    });

    test('with the real echo filter: own delete once, then foreign', () {
      final echoes = RealtimeEchoFilter();
      var reloads = 0;
      final listener = ItemRepository.deleteListener(
        hasItem: (_) => true,
        isOwnEcho: (p) =>
            echoes.isEcho(EchoEventType.delete, p.newRecord, p.oldRecord),
        onUpdate: () => reloads++,
      );
      echoes.rememberDelete('m');
      listener(deleted('m'));
      expect(reloads, 0, reason: 'my own delete');
      listener(deleted('m'));
      expect(reloads, 1, reason: 'used up: a second event is foreign');
    });

    test('the echo of an own delete does nothing', () {
      var reloads = 0;
      ItemRepository.deleteListener(
        hasItem: (_) => true,
        isOwnEcho: (_) => true,
        onUpdate: () => reloads++,
      )(deleted('m'));
      expect(reloads, 0);
    });
  });
}
