import 'package:daily_companion/models/journey_track.dart';
import 'package:daily_companion/services/local_roads.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  final now = DateTime(2026, 12, 20);
  TrackPoint fix(
    double lon, {
    double lat = 27.67004,
    double error = 7,
    int seconds = 0,
  }) => TrackPoint(
    latitude: lat,
    longitude: lon,
    accuracy: error,
    at: now.add(Duration(seconds: seconds)),
  );
  LocalWay road(double lat) =>
      (modes: 1, line: [LatLng(lat, 85.321), LatLng(lat, 85.322)]);
  test('walking path is local, method-specific and conservative near parallel roads', () {
    final local = LocalRoads([road(27.67)]);
    final p = fix(85.3213), q = fix(85.3215, seconds: 5);
    expect(
      local.project(p, q, RoadMode.walking).latitude,
      closeTo(27.67, .000001),
    );
    expect(local.project(p, q, RoadMode.driving).latitude, p.latitude);
    expect(
      local.project(fix(85.3213, error: 65), q, RoadMode.walking).latitude,
      p.latitude,
    );
    expect(
      local.project(p, fix(85.3214, seconds: 65), RoadMode.walking).latitude,
      p.latitude,
    );
    expect(
      LocalRoads([road(27.67), road(27.67008)])
          .project(p, q, RoadMode.walking)
          .latitude,
      p.latitude,
    );
    expect(
      local.project(p, fix(85.3213, lat: 27.6702), RoadMode.walking).latitude,
      p.latitude,
    );
  });
  test('only public road geometry is retained', () {
    final pack = LocalRoads.pack(
      '{"elements":[{"type":"node","id":1,"lat":27.67,"lon":85.321},{"type":"node","id":2,"lat":27.67,"lon":85.322},{"type":"way","tags":{"name":"Personal","highway":"footway"},"nodes":[1,2]},{"type":"way","tags":{"highway":"service","access":"private"},"nodes":[1,2]}]}',
    );
    expect(pack, isNot(contains('Personal')));
    expect(LocalRoads.read(pack).ways.single.modes, 1);
    expect(() => LocalRoads.pack('{"elements":[]}'), throwsFormatException);
  });
  test('matching cannot change the recording or add points across gaps', () {
    final original = JourneyTrack(
      journeyId: 'j',
      points: [
        fix(85.3211),
        fix(85.3212, seconds: 5),
        fix(85.3216, seconds: 60),
        fix(85.3217, seconds: 65),
      ],
      updatedAt: now,
      gaps: [
        TrackGap(
          fromAt: now.add(const Duration(seconds: 10)),
          toAt: now.add(const Duration(seconds: 55)),
        ),
      ],
    );
    final result = LocalRoads([road(27.67)]).match(original, RoadMode.walking);
    expect(result.map((e) => e.length), [2, 2]);
    expect(original.points.first.latitude, 27.67004);
  });
}
