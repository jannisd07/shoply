import 'package:flutter/cupertino.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import 'package:intl/intl.dart';

import 'package:shoply/core/constants/app_brand.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/localization/localization_helper.dart';
import 'package:shoply/data/services/subscription_service.dart';
import 'package:shoply/presentation/widgets/design/app_button.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/glass_icon_button.dart';
import 'package:shoply/presentation/widgets/design/glass_toolbar.dart';
import 'package:shoply/presentation/widgets/design/inset_section.dart';
import 'package:shoply/presentation/widgets/design/pro_gate.dart';
import 'package:shoply/presentation/widgets/design/select_circle.dart';
import 'package:shoply/presentation/widgets/design/status_row.dart';

/// What went wrong on the paywall (Konzept 18 §8.5).
enum PaywallProblem {
  /// The products could not be loaded.
  store,

  /// No connection.
  offline,

  /// StoreKit reported an error for the purchase.
  purchase,

  /// Restoring failed.
  restore,
}

/// The two plans of Avo Pro.
enum PaywallPlan { yearly, monthly }

/// Everything the paywall shows, without StoreKit (Konzept 18 §8).
@immutable
class PaywallData {
  /// Creates the state.
  const PaywallData({
    this.feature,
    this.plan = PaywallPlan.yearly,
    this.yearlyPrice,
    this.yearlyPerMonth,
    this.monthlyPrice,
    this.savingPercent,
    this.pricesCached = false,
    this.loading = false,
    this.trial,
    this.trialUsed = false,
    this.problem,
    this.purchasing = false,
    this.restoring = false,
    this.pending = false,
    this.active = false,
    this.activeStatus,
    this.today,
  });

  /// The feature that opened the paywall; its row comes first, highlighted.
  final ProFeatureInfo? feature;

  /// The chosen plan (yearly by default).
  final PaywallPlan plan;

  /// Localised store prices; null while unknown ("…").
  final String? yearlyPrice;
  final String? yearlyPerMonth;
  final String? monthlyPrice;

  /// "16 % günstiger", rounded down; null when a price is missing.
  final int? savingPercent;

  /// The prices come from the last opening; StoreKit has not answered yet,
  /// so the main action waits (same label, disabled).
  final bool pricesCached;

  /// StoreKit has not answered yet (no error before its answer or its
  /// timeout): the main action shows its working state.
  final bool loading;

  /// The free trial StoreKit offers for the chosen [plan] and this Apple ID
  /// still gets; null without one (then nothing promises a trial).
  final ProTrialOffer? trial;

  /// The account already had its trial.
  final bool trialUsed;

  /// The problem to show above the plans, if any.
  final PaywallProblem? problem;

  /// A purchase sheet is open: the main action and the plans wait, closing
  /// stays possible.
  final bool purchasing;

  /// "Käufe wiederherstellen" is running.
  final bool restoring;

  /// Ask to Buy waits for approval.
  final bool pending;

  /// The person has Avo Pro: status and "Abo verwalten" instead of plans.
  final bool active;

  /// The status line in [active] ("Testphase bis Sa., 21. Nov.").
  final String? activeStatus;

  /// The day the trial timeline counts from; null is today.
  final DateTime? today;

  /// Whether the main action can start a purchase.
  bool get canBuy =>
      !purchasing &&
      !loading &&
      !pending &&
      !pricesCached &&
      problem != PaywallProblem.offline &&
      (plan == PaywallPlan.yearly ? yearlyPrice : monthlyPrice) != null;

  /// Whether "Käufe wiederherstellen" can start (it needs the App Store).
  bool get canRestore =>
      !purchasing && !restoring && problem != PaywallProblem.offline;

  /// A trial runs with the purchase.
  bool get withTrial => trial != null && !trialUsed;

  /// Copy with other values.
  PaywallData copyWith({
    PaywallPlan? plan,
    PaywallProblem? problem,
    bool clearProblem = false,
    bool? purchasing,
    bool? restoring,
  }) => PaywallData(
    feature: feature,
    plan: plan ?? this.plan,
    yearlyPrice: yearlyPrice,
    yearlyPerMonth: yearlyPerMonth,
    monthlyPrice: monthlyPrice,
    savingPercent: savingPercent,
    pricesCached: pricesCached,
    loading: loading,
    trial: trial,
    trialUsed: trialUsed,
    problem: clearProblem ? null : (problem ?? this.problem),
    purchasing: purchasing ?? this.purchasing,
    restoring: restoring ?? this.restoring,
    pending: pending,
    active: active,
    activeStatus: activeStatus,
    today: today,
  );
}

