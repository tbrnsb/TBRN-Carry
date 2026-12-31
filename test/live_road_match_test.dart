import 'dart:async';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/services/live_road_match.dart';
import 'package:daily_companion/services/local_roads.dart';
import 'package:daily_companion/services/nepal_roads.dart';
import 'package:daily_companion/screens/journeys/route_sketch.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  final start = DateTime(2026, 3, 1);
  final points = List.generate(
    9,
    (i) => TrackPoint(
      latitude: 27.68 + i * .0015,
      longitude: 85.32,
      accuracy: 7,
      at: start.add(Duration(seconds: i * 6)),
    ),
  );
  JourneyTrack route(int n, {List<TrackGap> gaps = const []}) => JourneyTrack(
    journeyId: 'walk',
    points: points.take(n).toList(),
    updatedAt: points[n - 1].at,
    gaps: gaps,
  );
  List<LatLng> project(List<RoadPair> pairs) => [
    for (final (p, _) in pairs) LatLng(p.latitude, p.longitude + .00004),
  ];
  Future<void> drain() => Future<void>.delayed(Duration.zero);

  test(
    'live updates only project the changed endpoint and new fixes',
    () async {
      final batches = <List<RoadPair>>[];
      final match = LiveRoadMatch(
        () {},
        project: (pairs, _) async {
          batches.add(pairs);
          return project(pairs);
        },
      );
      final original = route(4);
      final before = original.distanceMeters;
      match.update(original, RoadMode.walking);
      await drain();
      expect(match.adjusted, 4);
      match.update(original.withPoint(points[4]), RoadMode.walking);
      expect(match.segments.single.first.longitude, closeTo(85.32004, 1e-9));
      expect(match.segments.single.last.longitude, 85.32);
      await drain();
      expect(batches.map((batch) => batch.length), [4, 2]);
      expect(batches.last, [(points[3], points[4]), (points[4], points[3])]);
      expect(original.distanceMeters, before);
      expect(original.points.first.longitude, 85.32);
      match.dispose();
    },
  );

  test(
    'rapid growth, a new break and switching to GPS invalidate stale work',
    () async {
      final pending = Completer<List<LatLng>>();
      final batches = <List<RoadPair>>[];
      var callbacks = 0;
      final match = LiveRoadMatch(
        () => callbacks++,
        project: (pairs, mode) async {
          batches.add(pairs);
          return batches.length == 1 ? pending.future : project(pairs);
        },
      );
      match.update(route(3), RoadMode.walking);
      match.update(route(4), RoadMode.walking);
      final split = route(
        5,
        gaps: [
          TrackGap(
            fromAt: points[1].at,
            toAt: points[3].at,
            reason: 'interrupted',
          ),
        ],
      );
      match.update(split, RoadMode.driving);
      expect(batches, hasLength(1));
      pending.complete(project(batches.first));
      await drain();
      expect(batches, hasLength(2));
      expect(match.segments.map((line) => line.length), [2, 1, 2]);
      expect(match.segments[1].single.longitude, 85.32);
      expect(batches.last, [
        (points[0], points[1]),
        (points[1], points[0]),
        (points[3], points[4]),
        (points[4], points[3]),
      ]);
      expect(callbacks, 1);
      match.update(split, null);
      expect(match.adjusted, 0);
      expect(
        match.segments.expand((s) => s).every((p) => p.longitude == 85.32),
        isTrue,
      );
      match.dispose();
    },
  );

  test(
    'failed projections keep GPS and disposal drops pending results',
    () async {
      var callbacks = 0;
      final match = LiveRoadMatch(
        () => callbacks++,
        project: (_, _) async => throw StateError('bad cell'),
      );
      match.update(route(2), RoadMode.cycling);
      await drain();
      expect(match.failed, isTrue);
      expect(match.busy, isFalse);
      expect(match.segments.single, hasLength(2));
      match.update(route(3), RoadMode.walking);
      match.dispose();
      await drain();
      expect(callbacks, 1);
    },
  );

  test('sketch hides endpoints, short trips, wrong trips and signal gaps', () {
    final trip = Journey(
      id: 'walk',
      origin: 'A',
      destination: 'B',
      startTime: start,
    );
    expect(summarySketch(trip, route(4), null), isEmpty);
    final split = route(
      9,
      gaps: [
        TrackGap(
          fromAt: points[3].at,
          toAt: points[5].at,
          reason: 'interrupted',
        ),
      ],
    );
    final image = summarySketch(trip, split, null);
    expect(image.map((s) => s.length), [2, 2]);
    expect(
      summarySketch(
        Journey(id: 'other', origin: 'A', destination: 'B', startTime: start),
        split,
        null,
      ),
      isEmpty,
    );
    expect(split.points.length, 9);
  });
}
