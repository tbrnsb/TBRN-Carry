import 'package:uuid/uuid.dart';

import 'local_photo.dart';

class Checklist {
  final String id;
  final String name;
  final String description;
  final List<ChecklistItem> items;
  final String? linkedLocationId;
  final String? journeyId;
  final bool isEverydayEssentials;
  final bool isPreset;
  final DateTime createdAt;
  final DateTime updatedAt;

  Checklist({
    String? id,
    required this.name,
    required this.description,
    List<ChecklistItem>? items,
    this.linkedLocationId,
    this.journeyId,
    this.isEverydayEssentials = false,
    this.isPreset = false,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : id = id ?? const Uuid().v4(),
       items = _normaliseItems(items ?? []),
       createdAt = createdAt ?? DateTime.now(),
       updatedAt = updatedAt ?? DateTime.now();

  /// Root rows, in stored order.
  ///
  /// The write path keeps [ChecklistItem.order] contiguous, but rows written
  /// before groups existed may all carry `0`, so creation time and then the
  /// list's own order decide the tie.
  List<ChecklistItem> get roots =>
      _sorted(items.where((item) => item.parentId == null));

  /// The direct children of [id], in stored order. One level only.
  List<ChecklistItem> childrenOf(String id) =>
      _sorted(items.where((item) => item.parentId == id));

  /// Items that count toward progress.
  ///
  /// A group is a heading, not something to pack: while it has children they
  /// are what is counted. An EMPTY group is still a row the user can tick, so
  /// it counts as one item.
  List<ChecklistItem> get progressItems {
    final parents = {
      for (final item in items)
        if (item.parentId != null) item.parentId!,
    };
    return [
      for (final item in items)
        if (!(item.isGroup && parents.contains(item.id))) item,
    ];
  }

  int get checkedCount => progressItems.where((item) => item.isChecked).length;

  List<ChecklistItem> _sorted(Iterable<ChecklistItem> source) {
    final indexed = <({int index, ChecklistItem item})>[];
    var index = 0;
    for (final item in source) {
      indexed.add((index: index, item: item));
      index++;
    }
    indexed.sort((a, b) {
      final byOrder = a.item.order.compareTo(b.item.order);
      if (byOrder != 0) return byOrder;
      final byCreated = a.item.createdAt.compareTo(b.item.createdAt);
      if (byCreated != 0) return byCreated;
      return a.index.compareTo(b.index);
    });
    return [for (final entry in indexed) entry.item];
  }

  /// Enforces the one-level rule without dropping anything.
  ///
  /// A pack written by an older build has no `parentId` at all, so nothing
  /// changes. A row whose parent is missing, is not a group, is itself a
  /// child, or is the row itself becomes a root instead of disappearing — no
  /// cycles, no depth two, no group inside a group.
  static List<ChecklistItem> _normaliseItems(List<ChecklistItem> items) {
    if (items.isEmpty) return items;
    final byId = {for (final item in items) item.id: item};
    List<ChecklistItem>? repaired;
    for (var index = 0; index < items.length; index++) {
      final item = items[index];
      final parentId = item.parentId;
      if (parentId == null) continue;
      final parent = byId[parentId];
      final valid =
          parent != null &&
          parent.id != item.id &&
          parent.parentId == null &&
          parent.isGroup &&
          !item.isGroup;
      if (valid) continue;
      repaired ??= List<ChecklistItem>.of(items);
      repaired[index] = item.copyWith(clearParent: true);
    }
    return repaired ?? items;
  }

  // Convert to JSON for database storage
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'description': description,
      'linkedLocationId': linkedLocationId,
      'journeyId': journeyId,
      'isEverydayEssentials': isEverydayEssentials ? 1 : 0,
      'isPreset': isPreset ? 1 : 0,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
    };
  }

