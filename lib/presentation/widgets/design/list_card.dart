import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/localization/localization_helper.dart';
import 'package:shoply/presentation/widgets/design/app_button.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/progress.dart';

// D2-Home "Wocheneinkauf" card.
const double _cardShadowBlur = 2; // D2 `0 1px 2px rgba(0,0,0,.04)`
const Offset _cardShadowOffset = Offset(0, 1); // D2
const double _cardShadowAlpha = 0.04; // D2
const double _coverInset = 10; // D2 badge `top: 10px; left: 10px`
const EdgeInsets _bodyPadding = EdgeInsets.fromLTRB(
  AvoSpacing.l,
  AvoSpacing.m,
  AvoSpacing.l,
  10, // D2 `padding: 12px 16px 10px`
);
const double _progressGap = 10; // D2 bar row `gap: 10px`
const double _progressTop = AvoSpacing.s; // D2 `margin-top: 8px`

// D2-Home list rows ("WG Küche", "Grillabend Samstag").
const double _rowMinHeight = 60; // D2 `min-height: 60px`
const double _rowPaddingVertical = AvoSpacing.s; // D2 `padding: 8px 16px`
const double _doneMarkSize = 15; // D2 check disc 15 pt next to 15/20 text
const double _doneMarkGap = 5; // D2 `gap: 5px`

/// D2 draws the chevron in #C7C7CC; like `NavRow` it is `secondaryLabel` at
/// 60 % so it adapts to dark mode and Increase Contrast.
const double _chevronAlpha = 0.6;

/// `AvoIcons.chevronRight` at 19 pt with stroke 2.5 is D2's 8 × 14 pt
/// chevron with a 2 pt stroke (see its dartdoc).
const double _chevronIcon = 19; // D2
const double _chevronStroke = 2.5; // D2
const Size _chevronBox = Size(8, 14); // D2

/// The white check on the green disc (D2 16-unit grid, stroke 1.8).
const AvoIconData _doneMark = AvoIconData([
  AvoIconPath('M4.6 8.2l2.2 2.2 4.6-4.7'),
], viewBox: 16);
const double _doneMarkStroke = 1.8; // D2

String _join(List<String?> parts) => parts
    .whereType<String>()
    .where((part) => part.trim().isNotEmpty)
    .join(', ');

/// The big list card of D2-Home ("Wocheneinkauf"): cover photo, title,
/// meta line, an avatar at the end, and a progress bar with "8/12 ·
/// ≈ 23,80 €".
///
/// White, radius 26, a very soft shadow. [coverBadge] sits top left on the
/// photo (Teil B's offer count), [sharedChip] top right (a [ContentGlass]
/// "mit Lena"). From AX1 on the cover is hidden: the badges move below the
/// meta line, [trailing] moves below the text and the progress label below
/// the bar. Pressed: shrinks to 0.97 on touch down.
///
/// VoiceOver reads one button: [semanticLabel], or "title, meta, 8 von 12";
/// text inside the badges is appended.
class ListCard extends StatelessWidget {
  /// Creates a list card.
  const ListCard({
    super.key,
    required this.title,
    this.meta,
    required this.done,
    required this.total,
    this.cover,
    this.coverHeight = 120,
    this.coverBadge,
    this.sharedChip,
    this.trailing,
    this.onTap,
    this.progressLabel,
    this.semanticLabel,
  });

  /// List name, 17/22 semibold.
  final String title;

  /// Second line ("4 offen · mit Lena · vor 2 Std."), 15/20
  /// `secondaryLabel`.
  final String? meta;

  /// Checked items, for the progress bar.
  final int done;

  /// All items, for the progress bar.
  final int total;

  /// Cover photo; without it the card starts with the text.
  final ImageProvider? cover;

  /// Height of the cover (D2-Home 120; D2-Komponenten 72).
  final double coverHeight;

  /// Top left on the cover, for example Teil B's "2 Angebote".
  final Widget? coverBadge;

  /// Top right on the cover, for example a [ContentGlass] chip "mit Lena".
  final Widget? sharedChip;

  /// End of the title block, for example an [Avatar] (decorative).
  final Widget? trailing;

  /// Opens the list. Null shows the card without a press state.
  final VoidCallback? onTap;

  /// Text next to the bar ("8/12 · ≈ 23,80 €"), 12/16 tabular. Defaults to
  /// "done/total".
  final String? progressLabel;

  /// The whole VoiceOver sentence ("Wocheneinkauf, 9 offen, geteilt mit
  /// Lena, Lena kauft gerade ein"). Defaults to title, meta and
  /// `common_progress`.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final ax = context.isAccessibilityText;
    final photo = cover;
    final showCover = photo != null && !ax;
    final badges = [?coverBadge, ?sharedChip];

