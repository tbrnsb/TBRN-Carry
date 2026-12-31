import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/services/photo_store.dart';
import 'package:daily_companion/services/storage_service.dart';

import 'visual_smoke_test.dart' show initTestStorage;

/// J6: whatever deletes the record deletes its photo file. The store is
/// injected so the test can point it at a temporary folder.
void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  late Directory temp;
  late PhotoStore store;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('photo_cleanup_test');
    store = PhotoStore(root: Directory('${temp.path}/journey_photos'));
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  Future<LocalPhoto> pick(String name) async {
    final file = File('${temp.path}/$name');
    await file.writeAsBytes([1, 2, 3]);
    return store.savePickedFile(file.path);
  }

  Future<ChecklistProvider> checklistProviderWith(
    List<(ChecklistItem, LocalPhoto)> entries, {
    String name = 'Packing',
  }) async {
    final provider = ChecklistProvider(photoStore: store);
    addTearDown(provider.dispose);
    await provider.initialize();
    final checklist = Checklist(name: name, description: '');
    await provider.addChecklist(checklist);
    for (final (item, photo) in entries) {
      await provider.addItemToChecklist(
        checklist.id,
        ChecklistItem(
          id: item.id,
          checklistId: checklist.id,
          name: item.name,
          photo: photo,
        ),
      );
    }
    return provider;
  }

  test('deleting a checklist item deletes its photo', () async {
    final photo = await pick('a.jpg');
    final provider = await checklistProviderWith([
      (ChecklistItem(id: 'i1', checklistId: '', name: 'Camera'), photo),
    ]);

    await provider.deleteChecklistItem('i1');

    expect(await File(photo.path).exists(), isFalse);
  });

  test('deleting a checklist deletes every item photo it owns', () async {
    final first = await pick('a.jpg');
    final second = await pick('b.jpg');
    final provider = await checklistProviderWith([
      (ChecklistItem(id: 'i1', checklistId: '', name: 'Camera'), first),
      (ChecklistItem(id: 'i2', checklistId: '', name: 'Battery'), second),
    ]);
    final checklistId = provider.checklists.single.id;

    await provider.deleteChecklist(checklistId);

    expect(await File(first.path).exists(), isFalse);
    expect(await File(second.path).exists(), isFalse);
  });

  test('replacing an item photo deletes the old file at once', () async {
    final oldPhoto = await pick('a.jpg');
    final provider = await checklistProviderWith([
      (ChecklistItem(id: 'i1', checklistId: '', name: 'Camera'), oldPhoto),
    ]);
    final replacement = await pick('b.jpg');

    await provider.setItemPhoto('i1', replacement);

    expect(await File(oldPhoto.path).exists(), isFalse);
    expect(await File(replacement.path).exists(), isTrue);
    expect(provider.checklists.single.items.single.photo, replacement);
  });

  test('clearing the photo leaves no file and no reference', () async {
    final photo = await pick('a.jpg');
    final provider = await checklistProviderWith([
      (ChecklistItem(id: 'i1', checklistId: '', name: 'Camera'), photo),
    ]);

    await provider.setItemPhoto('i1', null);

    expect(await File(photo.path).exists(), isFalse);
    expect(provider.checklists.single.items.single.photo, isNull);
  });

  group('journeys', () {
    Future<JourneyProvider> journeyProviderWith(Journey journey) async {
      final provider = JourneyProvider(photoStore: store);
      addTearDown(provider.dispose);
      await provider.initialize();
      await provider.addJourney(journey);
      return provider;
    }

    test('deleting a journey deletes the cover and stop photos', () async {
      final cover = await pick('cover.jpg');
      final stopPhoto = await pick('stop.jpg');
      final journey = Journey(
        destination: 'Pokhara',
        origin: 'Kathmandu',
        startTime: DateTime(2026, 10, 18, 8),
        coverPhoto: cover,
      );
      final provider = await journeyProviderWith(journey);
      final stop = await provider.addStop(journey.id, 'Junction');
      await provider.setStopPhoto(journey.id, stop!.id, stopPhoto);

      await provider.deleteJourney(journey.id);

      expect(await File(cover.path).exists(), isFalse);
      expect(await File(stopPhoto.path).exists(), isFalse);
    });

    test('deleting a stop deletes its photo only', () async {
      final stopPhoto = await pick('stop.jpg');
      final cover = await pick('cover.jpg');
      final journey = Journey(
        destination: 'Pokhara',
        origin: 'Kathmandu',
        startTime: DateTime(2026, 10, 18, 8),
        coverPhoto: cover,
      );
      final provider = await journeyProviderWith(journey);
      final stop = await provider.addStop(journey.id, 'Junction');
      await provider.setStopPhoto(journey.id, stop!.id, stopPhoto);

      expect(await provider.deleteStop(journey.id, stop.id), isTrue);

      expect(await File(stopPhoto.path).exists(), isFalse);
      expect(await File(cover.path).exists(), isTrue);
    });

    test('replacing a cover deletes the old file', () async {
      final oldCover = await pick('old.jpg');
      final journey = Journey(
        destination: 'Pokhara',
        origin: 'Kathmandu',
        startTime: DateTime(2026, 10, 18, 8),
        coverPhoto: oldCover,
      );
      final provider = await journeyProviderWith(journey);
      final newCover = await pick('new.jpg');

      await provider.setJourneyCover(journey.id, newCover);

      expect(await File(oldCover.path).exists(), isFalse);
      expect(provider.getJourneyById(journey.id)!.coverPhoto, newCover);
    });
  });
}
