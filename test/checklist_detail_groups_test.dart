import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/screens/checklists/add_checklist_screen.dart';
import 'package:daily_companion/screens/checklists/checklist_detail_screen.dart';
import 'package:daily_companion/screens/checklists/checklists_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'test_viewports.dart';

/// In-memory replacement for the Hive-backed service.
///
/// The group screen starts writes from gesture handlers and dialog buttons.
/// A Hive write started inside a fake-async widget test parks its work in a
/// zone that is gone by the next test and holds the box lock, so these tests
/// use a store whose Futures complete as microtasks. Persistence itself is
/// covered by `checklist_groups_provider_test.dart` against the real box.
class _MemoryStorage implements StorageService {
  final Map<String, Map<String, dynamic>> _checklists = {};
  final Map<String, Map<String, dynamic>> _items = {};
  final List<String> _insertion = [];

  /// When this id is read through [getChecklist], the returned record has no
  /// items. That is the merge's half-written target, and it must block the
  /// source delete.
  String? emptyReadFor;

  @override
  Future<void> addChecklist(Checklist checklist) async {
    _checklists[checklist.id] = Map<String, dynamic>.from(checklist.toJson());
  }

  @override
  Future<List<Checklist>> getAllChecklists() async => [
    for (final entry in _checklists.entries)
      Checklist.fromJson(entry.value, _itemsFor(entry.key)),
  ];

  @override
  Future<Checklist?> getChecklist(String id) async {
    final header = _checklists[id];
    if (header == null) return null;
    if (emptyReadFor == id) {
      return Checklist.fromJson(header, const <ChecklistItem>[]);
    }
    return Checklist.fromJson(header, _itemsFor(id));
  }

  @override
  Future<void> updateChecklist(Checklist checklist) async {
    _checklists[checklist.id] = Map<String, dynamic>.from(checklist.toJson());
  }

  @override
  Future<void> deleteChecklist(String id) async {
    _checklists.remove(id);
    final ids = [
      for (final entry in _items.entries)
        if (entry.value['checklistId'] == id) entry.key,
    ];
    for (final itemId in ids) {
      _items.remove(itemId);
      _insertion.remove(itemId);
    }
  }

  @override
  Future<void> addChecklistItem(ChecklistItem item) async {
    _items[item.id] = Map<String, dynamic>.from(item.toJson());
    if (!_insertion.contains(item.id)) _insertion.add(item.id);
  }

  @override
  Future<void> updateChecklistItem(ChecklistItem item) async {
    _items[item.id] = Map<String, dynamic>.from(item.toJson());
    if (!_insertion.contains(item.id)) _insertion.add(item.id);
  }

  @override
  Future<void> deleteChecklistItem(String id) async {
    _items.remove(id);
    _insertion.remove(id);
  }

