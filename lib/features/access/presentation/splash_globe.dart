import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../core/theme/app_tokens.dart';
import 'splash_land.dart';

const _turn = 2 * math.pi;
typedef _Point = (double x, double y, double z);

_Point _coordinates(double longitude, double latitude) {
  final lon = longitude * math.pi / 180;
  final lat = latitude * math.pi / 180;
  return (
    math.cos(lat) * math.sin(lon),
    math.sin(lat),
    math.cos(lat) * math.cos(lon),
  );
}

_Point _interpolate(_Point a, _Point b, double t) => (
  a.$1 + (b.$1 - a.$1) * t,
  a.$2 + (b.$2 - a.$2) * t,
  a.$3 + (b.$3 - a.$3) * t,
);

_Point _unit(_Point p) {
  final length = math.sqrt(p.$1 * p.$1 + p.$2 * p.$2 + p.$3 * p.$3);
  return (p.$1 / length, p.$2 / length, p.$3 / length);
}

final _continents = [
  for (final ring in splashLand)
    [for (final (lon, lat) in ring) _coordinates(lon, lat)],
];

final _grid = [
  for (var latitude = -60; latitude <= 60; latitude += 30)
    [
      for (var lon = -180; lon <= 180; lon += 6)
        _coordinates(lon.toDouble(), latitude.toDouble()),
    ],
  for (var longitude = -180; longitude < 180; longitude += 30)
    [
      for (var lat = -90; lat <= 90; lat += 6)
        _coordinates(longitude.toDouble(), lat.toDouble()),
    ],
];

// New York, Rotterdam, Cairo, Singapore, Santos, Cape Town, Sydney, Shanghai.
final _hubs = [
  for (final (lon, lat) in const [
    (-74.0, 40.7),
    (4.5, 51.9),
    (31.2, 30.0),
    (103.8, 1.3),
    (-46.3, -24.0),
    (18.4, -33.9),
    (151.2, -33.9),
    (121.5, 31.2),
  ])
    _coordinates(lon, lat),
];

final _routes = [
  for (final (from, to) in const [
    (0, 1),
    (0, 4),
    (1, 2),
    (2, 3),
    (4, 5),
    (5, 3),
    (3, 6),
    (3, 7),
    (7, 0),
  ])
    [
      for (var i = 0; i <= 36; i++)
        _unit(_interpolate(_hubs[from], _hubs[to], i / 36)),
    ],
];

class _Projection {
  _Projection(double angle, this.center, this.radius)
    : _cos = math.cos(angle),
      _sin = math.sin(angle);

  final double _cos;
  final double _sin;
  final Offset center;
  final double radius;
  // Fixed camera tilt of about 14 degrees north.
  static const _tiltCos = .9703;
  static const _tiltSin = .2419;

  _Point project(_Point point) {
    final x = point.$1 * _cos - point.$3 * _sin;
    final z = point.$1 * _sin + point.$3 * _cos;
    return (
      x,
      z * _tiltSin - point.$2 * _tiltCos,
      z * _tiltCos + point.$2 * _tiltSin,
    );
  }

  Offset screen(_Point point, [double lift = 1]) =>
      center + Offset(point.$1 * radius * lift, point.$2 * radius * lift);

  double horizon(_Point a, _Point b) {
    final edge = _interpolate(a, b, a.$3 / (a.$3 - b.$3));
    return math.atan2(edge.$2, edge.$1);
  }
}

class SplashGlobeBackdrop extends CustomPainter {
  SplashGlobeBackdrop({required this.dark});
  final bool dark;
  final _paint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide * .40;
    if (radius <= 0) return;
    final disc = Rect.fromCircle(center: center, radius: radius);

    canvas.drawCircle(
      center,
      radius * 1.2,
      _paint
        ..shader = const RadialGradient(
          colors: [Color(0x4229cd97), Color(0x2035dbac), Color(0x0035dbac)],
          stops: [0, .79, 1],
        ).createShader(disc.inflate(radius * .2)),
    );
    canvas.drawCircle(
      center,
      radius,
      _paint
        ..shader = RadialGradient(
          center: const Alignment(-.35, -.40),
          radius: .95,
          colors: [
            dark ? const Color(0xff1c6255) : const Color(0xff247e67),
            const Color(0xff104e46),
            const Color(0xff081f24),
          ],
        ).createShader(disc),
    );
  }

  @override
  bool shouldRepaint(SplashGlobeBackdrop oldDelegate) =>
      oldDelegate.dark != dark;
}

class SplashGlobe extends CustomPainter {
  SplashGlobe(this.orbit) : super(repaint: orbit);

  final Animation<double> orbit;
  final _paint = Paint();
  final _land = Path();
  final _lines = Path();
  final _projected = List<_Point>.filled(
    _continents.fold<int>(0, (max, ring) => math.max(max, ring.length)),
    (0, 0, 0),
  );
  Rect? _disc;
  ui.Shader? _landShader;

