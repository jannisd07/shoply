@Tags(['perf'])
library;

import 'dart:io';

import 'package:flutter/material.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:shoply/data/models/shopping_item_model.dart';
import 'package:shoply/data/models/shopping_list_model.dart';
import 'package:shoply/data/repositories/item_repository.dart';
import 'package:shoply/data/services/article_image_resolver.dart';
import 'package:shoply/data/services/connectivity_service.dart';
import 'package:shoply/presentation/providers/app_flags_provider.dart';
import 'package:shoply/presentation/providers/article_image_settings_provider.dart';
import 'package:shoply/presentation/providers/offer_display_prefs_provider.dart';
import 'package:shoply/presentation/providers/price_comparison_provider.dart';
import 'package:shoply/presentation/screens/avo/widgets/avo_message_text.dart';
import 'package:shoply/presentation/screens/lists/list_detail_screen.dart';
import 'package:shoply/presentation/screens/lists/widgets/list_detail_data.dart';
import 'package:shoply/presentation/screens/lists/widgets/list_maybe_also.dart';
import 'package:shoply/presentation/screens/lists/widgets/shopping_mode_view.dart';
import 'package:shoply/presentation/screens/profile/settings/data/list_preferences.dart';
import 'package:shoply/presentation/state/auth_provider.dart';
import 'package:shoply/presentation/state/items_provider.dart';
import 'package:shoply/presentation/widgets/article_image.dart';
import 'package:shoply/presentation/widgets/design/check_circle.dart';
import 'package:shoply/presentation/widgets/design/item_row.dart';

import '../../integration_test/perf/perf_harness.dart';

