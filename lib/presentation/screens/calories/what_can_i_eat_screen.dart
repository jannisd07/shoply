import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/localization/localization_helper.dart';
import 'package:shoply/data/services/calorie_recipe_nudge_service.dart';
import 'package:shoply/data/services/connectivity_service.dart';
import 'package:shoply/presentation/screens/calories/widgets/calorie_format.dart';
import 'package:shoply/presentation/state/calorie_diary_provider.dart';
import 'package:shoply/presentation/state/nutrition_provider.dart';
import 'package:shoply/presentation/widgets/design/app_button.dart';
import 'package:shoply/presentation/widgets/design/avo_figure.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/empty_state.dart';
import 'package:shoply/presentation/widgets/design/filter_chip.dart';
import 'package:shoply/presentation/widgets/design/glass_icon_button.dart';
import 'package:shoply/presentation/widgets/design/glass_toolbar.dart';
import 'package:shoply/presentation/widgets/design/inset_section.dart';
import 'package:shoply/presentation/widgets/design/item_row.dart';
import 'package:shoply/presentation/widgets/design/skeleton.dart';
import 'package:shoply/presentation/widgets/design/status_row.dart';
import 'package:shoply/routes/route_paths.dart';

const double _kTitleGap = AvoSpacing.s; // D2
const double _kThumb = 56; // D2 S21 recipe row image
const double _kListGlyph = 13; // D2 S21 `checklist` 13
const double _kRowGap = AvoSpacing.m; // D2

/// A recipe at most this many kcal passes "Bis 400 kcal".
const int _kLightKcal = 400;

/// A recipe at most this many minutes passes "Schnell".
const int _kQuickMinutes = 30;

enum _Filter { light, quick, myList }

/// S21 "Ideen für heute" (`/calories/ideas`, pushed in the Home tab): the
/// recipes that still fit today's calorie budget, ranked by
/// [CalorieRecipeNudgeService] (no AI). Filters narrow the list in place
/// (all chosen ones must match); a tap opens the recipe above this screen.
class WhatCanIEatScreen extends ConsumerStatefulWidget {
  const WhatCanIEatScreen({super.key});

  @override
  ConsumerState<WhatCanIEatScreen> createState() => _WhatCanIEatScreenState();
}

