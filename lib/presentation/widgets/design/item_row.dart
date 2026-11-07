import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/semantics.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/localization/localization_helper.dart';
import 'package:shoply/presentation/widgets/design/check_circle.dart';

/// Sync and ownership state of an [ItemRow].
enum ItemRowState {
  /// Saved and unchanged by others.
  normal,

  /// The change waits for a connection: a sync mark on the check circle.
  pending,

  /// The change could not be saved: red circle and a "Nicht gespeichert"
  /// line; tapping the row calls [ItemRow.onTap] (retry).
  failed,

  /// Someone else just changed the item: their initial shows on the circle
  /// for 2 s (needs [ItemRow.byName]).
  changedByOther,
}

// D2 item rows (D2-Komponenten, D2-Liste, X-Einkaufsmodus).
const double _minHeight = 60; // D2-Komponenten
const double _minHeightShopping = 76; // D2 X-Einkaufsmodus
const double _paddingVertical = 10; // D2-Liste `padding: 10px 16px`
const double _gapShopping = 14; // D2 X-Einkaufsmodus
const double _hitShopping = 56; // CheckCircle large (Konzept 00 §12.7)
const double _doneImageOpacity = 0.5; // D2 `opacity: .5`

/// The "Nicht gespeichert" line: symbol 16 pt next to 15/20 text, like
/// `StatusRow`.
const double _statusSymbol = 16;
const double _statusGap = AvoSpacing.xs;

/// Space between the text and a [ItemRow.trailing] that moved below it
/// (AX sizes).
const double _stackedGap = AvoSpacing.xs;

class _RowMetrics {
  const _RowMetrics({
    required this.minHeight,
    required this.circle,
    required this.hit,
    required this.gap,
    required this.thumb,
    required this.thumbRadius,
    required this.nameStyle,
    required this.circleSize,
  });

  final double minHeight;

  /// Visible circle diameter.
  final double circle;

  /// Hit square of the circle.
  final double hit;

  /// Gap between circle, thumbnail and text.
  final double gap;
  final double thumb;
  final double thumbRadius;
  final AvoTextStyle nameStyle;
  final CheckCircleSize circleSize;

  /// The hit square sticks out of the visible circle by this much per side;
  /// D2 pulls it back with `margin: 0 -9px`, here the padding shrinks.
  double get _overhang => (hit - circle) / 2;

  /// Padding before the circle's hit square (D2: 16 - 9 = 7).
  double get checkStart => AvoSpacing.l - _overhang;

  /// Padding after the circle's hit square (D2: 12 - 9 = 3).
  double get checkEnd => gap - _overhang;

  /// Width of the leading area that checks the item off (about the 56 pt
  /// of Konzept K-36).
  double get checkZone => checkStart + hit + checkEnd;
}

const _regular = _RowMetrics(
  minHeight: _minHeight,
  circle: AvoSizes.checkCircle,
  hit: AvoSizes.hitTarget,
  gap: AvoSpacing.m,
  thumb: AvoSizes.thumbSmall,
  thumbRadius: AvoRadii.imageSmall,
  nameStyle: AvoTextStyle.body,
  circleSize: CheckCircleSize.regular,
);

const _shopping = _RowMetrics(
  minHeight: _minHeightShopping,
  circle: AvoSizes.checkCircleLarge,
  hit: _hitShopping,
  gap: _gapShopping,
  thumb: AvoSizes.thumbMedium,
  thumbRadius: AvoRadii.imageMedium,
  nameStyle: AvoTextStyle.title3,
  circleSize: CheckCircleSize.large,
);

