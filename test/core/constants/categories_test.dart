// G10: Categories.allIds is computed once and getIdByName remembers its
// answers. Both must give exactly what they gave before.
import 'package:flutter_test/flutter_test.dart';

import 'package:shoply/core/constants/categories.dart';

/// getIdByName as it was before the cache (reference).
String? _uncachedIdByName(String name, String languageCode) {
  final punctuation = RegExp(r'[.,!?;:]');
  final normalizedInput = name.trim().toLowerCase().replaceAll(punctuation, '');
  for (final cat in Categories.all) {
    if (cat.getName(languageCode) == name) return cat.id;
  }
  for (final cat in Categories.all) {
    final catName = cat
        .getName(languageCode)
        .toLowerCase()
        .replaceAll(punctuation, '');
    if (catName == normalizedInput) return cat.id;
  }
  for (final cat in Categories.all) {
    final catName = cat.getName(languageCode).toLowerCase();
    if (normalizedInput.contains(catName) ||
        catName.contains(normalizedInput)) {
      return cat.id;
    }
  }
  return null;
}

void main() {
  group('Categories.allIds', () {
    test('same ids in the same order as Categories.all', () {
      expect(Categories.allIds, [for (final c in Categories.all) c.id]);
      expect(Categories.allIds, [
        'fruits_vegetables',
        'bakery',
        'meat_fish',
        'staples',
        'snacks',
        'beverages',
        'household',
        'dairy',
        'frozen',
        'other',
      ]);
    });

    test('is computed once and cannot be changed', () {
      expect(identical(Categories.allIds, Categories.allIds), isTrue);
      expect(() => Categories.allIds.add('x'), throwsUnsupportedError);
    });

    test('allIdSet holds the same ids', () {
      expect(Categories.allIdSet, Categories.allIds.toSet());
      expect(Categories.allIdSet.contains('dairy'), isTrue);
      expect(Categories.allIdSet.contains('Milchprodukte'), isFalse);
      expect(() => Categories.allIdSet.add('x'), throwsUnsupportedError);
    });
  });

  group('Categories.getIdByName', () {
    final names = <String>{
      for (final c in Categories.all) ...c.names.values,
      for (final c in Categories.all) ...[
        for (final n in c.names.values) ...[
          n.toLowerCase(),
          n.toUpperCase(),
          '  $n  ',
          '$n.',
          '$n!?',
        ],
      ],
      // Ids, partial names, unknown and odd input.
      ...Categories.allIds,
      'Obst',
      'Gemüse',
      'Milch',
      'Getränke & mehr',
      'Tiefkühl',
      'Snacks',
      'Baumarkt',
      'Garten',
      'xyz',
      '',
      ' ',
      '.',
    };

    for (final language in ['de', 'en', 'fr']) {
      test('same answers as before for every known name ($language)', () {
        for (final name in names) {
          final expected = _uncachedIdByName(name, language);
          // First call fills the cache, the second reads it.
          expect(
            Categories.getIdByName(name, language),
            expected,
            reason: '"$name" in $language',
          );
          expect(
            Categories.getIdByName(name, language),
            expected,
            reason: '"$name" in $language (cached)',
          );
        }
      });
    }

    test('answers per language stay apart', () {
      expect(Categories.getIdByName('Milchprodukte', 'de'), 'dairy');
      expect(Categories.getIdByName('Dairy Products', 'en'), 'dairy');
      expect(
        Categories.getIdByName('Milchprodukte', 'en'),
        _uncachedIdByName('Milchprodukte', 'en'),
      );
    });

    test('still right after many different names (cache starts over)', () {
      for (var i = 0; i < 1500; i++) {
        final name = 'Unbekannt $i';
        expect(Categories.getIdByName(name, 'de'), isNull);
      }
      expect(
        Categories.getIdByName('Obst & Gemüse', 'de'),
        'fruits_vegetables',
      );
      expect(Categories.getIdByName('Unbekannt 3', 'de'), isNull);
    });
  });
}
