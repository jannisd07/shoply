import 'package:flutter/widgets.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/localization/localization_helper.dart';
import 'package:shoply/presentation/widgets/design/app_button.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/item_row.dart';

// D2-Home "Zuletzt gekauft" tiles (`.tile`).
const double _tileWidth = 76; // D2
const double _tileMinHeight = 92; // D2
const double _paddingTop = 10; // D2 `padding-top: 10px`
const double _nameTop = 7; // D2 `margin-top: 7px`
const double _paddingBottom = 7; // D2: 92 - 10 - 52 - 7 - 16
const double _paddingSide = AvoSpacing.xs;
const double _shadowBlur = 2; // D2 `0 1px 2px rgba(0,0,0,.04)`
const Offset _shadowOffset = Offset(0, 1); // D2
const double _shadowAlpha = 0.04; // D2

// Plus badge: 20 pt disc, top/right 4, 2 pt white ring, plus 10 pt.
const double _badgeSize = 20; // D2
const double _badgeInset = 4; // D2
const double _badgeRing = 2; // D2
const double _badgePlus = 10; // D2
const AvoIconData _plus10 = AvoIconData(
  [AvoIconPath('M5 1v8M1 5h8')],
  viewBox: 10,
  strokeWidth: 2,
); // D2

// D2-Home strip: `gap: 10px; padding-left: 16px`.
const double _stripGap = 10; // D2

/// A D2-Home "Zuletzt gekauft" tile: the item's picture with a green plus
/// badge and its name below. One tap puts the item back on the list.
///
/// 76 pt wide, at least 92 pt high; it grows with the text (the name wraps
/// to two lines, then ends with an ellipsis). White, radius 20, very soft
/// shadow. Pressed: shrinks to 0.97 on touch down; no haptic. VoiceOver:
/// one button "Eier wieder hinzufügen" (`common_readd`).
class QuickAddTile extends StatelessWidget {
  /// Creates a tile for [name].
  const QuickAddTile({
    super.key,
    required this.name,
    this.image,
    required this.onTap,
  });

  /// The item name, 12/16, at most two lines.
  final String name;

  /// The item picture (52 pt, radius 12); a `fill` square without it.
  final ImageProvider? image;

  /// Adds the item again.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tile = DecoratedBox(
      decoration: ShapeDecoration(
        color: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AvoRadii.card),
        ),
        shadows: [
          BoxShadow(
            color: colors.shadow.withValues(alpha: _shadowAlpha),
            offset: _shadowOffset,
            blurRadius: _shadowBlur,
          ),
        ],
      ),
      child: SizedBox(
        width: _tileWidth,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: _tileMinHeight),
          child: Stack(
            alignment: Alignment.topCenter,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  _paddingSide,
                  _paddingTop,
                  _paddingSide,
                  _paddingBottom,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ItemThumb(image: image, size: AvoSizes.thumbMedium),
                    const SizedBox(height: _nameTop),
                    Text(
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: context.text(AvoTextStyle.caption1),
                    ),
                  ],
                ),
              ),
              const PositionedDirectional(
                top: _badgeInset,
                end: _badgeInset,
                child: _PlusBadge(),
              ),
            ],
          ),
        ),
      ),
    );

    return Semantics(
      container: true,
      button: true,
      label: context.tr('common_readd', params: {'name': name}),
      onTap: onTap,
      excludeSemantics: true,
      child: PressableScale(onPressed: onTap, child: tile),
    );
  }
}

class _PlusBadge extends StatelessWidget {
  const _PlusBadge();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: colors.tintFill,
        shape: CircleBorder(
          side: BorderSide(
            color: colors.surface,
            width: _badgeRing,
            strokeAlign: BorderSide.strokeAlignOutside,
          ),
        ),
      ),
      child: SizedBox.square(
        dimension: _badgeSize,
        child: Center(
          child: AvoIcon(_plus10, size: _badgePlus, color: colors.onTint),
        ),
      ),
    );
  }
}

/// The horizontal "Zuletzt gekauft" row of [QuickAddTile]s: 10 pt apart,
/// 16 pt from the screen edges, scrolling sideways. All tiles take the
/// height of the tallest one.
class QuickAddStrip extends StatelessWidget {
  /// Creates a strip of [tiles].
  const QuickAddStrip({super.key, required this.tiles});

  /// Usually [QuickAddTile]s.
  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) {
    if (tiles.isEmpty) return const SizedBox.shrink();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      // The soft tile shadows may reach past the strip.
      clipBehavior: Clip.none,
      padding: const EdgeInsets.symmetric(horizontal: AvoSpacing.screen),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < tiles.length; i++) ...[
              if (i > 0) const SizedBox(width: _stripGap),
              tiles[i],
            ],
          ],
        ),
      ),
    );
  }
}