    final titleBlock = ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(title, style: context.text(AvoTextStyle.headline)),
          if (meta != null)
            Text(
              meta!,
              style: context.text(
                AvoTextStyle.subhead,
                color: colors.secondaryLabel,
              ),
            ),
        ],
      ),
    );

    final head = trailing == null
        ? titleBlock
        : ax
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              titleBlock,
              const SizedBox(height: AvoSpacing.xs),
              trailing!,
            ],
          )
        : Row(
            children: [
              Expanded(child: titleBlock),
              const SizedBox(width: AvoSpacing.m),
              trailing!,
            ],
          );

    final ratio = total <= 0 ? 0.0 : done / total;
    final label = ExcludeSemantics(
      child: Text(
        progressLabel ?? '$done/$total',
        style: context.text(
          AvoTextStyle.caption1,
          color: colors.secondaryLabel,
          tabular: true,
        ),
      ),
    );
    final bar = ExcludeSemantics(child: ProgressLine(value: ratio));
    final progress = ax
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              bar,
              const SizedBox(height: AvoSpacing.xs),
              label,
            ],
          )
        : Row(
            children: [
              Expanded(child: bar),
              const SizedBox(width: _progressGap),
              label,
            ],
          );

    final body = Padding(
      padding: _bodyPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          head,
          if (!showCover && badges.isNotEmpty) ...[
            const SizedBox(height: AvoSpacing.s),
            Wrap(
              spacing: AvoSpacing.s,
              runSpacing: AvoSpacing.s,
              children: badges,
            ),
          ],
          const SizedBox(height: _progressTop),
          progress,
        ],
      ),
    );

    final card = DecoratedBox(
      decoration: ShapeDecoration(
        color: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AvoRadii.group),
        ),
        shadows: [
          BoxShadow(
            color: colors.shadow.withValues(alpha: _cardShadowAlpha),
            offset: _cardShadowOffset,
            blurRadius: _cardShadowBlur,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AvoRadii.group),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showCover)
              SizedBox(
                height: coverHeight,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ExcludeSemantics(
                      child: ColoredBox(
                        color: colors.fill,
                        child: Image(
                          image: photo,
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
                          errorBuilder: (context, error, stack) =>
                              const SizedBox.shrink(),
                        ),
                      ),
                    ),
                    if (coverBadge != null)
                      PositionedDirectional(
                        top: _coverInset,
                        start: _coverInset,
                        child: coverBadge!,
                      ),
                    if (sharedChip != null)
                      PositionedDirectional(
                        top: _coverInset,
                        end: _coverInset,
                        child: sharedChip!,
                      ),
                  ],
                ),
              ),
            body,
          ],
        ),
      ),
    );

    return Semantics(
      container: true,
      button: onTap != null,
      label:
          semanticLabel ??
          _join([
            title,
            meta,
            context.tr(
              'common_progress',
              params: {'done': '$done', 'total': '$total'},
            ),
          ]),
      onTap: onTap,
      child: PressableScale(onPressed: onTap, child: card),
    );
  }
}

/// A list in the D2-Home group of further lists: a 44 pt symbol or photo,
/// title and subtitle, optional [trailing] (an [AvatarStack]) and
/// [countLabel], and the disclosure chevron.
///
/// At least 60 pt high, padding 8/16, gap 12. With [allDone] the subtitle
/// turns green with a check disc ("Alles erledigt", passed as [subtitle]).
/// From AX1 on [trailing] and [countLabel] move below the text and the
/// chevron stays on the first line. Highlights on touch down like iOS
/// rows. Put it in an `InsetSection` with [ListRow.separatorIndent].
///
/// VoiceOver reads one button: [semanticLabel], or "title, subtitle,
/// count"; the [trailing] stack's own label is appended.
class ListRow extends StatefulWidget {
  /// Creates a list row.
  const ListRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.allDone = false,
    this.countLabel,
    this.onTap,
    this.semanticLabel,
  });

  /// List name, 17/22 semibold.
  final String title;

  /// Second line ("7 offen"; with [allDone] "Alles erledigt"), 15/20.
  final String? subtitle;

  /// A 44 pt symbol square (radius 12, list colour) or a 44 pt photo
  /// (radius 10). The row does not size it.
  final Widget? leading;

  /// Before the count and chevron, for example an [AvatarStack] with its
  /// own semantic label.
  final Widget? trailing;

  /// Every item is checked: green subtitle with a check disc.
  final bool allDone;

  /// Count at the end ("9/9"), 15/20 `secondaryLabel`, tabular.
  final String? countLabel;

  /// Opens the list. Null shows the row disabled.
  final VoidCallback? onTap;

  /// The whole VoiceOver sentence; defaults to title, subtitle and count.
  final String? semanticLabel;

  /// Start inset of the hairlines between rows with a 44 pt [leading]
  /// (D2-Home: 72).
  static const double separatorIndent =
      AvoSpacing.l + AvoSizes.thumbSmall + AvoSpacing.m;

  @override
  State<ListRow> createState() => _ListRowState();
}

