import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:shoply/core/constants/categories.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/localization/localization_helper.dart';
import 'package:shoply/data/models/store_offer.dart';
import 'package:shoply/data/services/connectivity_service.dart';
import 'package:shoply/presentation/providers/offer_display_prefs_provider.dart';
import 'package:shoply/presentation/providers/weekly_offers_provider.dart';
import 'package:shoply/presentation/screens/lists/widgets/offer_suggestions_bar.dart'
    show offerCategoryOfProvider;
import 'package:shoply/presentation/screens/offers/list_target_menu.dart';
import 'package:shoply/presentation/screens/offers/offer_actions.dart';
import 'package:shoply/presentation/screens/offers/offer_paths.dart';
import 'package:shoply/presentation/screens/offers/offer_text.dart';
import 'package:shoply/presentation/screens/offers/store_menu.dart';
import 'package:shoply/presentation/screens/offers/widgets/offer_entry_row.dart';
import 'package:shoply/presentation/screens/offers/widgets/offer_swipe.dart';
import 'package:shoply/presentation/screens/offers/widgets/spring_collapse.dart';
import 'package:shoply/presentation/widgets/design/avo_figure.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/empty_state.dart';
import 'package:shoply/presentation/widgets/design/hint_row.dart';
import 'package:shoply/presentation/widgets/design/inset_section.dart';
import 'package:shoply/presentation/widgets/design/skeleton.dart';
import 'package:shoply/presentation/widgets/design/status_row.dart';
import 'package:shoply/presentation/widgets/design/undo_toast.dart';

// The three bodies of "Angebote der Woche" (S10, `weekly_offers_screen.dart`):
// "Deine Listen", "Oft gekauft" and the search. Each one is a sliver of the
// page (`OffersPage.slivers`), so long result lists are built as they
// scroll in.

/// While a new search runs, the hits of the last one stay, this dimmed
/// (iOS Musik and Notizen keep the old results until new ones are there).
const double _kStaleOpacity = 0.6;

/// Puts an offer of a list section onto that list ("Auf die Liste").
Future<void> _addToSection(
  BuildContext context,
  WeeklyListSection section,
  ListOfferEntry entry,
) => addOfferToList(
  context,
  listId: section.listId,
  name: entry.item.name,
  offer: entry.offer,
  quantity: entry.item.quantity,
  listName: section.listName,
  otherList: true,
).then((_) {});

/// Opens the offer (S5) with "Auf die Liste"; [listId] when it belongs to a
/// list section.
void _openOffer(
  BuildContext context,
  StoreOffer offer, {
  String? listId,
  String? name,
}) {
  rememberOffer(context, offer);
  unawaited(
    context.push(
      offerDetailLocation(
        offer.id,
        listId: listId,
        mode: OfferDetailMode.add,
        name: name,
      ),
    ),
  );
}

/// Size of the storefront glyph in a no-market hint row.
const double _kNoStoreIcon = 18; // D2

/// "Deine Listen": one group per list with a market, as a sliver.
class WeeklyListsSection extends ConsumerWidget {
  const WeeklyListsSection({
    super.key,
    required this.chain,
    required this.offline,
  });

