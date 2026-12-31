part of 'island.dart';

// Version 2 drawings share a scene clock. Paths, keyframes and gradient stops
// are compiled on import. Repainting never walks the original JSON.
Never _invalid(String detail) => throw FormatException(detail);

double _bounded(dynamic value, double low, double high, String field) {
  if (value is! num || !value.isFinite || value < low || value > high) {
    _invalid('$field must be between $low and $high.');
  }
  return value.toDouble();
}

Map _fields(dynamic input, Set<String> allowed, String label) {
  if (input is! Map) _invalid('Expected a $label object.');
  for (final key in input.keys) {
    if (!allowed.contains(key)) {
      _invalid('Unknown $label field. Check the design guide.');
    }
  }
  return input;
}

List<double> _coords(dynamic raw, int count) {
  if (raw is! List || raw.length != count) {
    _invalid('Expected $count coordinates.');
  }
  return [for (final x in raw) _bounded(x, -720, 720, 'Coordinate')];
}

typedef _Pose = ({
  double x,
  double y,
  double angle,
  double scale,
  double alpha,
});

class _Track {
  _Track(this.pivot, this.phase, this.cycles, this.smooth, this.frames);
  final Offset pivot;
  final double phase;
  final int cycles;
  final bool smooth;
  final List<(double, _Pose)> frames;

  factory _Track.parse(dynamic raw) {
    final m = _fields(raw, {
      'pivot',
      'phase',
      'cycles',
      'ease',
      'frames',
    }, 'motion');
    final anchor = _coords(m['pivot'] ?? [0, 0], 2);
    final phase = _bounded(m['phase'] ?? 0, 0, 1, 'Phase');
    final cycles = m['cycles'] ?? 1;
    if (cycles is! int || cycles < 1 || cycles > 12) {
      _invalid('Use 1 to 12 whole cycles.');
    }
    final ease = m['ease'] ?? 'smooth';
    if (ease != 'smooth' && ease != 'linear') {
      _invalid('Use smooth or linear easing.');
    }
    final rows = m['frames'];
    if (rows is! List || rows.length < 2 || rows.length > 24) {
      _invalid('Use 2 to 24 motion frames.');
    }
    final frames = <(double, _Pose)>[];
    for (final row in rows) {
      if (row is! List || row.length != 6) {
        _invalid('Use [time, x, y, degrees, scale, opacity] for each frame.');
      }
      final t = _bounded(row[0], 0, 1, 'Frame time');
      if (frames.isNotEmpty && frames.last.$1 >= t) {
        _invalid('Put frame times in increasing order.');
      }
      frames.add((
        t,
        (
          x: _bounded(row[1], -720, 720, 'Horizontal movement'),
          y: _bounded(row[2], -200, 200, 'Vertical movement'),
          angle: _bounded(row[3], -1440, 1440, 'Rotation'),
          scale: _bounded(row[4], .05, 4, 'Scale'),
          alpha: _bounded(row[5], 0, 1, 'Frame opacity'),
        ),
      ));
    }
    if (frames.first.$1 != 0 || frames.last.$1 != 1) {
      _invalid('Start at time 0 and finish at 1.');
    }
    return _Track(
      Offset(anchor[0], anchor[1]),
      phase,
      cycles,
      ease == 'smooth',
      frames,
    );
  }

  _Pose pose(double time) {
    final t = (time * cycles + phase) % 1;
    var i = 1;
    while (i < frames.length - 1 && frames[i].$1 < t) {
      i++;
    }
    final (a, start) = frames[i - 1];
    final (b, end) = frames[i];
    final f = (t - a) / (b - a);
    final amount = smooth ? f * f * (3 - 2 * f) : f;
    double mix(double x, double y) => x + (y - x) * amount;
    return (
      x: mix(start.x, end.x),
      y: mix(start.y, end.y),
      angle: mix(start.angle, end.angle),
      scale: mix(start.scale, end.scale),
      alpha: mix(start.alpha, end.alpha),
    );
  }
}

typedef _Pigment = ({Color day, Color? night});

