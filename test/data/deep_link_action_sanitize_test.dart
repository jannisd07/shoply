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
    test('control characters become spaces, repeated spaces collapse', () {
      expect(
        sanitizeActionText('Mi\u0000l\u0007c\nh\u007F', maxLength: 200),
        'Mi l c h',
      );
      expect(sanitizeActionText('Milch\nBrot', maxLength: 200), 'Milch Brot');
      expect(sanitizeActionText('a  \r\n  b', maxLength: 200), 'a b');
      expect(sanitizeActionText('\u0001\u0002', maxLength: 200), isNull);
    });
    test('direction and zero-width characters are removed, ZWJ stays', () {
      expect(
        sanitizeActionText(
          'Mi\u202Elch\u2066\u2069\u200B\u200E\u200F\uFEFF',
          maxLength: 200,
        ),
        'Milch',
      );
      expect(sanitizeActionText('\u202A\u202B\u200B', maxLength: 200), isNull);
      const family = '\u{1F468}\u200D\u{1F469}';
      expect(sanitizeActionText(family, maxLength: 200), family);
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
        null,
        '',
        'abc',
        'NaN',
        'Infinity',
        '-Infinity',
        '0',
        '-1',
        '1000',
        '1e999',
      ]) {
        expect(sanitizeActionQuantity(v), isNull, reason: '$v');
      }
    });
  });

  group('DeepLinkService.webPathFor', () {
    String? path(String url) => DeepLinkService.webPathFor(Uri.parse(url));

    test('the app hosts, also www and the former domain', () {
      expect(path('https://joinavo.app/recipe/1'), '/recipe/1');
      expect(path('https://www.joinavo.app/list/2'), '/list/2');
      expect(path('https://shoplyai.app/recipe/3'), '/recipe/3');
    });
    test('foreign hosts are rejected', () {
      expect(path('https://evil.com/recipe/1'), isNull);
      expect(path('https://joinavo.app.evil.com/x'), isNull);
      expect(path('https://joinavo.app@evil.com/x'), isNull);
    });
    test('custom scheme paths as before', () {
      expect(path('shoply://recipe/42'), '/recipe/42');
      expect(path('shoply://list/7'), '/list/7');
      expect(path('shoply://recipes'), isNotNull);
    });
    test('other schemes are ignored', () {
      expect(path('ftp://joinavo.app/recipe/1'), isNull);
    });
  });
}
