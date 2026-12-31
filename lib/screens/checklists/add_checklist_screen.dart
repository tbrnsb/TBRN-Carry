import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/theme/design_roles.dart';
import 'package:daily_companion/tutorial/tutorial_controller.dart';
import 'package:daily_companion/tutorial/tutorial_target.dart';

/// Add or edit a pack, to the design-final Pack mock.
///
/// The form is one column of four blocks: the name card (the pack itself), the
/// quick-add row followed by its items, the two link cards, and the template
/// chips. Create is pinned and disabled until the pack has a name.
///
/// The mock has no description field, so none is rendered. The controller is
/// still owned and still passed to the provider on save, which is what keeps an
/// existing pack's description intact when it is edited here.
class AddChecklistScreen extends StatefulWidget {
  final Checklist? checklist;

  final bool everyday;
  const AddChecklistScreen({
    super.key,
    this.checklist,
    this.journeyId,
    this.everyday = false,
  });

  /// Preselected journey when creating a checklist from a journey page.
  final String? journeyId;

  @override
  State<AddChecklistScreen> createState() => _AddChecklistScreenState();
}

class _AddChecklistScreenState extends State<AddChecklistScreen> {
  late TextEditingController _nameController;
  late TextEditingController _descriptionController;
  late TextEditingController _itemController;
  late bool _isEverydayEssentials;
  late List<ChecklistItem> _items;
  String? _selectedLocationId;
  String? _selectedJourneyId;
  bool _saving = false;
  bool _saveFailed = false;
  late final Checklist _header =
      widget.checklist ?? Checklist(name: '', description: '');

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.checklist?.name ?? '');
    _descriptionController = TextEditingController(
      text: widget.checklist?.description ?? '',
    );
    _itemController = TextEditingController();
    _isEverydayEssentials = widget.checklist?.isEverydayEssentials ?? false;
    _items = [...?widget.checklist?.items];
    if (widget.everyday) {
      _isEverydayEssentials = true;
      _nameController.text = 'Everyday Essentials';
      _applyPreset(essentialsTemplate());
    }
    _selectedLocationId = widget.checklist?.linkedLocationId;
    _selectedJourneyId = widget.checklist?.journeyId ?? widget.journeyId;

    // Create is disabled until there is a name, so the button has to be
    // re-evaluated on every keystroke rather than only on save.
    _nameController.addListener(_onNameChanged);
  }

  void _onNameChanged() {
    if (_nameController.text.trim().isNotEmpty) {
      TutorialController.maybeOf(context)?.signal('pack.named');
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _nameController.removeListener(_onNameChanged);
    _nameController.dispose();
    _descriptionController.dispose();
    _itemController.dispose();
    super.dispose();
  }

  bool get _hasName => _nameController.text.trim().isNotEmpty;

  /// Rows that count toward progress, mirroring `Checklist.progressItems`: a
  /// group heading with children is a label, not something to pack, while an
  /// empty group is still a tappable row.
  int get _progressItemCount {
    final parents = {
      for (final item in _items)
        if (item.parentId != null) item.parentId!,
    };
    return _items
        .where((item) => !(item.isGroup && parents.contains(item.id)))
        .length;
  }

  String get _itemCount {
    final count = _progressItemCount;
    return '$count ${count == 1 ? 'item' : 'items'}';
  }

  /// Rows sorted the way the model reads them: order, then creation, then the
  /// draft's own list position as the legacy tie-break.
  List<ChecklistItem> _sortedSiblings(Iterable<ChecklistItem> source) {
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

  List<ChecklistItem> get _rootItems =>
      _sortedSiblings(_items.where((item) => item.parentId == null));

  List<ChecklistItem> _childrenOf(String parentId) =>
      _sortedSiblings(_items.where((item) => item.parentId == parentId));

  /// Roots, then each root's children. Parents come before the rows that point
  /// at them so a save can write them in one pass.
  List<ChecklistItem> get _orderedForSave {
    final ordered = <ChecklistItem>[];
    for (final root in _rootItems) {
      ordered.add(root);
      if (root.isGroup) ordered.addAll(_childrenOf(root.id));
    }
    return ordered;
  }

  int _nextRootOrder() {
    var max = -1;
    for (final root in _rootItems) {
      if (root.order > max) max = root.order;
    }
    return max + 1;
  }

  bool _nameExists(String name) {
    final wanted = name.trim().toLowerCase();
    return _items.any((item) => item.name.trim().toLowerCase() == wanted);
  }

  void _addItem([String? value]) {
    final name = (value ?? _itemController.text).trim();
    if (name.isEmpty) return;
    if (_nameExists(name)) {
      _itemController.clear();
      return;
    }
    setState(() {
      _items.add(
        ChecklistItem(
          checklistId: widget.checklist?.id ?? '',
          name: name,
          order: _nextRootOrder(),
        ),
      );
      _itemController.clear();
    });
    TutorialController.maybeOf(context)?.signal('pack.itemAdded');
  }

  /// Removes a row from the draft. Removing a group promotes its children so
  /// the editor cannot make a row disappear by closing its heading.
  void _removeItem(ChecklistItem item) {
    setState(() {
      if (item.isGroup) {
        final children = _childrenOf(item.id);
        var order = _nextRootOrder();
        for (final child in children) {
          final index = _items.indexWhere((row) => row.id == child.id);
          if (index != -1) {
            _items[index] = child.copyWith(clearParent: true, order: order);
          }
          order++;
        }
      }
      _items.removeWhere((candidate) => candidate.id == item.id);
    });
  }

  /// Applies a preset's rows, including its one level of groups, with fresh
  /// ids so a child points at the copy that was just made rather than at the
  /// template's row.
  void _applyPreset(Checklist preset) {
    setState(() {
      var rootOrder = _nextRootOrder();
      for (final root in preset.roots) {
        if (_nameExists(root.name)) continue;
        final rootCopy = ChecklistItem(
          checklistId: widget.checklist?.id ?? '',
          name: root.name,
          isGroup: root.isGroup,
          order: rootOrder,
        );
        rootOrder++;
        _items.add(rootCopy);
        if (!root.isGroup) continue;
        var childOrder = 0;
        for (final child in preset.childrenOf(root.id)) {
          if (_nameExists(child.name)) continue;
          _items.add(
            ChecklistItem(
              checklistId: widget.checklist?.id ?? '',
              name: child.name,
              parentId: rootCopy.id,
              order: childOrder,
            ),
          );
          childOrder++;
        }
      }
    });
  }

  String _journeyName(List<Journey> journeys) {
    for (final journey in journeys) {
      if (journey.id == _selectedJourneyId) return journey.title;
    }
    return 'None';
  }

  String _placeName(List<Location> locations) {
    for (final place in locations) {
      if (place.id == _selectedLocationId) return place.name;
    }
    return 'None';
  }

  Future<void> _pickJourney(List<Journey> journeys) async {
    final chosen = await showModalBottomSheet<String?>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: const Text('No journey'),
              onTap: () => Navigator.pop(sheetContext, ''),
            ),
            for (var i = 0; i < journeys.length; i++)
              i == 0
                  ? TutorialTarget(
                      name: 'pack.journeyOption',
                      child: ListTile(
                        title: Text(journeys[i].title),
                        onTap: () =>
                            Navigator.pop(sheetContext, journeys[i].id),
                      ),
                    )
                  : ListTile(
                      title: Text(journeys[i].title),
                      onTap: () => Navigator.pop(sheetContext, journeys[i].id),
                    ),
          ],
        ),
      ),
    );
    if (chosen == null) return;
    if (!mounted) return;
    setState(() => _selectedJourneyId = chosen.isEmpty ? null : chosen);
    if (chosen.isNotEmpty) {
      TutorialController.maybeOf(context)?.signal('pack.journeyLinked');
    }
  }

  Future<void> _pickPlace(List<Location> locations) async {
    final chosen = await showModalBottomSheet<String?>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: const Text('No place'),
              onTap: () => Navigator.pop(sheetContext, ''),
            ),
            for (final place in locations)
              ListTile(
                title: Text(place.name),
                onTap: () => Navigator.pop(sheetContext, place.id),
              ),
          ],
        ),
      ),
    );
    if (chosen == null) return;
    if (!mounted) return;
    setState(() => _selectedLocationId = chosen.isEmpty ? null : chosen);
  }

  Future<void> _saveChecklist() async {
    if (_nameController.text.trim().isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Please enter a pack name')));
      return;
    }
    if (_saving) return;
    FocusScope.of(context).unfocus();
    _addItem();
    setState(() {
      _saving = true;
      _saveFailed = false;
    });
    final saved = await context.read<ChecklistProvider>().saveDraft(
      _header.copyWith(
        name: _nameController.text.trim(),
        description: _descriptionController.text.trim(),
        linkedLocationId: _selectedLocationId,
        clearLocation: _selectedLocationId == null,
        journeyId: _selectedJourneyId,
        clearJourney: _selectedJourneyId == null,
        isEverydayEssentials: _isEverydayEssentials,
      ),
      _orderedForSave,
      creating: widget.checklist == null,
    );
    if (!mounted) return;
    if (!saved) {
      setState(() {
        _saving = false;
        _saveFailed = true;
      });
      return;
    }
    TutorialController.maybeOf(context)?.signal('pack.saved');
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);
    final locations = context.watch<LocationProvider>().locations;
    final journeys = context.watch<JourneyProvider>().journeys;
    final source = context.watch<ChecklistProvider>();
    final presets = [
      if (!widget.everyday && widget.checklist?.isEverydayEssentials != true)
        source.everydayEssentials ?? essentialsTemplate(),
      ...source.presets.where((p) => p.id != widget.checklist?.id),
    ];
    final isNew = widget.checklist == null;

    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        backgroundColor: roles.bg,
        body: AbsorbPointer(
          absorbing: _saving,
          child: SafeArea(
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _appBar(context, roles, isNew),
                Expanded(
                  child: SingleChildScrollView(
                    key: const ValueKey('pack-form-scroll'),
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _nameCard(context, roles),
                        const SizedBox(height: 20),
                        _itemsBlock(context, roles),
                        const SizedBox(height: 20),
                        if (widget.checklist?.isPreset != true)
                          _linksBlock(context, roles, journeys, locations),
                        if (presets.isNotEmpty) ...[
                          const SizedBox(height: 20),
                          _templatesBlock(context, roles, presets),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        bottomNavigationBar: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_saveFailed)
                  Semantics(
                    liveRegion: true,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        'Couldn’t save this pack. Your changes are still here.',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  ),
                TutorialTarget(
                  name: 'pack.save',
                  child: _SavePackButton(
                    key: const ValueKey('save-pack'),
                    label: _saving
                        ? 'Saving…'
                        : _saveFailed
                        ? 'Try again'
                        : isNew
                        ? 'Create pack'
                        : 'Save pack',
                    enabled: _hasName && !_saving,
                    onPressed: _saveChecklist,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _appBar(BuildContext context, DesignRoles roles, bool isNew) {
    return Container(
      height: 56,
      padding: const EdgeInsets.only(left: 8),
      decoration: BoxDecoration(
        color: roles.bg,
        border: Border(bottom: BorderSide(color: roles.line)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 48,
            height: 48,
            child: IconButton(
              key: const ValueKey('pack-back'),
              tooltip: 'Back',
              onPressed: () => Navigator.maybePop(context),
              padding: EdgeInsets.zero,
              iconSize: 24,
              color: roles.text,
              icon: const Icon(Icons.arrow_back_rounded),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              isNew ? 'New pack' : 'Edit pack',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppType.screenTitleOf(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _nameCard(BuildContext context, DesignRoles roles) {
    final tokens = AppTokens.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final nameStyle = TextStyle(
      fontFamily: tokens.displayFamily,
      fontSize: 22,
      fontWeight: FontWeight.w600,
      fontVariations: const [FontVariation('wght', 600)],
      height: 1.2,
      color: roles.text,
    );
    final labelStyle = _labelStyle(
      roles,
      size: 11,
      weight: 500,
      letterSpacing: 0.88,
    );
    final countStyle = _labelStyle(roles, size: 13, weight: 500);
    final count = _itemCount;
    final countWidth = _measureText(count, countStyle, scaler);
    final nameWidth = _measureText(_nameController.text, nameStyle, scaler);

    return TutorialTarget(
      name: 'pack.name',
      child: Container(
        decoration: BoxDecoration(
          color: roles.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: roles.line),
        ),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: LayoutBuilder(
          builder: (context, constraints) {
            const iconWidth = 52.0;
            const iconGap = 14.0;
            const countGap = 12.0;
            final nameInlineWidth =
                constraints.maxWidth -
                iconWidth -
                iconGap -
                countGap -
                countWidth;
            final icon = Container(
              width: iconWidth,
              height: iconWidth,
              decoration: BoxDecoration(
                color: roles.surface2,
                borderRadius: BorderRadius.circular(16),
              ),
              alignment: Alignment.center,
              child: Icon(Icons.backpack_rounded, size: 26, color: roles.text),
            );
            final label = Text(
              'NAME',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: labelStyle,
            );
            final field = _nameField(roles, nameStyle);

            // The mock's single row while the name fits. A long name at a
            // high text scale (or on a narrow phone) would be cut by the
            // trailing count, so it reflows instead of shrinking: the count
            // moves above the field and the field takes the card's full width.
            if (nameWidth <= nameInlineWidth) {
              return Row(
                children: [
                  icon,
                  const SizedBox(width: iconGap),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [label, const SizedBox(height: 2), field],
                    ),
                  ),
                  const SizedBox(width: countGap),
                  Text(
                    count,
                    key: const ValueKey('pack-item-count'),
                    maxLines: 1,
                    style: countStyle,
                  ),
                ],
              );
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    icon,
                    const SizedBox(width: iconGap),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          label,
                          const SizedBox(height: 4),
                          Text(
                            count,
                            key: const ValueKey('pack-item-count'),
                            maxLines: 1,
                            style: countStyle,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                field,
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _nameField(DesignRoles roles, TextStyle nameStyle) {
    return TextField(
      key: const ValueKey('pack-name'),
      controller: _nameController,
      textCapitalization: TextCapitalization.words,
      style: nameStyle,
      decoration: const InputDecoration(
        isCollapsed: true,
        filled: false,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        contentPadding: EdgeInsets.zero,
      ),
    );
  }

  Widget _itemsBlock(BuildContext context, DesignRoles roles) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TutorialTarget(
          name: 'pack.itemRow',
          child: Row(
            children: [
              Expanded(
                child: Container(
                  height: 52,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  alignment: Alignment.centerLeft,
                  decoration: BoxDecoration(
                    color: roles.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: roles.line),
                  ),
                  child: TextField(
                    key: const ValueKey('pack-item-field'),
                    controller: _itemController,
                    textCapitalization: TextCapitalization.sentences,
                    style: const TextStyle(
                      fontFamily: 'Bricolage',
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                      fontVariations: [FontVariation('wght', 500)],
                    ).copyWith(color: roles.text),
                    decoration: InputDecoration(
                      isCollapsed: true,
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: EdgeInsets.zero,
                      hintText: 'Add an item',
                      hintStyle: TextStyle(
                        fontFamily: 'Bricolage',
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                        fontVariations: const [FontVariation('wght', 500)],
                        color: roles.sub,
                      ),
                    ),
                    onSubmitted: _addItem,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Material(
                color: roles.primary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: const ValueKey('pack-add-item'),
                  onTap: _addItem,
                  child: SizedBox(
                    width: 52,
                    height: 52,
                    child: Icon(
                      Icons.add_rounded,
                      size: 24,
                      color: roles.onPrimary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_items.isNotEmpty) ...[
          const SizedBox(height: 4),
          ..._draftRows(context, roles),
        ],
      ],
    );
  }

  /// The draft's visible rows: each root followed by its children, indented.
  /// A row whose parent is missing is still drawn as a root rather than lost.
  List<Widget> _draftRows(BuildContext context, DesignRoles roles) {
    final rows = <({ChecklistItem item, bool isChild})>[];
    final seen = <String>{};
    for (final root in _rootItems) {
      rows.add((item: root, isChild: false));
      seen.add(root.id);
      if (root.isGroup) {
        for (final child in _childrenOf(root.id)) {
          rows.add((item: child, isChild: true));
          seen.add(child.id);
        }
      }
    }
    for (final item in _items) {
      if (seen.add(item.id)) rows.add((item: item, isChild: false));
    }
    return [
      for (var i = 0; i < rows.length; i++) ...[
        if (i > 0) Container(height: 1, color: roles.line),
        _itemRow(context, roles, rows[i].item, isChild: rows[i].isChild),
      ],
    ];
  }

  Widget _itemRow(
    BuildContext context,
    DesignRoles roles,
    ChecklistItem item, {
    bool isChild = false,
  }) {
    return Padding(
      padding: EdgeInsets.only(left: isChild ? 24 : 0),
      child: SizedBox(
        height: 52,
        child: Row(
          children: [
            if (item.isGroup)
              Icon(Icons.folder_outlined, size: 22, color: roles.text)
            else
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: roles.line, width: 2),
                ),
              ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                item.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Bricolage',
                  fontSize: 16,
                  fontWeight: item.isGroup ? FontWeight.w600 : FontWeight.w500,
                  fontVariations: [
                    FontVariation('wght', item.isGroup ? 600 : 500),
                  ],
                  height: 1.2,
                  color: roles.text,
                ),
              ),
            ),
            SizedBox(
              width: 40,
              height: 40,
              child: IconButton(
                tooltip: item.isGroup ? 'Remove group' : 'Remove item',
                onPressed: () => _removeItem(item),
                padding: EdgeInsets.zero,
                iconSize: 18,
                color: roles.sub,
                icon: const Icon(Icons.close_rounded),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _linksBlock(
    BuildContext context,
    DesignRoles roles,
    List<Journey> journeys,
    List<Location> locations,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Link to', style: _labelStyle(roles, size: 13, weight: 500)),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TutorialTarget(
                name: 'pack.linkRow',
                child: _LinkCard(
                  label: 'Journey',
                  value: _journeyName(journeys),
                  icon: Icons.route_rounded,
                  iconColor: roles.accent,
                  onTap: () {
                    TutorialController.maybeOf(context)
                        ?.signal('pack.linkOpened');
                    _pickJourney(journeys);
                  },
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _LinkCard(
                label: 'Place',
                value: _placeName(locations),
                icon: Icons.place_rounded,
                iconColor: roles.text,
                onTap: () => _pickPlace(locations),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _templatesBlock(
    BuildContext context,
    DesignRoles roles,
    List<Checklist> presets,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Start from a template',
          style: _labelStyle(roles, size: 13, weight: 500),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final preset in presets)
              _PresetChip(
                key: ValueKey('preset-${preset.id}'),
                label: preset.name,
                count: preset.progressItems.length,
                roles: roles,
                onTap: () => _applyPreset(preset),
              ),
          ],
        ),
      ],
    );
  }
}

/// One 72dp link card: icon tile, label, value, one tap.
class _LinkCard extends StatelessWidget {
  const _LinkCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.iconColor,
    required this.onTap,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color iconColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);
    return Material(
      color: roles.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: roles.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 72,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: roles.surface2,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignment: Alignment.center,
                  child: Icon(icon, size: 20, color: iconColor),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          label,
                          maxLines: 1,
                          style: TextStyle(
                            fontFamily: 'Bricolage',
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            fontVariations: const [FontVariation('wght', 500)],
                            color: roles.sub,
                          ),
                        ),
                      ),
                      Text(
                        value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Bricolage',
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          fontVariations: const [FontVariation('wght', 600)],
                          height: 1.2,
                          color: roles.text,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One 40dp template chip: the preset's name and how many items it holds.
class _PresetChip extends StatelessWidget {
  const _PresetChip({
    super.key,
    required this.label,
    required this.count,
    required this.roles,
    required this.onTap,
  });

  final String label;
  final int count;
  final DesignRoles roles;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: roles.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 40,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      label,
                      maxLines: 1,
                      style: TextStyle(
                        fontFamily: 'Bricolage',
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        fontVariations: const [FontVariation('wght', 500)],
                        color: roles.text,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '$count',
                  maxLines: 1,
                  style: TextStyle(
                    fontFamily: 'Bricolage',
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    fontVariations: const [FontVariation('wght', 500)],
                    color: roles.sub,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The pinned primary action: 56dp, 18 radius, full width, ink on primary.
class _SavePackButton extends StatelessWidget {
  const _SavePackButton({
    super.key,
    required this.label,
    required this.enabled,
    required this.onPressed,
  });

  final String label;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);

    return Semantics(
      button: true,
      enabled: enabled,
      child: SizedBox(
        height: 56,
        width: double.infinity,
        child: Material(
          color: enabled ? roles.primary : roles.surface2,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            onTap: enabled ? onPressed : null,
            borderRadius: BorderRadius.circular(18),
            child: Center(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Bricolage',
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  fontVariations: const [FontVariation('wght', 600)],
                  color: enabled ? roles.onPrimary : roles.sub,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One line's width in [style] at the active [scaler].
///
/// Used to decide whether the name and its trailing count still fit on one
/// row. Measuring rather than guessing a character count keeps the switch
/// correct for any palette face and any text scale.
double _measureText(String text, TextStyle style, TextScaler scaler) {
  if (text.isEmpty) return 0;
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

/// The form's small label: tracked upper-case at 11, plain at 13.
TextStyle _labelStyle(
  DesignRoles roles, {
  required double size,
  required double weight,
  double? letterSpacing,
}) {
  return TextStyle(
    fontFamily: 'Bricolage',
    fontSize: size,
    height: 1.1,
    letterSpacing: letterSpacing,
    fontWeight: weight >= 600 ? FontWeight.w600 : FontWeight.w500,
    fontVariations: [FontVariation('wght', weight)],
    color: roles.sub,
  );
}

Checklist essentialsTemplate() => Checklist(
  id: 'starter-everyday',
  name: 'Everyday Essentials',
  description: '',
  isPreset: true,
  items: [
    for (final name in ['Keys', 'Wallet', 'Phone', 'Charger', 'Water bottle'])
      ChecklistItem(checklistId: 'starter-everyday', name: name),
  ],
);
