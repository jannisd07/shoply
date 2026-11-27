import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/core/utils/release_logging.dart';

void main() {
  final original = debugPrint;
  tearDown(() => debugPrint = original);

  test('release: debugPrint prints nothing', () {
    final out = <String?>[];
    debugPrint = (String? m, {int? wrapWidth}) => out.add(m);
    silenceDebugPrintInRelease(release: true);
    debugPrint('Milch fuer anna@example.com');
    expect(out, isEmpty);
  });

  test('non-release: debugPrint stays untouched', () {
    final out = <String?>[];
    debugPrint = (String? m, {int? wrapWidth}) => out.add(m);
    final before = debugPrint;
    silenceDebugPrintInRelease(release: false);
    expect(identical(debugPrint, before), isTrue);
    debugPrint('hallo');
    expect(out, ['hallo']);
  });
}
