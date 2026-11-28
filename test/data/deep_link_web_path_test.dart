import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/data/services/deep_link_service.dart';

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

  test('share URLs the app builds still round-trip', () {
    expect(
      path(DeepLinkService.getListInviteUrl('l1', inviteCode: 'AB12CD')),
      '/join/AB12CD',
    );
    expect(path(DeepLinkService.getListInviteUrl('l1')), '/invite/l1');
  });
}