  List<ChecklistItem> _itemsFor(String checklistId) => [
    for (final id in _insertion)
      if (_items[id]!['checklistId'] == checklistId)
        ChecklistItem.fromJson(Map<String, dynamic>.from(_items[id]!)),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

Widget _app(ChecklistProvider provider, Checklist checklist) {
  return ChangeNotifierProvider<ChecklistProvider>.value(
    value: provider,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      home: ChecklistDetailScreen(checklist: checklist),
    ),
  );
}

Checklist _pack(ChecklistProvider provider, [String id = 'pack']) =>
    provider.checklists.firstWhere((checklist) => checklist.id == id);

ChecklistItem _child(Checklist pack, String name) =>
    pack.items.firstWhere((item) => item.name == name);

void main() {
  Future<ChecklistProvider> add(
    ChecklistProvider provider,
    String packId,
    String name, {
    String? id,
    String? parentId,
    int? order,
    bool isGroup = false,
    bool isChecked = false,
  }) async {
    final item = ChecklistItem(
      id: id,
      checklistId: packId,
      name: name,
      parentId: parentId,
      order: order ?? 0,
      isGroup: isGroup,
      isChecked: isChecked,
    );
    await provider.addItemToChecklist(
      packId,
      item,
      parentId: parentId,
      order: order,
      isGroup: isGroup,
    );
    return provider;
  }

  /// Pack: root Boots, group Clothes { Socks, Shirt }.
  Future<({ChecklistProvider provider, _MemoryStorage storage})> seedGrouped(
    WidgetTester tester, {
    bool partial = false,
    String? journeyId,
  }) async {
    return (await tester.runAsync(() async {
      final storage = _MemoryStorage();
      final provider = ChecklistProvider(storage: storage);
      await provider.initialize();
      final pack = Checklist(
        id: 'pack',
        name: 'Pack',
        description: '',
        journeyId: journeyId,
      );
      await provider.addChecklist(pack);
      await add(provider, pack.id, 'Boots', id: 'boots', order: 0);
      final group = await provider.addGroup(pack.id, 'Clothes');
      await add(
        provider,
        pack.id,
        'Socks',
        id: 'socks',
        parentId: group!.id,
        order: 0,
      );
      await add(
        provider,
        pack.id,
        'Shirt',
        id: 'shirt',
        parentId: group.id,
        order: 1,
      );
      if (partial) await provider.toggleItem('socks');
      return (provider: provider, storage: storage);
    }))!;
  }

  group('group rows', () {
    testWidgets('render children indented under their group, with a count', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final seed = await seedGrouped(tester);
      addTearDown(seed.provider.dispose);
      final pack = _pack(seed.provider);
      final group = pack.roots.singleWhere((item) => item.isGroup);
      final socks = pack.childrenOf(group.id).first;

      await tester.pumpWidget(_app(seed.provider, pack));
      await _settle(tester);

      expect(find.text('Clothes'), findsOneWidget);
      expect(find.text('Socks'), findsOneWidget);
      expect(find.text('Shirt'), findsOneWidget);
      expect(find.text('Boots'), findsOneWidget);
      expect(find.text('2 items'), findsOneWidget);

      final groupLeft = tester
          .getTopLeft(find.byKey(ValueKey('drag-${group.id}')))
          .dx;
      final childLeft = tester
          .getTopLeft(find.byKey(ValueKey('drag-${socks.id}')))
          .dx;
      expect(
        childLeft - groupLeft,
        20,
        reason: 'compact child inset leaves room for long names',
      );
      ListTile tile(String name) => tester.widget<ListTile>(
        find
            .ancestor(of: find.text(name), matching: find.byType(ListTile))
            .first,
      );
      expect(
        tile('Clothes').tileColor,
        Theme.of(tester.element(find.text('Clothes')))
            .colorScheme
            .surfaceContainerHigh,
      );
      expect(tile('Socks').tileColor, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a group checkbox ticks and unticks every child', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final seed = await seedGrouped(tester);
      addTearDown(seed.provider.dispose);
      final pack = _pack(seed.provider);
      final group = pack.roots.singleWhere((item) => item.isGroup);

      await tester.pumpWidget(_app(seed.provider, pack));
      await _settle(tester);

      final groupBox = find.byKey(ValueKey('checkbox-${group.id}'));
      expect(tester.widget<Checkbox>(groupBox).value, isFalse);

      await tester.tap(groupBox);
      await _settle(tester);
      expect(tester.widget<Checkbox>(groupBox).value, isTrue);
      expect(pack.childrenOf(group.id).every((item) => item.isChecked), isTrue);
      expect(
        _pack(seed.provider).roots
            .firstWhere((r) => r.id == group.id)
            .isChecked,
        isTrue,
      );

      await tester.tap(groupBox);
      await _settle(tester);
      expect(tester.widget<Checkbox>(groupBox).value, isFalse);
      expect(
        pack.childrenOf(group.id).every((item) => !item.isChecked),
        isTrue,
      );
    });

    testWidgets(
      'a partly checked group is indeterminate and a tap checks all',
      (tester) async {
        usePhoneLayout(tester, TestViewports.phonePortrait);
        final seed = await seedGrouped(tester, partial: true);
        addTearDown(seed.provider.dispose);
        final pack = _pack(seed.provider);
        final group = pack.roots.singleWhere((item) => item.isGroup);

        await tester.pumpWidget(_app(seed.provider, pack));
        await _settle(tester);

        final groupBox = find.byKey(ValueKey('checkbox-${group.id}'));
        final checkbox = tester.widget<Checkbox>(groupBox);
        expect(checkbox.tristate, isTrue);
        expect(checkbox.value, isNull, reason: 'one of two children is ticked');

        await tester.tap(groupBox);
        await _settle(tester);

        expect(tester.widget<Checkbox>(groupBox).value, isTrue);
        expect(
          pack.childrenOf(group.id).every((item) => item.isChecked),
          isTrue,
        );
      },
    );

    testWidgets(
      'a stored-checked group with a new unchecked child checks all on tap',
      (tester) async {
        usePhoneLayout(tester, TestViewports.phonePortrait);
        final seed = await seedGrouped(tester);
        addTearDown(seed.provider.dispose);
        final pack = _pack(seed.provider);
        final group = pack.roots.singleWhere((item) => item.isGroup);

        // Make the heading stored-checked, then add an unchecked child
        // underneath it. The old code read the stored flag and unticked
        // everything on the next tap.
        await tester.runAsync(() async {
          await seed.provider.toggleItem(group.id);
          await add(
            seed.provider,
            pack.id,
            'Hat',
            id: 'hat',
            parentId: group.id,
            order: 2,
          );
        });

        await tester.pumpWidget(_app(seed.provider, _pack(seed.provider)));
        await _settle(tester);

        final groupBox = find.byKey(ValueKey('checkbox-${group.id}'));
        expect(tester.widget<Checkbox>(groupBox).value, isNull);

        await tester.tap(groupBox);
        await _settle(tester);

        final after = _pack(seed.provider);
        expect(after.childrenOf(group.id).every((c) => c.isChecked), isTrue);
        expect(_child(after, 'Hat').isChecked, isTrue);
      },
    );

    testWidgets('ticking a child keeps its row and the stored order', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final seed = await seedGrouped(tester);
      addTearDown(seed.provider.dispose);
      final pack = _pack(seed.provider);

      await tester.pumpWidget(_app(seed.provider, pack));
      await _settle(tester);

      final socksBefore = tester.getTopLeft(find.text('Socks')).dy;

      await tester.tap(find.byKey(const ValueKey('checkbox-socks')));
      await _settle(tester);

      final after = _pack(seed.provider);
      final reloadedGroup = after.roots.singleWhere((item) => item.isGroup);
      expect(after.roots.map((item) => item.name), ['Boots', 'Clothes']);
      expect(after.childrenOf(reloadedGroup.id).map((item) => item.name), [
        'Socks',
        'Shirt',
      ], reason: 'a tick never reorders a row');
      expect(_child(after, 'Socks').isChecked, isTrue);
      expect(
        tester.getTopLeft(find.text('Socks')).dy,
        closeTo(socksBefore, 0.01),
      );
    });
  });

