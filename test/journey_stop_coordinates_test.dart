import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/screens/journeys/journey_detail_screen.dart';
import 'package:daily_companion/services/storage_service.dart';

import 'visual_smoke_test.dart' show initTestStorage;

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  Future<(JourneyProvider, Journey)> routedTrip() async {
    final provider = JourneyProvider();
    final journey = Journey(
      destination: 'Pokhara',
      origin: 'Kathmandu',
      startTime: DateTime(2026, 10, 1, 8),
    );
    await provider.addJourney(journey);
    return (provider, journey);
  }

  JourneyStop stopById(JourneyProvider provider, Journey journey, String id) {
    return provider
        .getJourneyById(journey.id)!
        .sortedStops
        .firstWhere((stop) => stop.id == id);
  }

  group('coordinates parse from one pasted field', () {
    test('comma, space and bracket forms all yield the same pair', () {
      for (final text in [
        '27.71720, 85.32400',
        '27.71720 85.32400',
        '(27.71720, 85.32400)',
        '(27.71720 85.32400)',
        ' [27.71720, 85.32400] ',
      ]) {
        final pair = parseCoordinatePair(text);
        expect(pair, isNotNull, reason: text);
        expect(pair!.latitude, closeTo(27.7172, 1e-9), reason: text);
        expect(pair.longitude, closeTo(85.324, 1e-9), reason: text);
      }
    });

    test('a single number or a third value is not a pair', () {
      expect(parseCoordinatePair('27.7'), isNull);
      expect(parseCoordinatePair('27.7, 85.3, 100'), isNull);
      expect(parseCoordinatePair('north, east'), isNull);
      expect(parseCoordinatePair(''), isNull);
    });

    test('negative coordinates parse', () {
      final pair = parseCoordinatePair('-33.86880, 151.20930');
      expect(pair!.latitude, closeTo(-33.8688, 1e-9));
      expect(pair.longitude, closeTo(151.2093, 1e-9));
    });
  });

  group('coordinate validation', () {
    test('a complete, in-range pair passes', () {
      expect(coordinatePairError('27.7', '85.3'), isNull);
      expect(coordinatePairError('-90', '180'), isNull);
      expect(coordinatePairError('90', '-180'), isNull);
    });

    test('both fields are required together', () {
      const message = 'Enter both latitude and longitude.';
      expect(coordinatePairError('', ''), message);
      expect(coordinatePairError('27.7', ''), message);
      expect(coordinatePairError('', '85.3'), message);
    });

    test('latitude and longitude ranges are stated in the refusal', () {
      expect(
        coordinatePairError('91', '85.3'),
        'Latitude must be a number between -90 and 90.',
      );
      expect(
        coordinatePairError('abc', '85.3'),
        'Latitude must be a number between -90 and 90.',
      );
      expect(
        coordinatePairError('27.7', '-181'),
        'Longitude must be a number between -180 and 180.',
      );
      expect(
        coordinatePairError('27.7', 'east'),
        'Longitude must be a number between -180 and 180.',
      );
    });

    test('NaN and infinities are refused, not saved as coordinates', () {
      const latitudeError = 'Latitude must be a number between -90 and 90.';
      const longitudeError = 'Longitude must be a number between -180 and 180.';
      for (final value in ['NaN', 'Infinity', '-Infinity']) {
        expect(coordinatePairError(value, '85.3'), latitudeError);
        expect(coordinatePairError('27.7', value), longitudeError);
        // A pasted pair containing one is not a pair either, so it cannot
        // silently fill both fields.
        expect(parseCoordinatePair('$value, 85.3'), isNull);
        expect(parseCoordinatePair('27.7, $value'), isNull);
      }
    });

    test('the display keeps five decimals and an honest dash', () {
      expect(formatCoordinates(27.7, 85.324), '27.70000, 85.32400');
      expect(formatCoordinates(null, null), 'Not recorded');
      expect(formatCoordinates(27.7, null), 'Not recorded');
      // A corrupt stored value never renders as "NaN".
      expect(formatCoordinates(double.nan, 85.3), 'Not recorded');
      expect(formatCoordinates(27.7, double.infinity), 'Not recorded');
    });
  });

  group('a location edit leaves the log alone', () {
    test('loggedAt, arrivedAt, departedAt and atStop are preserved', () async {
      final (provider, journey) = await routedTrip();
      final arrived = DateTime(2026, 10, 1, 12, 30);
      final logged = DateTime(2026, 10, 2, 9);
      final stop = await provider.addStop(
        journey.id,
        'Junction',
        arrivedAt: arrived,
        loggedAt: logged,
        atStop: true,
        locationId: 'saved-place',
      );

      await provider.updateStop(
        journey.id,
        stop!.id,
        latitude: 27.7,
        longitude: 85.3,
      );

      final edited = stopById(provider, journey, stop.id);
      expect(edited.latitude, 27.7);
      expect(edited.longitude, 85.3);
      expect(edited.loggedAt, logged);
      expect(edited.arrivedAt, arrived);
      expect(edited.departedAt, isNull);
      expect(edited.atStop, isTrue);
      // A manual point is not the saved place.
      expect(edited.locationId, isNull);
    });

    test('a recorded departure survives a coordinate correction', () async {
      final (provider, journey) = await routedTrip();
      final arrived = DateTime(2026, 10, 1, 12, 30);
      final departed = arrived.add(const Duration(minutes: 25));
      final stop = await provider.addStop(
        journey.id,
        'Junction',
        arrivedAt: arrived,
      );
      await provider.markDeparted(journey.id, stop!.id, at: departed);

      await provider.updateStop(
        journey.id,
        stop.id,
        latitude: 27.7,
        longitude: 85.3,
      );

      final edited = stopById(provider, journey, stop.id);
      expect(edited.departedAt, departed);
      expect(edited.arrivedAt, arrived);
      expect(edited.atStop, isFalse);
      expect(edited.dwellMinutes, 25);
    });

    test('clearing the point removes both coordinates and the link', () async {
      final (provider, journey) = await routedTrip();
      final stop = await provider.addStop(
        journey.id,
        'Junction',
        latitude: 27.7,
        longitude: 85.3,
        locationId: 'saved-place',
      );

      await provider.updateStop(journey.id, stop!.id, clearCoordinates: true);

      final edited = stopById(provider, journey, stop.id);
      expect(edited.latitude, isNull);
      expect(edited.longitude, isNull);
      expect(edited.locationId, isNull);
    });

    test('a rename does not touch the saved-place link', () async {
      final (provider, journey) = await routedTrip();
      final stop = await provider.addStop(
        journey.id,
        'Junction',
        latitude: 27.7,
        longitude: 85.3,
        locationId: 'saved-place',
      );

      await provider.updateStop(journey.id, stop!.id, name: 'The junction');

      final edited = stopById(provider, journey, stop.id);
      expect(edited.name, 'The junction');
      expect(edited.locationId, 'saved-place');
      expect(edited.latitude, 27.7);
    });
  });
}