/// The callbacks of [PaywallView].
@immutable
class PaywallActions {
  /// Creates the callbacks.
  const PaywallActions({
    required this.onClose,
    required this.onPlan,
    required this.onBuy,
    required this.onRestore,
    required this.onRetry,
    required this.onTerms,
    required this.onPrivacy,
    required this.onManage,
  });

  final VoidCallback onClose;
  final ValueChanged<PaywallPlan> onPlan;
  final VoidCallback onBuy;
  final VoidCallback onRestore;
  final VoidCallback onRetry;
  final VoidCallback onTerms;
  final VoidCallback onPrivacy;
  final VoidCallback onManage;
}

/// The Avo Pro paywall as a full screen (Konzept 18 §8): close, title,
/// benefits, plans, trial timeline, a floating action bar with the legal
/// links. Never a sheet, never a countdown, no mascot.
///
/// The close button sits in a [GlassToolbar] over a [ScrollEdgeFade]; the
/// title moves into the toolbar once it scrolls under it. The action bar
/// floats over the content with a fade above it (the content scrolls
/// beneath and ends above it); from AX1 on it is part of the content.
class PaywallView extends StatefulWidget {
  /// Creates the paywall for [data].
  const PaywallView({super.key, required this.data, required this.actions});

  final PaywallData data;
  final PaywallActions actions;

  /// The action bar stops floating from this text scale on (AX1): it would
  /// take more than a quarter of the screen (Konzept 18 §8.10).
  static const double _pinnedMaxScale = 1.6;

  @override
  State<PaywallView> createState() => _PaywallViewState();
}

class _PaywallViewState extends State<PaywallView> {
  final ValueNotifier<bool> _titleInBar = ValueNotifier(false);
  final ValueNotifier<double> _barHeight = ValueNotifier(0);

  @override
  void dispose() {
    _titleInBar.dispose();
    _barHeight.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0) return false;
    // The large title has scrolled under the toolbar.
    final threshold =
        AvoSpacing.s + context.typography.lineHeightOf(AvoTextStyle.largeTitle);
    _titleInBar.value = n.metrics.pixels > threshold;
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final actions = widget.actions;
    final colors = context.colors;
    final scale = MediaQuery.textScalerOf(context).scale(17) / 17;
    final pinned = scale < PaywallView._pinnedMaxScale;
    final bar = _ActionBar(data: data, actions: actions, floating: pinned);
    final title = data.active
        ? _proText(context, 'pro_active_title')
        : AppBrand.proName;

    final content = <Widget>[
      SizedBox(
        height:
            GlassToolbar.topOffset(context) +
            AvoSizes.toolbarButton +
            AvoSpacing.s,
      ),
      _Header(data: data, title: title),
      const SizedBox(height: AvoSpacing.section),
      _Benefits(data: data),
      if (!data.active) ...[
        if (data.problem != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AvoSpacing.screen,
              AvoSpacing.section,
              AvoSpacing.screen,
              0,
            ),
            child: _Problem(data: data, onRetry: actions.onRetry),
          ),
        const SizedBox(height: AvoSpacing.section),
        _Plans(data: data, onPlan: actions.onPlan),
        const SizedBox(height: AvoSpacing.section),
        _Trial(data: data),
      ],
      if (pinned)
        // The end of the content clears the floating bar.
        ValueListenableBuilder<double>(
          valueListenable: _barHeight,
          builder: (context, height, _) =>
              SizedBox(height: height + AvoSpacing.section),
        )
      else ...[
        const SizedBox(height: AvoSpacing.section),
        bar,
        const SizedBox(height: AvoSpacing.section),
      ],
    ];

    return ColoredBox(
      color: colors.background,
      child: Stack(
        children: [
          Positioned.fill(
            child: NotificationListener<ScrollNotification>(
              onNotification: _onScroll,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: content,
                ),
              ),
            ),
          ),
          const Positioned(top: 0, left: 0, right: 0, child: ScrollEdgeFade()),
          Positioned(
            top: GlassToolbar.topOffset(context),
            left: 0,
            right: 0,
            child: ValueListenableBuilder<bool>(
              valueListenable: _titleInBar,
              builder: (context, inBar, _) => GlassToolbar(
                leading: GlassIconButton(
                  icon: const AvoIcon(AvoIcons.xmark),
                  semanticLabel: context.tr('pro_close'),
                  // Free during a purchase: StoreKit finishes it anyway.
                  onPressed: actions.onClose,
                ),
                title: inBar ? title : null,
              ),
            ),
          ),
          if (pinned)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _SizeReporter(
                onHeight: (h) => _barHeight.value = h,
                child: _FloatingBar(child: bar),
              ),
            ),
        ],
      ),
    );
  }
}