class _Palette {
  _Palette(dynamic raw) {
    if (raw == null) return;
    if (raw is! Map || raw.length > 64) {
      _invalid('Use up to 64 palette colours.');
    }
    for (final e in raw.entries) {
      if (!RegExp(r'^[a-zA-Z][a-zA-Z0-9_-]{0,31}$').hasMatch(e.key)) {
        _invalid('Use short palette keys starting with a letter.');
      }
      if (e.value is String) {
        colours[e.key] = (day: _color(e.value), night: null);
      } else {
        final pair = _fields(e.value, {'light', 'dark'}, 'palette');
        colours[e.key] = (
          day: _color(pair['light']),
          night: _color(pair['dark']),
        );
      }
    }
  }
  final colours = <String, _Pigment>{};
  _Pigment read(dynamic value) {
    if (value is String && value.startsWith('@')) {
      return colours[value.substring(1)] ??
          _invalid('Unknown palette reference. Check the @ names.');
    }
    return (day: _color(value), night: null);
  }
}

class _Fill {
  _Fill(this.colours, [this.points, this.stops]);
  final List<_Pigment> colours;
  final List<double>? points, stops;
  factory _Fill.parse(dynamic raw, _Palette palette) {
    if (raw is String) return _Fill([palette.read(raw)]);
    final map = _fields(raw, {
      'linear',
      'radial',
      'colors',
      'stops',
    }, 'gradient');
    final radial = map.containsKey('radial');
    if (radial == map.containsKey('linear')) {
      _invalid('Choose one gradient type.');
    }
    final p = _coords(radial ? map['radial'] : map['linear'], radial ? 3 : 4);
    if (radial ? p[2] <= 0 : p[0] == p[2] && p[1] == p[3]) {
      _invalid('Give the gradient a positive length.');
    }
    final c = map['colors'];
    if (c is! List || c.length < 2 || c.length > 8) {
      _invalid('A gradient needs 2 to 8 colours.');
    }
    final stops = map['stops'] == null ? null : _coords(map['stops'], c.length);
    if (stops != null) {
      for (final (i, v) in stops.indexed) {
        if (v < 0 || v > 1 || i > 0 && v <= stops[i - 1]) {
          _invalid('Use increasing gradient stops from 0 to 1.');
        }
      }
    }
    // dart:ui only supplies implicit stops for two-colour gradients.
    final positions =
        stops ??
        List<double>.generate(
          c.length,
          (i) => i / (c.length - 1),
          growable: false,
        );
    return _Fill([for (final v in c) palette.read(v)], p, positions);
  }

  Paint paint(IslandScene scene, ColorScheme? scheme, double? width) {
    Color resolve(_Pigment c) {
      if (scheme == null) return c.day;
      // The same pigment must meet the live header and totals without
      // a seam. Ordinary artwork still gets its own theme tint.
      final night = scheme.brightness == Brightness.dark;
      if (c.day == scene.sky &&
          (!night || c.night == null || c.night == scene.darkSky)) {
        return scene.skyFor(scheme);
      }
      if (c.day == scene.footer &&
          (!night || c.night == null || c.night == scene.darkFooter)) {
        return scene.footerFor(scheme)!;
      }
      if (scheme.brightness == Brightness.dark && c.night != null) {
        return Color.lerp(c.night, scheme.primary, scene.tint)!;
      }
      return scene.ink(c.day, scheme);
    }

    final paint = Paint();
    if (width != null) {
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
    }
    final p = points;
    if (p == null) {
      paint.color = resolve(colours.single);
    } else {
      final c = colours.map(resolve).toList();
      paint.shader = p.length == 3
          ? ui.Gradient.radial(Offset(p[0], p[1]), p[2], c, stops)
          : ui.Gradient.linear(
              Offset(p[0], p[1]),
              Offset(p[2], p[3]),
              c,
              stops,
            );
    }
    return paint;
  }
}

