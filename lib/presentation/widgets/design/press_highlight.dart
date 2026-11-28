import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';

import 'package:shoply/core/design/design.dart';

/// The pressed fill of a tappable row, as in iOS lists: the row turns
/// `fillStrong` the moment a finger lands and springs back on release
/// ([AvoMotion.quick]). It changes nothing else: no padding, no size, no
/// semantics (the caller keeps its own `Semantics(button: true, onTap: …)`).
///
/// Wrap the whole row, inside any `RowActions`/`SwipeActions`, so the fill
/// covers the row edge to edge. Without [onTap] the child is returned as is.
class PressHighlight extends StatefulWidget {
  const PressHighlight({
    super.key,
    required this.child,
    required this.onTap,
    this.onLongPress,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  State<PressHighlight> createState() => _PressHighlightState();
}

class _PressHighlightState extends State<PressHighlight>
    with SingleTickerProviderStateMixin {
  late final AnimationController _fill;

  @override
  void initState() {
    super.initState();
    _fill = AnimationController.unbounded(vsync: this);
  }

  void _press() => _fill
    ..stop()
    ..value = 1;

  void _release() {
    if (context.reduceMotion) {
      _fill.value = 0;
      return;
    }
    _fill.animateWith(
      SpringSimulation(AvoMotion.quick, _fill.value, 0, _fill.velocity),
    );
  }

  @override
  void dispose() {
    _fill.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final onTap = widget.onTap;
    if (onTap == null) return widget.child;
    final fill = context.colors.fillStrong;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTapDown: (_) => _press(),
      onTapUp: (_) => _release(),
      onTapCancel: _release,
      onTap: onTap,
      onLongPress: widget.onLongPress,
      child: AnimatedBuilder(
        animation: _fill,
        builder: (context, child) {
          final t = _fill.value.clamp(0.0, 1.0);
          return ColoredBox(
            color: fill.withValues(alpha: fill.a * t),
            child: child,
          );
        },
        child: widget.child,
      ),
    );
  }
}
