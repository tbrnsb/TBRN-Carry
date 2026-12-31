import 'dart:math' as math;

import '../models/commute.dart';
import '../models/journey.dart';
import '../models/journey_track.dart';
import '../models/location.dart';

const commuteVisitRetention = Duration(days: 7);

List<Journey> measuredCommuteHistory(
  Iterable<Journey> journeys,
  String routeId,
) => journeys.where((journey) {
  final end = journey.endTime;
  return journey.completed &&
      journey.commute?.routeId == routeId &&
      journey.commute?.hasMeasuredTime == true &&
      end != null &&
      end.isAfter(journey.startTime);
}).toList()..sort((a, b) => b.startTime.compareTo(a.startTime));

Duration commuteStoppedTime(Journey journey, {DateTime? now}) {
  var total = Duration.zero;
  for (final stop in journey.stops) {
    if (stop.role != JourneyStopRole.waypoint) continue;
    final arrival = stop.arrivedAt;
    if (arrival == null) continue;
    final end = stop.departedAt ?? journey.endTime ?? now;
    if (end == null) continue;
    final boundedEnd = journey.endTime;
    final limit = boundedEnd != null && boundedEnd.isBefore(end)
        ? boundedEnd
        : end;
    final started = arrival.isBefore(journey.startTime)
        ? journey.startTime
        : arrival;
    if (limit.isAfter(started)) total += limit.difference(started);
  }
  return total;
}

String commuteDuration(Duration duration) {
  final minutes = (duration.inSeconds / 60).round();
  if (minutes < 1) return '<1 min';
  if (minutes < 60) return '$minutes min';
  return '${minutes ~/ 60} h ${minutes % 60} min';
}

class CommutePrediction {
  const CommutePrediction({
    required this.typical,
    required this.fastest,
    required this.previous,
    required this.usualDwell,
    required this.count,
  });

  final Duration typical;
  final Duration fastest;
  final Duration previous;
  final Duration usualDwell;
  final int count;

  DateTime arrival(
    DateTime start,
    DateTime now, {
    Duration stopped = Duration.zero,
  }) {
    final excess = stopped - usualDwell;
    final eta = start.add(
      typical + (excess.isNegative ? Duration.zero : excess),
    );
    return eta.isBefore(now) ? now.add(const Duration(minutes: 2)) : eta;
  }
}

CommutePrediction? predictCommute(
  Iterable<Journey> journeys,
  String routeId,
  DateTime departure, {
  String? excluding,
  bool matchTime = true,
}) {
  final history = measuredCommuteHistory(journeys, routeId)
      .where(
        (journey) =>
            journey.id != excluding && !journey.startTime.isAfter(departure),
      )
      .toList();
  if (history.length < 3) return null;
  final when = departure.toLocal();
  final weekday = history
      .where((entry) => entry.startTime.toLocal().weekday == when.weekday)
      .toList();
  final hour = history
      .where((entry) => entry.startTime.toLocal().hour == when.hour)
      .toList();
  final both = weekday
      .where((entry) => entry.startTime.toLocal().hour == when.hour)
      .toList();
  final cohort = matchTime
      ? [both, weekday, hour, history].firstWhere((set) => set.length >= 3)
      : history;
  final recent = cohort.take(10).toList();
  Duration elapsed(Journey journey) =>
      journey.endTime!.difference(journey.startTime);
  final durations = recent.map(elapsed).toList()..sort();
  final dwell = recent.map((entry) => commuteStoppedTime(entry)).toList()
    ..sort();
  Duration median(List<Duration> sorted) {
    final middle = sorted.length ~/ 2;
    return sorted.length.isOdd
        ? sorted[middle]
        : Duration(
            milliseconds:
                (sorted[middle - 1].inMilliseconds +
                    sorted[middle].inMilliseconds) ~/
                2,
          );
  }

  return CommutePrediction(
    typical: median(durations),
    fastest: durations.first,
    previous: elapsed(history.first),
    usualDwell: median(dwell),
    count: recent.length,
  );
}

/// The comparable hour is the tentative departure hour. Resolve boundary
/// changes, choosing the earlier candidate if two neighbouring hours disagree.
DateTime? suggestCommuteDeparture(
  Iterable<Journey> journeys,
  String routeId,
  DateTime desiredArrival,
) {
  final baseline = predictCommute(
    journeys,
    routeId,
    desiredArrival,
    matchTime: false,
  );
  if (baseline == null) return null;
  var departure = desiredArrival.subtract(baseline.typical);
  final candidates = <DateTime>{};
  while (candidates.add(departure)) {
    final matched = predictCommute(journeys, routeId, departure);
    if (matched == null) return departure;
    final revised = desiredArrival.subtract(matched.typical);
    if (revised == departure) return departure;
    departure = revised;
  }
  return candidates.reduce((a, b) => a.isBefore(b) ? a : b);
}

