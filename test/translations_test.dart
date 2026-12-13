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
  // Text or label is English (or German) for everybody.
  test('no literal words in visible texts of screens and widgets', () {
    final visible = RegExp(
      r"""\b(Text|semanticsLabel|semanticLabel|tooltip|hintText|placeholder|"""
      r"""labelText|label|title|message|actionLabel|confirmLabel|subtitle)"""
      r"""(\(|:)\s*'([^'$]*[A-Za-zÄÖÜäöüß]{2,}[^'$]*)'""",
    );
    // Units and names that read the same in both languages.
    const allowed = {'cm', 'kg', 'g', 'ml', 'kcal', 'Avo', 'Pro'};
    final found = <String>[];
    final files = [
      for (final dir in ['lib/presentation', 'lib/routes'])
        ...Directory(dir)
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart'))
            // The component gallery is a debug-only route with sample texts.
            .where((f) => !f.path.contains('/gallery/')),
    ];
    for (final file in files) {
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (line.trimLeft().startsWith('//')) continue;
        for (final m in visible.allMatches(line)) {
          if (allowed.contains(m.group(3))) continue;
          found.add('${file.path}:${i + 1} ${m.group(3)}');
        }
      }
    }
    expect(found, isEmpty, reason: 'Use context.tr(...)');
  });
}

bool _sameSet(Set<String> a, Set<String> b) =>
    a.length == b.length && a.containsAll(b);
