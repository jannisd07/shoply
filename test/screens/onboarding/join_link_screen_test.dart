import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/data/models/shopping_list_model.dart';
import 'package:shoply/presentation/screens/lists/widgets/all_lists_data.dart';
import 'package:shoply/presentation/screens/lists/widgets/list_info_actions.dart';
import 'package:shoply/presentation/screens/onboarding/steps/join_step.dart';

import '../lists/all_lists_fakes.dart';

ShoppingListModel _list({String? code = 'AB12CD'}) => ShoppingListModel(
  id: 'l1',
  name: 'Lidl',
  ownerId: 'owner',
  shareCode: code,
  isShared: true,
  createdAt: DateTime(2026, 12, 1),
  updatedAt: DateTime(2026, 12, 1),
);

/// `/join/<code>`: who was already on the list opens it without the
/// "joined" welcome, also before the own lists are loaded (F2 finding).
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<String?> openAndJoin(
    WidgetTester tester, {
    required AsyncValue<List<ShoppingListModel>> ownLists,
    required FakeListActions actions,
  }) async {
    String? opened;
    final router = GoRouter(
      initialLocation: '/join/ab12cd',
      routes: [
        GoRoute(
          path: '/join/:code',
          builder: (_, state) =>
              JoinLinkScreen(code: state.pathParameters['code'] ?? ''),
        ),
        GoRoute(
          path: '/lists/:id',
          builder: (_, state) {
            opened = state.uri.toString();
            return const SizedBox.shrink();
          },
        ),
        GoRoute(path: '/lists', builder: (_, _) => const SizedBox.shrink()),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          allListsSourceProvider.overrideWithValue(ownLists),
          listActionsProvider.overrideWithValue(actions),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          builder: (context, child) => AvoDesignScope(child: child!),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Join'));
    await tester.pumpAndSettle();
    return opened;
  }

  testWidgets('lists not loaded yet, already a member: no "joined" welcome', (
    tester,
  ) async {
    final actions = FakeListActions(joinResult: _list())..joinAdded = false;
    final opened = await openAndJoin(
      tester,
      ownLists: const AsyncLoading(),
      actions: actions,
    );
    expect(actions.joined, ['AB12CD']);
    expect(opened, '/lists/l1?name=Lidl');
  });

  testWidgets('a new member arrives with the "joined" welcome', (
    tester,
  ) async {
    final actions = FakeListActions(joinResult: _list());
    final opened = await openAndJoin(
      tester,
      ownLists: const AsyncData([]),
      actions: actions,
    );
    expect(opened, '/lists/l1?name=Lidl&arrival=joined');
  });

  testWidgets('a list among the own lists opens without asking the server', (
    tester,
  ) async {
    final actions = FakeListActions(joinResult: _list());
    final opened = await openAndJoin(
      tester,
      ownLists: AsyncData([_list()]),
      actions: actions,
    );
    expect(actions.joined, isEmpty);
    expect(opened, '/lists/l1?name=Lidl');
  });
}
