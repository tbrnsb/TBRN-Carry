import 'package:clock/clock.dart';

import 'package:daily_companion/models/index.dart';

/// The answer to "compare these two stops", derived from the record.
///
/// Nothing here is stored: every duration is computed from the stops'
/// arrival/departure instants, and the distance from the track points whose
/// timestamps fall inside the chosen interval. An error carries a sentence the
/// sheet can show as-is; the numeric fields are null/zero on that path.
class JourneyComparison {
  const JourneyComparison._({
    this.from,
    this.to,
    this.start,
    this.end,
    this.elapsed,
    this.intermediateStops = const [],
    this.dwell = Duration.zero,
    this.moving,
    this.distanceMeters,
    this.error,
  });

  factory JourneyComparison.error(String message) =>
      JourneyComparison._(error: message);

  final JourneyStop? from;
  final JourneyStop? to;

  /// When the traveller left [from] (its departure, else its arrival).
  final DateTime? start;

  /// When the traveller reached [to].
  final DateTime? end;

  final Duration? elapsed;
  final List<JourneyStop> intermediateStops;

  /// Time spent at every stop strictly between [from] and [to].
  final Duration dwell;

  /// [elapsed] minus [dwell], never negative.
  final Duration? moving;

  /// Metres recorded between [start] and [end]; null when the track has fewer
  /// than two points inside the interval. Never zero by default: a path that
  /// was not recorded is missing, not empty.
  final double? distanceMeters;

  final String? error;

  bool get hasError => error != null;

  String get fromLabel => from?.name ?? '—';
  String get toLabel => to?.name ?? '—';
}

/// Compares any two stops on a journey's DISPLAY route.
///
/// The display route is the only source: an auto-added `Reached X` waypoint
/// whose X is already a later stop is folded away there, so the duplicate can
/// never be selected as both ends of a comparison. Unknown ids, the same stop
/// twice, a reversed pair, and a route with fewer than two stops are rejected
/// with a sentence rather than a partial result.
JourneyComparison compareJourneyStops(
  Journey journey,
  JourneyTrack? track, {
  required String fromStopId,
  required String toStopId,
  DateTime? now,
}) {
  final route = journey.displayRouteStops;
  if (route.length < 2) {
    return JourneyComparison.error(
      'This trip needs at least two stops to compare.',
    );
  }
  if (fromStopId == toStopId) {
    return JourneyComparison.error('Pick two different stops.');
  }
  final fromIndex = route.indexWhere((stop) => stop.id == fromStopId);
  final toIndex = route.indexWhere((stop) => stop.id == toStopId);
  if (fromIndex == -1 || toIndex == -1) {
    return JourneyComparison.error('Choose two stops on this trip.');
  }
  if (fromIndex > toIndex) {
    return JourneyComparison.error('Pick an earlier stop first.');
  }

  final from = route[fromIndex];
  final to = route[toIndex];
  // The user can retain later actions for context. Their timestamps
  // never extend the recorded trip or its duration.
  DateTime bounded(DateTime time) {
    final limit = journey.endTime;
    return limit != null && time.isAfter(limit) ? limit : time;
  }

  final start = bounded(from.departedAt ?? from.arrivedAt ?? journey.startTime);
  final end = bounded(
    to.arrivedAt ??
        to.departedAt ??
        (journey.completed ? journey.endTime : null) ??
        (now ?? clock.now()),
  );
  final elapsed = end.isBefore(start) ? Duration.zero : end.difference(start);

  final moment = now ?? clock.now();
  final intermediates = route.sublist(fromIndex + 1, toIndex);
  var dwell = Duration.zero;
  for (final stop in intermediates) {
    final arrived = stop.arrivedAt;
    if (arrived == null) continue;
    final departed = stop.departedAt;
    final here = departed != null
        ? bounded(departed).difference(arrived)
        : (stop.isAtStop && moment.isAfter(arrived)
              ? moment.difference(arrived)
              : Duration.zero);
    if (!here.isNegative) dwell += here;
  }

  final moving = elapsed - dwell;
  return JourneyComparison._(
    from: from,
    to: to,
    start: start,
    end: end,
    elapsed: elapsed,
    intermediateStops: intermediates,
    dwell: dwell,
    moving: moving.isNegative ? Duration.zero : moving,
    distanceMeters: track?.distanceMetersBetween(start, end),
  );
}
