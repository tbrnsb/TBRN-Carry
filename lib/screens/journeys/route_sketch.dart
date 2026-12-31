import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/index.dart';
import '../../services/commute_analysis.dart';
import '../../services/commute_provider.dart';
import '../../services/route_display.dart';

/// The cropped version strips both endpoints. A full trace is an explicit
/// choice on a non-commute journey and retains every recorded segment.
List<List<Offset>> summarySketch(
  Journey trip,
  JourneyTrack track,
  CommuteProvider? privacy, {
  bool fullRoute = false,
}) {
  if (track.points.isEmpty || track.journeyId != trip.id) return [];
  if (trip.commute != null && !(privacy?.ready ?? false)) return [];
  // A commute never exposes its endpoints via the story editor.
  if (fullRoute && trip.commute == null) return _project(track.segments());
  final prepared = prepareRoute(track, trip.stops).track;
  final lines = privacy?.sharingSegments(trip, prepared) ?? prepared.segments();
  final safe = hideCommuteEndpoints(lines, [
    for (final p in [track.points.first, track.points.last])
      Location(
        name: '',
        description: '',
        latitude: p.latitude,
        longitude: p.longitude,
      ),
    for (final s in trip.stops)
      if (s.role != JourneyStopRole.waypoint &&
          s.latitude != null &&
          s.longitude != null)
        Location(
          name: '',
          description: '',
          latitude: s.latitude!,
          longitude: s.longitude!,
        ),
  ]);
  return _project(safe);
}

List<List<TrackPoint>> _drawable(List<List<TrackPoint>> segments) => segments
    .where(
      (s) =>
          s.length > 1 &&
          s.any(
            (p) =>
                p.latitude != s.first.latitude ||
                p.longitude != s.first.longitude,
          ),
    )
    .toList();

/// A stop only gets a number if the recorder saw it. Never interpolate a
/// position during a GPS gap or put endpoint markers on a cropped outline.
Map<int, Offset> roadStopPins(
  Journey trip,
  JourneyTrack track,
  List<JourneyStop> stops,
) {
  if (trip.commute != null || trip.id != track.journeyId || stops.isEmpty) {
    return {};
  }
  final lines = _drawable(track.segments());
  if (lines.isEmpty) return {};
  final points = lines.expand((line) => line).toList(growable: false);
  final pins = <int, Offset>{};
  for (final (i, stop) in stops.indexed) {
    final when =
        stop.arrivedAt ??
        (stop.role == JourneyStopRole.origin ? trip.startTime : null);
    if (when == null || track.gaps.any((gap) => gap.overlaps(when, when))) {
      continue;
    }
    int lo = 0, hi = points.length;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (points[mid].at.isBefore(when)) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    TrackPoint? nearest;
    var difference = const Duration(seconds: 90);
    for (int j = lo - 1; j <= lo; j++) {
      if (j < 0 || j >= points.length) continue;
      final delta = points[j].at.difference(when).abs();
      if (delta <= difference) {
        nearest = points[j];
        difference = delta;
      }
    }
    if (nearest != null) pins[i + 1] = _relative(nearest, points.first);
  }
  return pins;
}

Offset _relative(TrackPoint point, TrackPoint origin) => Offset(
  ((point.longitude - origin.longitude + 540) % 360 - 180) *
      math.cos(origin.latitude * math.pi / 180),
  origin.latitude - point.latitude,
);

List<List<Offset>> _project(List<List<TrackPoint>> segments) {
  final safe = _drawable(segments);
  if (safe.isEmpty) return [];
  final first = safe.first.first;

  return [
    for (final line in safe) [for (final p in line) _relative(p, first)],
  ];
}

class RouteSketch extends CustomPainter {
  const RouteSketch(
    this.lines,
    this.ink,
    this.paper, {
    this.road = false,
    this.journal = false,
    this.pins = const {},
    this.fontFamily,
  });
  final bool road, journal;
  final Map<int, Offset> pins;
  final String? fontFamily;
  final List<List<Offset>> lines;
  final Color ink, paper;

  Offset Function(Offset) projection(Size size) {
    final points = lines.expand((line) => line);
    var bounds = Rect.fromPoints(points.first, points.first);
    for (final point in points) {
      bounds = bounds.expandToInclude(Rect.fromPoints(point, point));
    }
    final factor = math.min(
      (size.width - 24) / math.max(.000001, bounds.width),
      (size.height - 24) / math.max(.000001, bounds.height),
    );
    return (point) =>
        size.center(Offset.zero) + (point - bounds.center) * factor;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final points = lines.expand((line) => line);
    if (points.isEmpty) return;
    final grid = Paint()..color = ink.withValues(alpha: .13);
    if (journal) {
      // A ruled notebook page. Keep each real GPS gap open.
      for (double y = 10; y < size.height; y += 19) {
        canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
      }
    } else if (road) {
      for (double x = 5; x < size.width; x += 15) {
        for (double y = 6; y < size.height; y += 15) {
          canvas.drawCircle(Offset(x, y), .82, grid);
        }
      }
    }
    final map = projection(size);
    final stroke = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3.5;
    for (final line in lines) {
      final path = Path()..addPolygon(line.map(map).toList(), false);
      if (journal) {
        canvas.drawPath(path, stroke);
      } else if (road) {
        canvas.drawPath(
          path,
          stroke
            ..strokeWidth = 9
            ..color = ink,
        );
        stroke
          ..strokeWidth = 1.1
          ..color = paper;
        for (final metric in path.computeMetrics()) {
          for (double d = 2; d < metric.length; d += 10) {
            canvas.drawPath(metric.extractPath(d, d + 5), stroke);
          }
        }
      } else {
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..color = ink.withValues(alpha: .10)
            ..strokeWidth = 11
            ..strokeJoin = StrokeJoin.round
            ..strokeCap = StrokeCap.round,
        );
        canvas.drawPath(path, stroke..strokeWidth = 4);
      }
    }
    final dot = Paint()..color = ink;
    canvas.drawCircle(map(points.first), 6, dot);
    canvas.drawCircle(map(points.first), 3, dot..color = paper);
    canvas.drawCircle(map(points.last), 8, dot);
    canvas.drawCircle(
      map(points.last),
      6,
      dot..color = road ? const Color(0xffb34721) : ink,
    );
    canvas.drawCircle(map(points.last), 2, dot..color = paper);
    if (!road) return;
    final centers = <Offset>[];
    for (final pin in pins.entries) {
      final center = map(pin.value);
      if (centers.any((p) => (p - center).distanceSquared < 24 * 24)) continue;
      centers.add(center);
      canvas.drawCircle(center, 12, dot..color = paper);
      canvas.drawCircle(center, 10, dot..color = ink);
      final label = TextPainter(
        textDirection: TextDirection.ltr,
        text: TextSpan(
          text: pin.key.toString(),
          style: TextStyle(
            fontFamily: fontFamily ?? 'Bricolage',
            color: paper,
            fontSize: pin.key > 99 ? 8 : 11,
            fontWeight: FontWeight.bold,
          ),
        ),
      )..layout();
      label.paint(canvas, center - Offset(label.width / 2, label.height / 2));
      label.dispose();
    }
  }

  @override
  bool shouldRepaint(RouteSketch old) =>
      old.lines != lines ||
      old.ink != ink ||
      old.paper != paper ||
      old.road != road ||
      old.journal != journal ||
      old.pins != pins ||
      old.fontFamily != fontFamily;
}
