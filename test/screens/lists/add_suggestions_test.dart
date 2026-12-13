import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shoply/data/models/shopping_history.dart';
import 'package:shoply/data/models/shopping_item_model.dart';
import 'package:shoply/data/services/trip_history_cache.dart';
import 'package:shoply/presentation/screens/lists/widgets/add_suggestions.dart';
import 'package:shoply/presentation/screens/lists/widgets/list_maybe_also.dart';
import 'package:shoply/presentation/screens/profile/settings/data/list_preferences.dart';
import 'package:shoply/presentation/state/auth_provider.dart';
import 'package:shoply/presentation/state/items_provider.dart';
import 'package:shoply/presentation/state/trip_history_provider.dart';

CompletionCandidate _c(
  String name,
  CompletionSource source, [
  int weight = 0,
]) => CompletionCandidate(name: name, source: source, weight: weight);

final _at = DateTime(2026, 12, 13, 10);

ShoppingItemModel _item(String name, {bool checked = false, DateTime? at}) =>
    ShoppingItemModel(
      id: name,
      listId: 'l1',
      name: name,
      isChecked: checked,
      checkedAt: checked ? (at ?? _at) : null,
      createdAt: _at,
      updatedAt: _at,
    );

/// The list's items without a server.
class _Items extends StateNotifier<AsyncValue<List<ShoppingItemModel>>>
    implements ItemsNotifier {
  _Items(List<ShoppingItemModel> items) : super(AsyncValue.data(items));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

List<Override> _overrides({
  List<ShoppingItemModel> items = const [],
  List<String> frequent = const [],
  List<String> restock = const [],
  List<CompletionCandidate> trips = const [],
  bool suggestions = true,
  List<String> hidden = const [],
}) => [
  authUserIdProvider.overrideWithValue(null),
  itemsNotifierProvider.overrideWith((ref, id) => _Items(items)),
  addFrequentItemNamesProvider.overrideWith((ref) async => frequent),
  addRestockNamesProvider.overrideWithValue(restock),
  addTripCandidatesProvider.overrideWithValue(trips),
  listPreferencesProvider.overrideWith(
    (ref) =>
        ListPreferencesNotifier(null)
          ..state = ListPreferences(suggestions: suggestions),
  ),
  maybeAlsoHiddenProvider.overrideWith((ref) {
    final notifier = MaybeAlsoHiddenNotifier(ref, null);
    hidden.forEach(notifier.hide);
    return notifier;
  }),
];

/// Runs [read] in a build with [overrides]; returns its last result (after
/// the async providers have resolved).
Future<List<String>> _read(
  WidgetTester tester,
  List<Override> overrides,
  List<String> Function(WidgetRef ref) read,
) async {
  var out = const <String>[];
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: Consumer(
        builder: (context, ref, _) {
          out = read(ref);
          return const SizedBox.shrink();
        },
      ),
    ),
  );
  await tester.pump();
  return out;
}

/// The history cache with one trip; counts how often it is decoded.
class _CountingCache extends TripHistoryCache {
  _CountingCache(super.prefs);

  int reads = 0;

  @override
  List<ShoppingHistory> readTrips(String userId) {
    reads++;
    return [
      ShoppingHistory(
        id: 't1',
        userId: userId,
        listName: 'Wocheneinkauf',
        totalItems: 1,
        completedAt: _at,
        items: const [
          ShoppingHistoryItem(id: 'i1', historyId: 't1', name: 'Milchreis'),
        ],
      ),
    ];
  }
}

