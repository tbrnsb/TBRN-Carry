import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/services/storage_service.dart';

import 'visual_smoke_test.dart' show initTestStorage;

/// Delegates to the real singleton, but can pretend a target was only half
/// written. That is the one failure the merge must refuse to delete around.
class _BrokenTargetReadStorage implements StorageService {
  final StorageService _real = StorageService();
  bool breakReads = false;

  @override
  Future<void> addChecklist(Checklist checklist) =>
      _real.addChecklist(checklist);

  @override
  Future<List<Checklist>> getAllChecklists() => _real.getAllChecklists();

  @override
  Future<Checklist?> getChecklist(String id) async {
    final found = await _real.getChecklist(id);
    if (breakReads && found != null) {
      return Checklist(
        id: found.id,
        name: found.name,
        description: found.description,
        items: const [],
        createdAt: found.createdAt,
        updatedAt: found.updatedAt,
      );
    }
    return found;
  }

  @override
  Future<void> updateChecklist(Checklist checklist) =>
      _real.updateChecklist(checklist);

  @override
  Future<void> deleteChecklist(String id) => _real.deleteChecklist(id);

  @override
  Future<void> addChecklistItem(ChecklistItem item) =>
      _real.addChecklistItem(item);

  @override
  Future<void> updateChecklistItem(ChecklistItem item) =>
      _real.updateChecklistItem(item);