  // Create from JSON
  factory Checklist.fromJson(
    Map<String, dynamic> json,
    List<ChecklistItem> items,
  ) {
    return Checklist(
      id: json['id'],
      name: json['name'],
      description: json['description'],
      linkedLocationId: json['linkedLocationId'],
      journeyId: json['journeyId'],
      isEverydayEssentials: json['isEverydayEssentials'] == 1,
      isPreset: json['isPreset'] == 1,
      items: items,
      createdAt: DateTime.parse(json['createdAt']),
      updatedAt: DateTime.parse(json['updatedAt']),
    );
  }

  // Copy with modifications
  Checklist copyWith({
    String? name,
    String? description,
    List<ChecklistItem>? items,
    String? linkedLocationId,
    String? journeyId,
    bool? isEverydayEssentials,
    bool? isPreset,
    bool clearJourney = false,
    bool clearLocation = false,
  }) {
    return Checklist(
      id: id,
      name: name ?? this.name,
      description: description ?? this.description,
      items: items ?? this.items,
      linkedLocationId: clearLocation
          ? null
          : (linkedLocationId ?? this.linkedLocationId),
      journeyId: clearJourney ? null : (journeyId ?? this.journeyId),
      isEverydayEssentials: isEverydayEssentials ?? this.isEverydayEssentials,
      isPreset: isPreset ?? this.isPreset,
      createdAt: createdAt,
      updatedAt: DateTime.now(),
    );
  }

  // Get progress
  double getProgress() {
    final tracked = progressItems;
    if (tracked.isEmpty) return 0;
    return checkedCount / tracked.length;
  }
}

class ChecklistItem {
  final String id;
  final String checklistId;
  final String name;
  final bool isChecked;
  final DateTime createdAt;

  /// A photo of the thing being packed, or null.
  final LocalPhoto? photo;

  /// The root group this item is indented under, or null for a root row.
  ///
  /// One level only: a parent must itself be a root group, so a child can
  /// never be a group and depth two cannot exist.
  final String? parentId;

  /// Position among siblings. Zero when the pack predates groups.
  final int order;

  /// Whether this row is a heading that holds other items.
  final bool isGroup;

  ChecklistItem({
    String? id,
    required this.checklistId,
    required this.name,
    this.isChecked = false,
    DateTime? createdAt,
    this.photo,
    this.parentId,
    this.order = 0,
    this.isGroup = false,
  }) : id = id ?? const Uuid().v4(),
       createdAt = createdAt ?? DateTime.now();

  // Convert to JSON
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'checklistId': checklistId,
      'name': name,
      'isChecked': isChecked ? 1 : 0,
      'createdAt': createdAt.toIso8601String(),
      'photo': photo?.toJson(),
      // New keys. A record without them reads as a flat, unordered root row.
      if (parentId != null) 'parentId': parentId,
      'order': order,
      if (isGroup) 'isGroup': true,
    };
  }

  // Create from JSON
  factory ChecklistItem.fromJson(Map<String, dynamic> json) {
    return ChecklistItem(
      id: json['id'],
      checklistId: json['checklistId'],
      name: json['name'],
      isChecked: json['isChecked'] == 1,
      createdAt: DateTime.parse(json['createdAt']),
      photo: LocalPhoto.fromJsonOrNull(json['photo']),
      parentId: json['parentId'] as String?,
      order: (json['order'] as num?)?.toInt() ?? 0,
      isGroup: json['isGroup'] == true || json['isGroup'] == 1,
    );
  }

  // Copy with modifications
  ChecklistItem copyWith({
    String? checklistId,
    String? name,
    bool? isChecked,
    LocalPhoto? photo,
    bool clearPhoto = false,
    String? parentId,
    bool clearParent = false,
    int? order,
    bool? isGroup,
  }) {
    return ChecklistItem(
      id: id,
      checklistId: checklistId ?? this.checklistId,
      name: name ?? this.name,
      isChecked: isChecked ?? this.isChecked,
      createdAt: createdAt,
      photo: clearPhoto ? null : (photo ?? this.photo),
      parentId: clearParent ? null : (parentId ?? this.parentId),
      order: order ?? this.order,
      isGroup: isGroup ?? this.isGroup,
    );
  }
}
