import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:shoply/core/constants/categories.dart';
import 'package:shoply/core/localization/localization_helper.dart';
import 'package:shoply/core/utils/item_input_parser.dart';
import 'package:shoply/data/services/purchase_tracking_service.dart';
import 'package:shoply/presentation/screens/lists/widgets/list_maybe_also.dart'
    show maybeAlsoHiddenProvider;
import 'package:shoply/presentation/screens/profile/settings/data/list_preferences.dart';
import 'package:shoply/presentation/state/auth_provider.dart';
import 'package:shoply/presentation/state/avo_nudge_provider.dart';
import 'package:shoply/presentation/state/items_provider.dart';
import 'package:shoply/presentation/state/trip_history_provider.dart'
    show tripHistoryCacheProvider;

// Data for the glass suggestion chips above the add field (G4, spec
// 2026-12-13-artikel-hinzufuegen §4.4 and §4.5): which names to offer
// before the first letter and which completions while typing. Local only:
// no AI, no network of its own; every source is read from a provider and
// is simply empty while it loads or offline.

/// From this many own items (rhythm or bought at least twice) the start
/// suggestions are the person's own only; below it the fixed ones fill in
/// (Konzept 17 §9.8).
const int kOwnStartSuggestionsFrom = 5;

/// At most this many start suggestions; the chip row shows as many as fit.
const int kStartSuggestionsMax = 8;

/// At most this many completions behind the typed text (spec §4.5).
const int kCompletionsMax = 2;

/// How long the decoded trip candidates stay after the field last asked for
/// them. The field empties after every add and stops listening, so without
/// this the next item's first letter would decode the 92-day cache again.
const Duration kTripCandidatesLinger = Duration(minutes: 1);

/// Number of fixed starters (`list_detail_start_1..5`).
const int _defaultStartCount = 5;

/// The fixed start suggestions (Konzept 17 §9.8: Milch, Brot, Eier,
/// Bananen, Butter; English accordingly).
List<String> defaultStartSuggestions(BuildContext context) => [
  for (var i = 1; i <= _defaultStartCount; i++)
    context.tr('list_detail_start_$i'),
];

/// Names of the person's most bought items (bought at least twice), most
/// bought first. Empty while loading, signed out or on errors. Overridden in
/// tests.
final addFrequentItemNamesProvider = FutureProvider<List<String>>((ref) async {
  if (ref.watch(authUserIdProvider) == null) return const [];
  try {
    final stats = await PurchaseTrackingService().getFrequentItems(limit: 12);
    return [
      for (final s in stats)
        if (s.itemName.trim().isNotEmpty) _capitalize(s.itemName.trim()),
    ];
  } catch (e) {
    debugPrint(
      '⚠️ [ADD_SUGGESTIONS] Frequent items not read: ${e.runtimeType}',
    );
    return const [];
  }
});

/// Names of the rhythm items that are due (Avo's restock, the former
/// "Vielleicht auch" source), most due first. Empty while loading or on
/// errors. Overridden in tests.
final addRestockNamesProvider = Provider.autoDispose<List<String>>((ref) {
  final restock = ref.watch(restockSuggestionsProvider).valueOrNull;
  if (restock == null) return const [];
  return [
    for (final s in restock)
      if (s.displayName.trim().isNotEmpty) s.displayName.trim(),
  ];
});

/// Items of the person's recent trips from the local history cache (no
/// network), newest first, one per name. Decoded once and kept for
/// [kTripCandidatesLinger] after the last listener left, so adding several
/// items in a row decodes the cache once; a new account rebuilds it.
/// Overridden in tests.
final addTripCandidatesProvider =
    Provider.autoDispose<List<CompletionCandidate>>((ref) {
      final userId = ref.watch(authUserIdProvider);
      final cache = ref.watch(tripHistoryCacheProvider);
      if (userId == null || cache == null) return const [];
      final link = ref.keepAlive();
      Timer? release;
      ref.onCancel(() {
        release?.cancel();
        release = Timer(kTripCandidatesLinger, link.close);
      });
      ref.onResume(() => release?.cancel());
      ref.onDispose(() => release?.cancel());
      final byKey = <String, CompletionCandidate>{};
      for (final trip in cache.readTrips(userId)) {
        final at = trip.completedAt.millisecondsSinceEpoch;
        for (final item in trip.items) {
          final name = item.name.trim();
          if (name.isEmpty) continue;
          final candidate = CompletionCandidate(
            name: name,
            source: CompletionSource.trip,
            weight: at,
          );
          final known = byKey[candidate.key];
          if (known == null || known.weight < at) {
            byKey[candidate.key] = candidate;
          }
        }
      }
      return byKey.values.toList();
    });

// ------------------------------------------------------------ pure helpers

final RegExp _spaces = RegExp(r'\s+');

/// Separators that start a new word inside a name ("Vollkorn-Toast").
final RegExp _wordBreaks = RegExp(r'[\s\-/&+,.()]+');

