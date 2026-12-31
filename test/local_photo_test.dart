import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/models/index.dart';

/// J6: photos are references to files on disk, stored as a nested map. They are
/// never bytes in Hive, and a record written before the field existed must keep
/// loading.
void main() {
  LocalPhoto sample() => LocalPhoto(
    path: '/data/user/0/app/files/journey_photos/a.jpg',
    originalPath: '/data/user/0/app/files/journey_photos/originals/a.jpg',
    crop: CropSpec(left: .25, top: 0, width: .5, height: 1, preset: '1:1'),
    latitude: 27.7172,
    longitude: 85.324,
    capturedAt: DateTime(2026, 10, 18, 9, 30),
  );

  group('LocalPhoto JSON', () {
    test('round-trips every field', () {
      final photo = sample();

      final restored = LocalPhoto.fromJson(
        jsonDecode(jsonEncode(photo.toJson())) as Map<String, dynamic>,
      );

      expect(restored.path, photo.path);
      expect(restored.latitude, photo.latitude);
      expect(restored.longitude, photo.longitude);
      expect(restored.capturedAt, photo.capturedAt);
      expect(restored, photo);
      expect(restored.hashCode, photo.hashCode);
      expect(
        LocalPhoto.fromJson({...photo.toJson(), 'originalPath': 'other.jpg'}),
        isNot(photo),
      );
      expect(
        LocalPhoto.fromJson({...photo.toJson(), 'crop': null}),
        isNot(photo),
      );
    });

    test('a missing capture point and time read back null', () {
      final restored = LocalPhoto.fromJson({'path': 'a.jpg'});

      expect(restored.path, 'a.jpg');
      expect(restored.latitude, isNull);
      expect(restored.longitude, isNull);
      expect(restored.capturedAt, isNull);
      expect(restored.originalPath, isNull);
      expect(restored.crop, isNull);
    });

    test(
      'invalid crop metadata is discarded while the display still loads',
      () {
        final photo = sample();
        final valid = photo.crop!.toJson();
        for (final invalid in [
          {...valid, 'left': double.nan},
          {...valid, 'top': double.infinity},
          {...valid, 'left': -.1},
          {...valid, 'width': 0},
          {...valid, 'height': 1.01},
          {...valid, 'top': .2},
          {...valid, 'left': '0.25'},
          {...valid, 'preset': 'unknown'},
          'invalid',
        ]) {
          final restored = LocalPhoto.fromJson({
            ...photo.toJson(),
            'crop': invalid,
          });
          expect(restored.crop, isNull, reason: '$invalid');
          expect(restored.path, photo.path);
        }
        expect(
          () =>
              CropSpec(left: .8, top: 0, width: .5, height: 1, preset: 'Free'),
          throwsArgumentError,
        );
      },
    );
  });

  group('ChecklistItem.photo', () {
    ChecklistItem item({LocalPhoto? photo}) => ChecklistItem(
      id: 'item-1',
      checklistId: 'list-1',
      name: 'Camera',
      photo: photo,
    );

    test('round-trips as a nested map, not bytes', () {
      final original = item(photo: sample());

      final json = original.toJson();
      final restored = ChecklistItem.fromJson(json);

      expect(json['photo'], isA<Map>());
      expect(json['photo'].keys, isNot(contains('bytes')));
      expect(restored.photo, sample());
    });

    test('a legacy item without the key loads with no photo', () {
      final legacy = <String, dynamic>{
        'id': 'item-1',
        'checklistId': 'list-1',
        'name': 'Camera',
        'isChecked': 0,
        'createdAt': DateTime(2026, 10, 1).toIso8601String(),
      };

      final restored = ChecklistItem.fromJson(legacy);

      expect(restored.photo, isNull);
      expect(restored.name, 'Camera');
    });

    test('copyWith replaces and clears the photo', () {
      final original = item(photo: sample());

      expect(
        original.copyWith(photo: LocalPhoto(path: 'b.jpg')).photo?.path,
        'b.jpg',
      );
      expect(original.copyWith(clearPhoto: true).photo, isNull);
    });
  });

  group('Journey.coverPhoto', () {
    Map<String, dynamic> journeyJson({Map<String, dynamic>? cover}) => {
      'id': 'trip-1',
      'destination': 'Pokhara',
      'origin': 'Kathmandu',
      'notes': '',
      'items': <String>[],
      'startTime': DateTime(2026, 10, 1, 8).toIso8601String(),
      'completed': 0,
      'createdAt': DateTime(2026, 10, 1).toIso8601String(),
      'updatedAt': DateTime(2026, 10, 1).toIso8601String(),
      'coverPhoto': ?cover,
    };

    test('round-trips as a nested map', () {
      final photo = sample();
      final journey = Journey.fromJson(journeyJson(cover: photo.toJson()));

      expect(journey.coverPhoto, photo);
      expect(journey.toJson()['coverPhoto'], isA<Map>());
    });

    test('a legacy journey loads with no cover', () {
      final journey = Journey.fromJson(journeyJson());

      expect(journey.coverPhoto, isNull);
      expect(journey.destination, 'Pokhara');
    });

    test('copyWith replaces and clears the cover', () {
      final journey = Journey.fromJson(journeyJson(cover: sample().toJson()));

      expect(
        journey
            .copyWith(coverPhoto: LocalPhoto(path: 'b.jpg'))
            .coverPhoto
            ?.path,
        'b.jpg',
      );
      expect(journey.copyWith(clearCoverPhoto: true).coverPhoto, isNull);
      // The stops are not disturbed by a cover change.
      expect(
        journey.copyWith(clearCoverPhoto: true).stops.length,
        journey.stops.length,
      );
    });
  });

  group('JourneyStop.photo', () {
    JourneyStop stop({LocalPhoto? photo}) => JourneyStop(
      id: 'stop-1',
      journeyId: 'trip-1',
      role: JourneyStopRole.waypoint,
      name: 'Junction',
      order: 1,
      photo: photo,
    );

    test('round-trips as a nested map', () {
      final original = stop(photo: sample());

      final restored = JourneyStop.fromJson(original.toJson());

      expect(restored.photo, sample());
      expect(original.toJson()['photo'], isA<Map>());
    });

    test('a legacy stop loads with no photo', () {
      final legacy = <String, dynamic>{
        'id': 'stop-1',
        'journeyId': 'trip-1',
        'role': 'waypoint',
        'name': 'Junction',
        'order': 1,
      };

      expect(JourneyStop.fromJson(legacy).photo, isNull);
    });

    test('copyWith replaces and clears the photo', () {
      final original = stop(photo: sample());

      expect(
        original.copyWith(photo: LocalPhoto(path: 'b.jpg')).photo?.path,
        'b.jpg',
      );
      expect(original.copyWith(clearPhoto: true).photo, isNull);
    });
  });
}
