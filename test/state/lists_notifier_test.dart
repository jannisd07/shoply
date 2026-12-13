import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shoply/data/models/shopping_list_model.dart';
import 'package:shoply/data/repositories/list_repository.dart';
import 'package:shoply/data/services/offline_cache_service.dart';
import 'package:shoply/presentation/state/lists_provider.dart';

ShoppingListModel _list({String name = 'Wocheneinkauf', int? itemCount}) =>
    ShoppingListModel(
      id: 'l1',
      name: name,
      ownerId: 'me',
      itemCount: itemCount,
      createdAt: DateTime.utc(2026, 12, 1),
      updatedAt: DateTime.utc(2026, 12, 13),
    );

/// Answers [getUserLists] with [answer] and counts the calls.
class _Repo extends Fake implements ListRepository {
  Future<List<ShoppingListModel>> Function() answer = () async => [_list()];
  int loads = 0;

  set lists(List<ShoppingListModel> lists) => answer = () async => lists;

  @override
  Future<List<ShoppingListModel>> getUserLists() {
    loads++;
    return answer();
  }

  @override
  Future<ShoppingListModel> updateList(
    String listId,
    Map<String, dynamic> updates,
  ) async => _list();

  @override
  void subscribeToItemChanges(Function() onUpdate) {}

  @override
  void unsubscribeFromItemChanges() {}
}

