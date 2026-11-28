// S21 "Ideen für heute" of docs/redesign/b-screens/kalorien.md: the recipes
// that fit today's budget, filters in place, the empty states and a tap that
// opens the recipe.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:shoply/data/models/nutrition_info.dart';
import 'package:shoply/data/models/recipe.dart';
import 'package:shoply/data/services/calorie_recipe_nudge_service.dart';
import 'package:shoply/presentation/state/calorie_diary_provider.dart';
import 'package:shoply/presentation/widgets/design/avo_figure.dart';
import 'package:shoply/presentation/widgets/design/empty_state.dart';

import 'calorie_fakes.dart';

RecipeSuggestion _recipe(String id, String name, int kcal, int minutes, {List<String> onList = const []}) =>
    RecipeSuggestion(
      recipe: Recipe(
        id: id,
        name: name,
        description: '',
        imageUrl: '',
        prepTimeMinutes: minutes,
        cookTimeMinutes: 0,
        defaultServings: 2,
        ingredients: const [],
        instructions: const [],
        authorId: 'a',
        authorName: 'Avo',
        createdAt: DateTime(2026, 11, 1),
        nutrition: NutritionInfo(calories: kcal),
      ),
      matchedListItems: onList,
    );

final _ideas = [
  _recipe('r1', 'Ofengemüse mit Feta', 520, 35, onList: ['Feta', 'Zucchini', 'Paprika']),
  _recipe('r2', 'Tomatensuppe', 280, 20),
  _recipe('r3', 'Linsencurry', 450, 25, onList: ['Linsen']),
];

/// 1.360 kcal eaten of 2.000: 640 left, the budget bucket is 600.
Future<List<Override>> _setup({
  int kcalGoal = 2000,
  List<RecipeSuggestion>? ideas,
  bool noGoal = false,
  bool offline = false,
}) async {
  final env = await CalorieTestEnv.create(
    stored: {kToday: usualDay()},
    server: {kToday: usualDay()},
    storedGoal: noGoal ? null : goal(kcal: kcalGoal),
  );
  return [
    ...env.overrides(goalValue: noGoal ? null : goal(kcal: kcalGoal), offline: offline),
    calorieIdeasProvider.overrideWith((ref, bucket) async => ideas ?? _ideas),
  ];
}

void main() {
  testWidgets('title, budget line with the meal, rows with kcal, minutes and list ingredients', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpCaloriesFlow(tester, overrides: await _setup(), initial: '/calories/ideas');
    await settleFrames(tester);

    expect(find.text('Ideas for today'), findsOneWidget);
    expect(find.text('640 kcal left · Lunch'), findsOneWidget);
    expect(find.text('Ofengemüse mit Feta'), findsOneWidget);
    expect(find.text('520 kcal · 35 min'), findsOneWidget);
    expect(find.text('3 ingredients are on your list'), findsOneWidget);
    expect(find.text('1 ingredient is on your list'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Ofengemüse mit Feta, 520 calories, 35 minutes, 3 ingredients')), findsOneWidget);
    expect(find.byType(Slider), findsNothing);
    semantics.dispose();
  });

  testWidgets('filters narrow the list (all chosen must match) and reset brings it back', (tester) async {
    await pumpCaloriesFlow(tester, overrides: await _setup(), initial: '/calories/ideas');
    await settleFrames(tester);
    expect(find.text('Reset'), findsNothing);

    await tester.tap(find.text('Up to 400 kcal'));
    await settleFrames(tester);
    expect(find.text('Tomatensuppe'), findsOneWidget);
    expect(find.text('Linsencurry'), findsNothing);

    // The chips scroll sideways; the test font is wide, so bring it into view.
    await tester.ensureVisible(find.text('Uses my list'));
    await tester.pump();
    await tester.tap(find.text('Uses my list'));
    await settleFrames(tester);
    expect(find.text('Tomatensuppe'), findsNothing);
    expect(find.text('No recipe matches these filters.'), findsOneWidget);

    await tester.ensureVisible(find.text('Reset').first);
    await tester.pump();
    await tester.tap(find.text('Reset').first);
    await settleFrames(tester);
    expect(find.text('Ofengemüse mit Feta'), findsOneWidget);
  });

  testWidgets('a tap on a recipe opens it above this screen; back returns here', (tester) async {
    final router = await pumpCaloriesFlow(tester, overrides: await _setup(), initial: '/calories/ideas');
    await settleFrames(tester);

    await tester.tap(find.text('Tomatensuppe'));
    await settleFrames(tester);
    expect(find.text('Rezept r2'), findsOneWidget);

    router.pop();
    await settleFrames(tester);
    expect(find.text('Ideas for today'), findsOneWidget);
  });

  testWidgets('no goal: no budget, one button to set one', (tester) async {
    await pumpCaloriesFlow(tester, overrides: await _setup(noGoal: true), initial: '/calories/ideas');
    await settleFrames(tester);

    expect(find.text('Without a goal there\'s no budget.'), findsOneWidget);
    expect(find.text('Set a goal'), findsOneWidget);
    expect(find.text('Ofengemüse mit Feta'), findsNothing);
  });

  testWidgets('under 150 kcal left: a symbol (no figure), "All recipes"', (tester) async {
    await pumpCaloriesFlow(tester, overrides: await _setup(kcalGoal: 1450), initial: '/calories/ideas');
    await settleFrames(tester);

    expect(find.text('Only 90 kcal left today.'), findsOneWidget);
    expect(find.text('That\'s not enough for a full meal.'), findsOneWidget);
    expect(find.text('All recipes'), findsOneWidget);
    expect(find.byType(AvoFigure), findsNothing);
    expect(find.text('Up to 400 kcal'), findsNothing);
  });

  testWidgets('over the goal: how far over and what tomorrow brings', (tester) async {
    await pumpCaloriesFlow(tester, overrides: await _setup(kcalGoal: 1240), initial: '/calories/ideas');
    await settleFrames(tester);

    expect(find.text('You\'re 120 kcal over your goal today.'), findsOneWidget);
    expect(find.text('Tomorrow starts again at 1,240 kcal.'), findsOneWidget);
  });

  testWidgets('no recipe fits: Avo thinks, one way to discover recipes', (tester) async {
    await pumpCaloriesFlow(tester, overrides: await _setup(ideas: const []), initial: '/calories/ideas');
    await settleFrames(tester);

    expect(find.text('None of your recipes fit 640 kcal right now.'), findsOneWidget);
    expect(find.text('Discover recipes'), findsOneWidget);
    expect(find.byType(AvoFigure), findsOneWidget);
    expect(find.byType(EmptyState), findsOneWidget);
  });

  testWidgets('offline: a status row, the saved recipes stay', (tester) async {
    await pumpCaloriesFlow(tester, overrides: await _setup(offline: true), initial: '/calories/ideas');
    await settleFrames(tester);

    expect(find.text('You\'re offline. Only saved recipes are shown.'), findsOneWidget);
    expect(find.text('Tomatensuppe'), findsOneWidget);
  });

  testWidgets('German texts', (tester) async {
    await pumpCaloriesFlow(tester, overrides: await _setup(), initial: '/calories/ideas', locale: const Locale('de'));
    await settleFrames(tester);

    expect(find.text('Ideen für heute'), findsOneWidget);
    expect(find.text('Noch 640 kcal · Mittagessen'), findsOneWidget);
    expect(find.text('Bis 400 kcal'), findsOneWidget);
    expect(find.text('520 kcal · 35 Min'), findsOneWidget);
    expect(find.text('3 Zutaten stehen auf deiner Liste'), findsOneWidget);
  });
}
