import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/presentation/widgets/design/app_button.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/glass_surface.dart';

// Chip: glass capsule at least 44 high, padding 0 16 0 12, glyph gap 6
// (like AppButton), 17/22 label. D2 has no suggestion chip; derived from the
// D2 buttons and the add-item field.
const double _padStart = AvoSpacing.m;
const double _padEnd = AvoSpacing.l;
const double _padVertical = AvoSpacing.s; // the 44 pt minimum wins at L
const double _glyphGap = AvoSpacing.xs + AvoSpacing.xxs; // 6
const double _glyph = 14; // D2 derived: plus beside a 17 pt label
const double _glyphGrowthLimit = 23 / 17; // D2: glyphs grow up to xxxL
const double _chipGap = AvoSpacing.s;

/// A single chip that does not fit wraps to at most this many lines.
const int _maxLines = 2;

// Appearance: grow from 92 % while fading in, on the standard spring. Done
// once the change is invisible, so a settled chip carries no transform.
const double _enterScale = 0.92; // D2 derived
const Tolerance _appearTolerance = Tolerance(distance: 0.002, velocity: 0.02);

// Price badge: the D2 offer pill (tint on tintSoft, 11/13 semibold, tabular),
// centred on the chip's top edge, 6 pt past its trailing edge.
const EdgeInsets _badgePadding = EdgeInsets.symmetric(
  horizontal: 8,
  vertical: 3,
); // D2 offer pill
const double _badgeOverhang = 6; // D2 derived
const double _badgeMaxScale = 33 / 17; // D2 AX2 cap (Konzept 00 §6.4)

/// One suggestion in a [SuggestionChipRow].
@immutable
class SuggestionChipData {
  /// Describes one chip.
  const SuggestionChipData({
    required this.label,
    required this.semanticLabel,
    required this.onTap,
    this.onLongPress,
    this.longPressLabel,
    this.primary = false,
    this.badge,
    this.semanticBadge,
    this.icon,
  });

  /// The visible text, for example "Gurke".
  final String label;

  /// What VoiceOver reads, for example "Gurke hinzufügen" (localised by the
  /// caller). The [semanticBadge] (or else the [badge]) is appended.
  final String semanticLabel;

  /// Called on tap. The caller gives the haptic.
  final VoidCallback onTap;

  /// Called on a long press (a menu, the offer). Null: no long press.
  final VoidCallback? onLongPress;

  /// Names what [onLongPress] does, for example "Angebot zeigen" (localised
  /// by the caller). With [onLongPress] set, VoiceOver lists it in the
  /// Actions rotor, because a long press is not discoverable there.
  final String? longPressLabel;

  /// Tinted accent glass: the chip with exactly the typed text, the same
  /// action as Return.
  final bool primary;

  /// A short price tag on the chip's top trailing corner, for example
  /// "0,79 €". Drawn on top; it never changes the chip's size.
  final String? badge;

  /// How VoiceOver reads the [badge], for example "im Angebot 0,79 Euro laut
  /// Händler". Null: the [badge] text itself.
  final String? semanticBadge;

  /// The leading glyph; [AvoIcons.plus] by default.
  final AvoIconData? icon;
}

/// One line of Liquid Glass suggestion chips that sits directly above the
/// add-item capsule (G4, decisions 1 to 3 and 6).
///
/// - No card, no backdrop: the list behind stays visible. Each chip is its
///   own [GlassSurface] capsule (tinted when [SuggestionChipData.primary]),
///   which turns opaque under Reduce Transparency and Increase Contrast.
/// - One line, start-aligned, 8 pt gaps, never scrolling (native glass in a
///   scroll view jitters and cannot be clipped cleanly). Each chip is
///   measured with the current text size and Bold Text; chips are shown in
///   order while they fit completely, the rest is dropped. If even the first
///   does not fit, it is shown alone at full width and wraps to two lines.
/// - Chips are keyed by slot index, not by text, so the native glass views
///   are reused while the user types.
/// - New slots fade and grow in on [AvoMotion.standard]; with Reduce Motion
///   only a short fade. No haptics: the caller gives them.
/// - VoiceOver: the row is a container named [semanticLabel]; each chip is
///   a button with its own label (plus the badge), tap and long press.
///
/// Give it the horizontal screen margin from outside; the width it gets is
/// the width the chips may use. Empty [chips] render nothing.
class SuggestionChipRow extends StatelessWidget {
  /// Creates the row.
  const SuggestionChipRow({
    super.key,
    required this.chips,
    required this.semanticLabel,
  });

  /// The suggestions in priority order; only those that fit are shown.
  final List<SuggestionChipData> chips;

