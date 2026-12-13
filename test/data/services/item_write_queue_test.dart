import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shoply/data/models/shopping_item_model.dart';
import 'package:shoply/data/services/item_write_queue.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Clock {
  DateTime now = DateTime.utc(2026, 11, 27, 12);
  void advance(Duration d) => now = now.add(d);
}

/// Records every timer the queue asks for instead of waiting.
class _Timers {
  final List<Duration> requested = [];
  Timer call(Duration d, void Function() _) {
    requested.add(d);
    return Timer(const Duration(days: 365), () {});
  }
}

/// Fails with [errors] in order, then succeeds; an add answers with the
/// row under its own id (or [serverIds] when set, like a server that picks
/// its own).
class _Server {
  _Server([List<Object>? errors]) : errors = errors ?? [];
  final List<Object> errors;
  final List<String> calls = [];
  bool serverIds = false;
  int _ids = 0;

  /// Calls wait for this while set (a slow answer).
  Completer<void>? gate;

  Future<ShoppingItemModel?> call(ItemWrite w) async {
    calls.add('${w.kind.name}:${w.itemId}');
    final wait = gate;
    if (wait != null) await wait.future;
    if (errors.isNotEmpty) throw errors.removeAt(0);
    switch (w.kind) {
      case ItemWriteKind.add:
        final id = serverIds ? 'srv-${++_ids}' : w.itemId;
        return _item(id, w.columns['name'] as String);
      case ItemWriteKind.update:
      case ItemWriteKind.increase:
        return _item(w.itemId, 'Milch');
      case ItemWriteKind.delete:
        return null;
    }
  }
}

final _at = DateTime.utc(2026, 11, 27, 11);

ShoppingItemModel _item(String id, String name) => ShoppingItemModel(
  id: id,
  listId: 'l1',
  name: name,
  createdAt: _at,
  updatedAt: _at,
);

ItemWrite _check(String id, {bool checked = true, String? user}) =>
    ItemWrite.update(
      listId: 'l1',
      itemId: id,
      columns: {'is_checked': checked},
      userId: user,
    );

ItemWrite _add(String id, String name, {String? user}) => ItemWrite.add(
  placeholder: _item(id, name),
  request: {'name': name, 'quantity': 1.0},
  userId: user,
);

const _offline = SocketException('Failed host lookup');
const _refused = PostgrestException(
  message: 'new row violates row-level security policy',
  code: '42501',
);

