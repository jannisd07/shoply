import 'dart:math' as math;

import 'package:flutter/cupertino.dart';

import 'package:shoply/core/design/design.dart';

/// One weigh-in on the chart.
@immutable
class WeightPoint {
  const WeightPoint(this.date, this.kg);

  final DateTime date;
  final double kg;
}

/// Height of the plot (S16: 180).
const double _kChartHeight = 180; // D2
const double _kLineWidth = 2; // D2
const double _kDotRadius = 3; // D2
const double _kLastDotRadius = 4.5; // D2
const double _kDash = 4; // D2
const double _kGap = 4; // D2
const double _kHairline = 0.5; // D2

/// Tick steps in kg, smallest first; the first that fits the height wins.
const List<double> _kSteps = [0.5, 1, 2, 5, 10, 20, 50];

/// Weight over time (S16): straight 2 pt segments, x by date (gaps stay
/// gaps), round y ticks at the right edge, a dashed line for the target.
///
/// Hand-drawn: the project has no chart package. Needs at least two points;
/// the screen shows a sentence instead below that.
class WeightChart extends StatelessWidget {
  const WeightChart({
    super.key,
    required this.points,
    this.targetKg,
    required this.targetLabel,
    required this.formatKg,
    required this.axisText,
  });

  /// Oldest first.
  final List<WeightPoint> points;

  /// The goal weight, drawn as a dashed line when given.
  final double? targetKg;

  /// "Ziel 70,0 kg", written over the dashed line.
  final String targetLabel;

  /// Formats a tick or label value ("72,4").
  final String Function(double kg) formatKg;

  /// From AX1 on the axes are this text line under the chart instead of tick
  /// labels that grow with the text size ("70 bis 74 kg").
  final String axisText;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final ax = context.isAccessibilityText;
    final tick = context.text(
      AvoTextStyle.caption1,
      color: colors.secondaryLabel,
      tabular: true,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: _kChartHeight,
          width: double.infinity,
          child: CustomPaint(
            painter: _WeightChartPainter(
              points: points,
              targetKg: targetKg,
              targetLabel: ax ? '' : targetLabel,
              formatKg: formatKg,
              showTicks: !ax,
              lineColor: colors.label,
              gridColor: colors.separator,
              targetColor: colors.secondaryLabel,
              tickStyle: tick,
            ),
          ),
        ),
        if (ax) ...[
          const SizedBox(height: AvoSpacing.s),
          Text(
            axisText,
            style: context.text(
              AvoTextStyle.footnote,
              color: colors.secondaryLabel,
            ),
          ),
        ],
      ],
    );
  }
}

class _WeightChartPainter extends CustomPainter {
  _WeightChartPainter({
    required this.points,
    required this.targetKg,
    required this.targetLabel,
    required this.formatKg,
    required this.showTicks,
    required this.lineColor,
    required this.gridColor,
    required this.targetColor,
    required this.tickStyle,
  });

  final List<WeightPoint> points;
  final double? targetKg;
  final String targetLabel;
  final String Function(double) formatKg;
  final bool showTicks;
  final Color lineColor;
  final Color gridColor;
  final Color targetColor;
  final TextStyle tickStyle;

  TextPainter _text(String text, [TextStyle? style]) =>
      TextPainter(text: TextSpan(text: text, style: style ?? tickStyle), textDirection: TextDirection.ltr, maxLines: 1)
        ..layout();