  @override
  void paint(Canvas canvas, Size size) {
    final phase = orbit.value;
    final center = size.center(Offset.zero);
    final radius = size.shortestSide * .40;
    if (radius <= 0) return;
    final disc = Rect.fromCircle(center: center, radius: radius);
    final globe = _Projection(.30 + phase * _turn, center, radius);

    _drawParticles(canvas, center, radius, phase);
    _land.reset();
    for (final ring in _continents) {
      _addLand(_land, globe, disc, ring);
    }
    if (disc != _disc) {
      _disc = disc;
      _landShader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xff69ac8e), Color(0xff2f735e), Color(0xff173e39)],
      ).createShader(disc);
    }
    canvas.drawPath(
      _land,
      _paint
        ..color = Colors.white
        ..shader = _landShader,
    );
    _paint.shader = null;

    _lines.reset();
    for (final line in _grid) {
      _trace(_lines, globe, line);
    }
    canvas.drawPath(
      _lines,
      _paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = .55
        ..color = AppTokens.white.withValues(alpha: .19),
    );

    canvas.drawCircle(
      center,
      radius,
      _paint
        ..strokeWidth = 1.0
        ..color = const Color(0xff70b69f).withValues(alpha: .65),
    );
    _lines.reset();
    for (final route in _routes) {
      _trace(_lines, globe, route, lifted: true);
    }
    canvas.drawPath(
      _lines,
      _paint
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 3
        ..color = AppTokens.gold.withValues(alpha: .15),
    );
    canvas.drawPath(
      _lines,
      _paint
        ..strokeWidth = 1
        ..color = AppTokens.gold.withValues(alpha: .82),
    );
    _paint.style = PaintingStyle.fill;

    for (var i = 0; i < _routes.length; i++) {
      final route = _routes[i];
      final progress = ((phase * 6 + i * .37) % 1) * (route.length - 1);
      final index = progress.floor();
      final point = globe.project(
        _interpolate(route[index], route[index + 1], progress - index),
      );
      if (point.$3 <= 0) continue;
      final position = globe.screen(
        point,
        _lift(progress / (route.length - 1), point.$3),
      );
      _drawLight(canvas, position, radius * .011, math.min(1.0, point.$3 * 5));
    }
    for (final hub in _hubs) {
      final point = globe.project(hub);
      if (point.$3 <= 0) continue;
      _drawLight(
        canvas,
        globe.screen(point),
        radius * .016,
        math.min(1.0, point.$3 * 6),
      );
    }
  }

  void _drawLight(
    Canvas canvas,
    Offset position,
    double size,
    double intensity,
  ) {
    canvas.drawCircle(
      position,
      size * 3.0,
      _paint..color = AppTokens.gold.withValues(alpha: .16 * intensity),
    );
    canvas.drawCircle(
      position,
      size * 1.8,
      _paint..color = AppTokens.gold.withValues(alpha: .3 * intensity),
    );
    canvas.drawCircle(
      position,
      size,
      _paint..color = AppTokens.gold.withValues(alpha: intensity),
    );
  }

  void _drawParticles(
    Canvas canvas,
    Offset center,
    double radius,
    double phase,
  ) {
    final cos = math.cos(phase * _turn);
    final sin = math.sin(phase * _turn);
    for (var group = 0; group < _particleGroups.length; group++) {
      final (positions, points) = _particleGroups[group];
      for (var i = 0; i < positions.length; i++) {
        final (x, y) = positions[i];
        points[2 * i] = center.dx + (x * cos - y * sin) * radius;
        points[2 * i + 1] = center.dy + (x * sin + y * cos) * radius;
      }
      canvas.drawRawPoints(
        ui.PointMode.points,
        points,
        _paint
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 1.2 + group * .7
          ..color = AppTokens.gold.withValues(alpha: .17 + group * .09),
      );
    }
  }

  final _particleGroups = [
    for (var group = 0; group < 2; group++)
      (
        [
          for (var i = group; i < 14; i += 2)
            (
              math.cos(i * 2.39996) * (1.04 + (i % 5) * .039),
              math.sin(i * 2.39996) * (1.04 + (i % 5) * .039),
            ),
        ],
        Float32List(14),
      ),
  ];

  double _lift(double t, double depth) =>
      1 + .095 * math.sin(math.pi * t) * math.min(1.0, depth * 5);

  void _trace(
    Path path,
    _Projection globe,
    List<_Point> vertices, {
    bool lifted = false,
  }) {
    var visible = false;
    for (var i = 0; i < vertices.length; i++) {
      final point = globe.project(vertices[i]);
      if (point.$3 < 0) {
        visible = false;
        continue;
      }
      final position = globe.screen(
        point,
        lifted ? _lift(i / (vertices.length - 1), point.$3) : 1,
      );
      if (visible) {
        path.lineTo(position.dx, position.dy);
      } else {
        path.moveTo(position.dx, position.dy);
      }
      visible = true;
    }
  }

  void _addLand(Path path, _Projection globe, Rect disc, List<_Point> ring) {
    var start = -1;
    for (var i = 0; i < ring.length; i++) {
      final point = _projected[i] = globe.project(ring[i]);
      if (start < 0 && point.$3 >= 0) start = i;
    }
    if (start < 0) return;
    var previous = _projected[start];
    final origin = globe.screen(previous);
    path.moveTo(origin.dx, origin.dy);
    double? exit;
    for (var i = 1; i <= ring.length; i++) {
      final point = _projected[(start + i) % ring.length];
      if (point.$3 < 0) {
        if (previous.$3 >= 0) {
          exit = globe.horizon(previous, point);
          path.lineTo(
            disc.center.dx + disc.width / 2 * math.cos(exit),
            disc.center.dy + disc.height / 2 * math.sin(exit),
          );
        }
      } else {
        if (exit != null) {
          final delta = globe.horizon(previous, point) - exit;
          path.arcTo(
            disc,
            exit,
            math.atan2(math.sin(delta), math.cos(delta)),
            false,
          );
          exit = null;
        }
        final position = globe.screen(point);
        path.lineTo(position.dx, position.dy);
      }
      previous = point;
    }
    path.close();
  }

  @override
  bool shouldRepaint(SplashGlobe oldDelegate) => oldDelegate.orbit != orbit;
}