class _ListRowState extends State<ListRow> with SingleTickerProviderStateMixin {
  late final AnimationController _highlight = AnimationController.unbounded(
    vsync: this,
  );

  @override
  void dispose() {
    _highlight.dispose();
    super.dispose();
  }

  void _press() {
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

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final ax = context.isAccessibilityText;
    final enabled = widget.onTap != null;
    final subtitle = widget.subtitle;
    final count = widget.countLabel;
    final trailing = widget.trailing;
    final lead = widget.leading;

    final subStyle = context.text(
      AvoTextStyle.subhead,
      color: widget.allDone ? colors.tint : colors.secondaryLabel,
    );
    Widget? sub;
    if (subtitle != null || widget.allDone) {
      final text = subtitle == null ? null : Text(subtitle, style: subStyle);
      sub = widget.allDone
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _DoneMark(size: _scaled(context, _doneMarkSize)),
                if (text != null) ...[
                  const SizedBox(width: _doneMarkGap),
                  Flexible(child: text),
                ],
              ],
            )
          : text;
    }

    final countText = count == null
        ? null
        : Text(
            count,
            style: context.text(
              AvoTextStyle.subhead,
              color: colors.secondaryLabel,
              tabular: true,
            ),
          );

    // Visible texts are read through the row's sentence; only [trailing]
    // keeps its own semantics (an AvatarStack label is appended).
    final texts = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(
          child: Text(
            widget.title,
            style: context.text(
              AvoTextStyle.headline,
              color: enabled ? colors.label : colors.secondaryLabel,
            ),
          ),
        ),
        if (sub != null) ExcludeSemantics(child: sub),
        if (ax && (trailing != null || countText != null))
          Padding(
            padding: const EdgeInsets.only(top: AvoSpacing.xs),
            child: Wrap(
              spacing: AvoSpacing.m,
              runSpacing: AvoSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ?trailing,
                if (countText != null) ExcludeSemantics(child: countText),
              ],
            ),
          ),
      ],
    );

    final chevron = SizedBox.fromSize(
      size: _chevronBox,
      child: OverflowBox(
        maxWidth: _chevronIcon,
        maxHeight: _chevronIcon,
        child: AvoIcon(
          AvoIcons.chevronRight,
          size: _chevronIcon,
          strokeWidth: _chevronStroke,
          color: colors.secondaryLabel.withValues(alpha: _chevronAlpha),
        ),
      ),
    );

    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: _rowMinHeight),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AvoSpacing.l,
          vertical: _rowPaddingVertical,
        ),
        child: Row(
          crossAxisAlignment: ax
              ? CrossAxisAlignment.start
              : CrossAxisAlignment.center,
          children: [
            if (lead != null) ...[
              ExcludeSemantics(child: lead),
              const SizedBox(width: AvoSpacing.m),
            ],
            Expanded(child: texts),
            if (!ax && trailing != null) ...[
              const SizedBox(width: AvoSpacing.m),
              trailing,
            ],
            if (!ax && countText != null) ...[
              const SizedBox(width: AvoSpacing.m),
              ExcludeSemantics(child: countText),
            ],
            const SizedBox(width: AvoSpacing.m),
            if (ax)
              SizedBox(
                height: context.typography.lineHeightOf(AvoTextStyle.headline),
                child: Center(widthFactor: 1, child: chevron),
              )
            else
              chevron,
          ],
        ),
      ),
    );

    final fill = colors.fillStrong;
    return Semantics(
      container: true,
      button: true,
      enabled: enabled,
      label:
          widget.semanticLabel ??
          _join([widget.title, subtitle, widget.countLabel]),
      onTap: widget.onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTapDown: enabled ? (_) => _press() : null,
        onTapUp: enabled ? (_) => _release() : null,
        onTapCancel: enabled ? _release : null,
        onTap: widget.onTap,
        child: AnimatedBuilder(
          animation: _highlight,
          child: row,
          builder: (context, child) {
            final t = _highlight.value.clamp(0.0, 1.0);
            if (t == 0) return child!;
            return ColoredBox(
              color: fill.withValues(alpha: fill.a * t),
              child: child,
            );
          },
        ),
      ),
    );
  }

  /// [base] at the default text size, grown with the subhead text.
  static double _scaled(BuildContext context, double base) =>
      base *
      context.typography.sizeOf(AvoTextStyle.subhead) /
      AvoTypography.forFactor(1).sizeOf(AvoTextStyle.subhead);
}

/// D2's green disc with a white check, next to "Alles erledigt".
class _DoneMark extends StatelessWidget {
  const _DoneMark({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: colors.tintFill,
        shape: const CircleBorder(),
      ),
      child: AvoIcon(
        _doneMark,
        size: size,
        strokeWidth: _doneMarkStroke,
        color: colors.onTint,
      ),
    );
  }
}
