import 'dart:ui' show PointMode;

import 'package:flutter/material.dart';

/// Land as dots, from 130°W to 155°E and from 76°N down. Each dot is 6 wide in
/// a 390-wide drawing. Made from Natural Earth's public-domain land outline.
const _rows = [
  '.##.....#........########.................#.....#######..........',
  '##.###.##.#.##...#######..........###......#.####################',
  '###########.##....##....###.....##.###.##########################',
  '########....##.....#...........###.##############################',
  '##########..####............#..#..###########################....',
  '###########.#####..........###.###############################...',
  '.##############..#...........################################....',
  '.#############..............##..#.##...#.###################..#..',
  '.############..............###....#.#####.##############..#......',
  '..##########................####......###################...#....',
  '...######..................##############################........',
  '.....##...................###############..##############........',
  '......#..#................############.####...###..###...........',
  '.......###................################....##...###...#.......',
  '..........#...............##############.......#.....##..........',
  '............####...........##############...........#............',
  '............######..............########.........................',
  '...........########.............#######.............#..#.........',
  '...........##########...........#######..............#.......##..',
  '............##########...........######........................#.',
  '............#########...........#######....................##....',
  '..............#######...........######..#.................#####..',
  '..............######.............#####..#...............########.',
  '.............######..............####...................#########',
  '.............#####................##....................#########',
  '.............####............................................###.',
  '.............##..................................................',
  '.............##..................................................',
  '............##...............................#...................',
];

final List<Offset> _land = [
  for (var r = 0; r < _rows.length; r++)
    for (var c = 0; c < _rows[r].length; c++)
      if (_rows[r][c] == '#') Offset(c * 6 + 3, r * 6 + 3),
];

/// Where a place falls on the map, in the 390-wide drawing.
Offset mapPoint(double lon, double lat) => Offset((lon + 130) / 285 * 390, (76 - lat) / 4.385 * 6);

class WorldMap extends StatelessWidget {
  const WorldMap({super.key, required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => RepaintBoundary(child: CustomPaint(painter: _MapPainter(color)));
}

class _MapPainter extends CustomPainter {
  const _MapPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 390);
    canvas.drawPoints(
        PointMode.points,
        _land,
        Paint()
          ..color = color
          ..strokeWidth = 3.4
          ..strokeCap = StrokeCap.round);
  }

  @override
  bool shouldRepaint(_MapPainter old) => old.color != color;
}

/// The marker for the chosen server, with beads leading to the button.
class ServerLink extends StatelessWidget {
  const ServerLink({super.key, required this.lon, required this.lat, required this.color, required this.end});
  final double lon, lat;
  final Color color;

  /// Where the beads stop, in the 390-wide drawing.
  final Offset end;

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _LinkPainter(mapPoint(lon, lat), end, color));
}

class _LinkPainter extends CustomPainter {
  const _LinkPainter(this.from, this.end, this.color);
  final Offset from, end;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 390);
    final paint = Paint()..color = color;
    final path = Path()
      ..moveTo(from.dx, from.dy)
      ..quadraticBezierTo(from.dx, from.dy + 46, end.dx, end.dy);
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 7) {
        canvas.drawCircle(m.getTangentForOffset(d)!.position, 1.25, paint);
      }
    }
    canvas.drawCircle(from, 9, Paint()..color = color.withAlpha(71));
    canvas.drawCircle(from, 4.5, paint);
  }

  @override
  bool shouldRepaint(_LinkPainter old) => old.from != from || old.end != end || old.color != color;
}
