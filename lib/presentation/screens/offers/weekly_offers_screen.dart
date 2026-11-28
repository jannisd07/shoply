import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/localization/localization_helper.dart';
import 'package:shoply/data/services/connectivity_service.dart';
import 'package:shoply/presentation/providers/offer_display_prefs_provider.dart';
import 'package:shoply/presentation/providers/region_provider.dart';
import 'package:shoply/presentation/providers/weekly_offers_provider.dart';
import 'package:shoply/presentation/screens/offers/offer_paths.dart';
import 'package:shoply/presentation/screens/offers/region_screen.dart'
    show openAppSettingsProvider, regionText;
import 'package:shoply/presentation/screens/offers/store_menu.dart';
import 'package:shoply/presentation/screens/offers/widgets/offers_page.dart';
import 'package:shoply/presentation/screens/offers/widgets/offers_source_footnote.dart';
import 'package:shoply/presentation/screens/offers/widgets/store_mark.dart';
import 'package:shoply/presentation/screens/offers/widgets/weekly_offer_sections.dart';
import 'package:shoply/presentation/widgets/design/app_button.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/empty_state.dart';
import 'package:shoply/presentation/widgets/design/filter_chip.dart';
import 'package:shoply/presentation/widgets/design/search_field.dart';
import 'package:shoply/presentation/widgets/design/segmented_control.dart';
import 'package:shoply/presentation/widgets/design/skeleton.dart';
import 'package:shoply/presentation/widgets/design/status_row.dart';
import 'package:shoply/presentation/widgets/design/undo_toast.dart';

const double _kMetaChevron = 11; // D2 chevron after the area line

/// A search starts from this many characters (as the search provider).
const int _kMinQuery = 2;

enum _Segment { lists, regulars }

/// "Angebote der Woche" (S10, `/offers`, the root pushed in the Listen tab):
/// what of my things is on offer this week? Two questions, one segment
/// each: "Deine Listen" (the offers of the two lists changed last, at their
/// markets) and "Oft gekauft" (what the person buys often, at the market
/// they buy it at). A search over all markets groups its hits by market,
/// never by price; the market chips only filter, they never compare.
///
/// The area line opens the region; a row opens the offer (S5, "Auf die
/// Liste"), its `plus.circle` puts it on the section's list, or opens "Auf
/// welche Liste?" outside a list. Swipe to the end: "Auf die Liste"; in
/// "Oft gekauft" swipe to the start or the context menu: "Nicht
/// interessiert" (hidden until the offer ends, at most 7 days).
///
/// Typing, a segment or a chip rebuilds only what depends on it (the
/// search text, segment and chip are [ValueNotifier]s, never a `setState`
/// of the page); the bodies are slivers, built as they scroll in.
///
/// Without a real region nothing is asked: "Wo kaufst du ein?" with
/// "Standort verwenden" and "Postleitzahl eingeben". The one figure of the
/// area: Avo thinks along when a search finds nothing. Never Pro.
class WeeklyOffersScreen extends ConsumerStatefulWidget {
  const WeeklyOffersScreen({super.key, this.regulars = false, this.query});

  /// `filter=regulars`: opens on "Oft gekauft".
  final bool regulars;

  /// `q=`: the search, filled in (from Avo).
  final String? query;

  @override
  ConsumerState<WeeklyOffersScreen> createState() => _WeeklyOffersScreenState();
}

class _WeeklyOffersScreenState extends ConsumerState<WeeklyOffersScreen> {
  late final TextEditingController _search = TextEditingController(
    text: widget.query?.trim() ?? '',
  );
  late final ValueNotifier<String> _query = ValueNotifier(_search.text.trim());
  late final ValueNotifier<bool> _searching = ValueNotifier(
    _query.value.length >= _kMinQuery,
  );
  late final ValueNotifier<_Segment> _segment = ValueNotifier(
    widget.regulars ? _Segment.regulars : _Segment.lists,
  );
  final ValueNotifier<String?> _chain = ValueNotifier(null);
  bool _locating = false;
  bool _denied = false;

  @override
  void initState() {
    super.initState();
    _search.addListener(_onSearchText);
  }

  @override
  void dispose() {
    _search
      ..removeListener(_onSearchText)
      ..dispose();
    _query.dispose();
    _searching.dispose();
    _segment.dispose();
    _chain.dispose();
    super.dispose();
  }

  /// Typing, clear and cancel; a moved cursor changes nothing.
  void _onSearchText() {
    final query = _search.text.trim();
    _query.value = query;
    _searching.value = query.length >= _kMinQuery;
  }

