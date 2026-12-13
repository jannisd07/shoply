import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A `late` field whose initializer creates a ticker only runs on first use.
/// If the first use is `dispose()`, `vsync: this` looks up TickerMode on a
/// deactivated element and throws. The same goes for a controller made with
/// `??=` in a method (on first use). Such controllers belong in `initState`.
void main() {
  // Declaration up to `=`, then the initializer up to the next `;`
  // (may span several lines).
  final lateField = RegExp(r'\blate\s+(?:final\s+)?[\w<>?,.\s]+?=([^;]*);');
  // `_controller ??= AnimationController(...)` anywhere (G10 Abnahme 6).
  final ifNull = RegExp(r'\?\?=([^;]*);');
  final ticker = RegExp(r'AnimationController|vsync\s*:|createTicker\(');

  /// `path:line` of every match of [pattern] in [source] whose right-hand
  /// side creates a ticker.
  List<String> lazyTickers(String path, String source, RegExp pattern) => [
    for (final m in pattern.allMatches(source))
      if (ticker.hasMatch(m.group(1)!))
        '$path:${'\n'.allMatches(source.substring(0, m.start)).length + 1}',
  ];

  /// [text] with comment lines blanked out (line numbers kept).
  String code(String text) => text
      .split('\n')
      .map((l) => l.trimLeft().startsWith('//') ? '' : l)
      .join('\n');

  test('no lazily created AnimationController or Ticker', () {
    final found = <String>[];
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    for (final file in files) {
      final source = code(file.readAsStringSync());
      found
        ..addAll(lazyTickers(file.path, source, lateField))
        ..addAll(lazyTickers(file.path, source, ifNull));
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

  test('the guard sees both lazy forms', () {
    const sample = '''
class _S extends State<W> with TickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this);
  AnimationController? _b;
  void _go() {
    _b ??= AnimationController(
      vsync: this,
      duration: AvoMotion.short,
    );
    _count ??= 0;
  }
}
''';
    final source = code(sample);
    expect(lazyTickers('s.dart', source, lateField), ['s.dart:2']);
    expect(lazyTickers('s.dart', source, ifNull), ['s.dart:5']);
  });
}
