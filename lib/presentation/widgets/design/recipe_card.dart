import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/presentation/widgets/design/app_button.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/glass_surface.dart';

/// Layout of a [RecipeCard].
enum RecipeCardStyle {
  /// D2 card in a sideways row: 148 pt wide, 4:3 photo on top.
  small,

  /// A row: 56 pt thumbnail, text, optional trailing control (meal plan,
  /// search results). No card surface of its own.
  row,

  /// Full-width card with the photo on top (lists at large text sizes).
  wide,
}

// D2-Komponenten "Rezeptkarte": 148 wide, radius 20, photo 148 × 111,
// padding 8 10 10, shadow `0 0 0 .5px rgba(0,0,0,.07), 0 6px 18px
// rgba(0,0,0,.07)`.
const double _smallWidth = 148; // D2
const double _photoRatio = 4 / 3; // D2 148 × 111
const EdgeInsets _smallPadding = EdgeInsets.fromLTRB(10, 8, 10, 10); // D2
const double _ringSpread = 0.5; // D2
const double _ringAlpha = 0.07; // D2
const Offset _dropOffset = Offset(0, 6); // D2
const double _dropBlur = 18; // D2
const double _dropAlpha = 0.07; // D2

/// No D2 artboard for the wide card: the photo ratio of the recipe detail at
/// AX3 (A6), the padding of the D2 list card body.
const double _wideRatio = 16 / 10;
const EdgeInsets _widePadding = EdgeInsets.fromLTRB(
  AvoSpacing.l,
  AvoSpacing.m,
  AvoSpacing.l,
  14, // D2 list card `padding: 12px 16px 14px`
);

// X-Wochenplan meal row: thumbnail 56, radius 14, gap 12.
const double _rowThumb = 56; // D2
const double _rowThumbRadius = 14; // D2

/// Badges sit this far inside the photo's top start corner.
const double _badgeInset = AvoSpacing.s;

// D2-Komponenten hero (333 × 270, radius 26): chip and panel 12 from the
// edges, title 22/28 bold, meta 13/18, button 12 below.
const double _heroInset = 12; // D2
const double _heroMetaTop = 2; // D2
const double _heroButtonTop = 12; // D2
const double _heroButtonIconStroke = 2.6; // D2 plus 18 px, stroke 2.6

/// Photo that stays visible between the chip and the panel.
const double _heroPhotoGap = 48;

/// From AX1 on the hero text moves below a photo at least this tall (A6:
/// "Hero-Text wandert unter das Foto").
const double _heroAxPhotoMin = 160;

String _join(List<String?> parts) => parts
    .whereType<String>()
    .where((part) => part.trim().isNotEmpty)
    .join(', ');

/// The photo area: [image] cropped to fill, over a quiet `fill` while it
/// loads or when there is none. Decorative.
class _Photo extends StatelessWidget {
  const _Photo({required this.image});

  final ImageProvider? image;

  @override
  Widget build(BuildContext context) {
    final picture = image;
    return ExcludeSemantics(
      child: ColoredBox(
        color: context.colors.fill,
        child: picture == null
            ? const SizedBox.expand()
            : Image(
                image: picture,
                fit: BoxFit.cover,
                width: double.infinity,
                height: double.infinity,
                gaplessPlayback: true,
                errorBuilder: (context, error, stack) =>
                    const SizedBox.expand(),
              ),
      ),
    );
  }
}

/// Scales the whole card on touch down ([PressableScale]) and opens a context
/// menu on long press, except while a finger is on a nested control (the
/// `guard`ed trailing or action button): that control gives its own
/// feedback, the card stays still. The guard disables the card's gestures on
/// the next frame, well before their 100 ms tap-down deadline.
class _GuardedPressable extends StatefulWidget {
  const _GuardedPressable({
    required this.onTap,
    required this.onLongPress,
    required this.builder,
  });

  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Widget Function(BuildContext context, Widget Function(Widget) guard)
  builder;

  @override
  State<_GuardedPressable> createState() => _GuardedPressableState();
}

class _GuardedPressableState extends State<_GuardedPressable> {
  int _guarded = 0;

  void _down(PointerDownEvent event) => setState(() => _guarded++);