Future<void> _settle() async {
  for (var i = 0; i < 10; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await OfflineCacheService.instance.clearCache();
  });

  // Every test uses its own account id: the notifier keeps the last lists
  // per account in a static field.
  ListsNotifier notifier(
    _Repo repo,
    String userId, {
    Stream<bool> connectivity = const Stream.empty(),
    DateTime Function()? clock,
    List<List<Map<String, String>>>? widgetLists,
    void Function()? onRecentItems,
  }) => ListsNotifier(
    repo,
    userId,
    connectivityChanges: connectivity,
    clock: clock,
    updateWidgetLists: (lists) async => widgetLists?.add(lists),
    refreshRecentItems: () async => onRecentItems?.call(),
  );

  testWidgets('a hanging load ends in an error after the timeout', (
    tester,
  ) async {
    final repo = _Repo()
      ..answer = () => Completer<List<ShoppingListModel>>().future;
    final n = notifier(repo, 'u-timeout');
    await tester.pump();
    expect(n.state.isLoading, isTrue);

    await tester.pump(const Duration(seconds: 9));
    expect(n.state.isLoading, isTrue);
    await tester.pump(const Duration(seconds: 2));
    expect(n.state, isA<AsyncError<List<ShoppingListModel>>>());
    expect(n.state.error, isA<TimeoutException>());
    n.dispose();
  });

  testWidgets('a hanging load keeps the cached lists', (tester) async {
    await tester.runAsync(
      () => OfflineCacheService.instance.cacheLists([
        _list(name: 'Aus dem Cache'),
      ], userId: 'u-timeout-cache'),
    );
    final repo = _Repo()
      ..answer = () => Completer<List<ShoppingListModel>>().future;
    final n = notifier(repo, 'u-timeout-cache');
    await tester.pump(const Duration(seconds: 11));

    expect(n.state.valueOrNull?.single.name, 'Aus dem Cache');
    expect(n.state.isLoading, isFalse);
    n.dispose();
  });

  testWidgets('an answer after the time limit still shows (G10 Abnahme 2)', (
    tester,
  ) async {
    final late = Completer<List<ShoppingListModel>>();
    final repo = _Repo()..answer = () => late.future;
    final n = notifier(repo, 'u-late');
    await tester.pump(const Duration(seconds: 11));
    expect(n.state, isA<AsyncError<List<ShoppingListModel>>>());

    late.complete([_list(name: 'Spät')]);
    await tester.pump();
    expect(n.state.valueOrNull?.single.name, 'Spät');
    n.dispose();
  });

  testWidgets('a late answer does not undo a reorder made meanwhile', (
    tester,
  ) async {
    ShoppingListModel named(String id, int order) => ShoppingListModel(
      id: id,
      name: id,
      ownerId: 'me',
      orderIndex: order,
      createdAt: DateTime.utc(2026, 12, 1),
      updatedAt: DateTime.utc(2026, 12, 13),
    );
    final repo = _Repo()..lists = [named('a', 0), named('b', 1)];
    final n = notifier(repo, 'u-late-reorder');
    await tester.pump();
    final late = Completer<List<ShoppingListModel>>();
    repo.answer = () => late.future;
    unawaited(n.loadLists());
    await tester.pump(const Duration(seconds: 11));

    await n.reorderLists(1, 0);
    expect([for (final l in n.state.value!) l.id], ['b', 'a']);
    late.complete([named('a', 0), named('b', 1)]);
    await tester.pump();
    expect([for (final l in n.state.value!) l.id], ['b', 'a']);
    n.dispose();
  });

  test('an older answer never replaces a newer one or a reorder', () async {
    ShoppingListModel named(String id, int order) => ShoppingListModel(
      id: id,
      name: id,
      ownerId: 'me',
      orderIndex: order,
      createdAt: DateTime.utc(2026, 12, 1),
      updatedAt: DateTime.utc(2026, 12, 13),
    );
    final repo = _Repo()..lists = [named('a', 0), named('b', 1)];
    final n = notifier(repo, 'u-order');
    await _settle();

    // A load from before the reorder answers (within the limit) after it.
    final slow = Completer<List<ShoppingListModel>>();
    repo.answer = () => slow.future;
    final before = n.loadLists();
    await n.reorderLists(1, 0);
    slow.complete([named('a', 0), named('b', 1)]);
    await before;
    expect([for (final l in n.state.value!) l.id], ['b', 'a']);

    // Two loads: the older answers last.
    final older = Completer<List<ShoppingListModel>>();
    repo.answer = () => older.future;
    final first = n.loadLists();
    repo.lists = [named('b', 0), named('a', 1), named('c', 2)];
    await n.loadLists();
    older.complete([named('a', 0)]);
    await first;
    expect([for (final l in n.state.value!) l.id], ['b', 'a', 'c']);
    n.dispose();
  });

  testWidgets('a late answer a newer load overtook is dropped', (tester) async {
    final late = Completer<List<ShoppingListModel>>();
    final repo = _Repo()..answer = () => late.future;
    final n = notifier(repo, 'u-late-overtaken');
    await tester.pump(const Duration(seconds: 11));
    repo.lists = [_list(name: 'Neu')];
    await n.loadLists();
    expect(n.state.valueOrNull?.single.name, 'Neu');

    late.complete([_list(name: 'Alt')]);
    await tester.pump();
    expect(n.state.valueOrNull?.single.name, 'Neu');
    n.dispose();
  });

  test('reloads when the connection comes back, not when it goes', () async {
    final online = StreamController<bool>.broadcast();
    final repo = _Repo();
    final n = notifier(repo, 'u-reconnect', connectivity: online.stream);
    await _settle();
    expect(repo.loads, 1);

    online.add(false);
    await _settle();
    expect(repo.loads, 1);

    online.add(true);
    await _settle();
    expect(repo.loads, 2);

    n.dispose();
    await _settle();
    expect(online.hasListener, isFalse);
    await online.close();
  });

  test('the same lists again set no new state and touch no widget', () async {
    final repo = _Repo();
    final widgetLists = <List<Map<String, String>>>[];
    final n = notifier(repo, 'u-same', widgetLists: widgetLists);
    await _settle();
    expect(n.state.valueOrNull, [_list()]);
    expect(widgetLists, hasLength(1));

    var changes = 0;
    n.addListener((_) => changes++, fireImmediately: false);

    repo.lists = [_list()]; // new, equal instances
    await n.loadLists();
    expect(changes, 0);
    expect(widgetLists, hasLength(1));

    // Only a count changed: new state, the widget's list picker stays.
    repo.lists = [_list(itemCount: 4)];
    await n.loadLists();
    expect(changes, 1);
    expect(widgetLists, hasLength(1));

    // Renamed: the widget follows.
    repo.lists = [_list(name: 'Neu', itemCount: 4)];
    await n.loadLists();
    expect(changes, 2);
    expect(widgetLists, hasLength(2));
    expect(widgetLists.last.single['name'], 'Neu');
    n.dispose();
  });

  test('widget suggestions refresh at most once per 10 minutes', () async {
    var now = DateTime(2026, 12, 13, 10);
    var refreshes = 0;
    final repo = _Repo();
    final n = notifier(
      repo,
      'u-recent',
      clock: () => now,
      onRecentItems: () => refreshes++,
    );
    await _settle();
    expect(refreshes, 1);

    repo.lists = [_list(itemCount: 7)];
    await n.loadLists();
    now = now.add(const Duration(minutes: 9));
    await n.loadLists();
    expect(refreshes, 1);

    now = now.add(const Duration(minutes: 2));
    await n.loadLists();
    expect(refreshes, 2);
    n.dispose();
  });
}
