import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';

import 'package:shoply/core/design/design.dart';

/// Shows [child] while [visible] and folds it away on [AvoMotion.standard]
/// (height and opacity together) when it goes, unfolds it when it comes
/// back (`angebote.md` 3.5: "Sektion klappt zusammen"). Interruptible: a
/// change mid-way continues from where it is. Under Reduce Motion the
/// height does not move: the child fades over [AvoMotion.fadeReduced] and
/// then is there or gone. A hidden child is not built.
///
/// [onHidden] runs once each time a fold has ended with the child gone, so
/// a list can drop the row only when it no longer takes space.
class SpringCollapse extends StatefulWidget {
  const SpringCollapse({
    super.key,
    required this.visible,
    required this.child,
    this.onHidden,
  });

  final bool visible;
  final Widget child;
  final VoidCallback? onHidden;

  @override
  State<SpringCollapse> createState() => _SpringCollapseState();
}

class _SpringCollapseState extends State<SpringCollapse>
    with SingleTickerProviderStateMixin {
  // Created here, never lazily: a collapse that is never shown must not
  // create its controller in dispose (see `savings_line.dart`).
  late final AnimationController _t;
  late final Animation<double> _opacity;

  /// Reduce Motion: only the opacity moves, the height snaps at the end.
  bool _fadeOnly = false;

  @override
  void initState() {
    super.initState();
    _t = AnimationController.unbounded(
      vsync: this,
      value: widget.visible ? 1 : 0,
    );
    _opacity = _UnitInterval(_t);
    if (!widget.visible && widget.onHidden != null) {
      // Built hidden: nothing to fold, the caller may drop it right away.
      WidgetsBinding.instance.addPostFrameCallback((_) => _reportHidden());
    }
  }

  @override
  void didUpdateWidget(SpringCollapse oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visible == widget.visible) return;
    final target = widget.visible ? 1.0 : 0.0;
    final TickerFuture done;
    if (context.reduceMotion) {
      _fadeOnly = true;
      done = _t.animateTo(
        target,
        duration: AvoMotion.fadeReduced,
        curve: Curves.linear,
      );
    } else {
      _fadeOnly = false;
      done = _t.animateWith(
        SpringSimulation(
          AvoMotion.standard,
          _t.value,
          target,
          _t.velocity,
          snapToEnd: true,
        ),
      );
    }
    if (!widget.visible) done.then((_) => _reportHidden(), onError: (_) {});
  }

  void _reportHidden() {
    if (!mounted || widget.visible || _t.value > 0) return;
    widget.onHidden?.call();
  }

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _t,
    builder: (context, child) {
      final t = _opacity.value;
      if (t == 0) return const SizedBox.shrink();
      // One structure for every t > 0, so the child keeps its state when a
      // fold starts; at rest it is neither clipped nor faded.
      return ClipRect(
        clipBehavior: t < 1 ? Clip.hardEdge : Clip.none,
        child: Align(
          alignment: AlignmentDirectional.topStart,
          heightFactor: _fadeOnly ? 1 : t,
          // FadeTransition updates its layer only: no repaint of the child
          // per frame (unlike an Opacity widget).
          child: FadeTransition(opacity: _opacity, child: child),
        ),
      );
    },
    child: widget.child,
  );
}

/// [parent] clamped to 0…1, for the opacity and the height factor.
class _UnitInterval extends Animation<double>
    with AnimationWithParentMixin<double> {
  _UnitInterval(this.parent);

  @override
  final Animation<double> parent;

  @override
  double get value => parent.value.clamp(0.0, 1.0);
}
