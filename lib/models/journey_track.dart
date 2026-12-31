import 'dart:collection';
import 'dart:math' as math;

/// One recorded position on a journey.
class TrackPoint {
  const TrackPoint({
    required this.latitude,
    required this.longitude,
    required this.at,
    this.accuracy,
    this.speed,
  });

  final double latitude;
  final double longitude;
  final DateTime at;

  /// Metres of positional error the fix claimed, when the platform said.
  final double? accuracy;

  /// Metres per second, when the platform said.
  final double? speed;

  Map<String, dynamic> toJson() => {
    'latitude': latitude,
    'longitude': longitude,
    'at': at.toIso8601String(),
    if (accuracy != null) 'accuracy': accuracy,
    if (speed != null) 'speed': speed,
  };

  static TrackPoint? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final lat = (raw['latitude'] as num?)?.toDouble();
    final lng = (raw['longitude'] as num?)?.toDouble();
    final at = DateTime.tryParse(raw['at']?.toString() ?? '');
    if (lat == null || lng == null || at == null) return null;
    if (!lat.isFinite || !lng.isFinite) return null;
    if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return null;
    return TrackPoint(
      latitude: lat,
      longitude: lng,
      at: at,
      accuracy: (raw['accuracy'] as num?)?.toDouble(),
      speed: (raw['speed'] as num?)?.toDouble(),
    );
  }
}

/// A stretch of the trip when no reliable positions were recorded.
///
/// Distances and recorded lines split at every gap. The map can add a separate
/// display connector for a confirmed stop. An open gap ([toAt] null) is an
/// ongoing stop or interruption.
class TrackGap {
  const TrackGap({required this.fromAt, this.toAt, this.stopId, this.reason});

  final DateTime fromAt;
  final DateTime? toAt;
  final String? stopId;

  /// Why the gap exists, such as a pause, signal loss or an interruption.
  final String? reason;

  bool get isOpen => toAt == null;

  bool overlaps(DateTime from, DateTime to) =>
      fromAt.isBefore(to) && (toAt?.isAfter(from) ?? true);

  /// This gap closed at [at], never before it opened.
  TrackGap closedAt(DateTime at) {
    final close = at.isBefore(fromAt) ? fromAt : at;
    return TrackGap(
      fromAt: fromAt,
      toAt: close,
      stopId: stopId,
      reason: reason,
    );
  }

  Map<String, dynamic> toJson() => {
    'fromAt': fromAt.toIso8601String(),
    if (toAt != null) 'toAt': toAt!.toIso8601String(),
    if (stopId != null) 'stopId': stopId,
    if (reason != null) 'reason': reason,
  };

  static TrackGap? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final fromAt = DateTime.tryParse(raw['fromAt']?.toString() ?? '');
    if (fromAt == null) return null;
    final toAt = DateTime.tryParse(raw['toAt']?.toString() ?? '');
    return TrackGap(
      fromAt: fromAt,
      toAt: toAt,
      stopId: raw['stopId']?.toString(),
      reason: raw['reason']?.toString(),
    );
  }
}

/// The path recorded for one journey.
///
/// A track is written while a journey is active and read by the map. It is
/// deliberately its own record (a box of its own) rather than a field on
/// [Journey]: a point arrives every few metres, and rewriting the whole journey
/// record on every fix would put the trip's notes, stops and checklist under a
/// write every twenty seconds.
class JourneyTrack {
  const JourneyTrack({
    required this.journeyId,
    required this.points,
    required this.updatedAt,
    this.gaps = const [],
  });

  final String journeyId;
  final List<TrackPoint> points;
  final DateTime updatedAt;

  /// Stretches with no recorded position, oldest first. Empty for every track
  /// written before gaps existed, which is why the JSON key is optional.
  final List<TrackGap> gaps;

  /// The path length, in metres, over consecutive points.
  double get distanceMeters {
    var total = 0.0;
    for (var i = 1; i < points.length; i++) {
      if (!_separatedByGap(points[i - 1].at, points[i].at)) {
        total += metresBetween(points[i - 1], points[i]);
      }
    }
    return total;
  }

  /// "2.4 km" / "640 m" — the same shape as a place's distance.
  String get distanceText {
    final metres = distanceMeters;
    if (metres < 1000) return '${metres.round()} m';
    return '${(metres / 1000).toStringAsFixed(1)} km';
  }

  bool get isEmpty {
    for (var index = 1; index < points.length; index++) {
      if (!_separatedByGap(points[index - 1].at, points[index].at)) {
        return false;
      }
    }
    return true;
  }

