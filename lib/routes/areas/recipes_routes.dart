import 'package:flutter/cupertino.dart';
import 'package:go_router/go_router.dart';
import 'package:shoply/data/models/recipe.dart';
import 'package:shoply/presentation/screens/recipes/all_recipes_screen.dart';
import 'package:shoply/presentation/screens/recipes/category_recipes_screen.dart';
import 'package:shoply/presentation/screens/recipes/creators_screen.dart';
import 'package:shoply/presentation/screens/recipes/multi_step_recipe_screen.dart';
import 'package:shoply/presentation/screens/recipes/my_recipes_screen.dart';
import 'package:shoply/presentation/screens/recipes/recipe_author_page.dart';
import 'package:shoply/presentation/screens/recipes/recipe_detail_screen.dart';
import 'package:shoply/presentation/screens/recipes/recipe_drafts_screen.dart';
import 'package:shoply/presentation/screens/recipes/recipes_home_data.dart';
import 'package:shoply/presentation/screens/recipes/recipes_screen.dart';
import 'package:shoply/presentation/screens/recipes/saved_recipes_screen.dart';
import 'package:shoply/presentation/screens/recipes/widgets/recipes_library_data.dart'
    show creatorPath;
import 'package:shoply/routes/app_branch.dart';
import 'package:shoply/routes/areas/plan_routes.dart';
import 'package:shoply/routes/route_paths.dart';

/// Routes of the Rezepte tab branch (Teil A).
final List<RouteBase> recipesBranchRoutes = [
  GoRoute(
    path: RoutePaths.recipes,
    name: 'recipes',
    pageBuilder: (context, state) => NoTransitionPage(
      key: state.pageKey,
      child: RecipesScreen(
        initialQuery: state.uri.queryParameters['q'],
        initialSegment: state.uri.queryParameters['segment'] == 'plan'
            ? RecipesSegment.plan
            : null,
      ),
    ),
    routes: [
      // The editor opens full screen above the tab bar (Konzept 13 §17);
      // `?draftId=` / `?recipeId=` or the same keys in `extra`.
      GoRoute(
        path: 'add',
        name: 'add-recipe',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) {
          final extra = state.extra as Map<String, dynamic>?;
          final query = state.uri.queryParameters;
          return CupertinoPage(
            key: state.pageKey,
            fullscreenDialog: true,
            child: MultiStepRecipeScreen(
              draftId: query['draftId'] ?? extra?['draftId'] as String?,
              recipeId: query['recipeId'] ?? extra?['recipeId'] as String?,
            ),
          );
        },
      ),
      GoRoute(
        path: 'drafts',
        name: 'recipe-drafts',
        builder: (context, state) => const RecipeDraftsScreen(),
      ),
      GoRoute(
        path: 'saved',
        name: 'saved-recipes',
        builder: (context, state) => const SavedRecipesScreen(),
      ),
      GoRoute(
        path: 'my',
        name: 'my-recipes',
        builder: (context, state) => const MyRecipesScreen(),
      ),
      GoRoute(
        path: 'creators',
        name: 'creators',
        builder: (context, state) => const CreatorsScreen(),
      ),
      GoRoute(
        path: 'popular',
        name: 'popular-recipes',
        builder: (context, state) => const AllRecipesScreen(popularOnly: true),
      ),
      GoRoute(
        path: 'all',
        name: 'all-recipes',
        builder: (context, state) => AllRecipesScreen(
          initialFilter: RecipeListFilter.byId(
            state.uri.queryParameters['filter'],
          ),
          initialSort: RecipeSort.byId(state.uri.queryParameters['sort']),
        ),
      ),
      GoRoute(
        path: 'category/:categoryId',
        name: 'category-recipes',
        builder: (context, state) {
          final categoryId = state.pathParameters['categoryId']!;
          return CategoryRecipesScreen(
            categoryId: categoryId,
            initialFilter: RecipeListFilter.byId(
              state.uri.queryParameters['filter'],
            ),
            initialSort: RecipeSort.byId(state.uri.queryParameters['sort']),
          );
        },
      ),
      // A creator page, inside the tab (tab bar and its insets stay). Before
      // ':recipeId' so "author" is never read as a recipe id.
      GoRoute(
        path: 'author/:authorId',
        name: 'author-profile',
        builder: (context, state) {
          final extra = state.extra;
          return RecipeAuthorPage(
            authorId: state.pathParameters['authorId']!,
            authorName: extra is Map ? extra['authorName'] as String? : null,
          );
        },
      ),
      GoRoute(
        path: ':recipeId',
        name: 'recipe-detail',
        builder: (context, state) {
          final recipeId = state.pathParameters['recipeId']!;
          final extra = state.extra;
          return RecipeDetailScreen(
            recipeId: recipeId,
            initialRecipe: extra is Recipe ? extra : null,
          );
        },
        // Teil B: e.g. 'to-plan' ("Anderes Datum …" for the Wochenplan).
        routes: planRecipeRoutes,
      ),
    ],
  ),
  // Wochenplan segment of the Rezepte tab. Its push screens (Teil B) are
  // children of this route.
  GoRoute(
    path: RoutePaths.plan,
    name: 'plan',
    pageBuilder: (context, state) => NoTransitionPage(
      key: state.pageKey,
      child: const RecipesScreen(initialSegment: RecipesSegment.plan),
    ),
    routes: planChildRoutes,
  ),
];

/// Recipe routes outside the tab bar (Teil A): the old creator path and
/// the shared recipe deep link.
final List<RouteBase> recipesRoutes = [
  // Links (`shoply://author/<id>`, `https://…/author/<id>`) and older
  // callers: the creator page lives in the Rezepte tab now. A redirect
  // drops `extra`, so the page names the creator from the catalogue.
  GoRoute(
    path: '/author/:authorId',
    name: 'author-link',
    redirect: (context, state) =>
        creatorPath(state.pathParameters['authorId']!),
  ),
  // Deep link route for shared recipes (accessible without auth context)
  GoRoute(
    path: '/recipe/:recipeId',
    name: 'shared-recipe',
    builder: (context, state) {
      final recipeId = state.pathParameters['recipeId']!;
      final extra = state.extra;
      return RecipeDetailScreen(
        recipeId: recipeId,
        initialRecipe: extra is Recipe ? extra : null,
      );
    },
  ),
];
