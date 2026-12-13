import 'dart:async';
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
// Leaving after a hold takes the same path back and folds its width away.
const double _enterScale = 0.92; // D2 derived
const Tolerance _appearTolerance = Tolerance(distance: 0.002, velocity: 0.02);

/// After a tap the row stays as it was until no chip was tapped for this
/// long: longer than the pause between two quick taps, short enough that
/// the row has moved on before the next look.
const Duration _holdRest = Duration(milliseconds: 700); // D2

/// After a Reduce Motion fade the row takes its new places in one jump;
/// taps wait this long after it, so a tap aimed at the chip that just moved
/// away adds nothing instead of its neighbour.
const Duration _jumpCalm = Duration(milliseconds: 150); // D2

/// For [SuggestionChipRow.restingHeight]: a chip's width besides its label,
/// generously (insets 12 + 16, the glyph up to 19 pt and its 6 pt gap stay
/// under it), so a first chip near the edge counts as wrapping.
const double _restingChrome = AvoSizes.hitTarget + 2 * AvoSpacing.s;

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
    required this.id,
    required this.label,
    required this.semanticLabel,
    required this.onTap,
    this.addedSemanticLabel,
    this.onLongPress,
    this.longPressLabel,
    this.primary = false,
    this.badge,
    this.semanticBadge,
    this.icon,
  });

  /// Who the chip is: the row keys it by this, never by its place, so a
  /// press stays with its chip when others come or go. The same suggestion
  /// keeps its id while its label changes (the typed text: one id for every
  /// key), different suggestions never share one, for example the
  /// normalised item name.
  final String id;

  /// The visible text, for example "Gurke".
  final String label;

  /// What VoiceOver reads, for example "Gurke hinzufügen" (localised by the
  /// caller). The [semanticBadge] (or else the [badge]) is appended.
  final String semanticLabel;

  /// Called on tap. The caller gives the haptic.
  final VoidCallback onTap;

  /// What VoiceOver reads once a tap added it, for example "Gurke
  /// hinzugefügt" (localised by the caller). A tap then shows the chip as
  /// added (a check instead of the plus, no more taps) and holds the row
  /// still (see [SuggestionChipRow]). Null: the chip adds nothing (it opens
  /// something, like the postcode chip) and a tap leaves the row as it is.
  final String? addedSemanticLabel;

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
/// add-item capsule (G4, decisions 1 to 3, 6 and 11).
///
/// - No card, no backdrop: the list behind stays visible. Each chip is its
///   own [GlassSurface] capsule (tinted when [SuggestionChipData.primary]),
///   which turns opaque under Reduce Transparency and Increase Contrast.
/// - One line, start-aligned, 8 pt gaps, never scrolling (native glass in a
///   scroll view jitters and cannot be clipped cleanly). Each chip is
///   measured with the current text size and Bold Text; chips are shown in
///   order while they fit completely, the rest is dropped. If even the first
///   does not fit, it is shown alone at full width and wraps to two lines.
/// - Chips are keyed by [SuggestionChipData.id], never by their place: a
///   press stays with its chip, and the typed chip (one id) keeps its
///   native glass while the user types.
/// - Holding still while the user taps: a tap on a chip that adds
///   ([SuggestionChipData.addedSemanticLabel] set) shows it as added (check
///   instead of plus, inert; a second tap does nothing) and the row keeps
///   the chips as they were, ignoring new [chips], until no chip was tapped
///   for about 0.7 s. So quick taps land on what the finger aimed at even
///   though the caller drops an added item from its list at once. A change
///   of [releaseKey] (the user types) ends the hold at once; so does the
///   row going away.
/// - Motion: new chips fade and grow in on [AvoMotion.standard]. When a
///   hold ends by rest, chips that are gone fade, shrink and fold away while
///   the rest slide up; with Reduce Motion they only fade, then the row
///   takes its new places. While chips move (and shortly after that jump)
///   the row takes no touches: a tap aimed at a chip that moves away adds
///   nothing rather than its neighbour. No haptics: the caller gives them.
/// - VoiceOver: the row is a container named [semanticLabel]; each chip is
///   a button with its own label (plus the badge), tap and long press; an
///   added chip reads its added label and is no button.
///
/// Give it the horizontal screen margin from outside; the width it gets is
/// the width the chips may use. Empty [chips] render nothing.
/// [restingHeight] computes its height without a layout.
class SuggestionChipRow extends StatefulWidget {
  /// Creates the row.
  const SuggestionChipRow({
    super.key,
    required this.chips,
    required this.semanticLabel,
    this.releaseKey,
  });