  int get interruptions =>
      gaps.where((gap) => gap.reason != 'stop' && gap.stopId == null).length;

  /// Keep the original samples. Only the map has a point budget.
  JourneyTrack withPoint(TrackPoint point) => JourneyTrack(
    journeyId: journeyId,
    points: [...points, point],
    updatedAt: point.at,
    gaps: gaps,
  );

  JourneyTrack endingAt(DateTime end) => JourneyTrack(
    journeyId: journeyId,
    points: [
      for (final point in points)
        if (!point.at.isAfter(end)) point,
    ],
    gaps: [
      for (final gap in gaps)
        if (gap.fromAt.isBefore(end))
          gap.toAt == null || gap.toAt!.isAfter(end) ? gap.closedAt(end) : gap,
    ],
    updatedAt: end,
  );

  JourneyTrack startingAt(DateTime start) => JourneyTrack(
    journeyId: journeyId,
    points: points.where((point) => !point.at.isBefore(start)).toList(),
    gaps: [
      for (final gap in gaps)
        if (gap.toAt == null || gap.toAt!.isAfter(start))
          gap.fromAt.isBefore(start)
              ? TrackGap(
                  fromAt: start,
                  toAt: gap.toAt,
                  stopId: gap.stopId,
                  reason: gap.reason,
                )
              : gap,
    ],
    updatedAt: updatedAt.isBefore(start) ? start : updatedAt,
  );

  /// This track with [gap] appended, uncapped: a trip has a handful of stops,
  /// and dropping an old gap would make a past pause look like a continuous
  /// drive.
  JourneyTrack withGap(TrackGap gap) {
    return JourneyTrack(
      journeyId: journeyId,
      points: points,
      updatedAt: gap.fromAt,
      gaps: [...gaps, gap],
    );
  }

  /// This track with its latest still-open gap closed at [at].
  ///
  /// A track with no open gap is returned unchanged: there is nothing to close,
  /// and inventing one would draw a break the user never asked for.
  JourneyTrack closeOpenGap(DateTime at) {
    for (var i = gaps.length - 1; i >= 0; i--) {
      if (!gaps[i].isOpen) continue;
      final next = [...gaps];
      next[i] = gaps[i].closedAt(at);
      return JourneyTrack(
        journeyId: journeyId,
        points: points,
        updatedAt: next[i].toAt ?? updatedAt,
        gaps: next,
      );
    }
    return this;
  }

  /// The recorded points split at every gap, oldest first.
  ///
  /// One polyline per segment is what lets the map stop drawing a straight
  /// line across a dwell. A single-point segment is legitimate: a pause can
  /// land immediately after the first fix, and the resumed stretch can begin
  /// at the trip's end.
  List<List<TrackPoint>> segments() {
    if (points.isEmpty) return const [];
    final result = <List<TrackPoint>>[];
    var current = <TrackPoint>[points.first];
    for (var i = 1; i < points.length; i++) {
      if (_separatedByGap(points[i - 1].at, points[i].at)) {
        result.add(current);
        current = <TrackPoint>[points[i]];
      } else {
        current.add(points[i]);
      }
    }
    result.add(current);
    return result;
  }

  bool _separatedByGap(DateTime from, DateTime to) =>
      gaps.any((gap) => gap.overlaps(from, to));

  /// The points to draw, reduced to at most [limit] while keeping both ends.
  ///
  /// Every point is kept in storage; this is a paint-time reduction only. A
  /// 5000-point line is not more informative on a phone map than 600 points and
  /// costs the renderer for no visible gain.
  List<TrackPoint> simplified({int limit = 600}) {
    return [for (final segment in simplifiedSegments(limit: limit)) ...segment];
  }

  /// [simplified] applied per segment, so a reduction never bridges a gap.
  ///
  /// With no gaps this is exactly one segment, which keeps the old flat path
  /// and its exact [limit] behaviour. With gaps the budget is shared, but each
  /// segment keeps at least its two endpoints.
  List<List<TrackPoint>> simplifiedSegments({int limit = 600}) {
    final pieces = segments();
    if (pieces.length <= 1) {
      return points.isEmpty ? const [] : [_reduce(points, limit)];
    }
    final perSegment = limit < 2 ? 2 : math.max(2, limit ~/ pieces.length);
    return [for (final segment in pieces) _reduce(segment, perSegment)];
  }