  group('group actions', () {
    testWidgets('New group then Add item preselects that group', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final seed = await seedGrouped(tester);
      addTearDown(seed.provider.dispose);
      final pack = _pack(seed.provider);

      await tester.pumpWidget(_app(seed.provider, pack));
      await _settle(tester);

      await tester.tap(find.byTooltip('Show menu'));
      await _settle(tester);
      await tester.tap(find.text('New group'));
      await _settle(tester);

      await tester.enterText(
        find.byKey(const ValueKey('new-group-name')),
        'Shoes',
      );
      await tester.tap(find.text('Create'));
      await _settle(tester);

      final after = _pack(seed.provider);
      final shoes = after.roots.singleWhere((item) => item.name == 'Shoes');
      expect(shoes.isGroup, isTrue);

      await tester.tap(find.byKey(ValueKey('item-menu-${shoes.id}')));
      await _settle(tester);
      await tester.tap(find.widgetWithText(PopupMenuItem<String>, 'Add item'));
      await _settle(tester);

      expect(
        tester
            .widget<DropdownButton<String?>>(
              find.byKey(const ValueKey('add-item-group')),
            )
            .value,
        shoes.id,
      );

      await tester.enterText(
        find.byKey(const ValueKey('add-item-name')),
        'Sandals',
      );
      await tester.tap(find.text('Add'));
      await _settle(tester);

      final reloaded = _pack(seed.provider);
      final reloadedShoes = reloaded.roots.singleWhere(
        (item) => item.id == shoes.id,
      );
      expect(reloaded.childrenOf(reloadedShoes.id).map((item) => item.name), [
        'Sandals',
      ]);
    });

    testWidgets('rename a group and delete it, promoting its children', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final seed = await seedGrouped(tester);
      addTearDown(seed.provider.dispose);
      final pack = _pack(seed.provider);
      final group = pack.roots.singleWhere((item) => item.isGroup);

      await tester.pumpWidget(_app(seed.provider, pack));
      await _settle(tester);

      await tester.tap(find.byKey(ValueKey('item-menu-${group.id}')));
      await _settle(tester);
      await tester.tap(find.text('Rename'));
      await _settle(tester);
      await tester.enterText(
        find.byKey(const ValueKey('rename-item-name')),
        'Outfits',
      );
      await tester.tap(find.text('Save'));
      await _settle(tester);

      expect(
        _pack(seed.provider).items.any((i) => i.name == 'Outfits'),
        isTrue,
      );

      final renamed = _pack(seed.provider);
      final renamedGroup = renamed.items.singleWhere(
        (i) => i.name == 'Outfits',
      );
      await tester.tap(find.byKey(ValueKey('item-menu-${renamedGroup.id}')));
      await _settle(tester);
      await tester.tap(find.text('Delete group'));
      await _settle(tester);
      await tester.tap(find.widgetWithText(TextButton, 'Delete group'));
      await _settle(tester);

      final after = _pack(seed.provider);
      expect(after.items.any((item) => item.id == renamedGroup.id), isFalse);
      expect(_child(after, 'Socks').parentId, isNull);
      expect(_child(after, 'Shirt').parentId, isNull);
      expect(after.items, hasLength(3));
    });

