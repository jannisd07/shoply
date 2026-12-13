import 'package:flutter/cupertino.dart';
import 'package:go_router/go_router.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/localization/localization_helper.dart';
import 'package:shoply/presentation/screens/lists/all_lists_screen.dart';
import 'package:shoply/presentation/screens/lists/list_activities_screen.dart';
import 'package:shoply/presentation/screens/lists/list_detail_screen.dart';
import 'package:shoply/presentation/screens/lists/shopping_mode_screen.dart';
import 'package:shoply/presentation/screens/onboarding/onboarding_steps.dart';
import 'package:shoply/routes/app_branch.dart';
import 'package:shoply/routes/deep_links.dart';
import 'package:shoply/routes/route_paths.dart';

/// Routes of the Listen tab branch (Teil A): the overview and, below it, one
/// list, its activities and its shopping mode (D2: the tab bar stays visible
/// on a list; the shopping mode opens above it).
final List<RouteBase> listsBranchRoutes = [
  GoRoute(
    path: RoutePaths.lists,
    name: 'lists',
    pageBuilder: (context, state) =>
        NoTransitionPage(key: state.pageKey, child: const AllListsScreen()),
    routes: [
      GoRoute(
        path: ':listId',
        name: 'list-detail',
        pageBuilder: (context, state) {
          final listId = state.pathParameters['listId']!;
          final listName = listNameOf(context, state);
          // `?arrival=` from the end of the onboarding (Konzept 17 §3.12).
          final arrival = OnboardingArrival.fromId(
            state.uri.queryParameters[OnboardingArrival.queryKey],
          );
          return CupertinoPage(
            key: state.pageKey,
            child: ListDetailScreen(
              listId: listId,
              listName: listName,
              arrival: arrival,
            ),
          );
        },
        routes: [
          GoRoute(
            path: 'activities',
            name: 'list-activities',
            builder: (context, state) {
              final listId = state.pathParameters['listId']!;
              final listName = listNameOf(context, state);
              return ListActivitiesScreen(listId: listId, listName: listName);
            },
          ),
          // `RoutePaths.shopping(listId)`: full screen on the root navigator,
          // pushed like a page (Reduce Motion: a short cross-fade).
          GoRoute(
            path: 'shopping',
            name: 'list-shopping',
            parentNavigatorKey: rootNavigatorKey,
            pageBuilder: (context, state) =>
                shoppingModePage(state, reduceMotion: context.reduceMotion),
          ),
        ],
      ),
    ],
  ),
];

/// The page of the shopping mode route: an iOS push, or a cross-fade with
/// Reduce Motion.
Page<void> shoppingModePage(GoRouterState state, {required bool reduceMotion}) {
  final child = ShoppingModeScreen(listId: state.pathParameters['listId']!);
  if (!reduceMotion) {
    return CupertinoPage<void>(key: state.pageKey, child: child);
  }
  return CustomTransitionPage<void>(
    key: state.pageKey,
    transitionDuration: AvoMotion.fadeReduced,
    reverseTransitionDuration: AvoMotion.fadeReduced,
    transitionsBuilder: (context, animation, secondary, child) =>
        FadeTransition(opacity: animation, child: child),
    child: child,
  );
}

/// Shared-list and invite deep links (Teil A), aliases of `/lists/:listId`.
/// Logged-out users are sent to sign in first (top-level redirect).
final List<RouteBase> listsRoutes = [
  GoRoute(
    path: '/list/:listId',
    name: 'shared-list',
    redirect: (context, state) => sharedListTarget(state),
  ),
  GoRoute(
    path: '/invite/:listId',
    name: 'list-invite',
    redirect: (context, state) => sharedListTarget(state),
  ),
];

/// Maps `/list/:id` and `/invite/:id` onto the canonical `/lists/:id` route.
/// With a valid `?code=` (an invitation, see `PendingLink.joinCode`) it goes
/// to `/join/<CODE>` instead, so the person joins before the list opens.
String sharedListTarget(GoRouterState state) =>
    sharedListTargetFor(state.uri, state.pathParameters['listId']);

/// [sharedListTarget] for [uri] and its `:listId` path parameter.
String sharedListTargetFor(Uri uri, String? listIdParam) {
  final join = joinPathFor(uri.queryParameters['code']);
  if (join != null) return join;
  final listId = listIdParam ?? uri.pathSegments.last;
  return RoutePaths.list(listId, name: uri.queryParameters['name']);
}

/// The list name from `?name=` for the title until the list itself is
/// loaded; without one a translated "Einkaufsliste" (was English for
/// everybody, G9).
String listNameOf(BuildContext context, GoRouterState state) {
  final name = state.uri.queryParameters['name']?.trim();
  return name == null || name.isEmpty ? context.tr('list_fallback_title') : name;
}