/// G10 benchmarks (Nachtschicht 13.12.2026): the hot paths of the app as
/// widget tests on the host, in debug mode. The numbers only compare one
/// version of the code with another on the same Mac (before/after), they
/// say nothing about a phone. Each scenario prints one `G10BENCH` line.
///
/// Run: `AVO_BENCH=1 flutter test test/perf/g10_bench_test.dart`.
/// Without `AVO_BENCH` the file is skipped (CI, the full suite).
void main() {
  final skip = Platform.environment['AVO_BENCH'] == null
      ? 'benchmarks only with AVO_BENCH=1'
      : null;

  testWidgets('L1 open a list with 100 items', skip: skip != null, (
    tester,
  ) async {
    final resolver = _CountingResolver();
    final sw = Stopwatch()..start();
    await tester.pumpWidget(_listScreen(_items(100), resolver));
    await tester.pump();
    sw.stop();
    _report('L1_open_100', {
      'first_frames_ms': sw.elapsedMilliseconds,
      'item_rows_built': find
          .byType(ItemRow, skipOffstage: false)
          .evaluate()
          .length,
      'candidates_calls': resolver.calls,
    });
  });

  testWidgets('L2 scroll a list with 100 items', skip: skip != null, (
    tester,
  ) async {
    final resolver = _CountingResolver();
    await tester.pumpWidget(_listScreen(_items(100), resolver));
    await tester.pump(const Duration(seconds: 1));
    resolver.calls = 0;
    final frames = <double>[];
    final builds = _BuildCounter()..start();
    final list = mainScrollable();
    for (final down in [true, true, true, false, false, false]) {
      await tester.fling(
        list,
        Offset(0, down ? -600 : 600),
        3000,
        warnIfMissed: false,
      );
      await _frames(tester, frames, 60);
    }
    builds.stop();
    _report('L2_scroll_100', {
      ..._stats(frames),
      'widget_builds': builds.total,
      'item_row_builds': builds.of(ItemRow),
      'candidates_calls': resolver.calls,
    });
  });

  testWidgets('L3 check 10 items in a list of 100', skip: skip != null, (
    tester,
  ) async {
    final resolver = _CountingResolver();
    await tester.pumpWidget(_listScreen(_items(100), resolver));
    await tester.pump(const Duration(seconds: 1));
    resolver.calls = 0;
    final frames = <double>[];
    final builds = _BuildCounter()..start();
    for (var i = 0; i < 10; i++) {
      final circle = find.byType(CheckCircle).hitTestable();
      if (circle.evaluate().isEmpty) break;
      await tester.tap(circle.first, warnIfMissed: false);
      await _frames(tester, frames, 30);
    }
    // The checked rows linger, then move to "Erledigt".
    await _frames(tester, frames, 120);
    builds.stop();
    _report('L3_check_10_of_100', {
      ..._stats(frames),
      'widget_builds': builds.total,
      'item_row_builds': builds.of(ItemRow),
      'candidates_calls': resolver.calls,
    });
  });

  testWidgets('S2 shopping mode: check 30 of 60', skip: skip != null, (
    tester,
  ) async {
    final resolver = _CountingResolver();
    await tester.pumpWidget(
      perfApp(
        overrides: _overrides(_items(60, checkedEvery: 0), resolver),
        home: _ShoppingHost(items: _items(60, checkedEvery: 0)),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    resolver.calls = 0;
    final frames = <double>[];
    final builds = _BuildCounter()..start();
    var checked = 0;
    var guard = 0;
    while (checked < 30 && guard++ < 80) {
      final circle = find.byType(CheckCircle).hitTestable();
      final open = circle.evaluate().where((e) {
        final w = e.widget as CheckCircle;
        return !w.checked;
      });
      if (open.isEmpty) {
        await tester.dragFrom(const Offset(200, 500), const Offset(0, -240));
        await _frames(tester, frames, 20);
        continue;
      }
      await tester.tapAt(tester.getCenter(find.byWidget(open.first.widget)));
      checked++;
      await _frames(tester, frames, 18);
    }
    await _frames(tester, frames, 120);
    builds.stop();
    _report('S2_shopping_check_30_of_60', {
      ..._stats(frames),
      'checked': checked,
      'widget_builds': builds.total,
      'item_row_builds': builds.of(ItemRow),
      'candidates_calls': resolver.calls,
    });
  });

  testWidgets('A1 Avo answer streams 400 tokens', skip: skip != null, (
    tester,
  ) async {
    final text = ValueNotifier<String>('');
    await tester.pumpWidget(
      _app(SingleChildScrollView(child: AvoMessageText(text: text))),
    );
    final frames = <double>[];
    final builds = _BuildCounter()..start();
    const tokens = [
      'Für ',
      'den ',
      '**Wocheneinkauf** ',
      'empfehle ',
      'ich:\n\n',
      '- Tomaten ',
      '(2 kg)\n',
      '- Feta\n',
      '- Eier, ',
      'Bio\n\n',
      'Dazu ',
      'passt ',
      'ein ',
      'Rezept: ',
      '*Shakshuka*. ',
    ];
    for (var i = 0; i < 400; i++) {
      text.value += tokens[i % tokens.length];
      await _frames(tester, frames, 1);
    }
    builds.stop();
    _report('A1_avo_stream_400', {
      ..._stats(frames),
      'widget_builds': builds.total,
    });
    text.dispose();
  });
}

// ------------------------------------------------------------------ measure

/// Pumps [count] frames of 16 ms and records how long each took on the
/// host (build, layout, paint; no raster in tests).
Future<void> _frames(WidgetTester tester, List<double> into, int count) async {
  for (var i = 0; i < count; i++) {
    final sw = Stopwatch()..start();
    await tester.pump(const Duration(milliseconds: 16));
    sw.stop();
    into.add(sw.elapsedMicroseconds / 1000);
  }
}

Map<String, Object> _stats(List<double> frames) {
  final sorted = [...frames]..sort();
  double at(double q) => sorted[((sorted.length - 1) * q).round()];
  final sum = sorted.fold<double>(0, (a, b) => a + b);
  String r(double v) => v.toStringAsFixed(2);
  return {
    'frames': sorted.length,
    'p50_ms': r(at(0.5)),
    'p90_ms': r(at(0.9)),
    'max_ms': r(sorted.last),
    'total_ms': r(sum),
  };
}

void _report(String name, Map<String, Object> values) {
  debugPrint(
    'G10BENCH $name ${values.entries.map((e) => '${e.key}=${e.value}').join(' ')}',
  );
}

/// Counts every element rebuild (dirty or updated by its parent).
class _BuildCounter {
  final Map<Type, int> _byType = {};
  int total = 0;

  void start() {
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      total++;
      final type = element.widget.runtimeType;
      _byType[type] = (_byType[type] ?? 0) + 1;
    };
  }

  void stop() => debugOnRebuildDirtyWidget = null;

  int of(Type type) => _byType[type] ?? 0;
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

// ------------------------------------------------------------------ data

const List<String> _names = [
  'Bananen',
  'Äpfel',
  'Tomaten',
  'Gurken',
  'Paprika',
  'Zwiebeln',
  'Vollkornbrot',
  'Brötchen',
  'Croissants',
  'Hähnchenbrust',
  'Lachs',
  'Spaghetti',
  'Reis',
  'Mehl',
  'Schokolade',
  'Chips',
  'Mineralwasser',
  'Kaffee',
  'Milch',
  'Butter',
  'Joghurt',
  'Feta',
  'Gouda',
  'Eier',
  'Erbsen',
  'Pizza',
  'Pommes',
];

const List<String> _categories = [
  'fruits_vegetables',
  'bakery',
  'meat_fish',
  'staples',
  'snacks',
  'beverages',
  'dairy',
  'frozen',
];

final DateTime _at = DateTime(2026, 12, 13, 2);

List<ShoppingItemModel> _items(int count, {int checkedEvery = 10}) => [
  for (var n = 0; n < count; n++)
    ShoppingItemModel(
      id: 'i$n',
      listId: perfListId,
      name: n < _names.length
          ? _names[n]
          : '${_names[n % _names.length]} ${n ~/ _names.length + 1}',
      categoryId: _categories[n % _categories.length],
      category: _categories[n % _categories.length],
      quantity: n % 4 == 0 ? 2 : 1,
      unit: n % 7 == 0 ? 'kg' : null,
      price: n % 3 == 0 ? 0.99 + n / 10 : null,
      notes: n % 9 == 0 ? 'Bio, wenn es gibt' : null,
      barcode: '400000000${n.toString().padLeft(4, '0')}',
      orderIndex: n,
      isChecked: checkedEvery > 0 && n % checkedEvery == checkedEvery - 1,
      checkedAt: _at,
      createdAt: _at,
      updatedAt: _at,
    ),
];

class _NoRepository extends Fake implements ItemRepository {}

class _NoActions extends ListDetailActions {
  const _NoActions();
}

List<Override> _overrides(
  List<ShoppingItemModel> items,
  ArticleImageResolver resolver,
) => [
  showArticleImagesProvider.overrideWith(
    (ref) => ShowArticleImagesNotifier(null, known: true),
  ),
  articleImageResolverProvider.overrideWithValue(resolver),
  offPhotoLookupProvider.overrideWithValue((barcode) async => null),
  offerSurfaceVisibleProvider.overrideWith((ref, key) => false),
  itemOfferProvider.overrideWith((ref, key) => null),
  itemsNotifierProvider.overrideWith((ref, id) => PerfItemsNotifier(items)),
  itemRepositoryProvider.overrideWithValue(_NoRepository()),
  listDetailListProvider.overrideWith(
    (ref, id) => ShoppingListModel(
      id: perfListId,
      name: perfListName,
      ownerId: 'u1',
      isShared: true,
      createdAt: _at,
      updatedAt: _at,
    ),
  ),
  listDetailMembersProvider.overrideWith((ref, id) async => const ['Lena']),
  authUserIdProvider.overrideWithValue('u1'),
  currentUserProvider.overrideWith((ref) async => null),
  isOfflineProvider.overrideWithValue(false),
  offersAvailableProvider.overrideWithValue(false),
  listDetailActionsProvider.overrideWithValue(const _NoActions()),
  maybeAlsoSourceProvider.overrideWithValue(const []),
  listPreferencesProvider.overrideWith(
    (ref) =>
        ListPreferencesNotifier(null)
          ..state = const ListPreferences(sharePresence: false),
  ),
];

Widget _app(Widget home) => perfApp(overrides: const [], home: home);

Widget _listScreen(
  List<ShoppingItemModel> items,
  ArticleImageResolver resolver,
) => perfApp(
  overrides: _overrides(items, resolver),
  home: const ListDetailScreen(listId: perfListId, listName: perfListName),
);

/// Feeds [ShoppingModeView] like `ShoppingModeScreen`, checks saved in
/// memory at once (as `s2_check_series_test.dart`).
class _ShoppingHost extends StatefulWidget {
  const _ShoppingHost({required this.items});

  final List<ShoppingItemModel> items;

  @override
  State<_ShoppingHost> createState() => _ShoppingHostState();
}

class _ShoppingHostState extends State<_ShoppingHost> {
  late List<ShoppingItemModel> _items = widget.items;

  @override
  Widget build(BuildContext context) => ShoppingModeView(
    listId: perfListId,
    title: perfListName,
    items: _items,
    onToggle: (item, checked) async => setState(() {
      _items = [
        for (final i in _items)
          i.id == item.id ? i.copyWith(isChecked: checked, checkedAt: _at) : i,
      ];
    }),
    onAdd: () {},
    onEdit: (_) {},
    onFinish: () async {},
    onClose: () {},
  );
}
