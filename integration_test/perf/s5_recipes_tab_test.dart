import 'package:flutter/widgets.dart';

import 'package:flutter_test/flutter_test.dart';

import 'perf_harness.dart';

/// S5 "Rezepte-Tab scrollen" (Konzept 20 §5.1): every section with photos,
/// cold image cache (new photo URLs each run, decoded cache emptied); the
/// photos load and decode while the tab scrolls down and back up.
/// Target: 90th percentile ≤ 8.3 ms; limit: ≤ 16 ms.
///
/// S5b types a query into the search with ~300 recipes in the catalogue.
void main() {
  perfBinding();
  late PerfImageServer images;

  setUpAll(() async => images = await PerfImageServer.start());
  tearDownAll(() => images.close());

  testWidgets('S5 recipes tab scroll', (tester) async {
    coldImageCache();
    final recipes = perfRecipes(images);
    await tester.pumpWidget(
      perfApp(
        overrides: recipesTabOverrides(recipes),
        router: recipesTabRouter(),
      ),
    );
    // Only the layout settles; the photos stay for the measurement.
    await idle(tester, const Duration(milliseconds: 300));
    expect(find.byType(Scrollable), findsWidgets);

    final tab = mainScrollable();
    await measure('s5_recipes_tab', () async {
      await flingSeries(tester, tab, down: true, times: 5);
      await flingSeries(tester, tab, down: false, times: 5);
    });
  });

  // S5b "Suche tippen": ~300 recipes, the query typed letter by letter;
  // every letter searches the whole catalogue (names, ingredients, labels,
  // creators) and rebuilds the hits. Same budget as S5.
  testWidgets('S5b recipes search typing, large catalogue', (tester) async {
    coldImageCache();
    final recipes = perfLargeRecipeCatalogue(images);
    await tester.pumpWidget(
      perfApp(
        overrides: recipesTabOverrides(recipes),
        router: recipesTabRouter(),
      ),
    );
    await idle(tester, const Duration(milliseconds: 300));
    await tester.tap(find.byType(EditableText));
    await idle(tester, const Duration(milliseconds: 300));

    const query = 'Linsen Kokos';
    await measure('s5b_recipes_search_typing', () async {
      for (var i = 1; i <= query.length; i++) {
        await tester.enterText(
          find.byType(EditableText),
          query.substring(0, i),
        );
        await idle(tester, const Duration(milliseconds: 120));
      }
      for (var i = query.length - 1; i >= 0; i--) {
        await tester.enterText(
          find.byType(EditableText),
          query.substring(0, i),
        );
        await idle(tester, const Duration(milliseconds: 120));
      }
    });
  });
}