  @override
  Future<void> deleteChecklistItem(String id) => _real.deleteChecklistItem(id);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    await StorageService().clear();
  });

  late ChecklistProvider provider;

  setUp(() async {
    provider = ChecklistProvider();
    await provider.initialize();
    addTearDown(provider.dispose);
  });

  Future<Checklist> newPack(String id, String name, {String? journeyId}) async {
    final checklist = Checklist(
      id: id,
      name: name,
      description: '',
      journeyId: journeyId,
    );
    await provider.addChecklist(checklist);
    return checklist;
  }

  Future<ChecklistItem> add(
    Checklist checklist,
    String name, {
    String? parentId,
    int? order,
    bool isGroup = false,
    bool isChecked = false,
    LocalPhoto? photo,
  }) async {
    final item = ChecklistItem(
      checklistId: checklist.id,
      name: name,
      parentId: parentId,
      order: order ?? 0,
      isGroup: isGroup,
      isChecked: isChecked,
      photo: photo,
    );
    await provider.addItemToChecklist(
      checklist.id,
      item,
      parentId: parentId,
      order: order,
      isGroup: isGroup,
    );
    return checklist.items.firstWhere((row) => row.id == item.id);
  }

  /// Source: group "Clothes" (Socks, Shirt) and root "Boots".
  /// Target: group "clothes" (socks, ticked) and root "Passport".
  Future<
    ({
      Checklist source,
      Checklist target,
      ChecklistItem sourceGroup,
      ChecklistItem targetGroup,
    })
  >
  seedOverlappingPacks() async {
    final source = await newPack('source', 'Trip pack');
    final sourceGroup = await provider.addGroup(source.id, 'Clothes');
    await add(source, 'Socks', parentId: sourceGroup!.id);
    await add(source, 'Shirt', parentId: sourceGroup.id);
    await add(source, 'Boots');

    final target = await newPack('target', 'Home pack');
    final targetGroup = await provider.addGroup(target.id, 'clothes');
    await add(target, 'socks', parentId: targetGroup!.id, isChecked: true);
    await add(target, 'Passport');

    return (
      source: source,
      target: target,
      sourceGroup: sourceGroup,
      targetGroup: targetGroup,
    );
  }

  group('preview', () {
    test(
      'counts new items, duplicates, merged groups and added groups',
      () async {
        final packs = await seedOverlappingPacks();
        final sourceShoes = await provider.addGroup(packs.source.id, 'Shoes');
        await add(packs.source, 'Sandals', parentId: sourceShoes!.id);

        final preview = provider.previewMerge('source', 'target');

        expect(preview.sourceName, 'Trip pack');
        expect(preview.targetName, 'Home pack');
        expect(preview.itemsToAdd, 3, reason: 'Shirt, Boots, Sandals');
        expect(
          preview.duplicatesSkipped,
          1,
          reason: 'socks under a merged group',
        );
        expect(preview.groupsMerged, 1);
        expect(preview.groupsAdded, 1);
        expect(preview.sourceWasJourneyPack, isFalse);
        expect(preview.hasChanges, isTrue);
      },
    );

    test('previewing a pack into itself reports nothing to do', () async {
      final packs = await seedOverlappingPacks();
      final preview = provider.previewMerge(packs.source.id, packs.source.id);

      expect(preview.itemsToAdd, 0);
      expect(preview.hasChanges, isFalse);
    });

    test('a journey source is flagged', () async {
      final source = await newPack('source', 'Trip pack', journeyId: 'trip-1');
      await add(source, 'Boots');
      final target = await newPack('target', 'Home pack');

      final preview = provider.previewMerge(source.id, target.id);

      expect(preview.sourceWasJourneyPack, isTrue);
    });
  });

  group('merging', () {
    test(
      'moves unique items, merges groups, skips duplicates and keeps ticks',
      () async {
        final packs = await seedOverlappingPacks();
        final sourceShirt = packs.source.items.firstWhere(
          (item) => item.name == 'Shirt',
        );
        await provider.toggleItem(sourceShirt.id);

        final result = await provider.mergeChecklists('source', 'target');

        expect(result.success, isTrue, reason: result.error ?? '');
        expect(result.itemsAdded, 2);
        expect(result.duplicatesSkipped, 1);
        expect(result.groupsMerged, 1);
        expect(result.groupsAdded, 0);
        expect(result.targetItemCount, 5);

        final target = provider.checklists.singleWhere((c) => c.id == 'target');
        final group = target.roots.singleWhere((item) => item.isGroup);
        expect(
          group.name,
          'clothes',
          reason: 'the target group keeps its name',
        );
        expect(target.childrenOf(group.id).map((item) => item.name), [
          'socks',
          'Shirt',
        ]);
        final shirt = target
            .childrenOf(group.id)
            .firstWhere((item) => item.name == 'Shirt');
        expect(
          shirt.isChecked,
          isTrue,
          reason: 'the tick came across with the row',
        );
        final socks = target
            .childrenOf(group.id)
            .firstWhere((item) => item.name == 'socks');
        expect(
          socks.isChecked,
          isTrue,
          reason: 'the kept duplicate kept its tick',
        );
        expect(group.isChecked, isTrue, reason: 'every child is now ticked');
        expect(target.roots.map((item) => item.name), [
          'clothes',
          'Passport',
          'Boots',
        ]);

        // Source is gone from both memory and the box.
        expect(provider.checklists.map((c) => c.id), isNot(contains('source')));
        expect(await StorageService().getChecklist('source'), isNull);
      },
    );

    test('a source tick wins over an unticked duplicate', () async {
      final source = await newPack('source', 'Trip pack');
      await add(source, 'Towel', isChecked: true);
      final target = await newPack('target', 'Home pack');
      await add(target, ' towel ');

      final result = await provider.mergeChecklists(source.id, target.id);

      expect(result.success, isTrue);
      expect(result.duplicatesSkipped, 1);
      final merged = provider.checklists.singleWhere((c) => c.id == 'target');
      expect(merged.items.single.isChecked, isTrue);
      expect(merged.items, hasLength(1));
    });

    test('a missing source group is added with its children', () async {
      final source = await newPack('source', 'Trip pack');
      final shoes = await provider.addGroup(source.id, 'Shoes');
      await add(source, 'Sandals', parentId: shoes!.id, isChecked: true);
      final target = await newPack('target', 'Home pack');

      final result = await provider.mergeChecklists(source.id, target.id);

      expect(result.success, isTrue);
      expect(result.groupsAdded, 1);
      final merged = provider.checklists.singleWhere((c) => c.id == 'target');
      final added = merged.roots.singleWhere((item) => item.isGroup);
      expect(added.name, 'Shoes');
      expect(merged.childrenOf(added.id).single.name, 'Sandals');
      expect(merged.childrenOf(added.id).single.isChecked, isTrue);
      expect(added.isChecked, isTrue);
    });

    test('photos move by reference and no file is deleted', () async {
      final temp = Directory.systemTemp.createTempSync('pack_merge_photo');
      addTearDown(() => temp.deleteSync(recursive: true));
      final picture = File('${temp.path}/camera.png')
        ..writeAsBytesSync([9, 8, 7]);

      final source = await newPack('source', 'Trip pack');
      await add(source, 'Camera', photo: LocalPhoto(path: picture.path));
      await add(source, 'Charger', photo: LocalPhoto(path: picture.path));
      final target = await newPack('target', 'Home pack');
      await add(target, 'camera');

      final result = await provider.mergeChecklists(source.id, target.id);

      expect(result.success, isTrue);
      final merged = provider.checklists.singleWhere((c) => c.id == 'target');
      final kept = merged.items.firstWhere((item) => item.name == 'camera');
      final added = merged.items.firstWhere((item) => item.name == 'Charger');
      expect(
        kept.photo?.path,
        picture.path,
        reason: 'the kept row had no photo, so it borrows the reference',
      );
      expect(added.photo?.path, picture.path);
      expect(
        picture.existsSync(),
        isTrue,
        reason: 'the source record is gone, but its file still belongs to the target',
      );
    });

    test('the source survives when the target cannot be verified', () async {
      final source = await newPack('source', 'Trip pack');
      await add(source, 'Boots');
      await newPack('target', 'Home pack');

      final guardedStorage = _BrokenTargetReadStorage();
      final guarded = ChecklistProvider(storage: guardedStorage);
      await guarded.initialize();
      addTearDown(guarded.dispose);
      guardedStorage.breakReads = true;

      final result = await guarded.mergeChecklists('source', 'target');

      expect(result.success, isFalse);
      expect(result.error, contains('kept'));
      expect(
        guarded.checklists.map((c) => c.id),
        containsAll(['source', 'target']),
      );
      expect(
        await StorageService().getChecklist('source'),
        isNotNull,
        reason: 'only a proven write may delete the source',
      );
    });

    test('a pack cannot be merged into itself', () async {
      final pack = await newPack('pack', 'Only pack');
      await add(pack, 'Boots');

      final result = await provider.mergeChecklists('pack', 'pack');

      expect(result.success, isFalse);
      expect(provider.checklists.single.items, hasLength(1));
    });

    test('a missing target fails and deletes nothing', () async {
      final source = await newPack('source', 'Trip pack');
      await add(source, 'Boots');

      final result = await provider.mergeChecklists('source', 'missing');

      expect(result.success, isFalse);
      expect(provider.checklists.map((c) => c.id), contains('source'));
      expect(await StorageService().getChecklist('source'), isNotNull);
    });

    test('a journey pack is not silently relinked', () async {
      final source = await newPack('source', 'Trip pack', journeyId: 'trip-1');
      await add(source, 'Boots');
      final target = await newPack('target', 'Home pack');

      final result = await provider.mergeChecklists(source.id, target.id);

      expect(result.success, isTrue);
      expect(result.sourceWasJourneyPack, isTrue);
      final merged = provider.checklists.singleWhere((c) => c.id == 'target');
      expect(merged.journeyId, isNull);
      expect(await StorageService().getChecklist('source'), isNull);
    });

    test('the merged target still has every row after a reload', () async {
      await seedOverlappingPacks();
      final result = await provider.mergeChecklists('source', 'target');
      expect(result.success, isTrue);

      final again = ChecklistProvider();
      await again.initialize();
      addTearDown(again.dispose);

      final loaded = again.checklists.single;
      expect(loaded.id, 'target');
      expect(loaded.items, hasLength(result.targetItemCount));
      final group = loaded.roots.singleWhere((item) => item.isGroup);
      expect(loaded.childrenOf(group.id).map((item) => item.name), [
        'socks',
        'Shirt',
      ]);
      expect(loaded.items.any((item) => item.name == 'Boots'), isTrue);
    });
  });
}