  /// The suggestions in priority order; only those that fit are shown. The
  /// first chip of an id wins.
  final List<SuggestionChipData> chips;

  /// What VoiceOver calls the row, for example "Vorschläge".
  final String semanticLabel;

  /// Ends a hold after a tap at once when it changes: the composer counts
  /// the keys the person types, so typing shows the new chips without a
  /// wait. The field emptied by the add itself must not change it.
  final Object? releaseKey;

  /// Height of the row [width] wide from its bottom to its top, plus how far
  /// the price [badge] on the first chip reaches above it: what its layout
  /// will make, computed, never measured (for what rests above the add
  /// field, the undo toast and the end of the list). With [firstLabel] a
  /// first chip that does not fit [width] on one line counts two lines, and
  /// at accessibility text sizes two lines are counted anyway, so nothing
  /// rests on a chip; without one, one line.
  static double restingHeight(
    BuildContext context, {
    required double width,
    String? firstLabel,
    bool badge = false,
  }) {
    final wraps =
        firstLabel != null &&
        (context.isAccessibilityText ||
            _wrapsAlone(context, firstLabel, width));
    final line = context.typography.lineHeightOf(AvoTextStyle.body);
    final chip = math.max(
      AvoSizes.hitTarget,
      (wraps ? _maxLines : 1) * line + 2 * _padVertical,
    );
    return chip + (badge ? _badgeReach(context) : 0);
  }

  /// Whether a chip with [label] is wider than a [width] wide row on one
  /// line (measured like its Text, chrome counted generously).
  static bool _wrapsAlone(BuildContext context, String label, double width) {
    if (!width.isFinite) return false;
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: _ChipMetrics.of(context).measureStyle(context),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final labelWidth = painter.width;
    painter.dispose();
    return labelWidth + _restingChrome > width;
  }

  /// How far the price badge reaches above the chip's top: half its height
  /// (it is centred on the top edge), its type capped at AX2 like the badge.
  static double _badgeReach(BuildContext context) {
    final base = AvoTypography.forFactor(1).sizeOf(AvoTextStyle.body);
    final factor = MediaQuery.textScalerOf(context).scale(base) / base;
    final line = AvoTypography.forFactor(
      math.min(factor, _badgeMaxScale),
    ).lineHeightOf(AvoTextStyle.caption2);
    return (line + _badgePadding.vertical) / 2;
  }

  @override
  State<SuggestionChipRow> createState() => _SuggestionChipRowState();
}

/// One chip as the row shows it: present, or leaving after a hold.
class _Entry {
  const _Entry(this.data, {this.leaving = false});

  final SuggestionChipData data;
  final bool leaving;

  String get id => data.id;
}

/// A shown entry with its place: the gap before it and how much of its
/// width it still takes (1 unless it is folding away).
typedef _Placed = ({_Entry entry, double gap, double widthFactor});