  /// What VoiceOver calls the row, for example "Vorschläge".
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    if (chips.isEmpty) return const SizedBox.shrink();
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: semanticLabel,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final bounded = constraints.maxWidth.isFinite;
          final count = bounded
              ? _visibleCount(context, constraints.maxWidth)
              : chips.length;
          final last = count - 1;
          return Row(
            mainAxisSize: bounded ? MainAxisSize.max : MainAxisSize.min,
            children: [
              for (var i = 0; i < count; i++)
                // Keyed by slot: the same element (and native glass) stays
                // while the text in it changes.
                Flexible(
                  key: ValueKey<int>(i),
                  // Only the last chip may shrink: a lone chip that does
                  // not fit wraps instead of overflowing.
                  flex: bounded && i == last ? 1 : 0,
                  child: Padding(
                    padding: EdgeInsetsDirectional.only(
                      start: i == 0 ? 0 : _chipGap,
                    ),
                    child: _SuggestionChip(data: chips[i]),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  /// How many chips, in order, fit completely into [maxWidth] (at least 1).
  int _visibleCount(BuildContext context, double maxWidth) {
    final metrics = _ChipMetrics.of(context);
    final style = metrics.measureStyle(context);
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    );
    try {
      var used = 0.0;
      var count = 0;
      for (final chip in chips) {
        painter.text = TextSpan(text: chip.label, style: style);
        painter.layout();
        final width = metrics.chipWidth(painter.maxIntrinsicWidth);
        final next = count == 0 ? width : used + _chipGap + width;
        if (next > maxWidth) break;
        used = next;
        count++;
      }
      return math.max(1, count);
    } finally {
      painter.dispose();
    }
  }
}

/// Sizes shared by the layout and the measurement, so both agree.
class _ChipMetrics {
  const _ChipMetrics(this.glyph);

  factory _ChipMetrics.of(BuildContext context) {
    final typography = context.typography;
    final growth =
        (typography.sizeOf(AvoTextStyle.body) /
                AvoTypography.forFactor(1).sizeOf(AvoTextStyle.body))
            .clamp(1.0, _glyphGrowthLimit);
    return _ChipMetrics(_glyph * growth);
  }

  /// Side of the leading glyph.
  final double glyph;

  /// The label style as [Text] will render it (Bold Text included).
  TextStyle measureStyle(BuildContext context) {
    final style = context.text(AvoTextStyle.body);
    return MediaQuery.boldTextOf(context)
        ? style.merge(const TextStyle(fontWeight: FontWeight.bold))
        : style;
  }

  /// Width of a one-line chip whose label is [textWidth] wide.
  double chipWidth(double textWidth) => math.max(
    AvoSizes.hitTarget,
    _padStart + glyph + _glyphGap + textWidth.ceilToDouble() + _padEnd,
  );
}

class _SuggestionChip extends StatefulWidget {
  const _SuggestionChip({required this.data});

  final SuggestionChipData data;

  @override
  State<_SuggestionChip> createState() => _SuggestionChipState();
}

class _SuggestionChipState extends State<_SuggestionChip>
    with SingleTickerProviderStateMixin {
  late final AnimationController _appear;
  bool _started = false;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _appear = AnimationController(vsync: this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = context.reduceMotion;
    if (_started) return;
    _started = true;
    // Only a new slot appears; new text in an existing slot does not.
    if (_reduceMotion) {
      _appear.animateTo(
        1,
        duration: AvoMotion.fadeReduced,
        curve: Curves.easeOut,
      );
    } else {
      _appear.animateWith(
        SpringSimulation(
          AvoMotion.standard,
          0,
          1,
          0,
          snapToEnd: true,
          tolerance: _appearTolerance,
        ),
      );
    }
  }

  @override
  void dispose() {
    _appear.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final colors = context.colors;
    final metrics = _ChipMetrics.of(context);
    final foreground = data.primary ? colors.onTint : colors.label;
    final badge = data.badge;

    final surface = GlassSurface(
      tinted: data.primary,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minHeight: AvoSizes.hitTarget,
          minWidth: AvoSizes.hitTarget,
        ),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            _padStart,
            _padVertical,
            _padEnd,
            _padVertical,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AvoIcon(
                data.icon ?? AvoIcons.plus,
                size: metrics.glyph,
                color: foreground,
              ),
              const SizedBox(width: _glyphGap),
              Flexible(
                child: Text(
                  data.label,
                  maxLines: _maxLines,
                  overflow: TextOverflow.ellipsis,
                  style: context.text(AvoTextStyle.body, color: foreground),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    // Always the same Stack with the surface first: a badge coming or going
    // must not rebuild the native glass.
    final chip = Stack(
      clipBehavior: Clip.none,
      children: [
        surface,
        if (badge != null)
          PositionedDirectional(
            top: 0,
            end: -_badgeOverhang,
            child: FractionalTranslation(
              translation: const Offset(0, -0.5),
              child: _PriceBadge(text: badge),
            ),
          ),
      ],
    );

    final onLongPress = data.onLongPress;
    final longPressLabel = data.longPressLabel;
    return Semantics(
      container: true,
      button: true,
      label: badge == null
          ? data.semanticLabel
          : '${data.semanticLabel}, ${data.semanticBadge ?? badge}',
      onTap: data.onTap,
      onLongPress: onLongPress,
      customSemanticsActions: onLongPress != null && longPressLabel != null
          ? {CustomSemanticsAction(label: longPressLabel): onLongPress}
          : null,
      excludeSemantics: true,
      child: AnimatedBuilder(
        animation: _appear,
        child: GestureDetector(
          excludeFromSemantics: true,
          onLongPress: data.onLongPress,
          child: PressableScale(onPressed: data.onTap, child: chip),
        ),
        // Always Opacity + Transform, also at rest, so the subtree (and the
        // native glass in it) is never re-created.
        builder: (context, child) {
          final t = _appear.value;
          final scale = _reduceMotion
              ? 1.0
              : _enterScale + (1 - _enterScale) * t;
          return Opacity(
            opacity: t,
            alwaysIncludeSemantics: true,
            child: Transform.scale(scale: scale, child: child),
          );
        },
      ),
    );
  }
}

/// The opaque price pill on a chip's corner (D2 offer pill). Follows Dynamic
/// Type up to AX2. VoiceOver reads it through the chip's label.
class _PriceBadge extends StatelessWidget {
  const _PriceBadge({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: _badgeMaxScale,
        child: Builder(
          builder: (context) {
            final colors = context.colors;
            return DecoratedBox(
              decoration: ShapeDecoration(
                color: colors.tintSoft,
                shape: const StadiumBorder(),
              ),
              child: Padding(
                padding: _badgePadding,
                child: Text(
                  text,
                  maxLines: 1,
                  style: context.text(
                    AvoTextStyle.caption2,
                    color: colors.tint,
                    weight: FontWeight.w600,
                    tabular: true,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
