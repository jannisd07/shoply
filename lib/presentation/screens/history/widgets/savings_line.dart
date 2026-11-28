import 'package:flutter/widgets.dart';
import 'package:flutter/physics.dart';

import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/localization/localization_helper.dart';
import 'package:shoply/data/services/trip_money_format.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';

// D2 X-Einkaufsmodus savings card: radius 20, padding 12 × 14, tag 20.
const double _kPadV = AvoSpacing.m; // D2 12
const double _kPadH = 14; // D2
const double _kIcon = 20; // D2
const double _kGap = AvoSpacing.m - AvoSpacing.xxs; // D2 10

/// "Ca. 3,20 € durch Angebote gespart, laut Händler" (verlauf-kosten.md
/// 2.3). Renders nothing for null [cents]: the caller passes the value of a
/// provider that is already null with offers off, no real region, the
/// switch off or below 0,50 €. Appears and disappears on a spring
/// (Reduce Motion: a short fade).
class SavingsLine extends StatelessWidget {
  const SavingsLine({super.key, required this.cents});

  /// Rounded savings ([roundedSavingsCents]); null shows nothing.
  final int? cents;

  @override
  Widget build(BuildContext context) {
    final value = cents;
    return SpringCollapse(
      visible: value != null,
      child: value == null ? const SizedBox.shrink() : _card(context, value),
    );
  }

