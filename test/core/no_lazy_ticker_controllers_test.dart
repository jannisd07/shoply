import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A `late` field whose initializer creates a ticker only runs on first use.
/// If the first use is `dispose()`, `vsync: this` looks up TickerMode on a
/// deactivated element and throws. Such controllers belong in `initState`.
void main() {
  test('no lazily created AnimationController or Ticker', () {
    // Declaration up to `=`, then the initializer up to the next `;`
    // (may span several lines).
    final lateField = RegExp(r'\blate\s+(?:final\s+)?[\w<>?,.\s]+?=([^;]*);');
    final ticker = RegExp(r'AnimationController|vsync\s*:|createTicker\(');
    // Files another package has in progress (G4, 13.12.2026); the field
    // there is created in the first build anyway. Remove once fixed.
    const pending = {'lib/presentation/widgets/design/add_item_accessory.dart'};
    final found = <String>[];
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .where((f) => !pending.contains(f.path.replaceAll('\\', '/')));
    for (final file in files) {
      // Blank out comment lines but keep line numbers.
      final source = file
          .readAsLinesSync()
          .map((l) => l.trimLeft().startsWith('//') ? '' : l)
          .join('\n');
      for (final m in lateField.allMatches(source)) {
        if (!ticker.hasMatch(m.group(1)!)) continue;
        final line = '\n'.allMatches(source.substring(0, m.start)).length + 1;
        found.add('${file.path}:$line');
      }
    }
    expect(
      found,
      isEmpty,
      reason:
          'Lazy ticker controller: declare the field as `late final` without '
          'an initializer and create it in initState (after '
          'super.initState()).',
    );
  });
}
