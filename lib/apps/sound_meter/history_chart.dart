import 'package:flutter/material.dart';

import 'level_processor.dart';

/// Minimal line chart of the last [window] of levels, with a threshold line.
class HistoryChart extends StatelessWidget {
  const HistoryChart({
    super.key,
    required this.points,
    required this.threshold,
    required this.now,
    this.window = const Duration(minutes: 5),
    this.minDb = 30,
    this.maxDb = 120,
  });

  final List<HistoryPoint> points;
  final double threshold;
  final DateTime now;
  final Duration window;
  final double minDb;
  final double maxDb;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final labelStyle = Theme.of(context)
        .textTheme
        .labelSmall
        ?.copyWith(color: colors.onSurfaceVariant);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: CustomPaint(
            painter: _ChartPainter(
              points: points,
              threshold: threshold,
              now: now,
              window: window,
              minDb: minDb,
              maxDb: maxDb,
              line: colors.primary,
              alert: colors.error,
              grid: colors.outlineVariant,
              label: labelStyle ?? const TextStyle(fontSize: 11),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('-${window.inMinutes} min', style: labelStyle),
            Text('now', style: labelStyle),
          ],
        ),
      ],
    );
  }
}

class _ChartPainter extends CustomPainter {
  _ChartPainter({
    required this.points,
    required this.threshold,
    required this.now,
    required this.window,
    required this.minDb,
    required this.maxDb,
    required this.line,
    required this.alert,
    required this.grid,
    required this.label,
  });

  final List<HistoryPoint> points;
  final double threshold;
  final DateTime now;
  final Duration window;
  final double minDb;
  final double maxDb;
  final Color line;
  final Color alert;
  final Color grid;
  final TextStyle label;

  double _y(double db, Size size) {
    final t = ((db - minDb) / (maxDb - minDb)).clamp(0.0, 1.0);
    return size.height * (1 - t);
  }

  double _x(DateTime time, Size size) {
    final age = now.difference(time).inMilliseconds / window.inMilliseconds;
    return size.width * (1 - age.clamp(0.0, 1.0));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;

    // Horizontal grid every 20 dB, with labels.
    for (var db = (minDb / 20).ceil() * 20.0; db <= maxDb; db += 20) {
      final y = _y(db, size);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
      final tp = TextPainter(
        text: TextSpan(text: db.toStringAsFixed(0), style: label),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(2, y - tp.height - 1));
    }

    // Dashed threshold line.
    final ty = _y(threshold, size);
    final dashPaint = Paint()
      ..color = alert
      ..strokeWidth = 1.5;
    for (var x = 0.0; x < size.width; x += 10) {
      canvas.drawLine(Offset(x, ty), Offset(x + 5, ty), dashPaint);
    }

    if (points.length < 2) return;

    final path = Path();
    for (var i = 0; i < points.length; i++) {
      final p = Offset(_x(points[i].time, size), _y(points[i].level, size));
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }

    // Soft fill under the line.
    final fill = Path.from(path)
      ..lineTo(_x(points.last.time, size), size.height)
      ..lineTo(_x(points.first.time, size), size.height)
      ..close();
    canvas.drawPath(fill, Paint()..color = line.withValues(alpha: 0.12));

    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _ChartPainter old) => true;
}
