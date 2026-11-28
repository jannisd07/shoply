import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/localization/localization_helper.dart';
import 'package:shoply/core/utils/number_parsing.dart';
import 'package:shoply/data/models/calorie_day.dart';
import 'package:shoply/data/models/weight_log_entry.dart';
import 'package:shoply/presentation/screens/calories/widgets/calorie_fields.dart';
import 'package:shoply/presentation/screens/calories/widgets/calorie_format.dart';
import 'package:shoply/presentation/screens/calories/widgets/weight_chart.dart';
import 'package:shoply/presentation/state/nutrition_provider.dart';
import 'package:shoply/presentation/widgets/design/app_button.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/empty_state.dart';
import 'package:shoply/presentation/widgets/design/glass_icon_button.dart';
import 'package:shoply/presentation/widgets/design/glass_toolbar.dart';
import 'package:shoply/presentation/widgets/design/inset_section.dart';
import 'package:shoply/presentation/widgets/design/segmented_control.dart';
import 'package:shoply/presentation/widgets/design/settings_rows.dart';
import 'package:shoply/presentation/widgets/design/skeleton.dart';
import 'package:shoply/presentation/widgets/design/status_row.dart';
import 'package:shoply/presentation/widgets/design/swipe_actions.dart';
import 'package:shoply/presentation/widgets/design/undo_toast.dart';
import 'package:shoply/routes/route_paths.dart';

const double _kTitleGap = AvoSpacing.s; // D2

/// Entries per page ("Mehr anzeigen" loads the next ones).
const int _kPageSize = 30;

/// A weight below or above this is a typo, not a weight.
const double _kMinKg = 30;
const double _kMaxKg = 300;

/// More than this many kg off the last two days asks "Stimmt das?".
const double _kJumpKg = 3;

/// Under this width the 3-month segment reads "3 M.".
const double _kNarrow = 340;

/// What the history shows. The history provider loads 90 days, so "Jahr" and
/// "Alle" would show the same as "3 Monate": they are left out until the
/// provider can load more.
enum _Range {
  month(30),
  threeMonths(90);

  const _Range(this.days);
  final int days;
}

/// S16 "Gewicht" (`/calories/weight`, pushed in the Home tab): the latest
/// weight, how it moved, the curve, and every entry. "+" opens a number field
/// in place (no sheet); "Eintragen" or Return saves the day's weight (queued
/// and written to Health through the diary), the same day replaces it with an
/// undo. Swipe an entry to delete it, with undo.
class WeightTrackingScreen extends ConsumerStatefulWidget {
  const WeightTrackingScreen({super.key});

  @override
  ConsumerState<WeightTrackingScreen> createState() =>
      _WeightTrackingScreenState();
}

class _WeightTrackingScreenState extends ConsumerState<WeightTrackingScreen> {
  final _field = TextEditingController();
  final _focus = FocusNode();
  _Range _range = _Range.threeMonths;
  bool _adding = false;
  bool _saving = false;
  String? _error;
  int _shown = _kPageSize;

  /// What this session wrote on top of what the provider loaded (the write
  /// is queued, the next load may still be the old one). null = deleted.
  final Map<String, double?> _local = {};

