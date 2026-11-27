import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/core/constants/app_config.dart';
import 'package:shoply/core/constants/legal_links.dart';
import 'package:shoply/data/services/deep_link_service.dart';
import 'package:shoply/presentation/screens/recipes/widgets/recipe_detail_data.dart';

void main() {
  group('Teilen-Links', () {
    test('Link-Bauer nutzen joinavo.app', () {
      expect(AppConfig.shareDomain, 'https://joinavo.app');
      expect(AppConfig.generateShareLink('ABC123'),
          'https://joinavo.app/join/ABC123');
      expect(DeepLinkService.webDomain, 'joinavo.app');
      expect(DeepLinkService.getRecipeShareUrl('r1'),
          'https://joinavo.app/recipe/r1');
      expect(recipeShareLink('r1'), 'https://joinavo.app/recipe/r1');
    });

    test('erkennt alle vier Hosts', () {
      for (final host in [
        'joinavo.app',
        'www.joinavo.app',
        'shoplyai.app',
        'www.shoplyai.app',
      ]) {
        expect(AppConfig.extractShareCodeFromLink('https://$host/join/abc12'),
            'ABC12',
            reason: host);
        expect(AppConfig.isAppHost(host), isTrue, reason: host);
      }
    });

    test('lehnt fremde Hosts ab', () {
      expect(
          AppConfig.extractShareCodeFromLink('https://evil.example/join/abc'),
          isNull);
      expect(
          AppConfig.extractShareCodeFromLink(
              'https://joinavo.app.evil.io/join/abc'),
          isNull);
      expect(AppConfig.isAppHost('example.com'), isFalse);
      expect(AppConfig.extractShareCodeFromLink('nonsense'), isNull);
    });
  });

  test('LegalLinks zeigen auf joinavo.app', () {
    expect(LegalLinks.terms, 'https://joinavo.app/terms');
    expect(LegalLinks.userGuide, 'https://joinavo.app/faq');
    expect(LegalLinks.supportEmail, 'contact@joinavo.app');
  });
}
