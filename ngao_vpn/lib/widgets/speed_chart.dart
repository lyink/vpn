import 'dart:math';

import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../state/vpn.dart';

/// Download as a line and upload as beads. Hold or drag to read a point.
class SpeedChart extends StatefulWidget {
  const SpeedChart({super.key, required this.points, required this.onPick, required this.label, required this.empty});
  final List<Speed> points;

  /// Gets the point under the finger, or null when it lifts.
  final ValueChanged<Speed?> onPick;
  final String label, empty;

  @override
  State<SpeedChart> createState() => _SpeedChartState();
}

class _SpeedChartState extends State<SpeedChart> {
  int? _at;

  void _pick(double x, double width) {
    final n = widget.points.length;
    if (n < 2) return;
    final i = ((x - 18) / (width - 36) * (n - 1)).round().clamp(0, n - 1).toInt();
    setState(() => _at = i);
    widget.onPick(widget.points[i]);
  }

  void _clear() {
    setState(() => _at = null);
    widget.onPick(null);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    if (widget.points.length < 2) {
      return SizedBox(height: 150, child: Center(child: Text(widget.empty, style: T.small(c.soft))));
    }
    return Semantics(
      label: widget.label,
      child: LayoutBuilder(
        builder: (context, box) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _pick(d.localPosition.dx, box.maxWidth),
          onTapUp: (_) => _clear(),
          onTapCancel: _clear,
          onHorizontalDragStart: (d) => _pick(d.localPosition.dx, box.maxWidth),
          onHorizontalDragUpdate: (d) => _pick(d.localPosition.dx, box.maxWidth),
          onHorizontalDragEnd: (_) => _clear(),
          onHorizontalDragCancel: _clear,
          child: CustomPaint(size: Size(box.maxWidth, 150), painter: _ChartPainter(widget.points, _at, c)),
        ),
      ),
    );
  }
}

class _ChartPainter extends CustomPainter {
  const _ChartPainter(this.points, this.at, this.c);
  final List<Speed> points;
  final int? at;
  final NgaoColors c;

  @override
  void paint(Canvas canvas, Size size) {
    const top = 20.0, left = 18.0;
    final bottom = size.height - 20, right = size.width - 18;
    final peak = points.fold(1.0, (m, s) => max(m, max(s.down, s.up))) * 1.15;
    double x(int i) => left + (right - left) * i / (points.length - 1);
    double y(double v) => bottom - (bottom - top) * v / peak;

    final grid = Paint()
      ..color = c.line
      ..strokeWidth = 1;
    for (final g in [top, (top + bottom) / 2, bottom]) {
      canvas.drawLine(Offset(left, g), Offset(right, g), grid);
    }

    final down = Path()..moveTo(x(0), y(points.first.down));
    final up = Path()..moveTo(x(0), y(points.first.up));
    for (var i = 1; i < points.length; i++) {
      down.lineTo(x(i), y(points[i].down));
      up.lineTo(x(i), y(points[i].up));
    }
    final area = Path.from(down)
      ..lineTo(right, bottom)
      ..lineTo(left, bottom)
      ..close();
    canvas.drawPath(area, Paint()..color = NgaoColors.emerald.withAlpha(33));
    canvas.drawPath(
        down,
        Paint()
          ..color = c.accentText
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round);
    final bead = Paint()..color = c.ink;
    for (final m in up.computeMetrics()) {
      for (var d = 0.0; d <= m.length; d += 7) {
        canvas.drawCircle(m.getTangentForOffset(d)!.position, 1.6, bead);
      }
    }

    final i = min(at ?? points.length - 1, points.length - 1);
    final p = Offset(x(i), y(points[i].down));
    canvas.drawLine(
        Offset(p.dx, top - 6),
        Offset(p.dx, bottom),
        Paint()
          ..color = c.soft
          ..strokeWidth = 1.5);
    canvas.drawCircle(p, 6, Paint()..color = c.card);
    canvas.drawCircle(
        p,
        6,
        Paint()
          ..color = c.accentText
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3);
  }

  @override
  bool shouldRepaint(_ChartPainter old) => old.points != points || old.at != at || old.c != c;
}