class _WhatCanIEatScreenState extends ConsumerState<WhatCanIEatScreen> {
  final Set<_Filter> _filters = {};

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(RoutePaths.home);
    }
  }

  /// The recipes the open list was built from, for the count announcement.
  List<RecipeSuggestion> _all = const [];

  void _toggle(_Filter filter, bool on) {
    AvoHaptics.selection();
    setState(() => on ? _filters.add(filter) : _filters.remove(filter));
    _announceCount();
  }

  void _reset() {
    AvoHaptics.selection();
    setState(_filters.clear);
    _announceCount();
  }

  /// Says the new number of recipes after the list changed (also 0).
  void _announceCount() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final n = _all.where(_passes).length;
      final text = context.tr(
        n == 1 ? 'cal_recipes_count_one' : 'cal_recipes_count_other',
        params: {'n': '$n'},
      );
      SemanticsService.sendAnnouncement(View.of(context), text, Directionality.of(context));
    });
  }

  bool _passes(RecipeSuggestion s) {
    final calories = s.recipe.nutrition?.calories;
    return (!_filters.contains(_Filter.light) || (calories != null && calories <= _kLightKcal)) &&
        (!_filters.contains(_Filter.quick) || s.recipe.totalTimeMinutes <= _kQuickMinutes) &&
        (!_filters.contains(_Filter.myList) || s.usesListItems);
  }

  Future<void> _refresh(String today, int? bucket) async {
    ref.invalidate(nutritionGoalProvider);
    if (bucket != null) ref.invalidate(calorieIdeasProvider(bucket));
    await ref.read(calorieDayProvider(today).notifier).refresh();
  }

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(calorieTodayKeyProvider);
    final goal = ref.watch(calorieGoalStateProvider);
    final dayState = ref.watch(calorieDayProvider(today));
    final offline = ref.watch(isOfflineProvider);
    final goalKcal = goal.kcal;
    final day = dayState.day;
    final remaining = goalKcal == null || day == null ? null : goalKcal - day.totals.calories;
    final bucket =
        remaining != null && remaining >= CalorieRecipeNudgeService.minRemainingCalories
            ? calorieIdeasBucket(remaining)
            : null;

    final body = <Widget>[];
    String? subtitle;
    if (goal.status == CalorieGoalStatus.none) {
      body.add(_NoGoal(onSetGoal: () => context.push('${RoutePaths.caloriesGoalsSetup}?from=empty')));
    } else if ((day == null && dayState.error != null) || goal.status == CalorieGoalStatus.error) {
      body.add(_message(
        StatusKind.sectionError,
        'calories_log_error',
        onRetry: () => _refresh(today, bucket),
      ));
    } else if (remaining == null || goal.status == CalorieGoalStatus.loading) {
      body.add(_skeleton());
    } else if (remaining < 0) {
      body.add(EmptyState(
        icon: const AvoIcon(AvoIcons.forkKnife),
        title: context.tr('what_can_i_eat_over_title', params: {'kcal': context.kcal(-remaining)}),
        message: context.tr('what_can_i_eat_over_body', params: {'goal': context.kcal(goalKcal!)}),
      ));
    } else {
      subtitle = context.tr('what_can_i_eat_sub', params: {
        'kcal': context.kcal(remaining),
        'meal': context.mealName(mealForTime(ref.read(calorieClockProvider)())),
      });
      if (offline) {
        body.add(StatusRow(kind: StatusKind.offline, text: context.tr('what_can_i_eat_offline')));
      }
      if (bucket == null) {
        body.add(EmptyState(
          icon: const AvoIcon(AvoIcons.forkKnife),
          title: context.tr('what_can_i_eat_low_title', params: {'kcal': context.kcal(remaining)}),
          message: context.tr('what_can_i_eat_low_body'),
          actionLabel: context.tr('what_can_i_eat_all_recipes'),
          onAction: () => context.go(RoutePaths.recipes),
        ));
      } else {
        body.addAll(_ideas(context, remaining, bucket));
      }
    }

    return ColoredBox(
      color: context.colors.background,
      child: Stack(
        children: [
          CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
            slivers: [
              CupertinoSliverRefreshControl(onRefresh: () => _refresh(today, bucket)),
              SliverPadding(
                padding: EdgeInsets.only(
                  top: GlassToolbar.topOffset(context) + AvoSizes.toolbarButton + _kTitleGap,
                  bottom: ShellInsets.bottom(context),
                ),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: AvoSpacing.screen),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Semantics(
                              header: true,
                              child: Text(
                                context.tr('what_can_i_eat_title'),
                                style: context.text(AvoTextStyle.largeTitle),
                              ),
                            ),
                            if (subtitle != null)
                              Text(
                                subtitle,
                                style: context.text(AvoTextStyle.subhead, color: context.colors.secondaryLabel),
                              ),
                          ],
                        ),
                      ),
                      ...body,
                    ],
                  ),
                ),
              ),
            ],
          ),
          const Positioned(top: 0, left: 0, right: 0, child: ScrollEdgeFade()),
          Positioned(
            top: GlassToolbar.topOffset(context),
            left: 0,
            right: 0,
            child: GlassToolbar(
              leading: GlassIconButton(
                icon: const AvoIcon(AvoIcons.chevronBack),
                semanticLabel: context.tr('back'),
                onPressed: _back,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _skeleton() => Padding(
        padding: const EdgeInsets.only(top: AvoSpacing.l),
        child: InsetSection(
          children: [SkeletonSection(rows: 4, loadingLabel: context.tr('cal_loading'))],
        ),
      );

  Widget _message(StatusKind kind, String key, {VoidCallback? onRetry}) => Padding(
        padding: const EdgeInsets.only(top: AvoSpacing.l),
        child: StatusRow(
          kind: kind,
          text: context.tr(key),
          actionLabel: onRetry == null ? null : context.tr('retry'),
          onAction: onRetry,
        ),
      );

  /// Filters and the list for [bucket] kcal (the budget rounded down to 50).
  List<Widget> _ideas(BuildContext context, int remaining, int bucket) {
    final ideas = ref.watch(calorieIdeasProvider(bucket));
    final all = ideas.valueOrNull;
    if (all == null) {
      if (ideas.hasError) {
        return [
          _message(
            StatusKind.sectionError,
            'what_can_i_eat_error',
            onRetry: () => ref.invalidate(calorieIdeasProvider(bucket)),
          ),
        ];
      }
      return [_skeleton()];
    }
    if (all.isEmpty) {
      return [
        EmptyState(
          pose: AvoPose.thinking,
          title: context.tr('what_can_i_eat_none', params: {'kcal': context.kcal(remaining)}),
          actionLabel: context.tr('what_can_i_eat_discover'),
          onAction: () => context.go(RoutePaths.recipes),
        ),
      ];
    }
    _all = all;
    final shown = [for (final s in all) if (_passes(s)) s];
    return [
      _FilterRow(
        filters: _filters,
        onToggle: _toggle,
        onReset: _reset,
      ),
      if (shown.isEmpty)
        EmptyState(
          icon: const AvoIcon(AvoIcons.forkKnife),
          title: context.tr('what_can_i_eat_filter_empty'),
          actionLabel: context.tr('what_can_i_eat_reset'),
          onAction: _reset,
        )
      else
        InsetSection(
          separatorIndent: AvoSpacing.l,
          children: [for (final s in shown) _RecipeRow(suggestion: s)],
        ),
    ];
  }
}

/// S0-style prompt: no goal, no budget.
class _NoGoal extends StatelessWidget {
  const _NoGoal({required this.onSetGoal});

  final VoidCallback onSetGoal;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        EmptyState(
          icon: const AvoIcon(AvoIcons.forkKnife),
          title: context.tr('what_can_i_eat_no_goal'),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AvoSpacing.screen),
          child: AppButton.primary(label: context.tr('cal_set_goal'), expand: true, onPressed: onSetGoal),
        ),
      ],
    );
  }
}

