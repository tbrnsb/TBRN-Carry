import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/services/photo_store.dart';
import 'package:daily_companion/services/storage_service.dart';

import 'visual_smoke_test.dart' show initTestStorage;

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

  Future<Checklist> newPack([String id = 'pack']) async {
    final checklist = Checklist(id: id, name: 'Pack', description: '');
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
  }) async {
    final item = ChecklistItem(
      checklistId: checklist.id,
      name: name,
      parentId: parentId,
      order: order ?? 0,
      isGroup: isGroup,
      isChecked: isChecked,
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

  ChecklistItem byId(Checklist checklist, String id) =>
      checklist.items.firstWhere((item) => item.id == id);

  Future<ChecklistProvider> reload() async {
    final again = ChecklistProvider();
    await again.initialize();
    addTearDown(again.dispose);
    return again;
  }

  group('creating and renaming groups', () {
    test('addGroup appends a root group and persists it', () async {
      final checklist = await newPack();
      await add(checklist, 'Boots');

      final group = await provider.addGroup(checklist.id, 'Clothes');

      expect(group, isNotNull);
      expect(group!.isGroup, isTrue);
      expect(group.parentId, isNull);
      expect(checklist.roots.map((item) => item.name), ['Boots', 'Clothes']);

      final again = await reload();
      final roots = again.checklists.single.roots;
      expect(roots.last.name, 'Clothes');
      expect(roots.last.isGroup, isTrue);
    });

    test('a blank group name is refused', () async {
      final checklist = await newPack();
      expect(await provider.addGroup(checklist.id, '   '), isNull);
      expect(checklist.items, isEmpty);
    });

    test('renameChecklistItem renames a group on disk', () async {
      final checklist = await newPack();
      final group = await provider.addGroup(checklist.id, 'Clothes');

      await provider.renameChecklistItem(group!.id, 'Outfits');

      expect(byId(checklist, group.id).name, 'Outfits');
      final again = await reload();
      expect(again.checklists.single.items.single.name, 'Outfits');
    });
  });

  group('moving one level', () {
    test('an item moves under a root group and is appended', () async {
      final checklist = await newPack();
      final group = await provider.addGroup(checklist.id, 'Clothes');
      final a = await add(checklist, 'Socks');
      final b = await add(checklist, 'Shirt');

      await provider.moveToGroup(a.id, parentId: group!.id);
      await provider.moveToGroup(b.id, parentId: group.id);

      expect(byId(checklist, a.id).parentId, group.id);
      expect(checklist.childrenOf(group.id).map((item) => item.name), [
        'Socks',
        'Shirt',
      ]);
      expect(checklist.childrenOf(group.id).map((item) => item.order), [0, 1]);
      expect(checklist.roots.map((item) => item.order), [0]);

      final again = await reload();
      final loaded = again.checklists.single;
      expect(loaded.childrenOf(group.id).map((item) => item.name), [
        'Socks',
        'Shirt',
      ]);
    });

    test('a child moves back to the root list', () async {
      final checklist = await newPack();
      final group = await provider.addGroup(checklist.id, 'Clothes');
      final sock = await add(checklist, 'Socks');
      await provider.moveToGroup(sock.id, parentId: group!.id);

      await provider.moveToGroup(sock.id);

      expect(byId(checklist, sock.id).parentId, isNull);
      expect(checklist.roots.map((item) => item.name), ['Clothes', 'Socks']);
      expect(checklist.roots.map((item) => item.order), [0, 1]);
      expect(checklist.childrenOf(group.id), isEmpty);
    });

    test('a group cannot be moved inside a group', () async {
      final checklist = await newPack();
      final outer = await provider.addGroup(checklist.id, 'Clothes');
      final inner = await provider.addGroup(checklist.id, 'Shoes');

      await provider.moveToGroup(inner!.id, parentId: outer!.id);

      expect(byId(checklist, inner.id).parentId, isNull);
      expect(checklist.childrenOf(outer.id), isEmpty);
    });

    test('an unknown target is refused and nothing moves', () async {
      final checklist = await newPack();
      final item = await add(checklist, 'Boots');

      await provider.moveToGroup(item.id, parentId: 'no-such-group');

      expect(byId(checklist, item.id).parentId, isNull);
    });
  });

  group('reordering', () {
    test('reorderRoots writes 0..n-1 and persists', () async {
      final checklist = await newPack();
      final a = await add(checklist, 'A');
      final b = await add(checklist, 'B');
      final c = await add(checklist, 'C');

      await provider.reorderRoots(checklist.id, [c.id, a.id, b.id]);

      expect(checklist.roots.map((item) => item.name), ['C', 'A', 'B']);
      expect(checklist.roots.map((item) => item.order), [0, 1, 2]);
      final again = await reload();
      expect(again.checklists.single.roots.map((item) => item.name), [
        'C',
        'A',
        'B',
      ]);
    });

    test('reorderChildren writes the child order and persists', () async {
      final checklist = await newPack();
      final group = await provider.addGroup(checklist.id, 'Clothes');
      final a = await add(checklist, 'Socks', parentId: group!.id);
      final b = await add(checklist, 'Shirt', parentId: group.id);

      await provider.reorderChildren(checklist.id, group.id, [b.id, a.id]);

      expect(checklist.childrenOf(group.id).map((item) => item.name), [
        'Shirt',
        'Socks',
      ]);
      expect(checklist.childrenOf(group.id).map((item) => item.order), [0, 1]);
      final again = await reload();
      expect(
        again.checklists.single.childrenOf(group.id).map((item) => item.name),
        ['Shirt', 'Socks'],
      );
    });
  });

  group('drag-and-drop moves', () {
    test('a child moves to a position inside its own group', () async {
      final checklist = await newPack();
      final group = await provider.addGroup(checklist.id, 'Clothes');
      final a = await add(checklist, 'Socks', parentId: group!.id);
      final b = await add(checklist, 'Shirt', parentId: group.id);
      final c = await add(checklist, 'Hat', parentId: group.id);

      await provider.moveItemTo(c.id, group.id, 0);

      expect(checklist.childrenOf(group.id).map((item) => item.name), [
        'Hat',
        'Socks',
        'Shirt',
      ]);
      expect(checklist.childrenOf(group.id).map((item) => item.order), [
        0,
        1,
        2,
      ]);
      expect(byId(checklist, a.id).parentId, group.id);
      expect(byId(checklist, b.id).parentId, group.id);

      final again = await reload();
      expect(
        again.checklists.single.childrenOf(group.id).map((item) => item.name),
        ['Hat', 'Socks', 'Shirt'],
      );
    });

    test('a child crosses into another group and is inserted', () async {
      final checklist = await newPack();
      final clothes = await provider.addGroup(checklist.id, 'Clothes');
      final shoes = await provider.addGroup(checklist.id, 'Shoes');
      final socks = await add(checklist, 'Socks', parentId: clothes!.id);
      await add(checklist, 'Shirt', parentId: clothes.id);
      final sandals = await add(checklist, 'Sandals', parentId: shoes!.id);

      await provider.moveItemTo(socks.id, shoes.id, 0);

      expect(checklist.childrenOf(clothes.id).map((item) => item.name), [
        'Shirt',
      ]);
      expect(checklist.childrenOf(clothes.id).map((item) => item.order), [0]);
      expect(checklist.childrenOf(shoes.id).map((item) => item.name), [
        'Socks',
        'Sandals',
      ]);
      expect(checklist.childrenOf(shoes.id).map((item) => item.order), [0, 1]);
      expect(byId(checklist, socks.id).parentId, shoes.id);
      expect(byId(checklist, sandals.id).parentId, shoes.id);

      final again = await reload();
      final loaded = again.checklists.single;
      expect(loaded.childrenOf(shoes.id).map((item) => item.name), [
        'Socks',
        'Sandals',
      ]);
    });

    test('a child promoted to the root lands at the requested index', () async {
      final checklist = await newPack();
      final first = await add(checklist, 'Passport');
      final group = await provider.addGroup(checklist.id, 'Clothes');
      final socks = await add(checklist, 'Socks', parentId: group!.id);
      final last = await add(checklist, 'Charger');

      await provider.moveItemTo(socks.id, null, 0);

      expect(byId(checklist, socks.id).parentId, isNull);
      expect(checklist.roots.map((item) => item.name), [
        'Socks',
        'Passport',
        'Clothes',
        'Charger',
      ]);
      expect(checklist.roots.map((item) => item.order), [0, 1, 2, 3]);
      expect(checklist.childrenOf(group.id), isEmpty);
      expect(byId(checklist, first.id).order, 1);
      expect(byId(checklist, last.id).order, 3);
    });

    test(
      'a group can be reordered among roots but never made a child',
      () async {
        final checklist = await newPack();
        final a = await provider.addGroup(checklist.id, 'A');
        final b = await provider.addGroup(checklist.id, 'B');

        await provider.moveItemTo(b!.id, null, 0);
        expect(checklist.roots.map((item) => item.name), ['B', 'A']);

        await provider.moveItemTo(a!.id, b.id, 0);
        expect(byId(checklist, a.id).parentId, isNull);
        expect(checklist.childrenOf(b.id), isEmpty);
      },
    );
  });

  group('toggling', () {
    test('a group ticks and unticks every child and itself', () async {
      final checklist = await newPack();
      final group = await provider.addGroup(checklist.id, 'Clothes');
      final a = await add(checklist, 'Socks', parentId: group!.id);
      final b = await add(checklist, 'Shirt', parentId: group.id);

      await provider.toggleItem(group.id);
      expect(byId(checklist, group.id).isChecked, isTrue);
      expect(byId(checklist, a.id).isChecked, isTrue);
      expect(byId(checklist, b.id).isChecked, isTrue);

      await provider.toggleItem(group.id);
      expect(byId(checklist, group.id).isChecked, isFalse);
      expect(byId(checklist, a.id).isChecked, isFalse);
      expect(byId(checklist, b.id).isChecked, isFalse);
    });

    test(
      'a child recomputes its parent: partial is unchecked, all is checked',
      () async {
        final checklist = await newPack();
        final group = await provider.addGroup(checklist.id, 'Clothes');
        final a = await add(checklist, 'Socks', parentId: group!.id);
        final b = await add(checklist, 'Shirt', parentId: group.id);

        await provider.toggleItem(a.id);
        expect(byId(checklist, group.id).isChecked, isFalse);

        await provider.toggleItem(b.id);
        expect(byId(checklist, group.id).isChecked, isTrue);

        await provider.toggleItem(a.id);
        expect(byId(checklist, group.id).isChecked, isFalse);
      },
    );

    test('an empty group toggles itself', () async {
      final checklist = await newPack();
      final group = await provider.addGroup(checklist.id, 'Empty');

      await provider.toggleItem(group!.id);
      expect(byId(checklist, group.id).isChecked, isTrue);
      expect(checklist.getProgress(), 1);
    });

    test('a child tick survives a reload', () async {
      final checklist = await newPack();
      final group = await provider.addGroup(checklist.id, 'Clothes');
      final a = await add(checklist, 'Socks', parentId: group!.id);

      await provider.toggleItem(a.id);

      final again = await reload();
      final loaded = again.checklists.single;
      expect(loaded.items.firstWhere((i) => i.id == a.id).isChecked, isTrue);
    });
  });

  group('a group tap derives its target from the children', () {
    test(
      'a fully ticked group plus a new unchecked child checks all on tap',
      () async {
        final checklist = await newPack();
        final group = await provider.addGroup(checklist.id, 'Clothes');
        await add(checklist, 'Socks', parentId: group!.id, isChecked: true);
        await add(checklist, 'Shirt', parentId: group.id, isChecked: true);
        // The heading is ticked because every child is.
        expect(byId(checklist, group.id).isChecked, isTrue);

        final hat = await add(checklist, 'Hat', parentId: group.id);

        // Adding an unchecked child must make the stored heading honest.
        expect(byId(checklist, group.id).isChecked, isFalse);
        expect(byId(checklist, hat.id).isChecked, isFalse);

        // The heading is indeterminate now; a tap checks everything.
        await provider.toggleItem(group.id);
        expect(byId(checklist, group.id).isChecked, isTrue);
        expect(
          checklist.childrenOf(group.id).every((c) => c.isChecked),
          isTrue,
        );
      },
    );

    test(
      'a fully ticked group plus a moved-in unchecked child checks all',
      () async {
        final checklist = await newPack();
        final clothes = await provider.addGroup(checklist.id, 'Clothes');
        await add(checklist, 'Socks', parentId: clothes!.id, isChecked: true);
        await add(checklist, 'Shirt', parentId: clothes.id, isChecked: true);
        expect(byId(checklist, clothes.id).isChecked, isTrue);

        final shoes = await provider.addGroup(checklist.id, 'Shoes');
        final boots = await add(checklist, 'Boots', parentId: shoes!.id);

        await provider.moveToGroup(boots.id, parentId: clothes.id);

        expect(byId(checklist, clothes.id).isChecked, isFalse);
        await provider.toggleItem(clothes.id);
        expect(
          checklist.childrenOf(clothes.id).every((c) => c.isChecked),
          isTrue,
        );
        expect(byId(checklist, boots.id).isChecked, isTrue);
      },
    );

    test('a partial group stored unchecked checks all on tap', () async {
      final checklist = await newPack();
      final group = await provider.addGroup(checklist.id, 'Clothes');
      await add(checklist, 'Socks', parentId: group!.id, isChecked: true);
      await add(checklist, 'Shirt', parentId: group.id);
      expect(byId(checklist, group.id).isChecked, isFalse);

      await provider.toggleItem(group.id);

      expect(byId(checklist, group.id).isChecked, isTrue);
      expect(checklist.childrenOf(group.id).every((c) => c.isChecked), isTrue);
    });

    test(
      'the only unchecked child moving out makes the heading checked',
      () async {
        final checklist = await newPack();
        final group = await provider.addGroup(checklist.id, 'Clothes');
        await add(checklist, 'Socks', parentId: group!.id, isChecked: true);
        final shirt = await add(checklist, 'Shirt', parentId: group.id);
        expect(byId(checklist, group.id).isChecked, isFalse);

        await provider.moveToGroup(shirt.id);

        expect(byId(checklist, group.id).isChecked, isTrue);
        expect(checklist.childrenOf(group.id).map((i) => i.name), ['Socks']);
      },
    );

    test('deleting a checked child keeps the heading honest', () async {
      final checklist = await newPack();
      final group = await provider.addGroup(checklist.id, 'Clothes');
      final socks = await add(
        checklist,
        'Socks',
        parentId: group!.id,
        isChecked: true,
      );
      await add(checklist, 'Shirt', parentId: group.id, isChecked: true);
      expect(byId(checklist, group.id).isChecked, isTrue);

      await provider.deleteChecklistItem(socks.id);

      expect(byId(checklist, group.id).isChecked, isTrue);
      expect(checklist.childrenOf(group.id).single.name, 'Shirt');
    });
  });

  group('replaceChecklistItems is authoritative', () {
    test('a row missing from the draft is deleted and stays gone', () async {
      final checklist = await newPack();
      final a = await add(checklist, 'A');
      final b = await add(checklist, 'B');
      await add(checklist, 'C');

      await provider.replaceChecklistItems(checklist.id, [
        byId(checklist, a.id),
        byId(checklist, b.id),
      ]);

      expect(checklist.items.map((i) => i.name), ['A', 'B']);
      final again = await reload();
      expect(again.checklists.single.items.map((i) => i.name), ['A', 'B']);
    });

    test('removing a group promotes its children in the draft', () async {
      final checklist = await newPack();
      final group = await provider.addGroup(checklist.id, 'Clothes');
      final socks = await add(checklist, 'Socks', parentId: group!.id);
      final shirt = await add(checklist, 'Shirt', parentId: group.id);
      final root = await add(checklist, 'Passport');

      // The editor's Save sends the final draft: the group is gone and the
      // children are top-level rows.
      final draft = [
        byId(checklist, root.id).copyWith(order: 0),
        byId(checklist, socks.id).copyWith(clearParent: true, order: 1),
        byId(checklist, shirt.id).copyWith(clearParent: true, order: 2),
      ];
      await provider.replaceChecklistItems(checklist.id, draft);

      expect(checklist.items.any((i) => i.id == group.id), isFalse);
      expect(byId(checklist, socks.id).parentId, isNull);
      expect(byId(checklist, shirt.id).parentId, isNull);

      final again = await reload();
      final loaded = again.checklists.single;
      expect(loaded.items.any((i) => i.id == group.id), isFalse);
      expect(loaded.items.where((i) => i.parentId == null), hasLength(3));
      expect(loaded.roots.map((i) => i.name), ['Passport', 'Socks', 'Shirt']);
    });

    test('moved and reordered rows persist with contiguous order', () async {
      final checklist = await newPack();
      final group = await provider.addGroup(checklist.id, 'Clothes');
      final socks = await add(checklist, 'Socks', parentId: group!.id);
      final shirt = await add(checklist, 'Shirt', parentId: group.id);
      final root = await add(checklist, 'Passport');

      final draft = [
        byId(checklist, root.id).copyWith(order: 1),
        byId(checklist, group.id).copyWith(order: 0),
        byId(checklist, shirt.id).copyWith(order: 0),
        byId(checklist, socks.id).copyWith(order: 1),
      ];
      await provider.replaceChecklistItems(checklist.id, draft);

      final again = await reload();
      final loaded = again.checklists.single;
      expect(loaded.roots.map((i) => i.name), ['Clothes', 'Passport']);
      expect(loaded.roots.map((i) => i.order), [0, 1]);
      expect(loaded.childrenOf(group.id).map((i) => i.name), [
        'Shirt',
        'Socks',
      ]);
      expect(loaded.childrenOf(group.id).map((i) => i.order), [0, 1]);
    });

    test('an untouched photo survives a save', () async {
      final temp = Directory.systemTemp.createTempSync('replace_photo');
      addTearDown(() => temp.deleteSync(recursive: true));
      final file = File('${temp.path}/keep.png')..writeAsBytesSync([1, 2, 3]);
      final p = ChecklistProvider(photoStore: PhotoStore(root: temp));
      await p.initialize();
      addTearDown(p.dispose);

      final checklist = Checklist(id: 'pack', name: 'Pack', description: '');
      await p.addChecklist(checklist);
      final photo = LocalPhoto(path: file.path);
      final keep = ChecklistItem(
        id: 'keep',
        checklistId: checklist.id,
        name: 'Camera',
        photo: photo,
      );
      await p.addItemToChecklist(checklist.id, keep);

      await p.replaceChecklistItems(checklist.id, [
        keep.copyWith(name: 'Camera', order: 0),
      ]);

      expect(
        p.checklists.single.items.single.photo?.path,
        file.path,
        reason: 'the row kept its photo reference',
      );
      expect(
        file.existsSync(),
        isTrue,
        reason: 'a surviving file is not deleted',
      );
    });

    test(
      'a removed photo is deleted once, even when two rows shared it',
      () async {
        final temp = Directory.systemTemp.createTempSync(
          'replace_photo_delete',
        );
        addTearDown(() => temp.deleteSync(recursive: true));
        final file = File('${temp.path}/gone.png')..writeAsBytesSync([4, 5, 6]);
        final p = ChecklistProvider(photoStore: PhotoStore(root: temp));
        await p.initialize();
        addTearDown(p.dispose);

        final checklist = Checklist(id: 'pack', name: 'Pack', description: '');
        await p.addChecklist(checklist);
        final photo = LocalPhoto(path: file.path);
        await p.addItemToChecklist(
          checklist.id,
          ChecklistItem(
            id: 'a',
            checklistId: checklist.id,
            name: 'Camera',
            photo: photo,
          ),
        );
        await p.addItemToChecklist(
          checklist.id,
          ChecklistItem(
            id: 'b',
            checklistId: checklist.id,
            name: 'Charger',
            photo: photo,
          ),
        );

        await p.replaceChecklistItems(checklist.id, const []);

        expect(p.checklists.single.items, isEmpty);
        expect(file.existsSync(), isFalse);
      },
    );
  });

  group('deleting', () {
    test(
      'deleting a group promotes its children and keeps their order',
      () async {
        final checklist = await newPack();
        final group = await provider.addGroup(checklist.id, 'Clothes');
        final a = await add(checklist, 'Socks', parentId: group!.id);
        final b = await add(checklist, 'Shirt', parentId: group.id);
        final loose = await add(checklist, 'Boots');

        await provider.deleteChecklistItem(group.id);

        expect(byId(checklist, a.id).parentId, isNull);
        expect(byId(checklist, b.id).parentId, isNull);
        expect(checklist.items.any((item) => item.id == group.id), isFalse);
        expect(checklist.items, hasLength(3));
        expect(checklist.roots.map((item) => item.name), [
          'Boots',
          'Socks',
          'Shirt',
        ]);
        expect(checklist.roots.map((item) => item.order), [0, 1, 2]);
        expect(byId(checklist, loose.id).parentId, isNull);

        final again = await reload();
        final loaded = again.checklists.single;
        expect(loaded.items, hasLength(3));
        expect(loaded.items.where((item) => item.parentId == null).length, 3);
      },
    );
  });

  group('clear completed and reset', () {
    test(
      'clear completed deletes checked leaves but keeps unchecked children',
      () async {
        final checklist = await newPack();
        final group = await provider.addGroup(checklist.id, 'Clothes');
        final checkedChild = await add(
          checklist,
          'Socks',
          parentId: group!.id,
          isChecked: true,
        );
        final uncheckedChild = await add(
          checklist,
          'Shirt',
          parentId: group.id,
        );
        final doneRoot = await add(checklist, 'Boots', isChecked: true);
        final emptyDone = await provider.addGroup(checklist.id, 'Done heading');
        await provider.toggleItem(emptyDone!.id);
        final allDone = await provider.addGroup(checklist.id, 'All done');
        final d = await add(
          checklist,
          'D',
          parentId: allDone!.id,
          isChecked: true,
        );
        final e = await add(
          checklist,
          'E',
          parentId: allDone.id,
          isChecked: true,
        );

        await provider.clearCompletedItems(checklist.id);

        final ids = checklist.items.map((item) => item.id).toSet();
        expect(ids, {group.id, uncheckedChild.id});
        expect(ids, isNot(contains(checkedChild.id)));
        expect(ids, isNot(contains(doneRoot.id)));
        expect(ids, isNot(contains(emptyDone.id)));
        expect(ids, isNot(contains(allDone.id)));
        expect(ids, isNot(contains(d.id)));
        expect(ids, isNot(contains(e.id)));
        expect(byId(checklist, group.id).isChecked, isFalse);
        expect(byId(checklist, uncheckedChild.id).isChecked, isFalse);
      },
    );

    test('reset unchecks everything and keeps the groups', () async {
      final checklist = await newPack();
      final group = await provider.addGroup(checklist.id, 'Clothes');
      final child = await add(
        checklist,
        'Socks',
        parentId: group!.id,
        isChecked: true,
      );
      final root = await add(checklist, 'Boots', isChecked: true);
      await provider.toggleItem(group.id);

      await provider.resetChecklist(checklist.id);

      expect(checklist.items, hasLength(3));
      expect(byId(checklist, group.id).isGroup, isTrue);
      expect(byId(checklist, group.id).isChecked, isFalse);
      expect(byId(checklist, child.id).isChecked, isFalse);
      expect(byId(checklist, root.id).isChecked, isFalse);

      final again = await reload();
      expect(again.checklists.single.items, hasLength(3));
    });
  });

  group('cloning structure', () {
    test('duplicate copies parent, order and group and resets ticks', () async {
      final checklist = await newPack();
      final group = await provider.addGroup(checklist.id, 'Clothes');
      await add(checklist, 'Socks', parentId: group!.id, isChecked: true);
      await add(checklist, 'Shirt', parentId: group.id);
      await add(checklist, 'Boots', isChecked: true);

      await provider.duplicateChecklist(checklist.id);

      final copy = provider.checklists.firstWhere(
        (row) => row.name == 'Pack (copy)',
      );
      final copiedGroup = copy.roots.singleWhere((item) => item.isGroup);
      expect(copiedGroup.name, 'Clothes');
      expect(copiedGroup.isChecked, isFalse);
      final children = copy.childrenOf(copiedGroup.id);
      expect(children.map((item) => item.name), ['Socks', 'Shirt']);
      expect(children.map((item) => item.parentId), [
        copiedGroup.id,
        copiedGroup.id,
      ]);
      expect(children.map((item) => item.order), [0, 1]);
      expect(copy.items.every((item) => !item.isChecked), isTrue);
      expect(
        copy.items.map((item) => item.id),
        isNot(contains(group.id)),
        reason: 'a copy gets fresh ids',
      );

      final again = await reload();
      final loadedCopy = again.checklists.firstWhere(
        (row) => row.name == 'Pack (copy)',
      );
      expect(
        loadedCopy.childrenOf(
          loadedCopy.roots.singleWhere((i) => i.isGroup).id,
        ),
        hasLength(2),
      );
    });

    test('saveAsPreset copies the group structure, unticked', () async {
      final checklist = await newPack();
      final group = await provider.addGroup(checklist.id, 'Clothes');
      await add(checklist, 'Socks', parentId: group!.id, isChecked: true);

      expect(await provider.saveAsPreset(checklist.id), isTrue);

      final preset = provider.presets.single;
      final presetGroup = preset.roots.singleWhere((item) => item.isGroup);
      final presetChild = preset.childrenOf(presetGroup.id).single;
      expect(presetGroup.name, 'Clothes');
      expect(presetChild.name, 'Socks');
      expect(presetChild.parentId, presetGroup.id);
      expect(presetChild.isChecked, isFalse);
      expect(presetGroup.isChecked, isFalse);
    });
  });
}