/// Returns one suggestion at most for each departure/arrival pair, even
/// when multiple methods or variants connect the same two places.
List<ForgottenCommute> findForgottenCommutes({
  required Iterable<CommuteVisit> visits,
  required Iterable<CommuteRoute> routes,
  required Iterable<Journey> journeys,
  required DateTime now,
  Map<String, Location> places = const {},
  Set<String> dismissed = const {},
}) {
  final cutoff = now.subtract(commuteVisitRetention);
  final ordered =
      visits
          .where(
            (visit) => !visit.at.isBefore(cutoff) && !visit.at.isAfter(now),
          )
          .toList()
        ..sort((a, b) => a.at.compareTo(b.at));
  final result = <ForgottenCommute>[];
  CommuteVisit? departure;
  for (final event in ordered) {
    if (!event.entered) {
      departure = event;
      continue;
    }
    final left = departure;
    departure = null;
    if (left == null || left.placeId == event.placeId) continue;
    final duration = event.at.difference(left.at);
    if (duration < const Duration(minutes: 3) ||
        duration > const Duration(hours: 4)) {
      continue;
    }
    final matches = routes
        .where(
          (route) =>
              route.originId == left.placeId &&
              route.destinationId == event.placeId,
        )
        .toList();
    if (matches.isEmpty) {
      final from = places[left.placeId];
      final to = places[event.placeId];
      if (from == null || to == null) continue;
      matches.add(
        CommuteRoute(
          id: 'estimated-${from.id}-${to.id}',
          originId: from.id,
          destinationId: to.id,
          originName: from.name,
          destinationName: to.name,
          method: CommuteMethod.other,
        ),
      );
    }
    final suggestion = ForgottenCommute(
      origin: left,
      destination: event,
      routes: matches,
    );
    if (dismissed.contains(suggestion.key)) continue;
    final overlapping = journeys.any(
      (journey) =>
          journey.id == suggestion.journeyId ||
          (!journey.isDraft &&
              journey.status != JourneyStatus.upcoming &&
              journey.startTime.isBefore(event.at) &&
              (journey.endTime ?? now).isAfter(left.at)),
    );
    if (!overlapping) result.add(suggestion);
  }
  return result.reversed.toList(growable: false);
}

/// Metres from a fix to the nearest part of the reference (not its vertices).
/// Adjacent samples on opposite sides of a recording gap are never joined.
double distanceFromCommutePath(
  double latitude,
  double longitude,
  List<List<TrackPoint>> segments,
) {
  const metresPerDegree = 111195.0;
  final xScale = metresPerDegree * math.cos(latitude * math.pi / 180);
  double wrappedLongitude(double value) =>
      ((value - longitude + 540) % 360) - 180;
  var shortest = double.infinity;
  for (final segment in segments) {
    double? prevX;
    double? prevY;
    for (final point in segment) {
      final x = wrappedLongitude(point.longitude) * xScale;
      final y = (point.latitude - latitude) * metresPerDegree;
      shortest = math.min(shortest, x * x + y * y);
      final ax = prevX;
      final ay = prevY;
      if (ax != null && ay != null) {
        final dx = x - ax;
        final dy = y - ay;
        final squaredLength = dx * dx + dy * dy;
        if (squaredLength > 0 && (x - ax).abs() < 180 * xScale) {
          final fraction = (-(ax * dx + ay * dy) / squaredLength).clamp(
            0.0,
            1.0,
          );
          final nx = ax + dx * fraction;
          final ny = ay + dy * fraction;
          shortest = math.min(shortest, nx * nx + ny * ny);
        }
      }
      prevX = x;
      prevY = y;
    }
  }
  return math.sqrt(shortest);
}

/// Drop runs around private endpoints without drawing a chord across a gap.
List<List<TrackPoint>> hideCommuteEndpoints(
  List<List<TrackPoint>> segments,
  Iterable<Location> endpoints, {
  double minimumRadius = 300,
}) {
  final result = <List<TrackPoint>>[];
  for (final segment in segments) {
    var visible = <TrackPoint>[];
    for (final point in segment) {
      final private = endpoints.any(
        (place) =>
            place.calculateDistance(point.latitude, point.longitude) <=
            math.max(minimumRadius, place.radiusMeters),
      );
      final previous = visible.lastOrNull;
      final crossesPrivateArea =
          previous != null &&
          !private &&
          endpoints.any(
            (place) =>
                distanceFromCommutePath(place.latitude, place.longitude, [
                  [previous, point],
                ]) <=
                math.max(minimumRadius, place.radiusMeters),
          );
      if (private || crossesPrivateArea) {
        if (visible.length > 1) result.add(visible);
        visible = [];
      }
      if (!private) visible.add(point);
    }
    if (visible.length > 1) result.add(visible);
  }
  return result;
}