/// "Bis 400 kcal", "Schnell", "Mit meiner Liste" and "Zurücksetzen". One
/// scrolling row; from AX1 on the chips wrap onto several lines instead.
class _FilterRow extends StatelessWidget {
  const _FilterRow({required this.filters, required this.onToggle, required this.onReset});

  final Set<_Filter> filters;
  final void Function(_Filter filter, bool on) onToggle;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final chips = [
      for (final f in _Filter.values)
        AppFilterChip(
          label: context.tr(switch (f) {
            _Filter.light => 'what_can_i_eat_chip_light',
            _Filter.quick => 'what_can_i_eat_chip_quick',
            _Filter.myList => 'what_can_i_eat_chip_list',
          }),
          selected: filters.contains(f),
          onSelected: (on) => onToggle(f, on),
        ),
      if (filters.isNotEmpty)
        AppButton.plain(label: context.tr('what_can_i_eat_reset'), onPressed: onReset),
    ];
    const pad = EdgeInsets.symmetric(horizontal: AvoSpacing.screen, vertical: AvoSpacing.s);
    if (context.isAccessibilityText) {
      return Padding(
        padding: pad,
        child: Wrap(spacing: AvoSpacing.s, runSpacing: AvoSpacing.xs, children: chips),
      );
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: pad,
      child: Row(
        children: [
          for (final c in chips) ...[c, const SizedBox(width: AvoSpacing.s)],
        ],
      ),
    );
  }
}

/// One recipe: picture, name (2 lines), "520 kcal · 35 Min" and, when it
/// uses things already on the lists, how many.
class _RecipeRow extends StatelessWidget {
  const _RecipeRow({required this.suggestion});

  final RecipeSuggestion suggestion;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final recipe = suggestion.recipe;
    final calories = recipe.nutrition?.calories;
    final onList = suggestion.matchedListItems.length;
    final meta = calories == null
        ? null
        : context.tr('what_can_i_eat_meta', params: {
            'kcal': context.kcal(calories),
            'min': '${recipe.totalTimeMinutes}',
          });
    final listLine = onList == 0
        ? null
        : context.tr(onList == 1 ? 'what_can_i_eat_on_list_one' : 'what_can_i_eat_on_list_other',
            params: {'n': '$onList'});
    final spoken = [
      recipe.name,
      if (calories != null)
        context.tr('cal_kcal_value', params: {'kcal': context.kcal(calories)}),
      if (calories != null) context.tr('what_can_i_eat_minutes_spoken', params: {'min': '${recipe.totalTimeMinutes}'}),
      if (listLine != null) listLine,
    ].join(', ');
    void open() {
      AvoHaptics.light();
      // The root route above the tabs: Back lands here, and the recipe we
      // already have opens without loading it again (works offline).
      context.push('/recipe/${recipe.id}', extra: recipe);
    }

    final picture = recipe.imageUrl.isEmpty
        ? const ItemThumb(radius: AvoRadii.imageSmall)
        : ItemThumb(image: CachedNetworkImageProvider(recipe.imageUrl), radius: AvoRadii.imageSmall);

    return Semantics(
      container: true,
      button: true,
      label: spoken,
      onTap: open,
      excludeSemantics: true,
      child: PressableScale(
        onPressed: open,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: _kThumb + 2 * _kRowGap),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AvoSpacing.l, vertical: _kRowGap),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (!context.isAccessibilityText) ...[
                  SizedBox.square(dimension: _kThumb, child: picture),
                  const SizedBox(width: _kRowGap),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        recipe.name,
                        maxLines: context.isAccessibilityText ? null : 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.text(AvoTextStyle.headline),
                      ),
                      if (meta != null)
                        Text(meta, style: context.text(AvoTextStyle.subhead, color: colors.secondaryLabel)),
                      if (listLine != null)
                        Padding(
                          padding: const EdgeInsets.only(top: AvoSpacing.xxs),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(top: AvoSpacing.xxs),
                                child: AvoIcon(AvoIcons.checklist, size: _kListGlyph, color: colors.tint),
                              ),
                              const SizedBox(width: AvoSpacing.xs),
                              Expanded(
                                child: Text(
                                  listLine,
                                  style: context.text(AvoTextStyle.footnote, color: colors.tint),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: AvoSpacing.s),
                AvoIcon(AvoIcons.chevronRight, color: colors.tertiaryLabel),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
