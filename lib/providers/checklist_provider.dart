import 'package:flutter/material.dart';
import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/services/photo_store.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/utils/iterable_ext.dart';
import 'package:uuid/uuid.dart';

class ChecklistProvider extends ChangeNotifier {
  ChecklistProvider({PhotoStore? photoStore, StorageService? storage})
    : photos = photoStore ?? PhotoStore(),
      _storageService = storage ?? StorageService();

  final StorageService _storageService;

  bool _initialized = false;
  bool _initializing = false;

  /// Whether the first successful [initialize] has happened.
  bool get isInitialized => _initialized;

  /// The one place that copies and deletes the photo files items point at.
  /// Injected by tests; shared with the screen that picks them.
  final PhotoStore photos;

  List<Checklist> _checklists = [];
  bool _isLoading = false;
  String? _error;

  List<Checklist> get checklists => _checklists;
  bool get isLoading => _isLoading;
  String? get error => _error;

  // Get everyday essentials checklist
  Checklist? get everydayEssentials {
    try {
      return _checklists.firstWhere((c) => c.isEverydayEssentials);
    } catch (e) {
      return null;
    }
  }

  // Get checklists for a specific location
  List<Checklist> getChecklistsForLocation(String locationId) {
    return _checklists.where((c) => c.linkedLocationId == locationId).toList();
  }

  // Get checklists linked to a journey
  List<Checklist> getChecklistsForJourney(String journeyId) {
    return _checklists.where((c) => c.journeyId == journeyId).toList();
  }

  // Duplicate a checklist (with fresh item ids, all unchecked)
  Future<void> duplicateChecklist(String id) async {
    final source = _checklists.where((c) => c.id == id).firstOrNull;
    if (source == null) return;
    final copy = Checklist(
      name: '${source.name} (copy)',
      description: source.description,
      linkedLocationId: source.linkedLocationId,
      journeyId: source.journeyId,
      isEverydayEssentials: false,
    );
    await addChecklist(copy);
    await _cloneItems(source, copy, resetChecked: true);
    notifyListeners();
  }

  // Remove all checked items from a checklist
  Future<void> clearCompletedItems(String checklistId) async {
    final checklist = _checklists.where((c) => c.id == checklistId).firstOrNull;
    if (checklist == null) return;
    final toDelete = <ChecklistItem>[];
    for (final item in checklist.roots) {
      if (item.isGroup) {
        final children = checklist.childrenOf(item.id);
        if (children.isEmpty) {
          if (item.isChecked) toDelete.add(item);
        } else if (children.every((child) => child.isChecked)) {
          // The heading and everything under it are done.
          toDelete.addAll(children);
          toDelete.add(item);
        } else {
          // Never delete an unchecked child. Checked leaves go, the heading
          // stays and reads as unchecked because something is left.
          toDelete.addAll(children.where((child) => child.isChecked));
          if (item.isChecked) {
            await _replaceItem(item.copyWith(isChecked: false));
          }
        }
      } else if (item.isChecked) {
        toDelete.add(item);
      }
    }
    if (toDelete.isEmpty) return;
    final ids = {for (final item in toDelete) item.id};
    for (final item in toDelete) {
      await _storageService.deleteChecklistItem(item.id);
    }
    checklist.items.removeWhere((item) => ids.contains(item.id));
    await _renumberAll(checklist);
    await _finish(checklist);
    for (final item in toDelete) {
      await photos.delete(item.photo);
    }
  }

  // Initialize - load all checklists
  Future<void> initialize() async {
    await loadChecklists();
    _initialized = true;
  }

  /// The mount-time initialiser. Home remounts after a tour, and a second load
  /// there would notify listeners and schedule a home-widget refresh after the
  /// isolation baseline. An explicit [initialize] still reloads.
  Future<void> initializeIfNeeded() async {
    if (_initialized || _initializing) return;
    _initializing = true;
    try {
      await initialize();
    } finally {
      _initializing = false;
    }
  }