  @override
  void dispose() {
    _field.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(RoutePaths.home);
    }
  }

  String get _todayKey => calorieDayKey(ref.read(calorieClockProvider)());

  /// The loaded entries with this session's changes, newest first.
  List<_Weigh> _rows(List<WeightLogEntry> loaded) {
    final byDay = <String, double>{
      for (final e in loaded) calorieDayKey(e.loggedDate): e.weightKg,
    };
    _local.forEach((key, kg) {
      if (kg == null) {
        byDay.remove(key);
      } else {
        byDay[key] = kg;
      }
    });
    final rows = [
      for (final e in byDay.entries)
        _Weigh(e.key, parseCalorieDayKey(e.key), e.value),
    ];
    rows.sort((a, b) => b.key.compareTo(a.key));
    return rows;
  }

  void _openAdd() {
    setState(() {
      _adding = true;
      _error = null;
      _field.clear();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  void _closeAdd() {
    _focus.unfocus();
    setState(() {
      _adding = false;
      _error = null;
      _field.clear();
    });
  }

  /// Writes (or with null deletes) the weight of [key]. It shows at once and
  /// is taken back when the write fails. Works after the screen is gone
  /// (an undo from the toast): then there is no state to update.
  Future<void> _set(
    CalorieDiary diary,
    ProviderContainer container,
    String key,
    double? kg,
  ) async {
    final had = _local.containsKey(key);
    final old = _local[key];
    if (mounted) setState(() => _local[key] = kg);
    try {
      final date = parseCalorieDayKey(key);
      if (kg == null) {
        await diary.deleteWeight(date);
      } else {
        await diary.logWeight(kg, date: date);
      }
      container.invalidate(weightHistoryProvider);
    } catch (e) {
      debugPrint('❌ [CALORIES] Writing the weight failed: $e');
      if (mounted) {
        setState(() {
          if (had) {
            _local[key] = old;
          } else {
            _local.remove(key);
          }
        });
      }
      rethrow;
    }
  }

  /// The undo of the toast: the same write, errors only logged.
  void _undo(
    CalorieDiary diary,
    ProviderContainer container,
    String key,
    double? kg,
  ) {
    unawaited(_set(diary, container, key, kg).catchError((Object _) {}));
  }

  Future<void> _save(List<_Weigh> rows) async {
    if (_saving) return;
    final kg = parseLocaleDouble(_field.text);
    if (kg == null || kg < _kMinKg || kg > _kMaxKg) {
      setState(() => _error = context.tr('cal_weight_range'));
      return;
    }
    final today = _todayKey;
    final before = rows.where((r) => r.key == today).firstOrNull?.kg;
    final diary = ref.read(calorieDiaryProvider);
    final container = ProviderScope.containerOf(context);
    setState(() => _saving = true);
    try {
      await _set(diary, container, today, kg);
      unawaited(AvoHaptics.success());
      if (!mounted) return;
      _closeAdd();
      if (before != null) {
        AvoToast.show(
          context,
          message: context.tr(
            'cal_weight_replaced',
            params: {'old': _kg(before)},
          ),
          actionLabel: context.tr('common_undo'),
          onAction: () => _undo(diary, container, today, before),
        );
      }
    } catch (e) {
      if (mounted) {
        AvoToast.show(context, message: context.tr('cal_write_failed'));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete(_Weigh row) async {
    final diary = ref.read(calorieDiaryProvider);
    final container = ProviderScope.containerOf(context);
    unawaited(AvoHaptics.light());
    try {
      await _set(diary, container, row.key, null);
    } catch (e) {
      if (mounted) {
        AvoToast.show(context, message: context.tr('cal_write_failed'));
      }
      return;
    }
    if (!mounted) return;
    AvoToast.show(
      context,
      message: context.tr('cal_weight_deleted', params: {'kg': _kg(row.kg)}),
      actionLabel: context.tr('common_undo'),
      onAction: () => _undo(diary, container, row.key, row.kg),
    );
  }

  String _kg(double v) => NumberFormat(
    '0.0',
    Localizations.localeOf(context).languageCode,
  ).format(v);

  String _signed(double v) => '${v < 0 ? '−' : '+'}${_kg(v.abs())}';

  String _rangeLabel(_Range r, {bool short = false}) => context.tr(switch (r) {
    _Range.month => 'cal_weight_r_month',
    _Range.threeMonths => short ? 'cal_weight_r_3m_short' : 'cal_weight_r_3m',
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final history = ref.watch(weightHistoryProvider);
    final goal = ref.watch(nutritionGoalProvider).valueOrNull;
    final rows = history.hasValue
        ? _rows(history.requireValue)
        : const <_Weigh>[];

    final Widget body;
    if (history.hasError && !history.hasValue) {
      body = Padding(
        padding: const EdgeInsets.only(top: AvoSpacing.l),
        child: StatusRow(
          kind: StatusKind.sectionError,
          text: context.tr('cal_weight_error'),
          actionLabel: context.tr('retry'),
          onAction: () => ref.invalidate(weightHistoryProvider),
        ),
      );
    } else if (!history.hasValue) {
      body = InsetSection(
        children: [
          SkeletonSection(
            rows: 4,
            withImage: false,
            loadingLabel: context.tr('cal_loading'),
          ),
        ],
      );
    } else {
      body = _content(context, rows, goal?.targetWeightKg);
    }

    return ColoredBox(
      color: colors.background,
      child: Stack(
        children: [
          SingleChildScrollView(
            padding: EdgeInsets.only(
              top:
                  GlassToolbar.topOffset(context) +
                  AvoSizes.toolbarButton +
                  _kTitleGap,
              bottom: ShellInsets.bottom(context),
            ),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AvoSpacing.screen,
                  ),
                  child: Semantics(
                    header: true,
                    child: Text(
                      context.tr('cal_weight_title'),
                      style: context.text(AvoTextStyle.largeTitle),
                    ),
                  ),
                ),
                body,
              ],
            ),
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
              trailing: [
                GlassIconButton(
                  icon: const AvoIcon(AvoIcons.plus),
                  semanticLabel: context.tr('cal_log_weight'),
                  tinted: true,
                  onPressed: history.hasValue ? _openAdd : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _content(BuildContext context, List<_Weigh> rows, double? target) {
    final colors = context.colors;
    final today = ref.read(calorieClockProvider)();
    final inRange = [
      for (final r in rows.reversed)
        if (!r.date.isBefore(
          DateTime(
            today.year,
            today.month,
            today.day,
          ).subtract(Duration(days: _range.days)),
        ))
          r,
    ];
    final latest = rows.firstOrNull;
    final narrow = MediaQuery.sizeOf(context).width < _kNarrow;
    final hasCurve = inRange.length >= 2;

    // Headline: the latest weight, then date, change over the range, target.
    final subParts = <String>[];
    if (latest != null) {
      subParts.add(context.shortDate(latest.date));
      if (hasCurve) {
        subParts.add(
          context.tr(
            'cal_weight_delta',
            params: {
              'delta': _signed(inRange.last.kg - inRange.first.kg),
              'since': context.shortDate(inRange.first.date),
            },
          ),
        );
      }
      if (target != null) {
        subParts.add(context.tr('cal_weight_target_part', params: {'kg': _kg(target)}));
      }
    }

    final typed = _adding ? parseLocaleDouble(_field.text) : null;
    final jump = typed == null ? null : _jump(rows, typed);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (latest != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AvoSpacing.screen,
              AvoSpacing.s,
              AvoSpacing.screen,
              0,
            ),
            child: Semantics(
              container: true,
              label: [
                context.tr(
                  'cal_weight_latest_a11y',
                  params: {'kg': _kg(latest.kg)},
                ),
                ...subParts,
              ].join(', '),
              excludeSemantics: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.end,
                    spacing: AvoSpacing.xs,
                    children: [
                      Text(
                        _kg(latest.kg),
                        style: context.text(AvoTextStyle.numberXL),
                      ),
                      Text(
                        context.tr('cal_weight_unit'),
                        style: context.text(
                          AvoTextStyle.title3,
                          color: colors.secondaryLabel,
                        ),
                      ),
                    ],
                  ),
                  Text(
                    subParts.join(' · '),
                    style: context.text(
                      AvoTextStyle.subhead,
                      color: colors.secondaryLabel,
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (_adding) ...[
          const SizedBox(height: AvoSpacing.l),
          InsetSection(
            header: context.tr('cal_log_weight'),
            children: [
              CalorieFieldRow(
                fieldKey: const ValueKey('cal-weight-field'),
                focusNode: _focus,
                label: context.tr('cal_weight_field'),
                controller: _field,
                unit: context.tr('cal_weight_unit'),
                spokenUnit: context.tr('cal_weight_unit_spoken'),
                placeholder: latest == null ? null : _kg(latest.kg),
                error: _error,
                onChanged: (_) => setState(() => _error = null),
                onSubmitted: (_) => unawaited(_save(rows)),
              ),
              if (jump != null)
                CalorieGroupNote(
                  text: context.tr(
                    jump.diff > 0
                        ? 'cal_weight_check'
                        : 'cal_weight_check_less',
                    params: {
                      'diff': _kg(jump.diff.abs()),
                      'day': DateFormat.EEEE(
                        Localizations.localeOf(context).languageCode,
                      ).format(jump.row.date),
                    },
                  ),
                  color: colors.warning,
                  liveRegion: true,
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AvoSpacing.screen,
              AvoSpacing.m,
              AvoSpacing.screen,
              0,
            ),
            child: Wrap(
              spacing: AvoSpacing.m,
              runSpacing: AvoSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                AppButton.primary(
                  label: context.tr('cal_weight_save'),
                  working: _saving,
                  onPressed: () => unawaited(_save(rows)),
                ),
                AppButton.plain(
                  label: context.tr('cancel'),
                  onPressed: _closeAdd,
                ),
              ],
            ),
          ),
        ],
        if (rows.isEmpty)
          EmptyState(
            title: context.tr('cal_weight_empty'),
            icon: const AvoIcon(AvoIcons.chartBar),
            actionLabel: _adding ? null : context.tr('cal_log_weight'),
            onAction: _adding ? null : _openAdd,
          )
        else ...[
          const SizedBox(height: AvoSpacing.l),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AvoSpacing.screen),
            child: AppSegmentedControl<_Range>(
              semanticLabel: context.tr('cal_weight_title'),
              segments: [
                for (final r in _Range.values)
                  SegmentItem(
                    value: r,
                    label: _rangeLabel(r, short: narrow),
                  ),
              ],
              selected: _range,
              onChanged: (r) => setState(() => _range = r),
            ),
          ),
          InsetSection(
            children: [
              Padding(
                padding: const EdgeInsets.all(AvoSpacing.l),
                child: hasCurve
                    ? Semantics(
                        container: true,
                        image: true,
                        label: _chartLabel(context, inRange, target),
                        child: ExcludeSemantics(
                          child: WeightChart(
                            points: [
                              for (final r in inRange)
                                WeightPoint(r.date, r.kg),
                            ],
                            targetKg: target,
                            targetLabel: target == null
                                ? ''
                                : context.tr(
                                    'cal_weight_target_part',
                                    params: {'kg': _kg(target)},
                                  ),
                            formatKg: _tick,
                            axisText: context.tr(
                              'cal_weight_axis_text',
                              params: {
                                'from': _kg(
                                  inRange.map((r) => r.kg).reduce(math.min),
                                ),
                                'to': _kg(
                                  inRange.map((r) => r.kg).reduce(math.max),
                                ),
                              },
                            ),
                          ),
                        ),
                      )
                    : Text(
                        context.tr(
                          rows.length >= 2
                              ? 'cal_weight_range_few'
                              : 'cal_weight_one',
                        ),
                        style: context.text(
                          AvoTextStyle.subhead,
                          color: colors.secondaryLabel,
                        ),
                      ),
              ),
            ],
          ),
          InsetSection(
            header: context.tr('cal_weight_entries'),
            children: [
              for (final r in rows.take(_shown))
                SwipeActions(
                  key: ValueKey('cal-weight-${r.key}'),
                  trailingActions: [
                    SwipeAction(
                      label: context.tr('delete'),
                      destructive: true,
                      onPressed: () => unawaited(_delete(r)),
                    ),
                  ],
                  child: ValueRow(
                    title: context.tr(
                      'cal_weight_kg',
                      params: {'kg': _kg(r.kg)},
                    ),
                    value: context.shortDate(r.date),
                  ),
                ),
              if (rows.length > _shown)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AvoSpacing.l),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: AppButton.plain(
                      label: context.tr('cal_weight_more'),
                      onPressed: () => setState(() => _shown += _kPageSize),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  /// y tick label: whole kg when the tick is whole.
  String _tick(double v) => v == v.roundToDouble()
      ? NumberFormat(
          '0',
          Localizations.localeOf(context).languageCode,
        ).format(v)
      : _kg(v);

  String _chartLabel(
    BuildContext context,
    List<_Weigh> inRange,
    double? target,
  ) {
    final base = context.tr(
      'cal_weight_chart_a11y',
      params: {
        'range': _rangeLabel(_range),
        'from': _kg(inRange.first.kg),
        'to': _kg(inRange.last.kg),
      },
    );
    if (target == null) return base;
    return '$base ${context.tr('cal_weight_chart_target_a11y', params: {'kg': _kg(target)})}';
  }

  /// The most recent entry of the two days before today that [kg] differs
  /// from by more than [_kJumpKg].
  _Jump? _jump(List<_Weigh> rows, double kg) {
    final today = parseCalorieDayKey(_todayKey);
    for (final r in rows) {
      final days = DateTime.utc(today.year, today.month, today.day)
          .difference(DateTime.utc(r.date.year, r.date.month, r.date.day))
          .inDays;
      if (days < 1 || days > 2) continue;
      final diff = kg - r.kg;
      return diff.abs() > _kJumpKg ? _Jump(r, diff) : null;
    }
    return null;
  }
}

class _Weigh {
  const _Weigh(this.key, this.date, this.kg);

  final String key;
  final DateTime date;
  final double kg;
}

class _Jump {
  const _Jump(this.row, this.diff);

  final _Weigh row;
  final double diff;
}