class _Drawing {
  _Drawing(this.shapes, this.opacity, this.track, this.clip);
  final List<(_Fill, Path, double?)> shapes;
  final double opacity;
  final _Track? track;
  final RRect? clip;

  factory _Drawing.parse(dynamic raw, _Palette palette) {
    final layer = _fields(raw, {
      'name',
      'opacity',
      'motion',
      'clip',
      'shapes',
    }, 'layer');
    final name = layer['name'];
    if (name != null && (name is! String || name.length > 48)) {
      _invalid('Layer names can have up to 48 characters.');
    }
    final opacity = _bounded(layer['opacity'] ?? 1, 0, 1, 'Layer opacity');
    final track = layer.containsKey('motion')
        ? _Track.parse(layer['motion'])
        : null;
    RRect? clip;
    if (layer.containsKey('clip')) {
      final r = _coords(layer['clip'], 5);
      if (r[2] <= 0 || r[3] <= 0 || r[4] < 0) {
        _invalid('Use a positive clip size and a nonnegative corner radius.');
      }
      clip = RRect.fromRectAndRadius(
        Rect.fromLTWH(r[0], r[1], r[2], r[3]),
        Radius.circular(r[4]),
      );
    }
    final shapes = layer['shapes'];
    if (shapes is! List || shapes.isEmpty || shapes.length > 256) {
      _invalid('A layer needs 1 to 256 shapes.');
    }
    final paths = <(_Fill, Path, double?)>[];
    for (final shape in shapes) {
      if (shape is! List || shape.length < 5 || shape.length > 131) {
        _invalid('Check the shape and its coordinates.');
      }
      final paint = _Fill.parse(shape[1], palette);
      final kind = shape.first;
      final stroke = kind == 'line' || kind == 'spline';
      final width = stroke ? _bounded(shape[2], .1, 40, 'Stroke width') : null;
      final path = Path();
      if (kind == 'ellipse' && shape.length == 6) {
        final c = _coords(shape.sublist(2), 4);
        if (c[2] <= 0 || c[3] <= 0) _invalid('Use positive ellipse radii.');
        path.addOval(
          Rect.fromCenter(
            center: Offset(c[0], c[1]),
            width: 2 * c[2],
            height: 2 * c[3],
          ),
        );
      } else if (stroke) {
        final c = _coords(shape.sublist(3), shape.length - 3);
        if (kind == 'line' && (c.length < 4 || c.length.isOdd) ||
            kind == 'spline' && (c.length < 8 || (c.length - 2) % 6 != 0)) {
          _invalid('Check line points or spline control points.');
        }
        path.moveTo(c[0], c[1]);
        for (int i = 2; i < c.length; i += kind == 'line' ? 2 : 6) {
          if (kind == 'line') {
            path.lineTo(c[i], c[i + 1]);
          } else {
            path.cubicTo(
              c[i],
              c[i + 1],
              c[i + 2],
              c[i + 3],
              c[i + 4],
              c[i + 5],
            );
          }
        }
      } else {
        path.addPath(_filledPath(shape), Offset.zero);
      }
      paths.add((paint, path, width));
    }
    return _Drawing(paths, opacity, track, clip);
  }

  void draw(Canvas canvas, List<Paint> paints, double time) {
    final motion = track;
    final pose = motion?.pose(time);
    final alpha = opacity * (pose?.alpha ?? 1);
    if (alpha <= 0) return;
    canvas.save();
    if (clip != null) canvas.clipRRect(clip!);
    if (pose != null && motion != null) {
      final pivot = motion.pivot;
      canvas.translate(pose.x + pivot.dx, pose.y + pivot.dy);
      canvas.rotate(pose.angle * math.pi / 180);
      canvas.scale(pose.scale);
      canvas.translate(-pivot.dx, -pivot.dy);
    }
    for (final (i, shape) in shapes.indexed) {
      final p = paints[i];
      if ((opacity != 1 || pose != null) && p.color.a != alpha) {
        p.color = p.color.withValues(alpha: alpha);
      }
      canvas.drawPath(shape.$2, p);
    }
    canvas.restore();
  }
}
