// G10: ArticleImageResolver.candidatesFor remembers its answers. They must
// be exactly the ones it computes without the cache.
import 'package:flutter_test/flutter_test.dart';

import 'package:shoply/data/models/shopping_item_model.dart';
import 'package:shoply/data/services/article_image_resolver.dart';

ShoppingItemModel _item(
  String name, {
  String? barcode,
  String? categoryId,
  String? category,
}) => ShoppingItemModel(
  id: 'item-$name',
  listId: 'list-1',
  name: name,
  barcode: barcode,
  categoryId: categoryId,
  category: category,
  createdAt: DateTime(2026, 12, 13),
  updatedAt: DateTime(2026, 12, 13),
);

/// What [resolver] answers for [item] with an empty cache.
List<ArticleImageSource> _uncached(
  ArticleImageResolver resolver,
  ShoppingItemModel item,
) {
  ArticleImageResolver.clearCandidatesCache();
  return resolver.candidatesFor(item);
}

class _CountingResolver extends ArticleImageResolver {
  _CountingResolver();

  int calls = 0;

  @override
  List<ArticleImageSource> candidatesFor(ShoppingItemModel item) {
    calls++;
    return super.candidatesFor(item);
  }
}

void main() {
  const withMilk = ArticleImageResolver(illustrations: {'milch': 'milk'});
  const plain = ArticleImageResolver();

  setUp(ArticleImageResolver.clearCandidatesCache);

  final items = [
    _item('Milch'),
    _item('  MILCH '),
    _item('Milch 1,5 %', categoryId: 'dairy'),
    _item('Frische Milch', barcode: '4000417025005'),
    _item('Milchreis', category: 'Milchprodukte'),
    _item('Kekse', barcode: '96385074'),
    _item('Kekse', barcode: '96385075'), // invalid check digit
    _item('Kekse', barcode: '  '),
    _item('Käse', category: 'Milchprodukte'), // old German name
    _item('Cheese', category: 'Dairy Products'), // old English name
    _item('Äpfel', category: 'Obst & Gemüse'),
    _item('Brot', category: 'bakery'),
    _item('Brot', categoryId: 'bakery', category: 'Getränke'),
    _item('Schrauben', category: 'Baumarkt'), // own category
    _item('Dübel', categoryId: 'custom_123'),
    _item('Zahnseide'),
    _item('Zahnseide', category: ''),
    _item(''),
  ];

  test('cached answers equal uncached ones', () {
    for (final resolver in [withMilk, plain]) {
      for (final item in items) {
        final expected = _uncached(resolver, item);
        final first = resolver.candidatesFor(item);
        final second = resolver.candidatesFor(item);
        expect(first, expected, reason: item.name);
        expect(second, expected, reason: item.name);
        expect(identical(first, second), isTrue, reason: item.name);
      }
    }
  });

  test('a filled cache answers like an empty one for every item', () {
    final expected = {
      for (final item in items) item: _uncached(withMilk, item),
    };
    ArticleImageResolver.clearCandidatesCache();
    for (final item in items) {
      withMilk.candidatesFor(item);
    }
    for (final item in items) {
      expect(withMilk.candidatesFor(item), expected[item], reason: item.name);
    }
  });

  test('known answers stay the same', () {
    expect(
      withMilk.candidatesFor(
        _item('Milch', barcode: '4000417025005', categoryId: 'dairy'),
      ),
      const [
        IllustrationImage('milk'),
        OffPhotoImage('4000417025005'),
        CategorySymbolImage('dairy'),
        NeutralImage(),
      ],
    );
    expect(
      withMilk.candidatesFor(_item('Käse', category: 'Milchprodukte')),
      const [CategorySymbolImage('dairy'), NeutralImage()],
    );
    expect(
      withMilk.candidatesFor(_item('Cheese', category: 'Dairy Products')),
      const [CategorySymbolImage('dairy'), NeutralImage()],
    );
    expect(
      withMilk.candidatesFor(_item('Schrauben', category: 'Baumarkt')),
      const [
        CategorySymbolImage(ArticleImageResolver.customCategory),
        NeutralImage(),
      ],
    );
  });

  test('a different illustrations map is a different answer', () {
    final item = _item('Milch');
    expect(withMilk.candidatesFor(item).first, const IllustrationImage('milk'));
    expect(plain.candidatesFor(item), const [NeutralImage()]);
    // Equal contents, another (non-const) map: own entry, same answer.
    final copy = ArticleImageResolver(illustrations: {'milch': 'milk'});
    expect(copy.candidatesFor(item), withMilk.candidatesFor(item));
  });

  test('item fields that decide the answer are part of the key', () {
    expect(withMilk.candidatesFor(_item('Kekse')), const [NeutralImage()]);
    expect(withMilk.candidatesFor(_item('Kekse', barcode: '96385074')), const [
      OffPhotoImage('96385074'),
      NeutralImage(),
    ]);
    expect(withMilk.candidatesFor(_item('Kekse', categoryId: 'snacks')), const [
      CategorySymbolImage('snacks'),
      NeutralImage(),
    ]);
    expect(withMilk.candidatesFor(_item('Kekse', category: 'snacks')), const [
      CategorySymbolImage('snacks'),
      NeutralImage(),
    ]);
  });

  test('the answer cannot be changed', () {
    final list = withMilk.candidatesFor(_item('Milch'));
    expect(() => list.add(const NeutralImage()), throwsUnsupportedError);
    expect(() => list.removeAt(0), throwsUnsupportedError);
  });

  test('on overflow the cache starts over and stays right', () {
    const limit = ArticleImageResolver.candidatesCacheLimit;
    for (var i = 0; i < limit; i++) {
      withMilk.candidatesFor(_item('Artikel $i'));
    }
    expect(ArticleImageResolver.candidatesCacheSize, limit);
    withMilk.candidatesFor(_item('Milch'));
    expect(ArticleImageResolver.candidatesCacheSize, 1);
    expect(withMilk.candidatesFor(_item('Milch')), const [
      IllustrationImage('milk'),
      NeutralImage(),
    ]);
    expect(withMilk.candidatesFor(_item('Artikel 7')), const [NeutralImage()]);
    expect(ArticleImageResolver.candidatesCacheSize, 2);
  });

  test('subclasses can still override candidatesFor', () {
    final resolver = _CountingResolver();
    final item = _item('Käse', category: 'Milchprodukte');
    expect(resolver.candidatesFor(item), plain.candidatesFor(item));
    resolver.candidatesFor(item);
    expect(resolver.calls, 2);
  });
}