void main() {
  group('suggestionKey', () {
    test('trims, lowercases and collapses spaces', () {
      expect(suggestionKey('  Milch '), 'milch');
      expect(suggestionKey('Rote   Bete'), 'rote bete');
    });

    test('folds umlauts and ß', () {
      expect(suggestionKey('Äpfel'), 'aepfel');
      expect(suggestionKey('Äpfel'), suggestionKey('Aepfel'));
      expect(suggestionKey('Müsli'), suggestionKey('Muesli'));
      expect(suggestionKey('Öl'), 'oel');
      expect(suggestionKey('Grieß'), 'griess');
    });

    test('folds decomposed umlauts', () {
      expect(suggestionKey('Äpfel'), 'aepfel');
      expect(suggestionKey('Müsli'), 'muesli');
    });
  });

  group('mergeStartSuggestions', () {
    test('rhythm first, then frequent, then defaults', () {
      expect(
        mergeStartSuggestions(
          restock: ['Milch'],
          frequent: ['Brot', 'Eier'],
          defaults: ['Bananen', 'Butter'],
          openKeys: {},
          hiddenKeys: {},
        ),
        ['Milch', 'Brot', 'Eier', 'Bananen', 'Butter'],
      );
    });

    test('no duplicates across sources, umlauts folded', () {
      expect(
        mergeStartSuggestions(
          restock: ['Äpfel'],
          frequent: ['aepfel', 'Brot'],
          defaults: ['brot', 'Milch'],
          openKeys: {},
          hiddenKeys: {},
        ),
        ['Äpfel', 'Brot', 'Milch'],
      );
    });

    test('nothing open on the list or hidden', () {
      expect(
        mergeStartSuggestions(
          restock: ['Milch', 'Käse'],
          frequent: ['Brot', 'Eier'],
          defaults: ['Butter'],
          openKeys: {suggestionKey('Milch')},
          hiddenKeys: {suggestionKey('Käse'), 'eier'},
        ),
        ['Brot', 'Butter'],
      );
    });

    test('exclusions match with umlauts folded', () {
      expect(
        mergeStartSuggestions(
          restock: [],
          frequent: ['Aepfel', 'Brot'],
          defaults: [],
          openKeys: {'äpfel'},
          hiddenKeys: {},
        ),
        ['Brot'],
      );
    });

    test('defaults fill in below five own items', () {
      expect(
        mergeStartSuggestions(
          restock: ['A1'],
          frequent: ['B1', 'B2', 'B3'],
          defaults: ['D1', 'D2'],
          openKeys: {},
          hiddenKeys: {},
        ),
        ['A1', 'B1', 'B2', 'B3', 'D1', 'D2'],
      );
    });

    test('no defaults from five own items, counted before exclusions', () {
      expect(
        mergeStartSuggestions(
          restock: ['A1', 'A2'],
          frequent: ['B1', 'B2', 'B3'],
          defaults: ['D1', 'D2'],
          openKeys: {'a1', 'b1'},
          hiddenKeys: {},
        ),
        ['A2', 'B2', 'B3'],
      );
    });

    test('a duplicate own item does not count twice', () {
      expect(
        mergeStartSuggestions(
          restock: ['Milch', 'Brot'],
          frequent: ['milch', 'brot', 'Eier', 'Käse'],
          defaults: ['Butter'],
          openKeys: {},
          hiddenKeys: {},
        ),
        ['Milch', 'Brot', 'Eier', 'Käse', 'Butter'],
      );
    });

    test('at most max, 8 by default', () {
      final many = [for (var i = 1; i <= 12; i++) 'Item $i'];
      expect(
        mergeStartSuggestions(
          restock: [],
          frequent: many,
          defaults: [],
          openKeys: {},
          hiddenKeys: {},
        ),
        many.take(8).toList(),
      );
      expect(
        mergeStartSuggestions(
          restock: ['Milch'],
          frequent: many,
          defaults: [],
          openKeys: {},
          hiddenKeys: {},
          max: 3,
        ),
        ['Milch', 'Item 1', 'Item 2'],
      );
    });

    test('capitalises lowercase names, keeps others, skips blanks', () {
      expect(
        mergeStartSuggestions(
          restock: [' milch '],
          frequent: ['iPhone-Kabel', '  ', ''],
          defaults: [],
          openKeys: {},
          hiddenKeys: {},
        ),
        ['Milch', 'iPhone-Kabel'],
      );
    });
  });

  group('matchCompletions', () {
    List<String> match(
      String query,
      List<CompletionCandidate> candidates, {
      Set<String> openKeys = const {},
      int max = 10,
    }) => matchCompletions(
      query: query,
      candidates: candidates,
      openKeys: openKeys,
      max: max,
    );

    test('prefix of the name or of a word in it', () {
      final candidates = [
        _c('Milchreis', CompletionSource.frequent, 3),
        _c('Basmati Reis', CompletionSource.frequent, 2),
        _c('Vollkorn-Toast', CompletionSource.frequent, 1),
      ];
      expect(match('Mil', candidates), ['Milchreis']);
      expect(match('rei', candidates), ['Basmati Reis']);
      expect(match('toa', candidates), ['Vollkorn-Toast']);
    });

    test('no match in the middle of a word', () {
      expect(match('ilch', [_c('Milch', CompletionSource.keyword)]), isEmpty);
      expect(
        match('milch', [_c('Vollmilch', CompletionSource.keyword)]),
        isEmpty,
      );
    });

    test('umlauts and ae/oe/ue are the same', () {
      expect(match('Aep', [_c('Äpfel', CompletionSource.keyword)]), ['Äpfel']);
      expect(match('äp', [_c('Aepfel', CompletionSource.trip)]), ['Aepfel']);
      expect(match('mues', [_c('Müsli', CompletionSource.trip)]), ['Müsli']);
    });

    test('never the typed text itself', () {
      expect(
        match('Milch', [
          _c('milch', CompletionSource.frequent, 9),
          _c('Milchreis', CompletionSource.trip, 1),
        ]),
        ['Milchreis'],
      );
      expect(match('Aepfel', [_c('Äpfel', CompletionSource.keyword)]), isEmpty);
    });

    test('nothing open on the list', () {
      expect(
        match(
          'Mil',
          [
            _c('Milchreis', CompletionSource.frequent, 5),
            _c('Milchschnitte', CompletionSource.trip, 1),
          ],
          openKeys: {suggestionKey('Milchreis')},
        ),
        ['Milchschnitte'],
      );
    });

    test('a name from several sources shows once, at its best rank', () {
      expect(
        match('Bro', [
          _c('brot', CompletionSource.keyword),
          _c('Brot', CompletionSource.trip, 5),
          _c('Brötchen', CompletionSource.frequent, 2),
          _c('Brot', CompletionSource.listDone, 7),
        ]),
        ['Brötchen', 'Brot'],
      );
    });

    test('ranked by source, then count, recency or length', () {
      final candidates = [
        _c('Mehlwürmer', CompletionSource.keyword),
        _c('Mehl Type 405', CompletionSource.trip, 100),
        _c('Mehlspeise', CompletionSource.listDone, 10),
        _c('Mehltau', CompletionSource.keyword),
        _c('Mehl Type 550', CompletionSource.trip, 200),
        _c('Mehlklöße', CompletionSource.frequent, 2),
        _c('Mehlschwitze', CompletionSource.listDone, 20),
        _c('Mehlbrei', CompletionSource.frequent, 5),
      ];
      expect(match('Me', candidates), [
        'Mehlbrei',
        'Mehlklöße',
        'Mehlschwitze',
        'Mehlspeise',
        'Mehl Type 550',
        'Mehl Type 405',
        'Mehltau',
        'Mehlwürmer',
      ]);
    });

    test('at most two by default', () {
      expect(
        matchCompletions(
          query: 'Mi',
          openKeys: const {},
          candidates: [
            _c('Milch', CompletionSource.keyword),
            _c('Minze', CompletionSource.keyword),
            _c('Mineralwasser', CompletionSource.keyword),
          ],
        ),
        ['Milch', 'Minze'],
      );
    });

    test('capitalises lowercase keywords', () {
      expect(match('gurk', [_c('gurke', CompletionSource.keyword)]), ['Gurke']);
    });

    test('empty query gives nothing', () {
      expect(match('  ', [_c('Milch', CompletionSource.keyword)]), isEmpty);
    });
  });

  group('applyCompletion', () {
    test('plain name', () {
      expect(applyCompletion('Mil', 'Milchreis'), 'Milchreis');
      expect(applyCompletion('', 'Mehl'), 'Mehl');
    });

    test('keeps a leading quantity', () {
      expect(applyCompletion('2 Mil', 'Milchreis'), '2 Milchreis');
      expect(applyCompletion('2 x Mil', 'Milchreis'), '2 x Milchreis');
      expect(applyCompletion('zwei Mil', 'Milchreis'), 'zwei Milchreis');
      expect(applyCompletion('two Mi', 'Milk', languageCode: 'en'), 'two Milk');
    });

    test('keeps a quantity with unit', () {
      expect(applyCompletion('500 g Me', 'Mehl'), '500 g Mehl');
      expect(applyCompletion('500g Me', 'Mehl'), '500g Mehl');
      expect(applyCompletion('500 g Mehl', 'Mehl'), '500 g Mehl');
    });

    test('keeps a trailing quantity and a note', () {
      expect(applyCompletion('Mil 2', 'Milchreis'), 'Milchreis 2');
      expect(
        applyCompletion('2 Mil (laktosefrei)', 'Milchreis'),
        '2 Milchreis (laktosefrei)',
      );
    });

    test('only a quantity so far: the name follows it', () {
      expect(applyCompletion('500 g', 'Mehl'), '500 g Mehl');
    });

    test('collapses whitespace', () {
      expect(applyCompletion('  2   Mil ', 'Milchreis'), '2 Milchreis');
    });
  });

  group('categoryKeywordCandidates', () {
    test('lowercase keywords of the language, one per name', () {
      final de = categoryKeywordCandidates('de');
      final names = [for (final c in de) c.name];
      expect(names, contains('gurke'));
      expect(names.toSet().length, names.length);
      expect(de.every((c) => c.source == CompletionSource.keyword), isTrue);
      expect(identical(de, categoryKeywordCandidates('de')), isTrue);
    });
  });

  group('ref helpers', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    testWidgets('start: rhythm, frequent, no open or hidden items', (
      tester,
    ) async {
      final names = await _read(
        tester,
        _overrides(
          items: [_item('Milch'), _item('Brot', checked: true)],
          restock: ['Milch', 'Butter'],
          frequent: ['Brot', 'Eier', 'Käse'],
          hidden: ['Käse'],
        ),
        (ref) => startSuggestionsFor(
          ref,
          'l1',
          defaults: const ['Bananen', 'Nudeln'],
        ),
      );
      // Five own (Milch, Butter, Brot, Eier, Käse): no defaults.
      expect(names, ['Butter', 'Brot', 'Eier']);
    });

    testWidgets('start: setting off drops rhythm items, defaults fill in', (
      tester,
    ) async {
      final names = await _read(
        tester,
        _overrides(
          items: [_item('Milch')],
          restock: ['Butter'],
          frequent: ['Brot', 'Eier'],
          suggestions: false,
        ),
        (ref) => startSuggestionsFor(
          ref,
          'l1',
          defaults: const ['Milch', 'Bananen'],
        ),
      );
      expect(names, ['Brot', 'Eier', 'Bananen']);
    });

    testWidgets('completions: frequent before done items of the list', (
      tester,
    ) async {
      final names = await _read(
        tester,
        _overrides(
          items: [_item('Milch'), _item('Milchreis', checked: true)],
          frequent: ['Mehl', 'Milchschnitte'],
          trips: [_c('Milchbrötchen', CompletionSource.trip, 1)],
        ),
        (ref) => completionsFor(ref, 'l1', '2 Mil', languageCode: 'de'),
      );
      expect(names, ['Milchschnitte', 'Milchreis']);
    });

    testWidgets('completions: trips before keywords, open item excluded', (
      tester,
    ) async {
      final names = await _read(
        tester,
        _overrides(
          items: [_item('Milch')],
          trips: [_c('Milchbrötchen', CompletionSource.trip, 1)],
        ),
        (ref) => completionsFor(ref, 'l1', 'Mil', languageCode: 'de'),
      );
      // "milch" (keyword) is open; the shortest other keyword follows.
      expect(names, ['Milchbrötchen', 'Milchshake']);
    });

    testWidgets('completions: nothing for a bare quantity', (tester) async {
      final names = await _read(
        tester,
        _overrides(frequent: ['Mehl']),
        (ref) => completionsFor(ref, 'l1', '500 g', languageCode: 'de'),
      );
      expect(names, isEmpty);
    });

    testWidgets('trip candidates: decoded once while adding item after '
        'item, released a minute after the field stops asking', (tester) async {
      final cache = _CountingCache(await SharedPreferences.getInstance());
      final container = ProviderContainer(
        overrides: [
          authUserIdProvider.overrideWithValue('u1'),
          tripHistoryCacheProvider.overrideWithValue(cache),
        ],
      );

      // Typing: the field listens; after the add it empties and stops.
      var sub = container.listen(addTripCandidatesProvider, (_, _) {});
      expect(sub.read().map((c) => c.name), ['Milchreis']);
      sub.close();
      await tester.pump(const Duration(seconds: 30));

      // The next item's first letter: still decoded.
      sub = container.listen(addTripCandidatesProvider, (_, _) {});
      expect(sub.read().map((c) => c.name), ['Milchreis']);
      expect(cache.reads, 1);
      sub.close();

      // A minute without the field asking: released, decoded anew.
      await tester.pump(kTripCandidatesLinger + const Duration(seconds: 1));
      sub = container.listen(addTripCandidatesProvider, (_, _) {});
      expect(sub.read(), hasLength(1));
      expect(cache.reads, 2);
      sub.close();

      // Disposing cancels the pending release: no timer outlives it.
      container.dispose();
    });
  });
}