  void _up(PointerEvent event) {
    if (!mounted) return;
    setState(() => _guarded = math.max(0, _guarded - 1));
  }

  Widget _guard(Widget child) => Listener(
    onPointerDown: _down,
    onPointerUp: _up,
    onPointerCancel: _up,
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    final free = _guarded == 0;
    Widget result = PressableScale(
      onPressed: widget.onTap,
      enabled: free,
      child: widget.builder(context, _guard),
    );
    final longPress = widget.onLongPress;
    if (longPress != null) {
      result = GestureDetector(
        excludeFromSemantics: true,
        onLongPress: free ? longPress : null,
        child: result,
      );
    }
    return result;
  }
}

/// A recipe in one of three D2 layouts ([RecipeCardStyle]).
///
/// - [RecipeCardStyle.small]: 148 pt card, 4:3 photo, 17/22 semibold title
///   on one line with an ellipsis (two from xxxL), meta 13/18 tabular.
/// - [RecipeCardStyle.row]: 56 pt thumbnail (radius 14) next to the text,
///   [trailing] at the end (Teil B's servings stepper in the meal plan).
/// - [RecipeCardStyle.wide]: full-width card, photo on top.
///
/// From AX1 on the photo sits on top at full width (rows stack, the small
/// card widens to the screen width less the margins, photos turn 16:10) and
/// titles wrap freely; from AX3 on the photo is left out. [badge] sits on the
/// photo's top start corner, or after the meta line when there is no photo.
///
/// Pressed: shrinks to 0.97 on touch down; not while a finger is on
/// [trailing]. [onLongPress] opens the context menu (save, share). VoiceOver
/// reads one button "title, meta" plus the badge's label; [trailing] keeps
/// its own elements.
class RecipeCard extends StatelessWidget {
  /// Creates a recipe card.
  const RecipeCard({
    super.key,
    required this.title,
    this.meta,
    this.image,
    this.style = RecipeCardStyle.small,
    this.badge,
    this.trailing,
    this.onTap,
    this.onLongPress,
  });

  /// Recipe name, 17/22 semibold.
  final String title;

  /// "15 Min · ★ 4,5", 13/18 `secondaryLabel`, tabular figures.
  final String? meta;

  /// Recipe photo; a `fill` area without it (or while it loads).
  final ImageProvider? image;

  /// Which layout.
  final RecipeCardStyle style;

  /// Small marker, for example a `ProBadge` or an allergen pill.
  final Widget? badge;

  /// Control at the end (row) or beside the text (small, wide), for example
  /// a stepper. Moves below the text from AX1 on.
  final Widget? trailing;

  /// Opens the recipe.
  final VoidCallback? onTap;

  /// Opens the context menu.
  final VoidCallback? onLongPress;

