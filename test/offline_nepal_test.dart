import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/services/local_roads.dart';
import 'package:daily_companion/services/nepal_roads.dart';
import 'package:daily_companion/services/route_display.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final base = DateTime(2026, 12, 21, 7);
  DateTime at(int seconds) => base.add(Duration(seconds: seconds));
  TrackPoint point(double latitude, int seconds) => TrackPoint(
    latitude: latitude,
    longitude: 85.31,
    at: at(seconds),
    accuracy: 6,
  );
  JourneyTrack track({List<TrackGap> gaps = const [], double exit = 27.7101}) =>
      JourneyTrack(
        journeyId: 'test',
        updatedAt: at(660),
        gaps: gaps,
        points: [
          point(27.709, 0),
          point(27.7099, 55),
          point(27.7114, 200),
          point(27.708, 350),
          point(exit, 605),
          point(27.711, 660),
        ],
      );
  final stop = JourneyStop(
    id: 'break',
    role: JourneyStopRole.waypoint,
    name: 'Lunch',
    order: 1,
    latitude: 27.71,
    longitude: 85.31,
    arrivedAt: at(60),
    departedAt: at(600),
  );

  test(
    'two cities have local street data and a country view loads independently',
    () async {
      for (final p in [
        const LatLng(27.71, 85.31),
        const LatLng(28.21, 83.99),
      ]) {
        final ids = NepalRoads.keys(
          p.latitude,
          p.longitude,
          p.latitude + .001,
          p.longitude + .001,
          16,
        );
        final cells = await NepalRoads.instance.load(ids);
        expect(cells.expand((cell) => cell.lines).length, greaterThan(100));
        expect(
          cells
              .expand((cell) => cell.lines)
              .every((line) => line.rank <= 3 && line.points.length >= 2),
          isTrue,
        );
      }
      final overview = NepalRoads.keys(26, 80, 31, 89, 16);
      expect(overview, ['0']);
      final country = (await NepalRoads.instance.load(overview)).single;
      expect(country.labels, isNotEmpty);
      expect(country.lines, isNotEmpty);
      expect(NepalRoads.keys(50, 10, 51, 11, 16), isEmpty);
    },
  );
  test('a confirmed stay hides loops and joins only nearby fixes, preserving raw data', () {
    final raw = track();
    final display = routeDisplay(raw, [stop]);
    expect(display.single.map((p) => p.latitude), [
      27.709,
      27.7099,
      27.71,
      27.7101,
      27.711,
    ]);
    expect(raw.points, hasLength(6));
    expect(raw.gaps, isEmpty);
    expect(routeDisplay(track(exit: 27.712), [stop]), hasLength(2));
  });
  test(
    'a recording interruption cannot be bridged as a stop or by matching roads',
    () async {
      final raw = track(
        gaps: [
          TrackGap(fromAt: at(55), toAt: at(605), reason: 'signal unavailable'),
        ],
      );
      expect(routeDisplay(raw, [stop]), hasLength(2));
      final matched = await NepalRoads.instance.match(raw, RoadMode.driving);
      expect(matched.map((s) => s.length), raw.segments().map((s) => s.length));
      expect(raw.interruptions, 1);
    },
  );
  test('a live stop stays open and cannot hide the approach', () {
    final raw = track(
      gaps: [TrackGap(fromAt: at(60), stopId: stop.id, reason: 'stop')],
    );
    expect(routeDisplay(raw, [stop]).single.map((p) => p.latitude), [
      27.709,
      27.7099,
    ]);
    expect(raw.interruptions, 0);
  });

  test('a wide stop joins the two recorded legs without keeping its loops', () {
    final raw = track(exit: 27.717);
    final rawDistance = raw.distanceMeters;
    final displayed = prepareRoute(raw, [stop]);
    final legs = displayed.track.segments();

    expect(displayed.stopJoins, [0]);
    expect(legs.map((leg) => leg.map((point) => point.latitude)), [
      [27.709, 27.7099],
      [27.717, 27.711],
    ]);
    expect(displayed.track.distanceMeters, lessThan(rawDistance));
    expect(raw.distanceMeters, rawDistance);
    expect(raw.points, hasLength(6));
    expect(raw.gaps, isEmpty);
    expect(prepareRoute(track(exit: 27.725), [stop]).stopJoins, isEmpty);
  });

  test('stop connectors require timed fixes and preserve any interruption', () {
    final interrupted = track(
      exit: 27.717,
      gaps: [
        TrackGap(fromAt: at(58), toAt: at(61), reason: 'signal unavailable'),
      ],
    );
    final displayed = prepareRoute(interrupted, [stop]);
    expect(displayed.track.segments(), hasLength(2));
    expect(displayed.stopJoins, isEmpty);
    expect(displayed.track.interruptions, 1);

    final raw = track();
    final delayed = JourneyTrack(
      journeyId: raw.journeyId,
      points: [...raw.points.take(4), point(27.7101, 690)],
      updatedAt: at(690),
    );
    expect(prepareRoute(delayed, [stop]).stopJoins, isEmpty);
  });
}