class _SuggestionChipRowState extends State<SuggestionChipRow>
    with SingleTickerProviderStateMixin {
  /// What the row shows; while it holds, the chips of the first tap.
  late List<_Entry> _entries = _present(widget.chips);

  /// Ids tapped while holding, shown as added.
  final Set<String> _added = {};

  /// Runs while the row holds; restarted by every adding tap.
  Timer? _rest;

  /// The rest ran out. The row moves on in its next build, not in the
  /// timer: a rebuild of the caller with the last tap's list may still be
  /// pending, and parents build first, so by then [SuggestionChipRow.chips]
  /// is fresh and an added chip folds away instead of vanishing.
  bool _rested = false;

  /// Folds the leaving entries away (0 → 1) after a hold.
  late final AnimationController _exit;
  int _exitRound = 0;

  /// Runs for [_jumpCalm] after the jump that ends a Reduce Motion fade.
  Timer? _calm;

  /// Chips move (or just jumped): touches on the row are absorbed.
  bool get _moving => _exit.isAnimating || _calm != null;

  /// The ids laid out last, so only chips that were seen leave visibly.
  Set<String> _laidOut = const {};

  bool _reduceMotion = false;

  bool get _holding => _rest != null;

  @override
  void initState() {
    super.initState();
    _exit = AnimationController(vsync: this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = context.reduceMotion;
  }

  @override
  void didUpdateWidget(covariant SuggestionChipRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_holding) {
      if (widget.releaseKey != oldWidget.releaseKey) {
        // The user types: the new chips now, no wait and no fold.
        _endHold();
        _show(widget.chips);
      } else if (_rested) {
        _moveOn();
      }
      return;
    }
    final next = _present(widget.chips);
    final current = [
      for (final e in _entries)
        if (!e.leaving) e,
    ];
    if (_sameIds(current, next)) {
      // Same chips (a rebuild of the caller): fresh data, and a fold that
      // is running goes on.
      final byId = {for (final e in next) e.id: e};
      _entries = [for (final e in _entries) e.leaving ? e : byId[e.id]!];
    } else {
      _show(widget.chips);
    }
  }

  @override
  void dispose() {
    _rest?.cancel();
    _calm?.cancel();
    _exit.dispose();
    super.dispose();
  }

  static List<_Entry> _present(List<SuggestionChipData> chips) {
    final seen = <String>{};
    return [
      for (final chip in chips)
        if (seen.add(chip.id)) _Entry(chip),
    ];
  }

  static bool _sameIds(List<_Entry> a, List<_Entry> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id) return false;
    }
    return true;
  }

  /// Shows [chips] at once: leaving entries go, new chips fade in.
  void _show(List<SuggestionChipData> chips) {
    _exitRound++;
    if (_exit.isAnimating) _exit.stop();
    _entries = _present(chips);
  }

  void _tap(SuggestionChipData data) {
    if (_added.contains(data.id)) return;
    if (data.addedSemanticLabel != null) {
      // Before onTap: the caller drops the chip from its list right away.
      _rest?.cancel();
      _rest = Timer(_holdRest, _onRest);
      _rested = false;
      setState(() => _added.add(data.id));
    }
    data.onTap();
  }

  void _onRest() {
    if (mounted) setState(() => _rested = true);
  }

  /// Ends the hold: no timer, nothing shown as added.
  void _endHold() {
    _rest?.cancel();
    _rest = null;
    _rested = false;
    _added.clear();
  }

  /// The taps rested: the row moves to the caller's chips. Seen chips that
  /// are gone fold away while the others slide up; new ones fade in. Runs
  /// while the row builds (see [_rested]).
  void _moveOn() {
    _endHold();
    final merged = _mergeLeaving(_present(widget.chips));
    _entries = merged;
    final round = ++_exitRound;
    if (_exit.value != 0) _exit.value = 0;
    if (!merged.any((e) => e.leaving)) return;
    final run = _reduceMotion
        ? _exit.animateTo(
            1,
            duration: AvoMotion.fadeReduced,
            curve: Curves.easeOut,
          )
        : _exit.animateWith(
            SpringSimulation(
              AvoMotion.standard,
              0,
              1,
              0,
              snapToEnd: true,
              tolerance: _appearTolerance,
            ),
          );
    run.then((_) {
      if (!mounted || round != _exitRound) return;
      setState(() {
        _entries = [
          for (final e in _entries)
            if (!e.leaving) e,
        ];
        // With Reduce Motion the chips behind jump now: a short calm.
        if (_reduceMotion) {
          _calm?.cancel();
          _calm = Timer(_jumpCalm, () {
            _calm = null;
            if (mounted) setState(() {});
          });
        }
      });
      _exit.value = 0;
    });
  }

  /// [next] with the held chips that are gone and were seen, as leaving
  /// entries: each keeps its place right after the chip before it, so
  /// nothing jumps while it folds.
  List<_Entry> _mergeLeaving(List<_Entry> next) {
    final nextIds = {for (final e in next) e.id};
    final held = [
      for (final e in _entries)
        if (!e.leaving) e,
    ];
    final merged = <_Entry>[];
    var i = 0;
    void flushLeaving() {
      for (; i < held.length && !nextIds.contains(held[i].id); i++) {
        if (_laidOut.contains(held[i].id)) {
          merged.add(_Entry(held[i].data, leaving: true));
        }
      }
    }

    flushLeaving();
    for (final entry in next) {
      merged.add(entry);
      if (i < held.length && held[i].id == entry.id) {
        i++;
        flushLeaving();
      }
    }
    // Held chips after one that moved ahead.
    for (; i < held.length; i++) {
      if (!nextIds.contains(held[i].id) && _laidOut.contains(held[i].id)) {
        merged.add(_Entry(held[i].data, leaving: true));
      }
    }
    return merged;
  }

  @override
  Widget build(BuildContext context) {
    // The rest ran out and the caller did not rebuild (didUpdateWidget).
    if (_rested) _moveOn();
    if (_entries.isEmpty) return const SizedBox.shrink();
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: widget.semanticLabel,
      child: LayoutBuilder(
        builder: (context, constraints) => AnimatedBuilder(
          animation: _exit,
          builder: (context, _) => _row(context, constraints.maxWidth),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, double maxWidth) {
    final bounded = maxWidth.isFinite;
    final placed = _place(context, maxWidth);
    _laidOut = {for (final p in placed) p.entry.id};
    final last = placed.length - 1;
    final presence = 1 - _exit.value;
    // Absorb, not ignore: a touch must not fall through to the list behind.
    // Always this widget, so no chip is re-created.
    return AbsorbPointer(
      absorbing: _moving,
      child: Row(
        mainAxisSize: bounded ? MainAxisSize.max : MainAxisSize.min,
        children: [
          for (var i = 0; i < placed.length; i++)
            // Keyed by id: a chip keeps its element (and native glass) while
            // others come and go and while its text changes.
            Flexible(
              key: ValueKey<String>(placed[i].entry.id),
              // Only the last chip may shrink: a lone chip that does not fit
              // wraps instead of overflowing.
              flex: bounded && i == last ? 1 : 0,
              child: Padding(
                padding: EdgeInsetsDirectional.only(start: placed[i].gap),
                // Always this Align: a chip turning into a leaving one keeps
                // its element.
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  widthFactor: placed[i].widthFactor,
                  heightFactor: 1,
                  child: IgnorePointer(
                    ignoring: placed[i].entry.leaving,
                    child: ExcludeSemantics(
                      excluding: placed[i].entry.leaving,
                      child: _SuggestionChip(
                        data: placed[i].entry.data,
                        added: _added.contains(placed[i].entry.id),
                        presence: placed[i].entry.leaving ? presence : 1,
                        onTap: _tap,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// The entries shown in [maxWidth], in order while they fit completely
  /// (at least one), with their gaps. A leaving entry takes its share of the
  /// width (and of a gap) as it folds; with Reduce Motion it keeps it until
  /// it is gone.
  List<_Placed> _place(BuildContext context, double maxWidth) {
    final metrics = _ChipMetrics.of(context);
    final style = metrics.measureStyle(context);
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    );
    final folding = _reduceMotion ? 1.0 : 1 - _exit.value;
    try {
      final out = <_Placed>[];
      var used = 0.0;
      var widestBefore = 0.0;
      for (final entry in _entries) {
        final factor = entry.leaving ? folding : 1.0;
        // A gap counts as much as the chips on both sides of it: one that
        // folds takes its gap with it, also when it comes first.
        final gap = out.isEmpty
            ? 0.0
            : _chipGap * math.min(factor, widestBefore);
        painter.text = TextSpan(text: entry.data.label, style: style);
        painter.layout();
        final width = metrics.chipWidth(painter.maxIntrinsicWidth) * factor;
        final next = used + gap + width;
        if (out.isNotEmpty && maxWidth.isFinite && next > maxWidth) break;
        out.add((entry: entry, gap: gap, widthFactor: factor));
        used = next;
        widestBefore = math.max(widestBefore, factor);
      }
      return out;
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
  const _SuggestionChip({
    required this.data,
    required this.added,
    required this.presence,
    required this.onTap,
  });

  final SuggestionChipData data;

  /// Tapped during the row's hold: a check, inert.
  final bool added;

  /// 1, or falling to 0 while the chip leaves after a hold.
  final double presence;

  final ValueChanged<SuggestionChipData> onTap;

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
    // Only a new chip appears; new text in an existing chip does not.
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
    final added = widget.added;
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
                added ? AvoIcons.check : data.icon ?? AvoIcons.plus,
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

    // An added chip takes no taps: same widgets, no callbacks, so the
    // native glass stays.
    final onTap = added ? null : () => widget.onTap(data);
    final onLongPress = added ? null : data.onLongPress;
    final longPressLabel = data.longPressLabel;
    final label = added
        ? data.addedSemanticLabel ?? data.label
        : data.semanticLabel;
    final presence = widget.presence;
    return Semantics(
      container: true,
      button: !added,
      label: badge == null ? label : '$label, ${data.semanticBadge ?? badge}',
      onTap: onTap,
      onLongPress: onLongPress,
      customSemanticsActions: onLongPress != null && longPressLabel != null
          ? {CustomSemanticsAction(label: longPressLabel): onLongPress}
          : null,
      excludeSemantics: true,
      child: AnimatedBuilder(
        animation: _appear,
        child: GestureDetector(
          excludeFromSemantics: true,
          onLongPress: onLongPress,
          child: PressableScale(onPressed: onTap, child: chip),
        ),
        // Always Opacity + Transform, also at rest, so the subtree (and the
        // native glass in it) is never re-created. Leaving takes the way in
        // back.
        builder: (context, child) {
          final t = math.min(_appear.value, presence);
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
