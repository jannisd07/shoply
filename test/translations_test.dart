import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/core/localization/app_translations.dart';

/// Every literal key passed to `context.tr('...')` or
/// `AppTranslations.get('...')` must exist, otherwise users see the raw key.
void main() {
  test('all literal translation keys are defined', () {
    final pattern = RegExp(
      r"""(?:\.tr|AppTranslations\.get)\(\s*'([a-z0-9_]+)'""",
    );
    final missing = <String>{};
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    for (final file in files) {
      for (final m in pattern.allMatches(file.readAsStringSync())) {
        final key = m.group(1)!;
        // get() falls back to the key itself; a key whose English text equals
        // the key ('items' -> 'items') still differs in German.
        if (AppTranslations.get(key, 'en') == key &&
            AppTranslations.get(key, 'de') == key) {
          missing.add('$key (${file.path})');
        }
      }
    }
    expect(missing, isEmpty, reason: 'Missing translation keys');
  });

  // G9: a key that only has an English text shows English in the German
  // app (get() falls back to English), and the other way round.
  test('every key has a German and an English text', () {
    final en = AppTranslations.table('en');
    final de = AppTranslations.table('de');
    expect(
      en.keys.toSet().difference(de.keys.toSet()),
      isEmpty,
      reason: 'English only, German app shows English',
    );
    expect(
      de.keys.toSet().difference(en.keys.toSet()),
      isEmpty,
      reason: 'German only, English app shows German',
    );
    final empty = [
      for (final e in [...en.entries, ...de.entries])
        if (e.value.trim().isEmpty) e.key,
    ];
    expect(empty, isEmpty, reason: 'Empty texts');
  });

  test('German and English texts take the same {placeholders}', () {
    final en = AppTranslations.table('en');
    final de = AppTranslations.table('de');
    final placeholder = RegExp(r'\{([a-zA-Z_][a-zA-Z0-9_]*)\}');
    Set<String> names(String text) => {
      for (final m in placeholder.allMatches(text)) m.group(1)!,
    };
    final differ = [
      for (final key in en.keys)
        if (de[key] case final german?)
          if (!_sameSet(names(en[key]!), names(german))) key,
    ];
    expect(differ, isEmpty, reason: 'A parameter shows raw in one language');
  });

  // G9: screens get every visible text through tr(); a literal word in a
  // Text or label is English (or German) for everybody. `lib/data` too
  // (pushes, widget texts and names it hands to screens).
  test('no literal words in visible texts of screens and widgets', () {
    final visible = RegExp(
      r"""\b(Text|semanticsLabel|semanticLabel|tooltip|hintText|placeholder|"""
      r"""labelText|label|title|message|actionLabel|confirmLabel|subtitle)"""
      r"""(\(|:)\s*'([^'\n]*)'""",
    );
    // Units and names that read the same in both languages.
    const allowed = {'cm', 'kg', 'g', 'ml', 'kcal', 'Avo', 'Pro'};
    final word = RegExp(r'[A-Za-zÄÖÜäöüß]{2,}');
    final found = <String>[];
    for (final file in _appFiles()) {
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (line.trimLeft().startsWith('//')) continue;
        for (final m in visible.allMatches(line)) {
          // `'$count kcal'` counts by its literal words (G12-B).
          final words = [
            for (final w in word.allMatches(_literalWords(m.group(3)!)))
              w.group(0)!,
          ];
          if (words.every(allowed.contains)) continue;
          found.add('${file.path}:${i + 1} ${m.group(3)}');
        }
      }
    }
    expect(found, isEmpty, reason: 'Use context.tr(...)');
  });

  // G9 fix round: a fallback like `name ?? 'Shopping List'` or
  // `?? 'Someone'` showed English in the German app (home-screen widget,
  // list changes). Codes and ids (`?? 'other'`, `?? 'EUR'`, `?? '/home'`)
  // are fine: only texts with a space or a capitalised word count. `??=`
  // and texts with `$name` interpolation count too (G12-B).
  test('no literal words as ?? fallbacks', () {
    final fallback = RegExp(r"""\?\?=?\s*(?:'([^'\n]*)'|"([^"\n]*)")""");
    final word = RegExp(r'[A-Za-zÄÖÜäöüß]{2,}');
    final prose = RegExp(r'\s|[A-ZÄÖÜ][a-zäöüß]');
    // Never shown to anybody, each with its reason; by file and text, so
    // the same words elsewhere still count.
    const notVisible = {
      ('fcm_service.dart', 'Avo'): 'push title, the app name in both languages',
      ('native_tab_bar.dart', 'not found by UIKit'): 'debug log',
      ('app_review_service.dart', 'positive moment'): 'debug log',
      ('subscription_service.dart', 'Purchase failed'):
          'error stream; the paywall shows its own translated alert',
      ('avo_tools_health.dart', 'not set'): 'Avo tool answer for the model',
      ('avo_settings_bridge.dart', 'last used list'):
          'Avo tool answer for the model',
      ('avo_tools_settings.dart', 'not removed'):
          'error inside an Avo tool, for the model',
    };
    final used = <(String, String)>{};
    bool excused(String path, String text) {
      for (final k in notVisible.keys) {
        if (k.$2 == text && path.split('/').last == k.$1) {
          used.add(k);
          return true;
        }
      }
      return false;
    }

    final found = <String>[];
    for (final file in _appFiles()) {
      // The whole file, so `??` at the end of a line with the text on the
      // next one (dart format) counts too.
      final source = file.readAsStringSync();
      final lines = source.split('\n');
      for (final m in fallback.allMatches(source)) {
        final text = m.group(1) ?? m.group(2)!;
        final words = _literalWords(text);
        final line = '\n'.allMatches(source.substring(0, m.start)).length;
        if (lines[line].trimLeft().startsWith('//')) continue;
        if (!word.hasMatch(words) || !prose.hasMatch(words)) continue;
        if (excused(file.path, text)) continue;
        found.add('${file.path}:${line + 1} $text');
      }
    }
    expect(found, isEmpty, reason: 'Use AppTranslations.get or context.tr');
    expect(
      notVisible.keys.where((k) => !used.contains(k)),
      isEmpty,
      reason: 'Exception without a match: remove it',
    );
  });
}

/// The app's Dart files that can produce visible text: screens, widgets,
/// routes, `lib/data` and `lib/core` (shared widgets, design pieces). The
/// component gallery is a debug-only route with sample texts; the
/// translation tables are the texts themselves.
List<File> _appFiles() => [
  for (final dir in ['lib/presentation', 'lib/routes', 'lib/data', 'lib/core'])
    ...Directory(dir)
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .where((f) => !f.path.contains('/gallery/'))
        .where((f) => !f.path.contains('lib/core/localization/'))
        .where((f) => !f.path.contains('lib/core/config/')),
];

/// The literal words of a string's text: without `${...}` and `$name`.
/// A match that ends inside `${context.tr('…` (the inner quote closed it)
/// keeps only the part before that `${`.
String _literalWords(String text) {
  final open = text.lastIndexOf(r'${');
  final cut = open >= 0 && !text.substring(open).contains('}')
      ? text.substring(0, open)
      : text;
  return cut.replaceAll(_interpolation, ' ').trim();
}

final _interpolation = RegExp(r'\$\{[^}]*\}|\$[A-Za-z_][A-Za-z0-9_]*');

bool _sameSet(Set<String> a, Set<String> b) =>
    a.length == b.length && a.containsAll(b);