/// The D2 article row of a shopping list (Konzept 00 §12.8): check circle,
/// optional thumbnail, name and quantity, an optional trailing slot (Teil
/// B's offer pill).
///
/// - Normal mode: the leading area (circle and its margins) checks the item
///   off, the rest of the row calls [onTap] (open the full-screen editor).
/// - [shoppingMode]: larger circle, 20/25 semibold name, and the whole row
///   checks the item off.
/// - Done: name in `secondaryLabel` and struck through, thumbnail at 50 %.
/// - From AX1 on the thumbnail goes, [trailing] moves below the text and the
///   circle lines up with the first text line. Text always wraps, never
///   ellipsizes.
///
/// Rows highlight on touch down instead of shrinking (like iOS table rows
/// and `NavRow`); the circle itself shrinks. Checking plays
/// `AvoHaptics.light` in the same frame.
///
/// VoiceOver reads one sentence ("Hafermilch, 2 L, im Angebot 0,99 €,
/// erledigt"); double tap checks off, and the actions rotor offers "abhaken"
/// / "wieder öffnen" and "Bearbeiten" ([onTap]).
///
/// Put rows in an `InsetSection` with [ItemRow.separatorIndent].
class ItemRow extends StatefulWidget {
  /// Creates an item row.
  const ItemRow({
    super.key,
    required this.name,
    this.meta,
    required this.checked,
    this.onCheckedChanged,
    this.onTap,
    this.thumbnail,
    this.trailing,
    this.state = ItemRowState.normal,
    this.byName,
    this.shoppingMode = false,
    this.semanticExtra,
  });

  /// The item name, 17/22 (shopping mode 20/25 semibold).
  final String name;

  /// Quantity line below the name ("2 L", "500 g"), 15/20 `secondaryLabel`.
  final String? meta;

  /// Whether the item is done.
  final bool checked;

  /// Called with the new checked value. Null disables checking.
  final ValueChanged<bool>? onCheckedChanged;

  /// Tap on the row outside the circle (normal mode): open the editor. In
  /// the [ItemRowState.failed] state it is the retry action, also in
  /// shopping mode.
  final VoidCallback? onTap;

  /// Image slot (Teil B's `ArticleImage` or an [ItemThumb]); the row sizes
  /// and rounds it (44 pt, radius 10; shopping mode 52 pt, radius 12).
  /// Hidden from AX1 on.
  final Widget? thumbnail;

  /// Slot at the end of the row, for example Teil B's offer pill. Moves
  /// below the text from AX1 on. Its semantics are not read; describe it in
  /// [semanticExtra].
  final Widget? trailing;

  /// Sync and ownership state.
  final ItemRowState state;

  /// Who changed or checked the item, for [ItemRowState.changedByOther]:
  /// their initial shows on the circle for 2 s. VoiceOver does not read the
  /// bare name; say "von Lena" in [meta] or [semanticExtra].
  final String? byName;

  /// The shopping mode look and behaviour (whole row checks off).
  final bool shoppingMode;

  /// Extra VoiceOver text after the name and quantity, for example the
  /// offer ("im Angebot 0,99 € laut Händler") or "von Lena". Translated by
  /// the caller.
  final String? semanticExtra;

  /// Start inset of the hairlines between rows: the text edge (D2-Liste 110
  /// with thumbnails, 54 without). Pass it to `InsetSection`.
  static double separatorIndent(
    BuildContext context, {
    bool shoppingMode = false,
    bool withThumbnail = true,
  }) {
    final m = shoppingMode ? _shopping : _regular;
    var indent = AvoSpacing.l + m.circle + m.gap;
    if (withThumbnail && !context.isAccessibilityText) {
      indent += m.thumb + m.gap;
    }
    return indent;
  }

  @override
  State<ItemRow> createState() => _ItemRowState();
}

class _ItemRowState extends State<ItemRow> with SingleTickerProviderStateMixin {
  /// 0 = resting, 1 = highlighted. Unbounded so the release spring may
  /// settle without clamping.
  late final AnimationController _highlight = AnimationController.unbounded(
    vsync: this,
  );

  _RowMetrics get _m => widget.shoppingMode ? _shopping : _regular;

  bool get _failed => widget.state == ItemRowState.failed;

  @override
  void dispose() {
    _highlight.dispose();
    super.dispose();
  }

  /// Checks or unchecks from anywhere but the circle itself (the circle
  /// plays its own haptic).
  void _toggle() {
    final onChanged = widget.onCheckedChanged;
    if (onChanged == null) return;
    onChanged(!widget.checked);
    unawaited(AvoHaptics.light());
  }