  /// Title lines: one, two from xxxL, unlimited at accessibility sizes.
  static int? _titleLines(BuildContext context) {
    final category = context.typography.category;
    if (category.isAccessibility) return null;
    if (category.index >= ContentSizeCategory.xxxLarge.index) return 2;
    return 1;
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: onTap != null,
      label: _join([title, meta]),
      onTap: onTap,
      onLongPress: onLongPress,
      child: _GuardedPressable(
        onTap: onTap,
        onLongPress: onLongPress,
        builder: (context, guard) => style == RecipeCardStyle.row
            ? _buildRow(context, guard)
            : _buildCard(context, guard),
      ),
    );
  }

  Widget _texts(BuildContext context, {required bool withBadge}) {
    final colors = context.colors;
    final lines = _titleLines(context);
    final b = badge;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(
          child: Text(
            title,
            maxLines: lines,
            overflow: lines == null ? null : TextOverflow.ellipsis,
            style: context.text(AvoTextStyle.headline),
          ),
        ),
        if (meta != null)
          ExcludeSemantics(
            child: Text(
              meta!,
              style: context.text(
                AvoTextStyle.footnote,
                color: colors.secondaryLabel,
                tabular: true,
              ),
            ),
          ),
        if (withBadge && b != null)
          Padding(
            padding: const EdgeInsets.only(top: AvoSpacing.xs),
            child: b,
          ),
      ],
    );
  }

  /// Text block with [trailing] beside it, or below it from AX1 on.
  Widget _textsWithTrailing(
    BuildContext context,
    Widget Function(Widget) guard, {
    required bool withBadge,
  }) {
    final texts = _texts(context, withBadge: withBadge);
    final end = trailing;
    if (end == null) return texts;
    if (context.isAccessibilityText) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          texts,
          const SizedBox(height: AvoSpacing.s),
          guard(end),
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: texts),
        const SizedBox(width: AvoSpacing.m),
        guard(end),
      ],
    );
  }

  Widget _photoWithBadge(double ratio) {
    final b = badge;
    return AspectRatio(
      aspectRatio: ratio,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _Photo(image: image),
          if (b != null)
            PositionedDirectional(
              top: _badgeInset,
              start: _badgeInset,
              child: b,
            ),
        ],
      ),
    );
  }

  Widget _buildCard(BuildContext context, Widget Function(Widget) guard) {
    final colors = context.colors;
    final small = style == RecipeCardStyle.small;
    final ax = context.isAccessibilityText;
    final showPhoto =
        context.typography.category.index < ContentSizeCategory.ax3.index;
    final card = DecoratedBox(
      decoration: ShapeDecoration(
        color: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AvoRadii.card),
        ),
        shadows: [
          BoxShadow(
            color: colors.shadow.withValues(alpha: _ringAlpha),
            spreadRadius: _ringSpread,
          ),
          BoxShadow(
            color: colors.shadow.withValues(alpha: _dropAlpha),
            offset: _dropOffset,
            blurRadius: _dropBlur,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AvoRadii.card),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showPhoto)
              _photoWithBadge(small && !ax ? _photoRatio : _wideRatio),
            Padding(
              padding: small ? _smallPadding : _widePadding,
              child: _textsWithTrailing(context, guard, withBadge: !showPhoto),
            ),
          ],
        ),
      ),
    );
    if (!small) return card;
    // From AX1 on the small card becomes a full-width card (screen width less
    // the margins); a grid cell or list around it still limits it.
    final width = ax
        ? MediaQuery.sizeOf(context).width - 2 * AvoSpacing.screen
        : _smallWidth;
    return SizedBox(width: width, child: card);
  }

  Widget _buildRow(BuildContext context, Widget Function(Widget) guard) {
    final category = context.typography.category;
    final ax = category.isAccessibility;
    final showPhoto = category.index < ContentSizeCategory.ax3.index;
    if (ax) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showPhoto) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(_rowThumbRadius),
              child: _photoWithBadge(_wideRatio),
            ),
            const SizedBox(height: AvoSpacing.s),
          ],
          _textsWithTrailing(context, guard, withBadge: !showPhoto),
        ],
      );
    }
    final end = trailing;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: _rowThumb),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(_rowThumbRadius),
            child: SizedBox.square(
              dimension: _rowThumb,
              child: _Photo(image: image),
            ),
          ),
          const SizedBox(width: AvoSpacing.m),
          Expanded(child: _texts(context, withBadge: true)),
          if (end != null) ...[const SizedBox(width: AvoSpacing.m), guard(end)],
        ],
      ),
    );
  }
}

/// The rounded pseudo-glass panel on a photo (D2 hero: radius 20, padding
/// 14 16 16): a [ContentGlass], so it costs no blur and no platform view.
class GlassInfoPanel extends StatelessWidget {
  /// Creates a panel around [child].
  const GlassInfoPanel({
    super.key,
    required this.child,
    this.padding = GlassInfoPanel.defaultPadding,
  });

  /// D2-Komponenten hero panel `padding: 14px 16px 16px`.
  static const EdgeInsetsGeometry defaultPadding = EdgeInsets.fromLTRB(
    AvoSpacing.l,
    14, // D2
    AvoSpacing.l,
    AvoSpacing.l,
  );

  /// The panel content; its size decides the panel's size.
  final Widget child;

  /// Space inside the panel.
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) =>
      ContentGlass(radius: AvoRadii.card, padding: padding, child: child);
}