  final String? chain;
  final bool offline;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = offerLanguageOf(context);
    final async = ref.watch(weeklyListSectionsProvider);
    final symbolOf = ref.watch(offerCategoryOfProvider);
    final all = async.valueOrNull;
    final noStore = ref.watch(weeklyListsWithoutStoreProvider);
    if (all == null) {
      if (async.hasError) {
        return SliverToBoxAdapter(
          child: _sectionError(
            context,
            () => ref.invalidate(weeklyListSectionsProvider),
          ),
        );
      }
      return const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.only(top: AvoSpacing.section),
          child: SkeletonSection(),
        ),
      );
    }
    final sections = [
      for (final s in all)
        if (chain == null || s.chainId == chain) s,
    ];
    final shown = sections.where((s) => s.entries.isNotEmpty).toList();
    final failed = sections.where((s) => s.entries.isEmpty && !s.complete);
    final oldest = all.isEmpty
        ? null
        : all.map((s) => s.fetchedAt).reduce((a, b) => a.isBefore(b) ? a : b);

    final children = <Widget>[
      if (offline && oldest != null)
        Padding(
          padding: const EdgeInsets.only(top: AvoSpacing.m),
          child: StatusRow(
            kind: StatusKind.offline,
            text: context.tr(
              'offer_status_offline_as_of',
              params: {'datetime': formatOfferDateTime(oldest, lang)},
            ),
          ),
        ),
      if (chain == null)
        for (final l in noStore) _noStoreRow(context, l),
      for (final _ in failed.take(1))
        _sectionError(
          context,
          () => unawaited(refreshWeeklyListOffers(ref, failed.toList())),
        ),
      for (final s in shown)
        InsetSection(
          header: context.tr(
            'offer_week_section',
            params: {'list': s.listName, 'store': storeNameOf(s.chainId)},
          ),
          headerTrailing: Text('${s.entries.length}'),
          children: [
            for (final e in s.entries)
              _row(context, s, e, lang, symbolOf(e.item.name)),
          ],
        ),
      // Only lists without a market: the hint rows say why, not "nothing".
      // With a market chip the rows are hidden, so the text always shows
      // then (the body is never blank).
      if (shown.isEmpty &&
          failed.isEmpty &&
          (chain != null || !(all.isEmpty && noStore.isNotEmpty)))
        EmptyState(
          icon: const AvoIcon(AvoIcons.tag),
          title: context.tr('offer_week_lists_empty_title'),
          message: context.tr('offer_week_lists_empty_body'),
        ),
    ];
    // One child per group: a group is built when it scrolls in.
    return SliverList.list(children: children);
  }

  /// "Markt für {list} wählen, um Angebote zu sehen": opens the store picker
  /// (full screen) for that list.
  Widget _noStoreRow(BuildContext context, ListWithoutStore list) {
    final name = list.listName.trim();
    final text = name.isEmpty
        ? context.tr('offer_week_no_store_row_generic')
        : context.tr('offer_week_no_store_row', params: {'list': name});
    return Padding(
      padding: const EdgeInsets.only(top: AvoSpacing.m),
      child: HintRow(
        leading: AvoIcon(
          AvoIcons.storefront,
          size: MediaQuery.textScalerOf(context).scale(_kNoStoreIcon),
          color: context.colors.secondaryLabel,
        ),
        text: text,
        actionLabel: context.tr('offer_hint_no_store_action'),
        onTap: () => unawaited(openStorePicker(context, listId: list.listId)),
      ),
    );
  }

  Widget _row(
    BuildContext context,
    WeeklyListSection section,
    ListOfferEntry entry,
    String lang,
    String categoryId,
  ) {
    final offer = entry.offer;
    final item = entry.item.name.trim();
    final product = offerProductTitle(offer);
    final differs = !product.toLowerCase().contains(item.toLowerCase());
    final forLine = context.tr(
      'offer_week_for_item',
      params: {'item': item, 'list': section.listName},
    );
    final details = OfferLines.details(offer, lang);
    final flag = OfferLines.flag(offer, lang);
    final addLabel = context.tr(
      'offer_add_plus_a11y',
      params: {'product': item, 'list': section.listName},
    );
    void add() => unawaited(_addToSection(context, section, entry));
    void view() =>
        _openOffer(context, offer, listId: section.listId, name: item);
    final row = offerEntryRow(
      context,
      offer: offer,
      title: product,
      lines: [if (differs) (shown: forLine, spoken: forLine), ?details, ?flag],
      symbol: Categories.getById(
        entry.item.categoryId ?? entry.item.category ?? categoryId,
      ).icon,
      onTap: view,
      onAdd: (_) => add(),
      addLabel: addLabel,
      actions: {context.tr('offer_week_add_swipe'): add},
    );
    return OfferRowActions(
      key: ValueKey<String>('${section.listId}-${entry.item.id}-${offer.id}'),
      onAdd: add,
      onView: view,
      child: row,
    );
  }
}