    testWidgets('Move to group moves a child under another group', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final seed = await seedGrouped(tester);
      addTearDown(seed.provider.dispose);
      final pack = _pack(seed.provider);
      final shoes = (await tester.runAsync(
        () => seed.provider.addGroup(pack.id, 'Shoes'),
      ))!;
      final sandals = await tester.runAsync(
        () => add(
          seed.provider,
          pack.id,
          'Sandals',
          id: 'sandals',
          parentId: shoes.id,
          order: 0,
        ),
      );
      expect(sandals, isNotNull);

      await tester.pumpWidget(_app(seed.provider, _pack(seed.provider)));
      await _settle(tester);

      await tester.tap(find.byKey(const ValueKey('item-menu-socks')));
      await _settle(tester);
      await tester.tap(find.text('Move to group…'));
      await _settle(tester);
      await tester.tap(find.byKey(ValueKey('move-to-${shoes.id}')));
      await _settle(tester);

      final after = _pack(seed.provider);
      expect(_child(after, 'Socks').parentId, shoes.id);
      expect(after.childrenOf(shoes.id).map((item) => item.name), [
        'Sandals',
        'Socks',
      ]);
    });
  });

  group('stored order', () {
    testWidgets('a drag on the handle reorders roots', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final seed = await tester.runAsync(() async {
        final storage = _MemoryStorage();
        final provider = ChecklistProvider(storage: storage);
        await provider.initialize();
        final pack = Checklist(id: 'pack', name: 'Pack', description: '');
        await provider.addChecklist(pack);
        await add(provider, pack.id, 'A', id: 'a', order: 0);
        await add(provider, pack.id, 'B', id: 'b', order: 1);
        await add(provider, pack.id, 'C', id: 'c', order: 2);
        return (provider: provider, storage: storage);
      });
      final group = seed!;
      addTearDown(group.provider.dispose);

      await tester.pumpWidget(_app(group.provider, _pack(group.provider)));
      await _settle(tester);

      await tester.drag(
        find.byKey(const ValueKey('drag-b')),
        const Offset(0, -120),
      );
      await tester.pumpAndSettle();

      expect(_pack(group.provider).roots.map((item) => item.name).toList(), [
        'B',
        'A',
        'C',
      ], reason: 'the root follows the drag and its children follow the root');
    });

    testWidgets('a drag on a child reorders it inside its group', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final seed = await seedGrouped(tester);
      addTearDown(seed.provider.dispose);
      final pack = _pack(seed.provider);
      final group = pack.roots.singleWhere((item) => item.isGroup);

      await tester.pumpWidget(_app(seed.provider, pack));
      await _settle(tester);

      await tester.timedDrag(
        find.byKey(const ValueKey('drag-socks')),
        const Offset(0, 90),
        const Duration(milliseconds: 600),
      );
      await tester.pumpAndSettle();

      expect(
        _pack(seed.provider).childrenOf(group.id).map((item) => item.name),
        ['Shirt', 'Socks'],
      );
    });

    testWidgets('dragging a root into a group keeps it at the top level', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final seed = await seedGrouped(tester);
      addTearDown(seed.provider.dispose);
      final pack = _pack(seed.provider);

      await tester.pumpWidget(_app(seed.provider, pack));
      await _settle(tester);

      await tester.timedDrag(
        find.byKey(const ValueKey('drag-boots')),
        const Offset(0, 150),
        const Duration(milliseconds: 600),
      );
      await tester.pumpAndSettle();

      final after = _pack(seed.provider);
      expect(after.roots.map((item) => item.name), ['Clothes', 'Boots']);
      expect(
        _child(after, 'Boots').parentId,
        isNull,
        reason: 'a root stays a root; Move to group… is the nesting action',
      );
    });

    testWidgets('a move persists when the pack is loaded again', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final seed = await seedGrouped(tester);
      addTearDown(seed.provider.dispose);
      final pack = _pack(seed.provider);
      final group = pack.roots.singleWhere((item) => item.isGroup);

      await tester.runAsync(() async {
        await seed.provider.moveItemTo('boots', null, 1);
        await seed.provider.moveItemTo('shirt', group.id, 0);
      });

      final reloaded = (await tester.runAsync(() async {
        final again = ChecklistProvider(storage: seed.storage);
        await again.initialize();
        return again;
      }))!;
      addTearDown(reloaded.dispose);

      final loaded = _pack(reloaded);
      expect(loaded.roots.map((item) => item.name), ['Clothes', 'Boots']);
      final loadedGroup = loaded.roots.singleWhere((item) => item.isGroup);
      expect(loaded.childrenOf(loadedGroup.id).map((item) => item.name), [
        'Shirt',
        'Socks',
      ]);
    });
  });

  group('merge', () {
    Future<({ChecklistProvider provider, _MemoryStorage storage})> seedMerge(
      WidgetTester tester, {
      bool journeySource = false,
    }) async {
      return (await tester.runAsync(() async {
        final storage = _MemoryStorage();
        final provider = ChecklistProvider(storage: storage);
        await provider.initialize();

        final target = Checklist(
          id: 'target',
          name: 'Home pack',
          description: '',
        );
        await provider.addChecklist(target);
        final targetGroup = await provider.addGroup(target.id, 'clothes');
        await add(
          provider,
          target.id,
          'socks',
          id: 'target-socks',
          parentId: targetGroup!.id,
          order: 0,
          isChecked: true,
        );
        await add(provider, target.id, 'Passport', id: 'passport', order: 1);

        final source = Checklist(
          id: 'source',
          name: 'Trip pack',
          description: '',
          journeyId: journeySource ? 'trip-1' : null,
        );
        await provider.addChecklist(source);
        final sourceGroup = await provider.addGroup(source.id, 'Clothes');
        await add(
          provider,
          source.id,
          'Socks',
          id: 'source-socks',
          parentId: sourceGroup!.id,
          order: 0,
        );
        await add(
          provider,
          source.id,
          'Shirt',
          id: 'source-shirt',
          parentId: sourceGroup.id,
          order: 1,
        );
        await add(provider, source.id, 'Boots', id: 'source-boots', order: 2);
        return (provider: provider, storage: storage);
      }))!;
    }

    testWidgets('preview counts, current stays, source goes, ticks survive', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final seed = await seedMerge(tester);
      addTearDown(seed.provider.dispose);
      final target = _pack(seed.provider, 'target');

      await tester.pumpWidget(_app(seed.provider, target));
      await _settle(tester);

      await tester.tap(find.byTooltip('Show menu'));
      await _settle(tester);
      await tester.tap(find.text('Merge another pack into this one…'));
      await _settle(tester);

      expect(find.text('Trip pack'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('merge-source-source')));
      await _settle(tester);

      expect(find.text('2 items to add'), findsOneWidget);
      expect(find.text('1 duplicates skipped'), findsOneWidget);
      expect(find.text('1 groups merged, 0 groups added'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('merge-confirm')));
      await tester.pumpAndSettle();

      final provider = seed.provider;
      expect(provider.checklists.map((c) => c.id), ['target']);
      final merged = _pack(provider, 'target');
      final group = merged.roots.singleWhere((item) => item.isGroup);
      // "Socks" is the same row as "socks" to a person, so it was skipped;
      // "Shirt" was added and the source's "Boots" landed at the root.
      expect(merged.childrenOf(group.id).map((item) => item.name), [
        'socks',
        'Shirt',
      ]);
      expect(merged.items.where((item) => item.name == 'Socks'), isEmpty);
      // The kept duplicate's tick survives.
      expect(_child(merged, 'socks').isChecked, isTrue);
      expect(_child(merged, 'Boots'), isNotNull);
      expect(find.textContaining('Merged 2 items'), findsOneWidget);
    });

    testWidgets('a journey source warns before the trip link is lost', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final seed = await seedMerge(tester, journeySource: true);
      addTearDown(seed.provider.dispose);
      final target = _pack(seed.provider, 'target');

      await tester.pumpWidget(_app(seed.provider, target));
      await _settle(tester);

      await tester.tap(find.byTooltip('Show menu'));
      await _settle(tester);
      await tester.tap(find.text('Merge another pack into this one…'));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('merge-source-source')));
      await _settle(tester);

      expect(find.textContaining('belongs to a trip'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await _settle(tester);

      expect(
        seed.provider.checklists.map((c) => c.id),
        containsAll(['target', 'source']),
      );
    });

    testWidgets('a failed verification keeps the source and reports it', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final seed = await seedMerge(tester);
      addTearDown(seed.provider.dispose);
      final target = _pack(seed.provider, 'target');
      seed.storage.emptyReadFor = 'target';

      await tester.pumpWidget(_app(seed.provider, target));
      await _settle(tester);

      await tester.tap(find.byTooltip('Show menu'));
      await _settle(tester);
      await tester.tap(find.text('Merge another pack into this one…'));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('merge-source-source')));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('merge-confirm')));
      await tester.pumpAndSettle();

      expect(
        seed.provider.checklists.map((c) => c.id),
        containsAll(['target', 'source']),
        reason: 'only a verified write may delete the source',
      );
      expect(find.textContaining('Could not merge'), findsOneWidget);
    });
  });

  testWidgets('the pack editor shows group structure and keeps it on save', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 2400));
    final seed = await seedGrouped(tester);
    addTearDown(seed.provider.dispose);
    final pack = _pack(seed.provider);

    final journeys = JourneyProvider();
    final locations = LocationProvider();
    addTearDown(journeys.dispose);
    addTearDown(locations.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ChecklistProvider>.value(value: seed.provider),
          ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
          ChangeNotifierProvider<LocationProvider>.value(value: locations),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          home: AddChecklistScreen(checklist: pack),
        ),
      ),
    );
    await _settle(tester);

    expect(find.text('Clothes'), findsOneWidget);
    expect(find.text('Socks'), findsOneWidget);
    expect(find.text('Shirt'), findsOneWidget);
    // Boots + Socks + Shirt count; the heading is not an item to pack.
    expect(find.text('3 items'), findsOneWidget);
    final groupLeft = tester.getTopLeft(find.text('Clothes')).dx;
    final childLeft = tester.getTopLeft(find.text('Socks')).dx;
    expect(
      childLeft - groupLeft,
      greaterThanOrEqualTo(24),
      reason: 'the editor shows the one-level structure it is editing',
    );

    // Add a root row and save. The existing group and its children must not
    // be flattened by the editor's write path.
    await tester.enterText(
      find.widgetWithText(TextField, 'Add an item'),
      'Tent',
    );
    await tester.tap(find.byKey(const ValueKey('pack-add-item')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('save-pack')));
    await _settle(tester);

    final reloaded = (await tester.runAsync(() async {
      final again = ChecklistProvider(storage: seed.storage);
      await again.initialize();
      return again;
    }))!;
    addTearDown(reloaded.dispose);

    final loaded = _pack(reloaded);
    final loadedGroup = loaded.roots.singleWhere((root) => root.isGroup);
    expect(loadedGroup.name, 'Clothes');
    expect(loaded.childrenOf(loadedGroup.id).map((item) => item.name), [
      'Socks',
      'Shirt',
    ]);
    expect(_child(loaded, 'Tent').parentId, isNull);
  });

  Widget editorApp(
    ChecklistProvider provider,
    Checklist checklist,
    JourneyProvider journeys,
    LocationProvider locations,
  ) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<ChecklistProvider>.value(value: provider),
        ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
        ChangeNotifierProvider<LocationProvider>.value(value: locations),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        home: AddChecklistScreen(checklist: checklist),
      ),
    );
  }

  testWidgets('removing a plain row in the editor deletes it on save', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 2400));
    final seed = await seedGrouped(tester);
    addTearDown(seed.provider.dispose);
    final pack = _pack(seed.provider);
    final journeys = JourneyProvider();
    final locations = LocationProvider();
    addTearDown(journeys.dispose);
    addTearDown(locations.dispose);

    await tester.pumpWidget(
      editorApp(seed.provider, pack, journeys, locations),
    );
    await _settle(tester);

    // Boots is the first ordinary row; the group has its own remove action.
    await tester.tap(find.byTooltip('Remove item').first);
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('save-pack')));
    await _settle(tester);

    final reloaded = (await tester.runAsync(() async {
      final again = ChecklistProvider(storage: seed.storage);
      await again.initialize();
      return again;
    }))!;
    addTearDown(reloaded.dispose);

    final loaded = _pack(reloaded);
    expect(loaded.items.any((item) => item.name == 'Boots'), isFalse);
    final group = loaded.roots.singleWhere((root) => root.isGroup);
    expect(loaded.childrenOf(group.id).map((item) => item.name), [
      'Socks',
      'Shirt',
    ]);
  });

  testWidgets('removing a group in the editor promotes its children on save', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 2400));
    final seed = await seedGrouped(tester);
    addTearDown(seed.provider.dispose);
    final pack = _pack(seed.provider);
    final journeys = JourneyProvider();
    final locations = LocationProvider();
    addTearDown(journeys.dispose);
    addTearDown(locations.dispose);

    await tester.pumpWidget(
      editorApp(seed.provider, pack, journeys, locations),
    );
    await _settle(tester);

    await tester.tap(find.byTooltip('Remove group'));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('save-pack')));
    await _settle(tester);

    final reloaded = (await tester.runAsync(() async {
      final again = ChecklistProvider(storage: seed.storage);
      await again.initialize();
      return again;
    }))!;
    addTearDown(reloaded.dispose);

    final loaded = _pack(reloaded);
    expect(loaded.items.any((item) => item.name == 'Clothes'), isFalse);
    expect(_child(loaded, 'Socks').parentId, isNull);
    expect(_child(loaded, 'Shirt').parentId, isNull);
    expect(loaded.items, hasLength(3));
    expect(loaded.roots.map((item) => item.name), ['Boots', 'Socks', 'Shirt']);
  });

  testWidgets('the Pack list preset row counts packable rows only', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 2400));

    final storage = _MemoryStorage();
    final provider = (await tester.runAsync(() async {
      final provider = ChecklistProvider(storage: storage);
      await provider.initialize();
      final preset = Checklist(
        id: 'preset',
        name: 'Grouped preset',
        description: '',
        isPreset: true,
      );
      await provider.addChecklist(preset);
      final group = await provider.addGroup(preset.id, 'Clothes');
      await add(
        provider,
        preset.id,
        'Socks',
        id: 'preset-socks',
        parentId: group!.id,
        order: 0,
      );
      await add(provider, preset.id, 'Boots', id: 'preset-boots', order: 1);
      return provider;
    }))!;
    addTearDown(provider.dispose);

    final journeys = JourneyProvider();
    final locations = LocationProvider();
    addTearDown(journeys.dispose);
    addTearDown(locations.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ChecklistProvider>.value(value: provider),
          ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
          ChangeNotifierProvider<LocationProvider>.value(value: locations),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          home: const ChecklistsScreen(),
        ),
      ),
    );
    await _settle(tester);

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('preset')),
        matching: find.text('2 items'),
      ),
      findsOneWidget,
      reason: 'Socks + Boots; the heading is not a third item',
    );
  });

  testWidgets('a grouped preset becomes a real group in a new pack', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 2400));

    final storage = _MemoryStorage();
    final provider = (await tester.runAsync(() async {
      final provider = ChecklistProvider(storage: storage);
      await provider.initialize();
      final preset = Checklist(
        id: 'preset',
        name: 'Grouped preset',
        description: '',
        isPreset: true,
      );
      await provider.addChecklist(preset);
      final group = await provider.addGroup(preset.id, 'Clothes');
      await add(
        provider,
        preset.id,
        'Socks',
        id: 'preset-socks',
        parentId: group!.id,
        order: 0,
      );
      return provider;
    }))!;
    addTearDown(provider.dispose);

    final journeys = JourneyProvider();
    final locations = LocationProvider();
    addTearDown(journeys.dispose);
    addTearDown(locations.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ChecklistProvider>.value(value: provider),
          ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
          ChangeNotifierProvider<LocationProvider>.value(value: locations),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          home: const AddChecklistScreen(),
        ),
      ),
    );
    await _settle(tester);

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('preset-preset')),
        matching: find.text('1'),
      ),
      findsOneWidget,
      reason: 'the group heading is not an item; only Socks counts',
    );

    await tester.enterText(
      find.byKey(const ValueKey('pack-name')),
      'Trip pack',
    );
    await tester.tap(find.byKey(const ValueKey('preset-preset')));
    await _settle(tester);
    expect(find.text('Clothes'), findsOneWidget);
    expect(find.text('Socks'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('save-pack')));
    await _settle(tester);

    final reloaded = (await tester.runAsync(() async {
      final again = ChecklistProvider(storage: storage);
      await again.initialize();
      return again;
    }))!;
    addTearDown(reloaded.dispose);

    final created = reloaded.checklists.firstWhere(
      (checklist) => checklist.name == 'Trip pack',
    );
    final group = created.roots.singleWhere((root) => root.isGroup);
    expect(group.name, 'Clothes');
    expect(created.childrenOf(group.id).map((item) => item.name), ['Socks']);
    expect(created.childrenOf(group.id).single.parentId, group.id);
  });

  testWidgets('groups, counts and the merge dialog hold 412dp at 1.6x', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 915));
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final seed = await seedGrouped(tester);
    addTearDown(seed.provider.dispose);

    await tester.runAsync(() async {
      await seed.provider.renameChecklistItem(
        _pack(seed.provider).roots.singleWhere((r) => r.isGroup).id,
        'Winter clothing and accessories for the mountains',
      );
      final pack = _pack(seed.provider);
      final group = pack.roots.singleWhere((r) => r.isGroup);
      await add(
        seed.provider,
        pack.id,
        'Thermal underwear and a spare pair of thick wool socks',
        id: 'long-child',
        parentId: group.id,
        order: 2,
      );
      // A second pack so the merge picker and preview have something to show.
      await seed.provider.addChecklist(
        Checklist(
          id: 'other',
          name: 'Other very long pack name',
          description: '',
        ),
      );
    });

    await tester.pumpWidget(_app(seed.provider, _pack(seed.provider)));
    await _settle(tester);

    await tester.tap(find.byTooltip('Show menu'));
    await _settle(tester);
    await tester.tap(find.text('Merge another pack into this one…'));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('merge-source-other')));
    await _settle(tester);

    expect(find.text('0 items to add'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await _settle(tester);

    expect(tester.takeException(), isNull);
  });
}
