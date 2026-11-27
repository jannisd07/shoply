import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/data/services/deep_link_service.dart';

void main() {
  group('sanitizeActionText', () {
    test('valid text stays, trimmed', () {
      expect(sanitizeActionText('  Milch ', maxLength: 200), 'Milch');
    });
    test('null, empty, whitespace only -> null', () {
      expect(sanitizeActionText(null, maxLength: 200), isNull);
      expect(sanitizeActionText('', maxLength: 200), isNull);
      expect(sanitizeActionText('   \n\t ', maxLength: 200), isNull);
    });
    test('control characters are removed', () {
      expect(
        sanitizeActionText('Mi\u0000l\u0007c\nh\u007F', maxLength: 200),
        'Milch',
      );
      expect(sanitizeActionText('\u0001\u0002', maxLength: 200), isNull);
    });
    test('too long is cut', () {
      expect(sanitizeActionText('a' * 500, maxLength: 200)!.length, 200);
      expect(sanitizeActionText('b' * 300, maxLength: 100)!.length, 100);
    });
    test('does not split a surrogate pair when cutting', () {
      final s = sanitizeActionText('a' * 199 + '\u{1F600}', maxLength: 200)!;
      expect(s.length, lessThanOrEqualTo(200));
      expect(s.codeUnits.last, isNot(inInclusiveRange(0xD800, 0xDBFF)));
    });
  });

  group('sanitizeActionQuantity', () {
    test('valid values', () {
      expect(sanitizeActionQuantity('2'), 2.0);
      expect(sanitizeActionQuantity('0.5'), 0.5);
      expect(sanitizeActionQuantity('999'), 999.0);
    });
    test('invalid values -> null', () {
      for (final v in [
        null, '', 'abc', 'NaN', 'Infinity', '-Infinity', '0', '-1', '1000',
        '1e999',
      ]) {
        expect(sanitizeActionQuantity(v), isNull, reason: '$v');
      }
    });
  });
}