/// Height of the fade above the floating action bar. // D2 (as the 24 pt
/// fade under the toolbar)
const double _barFade = 24;

/// The floating action bar: the screen background behind it and a fade
/// above it, so the content scrolling beneath stays out of the way of the
/// glass button and the small print.
class _FloatingBar extends StatelessWidget {
  const _FloatingBar({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final base = context.colors.background;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: 0,
          right: 0,
          top: -_barFade,
          height: _barFade,
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [base, base.withValues(alpha: 0)],
                  ),
                ),
              ),
            ),
          ),
        ),
        ColoredBox(color: base, child: child),
      ],
    );
  }
}

/// Reports its child's height after layout (the floating bar grows with
/// the text size), so the content can end above it.
class _SizeReporter extends SingleChildRenderObjectWidget {
  const _SizeReporter({required this.onHeight, required super.child});

  final ValueChanged<double> onHeight;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSizeReporter(onHeight);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSizeReporter renderObject,
  ) {
    renderObject.onHeight = onHeight;
  }
}

class _RenderSizeReporter extends RenderProxyBox {
  _RenderSizeReporter(this.onHeight);

  ValueChanged<double> onHeight;
  double? _reported;

  @override
  void performLayout() {
    super.performLayout();
    final height = size.height;
    if (height == _reported) return;
    _reported = height;
    // Not during layout: the listener rebuilds the scroll content.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (attached) onHeight(height);
    });
  }
}

String _proText(BuildContext context, String key, [Map<String, String>? p]) =>
    context.tr(key, params: {'pro': AppBrand.proName, ...?p});

class _Header extends StatelessWidget {
  const _Header({required this.data, required this.title});

  final PaywallData data;
  final String title;

  @override
  Widget build(BuildContext context) {
    final status = data.activeStatus;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AvoSpacing.screen),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(title, style: context.text(AvoTextStyle.largeTitle)),
          ),
          const SizedBox(height: AvoSpacing.xs),
          Text(
            data.active && status != null ? status : context.tr('pro_tagline'),
            style: context.text(AvoTextStyle.body),
          ),
        ],
      ),
    );
  }
}

class _Benefits extends StatelessWidget {
  const _Benefits({required this.data});

  final PaywallData data;

  @override
  Widget build(BuildContext context) {
    final lead = data.active ? null : data.feature;
    final rows = [
      if (lead != null) lead,
      for (final f in ProFeatures.all)
        if (f.id != lead?.id) f,
    ];
    return InsetSection(
      children: [
        for (final f in rows) _BenefitRow(info: f, highlighted: f == lead),
      ],
    );
  }
}

/// Benefit symbol size. // D2 (22 pt symbols in the D2 list rows)
const double _benefitIcon = 22;

class _BenefitRow extends StatelessWidget {
  const _BenefitRow({required this.info, required this.highlighted});

