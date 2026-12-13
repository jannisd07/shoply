// G10: "geteilt mit …" in the list header. A failed read (offline) is not
// kept for the session: the next visit reads again. A good answer is kept,
// so the second visit shows the names at once.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:shoply/data/repositories/list_repository.dart';
import 'package:shoply/presentation/screens/lists/widgets/list_detail_data.dart';
import 'package:shoply/presentation/state/auth_provider.dart';
import 'package:shoply/presentation/state/lists_provider.dart';

class _Members implements ListRepository {
  int reads = 0;
  bool failing = true;

  @override
  Future<List<Map<String, dynamic>>> getListMembers(String listId) async {
    reads++;
    if (failing) throw Exception('offline');
    return [
      {
        'user_id': 'me',
        'user': {'display_name': 'Jannis'},
      },
      {
        'user_id': 'lena',
        'user': {'display_name': 'Lena'},
      },
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// One visit of the list screen: listens until the answer is there, then
/// leaves (the listener closes).
Future<AsyncValue<List<String>>> _visit(ProviderContainer container) async {
  final sub = container.listen(listDetailMembersProvider('l1'), (_, _) {});
  try {
    await container.read(listDetailMembersProvider('l1').future);
  } catch (_) {
    // The screen shows no names; the state below says why.
  }
  final value = sub.read();
  sub.close();
  // Lets an unused provider go (autoDispose runs after a microtask).
  await Future<void>.delayed(Duration.zero);
  return value;
}

void main() {
  late _Members repo;
  late ProviderContainer container;
  late StreamController<bool> online;

  setUp(() {
    repo = _Members();
    online = StreamController<bool>.broadcast();
    container = ProviderContainer(
      overrides: [
        authUserIdProvider.overrideWithValue('me'),
        listRepositoryProvider.overrideWithValue(repo),
        listDetailOnlineChangesProvider.overrideWithValue(online.stream),
      ],
    );
  });

  tearDown(() {
    container.dispose();
    return online.close();
  });

  test('offline while the list is open: back online reads again', () async {
    final sub = container.listen(listDetailMembersProvider('l1'), (_, _) {});
    addTearDown(sub.close);
    await expectLater(
      container.read(listDetailMembersProvider('l1').future),
      throwsException,
    );
    expect(repo.reads, 1);

    repo.failing = false;
    online.add(false);
    await pumpEventQueue();
    expect(repo.reads, 1, reason: 'going offline reads nothing');
    online.add(true);
    await pumpEventQueue();
    expect(repo.reads, 2);
    expect(sub.read().valueOrNull, ['Lena']);

    online.add(true);
    await pumpEventQueue();
    expect(repo.reads, 2, reason: 'a good answer is kept');
  });

  test('offline on the first visit: the next visit reads again', () async {
    final first = await _visit(container);
    expect(first.hasError, isTrue);
    expect(repo.reads, 1);

    repo.failing = false;
    final second = await _visit(container);
    expect(repo.reads, 2);
    expect(second.valueOrNull, ['Lena']);
  });

  test('once read, kept for the session', () async {
    repo.failing = false;
    expect((await _visit(container)).valueOrNull, ['Lena']);
    repo.failing = true;
    expect((await _visit(container)).valueOrNull, ['Lena']);
    expect(repo.reads, 1);
  });
}
