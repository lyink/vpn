import 'dart:math';

import 'package:flutter/material.dart';

import '../core/theme.dart';

/// The shield outline, drawn in a 48 by 64 box.
Path shieldPath() => Path()
  ..moveTo(24, 2)
  ..cubicTo(38, 12, 44, 22, 44, 32)
  ..cubicTo(44, 42, 38, 52, 24, 62)
  ..cubicTo(10, 52, 4, 42, 4, 32)
  ..cubicTo(4, 22, 10, 12, 24, 2)
  ..close();

Path shieldCore() => Path()
  ..moveTo(24, 14)
  ..cubicTo(30, 20, 32, 26, 32, 32)
  ..cubicTo(32, 38, 30, 44, 24, 50)
  ..cubicTo(18, 44, 16, 38, 16, 32)
  ..cubicTo(16, 26, 18, 20, 24, 14)
  ..close();

/// Places round beads along a path.
void beadsAlong(Canvas canvas, Path path, double gap, double radius, Color color) {
  final paint = Paint()..color = color;
  for (final metric in path.computeMetrics()) {
    final n = max(1, (metric.length / gap).round());
    for (var i = 0; i < (metric.isClosed ? n : n + 1); i++) {
      final at = metric.getTangentForOffset(min(metric.length * i / n, metric.length));
      if (at != null) canvas.drawCircle(at.position, radius, paint);
    }
  }
}

/// The NgaoVPN logo mark.
class ShieldMark extends StatelessWidget {
  const ShieldMark({super.key, this.width = 24, this.beads = NgaoColors.emerald});
  final double width;
  final Color beads;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size(width, width * 4 / 3), painter: _MarkPainter(beads));
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter(this.beads);
  final Color beads;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 48);
    canvas.drawPath(shieldPath(), Paint()..color = NgaoColors.emerald);
    canvas.drawPath(shieldCore(), Paint()..color = NgaoColors.navy);
    final bead = Paint()..color = beads;
    for (final y in [23.0, 32.0, 41.0]) {
      canvas.drawCircle(Offset(24, y), 2.5, bead);
    }
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.beads != beads;
}

/// The outlined shield, for the connect button and the Premium tab.
class ShieldIcon extends StatelessWidget {
  const ShieldIcon({super.key, required this.color, this.width = 42, this.stroke = 4});
  final Color color;
  final double width, stroke;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size(width, width * 4 / 3), painter: _IconPainter(color, stroke));
}

class _IconPainter extends CustomPainter {
  const _IconPainter(this.color, this.stroke);
  final Color color;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 48);
    canvas.drawPath(
        shieldPath(),
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeJoin = StrokeJoin.round);
    canvas.drawPath(shieldCore(), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_IconPainter old) => old.color != color || old.stroke != stroke;
}

/// A ring of [count] beads. [shown] of them are drawn, starting at [turn].
void beadRing(Canvas canvas, Offset center, double radius, int count, double bead, Color color,
    {double turn = 0, int? shown}) {
  final paint = Paint()..color = color;
  for (var i = 0; i < (shown ?? count); i++) {
    final a = 2 * pi * (turn + i / count);
    canvas.drawCircle(center + Offset(cos(a), sin(a)) * radius, bead, paint);
  }
}

class BeadRingBox extends StatelessWidget {
  const BeadRingBox({super.key, required this.size, required this.color, this.count = 34, this.bead = 2.5, this.child});
  final double size, bead;
  final int count;
  final Color color;
  final Widget? child;

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _RingPainter(color, count, bead),
        child: SizedBox.square(dimension: size, child: Center(child: child)),
      );
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.color, this.count, this.bead);
  final Color color;
  final int count;
  final double bead;

  @override
  void paint(Canvas canvas, Size size) =>
      beadRing(canvas, size.center(Offset.zero), size.width / 2 - bead, count, bead, color);

  @override
  bool shouldRepaint(_RingPainter old) => old.color != color || old.count != count || old.bead != bead;
}

/// The moving rings around the connect button and on the splash screen.
class LiveRings extends StatefulWidget {
  const LiveRings({super.key, required this.mode, required this.size, required this.idle, this.child});
  final RingMode mode;
  final double size;
  final Color idle;
  final Widget? child;

  @override
  State<LiveRings> createState() => _LiveRingsState();
}

enum RingMode { idle, working, on }

class _LiveRingsState extends State<LiveRings> with SingleTickerProviderStateMixin {
  // One slow loop drives both the spin and the pulse.
  late final AnimationController _loop = AnimationController(vsync: this, duration: const Duration(seconds: 24));

  void _sync() {
    final still = MediaQuery.disableAnimationsOf(context);
    if (widget.mode == RingMode.idle || still) {
      _loop.stop();
    } else if (!_loop.isAnimating) {
      _loop.repeat();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(LiveRings old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: CustomPaint(
          painter: _LivePainter(_loop, widget.mode, widget.idle),
          child: SizedBox.square(dimension: widget.size, child: Center(child: widget.child)),
        ),
      );
}

class _LivePainter extends CustomPainter {
  _LivePainter(this.loop, this.mode, this.idle) : super(repaint: loop);
  final AnimationController loop;
  final RingMode mode;
  final Color idle;

  @override
  void paint(Canvas canvas, Size size) {
    // The design is drawn at 260, with rings at 90, 106 and 122.
    canvas.scale(size.width / 260);
    const c = Offset(130, 130);
    final t = loop.value;
    switch (mode) {
      case RingMode.idle:
        beadRing(canvas, c, 90, 36, 3.25, idle);
      case RingMode.working:
        beadRing(canvas, c, 90, 36, 3.25, NgaoColors.gold, turn: t * 10, shown: 12);
      case RingMode.on:
        final beat = loop.isAnimating ? (t * 9) % 1 : .5;
        final alpha = ((1 - beat) * 140).round() + 12;
        beadRing(canvas, c, 104 + 28 * beat, 64, 1.75, NgaoColors.emerald.withAlpha(alpha));
        beadRing(canvas, c, 106, 48, 2.5, NgaoColors.emerald.withAlpha(166));
        beadRing(canvas, c, 90, 36, 3.25, NgaoColors.emerald, turn: t * 2);
    }
  }

  @override
  bool shouldRepaint(_LivePainter old) => old.mode != mode || old.idle != idle;
}
