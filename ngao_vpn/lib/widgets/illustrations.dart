import 'package:flutter/material.dart';

import '../core/theme.dart';
import 'beads.dart';

/// The three onboarding drawings, each in a 390 by 330 box.
class OnboardingArt extends StatelessWidget {
  const OnboardingArt(this.index, {super.key});
  final int index;

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _ArtPainter(index, context.c));
}

class _ArtPainter extends CustomPainter {
  const _ArtPainter(this.index, this.c);
  final int index;
  final NgaoColors c;

  static const _green = NgaoColors.emerald;

  Paint _fill(Color color) => Paint()..color = color;
  Paint _line(Color color, double width) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  @override
  void paint(Canvas canvas, Size size) {
    switch (index) {
      case 0:
        _shield(canvas);
      case 1:
        _globe(canvas);
      default:
        _bus(canvas);
    }
  }

  void _shield(Canvas canvas) {
    void dots(double x1, double x2, double y, Color color, double r) => beadsAlong(
        canvas,
        Path()
          ..moveTo(x1, y)
          ..lineTo(x2, y),
        14,
        r,
        color);
    for (final (y, inset) in [(90.0, 22.0), (165.0, 0.0), (240.0, 22.0)]) {
      dots(24, 90 + inset, y, c.soft, 3);
      dots(300 - inset, 366, y, _green, 3.5);
    }
    canvas.save();
    canvas.translate(99, 37);
    canvas.scale(4);
    canvas.drawPath(shieldPath(), _fill(c.card));
    canvas.drawPath(shieldPath(), _line(_green, 1.6));
    canvas.save();
    canvas.translate(24, 32);
    canvas.scale(.8);
    canvas.translate(-24, -32);
    beadsAlong(canvas, shieldPath(), 4.1, 1.05, _green);
    canvas.restore();
    canvas.drawRRect(
        RRect.fromRectAndRadius(const Rect.fromLTWH(15.5, 29, 17, 13), const Radius.circular(3)), _fill(_green));
    canvas.drawPath(
        Path()
          ..moveTo(19, 29)
          ..lineTo(19, 25.5)
          ..arcToPoint(const Offset(29, 25.5), radius: const Radius.circular(5))
          ..lineTo(29, 29),
        _line(_green, 2.6));
    canvas.drawLine(const Offset(24, 34), const Offset(24, 37), _line(NgaoColors.navy, 2.6));
    canvas.restore();
  }

  void _globe(Canvas canvas) {
    canvas.translate(20, 0);
    const o = Offset(175, 168);
    canvas.drawCircle(o, 128, _fill(c.card));
    final faint = c.soft.withAlpha(140);
    for (final w in [256.0, 168.0, 68.0]) {
      beadsAlong(canvas, Path()..addOval(Rect.fromCenter(center: o, width: w, height: 256)), 10, 2, faint);
    }
    for (final (x1, x2, y) in [(47.0, 303.0, 168.0), (64.0, 286.0, 104.0), (64.0, 286.0, 232.0)]) {
      beadsAlong(
          canvas,
          Path()
            ..moveTo(x1, y)
            ..lineTo(x2, y),
          10,
          2,
          faint);
    }
    const hub = Offset(196, 196);
    for (final (bend, to) in const [
      (Offset(150, 96), Offset(98, 118)),
      (Offset(214, 74), Offset(252, 88)),
      (Offset(262, 150), Offset(282, 188)),
      (Offset(176, 236), Offset(150, 252)),
    ]) {
      canvas.drawPath(
          Path()
            ..moveTo(hub.dx, hub.dy)
            ..quadraticBezierTo(bend.dx, bend.dy, to.dx, to.dy),
          _line(_green, 5));
      canvas.drawCircle(to, 8, _fill(c.bg));
      canvas.drawCircle(to, 8, _line(_green, 5));
    }
    canvas.drawCircle(hub, 17, _fill(NgaoColors.gold));
    canvas.drawPath(
        Path()
          ..moveTo(198, 186)
          ..lineTo(191, 197)
          ..lineTo(200, 197)
          ..lineTo(197, 206),
        _line(NgaoColors.navy, 3));
  }

  void _bus(Canvas canvas) {
    canvas.drawCircle(const Offset(292, 92), 40, _fill(NgaoColors.gold));
    canvas.drawPath(
        Path()
          ..moveTo(0, 226)
          ..lineTo(96, 118)
          ..quadraticBezierTo(106, 108, 122, 108)
          ..lineTo(176, 108)
          ..quadraticBezierTo(190, 108, 200, 118)
          ..lineTo(330, 236)
          ..lineTo(0, 236)
          ..close(),
        _fill(c.card));
    canvas.drawPath(
        Path()
          ..moveTo(210, 236)
          ..lineTo(300, 172)
          ..quadraticBezierTo(312, 164, 326, 172)
          ..lineTo(390, 222)
          ..lineTo(390, 236)
          ..close(),
        _fill(c.line));
    canvas.drawLine(const Offset(3, 288), const Offset(387, 288), _line(c.line, 6));
    canvas.drawPath(
        Path()
          ..moveTo(150, 98)
          ..arcToPoint(const Offset(226, 98), radius: const Radius.circular(54))
          ..moveTo(166, 116)
          ..arcToPoint(const Offset(210, 116), radius: const Radius.circular(32)),
        _line(_green, 7));
    canvas.drawCircle(const Offset(188, 134), 6, _fill(_green));
    canvas.drawPath(
        Path()
          ..moveTo(78, 268)
          ..lineTo(78, 176)
          ..quadraticBezierTo(78, 152, 102, 152)
          ..lineTo(262, 152)
          ..quadraticBezierTo(280, 152, 288, 168)
          ..lineTo(306, 204)
          ..quadraticBezierTo(312, 212, 312, 224)
          ..lineTo(312, 268)
          ..quadraticBezierTo(312, 276, 304, 276)
          ..lineTo(86, 276)
          ..quadraticBezierTo(78, 276, 78, 268)
          ..close(),
        _fill(_green));
    final navy = _fill(NgaoColors.navy);
    canvas.drawRect(const Rect.fromLTRB(94, 172, 138, 208), navy);
    canvas.drawRect(const Rect.fromLTRB(150, 172, 194, 208), navy);
    canvas.drawPath(
        Path()
          ..moveTo(206, 172)
          ..lineTo(262, 172)
          ..lineTo(280, 208)
          ..lineTo(206, 208)
          ..close(),
        navy);
    beadsAlong(
        canvas,
        Path()
          ..moveTo(92, 226)
          ..lineTo(298, 226),
        13,
        3.5,
        NgaoColors.navy);
    canvas.drawLine(const Offset(302, 238), const Offset(308, 238), _line(NgaoColors.gold, 8));
    for (final x in [128.0, 262.0]) {
      canvas.drawCircle(Offset(x, 276), 24, _fill(c.bg));
      canvas.drawCircle(Offset(x, 276), 18, navy);
      canvas.drawCircle(Offset(x, 276), 6, _fill(_green));
    }
  }

  @override
  bool shouldRepaint(_ArtPainter old) => old.index != index || old.c != c;
}
