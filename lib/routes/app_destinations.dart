import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:shoply/routes/route_paths.dart';

/// Opens a place in the app by a short id, for Avo's answer cards ("Liste
/// öffnen"), notifications and widgets (Teil A, used by Teil B).
///
/// Ids: `home`, `lists`, `list:<id>`, `recipes`, `recipe:<id>`, `plan`,
/// `calories`, `offers`, `history`, `avo`, `profile`, `settings:<page>`,
/// `pro`. Tabs are switched with `go`, everything else is pushed. Returns
/// false for an unknown id.
bool openAppDestination(BuildContext context, String id) {
  final path = appDestinationPath(id);
  if (path == null) return false;
  const tabs = {
    RoutePaths.home,
    RoutePaths.lists,
    RoutePaths.recipes,
    RoutePaths.avo,
    RoutePaths.profile,
  };
  if (tabs.contains(path)) {
    context.go(path);
  } else {
    context.push(path);
  }
  return true;
}

/// The path for a destination id, or null if the id is unknown.
String? appDestinationPath(String id) {
  final colon = id.indexOf(':');
  final kind = colon < 0 ? id : id.substring(0, colon);
  final arg = colon < 0 ? '' : id.substring(colon + 1).trim();
  switch (kind) {
    case 'home':
      return RoutePaths.home;
    case 'lists':
      return RoutePaths.lists;
    case 'list':
      return arg.isEmpty ? null : RoutePaths.list(arg);
    case 'recipes':
      return RoutePaths.recipes;
    case 'recipe':
      return arg.isEmpty ? null : RoutePaths.recipe(arg);
    case 'plan':
      return RoutePaths.plan;
    case 'calories':
      return RoutePaths.calories;
    case 'offers':
      return RoutePaths.offers;
    case 'history':
      return RoutePaths.history;
    case 'avo':
      return RoutePaths.avo;
    case 'profile':
      return RoutePaths.profile;
    case 'settings':
      return arg.isEmpty ? RoutePaths.settings : '${RoutePaths.settings}/$arg';
    case 'pro':
      return RoutePaths.pro;
    default:
      return null;
  }
}