  Future<void> _useLocation() async {
    setState(() => _locating = true);
    final controller = ref.read(regionControllerProvider.notifier);
    final result = await controller.locate();
    if (!mounted) return;
    setState(() {
      _locating = false;
      _denied = result.outcome == LocateOutcome.denied;
    });
    final region = result.region;
    if (result.outcome == LocateOutcome.found && region != null) {
      await controller.saveRegion(region);
      if (!mounted) return;
      AvoToast.show(
        context,
        message: context
            .tr(
              'offer_toast_region_set',
              params: {'postcode': region.zip, 'city': region.city ?? ''},
            )
            .trim(),
        actionLabel: context.tr('common_undo'),
        onAction: () => unawaited(controller.remove()),
      );
    } else if (result.outcome != LocateOutcome.denied) {
      // Nothing found: the postcode is the way on. Say why before the
      // screen changes, so it does not look like a wrong tap.
      AvoToast.show(
        context,
        message: context.tr(
          result.outcome == LocateOutcome.abroad
              ? 'offer_location_abroad'
              : 'offer_location_unavailable',
        ),
      );
      unawaited(context.push(storeRegionLocation(from: RegionOrigin.offers)));
    }
  }

  Future<void> _refresh() async {
    final sections = ref.read(weeklyListSectionsProvider).valueOrNull;
    if (sections != null && sections.isNotEmpty) {
      await refreshWeeklyListOffers(ref, sections);
    }
    ref.invalidate(regularOffersProvider);
  }

  void _openRegion() =>
      unawaited(context.push(storeRegionLocation(from: RegionOrigin.offers)));