Widget _sectionError(BuildContext context, VoidCallback retry) => Padding(
  padding: const EdgeInsets.only(top: AvoSpacing.m),
  child: StatusRow(
    kind: StatusKind.sectionError,
    text: context.tr('offer_status_load_failed'),
    actionLabel: context.tr('common_try_again'),
    onAction: retry,
  ),
);

/// "Nicht interessiert": hides [offer] until it ends, at most 7 days; toast
/// "Ausgeblendet bis Sa., 14. Nov. · Widerrufen". [onUndo] runs when the
/// person takes it back.
Future<void> notInterestedWithUndo(
  BuildContext context,
  WidgetRef ref,
  StoreOffer offer, {
  VoidCallback? onUndo,
}) async {
  final prefs = ref.read(offerDisplayPrefsProvider.notifier);
  final lang = offerLanguageOf(context);
  final toast = Navigator.of(context, rootNavigator: true).context;
  final until = await prefs.notInterested(offer.id, offer.validTo);
  if (!toast.mounted) return;
  AvoToast.show(
    toast,
    message: toast.tr(
      'offer_toast_not_interested',
      params: {'date': formatOfferDate(until, lang)},
    ),
    actionLabel: toast.tr('common_undo'),
    onAction: () {
      unawaited(prefs.undoNotInterested(offer.id));
      onUndo?.call();
    },
  );
}

/// "Oft gekauft": regulars on offer at the market the person buys them at,
/// as a sliver. "Nicht interessiert" (swipe to the start, the context menu
/// or the VoiceOver action) folds the row away on a spring at once, before
/// the prefs have saved; after a swipe the action surface covers the row
/// while it folds. Undo brings it back.
class WeeklyRegularsSection extends ConsumerStatefulWidget {
  const WeeklyRegularsSection({super.key, required this.chain});

  /// The market chip that filters, if any.
  final String? chain;

  @override
  ConsumerState<WeeklyRegularsSection> createState() =>
      _WeeklyRegularsSectionState();
}

class _WeeklyRegularsSectionState extends ConsumerState<WeeklyRegularsSection> {
  /// Offers folding away; true when the swipe ran it (the action surface
  /// covers the row while it folds).
  final Map<int, bool> _leaving = {};

  /// Offers that have folded away; the prefs follow a moment later.
  final Set<int> _gone = {};

  void _dismiss(StoreOffer offer, {required bool swiped}) {
    setState(() => _leaving[offer.id] = swiped);
    unawaited(
      notInterestedWithUndo(
        context,
        ref,
        offer,
        onUndo: () {
          if (!mounted) return;
          setState(() {
            _leaving.remove(offer.id);
            _gone.remove(offer.id);
          });
        },
      ),
    );
  }

  /// The fold of [offerId] has ended: drop the row (and its hairline).
  void _folded(int offerId) {
    if (!mounted || !_leaving.containsKey(offerId)) return;
    setState(() {
      _leaving.remove(offerId);
      _gone.add(offerId);
    });
  }