/// Key for matching and dedupe: trimmed, lowercase, single spaces, umlauts
/// folded (ä/ö/ü/ß → ae/oe/ue/ss), so "Äpfel" == "Aepfel".
String suggestionKey(String name) => name
    .trim()
    .toLowerCase()
    // Decomposed umlauts (letter + combining diaeresis) first.
    .replaceAll('ä', 'ae')
    .replaceAll('ö', 'oe')
    .replaceAll('ü', 'ue')
    .replaceAll('ä', 'ae')
    .replaceAll('ö', 'oe')
    .replaceAll('ü', 'ue')
    .replaceAll('ß', 'ss')
    .replaceAll(_spaces, ' ');

/// The order of the start suggestions before the first letter (spec §4.4):
/// [restock] (due rhythm items), then [frequent], then [defaults] only while
/// the person has fewer than [kOwnStartSuggestionsFrom] own items (counted
/// before exclusions, as before). No duplicates by [suggestionKey], nothing
/// in [openKeys] (open on this list) or [hiddenKeys] (hidden for 30 days),
/// at most [max]. Lowercase names get a capital first letter.
List<String> mergeStartSuggestions({
  required List<String> restock,
  required List<String> frequent,
  required List<String> defaults,
  required Set<String> openKeys,
  required Set<String> hiddenKeys,
  int max = kStartSuggestionsMax,
}) {
  if (max <= 0) return const [];
  final excluded = {
    for (final k in openKeys) suggestionKey(k),
    for (final k in hiddenKeys) suggestionKey(k),
  };
  final own = {
    for (final name in [...restock, ...frequent])
      if (suggestionKey(name).isNotEmpty) suggestionKey(name),
  };
  final sources = [
    restock,
    frequent,
    if (own.length < kOwnStartSuggestionsFrom) defaults,
  ];
  final seen = <String>{};
  final out = <String>[];
  for (final source in sources) {
    for (final name in source) {
      final key = suggestionKey(name);
      if (key.isEmpty || excluded.contains(key) || !seen.add(key)) continue;
      out.add(_display(name));
      if (out.length >= max) return out;
    }
  }
  return out;
}

/// Where a completion comes from; also its rank (first wins).
enum CompletionSource { frequent, listDone, trip, keyword }

/// One possible completion of the typed name.
class CompletionCandidate {
  CompletionCandidate({
    required this.name,
    required this.source,
    this.weight = 0,
  });

  final String name;
  final CompletionSource source;

  /// Purchase count ([CompletionSource.frequent]) or recency in ms since
  /// epoch ([CompletionSource.listDone], [CompletionSource.trip]); higher
  /// ranks first. Unused for keywords (shorter first).
  final int weight;

  /// [suggestionKey] of [name], computed once.
  late final String key = suggestionKey(name);

  @override
  String toString() => 'CompletionCandidate($name, ${source.name}, $weight)';
}

/// Up to [max] completions of [query] (the name part of the typed text):
/// candidates whose key starts with the query key, or has a word that does
/// (umlauts folded). Never the query itself, nothing in [openKeys], no
/// duplicates. Ranked by source (frequent by count, done items of the list,
/// trips by recency, keywords shorter first). Returns display names.
List<String> matchCompletions({
  required String query,
  required List<CompletionCandidate> candidates,
  required Set<String> openKeys,
  int max = kCompletionsMax,
}) {
  final q = suggestionKey(query);
  if (q.isEmpty || max <= 0) return const [];
  final open = {for (final k in openKeys) suggestionKey(k)};
  final hits = <(int, CompletionCandidate)>[];
  for (var i = 0; i < candidates.length; i++) {
    final c = candidates[i];
    final key = c.key;
    if (key.isEmpty || key == q || open.contains(key)) continue;
    if (_startsAtWord(key, q)) hits.add((i, c));
  }
  // Index as the last tie-break: List.sort is not stable.
  hits.sort((a, b) {
    final byRank = _compareRank(a.$2, b.$2);
    return byRank != 0 ? byRank : a.$1.compareTo(b.$1);
  });
  final seen = <String>{};
  final out = <String>[];
  for (final (_, c) in hits) {
    if (!seen.add(c.key)) continue;
    out.add(_display(c.name));
    if (out.length >= max) break;
  }
  return out;
}

/// [typed] with its name part replaced by [completion], keeping a quantity
/// and unit the person typed: "2 Mil" → "2 Milchreis", "500 g Me" →
/// "500 g Mehl", "Mil" → "Milchreis". Whitespace is collapsed.
/// [languageCode] lets number words parse ("zwei Mil", "two Mi").
String applyCompletion(
  String typed,
  String completion, {
  String languageCode = 'de',
}) {
  final done = completion.trim();
  final s = typed.replaceAll(_spaces, ' ').trim();
  if (done.isEmpty) return s;
  if (s.isEmpty) return done;
  final parsed = parseSingleItem(s, lang: languageCode);
  // Only a quantity or unit so far ("500 g"): the name follows it.
  if (parsed == null) return '$s $done';
  final name = parsed.name;
  if (s.endsWith(name)) return s.substring(0, s.length - name.length) + done;
  if (s.startsWith(name)) return done + s.substring(name.length);
  final at = s.lastIndexOf(name);
  if (at >= 0) return s.replaceRange(at, at + name.length, done);
  // Fallback: the last word is the name.
  final cut = s.lastIndexOf(' ');
  return cut < 0 ? done : '${s.substring(0, cut + 1)}$done';
}

