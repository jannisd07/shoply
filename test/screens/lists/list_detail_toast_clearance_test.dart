// F1 I3: in the list the undo toast rests 8 pt above the add field, and
// above the start suggestions while they stand over the empty, focused
// field, so neither the toast nor its tap guard covers a suggestion.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shoply/core/localization/app_translations.dart';
import 'package:shoply/core/modules/app_modules.dart';
import 'package:shoply/data/models/shopping_item_model.dart';
import 'package:shoply/data/models/shopping_list_model.dart';
import 'package:shoply/data/repositories/item_repository.dart';
import 'package:shoply/data/services/connectivity_service.dart';
import 'package:shoply/data/services/offline_cache_service.dart';
import 'package:shoply/data/services/tip_service.dart';
import 'package:shoply/presentation/screens/lists/list_detail_screen.dart';
import 'package:shoply/presentation/screens/lists/widgets/add_suggestion_panel.dart';
import 'package:shoply/presentation/screens/lists/widgets/list_detail_data.dart';
import 'package:shoply/presentation/screens/onboarding/onboarding_steps.dart';
import 'package:shoply/presentation/state/auth_provider.dart';
import 'package:shoply/presentation/state/items_provider.dart';
import 'package:shoply/presentation/widgets/design/add_item_accessory.dart';
import 'package:shoply/presentation/widgets/design/undo_toast.dart';
import 'package:shoply/presentation/widgets/slots/b_slots.dart';
import 'package:shoply/presentation/widgets/tips/tip_slot.dart';

import '../../layout/layout_matrix.dart';

const _listId = 'l1';
final _today = DateTime(2026, 11, 27, 10);

String _en(String key) => AppTranslations.get(key, 'en');

ShoppingItemModel _item(String id, String name) => ShoppingItemModel(
  id: id,
  listId: _listId,
  name: name,
  quantity: 1,
  category: 'dairy',
  categoryId: 'dairy',
  createdAt: _today,
  updatedAt: _today,
);

class _FakeRepository extends Fake implements ItemRepository {}

class _FakeItems extends ItemsNotifier {
  _FakeItems(List<ShoppingItemModel> start)
    : super(_FakeRepository(), _listId) {
    state = AsyncData(start);
  }

  @override
  Future<void> loadItems() async {}
}

class _Actions extends ListDetailActions {
  @override
  Future<void> openShopping(BuildContext context, String listId) async {}

  @override
  Future<void> refreshLists(WidgetRef ref) async {}
}

Future<void> _pump(WidgetTester tester, {required bool focused}) async {
  await loadLayoutFonts();
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final tips = TipService(clock: () => _today)..attach(prefs);
  tester.view.physicalSize = const Size(390 * 3, kLayoutHeight * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        tipServiceProvider.overrideWithValue(tips),
        itemsNotifierProvider.overrideWith(
          (ref, id) => _FakeItems([
            for (var i = 0; i < 6; i++) _item('i$i', 'Artikel $i'),
          ]),
        ),
        listDetailListProvider.overrideWith(
          (ref, id) => ShoppingListModel(
            id: _listId,
            name: 'Lidl',
            ownerId: 'u1',
            createdAt: _today,
            updatedAt: _today,
          ),
        ),
        listDetailMembersProvider.overrideWith((ref, id) async => const []),
        authUserIdProvider.overrideWithValue('u1'),
        currentUserProvider.overrideWith((ref) async => null),
        cachedUserProfileProvider.overrideWithValue(
          const CachedUserProfile(
            userId: 'u1',
            displayName: 'Lena',
            onboardingCompleted: true,
          ),
        ),
        addFrequentItemNamesProvider.overrideWith((ref) async => const []),
        isOfflineProvider.overrideWithValue(false),
        offersAvailableProvider.overrideWithValue(false),
        moduleEnabledProvider.overrideWith((ref, module) => true),
        listDetailActionsProvider.overrideWithValue(_Actions()),
      ],
      child: layoutHarness(
        const LayoutCase(width: 390, scale: 1),
        AvoToastHost(
          child: ListDetailScreen(
            listId: _listId,
            listName: 'Lidl',
            arrival: focused ? OnboardingArrival.created : null,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

Future<Rect> _showToast(WidgetTester tester) async {
  AvoToast.show(
    tester.element(find.byType(ListDetailScreen)),
    message: 'Milch gelöscht',
    actionLabel: 'Widerrufen',
    onAction: () {},
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
  return tester.getRect(
    find
        .ancestor(
          of: find.text('Milch gelöscht'),
          matching: find.byType(DecoratedBox),
        )
        .first,
  );
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 11));
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  testWidgets('field not focused: 8 pt above the add field', (tester) async {
    await _pump(tester, focused: false);
    expect(find.byType(AddSuggestionPanel), findsNothing);
    final toast = await _showToast(tester);
    final field = tester.getRect(find.byType(AddItemAccessory));
    expect(toast.bottom, closeTo(field.top - 8, 0.5));
    await _settle(tester);
  });

  testWidgets('empty focused field: 8 pt above the start suggestions', (
    tester,
  ) async {
    await _pump(tester, focused: true);
    expect(find.text(_en('list_detail_start_1')), findsOneWidget);
    final panel = tester.getRect(find.byType(AddSuggestionPanel));
    final toast = await _showToast(tester);
    expect(toast.bottom, closeTo(panel.top - 8, 0.5));

    // Typing hides the suggestions: the toast comes down to the field.
    await tester.enterText(find.byType(EditableText), 'M');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
    final field = tester.getRect(find.byType(AddItemAccessory));
    final lower = tester.getRect(
      find
          .ancestor(
            of: find.text('Milch gelöscht'),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    expect(lower.bottom, greaterThan(toast.bottom));
    expect(lower.bottom, lessThanOrEqualTo(field.top - 7.5));
    await _settle(tester);
  });
}