  final ProFeatureInfo info;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final next = highlighted ? info.continueKey : null;
    return MergeSemantics(
      child: Container(
        color: highlighted ? colors.tintFill : null,
        padding: const EdgeInsets.symmetric(
          horizontal: AvoSpacing.l,
          vertical: AvoSpacing.m,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: AvoIcon(info.icon, size: _benefitIcon, color: colors.tint),
            ),
            const SizedBox(width: AvoSpacing.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.tr(info.titleKey),
                    style: context.text(AvoTextStyle.headline),
                  ),
                  const SizedBox(height: AvoSpacing.xxs),
                  Text(
                    context.tr(info.bodyKey),
                    style: context.text(
                      AvoTextStyle.subhead,
                      color: colors.secondaryLabel,
                    ),
                  ),
                  if (next != null) ...[
                    const SizedBox(height: AvoSpacing.xs),
                    Text(
                      context.tr(next),
                      style: context.text(AvoTextStyle.subhead),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Problem extends StatelessWidget {
  const _Problem({required this.data, required this.onRetry});

  final PaywallData data;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final (kind, key, retry) = switch (data.problem!) {
      PaywallProblem.store => (
        StatusKind.sectionError,
        'pro_error_store',
        true,
      ),
      PaywallProblem.offline => (
        StatusKind.offline,
        'pro_error_offline',
        false,
      ),
      PaywallProblem.purchase => (
        StatusKind.failed,
        'pro_error_purchase',
        true,
      ),
      PaywallProblem.restore => (StatusKind.failed, 'pro_restore_failed', true),
    };
    return StatusRow(
      kind: kind,
      text: context.tr(key),
      actionLabel: retry ? context.tr('pro_retry') : null,
      onAction: retry ? onRetry : null,
    );
  }
}

class _Plans extends StatelessWidget {
  const _Plans({required this.data, required this.onPlan});

  final PaywallData data;
  final ValueChanged<PaywallPlan> onPlan;

  @override
  Widget build(BuildContext context) {
    final loading = context.tr('pro_price_loading');
    final yearly = data.yearlyPrice;
    final perMonth = data.yearlyPerMonth;
    final monthly = data.monthlyPrice;
    final saving = data.savingPercent;
    final enabled = !data.purchasing;
    return InsetSection(
      header: context.tr('pro_plans_header'),
      children: [
        _PlanRow(
          title: context.tr('pro_plan_yearly'),
          price: yearly == null || perMonth == null
              ? loading
              : context.tr(
                  'pro_plan_yearly_price',
                  params: {'price': yearly, 'monthly': perMonth},
                ),
          saving: saving == null
              ? null
              : context.tr('pro_plan_saving', params: {'percent': '$saving'}),
          selected: data.plan == PaywallPlan.yearly,
          onTap: enabled ? () => onPlan(PaywallPlan.yearly) : null,
        ),
        _PlanRow(
          title: context.tr('pro_plan_monthly'),
          price: monthly == null
              ? loading
              : context.tr(
                  'pro_plan_monthly_price',
                  params: {'price': monthly},
                ),
          selected: data.plan == PaywallPlan.monthly,
          onTap: enabled ? () => onPlan(PaywallPlan.monthly) : null,
        ),
      ],
    );
  }
}

/// A plan row: the whole row chooses the plan. It highlights the moment a
/// finger goes down and springs back on release (like the settings rows).
class _PlanRow extends StatefulWidget {
  const _PlanRow({
    required this.title,
    required this.price,
    required this.selected,
    required this.onTap,
    this.saving,
  });

  final String title;
  final String price;
  final String? saving;
  final bool selected;
  final VoidCallback? onTap;

  @override
  State<_PlanRow> createState() => _PlanRowState();
}

class _PlanRowState extends State<_PlanRow>
    with SingleTickerProviderStateMixin {
  /// 0 = resting, 1 = fully highlighted.
  late final AnimationController _highlight;

  @override
  void initState() {
    super.initState();
    _highlight = AnimationController.unbounded(vsync: this);
  }

  void _press() {
    _highlight
      ..stop()
      ..value = 1;
  }

  void _release() {
    if (context.reduceMotion) {
      _highlight.animateTo(
        0,
        duration: AvoMotion.fadeReduced,
        curve: Curves.easeOut,
      );
      return;
    }
    _highlight.animateWith(
      SpringSimulation(
        AvoMotion.quick,
        _highlight.value,
        0,
        _highlight.velocity,
      ),
    );
  }

  @override
  void dispose() {
    _highlight.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final badge = widget.saving;
    final onTap = widget.onTap;
    final fill = colors.fillStrong;
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AvoSizes.hitTarget),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AvoSpacing.l,
          vertical: AvoSpacing.m,
        ),
        child: Row(
          children: [
            ExcludeSemantics(
              child: SelectCircle(
                selected: widget.selected,
                onChanged: onTap == null ? null : (_) => onTap(),
                semanticLabel: widget.title,
              ),
            ),
            const SizedBox(width: AvoSpacing.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.title,
                    style: context.text(AvoTextStyle.headline),
                  ),
                  const SizedBox(height: AvoSpacing.xxs),
                  Text(
                    widget.price,
                    style: context.text(
                      AvoTextStyle.subhead,
                      color: colors.secondaryLabel,
                      tabular: true,
                    ),
                  ),
                  if (badge != null) ...[
                    const SizedBox(height: AvoSpacing.xs),
                    _SavingCapsule(text: badge),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return Semantics(
      inMutuallyExclusiveGroup: true,
      selected: widget.selected,
      button: true,
      enabled: onTap != null,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTapDown: onTap == null ? null : (_) => _press(),
        onTapUp: onTap == null ? null : (_) => _release(),
        onTapCancel: onTap == null ? null : _release,
        onTap: onTap,
        child: AnimatedBuilder(
          animation: _highlight,
          builder: (context, child) {
            final t = _highlight.value.clamp(0.0, 1.0);
            return ColoredBox(
              color: fill.withValues(alpha: fill.a * t),
              child: child,
            );
          },
          child: row,
        ),
      ),
    );
  }
}

class _SavingCapsule extends StatelessWidget {
  const _SavingCapsule({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: colors.tintFill,
        shape: const StadiumBorder(),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AvoSpacing.s,
          vertical: AvoSpacing.xxs,
        ),
        child: Text(
          text,
          style: context.text(
            AvoTextStyle.caption2,
            color: colors.tint,
            weight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _Trial extends StatelessWidget {
  const _Trial({required this.data});

  final PaywallData data;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    if (data.trialUsed) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: AvoSpacing.screen),
        child: Text(
          context.tr('pro_trial_used'),
          style: context.text(
            AvoTextStyle.subhead,
            color: colors.secondaryLabel,
          ),
        ),
      );
    }
    final trial = data.trial;
    if (trial == null) return const SizedBox.shrink();
    final locale = Localizations.localeOf(context).toLanguageTag();
    final day = DateFormat.MMMEd(locale);
    final today = data.today ?? DateTime.now();
    final start = trial.endFrom(DateTime(today.year, today.month, today.day));
    final yearly = data.plan == PaywallPlan.yearly;
    final price =
        (yearly ? data.yearlyPrice : data.monthlyPrice) ??
        context.tr('pro_price_loading');
    // No "Erinnerung per Mitteilung" step until the reminder is really
    // scheduled (Konzept 18 §8.7.6): a promise on the paywall must hold.
    final steps = [
      context.tr('pro_trial_today'),
      context.tr(
        yearly ? 'pro_trial_start_yearly' : 'pro_trial_start_monthly',
        params: {'date': day.format(start), 'price': price},
      ),
    ];
    return InsetSection(
      header: context.tr('pro_trial_header'),
      children: [
        for (var i = 0; i < steps.length; i++)
          _TrialStep(text: steps[i], first: i == 0),
      ],
    );
  }
}

class _TrialStep extends StatelessWidget {
  const _TrialStep({required this.text, required this.first});

  final String text;
  final bool first;

  /// Dot of the timeline. // D2
  static const double _dot = 10;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AvoSpacing.l,
        vertical: AvoSpacing.m,
      ),
      child: Row(
        children: [
          ExcludeSemantics(
            child: Container(
              width: _dot,
              height: _dot,
              decoration: BoxDecoration(
                color: first ? colors.tint : colors.fillStrong,
                shape: BoxShape.circle,
              ),
            ),
          ),
          const SizedBox(width: AvoSpacing.m),
          Expanded(child: Text(text, style: context.text(AvoTextStyle.body))),
        ],
      ),
    );
  }
}

/// Size of the clock symbol next to "Wartet auf Freigabe". // D2
const double _pendingIcon = 20;

/// The text of the main action with a trial: "14 Tage gratis testen",
/// "1 Monat gratis testen".
String _trialLabel(BuildContext context, ProTrialOffer trial) {
  final days = trial.days;
  if (days != null) {
    return context.tr('pro_cta_trial', params: {'days': '$days'});
  }
  final months = trial.months ?? 1;
  return months == 1
      ? context.tr('pro_cta_trial_month')
      : context.tr('pro_cta_trial_months', params: {'months': '$months'});
}

class _ActionBar extends StatelessWidget {
  const _ActionBar({
    required this.data,
    required this.actions,
    required this.floating,
  });

