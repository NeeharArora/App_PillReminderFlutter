import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../health.dart';
import '../models.dart';

/// Values over time. A second series is drawn with hollow points, so telling
/// the two apart never depends on colour.
class TrendChart extends StatelessWidget {
  const TrendChart({
    super.key,
    required this.times,
    required this.series,
    required this.ends,
    required this.summary,
    this.ticks,
    this.joined = true,
  });

  /// Oldest first, as are the values in each of [series].
  final List<DateTime> times;
  final List<List<double>> series;

  /// The labels under the first and the last point.
  final (String, String) ends;

  /// Read out in place of the picture.
  final String summary;

  /// Fixed values for the axis, or null to fit them to the data.
  final List<double>? ticks;

  /// False for points that don't follow from each other.
  final bool joined;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final all = series.expand((s) => s);
    return Semantics(
      label: summary,
      image: true,
      child: CustomPaint(
        size: const Size(double.infinity, 200),
        painter: _ChartPainter(
          this,
          ticks: ticks ?? axisTicks(all.reduce(min), all.reduce(max)),
          line: t.colorScheme.primary,
          grid: t.colorScheme.outlineVariant,
          background: t.colorScheme.surfaceContainerLow,
          text: t.textTheme.bodySmall!.copyWith(
            color: t.colorScheme.onSurfaceVariant,
          ),
          // Any larger and the labels leave no room for the chart.
          scaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4),
        ),
      ),
    );
  }
}

class _ChartPainter extends CustomPainter {
  _ChartPainter(
    this.chart, {
    required this.ticks,
    required this.line,
    required this.grid,
    required this.background,
    required this.text,
    required this.scaler,
  });

  final TrendChart chart;
  final List<double> ticks;
  final Color line;
  final Color grid;
  final Color background;
  final TextStyle text;
  final TextScaler scaler;

  @override
  void paint(Canvas canvas, Size size) {
    TextPainter label(String s) => TextPainter(
      text: TextSpan(text: s, style: text),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout();

    final names = [for (final v in ticks) label(formatNumber(v))];
    final start = label(chart.ends.$1), end = label(chart.ends.$2);
    final half = names.first.height / 2;
    final plot = Rect.fromLTRB(
      names.map((n) => n.width).reduce(max) + 8,
      half,
      size.width - 6,
      size.height - start.height - max(half, 6),
    );

    double y(double v) =>
        plot.bottom -
        (v - ticks.first) / (ticks.last - ticks.first) * plot.height;
    final first = chart.times.first;
    final span = chart.times.last.difference(first).inSeconds;
    double x(DateTime t) => span == 0
        ? plot.center.dx
        : plot.left +
              6 +
              t.difference(first).inSeconds / span * (plot.width - 12);

    final gridPaint = Paint()..color = grid;
    for (final (i, v) in ticks.indexed) {
      canvas.drawLine(
        Offset(plot.left, y(v)),
        Offset(plot.right, y(v)),
        gridPaint,
      );
      final n = names[i];
      n.paint(canvas, Offset(plot.left - 8 - n.width, y(v) - n.height / 2));
    }
    final under = size.height - start.height;
    start.paint(canvas, Offset(plot.left, under));
    end.paint(canvas, Offset(size.width - end.width, under));

    final stroke = Paint()
      ..color = line
      ..strokeWidth = 2
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    final radius = chart.times.length > 15 ? 3.0 : 4.5;
    for (final (i, values) in chart.series.indexed) {
      final points = [
        for (final (j, v) in values.indexed) Offset(x(chart.times[j]), y(v)),
      ];
      if (chart.joined) {
        canvas.drawPath(Path()..addPolygon(points, false), stroke);
      }
      for (final p in points) {
        canvas.drawCircle(
          p,
          radius,
          Paint()..color = i == 0 ? line : background,
        );
        if (i > 0) canvas.drawCircle(p, radius, stroke);
      }
    }
    for (final p in [...names, start, end]) {
      p.dispose();
    }
  }

  @override
  bool shouldRepaint(_ChartPainter old) => true;
}