  @override
  Widget build(BuildContext context) {
    final loaded = ref.watch(regionLoadedProvider);
    final region = ref.watch(regionProvider);
    final title = context.tr('offer_week_title');
    if (!loaded) {
      // The region is read from the device: a few frames at most.
      return OffersPage(
        title: title,
        children: const [
          Padding(
            padding: EdgeInsets.only(top: AvoSpacing.section),
            child: SkeletonSection(),
          ),
        ],
      );
    }
    if (region == null) {
      return OffersPage(title: title, children: [_noArea(context)]);
    }
    return OffersPage(
      title: title,
      onRefresh: _refresh,
      // The body comes as slivers, built as it scrolls in.
      slivers: [
        _WeeklyBody(
          query: _query,
          searching: _searching,
          segment: _segment,
          chain: _chain,
        ),
        const SliverToBoxAdapter(child: OffersSourceFootnote()),
      ],
      children: [
        _areaLine(context, region),
        const SizedBox(height: AvoSpacing.m),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AvoSpacing.screen),
          child: AvoSearchField(
            controller: _search,
            hint: context.tr('offer_week_search'),
          ),
        ),
        _WeeklyControls(
          searching: _searching,
          segment: _segment,
          chain: _chain,
        ),
      ],
    );
  }

  Widget _noArea(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_denied)
          Padding(
            padding: const EdgeInsets.only(top: AvoSpacing.m),
            child: StatusRow(
              kind: StatusKind.permission,
              text: context.tr('offer_location_off'),
              actionLabel: context.tr('settings'),
              onAction: () => unawaited(ref.read(openAppSettingsProvider)()),
            ),
          ),
        EmptyState(
          icon: const AvoIcon(AvoIcons.location),
          title: context.tr('offer_week_no_area_title'),
          message: context.tr('offer_week_no_area_body'),
          actionLabel: _denied || _locating
              ? null
              : context.tr('offer_use_location'),
          onAction: _denied || _locating
              ? null
              : () => unawaited(_useLocation()),
        ),
        Center(
          child: AppButton.plain(
            label: context.tr('offer_enter_postcode'),
            onPressed: _openRegion,
          ),
        ),
      ],
    );
  }

  Widget _areaLine(BuildContext context, Region region) {
    final colors = context.colors;
    final area = regionText(region);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AvoSpacing.screen),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Semantics(
          container: true,
          button: true,
          label: context
              .tr(
                'offer_week_area_a11y',
                params: {'postcode': area, 'city': ''},
              )
              .replaceAll(' ,', ','),
          onTap: _openRegion,
          excludeSemantics: true,
          child: PressableScale(
            onPressed: _openRegion,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: AvoSizes.hitTarget),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      context
                          .tr(
                            'offer_week_area',
                            params: {'postcode': area, 'city': ''},
                          )
                          .trim(),
                      style: context.text(
                        AvoTextStyle.subhead,
                        color: colors.secondaryLabel,
                      ),
                    ),
                  ),
                  const SizedBox(width: AvoSpacing.xs),
                  AvoIcon(
                    AvoIcons.chevronRight,
                    size: MediaQuery.textScalerOf(context).scale(_kMetaChevron),
                    color: colors.secondaryLabel,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Whether "Oft gekauft" is offered: it lives on "Spar-Hinweise auf der
/// Startseite".
bool _tipsOn(WidgetRef ref) => ref.watch(
  offerDisplayPrefsProvider.select(
    (p) => p?.isOn(OfferSurface.homeTips) ?? false,
  ),
);

/// The segment, the market chips and the offline line under the search
/// field. Each part listens only to the notifier it shows.
class _WeeklyControls extends ConsumerWidget {
  const _WeeklyControls({
    required this.searching,
    required this.segment,
    required this.chain,
  });

  final ValueNotifier<bool> searching;
  final ValueNotifier<_Segment> segment;
  final ValueNotifier<String?> chain;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tips = _tipsOn(ref);
    final sections =
        ref.watch(weeklyListSectionsProvider).valueOrNull ?? const [];
    final favorites = ref.watch(favoriteStoresProvider);
    final offline = ref.watch(isOfflineProvider);
    final chips = <String>{
      for (final s in sections) s.chainId,
      ...favorites,
    }.toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (tips)
          ListenableBuilder(
            listenable: Listenable.merge([searching, segment]),
            builder: (context, _) {
              if (searching.value) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.fromLTRB(
                  AvoSpacing.screen,
                  AvoSpacing.m,
                  AvoSpacing.screen,
                  0,
                ),
                child: AppSegmentedControl<_Segment>(
                  segments: [
                    SegmentItem(
                      value: _Segment.lists,
                      label: context.tr('offer_week_seg_lists'),
                    ),
                    SegmentItem(
                      value: _Segment.regulars,
                      label: context.tr('offer_week_seg_regulars'),
                    ),
                  ],
                  selected: segment.value,
                  onChanged: (value) => segment.value = value,
                ),
              );
            },
          ),
        if (chips.isNotEmpty)
          ValueListenableBuilder<String?>(
            valueListenable: chain,
            builder: (context, value, _) => Padding(
              padding: const EdgeInsets.only(top: AvoSpacing.s),
              child: SingleChoiceChipRow<String>(
                choices: [
                  for (final id in chips)
                    ChipChoice(
                      value: id,
                      label: storeNameOf(id),
                      leading: StoreMark.chain(id),
                    ),
                ],
                value: value,
                allowDeselect: true,
                onChanged: (id) => chain.value = id,
              ),
            ),
          ),
        if (offline)
          ValueListenableBuilder<bool>(
            valueListenable: searching,
            builder: (context, on, _) => !on
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(top: AvoSpacing.m),
                    child: StatusRow(
                      kind: StatusKind.offline,
                      text: context.tr('offer_status_offline_search'),
                    ),
                  ),
          ),
      ],
    );
  }
}

/// The body sliver: the search while there is one, else the segment's
/// section. A keystroke rebuilds only the search section.
class _WeeklyBody extends ConsumerWidget {
  const _WeeklyBody({
    required this.query,
    required this.searching,
    required this.segment,
    required this.chain,
  });

  final ValueNotifier<String> query;
  final ValueNotifier<bool> searching;
  final ValueNotifier<_Segment> segment;
  final ValueNotifier<String?> chain;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tips = _tipsOn(ref);
    final sections =
        ref.watch(weeklyListSectionsProvider).valueOrNull ?? const [];
    final favorites = ref.watch(favoriteStoresProvider);
    final offline = ref.watch(isOfflineProvider);
    final listMarkets = [for (final s in sections) s.chainId];
    return ListenableBuilder(
      listenable: Listenable.merge([searching, segment, chain]),
      builder: (context, _) {
        if (searching.value) {
          return ValueListenableBuilder<String>(
            valueListenable: query,
            builder: (context, q, _) => WeeklySearchSection(
              query: q,
              chain: chain.value,
              listMarkets: listMarkets,
              favorites: favorites,
            ),
          );
        }
        if (tips && segment.value == _Segment.regulars) {
          return WeeklyRegularsSection(chain: chain.value);
        }
        return WeeklyListsSection(chain: chain.value, offline: offline);
      },
    );
  }
}