  bool _inCheckZone(Offset local) {
    final box = context.findRenderObject();
    final width = box is RenderBox && box.hasSize ? box.size.width : 0.0;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final zone = _m.checkZone;
    return rtl ? local.dx >= width - zone : local.dx <= zone;
  }

  /// What a tap at [local] does, or null when nothing.
  VoidCallback? _actionAt(Offset local) {
    final canCheck = widget.onCheckedChanged != null;
    if (widget.shoppingMode) {
      if (_failed && widget.onTap != null) return widget.onTap;
      return canCheck ? _toggle : null;
    }
    if (_inCheckZone(local)) return canCheck ? _toggle : null;
    return widget.onTap;
  }

  void _press(TapDownDetails details) {
    if (_actionAt(details.localPosition) == null) return;
    if (!widget.shoppingMode && _inCheckZone(details.localPosition)) return;
    _highlight
      ..stop()
      ..value = 1;
  }

  void _release() {
    if (_highlight.value == 0) return;
    _highlight.animateWith(
      SpringSimulation(
        AvoMotion.quick,
        _highlight.value,
        0,
        _highlight.velocity,
        snapToEnd: true,
      ),
    );
  }

  void _tapUp(TapUpDetails details) {
    _release();
    _actionAt(details.localPosition)?.call();
  }

  CheckState? get _checkState => switch (widget.state) {
    ItemRowState.normal => null,
    ItemRowState.pending => CheckState.pending,
    ItemRowState.failed => CheckState.failed,
    ItemRowState.changedByOther => CheckState.doneByOther,
  };

  String _sentence(BuildContext context) {
    return [
      widget.name,
      widget.meta,
      widget.semanticExtra,
      if (widget.checked && !_failed) context.tr('common_checked_state'),
      if (_failed) context.tr('common_not_saved'),
    ].whereType<String>().where((part) => part.trim().isNotEmpty).join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final m = _m;
    final ax = context.isAccessibilityText;
    final canCheck = widget.onCheckedChanged != null;

    // Check circle; from AX1 on its centre meets the first text line.
    var circleTop = 0.0;
    var textTop = 0.0;
    if (ax) {
      final line = context.typography.lineHeightOf(m.nameStyle);
      final offset = (line - m.hit) / 2;
      circleTop = math.max(0, offset);
      textTop = math.max(0, -offset);
    }
    final circle = Padding(
      padding: EdgeInsetsDirectional.only(
        start: m.checkStart,
        end: m.checkEnd,
        top: circleTop,
      ),
      child: CheckCircle(
        checked: widget.checked,
        itemName: widget.name,
        onChanged: canCheck ? widget.onCheckedChanged : null,
        size: m.circleSize,
        state: _checkState,
        byName: widget.byName,
      ),
    );

    Widget? thumb;
    final image = widget.thumbnail;
    if (image != null && !ax) {
      thumb = SizedBox.square(
        dimension: m.thumb,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(m.thumbRadius),
          child: image,
        ),
      );
      if (widget.checked) {
        thumb = Opacity(opacity: _doneImageOpacity, child: thumb);
      }
    }

