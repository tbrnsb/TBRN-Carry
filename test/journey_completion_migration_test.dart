import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/services/storage_service.dart';

import 'visual_smoke_test.dart' show initTestStorage;

/// J5's completion migration: a 1.2.0 record with an end time but `completed`
/// false was an inconsistency the old reader tolerated. It is rewritten to
/// completed exactly once, silently.
void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  Future<void> seedLegacy(Map<String, dynamic> record) async {
    final box = await Hive.openBox<Map>(StorageService.journeysBox);
    await box.put(record['id'] as String, record);
  }

  Map<String, dynamic> legacyRecord({
    required String id,
    required bool completed,
    required DateTime start,
    DateTime? end,
    DateTime? updatedAt,
  }) {
    return {
      'id': id,
      'destination': 'Pokhara',
      'origin': 'Kathmandu',
      'notes': '',
      'items': <String>[],
      'startTime': start.toIso8601String(),
      if (end != null) 'endTime': end.toIso8601String(),
      'completed': completed ? 1 : 0,
      'createdAt': start.toIso8601String(),
      'updatedAt': (updatedAt ?? start).toIso8601String(),
    };
  }

  test('completed false with an end time is rewritten, exactly once', () async {
    final started = DateTime(2026, 10, 18, 8);
    final ended = DateTime(2026, 10, 20, 18);
    await seedLegacy(
      legacyRecord(
        id: 'legacy-1',
        completed: false,
        start: started,
        end: ended,
        updatedAt: DateTime(2026, 10, 20, 19),
      ),
    );

    final firstLoad = await StorageService().getAllJourneys();
    final migrated = firstLoad.single;
    expect(migrated.completed, isTrue);
    expect(migrated.endTime, ended);
    expect(migrated.plannedEndTime, isNull);

    // The rewrite landed in storage: a fresh read sees it without a second
    // rewrite. updatedAt is the tell — a second rewrite would stamp a new one.
    final rewrittenAt = await Hive.openBox<Map>(StorageService.journeysBox)
        .then((box) => box.get('legacy-1')!['updatedAt']);

    final secondLoad = await StorageService().getAllJourneys();
    expect(secondLoad.single.completed, isTrue);
    final afterSecondRead = await Hive.openBox<Map>(StorageService.journeysBox)
        .then((box) => box.get('legacy-1')!['updatedAt']);
    expect(afterSecondRead, rewrittenAt);
  });

  test('the single-record read performs the same rewrite', () async {
    final started = DateTime(2026, 10, 18, 8);
    await seedLegacy(
      legacyRecord(
        id: 'legacy-2',
        completed: false,
        start: started,
        end: DateTime(2026, 10, 20, 18),
      ),
    );

    final journey = await StorageService().getJourney('legacy-2');

    expect(journey, isNotNull);
    expect(journey!.completed, isTrue);
    expect(journey.plannedEndTime, isNull);
  });

  test('an already-completed record is left untouched', () async {
    final started = DateTime(2026, 10, 18, 8);
    final stamp = DateTime(2026, 10, 20, 19);
    await seedLegacy(
      legacyRecord(
        id: 'legacy-3',
        completed: true,
        start: started,
        end: DateTime(2026, 10, 20, 18),
        updatedAt: stamp,
      ),
    );

    final journey = (await StorageService().getAllJourneys()).single;

    expect(journey.completed, isTrue);
    expect(journey.updatedAt, stamp);
  });
}