/// The big recipe of the Rezepte tab (D2 hero): a photo with radius 26, an
/// optional chip at the top start ("4 von 6 Zutaten da" with a small Avo),
/// and a glass panel at the bottom with the title (22/28 bold), the meta
/// line (13/18) and the green full-width action ("Zutaten auf die Liste").
///
/// The height comes from the content, at least [minHeight]; the photo always
/// shows between chip and panel. From AX1 on the text moves below the photo.
/// Pressed: the card shrinks to 0.97 (not while the action button is held).
/// VoiceOver: one button "title, meta" with the chip's text, then the action
/// button.
class RecipeHeroCard extends StatelessWidget {
  /// Creates a hero card.
  const RecipeHeroCard({
    super.key,
    required this.title,
    this.meta,
    required this.image,
    this.topChip,
    this.actionLabel,
    this.onAction,
    this.onTap,
  });

  /// D2-Komponenten hero height (333 × 270).
  static const double minHeight = 270;

  /// Recipe name, 22/28 bold.
  final String title;

  /// "25 Min · ★ 4,8 (126) · vegetarisch", 13/18 `tertiaryLabel`, tabular.
  final String? meta;

  /// The recipe photo.
  final ImageProvider image;

  /// Chip at the top start, for example a [ContentGlass] capsule with a
  /// 22 pt `AvoFigure` and "4 von 6 Zutaten da".
  final Widget? topChip;

  /// Label of the green action; no button without it.
  final String? actionLabel;

  /// The action ("Zutaten auf die Liste"). Null disables the button.
  final VoidCallback? onAction;

  /// Opens the recipe.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: onTap != null,
      label: _join([title, meta]),
      onTap: onTap,
      child: _GuardedPressable(
        onTap: onTap,
        onLongPress: null,
        builder: (context, guard) => context.isAccessibilityText
            ? _stacked(context, guard)
            : _overlay(context, guard),
      ),
    );
  }

  Widget _content(BuildContext context, Widget Function(Widget) guard) {
    final label = actionLabel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(
          child: Text(title, style: context.text(AvoTextStyle.title2)),
        ),
        if (meta != null)
          Padding(
            padding: const EdgeInsets.only(top: _heroMetaTop),
            child: ExcludeSemantics(
              child: Text(
                meta!,
                style: context.text(
                  AvoTextStyle.footnote,
                  color: context.colors.tertiaryLabel,
                  tabular: true,
                ),
              ),
            ),
          ),
        if (label != null)
          Padding(
            padding: const EdgeInsets.only(top: _heroButtonTop),
            child: guard(
              AppButton.primary(
                label: label,
                icon: const _ThemedIcon(
                  AvoIcons.plus,
                  strokeWidth: _heroButtonIconStroke,
                ),
                onPressed: onAction,
                expand: true,
              ),
            ),
          ),
      ],
    );
  }

  Widget _chip() => Align(
    alignment: AlignmentDirectional.topStart,
    child: topChip ?? const SizedBox.shrink(),
  );

  Widget _overlay(BuildContext context, Widget Function(Widget) guard) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(AvoRadii.group),
      child: Stack(
        children: [
          Positioned.fill(child: _Photo(image: image)),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: minHeight),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    _heroInset,
                    _heroInset,
                    _heroInset,
                    0,
                  ),
                  child: _chip(),
                ),
                const SizedBox(height: _heroPhotoGap),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    _heroInset,
                    0,
                    _heroInset,
                    _heroInset,
                  ),
                  child: GlassInfoPanel(child: _content(context, guard)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _stacked(BuildContext context, Widget Function(Widget) guard) {
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: context.colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AvoRadii.group),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AvoRadii.group),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: _heroAxPhotoMin),
              child: Stack(
                children: [
                  Positioned.fill(child: _Photo(image: image)),
                  Padding(
                    padding: const EdgeInsets.all(_heroInset),
                    child: _chip(),
                  ),
                ],
              ),
            ),
            Padding(
              padding: GlassInfoPanel.defaultPadding,
              child: _content(context, guard),
            ),
          ],
        ),
      ),
    );
  }
}

/// An [AvoIcon] that takes its size and colour from the surrounding
/// [IconTheme] (set by `AppButton` and `GlassIconButton`).
class _ThemedIcon extends StatelessWidget {
  const _ThemedIcon(this.icon, {this.strokeWidth});

  final AvoIconData icon;
  final double? strokeWidth;

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    return AvoIcon(
      icon,
      size: theme.size ?? AvoSizes.hitTarget / 2,
      color: theme.color,
      strokeWidth: strokeWidth,
    );
  }
}
