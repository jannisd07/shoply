import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shoply/data/services/deep_link_service.dart';
import 'package:shoply/routes/app_branch.dart';
import 'package:shoply/routes/app_router.dart';
import 'package:shoply/routes/deep_links.dart';

/// F2: incoming share links on the app_links path (`DeepLinkService`), which
/// must reach the same targets as the router's own delivery of the link.
void main() {
  String? path(String url) => DeepLinkService.webPathFor(Uri.parse(url));

  group('join links', () {
    test('the share link the app builds opens the join screen', () {
      expect(path('https://joinavo.app/join/AB12CD'), '/join/AB12CD');
      expect(path('https://www.joinavo.app/join/AB12CD'), '/join/AB12CD');
      expect(path('https://shoplyai.app/join/AB12CD'), '/join/AB12CD');
    });

    test('lower case and spaces are tidied up', () {
      expect(path('https://joinavo.app/join/ab12cd'), '/join/AB12CD');
      expect(path('https://joinavo.app/join/%20ab12cd'), '/join/AB12CD');
    });

    test('rubbish codes land on Home', () {
      expect(path('https://joinavo.app/join'), '/home');
      expect(path('https://joinavo.app/join/AB-12'), '/home');
      expect(path('https://joinavo.app/join/%3Cb%3E'), '/home');
      expect(path('https://joinavo.app/join/${'A' * 17}'), '/home');
    });

    test('the custom scheme joins too', () {
      expect(path('shoply://join/ab12cd'), '/join/AB12CD');
      expect(path('shoply://join/AB-12'), '/home');
    });
  });

  group('invite links', () {
    test('with a valid code they join by it', () {
      expect(path('https://joinavo.app/invite/l1?code=AB12CD'), '/join/AB12CD');
      expect(path('https://joinavo.app/list/l1?code=AB12CD'), '/join/AB12CD');
      expect(path('https://joinavo.app/join/AB1-2CD'), '/join/AB12CD');
      expect(path('https://joinavo.app/invite/l1?code=ab12cd'), '/join/AB12CD');
      expect(path('shoply://invite/l1?code=AB12CD'), '/join/AB12CD');
    });

    test('without or with a broken code they open the list as before', () {
      expect(path('https://joinavo.app/invite/l1'), '/invite/l1');
      expect(path('https://joinavo.app/invite/l1?code='), '/invite/l1');
      expect(path('https://joinavo.app/invite/l1?code=a-b'), '/invite/l1');
      expect(path('shoply://invite/l1'), '/invite/l1');
      expect(path('https://joinavo.app/invite'), '/home');
    });
  });

  test('foreign hosts are rejected, also for join links', () {
    expect(path('https://evil.com/join/AB12CD'), isNull);
    expect(path('https://joinavo.app.evil.com/join/AB12CD'), isNull);
    expect(path('https://evil.com/invite/l1?code=AB12CD'), isNull);
  });

  group('custom scheme: the same target as the router (G9)', () {
    // Every `shoply://` link the app, Siri, widgets, pushes or a share hand
    // out; app_links and the router both see each one.
    const links = [
      'shoply://join/AB12CD',
      'shoply://join/ab12cd',
      'shoply://join/AB-12',
      'shoply://join',
      'shoply://invite/l1?code=AB12CD',
      'shoply://invite/l1',
      'shoply://invite',
      'shoply://list/l1',
      'shoply://list/l1?code=ab12cd',
      'shoply://list',
      'shoply://lists',
      'shoply://lists/l1?focus=add',
      'shoply://shopping?list=l1',
      'shoply://recipe/r1',
      'shoply://recipe',
      'shoply://recipes',
      'shoply://recipes/saved',
      'shoply://recipes/search?q=pasta',
      'shoply://recipes/search?q=Pasta%20%26%20Salat',
      'shoply://author/u1',
      'shoply://offers?filter=regulars&q=Milch',
      'shoply://plan?day=2026-11-11',
      'shoply://calories/water?ml=250',
      'shoply://avo/voice',
      'shoply://history/t1',
      'shoply://splits',
      'shoply://settings/offers',
      'shoply://pro',
      'shoply://profile',
      'shoply://home',
      'shoply://addItem',
      'shoply://nonsense/1',
      'shoply:///recipe/r1',
    ];

    // Guards against a second, own mapping coming back in DeepLinkService.
    test('app_links and the router agree on every link', () {
      for (final link in links) {
        final uri = Uri.parse(link);
        expect(path(link), mapCustomSchemeLink(uri), reason: link);
      }
    });

    // Agreeing is not enough: a target without a GoRoute opens the error
    // page (`/avo/voice` did, G9 fix round). Matched against the real route
    // table, without building a screen.
    test('every target is a real route', () {
      final config = _appRoutes();
      for (final link in links) {
        final target = path(link)!;
        expect(config.findMatch(target).isError, isFalse, reason: target);
      }
    });

    // A target can be a route that only redirects (`/avo/voice`, `/list/:id`,
    // `/author/:id`, `/calories/water`); its destination must be real too.
    testWidgets('every target still exists after its redirects', (
      tester,
    ) async {
      await tester.pumpWidget(const SizedBox());
      final context = tester.element(find.byType(SizedBox));
      final config = _appRoutes();
      for (final link in links) {
        final target = path(link)!;
        final end = await config.redirect(
          context,
          config.findMatch(target),
          redirectHistory: [],
        );
        expect(end.isError, isFalse, reason: '$link → $target → ${end.uri}');
      }
    });

    test('screens that used to land on Home', () {
      expect(path('shoply://lists'), '/lists');
      expect(path('shoply://shopping?list=l1'), '/lists/l1/shopping');
      expect(path('shoply://offers'), '/offers');
      expect(path('shoply://recipe'), '/home');
    });

    test('a recipe search keeps "&" inside the search', () {
      final target = Uri.parse(
        path('shoply://recipes/search?q=Pasta%20%26%20Salat')!,
      );
      expect(target.path, '/recipes');
      expect(target.queryParameters, {'q': 'Pasta & Salat'});
    });
  });

  // Every route that only redirects (old paths kept for links and old
  // notifications), also those no link above uses: its destination is a
  // real route. Path parameters get a sample value.
  testWidgets('every redirecting route leads to a real route', (tester) async {
    await tester.pumpWidget(const SizedBox());
    final context = tester.element(find.byType(SizedBox));
    final config = _appRoutes();
    final redirecting = <String>[];
    void walk(List<RouteBase> routes) {
      for (final route in routes) {
        if (route is GoRoute && route.redirect != null) {
          redirecting.add(
            config
                .locationForRoute(route)!
                .replaceAllMapped(RegExp(r':(\w+)'), (m) => 'x${m[1]}'),
          );
        }
        walk(route.routes);
      }
    }

    walk(config.routes);
    expect(redirecting, contains('/avo/voice'));
    for (final location in redirecting) {
      final end = await config.redirect(
        context,
        config.findMatch(location),
        redirectHistory: [],
      );
      expect(end.isError, isFalse, reason: '$location → ${end.uri}');
      expect(end.uri.path, isNot(location), reason: 'redirects somewhere');
    }
  });

  test('share URLs the app builds still round-trip', () {
    expect(
      path(DeepLinkService.getListInviteUrl('l1', inviteCode: 'AB12CD')),
      '/join/AB12CD',
    );
    expect(path(DeepLinkService.getListInviteUrl('l1')), '/invite/l1');
  });
}

/// The app's route table without the sign-in redirect (no Supabase in
/// tests): only the routes' own redirects run.
RouteConfiguration _appRoutes() => RouteConfiguration(
  ValueNotifier(RoutingConfig(routes: buildAppRoutes())),
  navigatorKey: rootNavigatorKey,
);