  Widget _card(BuildContext context, int value) {
    final colors = context.colors;
    final lang = Localizations.localeOf(context).languageCode;
    final text = context.tr(
      'hist_savings_sentence',
      params: {'amount': formatEuroCents(value, lang)},
    );
    final spoken = context.tr(
      'hist_savings_sentence',
      params: {'amount': spokenEuroCents(value, lang)},
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AvoSpacing.screen),
      child: Semantics(
        container: true,
        label: lang == 'de'
            ? spoken.replaceFirst('Ca.', 'Circa')
            : spoken,
        excludeSemantics: true,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(AvoRadii.card),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: _kPadH,
              vertical: _kPadV,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AvoIcon(AvoIcons.tag, size: _kIcon, color: colors.tint),
                const SizedBox(width: _kGap),
                Expanded(
                  child: Text(text, style: context.text(AvoTextStyle.subhead)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Grows [child] in and shrinks it away on [AvoMotion.standard], from the
/// current height (interruptible); with Reduce Motion a short fade.
class SpringCollapse extends StatefulWidget {
  const SpringCollapse({super.key, required this.visible, required this.child});

  final bool visible;
  final Widget child;

  @override
  State<SpringCollapse> createState() => _SpringCollapseState();
}

class _SpringCollapseState extends State<SpringCollapse>
    with SingleTickerProviderStateMixin {
  // Created in initState, not lazily: a collapse that starts hidden never
  // reads it in build, and creating it first in dispose would look up the
  // ticker mode of an already deactivated element.
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  Widget? _last;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController.unbounded(
      vsync: this,
      value: widget.visible ? 1 : 0,
    );
    _opacity = _controller.drive(const _Unit());
  }

  @override
  void didUpdateWidget(covariant SpringCollapse oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible) _last = widget.child;
    if (oldWidget.visible == widget.visible) return;
    final target = widget.visible ? 1.0 : 0.0;
    final run = _springTo(context, _controller, target);
    // A spring ends within its tolerance; land exactly, so a hidden child
    // really leaves the tree.
    run.whenCompleteOrCancel(() {
      if (mounted && !_controller.isAnimating) {
        setState(() => _controller.value = target);
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.visible) _last = widget.child;
    final child = _last;
    if (child == null) return const SizedBox.shrink();
    return _Collapsing(
      controller: _controller,
      opacity: _opacity,
      visible: widget.visible,
      child: child,
    );
  }
}

/// One row of [SpringRows]: an id that stays the same while the row lives
/// (a trip id, a share id) and the row.
class SpringRow {
  const SpringRow(this.id, this.child);

  final Object id;
  final Widget child;
}

/// The rows of one group, with a 0.5 pt hairline between them from
/// [separatorIndent] (like `InsetSection`, which then gets this as its only
/// child). A row that leaves shrinks away and a row that arrives grows in on
/// [AvoMotion.standard] (Reduce Motion: a short fade), at its place, instead
/// of jumping in one frame (iOS deletes and inserts rows this way). The first
/// build shows the rows as they are. A leaving row keeps its last look and
/// takes no touches and no VoiceOver focus.
class SpringRows extends StatefulWidget {
  const SpringRows({
    super.key,
    required this.rows,
    this.separatorIndent = AvoSpacing.l,
  });

  final List<SpringRow> rows;
  final double separatorIndent;

  @override
  State<SpringRows> createState() => _SpringRowsState();
}

class _RowEntry {
  _RowEntry(this.id, this.child, {this.leaving = false, this.entering = false});

  final Object id;
  final Widget child;
  final bool leaving;
  final bool entering;
}

class _SpringRowsState extends State<SpringRows> {
  late List<_RowEntry> _entries = [
    for (final r in widget.rows) _RowEntry(r.id, r.child),
  ];

  @override
  void didUpdateWidget(covariant SpringRows oldWidget) {
    super.didUpdateWidget(oldWidget);
    final known = {for (final e in _entries) e.id};
    final ids = {for (final r in widget.rows) r.id};
    final merged = [
      for (final r in widget.rows)
        _RowEntry(r.id, r.child, entering: !known.contains(r.id)),
    ];
    // Rows that left stay where they were, after the row that was above
    // them, until they have shrunk away.
    Object? above;
    for (final e in _entries) {
      if (ids.contains(e.id)) {
        above = e.id;
        continue;
      }
      final at = above == null
          ? 0
          : merged.indexWhere((m) => m.id == above) + 1;
      merged.insert(at, _RowEntry(e.id, e.child, leaving: true));
      above = e.id;
    }
    _entries = merged;
  }

  void _gone(Object id) {
    if (!mounted) return;
    setState(
      () => _entries = [
        for (final e in _entries)
          if (!(e.leaving && e.id == id)) e,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final count = _entries.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, e) in _entries.indexed)
          _SpringRowItem(
            key: ValueKey<Object>(e.id),
            visible: !e.leaving,
            grow: e.entering,
            onGone: () => _gone(e.id),
            // Always the same tree, so a row keeps its state when it
            // becomes the last one (or stops being it).
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                e.child,
                if (i < count - 1)
                  Padding(
                    padding: EdgeInsetsDirectional.only(
                      start: widget.separatorIndent,
                    ),
                    child: SizedBox(
                      height: AvoSizes.hairline,
                      child: ColoredBox(color: colors.separator),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _SpringRowItem extends StatefulWidget {
  const _SpringRowItem({
    super.key,
    required this.visible,
    required this.grow,
    required this.onGone,
    required this.child,
  });

  final bool visible;
  final bool grow;
  final VoidCallback onGone;
  final Widget child;

  @override
  State<_SpringRowItem> createState() => _SpringRowItemState();
}

class _SpringRowItemState extends State<_SpringRowItem>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController.unbounded(
      vsync: this,
      value: widget.grow ? 0 : 1,
    );
    _opacity = _controller.drive(const _Unit());
    if (widget.grow) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.visible) _run(1);
      });
    }
  }

  @override
  void didUpdateWidget(covariant _SpringRowItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visible != widget.visible) _run(widget.visible ? 1 : 0);
  }

  void _run(double target) {
    _springTo(context, _controller, target).whenCompleteOrCancel(() {
      if (!mounted || _controller.isAnimating) return;
      _controller.value = target;
      if (target == 0 && !widget.visible) widget.onGone();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // A leaving row keeps its tree (an open swipe stays open while it
    // shrinks) but takes no touches and no VoiceOver focus.
    return _Collapsing(
      controller: _controller,
      opacity: _opacity,
      visible: true,
      ignoring: !widget.visible,
      child: widget.child,
    );
  }
}

/// [AvoMotion.standard] from the current value and velocity; with Reduce
/// Motion a short ease.
TickerFuture _springTo(
  BuildContext context,
  AnimationController controller,
  double target,
) {
  if (context.reduceMotion) {
    return controller.animateTo(
      target,
      duration: AvoMotion.fadeReduced,
      curve: Curves.easeInOut,
    );
  }
  return controller.animateWith(
    SpringSimulation(
      AvoMotion.standard,
      controller.value,
      target,
      controller.velocity,
    ),
  );
}

/// The height (clipped from the top) and the fade of a collapse. Reduce
/// Motion keeps the full height and only fades. The fade is a
/// [FadeTransition], so a running collapse rebuilds nothing below it.
class _Collapsing extends StatelessWidget {
  const _Collapsing({
    required this.controller,
    required this.opacity,
    required this.visible,
    required this.child,
    bool? ignoring,
  }) : ignoring = ignoring ?? !visible;

  final AnimationController controller;
  final Animation<double> opacity;

  /// False: drop [child] once fully collapsed.
  final bool visible;

  /// No touches and no VoiceOver focus (a part on its way out).
  final bool ignoring;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reduce = context.reduceMotion;
    return AnimatedBuilder(
      animation: controller,
      child: FadeTransition(opacity: opacity, child: child),
      builder: (context, faded) {
        final t = controller.value.clamp(0.0, 1.0);
        if (!visible && t <= 0.001) return const SizedBox.shrink();
        final height = reduce ? 1.0 : t;
        // The same tree at every value, so the row below keeps its state
        // (an open swipe, a pressed fill) while it starts to move.
        return IgnorePointer(
          ignoring: ignoring,
          child: ExcludeSemantics(
            excluding: ignoring,
            child: ClipRect(
              clipBehavior: height < 1 ? Clip.hardEdge : Clip.none,
              child: Align(
                alignment: Alignment.topCenter,
                heightFactor: height,
                child: faded,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Clamps an unbounded spring to an opacity.
class _Unit extends Animatable<double> {
  const _Unit();

  @override
  double transform(double t) => t.clamp(0.0, 1.0);
}