  // Load all checklists from database
  Future<void> loadChecklists() async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      _checklists = await _storageService.getAllChecklists();
    } catch (e) {
      _error = 'Failed to load checklists: $e';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // Add new checklist
  Future<void> addChecklist(Checklist checklist) async {
    try {
      await _storageService.addChecklist(checklist);
      _checklists.add(checklist);
      notifyListeners();
    } catch (e) {
      _error = 'Failed to add checklist: $e';
      notifyListeners();
    }
  }

  // Update checklist
  Future<bool> updateChecklist(Checklist checklist) async {
    if (_checklistById(checklist.id) == null) return false;
    try {
      await _storageService.updateChecklist(checklist);
      final index = _checklists.indexWhere((c) => c.id == checklist.id);
      if (index != -1) {
        _checklists[index] = checklist;
        _error = null;
        notifyListeners();
        return true;
      }
      return false;
    } catch (e) {
      _error = 'Failed to update checklist: $e';
      notifyListeners();
      return false;
    }
  }

  // Delete checklist
  Future<void> deleteChecklist(String id) async {
    try {
      final target = _checklists.where((c) => c.id == id).firstOrNull;
      await _storageService.deleteChecklist(id);
      _checklists.removeWhere((c) => c.id == id);
      notifyListeners();
      // After the records are gone, not before: a failed delete must not leave
      // rows pointing at files that no longer exist.
      for (final item in target?.items ?? const <ChecklistItem>[]) {
        await photos.delete(item.photo);
      }
    } catch (e) {
      _error = 'Failed to delete checklist: $e';
      notifyListeners();
    }
  }

  // Add item to checklist
  //
  // [parentId]/[order]/[isGroup] are optional so every existing caller keeps
  // its old meaning. The item itself can carry them too; the parameters exist
  // so a caller that has already computed an explicit order (a clone, a merge,
  // a reorder) does not get it recalculated.
  Future<void> addItemToChecklist(
    String checklistId,
    ChecklistItem item, {
    String? parentId,
    int? order,
    bool? isGroup,
  }) async {
    try {
      final checklist = _checklists
          .where((c) => c.id == checklistId)
          .firstOrNull;
      var resolvedParent = parentId ?? item.parentId;
      final resolvedIsGroup = isGroup ?? item.isGroup;
      if (resolvedParent != null) {
        final parent = checklist?.items
            .where((candidate) => candidate.id == resolvedParent)
            .firstOrNull;
        // One level only: an unknown parent, a child parent, a non-group and a
        // group-inside-a-group all mean "this is a root row".
        if (parent == null ||
            parent.id == item.id ||
            parent.parentId != null ||
            !parent.isGroup ||
            resolvedIsGroup) {
          resolvedParent = null;
        }
      }
      final resolvedOrder =
          order ??
          (item.order != 0
              ? item.order
              : _nextOrder(checklist, resolvedParent));
      final stored = item.copyWith(
        parentId: resolvedParent,
        clearParent: resolvedParent == null,
        order: resolvedOrder,
        isGroup: resolvedIsGroup,
      );
      await _storageService.addChecklistItem(stored);

      if (checklist != null) {
        checklist.items.add(stored);
        // A new unchecked child makes an all-checked heading stale, and a new
        // checked child may complete it. Keep the stored flag honest before
        // anyone reads it.
        if (resolvedParent != null) {
          await _syncGroupChecked(checklist, resolvedParent);
        }
        await _finish(checklist);
      }
    } catch (e) {
      _error = 'Failed to add item: $e';
      notifyListeners();
    }
  }

  /// Creates a root group at the end of the pack. Returns the written row.
  Future<ChecklistItem?> addGroup(String checklistId, String name) async {
    final checklist = _checklists.where((c) => c.id == checklistId).firstOrNull;
    final trimmed = name.trim();
    if (checklist == null || trimmed.isEmpty) return null;
    final group = ChecklistItem(
      checklistId: checklistId,
      name: trimmed,
      isGroup: true,
      order: _nextOrder(checklist, null),
    );
    try {
      await _storageService.addChecklistItem(group);
      checklist.items.add(group);
      await _finish(checklist);
      return group;
    } catch (e) {
      _error = 'Failed to add group: $e';
      notifyListeners();
      return null;
    }
  }

  /// Renames any row, group or item. Blank names are ignored.
  Future<void> renameChecklistItem(String itemId, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    for (final checklist in _checklists) {
      final item = checklist.items
          .where((candidate) => candidate.id == itemId)
          .firstOrNull;
      if (item == null) continue;
      try {
        await _replaceItem(item.copyWith(name: trimmed));
        await _finish(checklist);
      } catch (e) {
        _error = 'Failed to rename item: $e';
        notifyListeners();
      }
      return;
    }
  }

  /// Moves [itemId] under a root group, or to the root list when [parentId] is
  /// null. Groups themselves may not become children: one level only.
  Future<void> moveToGroup(String itemId, {String? parentId}) async {
    for (final checklist in _checklists) {
      final item = checklist.items
          .where((candidate) => candidate.id == itemId)
          .firstOrNull;
      if (item == null) continue;
      if (item.isGroup && parentId != null) return;
      if (parentId != null) {
        final target = checklist.items
            .where((candidate) => candidate.id == parentId)
            .firstOrNull;
        if (target == null ||
            target.id == item.id ||
            target.parentId != null ||
            !target.isGroup) {
          return;
        }
      }
      final oldParent = item.parentId;
      try {
        final newOrder = _nextOrder(checklist, parentId);
        await _replaceItem(
          item.copyWith(
            parentId: parentId,
            clearParent: parentId == null,
            order: newOrder,
          ),
        );
        // Both the old and the new sibling lists must stay contiguous.
        if (oldParent != null) {
          await _renumber(checklist.childrenOf(oldParent));
        } else {
          await _renumber(checklist.roots);
        }
        if (parentId != null) {
          await _renumber(checklist.childrenOf(parentId));
        }
        // Moving a row in or out changes whether either heading is complete.
        if (oldParent != null) await _syncGroupChecked(checklist, oldParent);
        if (parentId != null) await _syncGroupChecked(checklist, parentId);
        await _finish(checklist);
      } catch (e) {
        _error = 'Failed to move item: $e';
        notifyListeners();
      }
      return;
    }
  }

  /// Moves [itemId] to [parentId] at position [index] among its new siblings.
  ///
  /// This is the drag-and-drop path. It writes the row's parent once, then
  /// renumbers the list it left and the list it joined so both stay contiguous.
  /// A group may never become a child, and a missing or invalid target is a
  /// no-op. Unlike [moveToGroup], which appends, this is how a row dropped
  /// between two others lands exactly where it was released.
  Future<void> moveItemTo(String itemId, String? parentId, int index) async {
    for (final checklist in _checklists) {
      final item = checklist.items
          .where((candidate) => candidate.id == itemId)
          .firstOrNull;
      if (item == null) continue;
      if (item.isGroup && parentId != null) return;
      if (parentId != null) {
        final target = checklist.items
            .where((candidate) => candidate.id == parentId)
            .firstOrNull;
        if (target == null ||
            target.id == item.id ||
            target.parentId != null ||
            !target.isGroup) {
          return;
        }
      }
      final oldParent = item.parentId;
      try {
        // The destination WITHOUT the row being moved, so its current position
        // cannot be counted twice.
        final siblings =
            (parentId == null
                    ? checklist.roots
                    : checklist.childrenOf(parentId))
                .where((sibling) => sibling.id != itemId)
                .toList();
        final clamped = index < 0
            ? 0
            : (index > siblings.length ? siblings.length : index);
        final ids = [for (final sibling in siblings) sibling.id]
          ..insert(clamped, itemId);
        await _replaceItem(
          item.copyWith(parentId: parentId, clearParent: parentId == null),
        );
        final joined = parentId == null
            ? checklist.roots
            : checklist.childrenOf(parentId);
        await _applyOrder(checklist, joined, ids);
        // Both the old and the new sibling lists must stay contiguous.
        if (oldParent != null) {
          await _renumber(checklist.childrenOf(oldParent));
        } else {
          await _renumber(checklist.roots);
        }
        if (parentId != null) {
          await _renumber(checklist.childrenOf(parentId));
        }
        // Moving a row in or out changes whether either heading is complete.
        if (oldParent != null) await _syncGroupChecked(checklist, oldParent);
        if (parentId != null) await _syncGroupChecked(checklist, parentId);
        await _finish(checklist);
      } catch (e) {
        _error = 'Failed to move item: $e';
        notifyListeners();
      }
      return;
    }
  }

  /// Puts [ids] in the given root order (0..n-1). Unknown ids are ignored and
  /// roots left out keep their place after the listed ones.
  Future<void> reorderRoots(String checklistId, List<String> ids) async {
    final checklist = _checklists.where((c) => c.id == checklistId).firstOrNull;
    if (checklist == null) return;
    try {
      await _applyOrder(checklist, checklist.roots, ids);
      await _finish(checklist);
    } catch (e) {
      _error = 'Failed to reorder: $e';
      notifyListeners();
    }
  }

  /// Puts [ids] in the given child order (0..n-1) under [groupId].
  Future<void> reorderChildren(
    String checklistId,
    String groupId,
    List<String> ids,
  ) async {
    final checklist = _checklists.where((c) => c.id == checklistId).firstOrNull;
    if (checklist == null) return;
    try {
      await _applyOrder(checklist, checklist.childrenOf(groupId), ids);
      await _finish(checklist);
    } catch (e) {
      _error = 'Failed to reorder: $e';
      notifyListeners();
    }
  }

  /// Whether [checklistId] already has an item called [name].
  ///
  /// Case-insensitive and whitespace-tolerant, because "Water bottle" and
  /// "water  bottle" are the same thing to a person and two rows to a list.
  /// Storage is unchanged: existing duplicates are left alone, since deleting
  /// something the user typed would be worse than showing it twice.
  bool checklistHasItem(String checklistId, String name) {
    final checklist = _checklists.where((c) => c.id == checklistId).firstOrNull;
    if (checklist == null) return false;
    return _containsItem(checklist, name);
  }

  /// Adds [name] to [checklistId] unless it is already there.
  ///
  /// Returns true when the item was added, false when it was already present.
  /// The bool is what lets a caller say "already on the list" rather than
  /// silently doing nothing and leaving the user wondering whether the tap
  /// landed.
  Future<bool> addItemByName(String checklistId, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return false;

    final checklist = _checklists.where((c) => c.id == checklistId).firstOrNull;
    if (checklist == null) return false;
    if (_containsItem(checklist, trimmed)) return false;

    await addItemToChecklist(
      checklistId,
      ChecklistItem(checklistId: checklistId, name: trimmed),
    );
    return true;
  }

  /// Builds a checklist for [journey] in one tap.
  ///
  /// This is the join between the two systems that used to overlap. A trip
  /// carried its own `items` list that nobody could tick off, while the Pack tab
  /// carried real checklists with progress. Tapping this folds the trip's items
  /// in and adds what the trip itself implies, so the journey page can show
  /// "4 of 9 packed" and mean it.
  ///
  /// Returns the checklist, or null if the trip already has one — a second pack
  /// for the same trip is almost never what someone meant, and silently making
  /// a duplicate list is how a pack ends up with three of everything.
  Future<Checklist?> packForJourney(Journey journey) async {
    final existing = getChecklistsForJourney(journey.id).firstOrNull;
    if (existing != null) return null;

    final checklist = Checklist(
      name: journey.title.isEmpty ? 'Pack' : 'Pack for ${journey.title}',
      description: 'Packing list for ${journey.title}',
      journeyId: journey.id,
    );
    return adoptJourneyItems(journey, checklist);
  }

  /// The trip's list, created and filled in one step.
  ///
  /// Split out from [packForJourney] because the two callers want different
  /// things from it. Packing for a trip that already exists creates the list on
  /// demand. Creating a trip with items typed into it has to do the same thing
  /// at the moment the trip is written, because otherwise the items live in
  /// `Journey.items` -- a plain `List<String>` with no ticks, no ids and no
  /// place in the Pack tab -- and the trip's own "Pack for this trip" button
  /// stays on screen forever, since it only ever checked whether a *Checklist*
  /// existed.
  ///
  /// Returns the checklist it filled, or null if [checklist] is null.
  Future<Checklist?> adoptJourneyItems(
    Journey journey,
    Checklist? checklist,
  ) async {
    if (checklist == null) return null;
    await addChecklist(checklist);

    // The trip's own items, deduped case-insensitively.
    //
    // Nothing is added beyond what the user wrote down. The old build seeded
    // this list from a keyword match on the destination -- "Riverside" matched no
    // keyword, so it produced the same generic eight items for every trip whose
    // name was not literally "mountain" or "coast". Those items were the first
    // thing on the Pack tab and the trip's real list was below them, which read
    // as the list not existing at all.
    final names = <String>[
      for (final item in journey.items)
        if (item.trim().isNotEmpty) item.trim(),
    ];

    var seen = <String>{};
    for (final name in names) {
      final key = name.toLowerCase();
      if (!seen.add(key)) continue;
      await addItemToChecklist(
        checklist.id,
        ChecklistItem(checklistId: checklist.id, name: name),
      );
    }

    return _checklists.where((c) => c.id == checklist.id).firstOrNull;
  }

  /// How much of [journeyId]'s packing is done, for the journey card.
  ///
  /// Null when the trip has no checklist, so the caller can tell "nothing packed
  /// yet" from "nothing to pack", which are different facts and only one of
  /// them is a prompt to do something.
  PackProgress? packProgressFor(String journeyId) {
    final checklists = getChecklistsForJourney(journeyId);
    if (checklists.isEmpty) return null;

    var packed = 0;
    var total = 0;
    for (final checklist in checklists) {
      final tracked = checklist.progressItems;
      packed += tracked.where((i) => i.isChecked).length;
      total += tracked.length;
    }
    return PackProgress(packed: packed, total: total);
  }

  bool _containsItem(Checklist checklist, String name) {
    final wanted = _normalise(name);
    return checklist.items.any((i) => _normalise(i.name) == wanted);
  }

  static String _normalise(String value) =>
      value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  // Update item in checklist
  Future<void> updateChecklistItem(ChecklistItem item) async {
    try {
      await _storageService.updateChecklistItem(item);

      for (var checklist in _checklists) {
        final itemIndex = checklist.items.indexWhere((i) => i.id == item.id);
        if (itemIndex != -1) {
          checklist.items[itemIndex] = item;
          notifyListeners();
          break;
        }
      }
    } catch (e) {
      _error = 'Failed to update item: $e';
      notifyListeners();
    }
  }

  // Toggle item checked status
  //
  // A group row is a bulk control: it ticks or unticks every child and takes
  // the same state itself. A child recomputes its parent, so the heading reads
  // "on" only when everything under it is on — there is no stored partial
  // state to get out of sync.
  Future<void> toggleItem(String itemId) async {
    for (final checklist in _checklists) {
      final item = checklist.items
          .where((candidate) => candidate.id == itemId)
          .firstOrNull;
      if (item == null) continue;
      try {
        if (item.isGroup) {
          final children = checklist.childrenOf(item.id);
          // The TARGET comes from the children, not from the stored flag. A
          // group can be stored checked while a newly added or moved-in
          // unchecked child makes the heading look indeterminate; basing the
          // tap on the stale flag then unchecked everything, which is the
          // opposite of what the user asked for. Without children the group is
          // a row of its own and its stored flag decides.
          final target = children.isEmpty
              ? !item.isChecked
              : !children.every((child) => child.isChecked);
          await _replaceItem(item.copyWith(isChecked: target));
          for (final child in children) {
            if (child.isChecked != target) {
              await _replaceItem(child.copyWith(isChecked: target));
            }
          }
        } else {
          await _replaceItem(item.copyWith(isChecked: !item.isChecked));
          final parentId = item.parentId;
          if (parentId != null) {
            final parent = checklist.items
                .where((candidate) => candidate.id == parentId)
                .firstOrNull;
            if (parent != null) {
              final children = checklist.childrenOf(parent.id);
              final allChecked =
                  children.isNotEmpty &&
                  children.every((child) => child.isChecked);
              if (parent.isChecked != allChecked) {
                await _replaceItem(parent.copyWith(isChecked: allChecked));
              }
            }
          }
        }
        await _finish(checklist);
      } catch (e) {
        _error = 'Failed to update item: $e';
        notifyListeners();
      }
      return;
    }
  }

  /// Replaces (or clears) an item's photo and deletes the file it replaced.
  ///
  /// The record is written first, so a failure leaves the old file on disk —
  /// an invisible orphan — rather than a record pointing at a file that is
  /// already gone.
  Future<bool> setItemPhoto(
    String itemId,
    LocalPhoto? photo, {
    LocalPhoto? expected,
  }) async {
    for (final checklist in _checklists) {
      final index = checklist.items.indexWhere((i) => i.id == itemId);
      if (index == -1) continue;
      final old = checklist.items[index].photo;
      if (expected != null && old != expected) return false;
      await updateChecklistItem(
        checklist.items[index].copyWith(
          photo: photo,
          clearPhoto: photo == null,
        ),
      );
      final saved = _checklists
          .expand((list) => list.items)
          .where((item) => item.id == itemId)
          .firstOrNull;
      if (saved == null || saved.photo != photo) return false;
      await photos.delete(old, keeping: photo);
      return true;
    }
    return false;
  }

  // Delete item from checklist
  //
  // Deleting a group never deletes what is inside it: the children become
  // roots so the user cannot lose a row by closing a heading.
  Future<void> deleteChecklistItem(String itemId) async {
    for (final checklist in _checklists) {
      final item = checklist.items
          .where((candidate) => candidate.id == itemId)
          .firstOrNull;
      if (item == null) continue;
      final oldParent = item.parentId;
      try {
        if (item.isGroup) {
          final children = checklist.childrenOf(item.id);
          var nextOrder = _nextOrder(checklist, null);
          for (final child in children) {
            await _replaceItem(
              child.copyWith(clearParent: true, order: nextOrder),
            );
            nextOrder++;
          }
        }
        await _storageService.deleteChecklistItem(itemId);
        checklist.items.removeWhere((candidate) => candidate.id == itemId);
        await _renumberAll(checklist);
        // Removing a child can complete (or break) the heading it left.
        if (oldParent != null) {
          await _syncGroupChecked(checklist, oldParent);
        }
        await _finish(checklist);
        // Only the row actually deleted owns its photo. A promoted child
        // keeps its own.
        await photos.delete(item.photo);
      } catch (e) {
        _error = 'Failed to delete item: $e';
        notifyListeners();
      }
      return;
    }
  }

  Future<void> replaceChecklistItems(
    String checklistId,
    List<ChecklistItem> items,
  ) async {
    final checklist = _checklistById(checklistId);
    if (checklist != null) await saveDraft(checklist, items, creating: false);
  }

  /// The editor saves the header and rows together. Hive stores them in
  /// separate boxes, so retain the previous rows until the header succeeds.
  Future<bool> saveDraft(
    Checklist header,
    List<ChecklistItem> items, {
    required bool creating,
  }) async {
    final previous = _checklistById(header.id);
    if (creating != (previous == null)) return false;
    final before = {
      for (final row in previous?.items ?? const <ChecklistItem>[]) row.id: row,
    };
    final changed = <String>[];
    late final Checklist saved;
    final removedPhotos = <String, LocalPhoto>{};
    try {
      final draft = header.copyWith(
        items: [
          for (final item in items) item.copyWith(checklistId: header.id),
        ],
      );

      // Contiguous orders are the storage contract every other mutation keeps.
      final ordered = <ChecklistItem>[];
      final roots = draft.roots;
      for (var index = 0; index < roots.length; index++) {
        final root = roots[index].copyWith(order: index);
        ordered.add(root);
        if (!root.isGroup) continue;
        final children = draft.childrenOf(root.id);
        for (var childIndex = 0; childIndex < children.length; childIndex++) {
          ordered.add(children[childIndex].copyWith(order: childIndex));
        }
      }

      // Re-derive each heading's tick from its final children. Removing the
      // only unchecked child can complete a group; removing a checked one can
      // break it, and the stored flag must not disagree with the rows.
      final childrenByParent = <String, List<ChecklistItem>>{};
      for (final item in ordered) {
        final parentId = item.parentId;
        if (parentId == null) continue;
        childrenByParent.putIfAbsent(parentId, () => []).add(item);
      }
      final finalItems = [
        for (final item in ordered)
          if (item.isGroup && (childrenByParent[item.id]?.isNotEmpty ?? false))
            item.copyWith(
              isChecked: childrenByParent[item.id]!.every((c) => c.isChecked),
            )
          else
            item,
      ];
      saved = header.copyWith(items: finalItems);
      final surviving = {for (final row in saved.items) row.id};
      final retainedFiles = {
        for (final row in saved.items)
          if (row.photo case final photo?) ...[photo.path, ?photo.originalPath],
      };
      for (final item in saved.items) {
        await _storageService.updateChecklistItem(item);
        changed.add(item.id);
      }
      for (final old in before.values) {
        if (surviving.contains(old.id)) continue;
        await _storageService.deleteChecklistItem(old.id);
        changed.add(old.id);
        final photo = old.photo;
        if (photo != null &&
            !retainedFiles.contains(photo.path) &&
            !retainedFiles.contains(photo.originalPath)) {
          removedPhotos[photo.path] = photo;
        }
      }
      if (creating) {
        await _storageService.addChecklist(saved);
      } else {
        await _storageService.updateChecklist(saved);
      }
    } catch (e) {
      // A device may still be out of space. Try each row independently and
      // never delete photos or publish a partially written pack on failure.
      var rolledBack = true;
      for (final id in changed.reversed) {
        try {
          final old = before[id];
          if (old == null) {
            await _storageService.deleteChecklistItem(id);
          } else {
            await _storageService.updateChecklistItem(old);
          }
        } catch (_) {
          rolledBack = false;
        }
      }
      _error = rolledBack
          ? 'Failed to save pack: $e'
          : 'Pack partly written: $e';
      notifyListeners();
      return false;
    }
    if (previous == null) {
      _checklists.add(saved);
    } else {
      // Keep references held by an open detail page in sync.
      previous.items
        ..clear()
        ..addAll(saved.items);
      _checklists[_checklists.indexWhere((c) => c.id == saved.id)] = saved;
    }
    _error = null;
    notifyListeners();
    for (final photo in removedPhotos.values) {
      try {
        await photos.delete(photo);
      } catch (_) {
        // A file cleanup failure cannot undo a completed save.
      }
    }
    return true;
  }

  // Reset all items in checklist (uncheck all)
  //
  // Groups survive a reset: only the ticks are cleared, so the structure the
  // user built is still there for the next trip.
  Future<void> resetChecklist(String checklistId) async {
    final checklist = _checklists.where((c) => c.id == checklistId).firstOrNull;
    if (checklist == null) return;
    try {
      for (final item in checklist.items.toList()) {
        if (item.isChecked) {
          await _replaceItem(item.copyWith(isChecked: false));
        }
      }
      await _finish(checklist);
    } catch (e) {
      _error = 'Failed to reset checklist: $e';
      notifyListeners();
    }
  }

  /// Saves a copy of an existing checklist as a reusable preset.
  ///
  /// A COPY, not a conversion: the earlier version flipped `isPreset` on the
  /// original row, so saving a trip's packing list as a template silently
  /// DETACHED the list from the trip — the pack tab went empty behind a
  /// snackbar that said the save had worked. The source stays where it is,
  /// still linked, still tickable; the preset is a fresh standalone row with
  /// its own unticked items, following the same clone shape as
  /// [duplicateChecklist].
  ///
  /// Answers whether the preset was actually written. The write goes through
  /// [StorageService] directly rather than [addChecklist], because the caller
  /// shows a snackbar based on the answer and `addChecklist` swallows every
  /// error into [_error] — going through it reported "saved as preset" on a
  /// write that had failed.
  Future<bool> saveAsPreset(String checklistId) async {
    final source = _checklists.where((c) => c.id == checklistId).firstOrNull;
    if (source == null) return false;
    final preset = Checklist(
      name: source.name,
      description: source.description,
      isPreset: true,
    );
    // Header AND items inside ONE catch. The item copies used to run through
    // `addItemToChecklist`, which swallows its own failures, so a preset whose
    // template body never landed still answered "saved" — a template with no
    // items is exactly the failure the bool exists to report.
    try {
      await _storageService.addChecklist(preset);
      await _cloneItems(source, preset, resetChecked: true);
    } catch (e) {
      _error = 'Failed to save preset: $e';
      notifyListeners();
      return false;
    }
    _checklists.add(preset);
    notifyListeners();
    return true;
  }

  // Create a new preset
  Future<void> createPreset(String name, List<String> items) async {
    final preset = Checklist(
      id: Uuid().v4(),
      name: name,
      description: 'Preset checklist',
      items: items
          .map(
            (item) => ChecklistItem(
              id: Uuid().v4(),
              checklistId: '',
              name: item,
              isChecked: false,
              createdAt: DateTime.now(),
            ),
          )
          .toList(),
      isPreset: true,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    await addChecklist(preset);
  }

  // ===== GROUPS, ORDER AND MERGE HELPERS =====

  Checklist? _checklistById(String id) =>
      _checklists.where((c) => c.id == id).firstOrNull;

  ChecklistItem? _itemById(Checklist checklist, String id) =>
      checklist.items.where((candidate) => candidate.id == id).firstOrNull;

  static String _key(String name) =>
      name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  /// Re-derives a group's stored tick from its children after the structure
  /// around it changed. A heading with no children keeps its own flag: it is
  /// then a row the user can tick, not a summary of anything.
  Future<void> _syncGroupChecked(Checklist checklist, String groupId) async {
    final group = _itemById(checklist, groupId);
    if (group == null || !group.isGroup) return;
    final children = checklist.childrenOf(groupId);
    if (children.isEmpty) return;
    final allChecked = children.every((child) => child.isChecked);
    if (group.isChecked != allChecked) {
      await _replaceItem(group.copyWith(isChecked: allChecked));
    }
  }

  int _nextOrder(Checklist? checklist, String? parentId) {
    if (checklist == null) return 0;
    final siblings = parentId == null
        ? checklist.roots
        : checklist.childrenOf(parentId);
    var maxOrder = -1;
    for (final sibling in siblings) {
      if (sibling.order > maxOrder) maxOrder = sibling.order;
    }
    return maxOrder + 1;
  }

  Future<void> _replaceItem(ChecklistItem item) async {
    await _storageService.updateChecklistItem(item);
    for (final checklist in _checklists) {
      final index = checklist.items.indexWhere(
        (candidate) => candidate.id == item.id,
      );
      if (index != -1) {
        checklist.items[index] = item;
        return;
      }
    }
  }

  Future<void> _renumber(List<ChecklistItem> siblings) async {
    for (var index = 0; index < siblings.length; index++) {
      if (siblings[index].order != index) {
        await _replaceItem(siblings[index].copyWith(order: index));
      }
    }
  }

  Future<void> _renumberAll(Checklist checklist) async {
    await _renumber(checklist.roots);
    for (final group in checklist.roots.where((item) => item.isGroup)) {
      await _renumber(checklist.childrenOf(group.id));
    }
  }

  Future<void> _applyOrder(
    Checklist checklist,
    List<ChecklistItem> siblings,
    List<String> ids,
  ) async {
    final byId = {for (final item in siblings) item.id: item};
    final placed = <String>{};
    var position = 0;
    for (final id in ids) {
      final item = byId[id];
      if (item == null || !placed.add(id)) continue;
      if (item.order != position) {
        await _replaceItem(item.copyWith(order: position));
      }
      position++;
    }
    for (final item in siblings) {
      if (placed.contains(item.id)) continue;
      if (item.order != position) {
        await _replaceItem(item.copyWith(order: position));
      }
      position++;
    }
  }

  /// Persists the header once and notifies once. Every mutation above writes
  /// only item rows, so a batch is one checklist write and one rebuild.
  Future<void> _finish(Checklist checklist) async {
    final updated = checklist.copyWith();
    final index = _checklists.indexWhere((c) => c.id == checklist.id);
    if (index != -1) _checklists[index] = updated;
    await _storageService.updateChecklist(updated);
    notifyListeners();
  }

  /// Copies the item rows, including one level of nesting, under fresh ids.
  ///
  /// Parents are copied first so a child can point at its NEW parent; ticks are
  /// reset because both callers make a template. Photos are not copied: a
  /// duplicate that shared a file would make deleting one row delete the other
  /// row's image.
  Future<void> _cloneItems(
    Checklist source,
    Checklist destination, {
    required bool resetChecked,
  }) async {
    final ordered = <ChecklistItem>[];
    final children = <ChecklistItem>[];
    for (final root in source.roots) {
      final copy = ChecklistItem(
        checklistId: destination.id,
        name: root.name,
        isChecked: resetChecked ? false : root.isChecked,
        order: root.order,
        isGroup: root.isGroup,
      );
      ordered.add(copy);
      if (!root.isGroup) continue;
      for (final child in source.childrenOf(root.id)) {
        final childCopy = ChecklistItem(
          checklistId: destination.id,
          name: child.name,
          isChecked: resetChecked ? false : child.isChecked,
          order: child.order,
          parentId: copy.id,
        );
        children.add(childCopy);
      }
    }
    for (final copy in [...ordered, ...children]) {
      await _storageService.addChecklistItem(copy);
      destination.items.add(copy);
    }
  }

  Future<ChecklistItem> _insertCopy(
    Checklist target,
    ChecklistItem source, {
    required String? parentId,
    required int order,
    required bool isChecked,
  }) async {
    // A fresh id on purpose. The source row still exists in the box while the
    // merge is being verified, and item ids are box keys: reusing the source id
    // would overwrite the source row before it is safe to delete it. A merge
    // that fails verification must leave the source intact.
    final copy = ChecklistItem(
      checklistId: target.id,
      name: source.name,
      isChecked: isChecked,
      createdAt: source.createdAt,
      photo: source.photo,
      parentId: parentId,
      order: order,
      isGroup: source.isGroup,
    );
    await _storageService.addChecklistItem(copy);
    target.items.add(copy);
    return copy;
  }

  /// Keeps the existing row but folds in what the source knows: a tick is
  /// never lost, and a photo is carried only when the kept row has none.
  Future<void> _mergeDuplicate(
    ChecklistItem kept,
    ChecklistItem incoming,
  ) async {
    var updated = kept;
    if (incoming.isChecked && !kept.isChecked) {
      updated = updated.copyWith(isChecked: true);
    }
    if (updated.photo == null && incoming.photo != null) {
      updated = updated.copyWith(photo: incoming.photo);
    }
    if (!identical(updated, kept)) {
      await _replaceItem(updated);
    }
  }

  /// What merging [sourceId] into [targetId] would do, without writing.
  PackMergePreview previewMerge(String sourceId, String targetId) {
    final source = _checklistById(sourceId);
    final target = _checklistById(targetId);
    final sourceWasJourneyPack = (source?.journeyId ?? '').isNotEmpty;
    if (source == null || target == null || sourceId == targetId) {
      return PackMergePreview(
        sourceName: source?.name ?? '',
        targetName: target?.name ?? '',
        itemsToAdd: 0,
        duplicatesSkipped: 0,
        groupsMerged: 0,
        groupsAdded: 0,
        sourceWasJourneyPack: sourceWasJourneyPack,
      );
    }

    final groupIds = <String, String>{
      for (final group in target.roots)
        if (group.isGroup) _key(group.name): group.id,
    };
    final rootNames = <String>{
      for (final root in target.roots) _key(root.name),
    };
    final childNames = <String, Set<String>>{};
    Set<String> childrenFor(String groupId) => childNames.putIfAbsent(
      groupId,
      () => {for (final child in target.childrenOf(groupId)) _key(child.name)},
    );

    var itemsToAdd = 0;
    var duplicatesSkipped = 0;
    var groupsMerged = 0;
    var groupsAdded = 0;
    for (final root in source.roots) {
      if (root.isGroup) {
        final key = _key(root.name);
        var groupId = groupIds[key];
        if (groupId != null) {
          groupsMerged++;
        } else {
          groupId = root.id;
          groupIds[key] = groupId;
          rootNames.add(key);
          groupsAdded++;
        }
        final names = childrenFor(groupId);
        for (final child in source.childrenOf(root.id)) {
          if (names.add(_key(child.name))) {
            itemsToAdd++;
          } else {
            duplicatesSkipped++;
          }
        }
      } else {
        if (rootNames.add(_key(root.name))) {
          itemsToAdd++;
        } else {
          duplicatesSkipped++;
        }
      }
    }
    return PackMergePreview(
      sourceName: source.name,
      targetName: target.name,
      itemsToAdd: itemsToAdd,
      duplicatesSkipped: duplicatesSkipped,
      groupsMerged: groupsMerged,
      groupsAdded: groupsAdded,
      sourceWasJourneyPack: sourceWasJourneyPack,
    );
  }

  /// Merges [sourceId] into [targetId] and deletes the source ONLY after a
  /// re-read proves the target has every row it should.
  ///
  /// Photo FILES are never deleted here: the target may now reference them.
  /// A journey pack is not relinked — the flag is returned so the caller can
  /// warn that the trip's pack is gone.
  Future<PackMergeResult> mergeChecklists(
    String sourceId,
    String targetId,
  ) async {
    final source = _checklistById(sourceId);
    final target = _checklistById(targetId);
    final sourceWasJourneyPack = (source?.journeyId ?? '').isNotEmpty;
    if (source == null || target == null) {
      return PackMergeResult(
        success: false,
        error: 'One of the packs no longer exists.',
        sourceWasJourneyPack: sourceWasJourneyPack,
      );
    }
    if (sourceId == targetId) {
      return PackMergeResult(
        success: false,
        error: 'A pack cannot be merged into itself.',
        sourceWasJourneyPack: sourceWasJourneyPack,
      );
    }

    var itemsAdded = 0;
    var duplicatesSkipped = 0;
    var groupsMerged = 0;
    var groupsAdded = 0;
    try {
      final groupByKey = <String, ChecklistItem>{
        for (final group in target.roots)
          if (group.isGroup) _key(group.name): group,
      };
      final rootNames = <String, ChecklistItem>{
        for (final root in target.roots) _key(root.name): root,
      };
      final childNames = <String, Map<String, ChecklistItem>>{};
      Map<String, ChecklistItem> childrenFor(String groupId) =>
          childNames.putIfAbsent(
            groupId,
            () => {
              for (final child in target.childrenOf(groupId))
                _key(child.name): child,
            },
          );

      for (final sourceRoot in source.roots) {
        if (sourceRoot.isGroup) {
          final key = _key(sourceRoot.name);
          var group = groupByKey[key];
          if (group != null) {
            groupsMerged++;
          } else {
            group = await _insertCopy(
              target,
              sourceRoot,
              parentId: null,
              order: _nextOrder(target, null),
              isChecked: sourceRoot.isChecked,
            );
            groupByKey[key] = group;
            rootNames[key] = group;
            groupsAdded++;
          }

          final names = childrenFor(group.id);
          var nextChildOrder = _nextOrder(target, group.id);
          for (final child in source.childrenOf(sourceRoot.id)) {
            final childKey = _key(child.name);
            final existing = names[childKey];
            if (existing != null) {
              duplicatesSkipped++;
              await _mergeDuplicate(existing, child);
              names[childKey] = _itemById(target, existing.id) ?? existing;
            } else {
              final copy = await _insertCopy(
                target,
                child,
                parentId: group.id,
                order: nextChildOrder,
                isChecked: child.isChecked,
              );
              nextChildOrder++;
              names[childKey] = copy;
              itemsAdded++;
            }
          }

          // The heading is derived, never copied blindly.
          final kids = target.childrenOf(group.id);
          if (kids.isNotEmpty) {
            final all = kids.every((child) => child.isChecked);
            final current = _itemById(target, group.id) ?? group;
            if (current.isChecked != all) {
              await _replaceItem(current.copyWith(isChecked: all));
            }
          }
        } else {
          final key = _key(sourceRoot.name);
          final existing = rootNames[key];
          if (existing != null) {
            duplicatesSkipped++;
            await _mergeDuplicate(existing, sourceRoot);
            rootNames[key] = _itemById(target, existing.id) ?? existing;
          } else {
            final copy = await _insertCopy(
              target,
              sourceRoot,
              parentId: null,
              order: _nextOrder(target, null),
              isChecked: sourceRoot.isChecked,
            );
            rootNames[key] = copy;
            itemsAdded++;
          }
        }
      }

      final refreshed = target.copyWith();
      await _storageService.updateChecklist(refreshed);
      final targetIndex = _checklists.indexWhere((c) => c.id == targetId);
      if (targetIndex != -1) _checklists[targetIndex] = refreshed;

      // Prove the write before the source disappears. A count plus every id is
      // stronger than a count alone: a lost row replaced by a duplicate would
      // otherwise pass.
      final reread = await _storageService.getChecklist(targetId);
      final expected = refreshed.items;
      final rereadIds =
          reread?.items.map((item) => item.id).toSet() ?? const <String>{};
      final verified =
          reread != null &&
          reread.items.length == expected.length &&
          expected.every((item) => rereadIds.contains(item.id));
      if (!verified) {
        notifyListeners();
        return PackMergeResult(
          success: false,
          error: 'The merge could not be verified; the source pack was kept.',
          itemsAdded: itemsAdded,
          duplicatesSkipped: duplicatesSkipped,
          groupsMerged: groupsMerged,
          groupsAdded: groupsAdded,
          sourceWasJourneyPack: sourceWasJourneyPack,
        );
      }

      // Rows only. The target may now point at the source's photo files, so
      // deleting them here would break the pack that just received them.
      await _storageService.deleteChecklist(sourceId);
      _checklists.removeWhere((c) => c.id == sourceId);
      notifyListeners();
      return PackMergeResult(
        success: true,
        itemsAdded: itemsAdded,
        duplicatesSkipped: duplicatesSkipped,
        groupsMerged: groupsMerged,
        groupsAdded: groupsAdded,
        targetItemCount: reread.items.length,
        sourceWasJourneyPack: sourceWasJourneyPack,
      );
    } catch (e) {
      _error = 'Failed to merge packs: $e';
      notifyListeners();
      return PackMergeResult(
        success: false,
        error: '$e',
        itemsAdded: itemsAdded,
        duplicatesSkipped: duplicatesSkipped,
        groupsMerged: groupsMerged,
        groupsAdded: groupsAdded,
        sourceWasJourneyPack: sourceWasJourneyPack,
      );
    }
  }

  // Get all presets
  List<Checklist> get presets => _checklists.where((c) => c.isPreset).toList();

  // Get non-preset checklists (for normal use)
  List<Checklist> get regularChecklists =>
      _checklists.where((c) => !c.isPreset).toList();
}

/// What merging one pack into another would do, shown before the user confirms.
class PackMergePreview {
  const PackMergePreview({
    required this.sourceName,
    required this.targetName,
    required this.itemsToAdd,
    required this.duplicatesSkipped,
    required this.groupsMerged,
    required this.groupsAdded,
    required this.sourceWasJourneyPack,
  });

  final String sourceName;
  final String targetName;
  final int itemsToAdd;
  final int duplicatesSkipped;
  final int groupsMerged;
  final int groupsAdded;

  /// The trip whose pack is about to disappear. The caller must warn; no link
  /// is moved silently.
  final bool sourceWasJourneyPack;

  bool get hasChanges => itemsToAdd > 0 || groupsAdded > 0;
}

/// The outcome of [ChecklistProvider.mergeChecklists].
class PackMergeResult {
  const PackMergeResult({
    required this.success,
    this.error,
    this.itemsAdded = 0,
    this.duplicatesSkipped = 0,
    this.groupsMerged = 0,
    this.groupsAdded = 0,
    this.targetItemCount = 0,
    this.sourceWasJourneyPack = false,
  });

  final bool success;
  final String? error;
  final int itemsAdded;
  final int duplicatesSkipped;
  final int groupsMerged;
  final int groupsAdded;
  final int targetItemCount;
  final bool sourceWasJourneyPack;
}

/// How much of a trip is packed. "4 of 9".
class PackProgress {
  const PackProgress({required this.packed, required this.total});

  final int packed;
  final int total;

  /// "4 of 9 packed". An empty checklist reads as "nothing to pack" rather than
  /// "0 of 0", which is technically true and useless.
  String get label =>
      total == 0 ? 'nothing to pack' : '$packed of $total packed';

  double get fraction => total == 0 ? 0 : packed / total;
}
