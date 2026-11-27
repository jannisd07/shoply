import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/presentation/screens/recipes/widgets/recipe_detail_data.dart';

void main() {
  test('only https with a host is safe', () {
    expect(isSafeRecipeSourceUrl('https://example.com/x'), isTrue);
    expect(isSafeRecipeSourceUrl(' https://example.com/x '), isTrue);
    for (final v in [
      null,
      '',
      'http://example.com/x',
      'shoply://add-item?name=a&list=b',
      'javascript:alert(1)',
      'file:///etc/passwd',
      'https://',
      'https:///path',
      'tel:123',
      'example.com',
    ]) {
      expect(isSafeRecipeSourceUrl(v), isFalse, reason: '$v');
    }
  });
}