/// The category keywords of [languageCode] as completion candidates, one
/// per name, in the order of [Categories.all]. Built once per language.
List<CompletionCandidate> categoryKeywordCandidates(String languageCode) =>
    _keywordCandidates.putIfAbsent(languageCode, () {
      final seen = <String>{};
      final out = <CompletionCandidate>[];
      for (final category in Categories.all) {
        for (final word in category.getKeywords(languageCode)) {
          final candidate = CompletionCandidate(
            name: word,
            source: CompletionSource.keyword,
          );
          if (candidate.key.isEmpty || !seen.add(candidate.key)) continue;
          out.add(candidate);
        }
      }
      return List.unmodifiable(out);
    });

final Map<String, List<CompletionCandidate>> _keywordCandidates = {};

// ------------------------------------------------------- ref-level helpers

/// The start suggestions for [listId] before the first letter (spec §4.4):
/// due rhythm items (only while Einstellungen › Listen ›
/// "Nachkauf-Vorschläge" is on), the most bought items, then [defaults] while there are fewer than
/// [kOwnStartSuggestionsFrom] own ones. Never an item open on the list or
/// one hidden for 30 days. Synchronous; empty sources while loading.
List<String> startSuggestionsFor(
  WidgetRef ref,
  String listId, {
  required List<String> defaults,
}) {
  final rhythmOn = ref.watch(
    listPreferencesProvider.select((p) => p.suggestions),
  );
  final restock = rhythmOn
      ? ref.watch(addRestockNamesProvider)
      : const <String>[];
  final frequent =
      ref.watch(addFrequentItemNamesProvider).valueOrNull ?? const [];
  final hidden = ref.watch(maybeAlsoHiddenProvider).keys.toSet();
  final items =
      ref.watch(itemsNotifierProvider(listId)).valueOrNull ?? const [];
  return mergeStartSuggestions(
    restock: restock,
    frequent: frequent,
    defaults: defaults,
    openKeys: {
      for (final i in items)
        if (!i.isChecked) suggestionKey(i.name),
    },
    hiddenKeys: hidden,
  );
}

/// Up to [kCompletionsMax] completions of what is typed on [listId] (spec
/// §4.5): the person's most bought items, done items of this list, items
/// of recent trips (local cache) and the category keywords of
/// [languageCode]. The query is the name part of [typed] ("2 Mil" → "Mil").
/// Returns names only; the chip text is `applyCompletion(typed, name)`.
List<String> completionsFor(
  WidgetRef ref,
  String listId,
  String typed, {
  required String languageCode,
}) {
  final query = parseSingleItem(typed, lang: languageCode)?.name ?? '';
  if (suggestionKey(query).isEmpty) return const [];
  final items =
      ref.watch(itemsNotifierProvider(listId)).valueOrNull ?? const [];
  // Most bought first; the rank stands in for the count, which this
  // provider does not keep.
  final frequent =
      ref.watch(addFrequentItemNamesProvider).valueOrNull ?? const [];
  final trips = ref.watch(addTripCandidatesProvider);
  return matchCompletions(
    query: query,
    openKeys: {
      for (final i in items)
        if (!i.isChecked) suggestionKey(i.name),
    },
    candidates: [
      for (var i = 0; i < frequent.length; i++)
        CompletionCandidate(
          name: frequent[i],
          source: CompletionSource.frequent,
          weight: frequent.length - i,
        ),
      for (final i in items)
        if (i.isChecked)
          CompletionCandidate(
            name: i.name,
            source: CompletionSource.listDone,
            weight: (i.checkedAt ?? i.updatedAt).millisecondsSinceEpoch,
          ),
      ...trips,
      ...categoryKeywordCandidates(languageCode),
    ],
  );
}

// ----------------------------------------------------------------- private

String _capitalize(String name) =>
    name.characters.first.toUpperCase() + name.characters.skip(1).string;

/// [name] trimmed with single spaces; all-lowercase names get a capital
/// first letter ("milch" → "Milch"), others stay as typed ("iPhone-Kabel").
String _display(String name) {
  final s = name.trim().replaceAll(_spaces, ' ');
  if (s.isEmpty || s != s.toLowerCase()) return s;
  return _capitalize(s);
}

/// Whether [key] starts with [query], or one of its words does.
bool _startsAtWord(String key, String query) {
  if (key.startsWith(query)) return true;
  for (final m in _wordBreaks.allMatches(key)) {
    if (m.end < key.length && key.startsWith(query, m.end)) return true;
  }
  return false;
}

int _compareRank(CompletionCandidate a, CompletionCandidate b) {
  final bySource = a.source.index.compareTo(b.source.index);
  if (bySource != 0) return bySource;
  if (a.source == CompletionSource.keyword) {
    return a.name.length.compareTo(b.name.length);
  }
  return b.weight.compareTo(a.weight);
}
