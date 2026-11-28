import 'package:flutter/widgets.dart';

import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/localization/localization_helper.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/row_actions.dart';

// The look of a SwipeActions surface (its metrics are private there), so
// the surface left behind after a swipe matches the one the finger saw.
const double _kCellWidth = 80; // iOS swipe action width, as SwipeActions
const double _kCellWidthAx = 120; // from AX1, as SwipeActions
const double _kCellIcon = 22; // iOS SF Symbol in a swipe action

/// Swipe and context menu of an offer row in "Angebote der Woche" (S10,
/// `angebote.md` 3.5), through the house [RowActions], so it feels like the
/// rows of the list, the history and the recipe library:
///
/// - Swipe to the end: "Auf die Liste" ([onAdd]). A short swipe leaves the
///   action standing open, a full one (60 %, light haptic at the threshold)
///   runs it and the row springs back on a spring that takes over the
///   finger's speed.
/// - Swipe to the start: "Nicht interessiert" ([onNotInterested], only in
///   "Oft gekauft"); the row then leaves.
/// - Long press: the context menu "Auf die Liste", "Angebot ansehen" and
///   "Nicht interessiert", the row lifted over the dimmed screen.
///
/// Under Reduce Motion the row jumps instead of springing, the swipe stays.
/// VoiceOver: the row ([child], an `OfferRow`) carries the same actions as
/// custom actions itself, so nothing is added here.
class OfferRowActions extends StatelessWidget {
  const OfferRowActions({
    super.key,
    required this.child,
    required this.onAdd,
    required this.onView,
    this.onNotInterested,
    this.swipedAway = false,
  });

  /// The row; also drawn lifted while the menu is open.
  final Widget child;

  /// "Auf die Liste".
  final VoidCallback onAdd;

  /// "Angebot ansehen" (the row's own tap).
  final VoidCallback onView;

  /// "Nicht interessiert"; gets true when the swipe ran it (a full swipe or
  /// a tap on the open action), false from the menu.
  final ValueSetter<bool>? onNotInterested;

  /// The swipe ran "Nicht interessiert" and the row is leaving: the action
  /// surface covers the whole row (as at the end of a full swipe) while the
  /// parent folds it away, and the row takes no touches or VoiceOver focus.
  /// The row stays built underneath, so an undo finds it as it was.
  final bool swipedAway;

  @override
  Widget build(BuildContext context) {
    final addLabel = context.tr('offer_week_add_swipe');
    final hideLabel = context.tr('offer_week_not_interested');
    final hide = onNotInterested;
    final actions = RowActions(
      exposeSemantics: false,
      leadingActions: [
        SwipeAction(
          label: addLabel,
          icon: AvoIcons.plusCircle,
          onPressed: onAdd,
        ),
      ],
      trailingActions: [
        if (hide != null)
          SwipeAction(
            label: hideLabel,
            icon: AvoIcons.eyeSlash,
            onPressed: () => hide(true),
          ),
      ],
      menuItems: [
        AvoMenuItem(
          label: addLabel,
          icon: AvoIcons.plusCircle,
          onSelected: onAdd,
        ),
        AvoMenuItem(
          label: context.tr('offer_action_view'),
          icon: AvoIcons.eye,
          onSelected: onView,
        ),
        if (hide != null)
          AvoMenuItem(
            label: hideLabel,
            icon: AvoIcons.eyeSlash,
            onSelected: () => hide(false),
          ),
      ],
      menuPreview: child,
      child: child,
    );
    if (hide == null) return actions;
    // One structure whether leaving or not, so the row keeps its state.
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Visibility(
          visible: !swipedAway,
          maintainState: true,
          maintainAnimation: true,
          maintainSize: true,
          child: actions,
        ),
        if (swipedAway)
          Positioned.fill(
            child: _LeavingSurface(label: hideLabel, icon: AvoIcons.eyeSlash),
          ),
      ],
    );
  }
}

/// The swipe action surface over the full row, as SwipeActions draws its
/// first action at the end of a full swipe: tint fill, glyph and label
/// centred, scaled down rather than cut. Decorative for VoiceOver.
class _LeavingSurface extends StatelessWidget {
  const _LeavingSurface({required this.label, required this.icon});

  final String label;
  final AvoIconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final ax = context.isAccessibilityText;
    return ExcludeSemantics(
      key: const ValueKey('offer-row-leaving'),
      child: ColoredBox(
        color: colors.tintFill,
        child: Center(
          child: SizedBox(
            width: ax ? _kCellWidthAx : _kCellWidth,
            child: Padding(
              padding: const EdgeInsets.all(AvoSpacing.xs),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!ax) ...[
                      AvoIcon(icon, size: _kCellIcon, color: colors.onTint),
                      const SizedBox(height: AvoSpacing.xxs),
                    ],
                    Text(
                      label,
                      textAlign: TextAlign.center,
                      style: context.text(
                        AvoTextStyle.caption1,
                        weight: FontWeight.w600,
                        color: colors.onTint,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
