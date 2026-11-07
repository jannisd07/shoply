import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:shoply/core/design/design.dart';

/// One bar of [AvoBarChart].
@immutable
class BarDatum {
  const BarDatum({
    required this.label,
    required this.value,
    required this.valueLabel,
    this.highlighted = false,
  });

  /// Below the bar ("Nov").
  final String label;

  /// Height relative to the largest value; negative counts as 0.
  final double value;

  /// Above the bar ("183 €").
  final String valueLabel;

  /// The current period: drawn in the accent colour (D2).
  final bool highlighted;
}

/// Simple bar chart (D2 "Ausgaben im Vergleich"), used by Home, Verlauf and
/// Kalorien.
///
/// - Bars grow from the bottom, radius 8, inactive in `fill`, the highlighted
///   one in `tintFill`; value above, label below, tabular figures.
/// - Text never sits in a fixed height: only the bar area has a height.
/// - From AX1, or when a bar would be narrower than 28 pt, the chart becomes
///   a plain list ("Nov · 183 €"), which reads better than tiny bars.
/// - VoiceOver: one element with [semanticLabel] and every value.
class AvoBarChart extends StatelessWidget {
  const AvoBarChart({
    super.key,
    required this.bars,
    required this.semanticLabel,
    this.barAreaHeight = 112,
  });

  final List<BarDatum> bars;

  /// Summary for VoiceOver, e.g. "Ausgaben der letzten 6 Monate".
  final String semanticLabel;

  /// Height of the tallest bar (D2: 112).
  final double barAreaHeight;

  static const double _minBarWidth = 28;
  static const double _gap = 8;

  @override
  Widget build(BuildContext context) {
    final values = bars.map((b) => '${b.label} ${b.valueLabel}').join(', ');
    return Semantics(
      container: true,
      label: '$semanticLabel: $values',
      excludeSemantics: true,
      child: LayoutBuilder(builder: (context, constraints) {
        final n = math.max(bars.length, 1);
        final barWidth = (constraints.maxWidth - _gap * (n - 1)) / n;
        if (context.isAccessibilityText || barWidth < _minBarWidth) {
          return _AsList(bars: bars);
        }
        return _AsBars(bars: bars, height: barAreaHeight);
      }),
    );
  }
}

class _AsBars extends StatelessWidget {
  const _AsBars({required this.bars, required this.height});

  final List<BarDatum> bars;
  final double height;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final maxValue =
        bars.fold<double>(0, (m, b) => math.max(m, math.max(b.value, 0)));
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < bars.length; i++) ...[
          if (i > 0) const SizedBox(width: AvoBarChart._gap),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  bars[i].valueLabel,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.visible,
                  softWrap: false,
                  style: context.text(
                    AvoTextStyle.caption2,
                    color: bars[i].highlighted
                        ? colors.tint
                        : colors.secondaryLabel,
                    tabular: true,
                  ),
                ),
                const SizedBox(height: AvoSpacing.xs),
                Container(
                  height: maxValue <= 0
                      ? AvoSpacing.xs
                      : math.max(
                          AvoSpacing.xs,
                          height * math.max(bars[i].value, 0) / maxValue,
                        ),
                  decoration: BoxDecoration(
                    color: bars[i].highlighted ? colors.tintFill : colors.fill,
                    borderRadius: BorderRadius.circular(8), // D2
                  ),
                ),
                const SizedBox(height: AvoSpacing.xs),
                Text(
                  bars[i].label,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text(
                    AvoTextStyle.caption1,
                    color: bars[i].highlighted
                        ? colors.label
                        : colors.secondaryLabel,
                    weight: bars[i].highlighted ? FontWeight.w600 : null,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _AsList extends StatelessWidget {
  const _AsList({required this.bars});

  final List<BarDatum> bars;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final b in bars)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AvoSpacing.xs),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: AvoSpacing.s,
              children: [
                Text(b.label,
                    style: context.text(AvoTextStyle.subhead,
                        weight: b.highlighted ? FontWeight.w600 : null)),
                Text(b.valueLabel,
                    style: context.text(AvoTextStyle.subhead,
                        color: b.highlighted ? colors.tint : colors.label,
                        tabular: true)),
              ],
            ),
          ),
      ],
    );
  }
}
