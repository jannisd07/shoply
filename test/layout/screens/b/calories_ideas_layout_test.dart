// Layout matrix for S21 "Ideen für heute" (kalorien.md).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:shoply/data/models/nutrition_info.dart';
import 'package:shoply/data/models/recipe.dart';
import 'package:shoply/data/services/calorie_recipe_nudge_service.dart';
import 'package:shoply/presentation/screens/calories/what_can_i_eat_screen.dart';
import 'package:shoply/presentation/state/calorie_diary_provider.dart';

import '../../../screens/calories/calorie_fakes.dart';
import '../../layout_matrix.dart';

late CalorieTestEnv _env;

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

List<Override> _overrides({
  int kcalGoal = 2000,
  List<RecipeSuggestion>? ideas,
  bool noGoal = false,
}) =>
    [
      ..._env.overrides(goalValue: noGoal ? null : goal(kcal: kcalGoal)),
      calorieIdeasProvider.overrideWith((ref, bucket) async =>
          ideas ??
          [
            _recipe('r1', 'Ofengemüse mit Feta, Zucchini, Paprika und einer sehr langen Beschreibung', 520, 35,
                onList: ['Feta', 'Zucchini', 'Paprika']),
            _recipe('r2', 'Tomatensuppe', 280, 20),
            _recipe('r3', 'Linsencurry', 450, 25, onList: ['Linsen']),
          ]),
    ];

Widget _scope(List<Override> overrides) => ProviderScope(overrides: overrides, child: const WhatCanIEatScreen());

void main() {
  setUpAll(() async {
    _env = await CalorieTestEnv.create(
      stored: {kToday: usualDay()},
      server: {kToday: usualDay()},
      storedGoal: goal(),
    );
  });

  layoutMatrix(
    'Calories ideas, with recipes (S21)',
    (context) => _scope(_overrides()),
    checkTapTargets: true,
    afterPump: (tester) async {
      expect(find.text('Tomatensuppe', skipOffstage: false), findsOneWidget);
    },
  );

  layoutMatrix(
    'Calories ideas, no recipe fits (S21)',
    (context) => _scope(_overrides(ideas: const [])),
  );

  layoutMatrix(
    'Calories ideas, under 150 kcal left (S21)',
    (context) => _scope(_overrides(kcalGoal: 1450)),
  );

  layoutMatrix(
    'Calories ideas, over the goal (S21)',
    (context) => _scope(_overrides(kcalGoal: 1240)),
  );

  layoutMatrix(
    'Calories ideas, no goal (S21)',
    (context) => _scope(_overrides(noGoal: true)),
  );
}
