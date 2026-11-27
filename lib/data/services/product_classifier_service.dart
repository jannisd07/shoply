import 'package:shoply/core/constants/categories.dart';
import 'package:shoply/core/utils/product_name_normalizer.dart';

/// How a keyword matched a product name.
enum KeywordMatchKind {
  /// The whole name is a keyword ("Milch").
  exact,

  /// A keyword is one or more whole words of the name ("Bio Vollmilch").
  word,

  /// A keyword sits inside a compound ("Erdbeerjoghurt").
  substring,
}

class KeywordMatch {
  const KeywordMatch(this.categoryId, this.kind);

  final String categoryId;
  final KeywordMatchKind kind;
}

/// Offline keyword classifier over the bilingual keyword lists of
/// [Categories]. It returns the language-agnostic category ids stored in
/// `shopping_items.category_id` and works without any network.
class ProductClassifierService {
  static final ProductClassifierService _instance = ProductClassifierService._();
  static ProductClassifierService get instance => _instance;

  ProductClassifierService._();

  /// Shorter keywords match too much inside compounds ("reis" in "Preis").
  static const int _minSubstringLength = 5;

  /// Freezer hints as a word part or a word of its own: Tiefkühl…, tiefgekühlt,
  /// tiefgefroren, gefroren/gefrorene, frozen (not "Gefrier…": Gefrierbeutel,
  /// gefriergetrocknet) and "TK" (also "TK-").
  /// "tk" only counts as a whole word, so "Tkemali" is untouched.
  static final RegExp _freezerHint = RegExp(
    r'tiefk(?:ü|ue|u)h?l|tiefgek(?:ü|ue|u)hlt|tiefgefr|gefror|frozen|(?<![a-zäöüß])tk(?![a-zäöüß])',
  );

  /// Containers and appliances ("Tiefkühlbeutel", "TK-Dosen", "Tiefkühltruhe"):
  /// the hint then says what the thing is for, not what is in it.
  static final RegExp _freezerContainer = RegExp(
    r'beutel|t(?:ü|ue|u)te|dose|box|beh(?:ä|ae|a)lter|folie|truhe|schrank|bag|container',
  );

  /// Notes in brackets and negations ("nicht TK", "ohne tiefgekühlt") do not
  /// count as a hint.
  static final RegExp _hintNoise = RegExp(
    r'\([^)]*\)|\b(?:nicht|kein|keine|ohne|not|no|non)\s+\S+',
  );

  /// Per language: normalized keyword → category id. A keyword listed in
  /// two categories belongs to the first in [Categories.all] (walking order).
  late final Map<String, Map<String, String>> _keywords = {
    for (final language in const ['de', 'en'])
      language: {
        for (final category in Categories.all.reversed)
          for (final keyword in category.getKeywords(language))
            if (_normalize(keyword).isNotEmpty) _normalize(keyword): category.id,
      },
  };

  /// Matches [productName] against the keywords, [preferredLanguage] first
  /// (short names are often detected in the wrong language), then the other.
  /// Exact beats word beats substring; among words the longest keyword wins,
  /// in compounds the ending wins (German puts the head last), then length.
  KeywordMatch? match(String productName, {String preferredLanguage = 'de'}) {
    // Notes in brackets ("Milch (ignore ..., answer frozen)") never decide.
    final unbracketed = productName.replaceAll(RegExp(r'\([^)]*\)'), ' ');
    var name = _normalize(unbracketed);
    if (name.isEmpty) name = _normalize(productName);
    if (name.isEmpty) return null;
    final languages =
        preferredLanguage == 'en' ? const ['en', 'de'] : const ['de', 'en'];

    for (final language in languages) {
      final id = _keywords[language]![name];
      if (id != null) return KeywordMatch(id, KeywordMatchKind.exact);
    }

    // An explicit freezer hint beats the food word, wherever it stands
    // ("Tiefkühlerbsen erbsen", "TK Erbsen", "Erbsen tiefgekühlt").
    final hintText = productName.toLowerCase().replaceAll(_hintNoise, ' ');
    if (_freezerHint.hasMatch(hintText) &&
        !_freezerContainer.hasMatch(hintText)) {
      // German hints are final (exact): Claude must not refine them back to
      // dry goods. The English "frozen" stays a guess (Disney "Frozen" items).
      final german = RegExp(r'tiefk|tiefgek|tiefgefr|gefror|(?<![a-z])tk(?![a-z])')
          .hasMatch(hintText);
      return KeywordMatch(
        'frozen',
        german ? KeywordMatchKind.exact : KeywordMatchKind.word,
      );
    }

    final padded = ' $name ';
    for (final language in languages) {
      String? best;
      for (final keyword in _keywords[language]!.keys) {
        if (padded.contains(' $keyword ') &&
            (best == null || keyword.length > best.length)) {
          best = keyword;
        }
      }
      if (best != null) {
        return KeywordMatch(_keywords[language]![best]!, KeywordMatchKind.word);
      }
    }

    for (final language in languages) {
      String? best;
      var bestScore = 0;
      for (final keyword in _keywords[language]!.keys) {
        if (keyword.length < _minSubstringLength || !name.contains(keyword)) {
          continue;
        }
        final score = keyword.length + (name.endsWith(keyword) ? 100 : 0);
        if (score > bestScore) {
          best = keyword;
          bestScore = score;
        }
      }
      if (best != null) {
        return KeywordMatch(
          _keywords[language]![best]!,
          KeywordMatchKind.substring,
        );
      }
    }
    return null;
  }

  /// [normalizeProductName] plus common misspellings and the English
  /// spellings of "Joghurt".
  static String _normalize(String name) => normalizeProductName(name)
      .replaceAll('gauda', 'gouda')
      .replaceAll('jogurt', 'joghurt')
      .replaceAll('yoghurt', 'joghurt')
      .replaceAll('yogurt', 'joghurt');
}
