import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/services/storage_service.dart';

import 'visual_smoke_test.dart' show initTestStorage;

ChecklistItem _item(
  String id, {
  String checklistId = 'c1',
  String? parentId,
  int order = 0,
  bool isGroup = false,
  bool isChecked = false,
  DateTime? createdAt,
}) {
  return ChecklistItem(
    id: id,
    checklistId: checklistId,
    name: id,
    parentId: parentId,
    order: order,
    isGroup: isGroup,
    isChecked: isChecked,
    createdAt: createdAt ?? DateTime(2026, 1, 1),
  );
}

void main() {
  group('ChecklistItem JSON', () {
    test('a legacy map loads flat, first and as a normal item', () {
      final item = ChecklistItem.fromJson({
        'id': 'i1',
        'checklistId': 'c1',
        'name': 'Boots',
        'isChecked': 1,
        'createdAt': DateTime(2026, 1, 1).toIso8601String(),
      });

      expect(item.parentId, isNull);
      expect(item.order, 0);
      expect(item.isGroup, isFalse);
      expect(item.isChecked, isTrue);
    });

    test('parent, order and group survive a round trip', () {
      final group = _item('group-1', order: 2, isGroup: true);
      final child = _item('child-1', parentId: 'group-1', order: 1);

      final groupBack = ChecklistItem.fromJson(group.toJson());
      final childBack = ChecklistItem.fromJson(child.toJson());

      expect(groupBack.order, 2);
      expect(groupBack.isGroup, isTrue);
      expect(groupBack.parentId, isNull);
      expect(childBack.parentId, 'group-1');
      expect(childBack.order, 1);
      expect(childBack.isGroup, isFalse);
    });

    test('copyWith changes every new field and can clear the parent', () {
      final child = _item('child-1', parentId: 'group-1', order: 3);

      final renamed = child.copyWith(name: 'Socks', order: 0, isGroup: false);
      expect(renamed.name, 'Socks');
      expect(renamed.order, 0);
      expect(renamed.parentId, 'group-1');

      final promoted = child.copyWith(clearParent: true);
      expect(promoted.parentId, isNull);
      expect(promoted.id, child.id);
    });
  });

  group('one level on load', () {
    test('a child of a root group stays a child', () {
      final list = Checklist(
        name: 'Pack',
        description: '',
        items: [
          _item('group', isGroup: true, order: 0),
          _item('child', parentId: 'group', order: 0),
        ],
      );

      expect(list.items, hasLength(2));
      expect(list.items.last.parentId, 'group');
    });

    test('a missing parent becomes a root instead of disappearing', () {
      final list = Checklist(
        name: 'Pack',
        description: '',
        items: [_item('orphan', parentId: 'missing')],
      );

      expect(list.items, hasLength(1));
      expect(list.items.single.parentId, isNull);
      expect(list.items.single.name, 'orphan');
    });

    test('a parent that is not a group becomes a root', () {
      final list = Checklist(
        name: 'Pack',
        description: '',
        items: [
          _item('plain'),
          _item('child', parentId: 'plain'),
        ],
      );

      expect(list.items, hasLength(2));
      expect(list.items.every((item) => item.parentId == null), isTrue);
    });

    test('depth two is flattened: a grandchild becomes a root', () {
      final list = Checklist(
        name: 'Pack',
        description: '',
        items: [
          _item('group', isGroup: true),
          _item('child', parentId: 'group'),
          _item('grandchild', parentId: 'child'),
        ],
      );

      expect(list.items, hasLength(3), reason: 'nothing may be dropped');
      final grandchild = list.items.firstWhere((i) => i.id == 'grandchild');
      expect(grandchild.parentId, isNull);
      final child = list.items.firstWhere((i) => i.id == 'child');
      expect(child.parentId, 'group');
    });

    test('a group cannot live inside a group', () {
      final list = Checklist(
        name: 'Pack',
        description: '',
        items: [
          _item('outer', isGroup: true),
          _item('inner', isGroup: true, parentId: 'outer'),
        ],
      );

      final inner = list.items.firstWhere((i) => i.id == 'inner');
      expect(inner.parentId, isNull);
      expect(inner.isGroup, isTrue);
      expect(list.items, hasLength(2));
    });

    test('an item may not parent itself', () {
      final list = Checklist(
        name: 'Pack',
        description: '',
        items: [_item('self', parentId: 'self')],
      );

      expect(list.items.single.parentId, isNull);
      expect(list.items, hasLength(1));
    });
  });

  group('ordering and progress', () {
    test('roots and children sort by order, then creation', () {
      final list = Checklist(
        name: 'Pack',
        description: '',
        items: [
          _item('c', order: 2),
          _item('a', order: 0),
          _item('b', order: 1),
          _item('g', order: 1, isGroup: true),
          _item('g2', parentId: 'g', order: 2),
          _item('g1', parentId: 'g', order: 1),
        ],
      );

      expect(list.roots.map((i) => i.id), ['a', 'b', 'g', 'c']);
      expect(list.childrenOf('g').map((i) => i.id), ['g1', 'g2']);
    });

    test('progress counts leaves; a group with children is a heading', () {
      final list = Checklist(
        name: 'Pack',
        description: '',
        items: [
          _item('group', isGroup: true),
          _item('child-a', parentId: 'group', isChecked: true),
          _item('child-b', parentId: 'group'),
          _item('loose', isChecked: true),
          _item('empty-group', isGroup: true, isChecked: true),
        ],
      );

      expect(list.progressItems.map((i) => i.id), [
        'child-a',
        'child-b',
        'loose',
        'empty-group',
      ]);
      expect(list.checkedCount, 3);
      expect(list.getProgress(), closeTo(0.75, 0.0001));
    });

    test('a pack with only a filled group has no progress rows of its own', () {
      final list = Checklist(
        name: 'Pack',
        description: '',
        items: [
          _item('group', isGroup: true),
          _item('child', parentId: 'group', isChecked: true),
        ],
      );

      expect(list.progressItems.map((i) => i.id), ['child']);
      expect(list.getProgress(), 1);
    });

    test('an empty pack reports zero progress', () {
      expect(Checklist(name: 'Empty', description: '').getProgress(), 0);
    });
  });

  group('storage', () {
    setUpAll(() async {
      await initTestStorage();
    });

    setUp(() async {
      await StorageService().clear();
    });

    test('items come back sorted by order', () async {
      final storage = StorageService();
      final checklist = Checklist(id: 'c1', name: 'Pack', description: '');
      await storage.addChecklist(checklist);
      await storage.addChecklistItem(_item('last', order: 2));
      await storage.addChecklistItem(_item('first', order: 0));
      await storage.addChecklistItem(_item('middle', order: 1));

      final loaded = (await storage.getAllChecklists()).single;
      expect(loaded.items.map((i) => i.id), ['first', 'middle', 'last']);
    });

    test('a legacy pack with no orders keeps its insertion order', () async {
      final storage = StorageService();
      final checklist = Checklist(id: 'c1', name: 'Pack', description: '');
      await storage.addChecklist(checklist);
      final stamp = DateTime(2026, 1, 1);
      // All orders zero and the SAME timestamp, so only the box iteration index
      // can keep these in the order the user added them.
      await storage.addChecklistItem(_item('a', createdAt: stamp));
      await storage.addChecklistItem(_item('b', createdAt: stamp));
      await storage.addChecklistItem(_item('c', createdAt: stamp));

      final loaded = (await storage.getAllChecklists()).single;
      expect(loaded.items.map((i) => i.id), ['a', 'b', 'c']);
      expect(
        loaded.items.map((i) => i.order),
        everyElement(0),
        reason: 'reading must not rewrite legacy rows',
      );
    });

    test('parent, order and group survive a storage round trip', () async {
      final storage = StorageService();
      final checklist = Checklist(id: 'c1', name: 'Pack', description: '');
      await storage.addChecklist(checklist);
      await storage.addChecklistItem(_item('group', order: 2, isGroup: true));
      await storage.addChecklistItem(
        _item('child', parentId: 'group', order: 1, isChecked: true),
      );

      final loaded = (await storage.getAllChecklists()).single;
      final group = loaded.items.firstWhere((i) => i.id == 'group');
      final child = loaded.items.firstWhere((i) => i.id == 'child');

      expect(group.isGroup, isTrue);
      expect(group.order, 2);
      expect(child.parentId, 'group');
      expect(child.order, 1);
      expect(child.isChecked, isTrue);
    });

    test('an updated item persists its new parent and order', () async {
      final storage = StorageService();
      final checklist = Checklist(id: 'c1', name: 'Pack', description: '');
      await storage.addChecklist(checklist);
      await storage.addChecklistItem(_item('group', isGroup: true));
      await storage.addChecklistItem(_item('child', order: 1));

      final loaded = (await storage.getAllChecklists()).single;
      final child = loaded.items.firstWhere((i) => i.id == 'child');
      await storage.updateChecklistItem(
        child.copyWith(parentId: 'group', order: 0),
      );

      final again = (await storage.getAllChecklists()).single;
      final updated = again.items.firstWhere((i) => i.id == 'child');
      expect(updated.parentId, 'group');
      expect(updated.order, 0);
    });
  });
}