  /// Whether the polyline through [spots] passes through [rect].
  static bool _touches(List<Offset> spots, Rect rect) {
    for (var i = 0; i < spots.length - 1; i++) {
      for (var t = 0; t <= 16; t++) {
        if (rect.contains(Offset.lerp(spots[i], spots[i + 1], t / 16)!)) return true;
      }
    }
    return false;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    final target = targetKg;
    final kgs = [for (final p in points) p.kg, if (target != null) target];
    final lo = kgs.reduce(math.min), hi = kgs.reduce(math.max);

    final probe = _text('00,0');
    final labelHeight = probe.height;
    final padV = labelHeight / 2 + 2;
    final plotHeight = size.height - 2 * padV;
    final maxTicks = math.max(2, (plotHeight / (labelHeight * 2)).floor());

    // Round steps: the smallest that keeps the tick count readable.
    var step = _kSteps.last;
    for (final s in _kSteps) {
      final first = (lo / s).floor() * s;
      final last = (hi / s).ceil() * s;
      if ((last - first) / s + 1 <= maxTicks) {
        step = s;
        break;
      }
    }
    final yMin = (lo / step).floor() * step;
    var yMax = (hi / step).ceil() * step;
    if (yMax - yMin < step) yMax = yMin + step;

    final ticks = <double>[for (var v = yMin; v <= yMax + 1e-9; v += step) v];
    final labels = [for (final t in ticks) _text(formatKg(t))];
    final gutter = showTicks ? labels.map((l) => l.width).reduce(math.max) + AvoSpacing.s : 0.0;
    final plotWidth = size.width - gutter;

    double yFor(double kg) => padV + plotHeight - (kg - yMin) / (yMax - yMin) * plotHeight;

    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = _kHairline;
    for (var i = 0; i < ticks.length; i++) {
      final y = yFor(ticks[i]);
      canvas.drawLine(Offset(0, y), Offset(plotWidth, y), grid);
      if (showTicks) {
        labels[i].paint(canvas, Offset(size.width - labels[i].width, y - labels[i].height / 2));
      }
    }

    final t0 = points.first.date.millisecondsSinceEpoch;
    final span = math.max(1, points.last.date.millisecondsSinceEpoch - t0);
    // Room for the dots at both ends.
    const inset = _kLastDotRadius;
    double xFor(DateTime d) => inset + (d.millisecondsSinceEpoch - t0) / span * (plotWidth - 2 * inset);

    if (target != null) {
      final y = yFor(target);
      final dash = Paint()
        ..color = targetColor
        ..strokeWidth = 1;
      for (var x = 0.0; x < plotWidth; x += _kDash + _kGap) {
        canvas.drawLine(Offset(x, y), Offset(math.min(x + _kDash, plotWidth), y), dash);
      }
      if (targetLabel.isNotEmpty) {
        final label = _text(targetLabel, tickStyle.copyWith(color: targetColor));
        final spots = [for (final p in points) Offset(xFor(p.date), yFor(p.kg))];
        // Left or right end, above or below the line: the first spot that
        // touches neither the curve nor the edge.
        Offset? at;
        for (final right in [false, true]) {
          for (final above in [true, false]) {
            final left = right ? plotWidth - label.width : 0.0;
            final top = above ? y - label.height - 2 : y + 2;
            if (top < 0 || top + label.height > size.height) continue;
            final rect = Rect.fromLTWH(left, top, label.width, label.height).inflate(_kLastDotRadius);
            if (_touches(spots, rect)) continue;
            at ??= Offset(left, top);
          }
        }
        if (at != null) label.paint(canvas, at);
      }
    }

    final path = Path();
    for (var i = 0; i < points.length; i++) {
      final o = Offset(xFor(points[i].date), yFor(points[i].kg));
      if (i == 0) {
        path.moveTo(o.dx, o.dy);
      } else {
        path.lineTo(o.dx, o.dy);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = lineColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = _kLineWidth
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
    final dot = Paint()..color = lineColor;
    for (var i = 0; i < points.length; i++) {
      final last = i == points.length - 1;
      canvas.drawCircle(Offset(xFor(points[i].date), yFor(points[i].kg)), last ? _kLastDotRadius : _kDotRadius, dot);
    }
  }

  @override
  bool shouldRepaint(covariant _WeightChartPainter old) =>
      old.points != points ||
      old.targetKg != targetKg ||
      old.targetLabel != targetLabel ||
      old.lineColor != lineColor ||
      old.gridColor != gridColor ||
      old.tickStyle != tickStyle;
}
