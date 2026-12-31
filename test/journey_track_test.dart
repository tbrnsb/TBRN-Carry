import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/services/storage_service.dart';

import 'visual_smoke_test.dart' show initTestStorage;

TrackPoint _point(double lat, double lng, {int minute = 0}) => TrackPoint(
  latitude: lat,
  longitude: lng,
  at: DateTime(2026, 11, 16, 9, minute),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await initTestStorage();
  });

  setUp(() async {
    await StorageService().clear();
  });

  group('the recorded path model', () {
    test('distance is the sum of consecutive legs', () {
      final track = JourneyTrack(
        journeyId: 'trip',
        points: [_point(27.7000, 85.3000), _point(27.7010, 85.3000, minute: 1)],
        updatedAt: DateTime(2026, 11, 16),
      );

      // 0.001 degrees of latitude is ~111 m.
      expect(track.distanceMeters, closeTo(111, 3));
      expect(track.distanceText, '111 m');
    });

    test('a long track reports kilometres', () {
      final track = JourneyTrack(
        journeyId: 'trip',
        points: [_point(27.70, 85.30), _point(27.72, 85.30, minute: 5)],
        updatedAt: DateTime(2026, 11, 16),
      );

      expect(track.distanceText, '2.2 km');
    });

    test('a track with fewer than two points is empty', () {
      final track = JourneyTrack(
        journeyId: 'trip',
        points: [_point(27.7, 85.3)],
        updatedAt: DateTime(2026, 11, 16),
      );
      expect(track.isEmpty, isTrue);
    });

    test('drawing keeps the ends and caps the point count', () {
      final points = [
        for (var i = 0; i < 100; i++)
          _point(27.70 + i * 0.0001, 85.30, minute: i),
      ];
      final track = JourneyTrack(
        journeyId: 'trip',
        points: points,
        updatedAt: DateTime(2026, 11, 16),
      );

      final simplified = track.simplified(limit: 10);
      expect(simplified, hasLength(10));
      expect(simplified.first.latitude, points.first.latitude);
      expect(simplified.last.latitude, points.last.latitude);
    });

    test('simplification keeps the strongest turn within its budget', () {
      final points = [
        for (var i = 0; i < 80; i++) _point(27.7 + i * .0001, 85.3, minute: i),
        for (var i = 1; i < 60; i++)
          _point(27.7079, 85.3 + i * .0001, minute: 79 + i),
      ];
      final track = JourneyTrack(
        journeyId: 'corner',
        points: points,
        updatedAt: points.last.at,
      );

      expect(track.simplified(limit: 3), [
        points.first,
        points[79],
        points.last,
      ]);
      expect(track.points, hasLength(139));
    });

    test('a long trip retains early samples beyond the old cap', () {
      final points = [
        for (var i = 0; i <= 5000; i++)
          _point(27.70 + i * 0.00001, 85.30, minute: i),
      ];
      final full = JourneyTrack(
        journeyId: 'trip',
        points: points,
        updatedAt: DateTime(2026, 11, 16),
      );
      final next = full.withPoint(_point(27.8, 85.3, minute: 900));

      expect(next.points, hasLength(5002));
      expect(next.points[1], same(points[1]));
      expect(next.points.first.latitude, points.first.latitude);
      expect(next.points.last.latitude, 27.8);
    });

    test('JSON survives a round trip and refuses a bad point', () {
      final track = JourneyTrack(
        journeyId: 'trip',
        points: [_point(27.7, 85.3), _point(27.71, 85.31, minute: 2)],
        updatedAt: DateTime(2026, 11, 16, 10),
      );

      final restored = JourneyTrack.fromJson('trip', track.toJson());
      expect(restored, isNotNull);
      expect(restored!.points, hasLength(2));
      expect(restored.distanceMeters, closeTo(track.distanceMeters, 0.001));

      final bad = JourneyTrack.fromJson('trip', {
        'points': [
          {'latitude': 999, 'longitude': 85.3, 'at': '2026-11-16T09:00:00'},
          {'latitude': 27.7, 'longitude': 85.3, 'at': 'not a date'},
        ],
      });
      expect(bad!.points, isEmpty);
    });
  });

  test('a track is saved and read back from its own box', () async {
    final track = JourneyTrack(
      journeyId: 'trip-1',
      points: [_point(27.7, 85.3), _point(27.71, 85.31, minute: 1)],
      updatedAt: DateTime(2026, 11, 16, 9, 1),
    );
    await StorageService().saveJourneyTrack(track);

    final loaded = await StorageService().getJourneyTrack('trip-1');
    expect(loaded, isNotNull);
    expect(loaded!.points, hasLength(2));
    expect(loaded.journeyId, 'trip-1');

    await StorageService().deleteJourneyTrack('trip-1');
    expect(await StorageService().getJourneyTrack('trip-1'), isNull);
  });
}
