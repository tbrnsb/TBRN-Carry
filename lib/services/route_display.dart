import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';

import '../models/index.dart';

/// Paint-time geometry. Each stop join connects the end of the numbered leg
/// to the start of the next leg, after any road matching or simplification.
class RouteDisplay {
  const RouteDisplay._(this.track, this._joins);

  final JourneyTrack track;
  final Map<int, JourneyStop> _joins;

  List<int> get stopJoins => List.unmodifiable(_joins.keys);
}

const _stopBoundaryTolerance = Duration(seconds: 75);
const _maxStopJoinMetres = 1500.0;

/// Suppresses samples inside confirmed stops and keeps their route legs split.
/// A separate connector represents the stop when both legs end close in time
/// to its boundaries. Genuine GPS interruptions always keep the legs apart.
RouteDisplay prepareRoute(JourneyTrack track, List<JourneyStop> stops) {
  final waypoints = {
    for (final stop in stops)
      if (stop.role == JourneyStopRole.waypoint) stop.id: stop,
  };
  final stopGaps = [
    for (final gap in track.gaps)
      if (waypoints.containsKey(gap.stopId)) gap,
  ];
  final inferredGaps = <TrackGap>[];
  for (final stop in waypoints.values) {
    final arrival = stop.arrivedAt;
    final departure = stop.departedAt;
    if (arrival == null || departure == null || !departure.isAfter(arrival)) {
      continue;
    }
    inferredGaps.add(
      TrackGap(
        fromAt: arrival,
        toAt: departure,
        stopId: stop.id,
        reason: 'stop',
      ),
    );
  }
  final dwell = [...stopGaps, ...inferredGaps];
  if (dwell.isEmpty) return RouteDisplay._(track, const {});

  final filtered = JourneyTrack(
    journeyId: track.journeyId,
    updatedAt: track.updatedAt,
    points: [
      for (final point in track.points)
        if (!dwell.any(
          (gap) =>
              point.at.isAfter(gap.fromAt) &&
              (gap.toAt?.isAfter(point.at) ?? true),
        ))
          point,
    ],
    gaps: [...track.gaps, ...inferredGaps],
  );
  final legs = filtered.segments();
  final joins = <int, JourneyStop>{};
  for (var index = 0; index + 1 < legs.length; index++) {
    final entry = legs[index].last;
    final exit = legs[index + 1].first;
    final gaps = filtered.gaps
        .where((gap) => gap.overlaps(entry.at, exit.at))
        .toList();
    final stopId = gaps.firstOrNull?.stopId;
    final stop = waypoints[stopId];
    if (stop == null ||
        gaps.any((gap) => gap.stopId != stopId || gap.isOpen) ||
        JourneyTrack.metresBetween(entry, exit) > _maxStopJoinMetres ||
        !_nearStopPin(stop, entry, exit, _maxStopJoinMetres)) {
      continue;
    }
    final arrival = gaps
        .map((gap) => gap.fromAt)
        .reduce((a, b) => a.isBefore(b) ? a : b);
    final departure = gaps
        .map((gap) => gap.toAt!)
        .reduce((a, b) => a.isAfter(b) ? a : b);
    if (arrival.difference(entry.at).abs() <= _stopBoundaryTolerance &&
        exit.at.difference(departure).abs() <= _stopBoundaryTolerance) {
      joins[index] = stop;
    }
  }
  return RouteDisplay._(filtered, joins);
}

bool _nearStopPin(
  JourneyStop stop,
  TrackPoint entry,
  TrackPoint exit,
  double limit,
) {
  final latitude = stop.latitude;
  final longitude = stop.longitude;
  if (latitude == null || longitude == null) return true;
  final pin = TrackPoint(
    latitude: latitude,
    longitude: longitude,
    at: entry.at,
  );
  return JourneyTrack.metresBetween(pin, entry) <= limit &&
      JourneyTrack.metresBetween(pin, exit) <= limit;
}

/// Compatibility for callers drawing solid lines through nearby stop pins.
/// Surfaces showing every stop connection can draw [RouteDisplay.stopJoins]
/// separately from the recorded legs in [prepareRoute].
List<List<LatLng>> routeDisplay(JourneyTrack track, List<JourneyStop> stops) {
  final display = prepareRoute(track, stops);
  final legs = display.track.simplifiedSegments();
  final lines = <List<LatLng>>[];
  for (var index = 0; index < legs.length; index++) {
    final leg = legs[index];
    final stop = display._joins[index - 1];
    final lat = stop?.latitude;
    final lng = stop?.longitude;
    if (stop != null &&
        lat != null &&
        lng != null &&
        _nearStopPin(stop, legs[index - 1].last, leg.first, 75)) {
      lines.last.add(LatLng(lat, lng));
    } else {
      lines.add([]);
    }
    lines.last.addAll(
      leg.map((point) => LatLng(point.latitude, point.longitude)),
    );
  }
  return lines;
}

Future<void> showTrackBreaks(
  BuildContext context,
  JourneyTrack track,
) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (context) {
    final time = DateFormat('MMM d, h:mm a');
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        children: [
          Text('Recording gaps', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          const Text(
            'Stops are separate. During these intervals the phone did not record a reliable path, so no distance was added.',
          ),
          for (final g in track.gaps)
            if (g.stopId == null && g.reason != 'stop')
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(switch (g.reason) {
                  'recording off' => 'Path recording switched off',
                  'position uncertain' => 'GPS position jumped',
                  'signal unavailable' =>
                    'No reliable GPS update for 75 seconds',
                  _ => 'Recording interrupted',
                }),
                subtitle: Text(
                  '${time.format(g.fromAt.toLocal())} – ${g.toAt == null ? 'still open' : time.format(g.toAt!.toLocal())}',
                ),
              ),
        ],
      ),
    );
  },
);