  @override
  Widget build(BuildContext context) {
    final lang = offerLanguageOf(context);
    final async = ref.watch(regularOffersProvider);
    final result = async.valueOrNull;
    final symbolOf = ref.watch(offerCategoryOfProvider);
    if (result == null) {
      if (async.hasError) {
        return SliverToBoxAdapter(
          child: _sectionError(
            context,
            () => ref.invalidate(regularOffersProvider),
          ),
        );
      }
      return const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.only(top: AvoSpacing.section),
          child: SkeletonSection(),
        ),
      );
    }
    if (!result.hasStats) {
      // A short title; the explanation is the message (AX sizes).
      return SliverToBoxAdapter(
        child: EmptyState(
          icon: const AvoIcon(AvoIcons.tag),
          title: context.tr('offer_week_regulars_new_title'),
          message: context.tr('offer_week_regulars_new'),
        ),
      );
    }
    // Rows hidden in the prefs go; rows folding away stay until their fold
    // has ended, in their place, even once the prefs have saved.
    final prefs = ref.watch(offerDisplayPrefsProvider);
    final now = ref.watch(offerClockProvider)();
    final interesting = {
      for (final r in interestingRegulars(result.offers, prefs, now))
        r.offer.id,
    };
    final offers = [
      for (final r in result.offers)
        if ((widget.chain == null || r.chainId == widget.chain) &&
            !_gone.contains(r.offer.id) &&
            (interesting.contains(r.offer.id) ||
                _leaving.containsKey(r.offer.id)))
          r,
    ];
    if (offers.isEmpty) {
      return SliverToBoxAdapter(
        child: EmptyState(
          icon: const AvoIcon(AvoIcons.tag),
          title: context.tr('offer_week_regulars_empty'),
        ),
      );
    }
    return SliverToBoxAdapter(
      child: InsetSection(
        children: [
          for (final r in offers)
            SpringCollapse(
              key: ValueKey<int>(r.offer.id),
              visible: !_leaving.containsKey(r.offer.id),
              onHidden: () => _folded(r.offer.id),
              // After a swipe the row folds with the action surface over
              // it (as the old Dismissible did), not as an empty gap.
              child: _regularRow(
                context,
                r,
                lang,
                symbolOf,
                swipedAway: _leaving[r.offer.id] == true,
              ),
            ),
        ],
      ),
    );
  }

  Widget _regularRow(
    BuildContext context,
    RegularOffer r,
    String lang,
    String Function(String) symbolOf, {
    required bool swipedAway,
  }) => Builder(
    builder: (rowContext) {
      final offer = r.offer;
      final store = storeNameOf(r.chainId);
      final rhythm = r.averageDays == 1
          ? context.tr('offer_week_rhythm_one', params: {'store': store})
          : context.tr(
              'offer_week_rhythm',
              params: {'store': store, 'days': '${r.averageDays}'},
            );
      final details = OfferLines.details(offer, lang);
      void addFrom(BuildContext anchor) => unawaited(
        showListTargetMenu(
          anchor,
          ref,
          offer: offer,
          name: r.name,
          quantity: r.quantity ?? 1,
        ),
      );
      void view() => _openOffer(context, offer, name: r.name);
      final row = offerEntryRow(
        context,
        offer: offer,
        title: offerProductTitle(offer),
        lines: [(shown: rhythm, spoken: rhythm), ?details],
        symbol: Categories.getById(r.categoryId ?? symbolOf(r.name)).icon,
        onTap: view,
        onAdd: addFrom,
        addLabel: '${r.name}, ${context.tr('offer_week_add_swipe')}',
        actions: {
          context.tr('offer_week_add_swipe'): () => addFrom(rowContext),
          context.tr('offer_week_not_interested'): () =>
              _dismiss(offer, swiped: false),
        },
      );
      return OfferRowActions(
        onAdd: () => addFrom(rowContext),
        onView: view,
        onNotInterested: (swiped) => _dismiss(offer, swiped: swiped),
        swipedAway: swipedAway,
        child: row,
      );
    },
  );
}

/// The search over all markets, grouped by market, as a sliver.
///
/// While the next search is typed and loads, the hits of the last one stay
/// (dimmed) instead of a skeleton; only the very first search of the field
/// shows one. Each market group is built when it scrolls in.
class WeeklySearchSection extends ConsumerStatefulWidget {
  const WeeklySearchSection({
    super.key,
    required this.query,
    required this.chain,
    required this.listMarkets,
    required this.favorites,
  });

  final String query;
  final String? chain;
  final List<String> listMarkets;
  final List<String> favorites;

