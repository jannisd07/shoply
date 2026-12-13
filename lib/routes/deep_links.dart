import 'package:shoply/core/utils/share_code.dart';
import 'package:shoply/presentation/screens/offers/offer_paths.dart'
    show weeklyOffersLocation;
import 'package:shoply/routes/route_paths.dart';

/// The share code in a link ([parseShareCode]: dashes and spaces dropped,
/// upper case, exactly 6 letters A-Z and digits); null otherwise. Share
/// codes are upper case, so `ab12cd` finds `AB12CD`.
String? normalizeLinkJoinCode(String? raw) => parseShareCode(raw);

/// `/join/<CODE>` for the share code [raw], or null when it is not valid.
String? joinPathFor(String? raw) {
  final code = normalizeLinkJoinCode(raw);
  return code == null ? null : RoutePaths.joinCode(code);
}

/// The one place that turns a `shoply://` link into an app path (Teil A).
///
/// Widgets, Siri, controls and notifications (Teil B) open links like
/// `shoply://plan?day=2026-11-11` or `shoply://avo/voice`; the router's
/// redirect passes every custom-scheme URI through here. Links that trigger
/// an action instead of a screen (`add-item`, `create-list`) are handled by
/// `DeepLinkService` and land on Home. Unknown links land on Home too.
String mapCustomSchemeLink(Uri uri) {
  final host = uri.host;
  final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  String withQuery(String path) => uri.hasQuery ? '$path?${uri.query}' : path;
  String rest() => segments.isEmpty ? '' : '/${segments.join('/')}';

  switch (host) {
    // An invitation by share code: `shoply://join/<CODE>`.
    case 'join':
      return joinPathFor(segments.isEmpty ? null : segments.first) ??
          RoutePaths.home;

    // Shared content (ids required). A list or invite link with a valid
    // `?code=` joins by that code.
    case 'list':
    case 'invite':
      if (segments.isEmpty) return RoutePaths.home;
      return joinPathFor(uri.queryParameters['code']) ??
          '/$host/${segments.first}';
    case 'recipe':
    case 'author':
      return segments.isEmpty ? RoutePaths.home : '/$host/${segments.first}';

    // Lists: overview, one list (optionally ?focus=add), shopping mode.
    case 'lists':
      return withQuery('${RoutePaths.lists}${rest()}');
    case 'shopping':
      final listId = uri.queryParameters['list'];
      return listId == null || listId.isEmpty
          ? RoutePaths.lists
          : '${RoutePaths.lists}/$listId/shopping';

    // Recipes: saved, search (?q=), one recipe.
    case 'recipes':
      if (segments.isNotEmpty && segments.first == 'search') {
        final q = uri.queryParameters['q'];
        // Encoded again: a search like "Pasta & Salat" stays one value.
        return q == null
            ? RoutePaths.recipes
            : Uri(path: RoutePaths.recipes, queryParameters: {'q': q})
                  .toString();
      }
      return withQuery('${RoutePaths.recipes}${rest()}');

    // "Angebote der Woche": `?filter=regulars` opens "Oft gekauft", `?q=`
    // fills the search (A-R3). Deeper paths are kept as they are.
    case 'offers':
      if (segments.isNotEmpty) {
        return withQuery('${RoutePaths.offers}${rest()}');
      }
      return weeklyOffersLocation(
        regulars: uri.queryParameters['filter'] == 'regulars',
        query: uri.queryParameters['q'],
      );

    // Teil B areas and the rest of the app, path kept as is.
    case 'plan':
    case 'calories':
    case 'avo':
    case 'history':
    case 'splits':
    case 'settings':
    case 'pro':
    case 'profile':
    case 'home':
      return withQuery('/$host${rest()}');

    default:
      return RoutePaths.home;
  }
}