  final PaywallData data;
  final PaywallActions actions;

  /// The bar floats over the content (glass button); false inside it.
  final bool floating;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final yearly = data.plan == PaywallPlan.yearly;
    final price = yearly ? data.yearlyPrice : data.monthlyPrice;

    final Widget main;
    if (data.active) {
      main = AppButton.filledNeutral(
        label: context.tr('pro_manage'),
        expand: true,
        size: AppButtonSize.large,
        onPressed: actions.onManage,
      );
    } else if (data.pending) {
      main = Row(
        children: [
          AvoIcon(
            AvoIcons.clock,
            size: _pendingIcon,
            color: colors.secondaryLabel,
          ),
          const SizedBox(width: AvoSpacing.s),
          Expanded(
            child: Text(
              _proText(context, 'pro_pending'),
              style: context.text(AvoTextStyle.subhead),
            ),
          ),
        ],
      );
    } else {
      final label = data.withTrial
          ? _trialLabel(context, data.trial!)
          : !yearly && price != null
          ? context.tr('pro_cta_monthly', params: {'price': price})
          : context.tr('pro_cta_subscribe');
      // Busy (buying, or StoreKit has not answered): the indicator shows,
      // taps are blocked, the button keeps its size and is not dimmed.
      final busy = data.purchasing || data.loading;
      main = AppButton.primary(
        label: label,
        expand: true,
        size: AppButtonSize.large,
        floating: floating,
        working: busy,
        workingLabel: context.tr(
          data.purchasing ? 'pro_cta_working' : 'pro_cta_loading',
        ),
        onPressed: busy || data.canBuy ? actions.onBuy : null,
      );
    }

