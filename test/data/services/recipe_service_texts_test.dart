import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/data/models/recipe.dart';
import 'package:shoply/data/services/recipe_service.dart';

/// The texts RecipeService builds without a server: the rating push (in the
/// sender's language, same wording as the server's), the share text, and the
/// author name rules (never an e-mail address).
void main() {
  group('ratingPushText', () {
    test('German sender: German title and body', () {
      final text = RecipeService.ratingPushText(
        language: 'de',
        raterName: 'Lena',
        recipeName: 'Linseneintopf',
        rating: 4,
      );
      expect(text.title, 'Neue Bewertung');
      expect(text.body, 'Lena hat „Linseneintopf“ bewertet: ⭐⭐⭐⭐ (4/5)');
    });

    test('English sender: English title and body', () {
      final text = RecipeService.ratingPushText(
        language: 'en',
        raterName: 'Lena',
        recipeName: 'Lentil stew',
        rating: 5,
      );
      expect(text.title, 'New rating');
      expect(text.body, 'Lena rated "Lentil stew" ⭐⭐⭐⭐⭐ (5/5)');
    });

    test('a rater without a usable name is "Jemand" / "Someone"', () {
      for (final name in [null, '', '   ', 'lena@example.org', ' a@b ']) {
        expect(
          RecipeService.ratingPushText(
            language: 'de',
            raterName: name,
            recipeName: 'Suppe',
            rating: 1,
          ).body,
          'Jemand hat „Suppe“ bewertet: ⭐ (1/5)',
          reason: '$name',
        );
        expect(
          RecipeService.ratingPushText(
            language: 'en',
            raterName: name,
            recipeName: 'Soup',
            rating: 1,
          ).body,
          'Someone rated "Soup" ⭐ (1/5)',
          reason: '$name',
        );
      }
    });

    test('the rater name is trimmed', () {
      expect(
        RecipeService.ratingPushText(
          language: 'en',
          raterName: '  Lena ',
          recipeName: 'Soup',
          rating: 3,
        ).body,
        startsWith('Lena rated'),
      );
    });

    test('any other language code reads English like AppTranslations', () {
      expect(
        RecipeService.ratingPushText(
          language: 'fr',
          raterName: 'Lena',
          recipeName: 'Soup',
          rating: 2,
        ).title,
        'New rating',
      );
    });
  });

  group('shareTextFor', () {
    final recipe = Recipe(
      id: 'r1',
      name: 'Linseneintopf',
      description: '',
      imageUrl: '',
      prepTimeMinutes: 10,
      cookTimeMinutes: 25,
      defaultServings: 2,
      ingredients: const [],
      instructions: const [],
      authorId: 'a1',
      authorName: 'Lena',
      createdAt: DateTime(2026, 11, 1),
      averageRating: 4.5,
    );

    test('English', () {
      expect(
        RecipeService.shareTextFor(
          recipe,
          language: 'en',
          link: 'https://avo.example/r/r1',
        ),
        '🍳 Check out this recipe: Linseneintopf\n\n'
        '⏱ Ready in 35 min\n'
        '⭐ 4.5 rating\n\n'
        'https://avo.example/r/r1',
      );
    });

    test('German, with a decimal comma', () {
      expect(
        RecipeService.shareTextFor(
          recipe,
          language: 'de',
          link: 'https://avo.example/r/r1',
        ),
        '🍳 Schau dir dieses Rezept an: Linseneintopf\n\n'
        '⏱ Fertig in 35 Min.\n'
        '⭐ 4,5 Bewertung\n\n'
        'https://avo.example/r/r1',
      );
    });
  });

  group('storableAuthorName', () {
    test('the trimmed display name', () {
      expect(RecipeService.storableAuthorName('  Lena '), 'Lena');
      expect(RecipeService.storableAuthorName('Lena K.'), 'Lena K.');
    });

    test('never an e-mail address, never null: empty instead', () {
      expect(RecipeService.storableAuthorName('lena@example.org'), '');
      expect(RecipeService.storableAuthorName(' lena@example.org '), '');
      expect(RecipeService.storableAuthorName(''), '');
      expect(RecipeService.storableAuthorName('   '), '');
      expect(RecipeService.storableAuthorName(null), '');
    });
  });

  group('authorNameToShow', () {
    String show({String? profile, String? stored, String language = 'en'}) =>
        RecipeService.authorNameToShow(
          profileName: profile,
          storedName: stored,
          language: language,
        );

    test('the profile name comes first', () {
      expect(show(profile: ' Lena ', stored: 'Old name'), 'Lena');
    });

    test('without a profile name the stored one is shown', () {
      expect(show(profile: null, stored: 'Old name'), 'Old name');
      expect(show(profile: '  ', stored: ' Old name '), 'Old name');
    });

    test('an empty or e-mail stored name shows the translated "Unknown"', () {
      for (final stored in [null, '', '  ', 'lena@example.org']) {
        expect(show(stored: stored), 'Unknown', reason: '$stored');
        expect(show(stored: stored, language: 'de'), 'Unbekannt');
      }
    });
  });
}