    final nameColor = widget.checked ? colors.secondaryLabel : colors.label;
    final nameStyle = context
        .text(m.nameStyle, color: nameColor)
        .copyWith(
          decoration: widget.checked ? TextDecoration.lineThrough : null,
          decorationColor: colors.secondaryLabel,
        );
    final meta = widget.meta;
    final trailing = widget.trailing;
    final texts = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(widget.name, style: nameStyle),
        if (meta != null)
          Text(
            meta,
            style: context.text(
              AvoTextStyle.subhead,
              color: colors.secondaryLabel,
              tabular: true,
            ),
          ),
        if (_failed) const _NotSavedLine(),
        if (ax && trailing != null)
          Padding(
            padding: const EdgeInsets.only(top: _stackedGap),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              widthFactor: 1,
              child: trailing,
            ),
          ),
      ],
    );

    final content = ConstrainedBox(
      constraints: BoxConstraints(minHeight: m.minHeight),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: _paddingVertical),
        child: Row(
          crossAxisAlignment: ax
              ? CrossAxisAlignment.start
              : CrossAxisAlignment.center,
          children: [
            circle,
            if (thumb != null) ...[thumb, SizedBox(width: m.gap)],
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(top: textTop),
                child: texts,
              ),
            ),
            if (!ax && trailing != null) ...[SizedBox(width: m.gap), trailing],
            const SizedBox(width: AvoSpacing.l),
          ],
        ),
      ),
    );

    final fill = colors.fillStrong;
    final row = GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTapDown: _press,
      onTapUp: _tapUp,
      onTapCancel: _release,
      child: AnimatedBuilder(
        animation: _highlight,
        child: content,
        builder: (context, child) {
          final t = _highlight.value.clamp(0.0, 1.0);
          if (t == 0) return child!;
          return ColoredBox(
            color: fill.withValues(alpha: fill.a * t),
            child: child,
          );
        },
      ),
    );

    final onTap = widget.onTap;
    final VoidCallback? defaultAction = _failed && onTap != null
        ? onTap
        : (canCheck ? _toggle : onTap);
    final actions = <CustomSemanticsAction, VoidCallback>{
      if (canCheck)
        CustomSemanticsAction(
          label: context.tr(
            widget.checked ? 'common_uncheck' : 'common_check_off',
            params: {'name': widget.name},
          ),
        ): _toggle,
      if (!widget.shoppingMode && !_failed && onTap != null)
        CustomSemanticsAction(label: context.tr('edit')): onTap,
    };

    return Semantics(
      container: true,
      button: true,
      checked: widget.checked,
      enabled: defaultAction != null,
      label: _sentence(context),
      onTap: defaultAction,
      customSemanticsActions: actions.isEmpty ? null : actions,
      child: ExcludeSemantics(child: row),
    );
  }
}

/// "Nicht gespeichert" in the destructive colour with an exclamation mark
/// that grows with the text.
class _NotSavedLine extends StatelessWidget {
  const _NotSavedLine();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final symbol =
        _statusSymbol *
        context.typography.sizeOf(AvoTextStyle.subhead) /
        AvoTypography.forFactor(1).sizeOf(AvoTextStyle.subhead);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          CupertinoIcons.exclamationmark_circle,
          size: symbol,
          color: colors.destructive,
        ),
        const SizedBox(width: _statusGap),
        Flexible(
          child: Text(
            context.tr('common_not_saved'),
            style: context.text(
              AvoTextStyle.subhead,
              color: colors.destructive,
            ),
          ),
        ),
      ],
    );
  }
}

/// An article picture: [image] cropped to a rounded square, or a quiet
/// `fill` square (or [placeholder]) while there is none or it fails to
/// load. Decorative for VoiceOver (the row names the item).
///
/// Sizes from D2: 44 pt radius 10 (lists), 52 pt radius 12 (shopping mode,
/// quick-add tiles), 88 pt radius 20 (item editor). A slot that sizes its
/// child (like [ItemRow.thumbnail]) overrides [size].
class ItemThumb extends StatelessWidget {
  /// Creates a thumbnail.
  const ItemThumb({
    super.key,
    this.image,
    this.size = AvoSizes.thumbSmall,
    this.radius,
    this.placeholder,
  });

  /// The picture; null shows the placeholder.
  final ImageProvider? image;

  /// Edge length in points.
  final double size;

  /// Corner radius; defaults to the D2 radius for [size] (10, 12 or 20).
  final double? radius;

  /// Shown when there is no [image] or while it loads; defaults to a `fill`
  /// square.
  final Widget? placeholder;

  /// The D2 corner radius for a thumbnail of [size].
  static double radiusFor(double size) {
    if (size >= AvoSizes.thumbLarge) return AvoRadii.imageLarge;
    if (size >= AvoSizes.thumbMedium) return AvoRadii.imageMedium;
    return AvoRadii.imageSmall;
  }

  @override
  Widget build(BuildContext context) {
    final fallback = placeholder ?? ColoredBox(color: context.colors.fill);
    final picture = image;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius ?? radiusFor(size)),
          child: picture == null
              ? fallback
              : Stack(
                  fit: StackFit.expand,
                  children: [
                    fallback,
                    Image(
                      image: picture,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                      errorBuilder: (context, error, stack) =>
                          const SizedBox.shrink(),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