  @override
  ConsumerState<WeeklySearchSection> createState() =>
      _WeeklySearchSectionState();
}

class _WeeklySearchSectionState extends ConsumerState<WeeklySearchSection> {
  /// The last answer, with the query it belongs to.
  ({String query, List<StoreOffer> offers})? _last;

  @override
  Widget build(BuildContext context) {
    final offline = ref.watch(isOfflineProvider);
    final symbolOf = ref.watch(offerCategoryOfProvider);
    final key = (query: widget.query, offline: offline);
    final async = ref.watch(weeklyOfferSearchProvider(key));
    final fresh = async.valueOrNull;
    if (fresh != null) {
      _last = (query: widget.query, offers: fresh);
    } else if (async.hasError) {
      return SliverToBoxAdapter(
        child: _sectionError(
          context,
          () => ref.invalidate(weeklyOfferSearchProvider(key)),
        ),
      );
    }
    final shown = _last;
    if (shown == null) {
      return const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.only(top: AvoSpacing.section),
          child: SkeletonSection(withImage: false),
        ),
      );
    }
    return SliverAnimatedOpacity(
      opacity: fresh == null ? _kStaleOpacity : 1,
      duration: AvoMotion.fadeReduced,
      sliver: _results(context, shown.query, shown.offers, symbolOf),
    );
  }

  Widget _results(
    BuildContext context,
    String query,
    List<StoreOffer> hits,
    String Function(String) symbolOf,
  ) {
    final lang = offerLanguageOf(context);
    final groups = [
      for (final g in groupOffersByMarket(
        query,
        [
          for (final o in hits)
            if (o.isValidNow) o,
        ],
        listMarkets: widget.listMarkets,
        favorites: widget.favorites,
      ))
        if (widget.chain == null || g.chainId == widget.chain) g,
    ];
    if (groups.isEmpty) {
      return SliverToBoxAdapter(
        child: EmptyState(
          pose: AvoPose.thinking,
          icon: const AvoIcon(AvoIcons.tag),
          title: context.tr(
            'offer_week_search_empty',
            params: {'query': query},
          ),
        ),
      );
    }
    final category = symbolOf(query);
    return SliverList.builder(
      itemCount: groups.length,
      itemBuilder: (context, index) {
        final g = groups[index];
        return InsetSection(
          key: ValueKey<String>('search-${g.chainId}'),
          header: storeNameOf(g.chainId),
          headerTrailing: Text('${g.offers.length}'),
          children: [
            for (final offer in g.offers)
              _searchRow(context, offer, query, lang, category),
          ],
        );
      },
    );
  }

  Widget _searchRow(
    BuildContext context,
    StoreOffer offer,
    String query,
    String lang,
    String category,
  ) => Builder(
    key: ValueKey<int>(offer.id),
    builder: (rowContext) {
      final details = OfferLines.details(offer, lang);
      final flag = OfferLines.flag(offer, lang);
      final name = _asItem(query);
      void addFrom(BuildContext anchor) =>
          unawaited(showListTargetMenu(anchor, ref, offer: offer, name: name));
      void view() => _openOffer(context, offer, name: name);
      final row = offerEntryRow(
        context,
        offer: offer,
        title: offerProductTitle(offer),
        lines: [?details, ?flag],
        symbol: Categories.getById(category).icon,
        onTap: view,
        onAdd: addFrom,
        addLabel:
            '${offerProductTitle(offer)}, '
            '${context.tr('offer_week_add_swipe')}',
        actions: {
          context.tr('offer_week_add_swipe'): () => addFrom(rowContext),
        },
      );
      return OfferRowActions(
        onAdd: () => addFrom(rowContext),
        onView: view,
        child: row,
      );
    },
  );
}

/// A search term as an item name: "haferflocken" becomes "Haferflocken".
String _asItem(String query) {
  final q = query.trim();
  return q.isEmpty ? q : '${q[0].toUpperCase()}${q.substring(1)}';
}
