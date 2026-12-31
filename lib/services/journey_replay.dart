import 'dart:math' as math;

import '../models/index.dart';
import 'route_display.dart';

/// A pause is a cut in the recording. Keep the marker at the last known
/// position until the next leg begins. Never interpolate across the cut.
typedef ReplayBreak = ({String label, Duration elapsed});
typedef ReplayFrame = ({
  int index,
  double fraction,
  DateTime time,
  double metres,
  ReplayBreak? pause,
});

/// A read-only timeline based on recorded GPS, independent of road matching.
/// Work per seek is logarithmic even when playing a multi-day recording.
class JourneyReplay {
  JourneyReplay._(this.points, this._ends, this._metres, this.breaks);
  final List<TrackPoint> points;
  final List<double> _ends;
  final List<double> _metres;
  // Keyed by the first point *after* a break.
  final Map<int, ReplayBreak> breaks;
  Duration get duration => Duration(milliseconds: (_ends.last * 1000).round());

  static JourneyReplay? from(Journey trip, JourneyTrack recording) {
    if (trip.id != recording.journeyId ||
        trip.status != JourneyStatus.completed) {
      return null;
    }
    final track = prepareRoute(recording, trip.stops).track;
    final points = track.points;
    if (points.length < 2) return null;
    final stops = {for (final stop in trip.stops) stop.id: stop};
    final breaks = <int, ReplayBreak>{};
    final seconds = <double>[0];
    final metres = <double>[0];
    var travel = 0.0;
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1], b = points[i];
      final delta = b.at.difference(a.at);
      final gaps = track.gaps.where((gap) => gap.overlaps(a.at, b.at)).toList();
      if (gaps.isNotEmpty || delta.isNegative) {
        final stop =
            gaps.isNotEmpty &&
                gaps.every(
                  (g) => g.stopId != null && g.stopId == gaps.first.stopId,
                )
            ? stops[gaps.first.stopId]
            : null;
        breaks[i] = (
          label: stop != null
              ? 'Stop · ${stop.name}'
              : gaps.any((gap) => gap.reason == 'recording off')
              ? 'Recording off'
              : 'GPS gap',
          elapsed:
              stop?.dwellTime ?? (delta.isNegative ? Duration.zero : delta),
        );
        seconds.add(0);
        metres.add(metres.last);
      } else {
        final weight = math.max(.001, delta.inMicroseconds / 1000000);
        travel += weight;
        seconds.add(weight);
        metres.add(metres.last + JourneyTrack.metresBetween(a, b));
      }
    }
    if (travel == 0 || metres.last == 0) return null;
    // Preserve relative travel times. Give a long stop a short, visible beat.
    final scale = (travel / 60).clamp(10.0, 45.0) / travel;
    for (var i = 1; i < seconds.length; i++) {
      seconds[i] =
          seconds[i - 1] + (breaks.containsKey(i) ? 1.5 : seconds[i] * scale);
    }
    return JourneyReplay._(
      List.unmodifiable(points),
      seconds,
      metres,
      Map.unmodifiable(breaks),
    );
  }

  Iterable<double> get holds sync* {
    for (final i in breaks.keys) {
      yield (_ends[i - 1] + _ends[i]) / (2 * _ends.last);
    }
  }

  ReplayFrame at(double progress) {
    final target = progress.clamp(0.0, 1.0) * _ends.last;
    var lo = 0, hi = _ends.length;
    while (lo + 1 < hi) {
      final mid = (lo + hi) ~/ 2;
      if (_ends[mid] <= target) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final pause = breaks[lo + 1];
    final current = points[lo];
    if (lo == points.length - 1 || pause != null) {
      return (
        index: lo,
        fraction: 0.0,
        time: current.at,
        metres: _metres[lo],
        pause: pause,
      );
    }
    final t = (target - _ends[lo]) / (_ends[lo + 1] - _ends[lo]);
    return (
      index: lo,
      fraction: t,
      time: current.at.add(points[lo + 1].at.difference(current.at) * t),
      metres: _metres[lo] + (_metres[lo + 1] - _metres[lo]) * t,
      pause: null,
    );
  }
}