    final footKey = data.withTrial
        ? (yearly ? 'pro_footnote_yearly' : 'pro_footnote_monthly')
        : (yearly ? 'pro_footnote_yearly_now' : 'pro_footnote_monthly_now');
    final linksEnabled = !data.purchasing;
    // "…" while StoreKit loads, so the small print keeps its lines.
    final shownPrice = price ?? context.tr('pro_price_loading');
    final footnote = !data.active && (price != null || data.loading);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AvoSpacing.screen,
        AvoSpacing.m,
        AvoSpacing.screen,
        bottom + AvoSpacing.s,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          main,
          if (footnote) ...[
            const SizedBox(height: AvoSpacing.s),
            Text(
              context.tr(footKey, params: {'price': shownPrice}),
              textAlign: TextAlign.center,
              style: context.text(
                AvoTextStyle.footnote,
                color: colors.secondaryLabel,
              ),
            ),
          ],
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              _FootLink(
                label: context.tr('pro_restore'),
                working: data.restoring,
                onTap: data.canRestore ? actions.onRestore : null,
              ),
              _FootLink(
                label: context.tr('pro_terms'),
                onTap: linksEnabled ? actions.onTerms : null,
              ),
              _FootLink(
                label: context.tr('pro_privacy'),
                onTap: linksEnabled ? actions.onPrivacy : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Spinner next to "Käufe wiederherstellen". // D2
const double _linkSpinnerRadius = 6;

/// A small tint link under the main action, at least 44 × 44 pt; it
/// shrinks and dims while pressed.
class _FootLink extends StatelessWidget {
  const _FootLink({required this.label, this.onTap, this.working = false});

  final String label;
  final VoidCallback? onTap;
  final bool working;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      button: true,
      enabled: onTap != null,
      onTap: onTap,
      child: PressableScale(
        onPressed: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: AvoSizes.hitTarget,
            minWidth: AvoSizes.hitTarget,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AvoSpacing.s),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (working) ...[
                  const CupertinoActivityIndicator(radius: _linkSpinnerRadius),
                  const SizedBox(width: AvoSpacing.xs),
                ],
                Flexible(
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: context.text(
                      AvoTextStyle.footnote,
                      color: onTap == null && !working
                          ? colors.tertiaryLabel
                          : colors.tint,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