void main() {
  late SharedPreferences prefs;
  late _Clock clock;
  late _Timers timers;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    clock = _Clock();
    timers = _Timers();
  });

  /// [user] null: a queue without accounts. [signedIn] decides what the
  /// current account is when there are accounts.
  ItemWriteQueue queue(
    _Server server, {
    String? user,
    String? Function()? signedIn,
    bool Function()? online,
    Duration sendTimeout = const Duration(seconds: 15),
  }) => ItemWriteQueue(
    send: server.call,
    prefs: () async => prefs,
    currentUserId: signedIn ?? (user == null ? null : () => user),
    isOnline: online,
    storageKey: 'q_test',
    now: () => clock.now,
    timerFactory: timers.call,
    sendTimeout: sendTimeout,
  );

  group('isRetryableItemWriteError', () {
    test('no connection or no valid sign-in: retried later', () {
      for (final error in <Object>[
        _offline,
        TimeoutException('slow'),
        http.ClientException('Connection closed'),
        const HttpException('reset'),
        AuthRetryableFetchException(message: 'refresh failed'),
        const AuthException('User not authenticated'),
        AuthSessionMissingException(),
        const PostgrestException(message: 'bad gateway', code: '502'),
        const PostgrestException(message: 'busy', code: '429'),
        const PostgrestException(message: 'expired', code: '401'),
        const PostgrestException(message: 'jwt expired', code: 'PGRST301'),
        const PostgrestException(message: 'no db', code: 'PGRST000'),
        const PostgrestException(message: 'timeout', code: '57014'),
      ]) {
        expect(isRetryableItemWriteError(error), isTrue, reason: '$error');
      }
    });

    test('refused by the server or unknown: not retried', () {
      for (final error in <Object>[
        _refused,
        const PostgrestException(message: 'no row', code: 'PGRST116'),
        const PostgrestException(message: 'duplicate', code: '23505'),
        const PostgrestException(message: 'bad uuid', code: '22P02'),
        const PostgrestException(message: 'forbidden', code: '403'),
        Exception('offline'),
        StateError('bug'),
      ]) {
        expect(isRetryableItemWriteError(error), isFalse, reason: '$error');
      }
    });
  });

  test('a write that goes through leaves the queue and is reported', () async {
    final server = _Server();
    final q = queue(server);
    final events = <ItemWriteEvent>[];
    q.events.listen(events.add);
    await q.enqueueAndWait(_check('a'));
    expect(server.calls, ['update:a']);
    expect(q.writes, isEmpty);
    expect(events.single, isA<ItemWriteSent>());
    // Storing the emptied queue follows the answer (the caller does not
    // wait for it; the write was stored before it was sent).
    await pumpEventQueue();
    expect(prefs.getString('q_test'), isNull);
  });

  test('two taps before the first send are one write', () async {
    final server = _Server()..gate = Completer<void>();
    final q = queue(server);
    await q.ready;
    final first = q.enqueueAndWait(_check('a'));
    final second = q.enqueueAndWait(_check('a', checked: false));
    expect(q.writes, hasLength(1));
    server.gate!.complete();
    await first;
    await second;
    expect(server.calls, ['update:a']);
  });

  test('a write is stored before it is sent (write-ahead)', () async {
    final server = _Server()..gate = Completer<void>();
    final q = queue(server);
    unawaited(q.enqueueAndWait(_check('a')));
    await pumpEventQueue();
    expect(server.calls, ['update:a'], reason: 'on its way');
    expect(prefs.getString('q_test'), contains('"a"'));
    // The app is closed now: a new start finds the write.
    final again = queue(_Server());
    await again.ready;
    expect(again.writes.single.itemId, 'a');
    server.gate!.complete();
  });

  test('without a connection the write waits and backs off', () async {
    final server = _Server([_offline, _offline]);
    final q = queue(server);
    await q.enqueueAndWait(_check('a'));
    expect(q.writes.single.attempts, 1);
    expect(timers.requested.last, const Duration(seconds: 2));

    clock.advance(const Duration(seconds: 2));
    await q.processDue();
    expect(q.writes.single.attempts, 2);
    expect(timers.requested.last, const Duration(seconds: 4));

    // Connection back: sent at once, no waiting for the backoff.
    await q.retryAll();
    expect(server.calls, ['update:a', 'update:a', 'update:a']);
    expect(q.writes, isEmpty);
  });

  test('a refusal drops the write and tells the waiting caller', () async {
    final server = _Server([_refused]);
    final q = queue(server);
    final events = <ItemWriteEvent>[];
    q.events.listen(events.add);
    await expectLater(q.enqueueAndWait(_check('a')), throwsA(_refused));
    expect(q.writes, isEmpty);
    final rejected = events.single as ItemWriteRejected;
    expect(rejected.write.itemId, 'a');
    expect(rejected.reported, isTrue);
  });

  test('a later refusal nobody waits for is reported as not told', () async {
    var online = false;
    final server = _Server([_refused]);
    final q = queue(server, online: () => online);
    final events = <ItemWriteEvent>[];
    q.events.listen(events.add);
    await q.enqueueAndWait(_check('a'));
    expect(server.calls, isEmpty, reason: 'offline: waits');
    online = true;
    await q.retryAll();
    expect((events.single as ItemWriteRejected).reported, isFalse);
  });

  test(
    'two changes of one row become one write, the newer value wins',
    () async {
      final server = _Server([_offline]);
      final q = queue(server);
      await q.enqueueAndWait(_check('a'));
      await q.enqueue(
        ItemWrite.update(listId: 'l1', itemId: 'a', columns: {'quantity': 3}),
      );
      await q.enqueue(_check('a', checked: false));
      expect(q.writes, hasLength(1));
      expect(q.writes.single.columns, {'is_checked': false, 'quantity': 3});
    },
  );

  test(
    'while offline nothing is tried; the connection coming back sends',
    () async {
      var online = false;
      final server = _Server();
      final q = queue(server, online: () => online);
      await q.enqueueAndWait(_check('a'));
      expect(server.calls, isEmpty);
      expect(
        timers.requested.last,
        ItemWriteQueue.maxDelay,
        reason: 'slow poll',
      );
      online = true;
      await q.retryAll();
      expect(server.calls, ['update:a']);
      expect(q.writes, isEmpty);
    },
  );

  test(
    'deleting an item whose add never left the device sends nothing',
    () async {
      var online = false;
      final server = _Server();
      final q = queue(server, online: () => online);
      await q.enqueue(_add('p1', 'Milch'));
      await q.enqueue(
        ItemWrite.update(listId: 'l1', itemId: 'p1', columns: {'quantity': 2}),
      );
      await q.enqueue(ItemWrite.delete(listId: 'l1', itemId: 'p1'));
      expect(q.writes, isEmpty);
      online = true;
      await q.retryAll();
      expect(server.calls, isEmpty);
    },
  );

  test('an add tried once is deleted after it, under its own id', () async {
    final server = _Server([_offline]);
    final q = queue(server);
    await q.enqueueAndWait(_add('p1', 'Milch'));
    // The failed try might have reached the server after all.
    await q.enqueue(ItemWrite.delete(listId: 'l1', itemId: 'p1'));
    await q.retryAll();
    await pumpEventQueue();
    expect(server.calls, ['add:p1', 'add:p1', 'delete:p1']);
  });

  group('C2: a held delete after an add', () {
    test(
      'released before the add left the device: both go, nothing is sent',
      () async {
        var online = false;
        final server = _Server();
        final q = queue(server, online: () => online);
        await q.enqueue(_add('p1', 'Milch'));
        final held = ItemWrite.delete(
          listId: 'l1',
          itemId: 'p1',
          notBefore: clock.now.add(const Duration(minutes: 1)),
        );
        await q.enqueue(held);
        await q.release(held.id);
        expect(q.writes, isEmpty);
        online = true;
        await q.retryAll();
        expect(server.calls, isEmpty);
      },
    );

    test(
      'its time ran out offline: dropped with the add when online',
      () async {
        var online = false;
        final server = _Server();
        final q = queue(server, online: () => online);
        await q.enqueue(_add('p1', 'Milch'));
        await q.enqueue(
          ItemWrite.delete(
            listId: 'l1',
            itemId: 'p1',
            notBefore: clock.now.add(const Duration(seconds: 5)),
          ),
        );
        clock.advance(const Duration(seconds: 6));
        online = true;
        await q.retryAll();
        expect(server.calls, isEmpty);
        expect(q.writes, isEmpty);
      },
    );

    test(
      'the add was tried: the delete reaches only that row, by its id',
      () async {
        final server = _Server([_offline]);
        final q = queue(server);
        await q.enqueueAndWait(_add('p1', 'Milch'));
        final held = ItemWrite.delete(
          listId: 'l1',
          itemId: 'p1',
          notBefore: clock.now.add(const Duration(minutes: 1)),
        );
        await q.enqueue(held);
        await q.release(held.id);
        await q.retryAll();
        await pumpEventQueue();
        expect(server.calls.last, 'delete:p1');
        expect(server.calls.where((c) => c.startsWith('delete')), [
          'delete:p1',
        ]);
      },
    );
  });

  test('a server that picks its own id: later writes follow the row', () async {
    final server = _Server([_offline])..serverIds = true;
    final q = queue(server);
    await q.enqueueAndWait(_add('p1', 'Milch'));
    await q.enqueue(_check('p1'));
    await q.retryAll();
    await pumpEventQueue();
    expect(server.calls, ['add:p1', 'add:p1', 'update:srv-1']);
    expect(q.writes, isEmpty);
  });

  test('a refused add takes its later writes with it', () async {
    final server = _Server([_offline, _refused]);
    final q = queue(server);
    final events = <ItemWriteEvent>[];
    q.events.listen(events.add);
    await q.enqueueAndWait(_add('p1', 'Milch'));
    await q.enqueue(_check('p1'));
    await q.retryAll();
    await pumpEventQueue();
    expect(q.writes, isEmpty);
    final rejected = events.whereType<ItemWriteRejected>().single;
    expect(rejected.dropped.single.kind, ItemWriteKind.update);
  });

  test('rows go side by side: a slow row does not hold up another', () async {
    final slow = Completer<void>();
    final calls = <String>[];
    final q = ItemWriteQueue(
      send: (w) async {
        calls.add(w.itemId);
        if (w.itemId == 'a') await slow.future;
        return null;
      },
      timerFactory: timers.call,
      now: () => clock.now,
    );
    unawaited(q.enqueueAndWait(_check('a')));
    await q.enqueueAndWait(_check('b'));
    expect(calls, ['a', 'b']);
    expect(q.writes.single.itemId, 'a', reason: 'b is through, a is not');
    slow.complete();
    await pumpEventQueue();
    expect(q.writes, isEmpty);
  });

  test(
    'a held delete waits for its time or release; cancel takes it back',
    () async {
      final server = _Server();
      final q = queue(server);
      final held = ItemWrite.delete(
        listId: 'l1',
        itemId: 'a',
        row: _item('a', 'Milch'),
        notBefore: clock.now.add(const Duration(minutes: 1)),
      );
      await q.enqueueAndWait(held);
      expect(server.calls, isEmpty);
      expect(timers.requested.last, const Duration(minutes: 1));
      expect(q.pendingFor('l1').single.rowModel?.name, 'Milch');

      expect(await q.cancel(held.id), isTrue);
      expect(q.writes, isEmpty);
      expect(await q.cancel(held.id), isFalse);

      final again = ItemWrite.delete(
        listId: 'l1',
        itemId: 'b',
        notBefore: clock.now.add(const Duration(minutes: 1)),
      );
      await q.enqueue(again);
      await q.release(again.id);
      expect(server.calls, ['delete:b']);

      final timed = ItemWrite.delete(
        listId: 'l1',
        itemId: 'c',
        notBefore: clock.now.add(const Duration(seconds: 5)),
      );
      await q.enqueue(timed);
      clock.advance(const Duration(seconds: 5));
      await q.processDue();
      expect(server.calls, ['delete:b', 'delete:c']);
    },
  );

  test(
    'cancel during a failing send still takes the write back (M1)',
    () async {
      final server = _Server([_offline])..gate = Completer<void>();
      final q = queue(server);
      final held = ItemWrite.delete(listId: 'l1', itemId: 'a');
      unawaited(q.enqueue(held));
      await pumpEventQueue();
      expect(server.calls, ['delete:a'], reason: 'on its way');
      final cancelled = q.cancel(held.id);
      server.gate!.complete();
      expect(
        await cancelled,
        isTrue,
        reason: 'the try failed, it still waited',
      );
      expect(q.writes, isEmpty);
    },
  );

  test('waiting writes survive a restart and go out then', () async {
    final offline = _Server([_offline]);
    final first = queue(offline, user: 'u1');
    await first.enqueueAndWait(_check('a', user: 'u1'));
    expect(prefs.getString('q_test_u1'), isNotNull, reason: "u1's own key");
    first.dispose();

    final server = _Server();
    final second = queue(server, user: 'u1');
    await second.ready;
    expect(second.pendingFor('l1').single.itemId, 'a');
    await second.retryAll();
    expect(server.calls, ['update:a']);
    expect(prefs.getString('q_test_u1'), isNull);
  });

  test("another account's writes are neither shown nor sent", () async {
    final offline = _Server([_offline]);
    final first = queue(offline, user: 'u1');
    await first.enqueueAndWait(_check('a', user: 'u1'));
    first.dispose();

    final server = _Server();
    timers.requested.clear();
    final other = queue(server, user: 'u2');
    await other.ready;
    expect(other.pendingFor('l1'), isEmpty);
    expect(other.pendingCount, 0);
    await other.retryAll();
    expect(server.calls, isEmpty);
    expect(other.writes, isEmpty, reason: "u1's writes are not even loaded");
    expect(prefs.getString('q_test_u1'), contains('"a"'), reason: 'kept');
    expect(timers.requested, isEmpty, reason: 'nothing planned for it');
  });

  group('I3: signed out', () {
    test('nothing is shown, sent or planned, nothing is dropped', () async {
      String? user = 'u1';
      var online = false;
      final server = _Server();
      final q = queue(server, signedIn: () => user, online: () => online);
      await q.enqueueAndWait(_check('a', user: 'u1'));
      expect(q.pendingCount, 1);

      user = null; // The session ended.
      online = true;
      timers.requested.clear();
      await q.retryAll();
      expect(server.calls, isEmpty);
      expect(q.pendingFor('l1'), isEmpty);
      expect(timers.requested, isEmpty);
      expect(q.writes, hasLength(1), reason: 'kept for the next sign-in');

      user = 'u1';
      await q.retryAll();
      expect(server.calls, ['update:a']);
    });

    test('an expired sign-in keeps the write instead of dropping it', () async {
      final server = _Server([
        const PostgrestException(message: 'JWT expired', code: 'PGRST301'),
        const AuthException('User not authenticated'),
      ]);
      final q = queue(server, user: 'u1');
      await q.enqueueAndWait(_check('a', user: 'u1'));
      await q.retryAll();
      expect(q.writes, hasLength(1));
      await q.retryAll();
      expect(q.writes, isEmpty);
      expect(server.calls, hasLength(3));
    });

    test(
      'after a sign-out the queue stores nothing, a sign-in reads again',
      () async {
        String? user = 'u1';
        var online = false;
        final q = queue(_Server(), signedIn: () => user, online: () => online);
        await q.enqueueAndWait(_check('a', user: 'u1'));
        expect(prefs.getString('q_test_u1'), contains('"a"'));

        // A deliberate sign-out: the queue forgets, the account's values go.
        user = null;
        await q.accountChanged(null);
        await prefs.remove('q_test_u1');
        await q.enqueue(_check('b'));
        expect(
          prefs.getString('q_test_u1'),
          isNull,
          reason: 'nothing written back',
        );

        user = 'u1';
        online = true;
        await q.accountChanged('u1');
        expect(q.writes, isEmpty, reason: 'what the device has: nothing');
      },
    );

    test('a sign-out nobody asked for keeps the stored writes', () async {
      String? user = 'u1';
      var online = false;
      final server = _Server();
      final q = queue(server, signedIn: () => user, online: () => online);
      await q.enqueueAndWait(_check('a', user: 'u1'));
      user = null;
      await q.accountChanged(null);
      expect(prefs.getString('q_test_u1'), contains('"a"'));

      user = 'u1';
      online = true;
      await q.accountChanged('u1');
      expect(server.calls, ['update:a']);
    });

    test(
      "from A straight to B: A's writes stay in A's key and go with A",
      () async {
        String? user = 'A';
        var online = false;
        final server = _Server();
        final q = queue(server, signedIn: () => user, online: () => online);
        await q.enqueueAndWait(_check('a', user: 'A'));

        user = 'B';
        await q.accountChanged('B');
        expect(q.writes, isEmpty, reason: "A's writes left the memory");
        online = true;
        await q.enqueueAndWait(_check('b', user: 'B'));
        await q.retryAll();
        expect(server.calls, ['update:b'], reason: "B never sends A's");
        expect(prefs.getString('q_test_A'), contains('"a"'));
        expect(prefs.getString('q_test_B'), isNull, reason: "B's went out");

        user = 'A';
        await q.accountChanged('A');
        await pumpEventQueue();
        expect(server.calls, ['update:b', 'update:a']);
        expect(prefs.getString('q_test_A'), isNull);
      },
    );
  });

  group('round 2', () {
    test('N1: flush never spins on a row that cannot move', () async {
      final server = _Server();
      final q = queue(server);
      await q.enqueue(
        ItemWrite.delete(
          listId: 'l1',
          itemId: 'a',
          notBefore: clock.now.add(const Duration(minutes: 1)),
        ),
      );
      // Behind the held delete of its row: due, but never first.
      await q.enqueue(_check('a'));
      final through = await q
          .flush('l1')
          .timeout(const Duration(seconds: 2), onTimeout: () => true);
      expect(through, isFalse, reason: 'gave up instead of spinning');
      expect(server.calls, isEmpty);
    });

    test('at most four writes are on their way at once', () async {
      final answers = <Completer<void>>[];
      var running = 0;
      var most = 0;
      final q = ItemWriteQueue(
        send: (w) async {
          running++;
          if (running > most) most = running;
          final answer = Completer<void>();
          answers.add(answer);
          await answer.future;
          running--;
          return null;
        },
        timerFactory: timers.call,
        now: () => clock.now,
      );
      for (var i = 0; i < 6; i++) {
        unawaited(q.enqueue(_check('r$i')));
      }
      await pumpEventQueue();
      expect(most, ItemWriteQueue.maxParallelSends);
      expect(timers.requested, isEmpty, reason: 'no timer while full');
      while (answers.any((a) => !a.isCompleted)) {
        for (final a in answers) {
          if (!a.isCompleted) a.complete();
        }
        await pumpEventQueue();
      }
      expect(q.writes, isEmpty);
      expect(most, ItemWriteQueue.maxParallelSends);
    });

    test(
      'an answer after the try gave up pushes nothing; the next try once',
      () async {
        final answer = Completer<void>();
        var calls = 0;
        var pushes = 0;
        final q = ItemWriteQueue(
          send: (w) async {
            calls++;
            if (calls == 1) await answer.future;
            return _item(w.itemId, 'Tofu');
          },
          onSent: (_, _) => pushes++,
          timerFactory: timers.call,
          now: () => clock.now,
          sendTimeout: const Duration(milliseconds: 20),
        );
        await q.enqueueAndWait(_add('p1', 'Tofu'));
        expect(q.writes.single.attempts, 1, reason: 'the try gave up');
        answer.complete(); // The late answer of the first try.
        await pumpEventQueue();
        expect(pushes, 0);
        await q.retryAll();
        expect(pushes, 1);
        expect(q.writes, isEmpty);
      },
    );

    test('a burst of changes is stored before anything is sent', () async {
      final server = _Server()..gate = Completer<void>();
      final q = queue(server);
      final waits = [
        for (var i = 0; i < 10; i++) q.enqueueAndWait(_check('r$i')),
      ];
      await pumpEventQueue();
      final stored = prefs.getString('q_test')!;
      for (var i = 0; i < 10; i++) {
        expect(stored, contains('"r$i"'));
      }
      server.gate!.complete();
      await Future.wait(waits);
    });
  });

  group('I5: flush', () {
    test('sends the waiting writes of the list and says so', () async {
      final server = _Server([_offline]);
      final q = queue(server);
      await q.enqueueAndWait(_check('a'));
      await q.enqueue(
        ItemWrite.update(listId: 'other', itemId: 'x', columns: {'q': 1}),
      );
      expect(q.writes.first.attempts, 1);
      expect(await q.flush('l1'), isTrue);
      expect(q.pendingFor('l1'), isEmpty);
    });

    test('without a connection it says no at once', () async {
      var online = false;
      final q = queue(_Server(), online: () => online);
      await q.enqueueAndWait(_check('a'));
      expect(await q.flush('l1'), isFalse);
    });

    test('a held delete is not waited for', () async {
      final server = _Server();
      final q = queue(server);
      await q.enqueue(
        ItemWrite.delete(
          listId: 'l1',
          itemId: 'a',
          notBefore: clock.now.add(const Duration(minutes: 1)),
        ),
      );
      expect(await q.flush('l1'), isTrue);
      expect(server.calls, isEmpty);
    });

    test('a write that fails again: no', () async {
      final server = _Server([_offline, _offline]);
      final q = queue(server);
      await q.enqueueAndWait(_check('a'));
      expect(await q.flush('l1'), isFalse);
    });
  });

  // The writes carry the test clock's time: with the real clock they would
  // be younger than the cutoff once the real date passes the test date.
  test('writes older than seven days are dropped when loading', () async {
    final offline = _Server([_offline]);
    final first = queue(offline);
    await first.enqueueAndWait(
      ItemWrite.update(
        listId: 'l1',
        itemId: 'a',
        columns: {'is_checked': true},
        now: clock.now,
      ),
    );
    first.dispose();

    clock.advance(const Duration(days: 8));
    final later = queue(_Server());
    await later.ready;
    expect(later.writes, isEmpty);
  });

  test('writes younger than seven days survive loading', () async {
    final offline = _Server([_offline]);
    final first = queue(offline);
    await first.enqueueAndWait(
      ItemWrite.update(
        listId: 'l1',
        itemId: 'a',
        columns: {'is_checked': true},
        now: clock.now,
      ),
    );
    first.dispose();

    clock.advance(const Duration(days: 6));
    final later = queue(_Server([_offline]));
    await later.ready;
    expect(later.writes.map((w) => w.itemId), ['a']);
  });

  test('a send that hangs counts as no connection', () async {
    final hanging = Completer<ShoppingItemModel?>();
    final q = ItemWriteQueue(
      send: (_) => hanging.future,
      timerFactory: timers.call,
      sendTimeout: const Duration(milliseconds: 10),
      now: () => clock.now,
    );
    await q.enqueueAndWait(_check('a'));
    expect(q.writes.single.attempts, 1);
    q.dispose();
  });

  group('C1: timers that really fire', () {
    // In a widget test timers are fake and fire when the clock moves.
    testWidgets('a write behind a waiting one never makes the queue spin', (
      tester,
    ) async {
      var created = 0;
      final server = _Server([_offline]);
      final q = ItemWriteQueue(
        send: server.call,
        now: () => tester.binding.clock.now(),
        timerFactory: (delay, callback) {
          created++;
          if (created > 50) throw StateError('the queue spins');
          return Timer(delay, callback);
        },
      );
      addTearDown(q.dispose);
      // The add fails once and waits 2 s; the check-off waits behind it.
      await q.enqueueAndWait(_add('p1', 'Milch'));
      await q.enqueueAndWait(_check('p1'));
      final afterEnqueue = created;
      await tester.pump(const Duration(milliseconds: 1900));
      expect(created - afterEnqueue, lessThanOrEqualTo(2));
      expect(server.calls, ['add:p1']);

      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      expect(server.calls, ['add:p1', 'add:p1', 'update:p1']);
      expect(q.writes, isEmpty);
      expect(created, lessThan(10));
      q.dispose();
    });

    testWidgets("another account's waiting write holds up nothing", (
      tester,
    ) async {
      var created = 0;
      String? user = 'u1';
      final server = _Server([_offline]);
      final q = ItemWriteQueue(
        send: server.call,
        currentUserId: () => user,
        now: () => tester.binding.clock.now(),
        timerFactory: (delay, callback) {
          created++;
          if (created > 50) throw StateError('the queue spins');
          return Timer(delay, callback);
        },
      );
      addTearDown(q.dispose);
      await q.enqueueAndWait(_check('a', user: 'u1'));
      user = 'u2';
      await q.enqueueAndWait(_check('a', user: 'u2'));
      await tester.pump(const Duration(minutes: 5));
      expect(created, lessThan(10));
      // u2's own write went; u1's waits for u1, without a timer for it.
      expect(server.calls, ['update:a', 'update:a']);
      expect(q.writes.single.userId, 'u1');
      q.dispose();
    });

    testWidgets('a held delete behind a waiting add does not spin either', (
      tester,
    ) async {
      var created = 0;
      final server = _Server([_offline, _offline, _offline]);
      final q = ItemWriteQueue(
        send: server.call,
        now: () => tester.binding.clock.now(),
        timerFactory: (delay, callback) {
          created++;
          if (created > 50) throw StateError('the queue spins');
          return Timer(delay, callback);
        },
      );
      addTearDown(q.dispose);
      await q.enqueueAndWait(_add('p1', 'Milch'));
      final held = ItemWrite.delete(
        listId: 'l1',
        itemId: 'p1',
        notBefore: tester.binding.clock.now(),
      );
      await q.enqueue(held);
      await tester.pump(const Duration(seconds: 1));
      expect(created, lessThan(6));
      await tester.pump(const Duration(seconds: 30));
      await tester.pump();
      expect(server.calls.last, 'delete:p1');
      expect(created, lessThan(15));
      q.dispose();
    });
  });
}
