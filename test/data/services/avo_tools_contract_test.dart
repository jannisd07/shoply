// What the app's tool handlers tell the model, against the tool texts of the
// edge function (`supabase/functions/_shared/avo_tools.ts`, G7 part E):
// get_lists and get_shopping_history carry what their descriptions name,
// get_challenge_status points to no removed screen (F6), and the plan tools
// say "coming soon" while the meal plan is unreleased.
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shoply/core/modules/app_modules.dart';
import 'package:shoply/data/models/diet_challenge.dart';
import 'package:shoply/data/models/shopping_history.dart';
import 'package:shoply/data/models/shopping_list_model.dart';
import 'package:shoply/data/services/avo_assistant_service.dart';

ShoppingListModel _list({int? open, bool shared = false}) => ShoppingListModel(
  id: 'w',
  name: 'Wocheneinkauf',
  ownerId: 'u1',
  isShared: shared,
  itemCount: 5,
  uncheckedCount: open,
  createdAt: DateTime(2026, 11),
  updatedAt: DateTime(2026, 11, 9),
);

ShoppingHistory _trip({String? chain}) => ShoppingHistory(
  id: 'h1',
  userId: 'u1',
  listName: 'Wocheneinkauf',
  totalItems: 2,
  completedAt: DateTime(2026, 11, 8, 18, 30),
  storeChainId: chain,
  items: const [
    ShoppingHistoryItem(id: 'i1', historyId: 'h1', name: 'Milch', quantity: 1),
    ShoppingHistoryItem(id: 'i2', historyId: 'h1', name: 'Brot', quantity: 1),
  ],
);

/// A [WidgetRef] with [overrides], as the tool path gets it.
Future<WidgetRef> _ref(WidgetTester tester, List<Override> overrides) async {
  late WidgetRef ref;
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: overrides,
      child: Consumer(
        builder: (context, r, _) {
          ref = r;
          return const SizedBox();
        },
      ),
    ),
  );
  return ref;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('get_lists', () {
    test('names items, open items and whether a list is shared', () {
      expect(avoListSummary(_list(open: 3, shared: true)), {
        'id': 'w',
        'name': 'Wocheneinkauf',
        'item_count': 5,
        'open_items': 3,
        'shared': true,
      });
    });

    test('leaves out open items it does not know, and never a market', () {
      final summary = avoListSummary(_list());
      expect(summary.containsKey('open_items'), isFalse);
      expect(summary['shared'], isFalse);
      expect(summary.containsKey('market'), isFalse);
    });
  });

  group('get_shopping_history', () {
    test('carries the market of a trip that has one', () {
      final summary = avoTripSummary(_trip(chain: 'lidl'));
      expect(summary['market'], 'Lidl');
      expect(summary['list_name'], 'Wocheneinkauf');
      expect(summary['item_count'], 2);
      expect(summary['items'], ['Milch', 'Brot']);
    });

    test('says nothing about a market the trip does not have', () {
      expect(avoTripSummary(_trip()).containsKey('market'), isFalse);
    });
  });

  group('get_challenge_status', () {
    test('without a challenge it points to no challenge screen (F6)', () {
      final result = avoChallengeStatus(const []);
      expect(result['found'], 0);
      final note = result['note']! as String;
      expect(note, contains('no challenge screen'));
      expect(note, isNot(contains('Challenges screen off the calorie')));
      expect(result.containsKey('challenges'), isFalse);
    });

    test('an active challenge is reported as before', () {
      final now = DateTime(2026, 1, 1);
      final result = avoChallengeStatus([
        DietChallenge(
          id: 'c1',
          userId: 'u',
          type: ChallengeType.noSugar30,
          startedAt: now,
          createdAt: now,
          dailyCheckins: const {'2026-01-01': true},
        ),
      ]);
      expect(result['found'], 1);
      expect(result.containsKey('note'), isFalse);
    });
  });

  testWidgets(
    'while the meal plan is unreleased, the plan tools say "coming soon", '
    'never "off", and show no switch-on card',
    (tester) async {
      final service = AvoAssistantService.forTest();
      final ref = await _ref(tester, [
        moduleEnabledProvider.overrideWith((ref, m) => false),
      ]);
      for (final (tool, input) in <(String, Map<String, Object?>)>[
        ('get_plan', {'from': null, 'days': null}),
        (
          'add_to_plan',
          {
            'date': '2026-11-11',
            'recipe_id': 'r',
            'recipe_name': null,
            'servings': 2,
          },
        ),
        ('move_in_plan', {'entry_id': 'e1', 'date': '2026-11-12'}),
        // Without list_id: the write marker would look the list name up.
        ('plan_to_list', {'from': '2026-11-09', 'to': '2026-11-15'}),
      ]) {
        final payloads = <AvoWidgetPayload>[];
        final block = await service.debugRunToolCall(
          tool,
          input,
          ref,
          payloads,
          health: true,
          body: true,
        );
        expect(block['is_error'], isTrue, reason: tool);
        final content = block['content'] as String;
        expect(content, contains('"not_available":true'), reason: tool);
        expect(content, contains('"coming_soon":true'), reason: tool);
        expect(
          payloads.where((p) => p.kind == AvoPayloadKind.moduleOff),
          isEmpty,
          reason: tool,
        );
      }
    },
    skip: AppModule.mealPlan.released,
  );
}