  List<TrackPoint> _reduce(List<TrackPoint> source, int limit) {
    if (source.length <= limit || limit < 2) return source;
    final keep = <int>{0, source.length - 1};
    final work = SplayTreeSet<({int from, int to, int turn, double error})>((
      a,
      b,
    ) {
      final error = b.error.compareTo(a.error);
      if (error != 0) return error;
      final span = (b.to - b.from).compareTo(a.to - a.from);
      return span == 0 ? a.from.compareTo(b.from) : span;
    });

    void inspect(int from, int to) {
      if (to - from < 2) return;
      var turn = (from + to) ~/ 2;
      var error = 0.0;
      final start = source[from];
      final end = source[to];
      final scale = math.cos(_radians((start.latitude + end.latitude) / 2));
      final dx = _longitudeDelta(start.longitude, end.longitude) * scale;
      final dy = end.latitude - start.latitude;
      final length = dx * dx + dy * dy;
      for (var index = from + 1; index < to; index++) {
        final point = source[index];
        final x = _longitudeDelta(start.longitude, point.longitude) * scale;
        final y = point.latitude - start.latitude;
        final projection = length == 0
            ? 0.0
            : ((x * dx + y * dy) / length).clamp(0.0, 1.0);
        final offX = x - projection * dx;
        final offY = y - projection * dy;
        final squaredDistance = offX * offX + offY * offY;
        if (squaredDistance > error + 1e-18) {
          turn = index;
          error = squaredDistance;
        }
      }
      work.add((from: from, to: to, turn: turn, error: error));
    }

    inspect(0, source.length - 1);
    while (keep.length < limit && work.isNotEmpty) {
      final strongest = work.first;
      work.remove(strongest);
      keep.add(strongest.turn);
      inspect(strongest.from, strongest.turn);
      inspect(strongest.turn, strongest.to);
    }
    final ordered = keep.toList()..sort();
    return [for (final index in ordered) source[index]];
  }

  static double _longitudeDelta(double from, double to) =>
      (to - from + 540) % 360 - 180;

  /// Distance travelled between two instants, from points recorded inside the
  /// interval.
  ///
  /// Returns null when the interval contains no continuous pair of fixes.
  /// Points on either side of a gap are never joined.
  double? distanceMetersBetween(DateTime start, DateTime end) {
    final from = start.isBefore(end) ? start : end;
    final to = start.isBefore(end) ? end : start;
    var hasPair = false;
    var total = 0.0;
    for (final segment in segments()) {
      final inside = <TrackPoint>[
        for (final point in segment)
          if (!point.at.isBefore(from) && !point.at.isAfter(to)) point,
      ];
      for (var i = 1; i < inside.length; i++) {
        hasPair = true;
        total += metresBetween(inside[i - 1], inside[i]);
      }
    }
    return hasPair ? total : null;
  }

  Map<String, dynamic> toJson() => {
    'journeyId': journeyId,
    'updatedAt': updatedAt.toIso8601String(),
    'points': [for (final point in points) point.toJson()],
    if (gaps.isNotEmpty) 'gaps': [for (final gap in gaps) gap.toJson()],
  };

  static JourneyTrack? fromJson(String journeyId, Object? raw) {
    if (raw is! Map) return null;
    final rawPoints = raw['points'];
    final points = <TrackPoint>[];
    if (rawPoints is List) {
      for (final entry in rawPoints) {
        final point = TrackPoint.fromJson(entry);
        if (point != null) points.add(point);
      }
    }
    final gaps = <TrackGap>[];
    final rawGaps = raw['gaps'];
    if (rawGaps is List) {
      for (final entry in rawGaps) {
        final gap = TrackGap.fromJson(entry);
        if (gap != null) gaps.add(gap);
      }
    }
    return JourneyTrack(
      journeyId: journeyId,
      points: points,
      updatedAt:
          DateTime.tryParse(raw['updatedAt']?.toString() ?? '') ??
          DateTime.now(),
      gaps: gaps,
    );
  }

  static double metresBetween(TrackPoint a, TrackPoint b) {
    const earthRadius = 6371000.0;
    final dLat = _radians(b.latitude - a.latitude);
    final dLng = _radians(b.longitude - a.longitude);
    final lat1 = _radians(a.latitude);
    final lat2 = _radians(b.latitude);
    final h =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1) *
            math.cos(lat2) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return 2 * earthRadius * math.asin(math.min(1, math.sqrt(h)));
  }

  static double _radians(double degrees) => degrees * math.pi / 180;
}
