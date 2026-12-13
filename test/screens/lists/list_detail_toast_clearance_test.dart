// F1 I3 / G4: in the list the undo toast rests 8 pt above the add field,
// and above the row of suggestion chips while it stands over the focused
// field (start chips while empty, the typed text while typing), so neither
// the toast nor its tap guard covers a chip.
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
import 'package:shoply/presentation/screens/lists/widgets/add_suggestions.dart';
import 'package:shoply/presentation/screens/lists/widgets/list_detail_data.dart';
import 'package:shoply/presentation/screens/onboarding/onboarding_steps.dart';
import 'package:shoply/presentation/state/auth_provider.dart';
import 'package:shoply/presentation/state/items_provider.dart';
import 'package:shoply/presentation/widgets/design/add_item_accessory.dart';
import 'package:shoply/presentation/widgets/design/suggestion_chips.dart';
import 'package:shoply/presentation/widgets/design/undo_toast.dart';
import 'package:shoply/presentation/widgets/slots/b_slots.dart';
import 'package:shoply/presentation/widgets/tips/tip_slot.dart';

import '../../layout/layout_matrix.dart';
import '../offers/offer_test_harness.dart';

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

Future<void> _pump(
  WidgetTester tester, {
  required bool focused,
  LayoutCase layout = const LayoutCase(width: 390, scale: 1),
  bool offers = false,
}) async {
  await loadLayoutFonts();
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final tips = TipService(clock: () => _today)..attach(prefs);
  tester.view.physicalSize = Size(layout.width * 3, kLayoutHeight * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        tipServiceProvider.overrideWithValue(tips),
        if (offers)
          // Teil B with a market and an offer for "Milch" (the badge).
          ...offersOn(
            items: [for (var i = 0; i < 6; i++) _item('i$i', 'Artikel $i')],
            suggestions: [testOffer()],
          )
        else ...[
          itemsNotifierProvider.overrideWith(
            (ref, id) => _FakeItems([
              for (var i = 0; i < 6; i++) _item('i$i', 'Artikel $i'),
            ]),
          ),
          isOfflineProvider.overrideWithValue(false),
          offersAvailableProvider.overrideWithValue(false),
          moduleEnabledProvider.overrideWith((ref, module) => true),
        ],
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
        addRestockNamesProvider.overrideWithValue(const []),
        addTripCandidatesProvider.overrideWithValue(const []),
        listDetailActionsProvider.overrideWithValue(_Actions()),
      ],
      child: layoutHarness(
        layout,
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
  return _toastRect(tester);
}

Rect _toastRect(WidgetTester tester) => tester.getRect(
  find
      .ancestor(
        of: find.text('Milch gelöscht'),
        matching: find.byType(DecoratedBox),
      )
      .first,
);

/// Types [text] into the focused field; the toast follows on the next frames.
Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(EditableText), text);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 11));
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  testWidgets('field not focused: no chips, 8 pt above the add field', (
    tester,
  ) async {
    await _pump(tester, focused: false);
    expect(find.byType(SuggestionChipRow), findsNothing);
    final toast = await _showToast(tester);
    final field = tester.getRect(find.byType(AddItemAccessory));
    expect(toast.bottom, closeTo(field.top - 8, 0.5));
    await _settle(tester);
  });

  testWidgets('empty focused field: 8 pt above the start chips', (
    tester,
  ) async {
    await _pump(tester, focused: true);
    expect(find.text(_en('list_detail_start_1')), findsOneWidget);
    final chips = tester.getRect(find.byType(SuggestionChipRow));
    final toast = await _showToast(tester);
    expect(toast.bottom, closeTo(chips.top - 8, 0.5));

    // Typing keeps one row of chips (the typed text first): the toast stays
    // above it.
    await _type(tester, 'M');
    final typed = tester.getRect(find.byType(SuggestionChipRow));
    final field = tester.getRect(find.byType(AddItemAccessory));
    final now = _toastRect(tester);
    expect(now.bottom, lessThanOrEqualTo(typed.top - 7.5));
    expect(now.bottom, lessThan(field.top));
    expect(now.bottom, closeTo(toast.bottom, 0.5));
    await _settle(tester);
  });

  testWidgets('a long typed text wraps its chip: the toast clears both lines', (
    tester,
  ) async {
    await _pump(tester, focused: true);
    await _showToast(tester);
    await _type(
      tester,
      'Laktosefreie Bio-Vollmilch 3,8 % für den Kaffee am Morgen',
    );
    final chips = tester.getRect(find.byType(SuggestionChipRow));
    expect(chips.height, greaterThan(44), reason: 'two lines');
    expect(_toastRect(tester).bottom, lessThanOrEqualTo(chips.top - 7.5));
    await _settle(tester);
  });

  testWidgets('largest text: the toast clears the chips (two lines counted)', (
    tester,
  ) async {
    await _pump(
      tester,
      focused: true,
      layout: const LayoutCase(width: 320, scale: 3.1),
    );
    final chips = tester.getRect(find.byType(SuggestionChipRow));
    final toast = await _showToast(tester);
    expect(toast.bottom, lessThanOrEqualTo(chips.top - 7.5));
    await _settle(tester);
  });

  testWidgets('the price badge on the typed chip: the toast clears it too', (
    tester,
  ) async {
    await _pump(tester, focused: true, offers: true);
    await _type(tester, 'Milch');
    // Past the offer search's typing pause.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    final row = tester.widget<SuggestionChipRow>(
      find.byType(SuggestionChipRow),
    );
    final badge = row.chips.first.badge;
    expect(badge, isNotNull, reason: 'an offer for "Milch"');
    final pill = tester.getRect(
      find
          .ancestor(
            of: find.descendant(
              of: find.byType(SuggestionChipRow),
              matching: find.text(badge!),
            ),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    final chips = tester.getRect(find.byType(SuggestionChipRow));
    expect(pill.top, lessThan(chips.top), reason: 'it reaches above the row');
    final toast = await _showToast(tester);
    expect(toast.bottom, closeTo(pill.top - 8, 0.5));
    await _settle(tester);
  });
}
