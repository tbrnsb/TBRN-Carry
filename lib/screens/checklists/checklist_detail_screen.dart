import 'package:daily_companion/widgets/edition.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/screens/checklists/add_checklist_screen.dart';
import 'package:daily_companion/services/app_haptics.dart';
import 'package:daily_companion/services/photo_picker.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/tutorial/tutorial_controller.dart';
import 'package:daily_companion/tutorial/tutorial_target.dart';
import 'package:daily_companion/utils/iterable_ext.dart';
import 'package:daily_companion/widgets/photo_thumbnail.dart';
import 'package:daily_companion/widgets/photo_viewer.dart';
import 'package:daily_companion/widgets/widgets.dart';

/// One checklist, derived from [ChecklistProvider].
///
/// The screen deliberately holds no copy of the record. It used to keep a
/// `late Checklist` taken in initState and rebuild it with a parallel
/// `copyWith` inside a `setState` after every toggle, add, delete and reset,
/// while the provider independently wrote the same change to Hive and
/// notified. Two writers, two copies, and they drifted: a rename made anywhere
/// else was written over by the stale local copy, because the screen read its
/// own field rather than the provider.
///
/// Rows follow the STORED order. The old screen put every unchecked item above
/// every checked one, so ticking a row moved it and the list reordered itself
/// under the user's finger. The stored order is authoritative now: a tick
/// changes the checkbox and the progress bar, never the position.
class ChecklistDetailScreen extends StatefulWidget {
  final Checklist checklist;

  /// Opens the same list with the unpacked filter already selected.
  final bool initiallyUnpacked;

  /// Where a row's photo comes from. Injected by tests so no widget test ever
  /// constructs the real picker (which would touch platform channels).
  final PhotoPicker photoPicker;

  const ChecklistDetailScreen({
    super.key,
    required this.checklist,
    this.initiallyUnpacked = false,
    this.photoPicker = const PlatformPhotoPicker(),
  });

  @override
  State<ChecklistDetailScreen> createState() => _ChecklistDetailScreenState();
}

class _ChecklistDetailScreenState extends State<ChecklistDetailScreen> {
  /// Groups the user has folded shut. Expanded is the default, so a fresh
  /// screen shows the whole pack; the chevron remembers a collapse for the
  /// lifetime of this route only (it is not a stored preference).
  final Set<String> _collapsed = <String>{};
  late bool _remaining = widget.initiallyUnpacked;

  /// The record to render, or null once the provider has loaded and no longer
  /// holds it.
  ///
  /// While the provider is still loading there is nothing to derive from yet,
  /// so the checklist this screen was opened with is used instead. Without that
  /// distinction a cold start would flash a "removed" state before the first
  /// load finished.
  Checklist? _live(BuildContext context) {
    final provider = context.watch<ChecklistProvider>();
    if (provider.isLoading) return null;
    return provider.checklists
        .where((c) => c.id == widget.checklist.id)
        .firstOrNull;
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ChecklistProvider>();
    final current = _live(context);

    if (current == null && !provider.isLoading) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.checklist.name), elevation: 0),
        body: Center(
          child: Padding(
            padding: AppSpacing.screenPadding,
            child: Text(
              'This checklist is no longer available.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      );
    }

    final shown = current ?? widget.checklist;
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    final progressItems = shown.progressItems;
    final checkedCount = shown.checkedCount;
    final roots = shown.roots;
    final remainingCount = progressItems.length - checkedCount;

    final progress = shown.getProgress();
    final filter = TextButton.icon(
      key: const ValueKey('pack-unchecked'),
      style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
      icon: Icon(
        _remaining ? Icons.checklist_rounded : Icons.filter_list_rounded,
      ),
      onPressed: () => setState(() {
        _remaining = !_remaining;
        if (_remaining) _collapsed.clear();
      }),
      label: Text(_remaining ? 'Show all items' : 'Show unpacked items'),
    );
    final count = Text(
      '$checkedCount of ${progressItems.length} items checked',
      style: AppType.meta(colorScheme)
          .copyWith(fontFeatures: AppType.tabularFigures),
    );
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: MediaQuery.textScalerOf(context).scale(16) > 19
            ? 78
            : null,
        title: Text(
          isDaypass ? 'Pack checklist' : shown.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(height: 1.1),
        ),
        elevation: 0,
        actions: [
          PopupMenuButton<String>(
            itemBuilder: (context) => [
              const PopupMenuItem(value: 'rename', child: Text('Rename')),
              const PopupMenuItem(value: 'duplicate', child: Text('Duplicate')),
              if (!shown.isPreset && shown.items.isNotEmpty)
                const PopupMenuItem(
                  key: ValueKey('reuse-this-pack'),
                  value: 'reuse',
                  child: Text('Reuse this pack'),
                ),
              const PopupMenuItem(value: 'newGroup', child: Text('New group')),
              const PopupMenuItem(
                value: 'merge',
                child: Text('Merge another pack into this one…'),
              ),
              if (checkedCount > 0)
                const PopupMenuItem(
                  value: 'clearCompleted',
                  child: Text('Clear packed items'),
                ),
              const PopupMenuItem(value: 'reset', child: Text('Uncheck all')),
            ],
            // Every case is explicit and breaks. Dart already inserts an
            // implicit break when a clause ends in a void call, so the missing
            // `break`s were not causing fall-through — but an explicit one keeps
            // a future non-void edit to a clause from silently running the next
            // action.
            onSelected: (value) async {
              switch (value) {
                case 'rename':
                  // AddChecklistScreen persists the change and notifies; there
                  // is nothing to mirror back into the screen.
                  await Navigator.of(context).push<Checklist>(
                    MaterialPageRoute(
                      builder: (_) => AddChecklistScreen(checklist: shown),
                    ),
                  );
                  break;
                case 'duplicate':
                  await context.read<ChecklistProvider>().duplicateChecklist(
                    shown.id,
                  );
                  break;
                case 'reuse':
                  final messenger = ScaffoldMessenger.of(context);
                  final saved = await provider.saveAsPreset(shown.id);
                  if (!context.mounted) return;
                  messenger.showSnackBar(
                    SnackBar(
                      content: Text(
                        saved
                            ? 'Pack saved to presets'
                            : 'Could not save the preset',
                      ),
                    ),
                  );
                  break;
                case 'newGroup':
                  await _showNewGroupDialog(context, provider, shown);
                  break;
                case 'merge':
                  await _showMergePicker(context, provider, shown);
                  break;
                case 'clearCompleted':
                  _showClearPackedConfirmation(context, shown);
                  break;
                case 'reset':
                  _showResetConfirmation(context, shown);
                  break;
              }
            },
          ),
        ],
      ),
      body: Column(
        children: [
          if (isDaypass)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: AppTheme.banner(context),
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Semantics(
                                  header: true,
                                  child: Text(
                                    shown.name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: textTheme.headlineSmall?.copyWith(
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                                if (progressItems.isNotEmpty) ...[
                                  const SizedBox(height: 8),
                                  Text(
                                    remainingCount == 0
                                        ? 'All packed'
                                        : '$remainingCount left to pack',
                                    style: TextStyle(color: Colors.white),
                                  ),
                                  Text(
                                    '$checkedCount of ${progressItems.length} items checked',
                                    style: AppType.meta(colorScheme).copyWith(
                                      color: Colors.white,
                                      fontFeatures: AppType.tabularFigures,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (progressItems.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(left: 12),
                              child: ExcludeSemantics(
                                child: SizedBox.square(
                                  dimension: 50,
                                  child: CircularProgressIndicator(
                                    value: progress,
                                    strokeWidth: 6,
                                    color: const Color(0xffffdc78),
                                    backgroundColor: Colors.white24,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    children: [
                      IconButton(
                        tooltip: 'Create group',
                        icon: const Icon(Icons.create_new_folder_outlined),
                        onPressed: () =>
                            _showNewGroupDialog(context, provider, shown),
                      ),
                      if (progressItems.isNotEmpty) filter,
                    ],
                  ),
                ],
              ),
            )
          else if (progressItems.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      remainingCount == 0
                          ? 'All packed'
                          : '$remainingCount left to pack',
                      style: textTheme.headlineSmall?.copyWith(
                        fontFamily: "serif",
                      ),
                    ),
                  ),
                  count,
                  const SizedBox(height: 10),
                  AppProgressBar(value: progress, minHeight: 3),
                  Row(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: filter,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Create group',
                        icon: const Icon(Icons.create_new_folder_outlined),
                        onPressed: () =>
                            _showNewGroupDialog(context, provider, shown),
                      ),
                    ],
                  ),
                  const Divider(height: 1),
                ],
              ),
            ),
          // Items list
          Expanded(
            child: roots.isEmpty
                ? _emptyState(context, provider, shown, textTheme, colorScheme)
                : _buildList(context, provider, shown, roots),
          ),
        ],
      ),
      bottomNavigationBar: isDaypass
          ? SafeArea(
              top: false,
              minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: FilledButton.icon(
                onPressed: () => _showAddItemDialog(context, shown),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add item'),
              ),
            )
          : null,
      floatingActionButton: isDaypass
          ? null
          : FloatingActionButton(
              shape: const CircleBorder(),
              onPressed: () => _showAddItemDialog(context, shown),
              tooltip: 'Add item',
              child: const Icon(Icons.add_rounded),
            ),
    );
  }

  Widget _emptyState(
    BuildContext context,
    ChecklistProvider provider,
    Checklist shown,
    TextTheme textTheme,
    ColorScheme colorScheme,
  ) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.done_all, size: 64, color: colorScheme.onSurfaceVariant),
          const SizedBox(height: AppSpacing.md),
          Text('No items yet', style: textTheme.titleMedium),
          const SizedBox(height: AppSpacing.sm),
          TextButton.icon(
            key: const ValueKey('empty-new-group'),
            onPressed: () => _showNewGroupDialog(context, provider, shown),
            icon: const Icon(Icons.create_new_folder_outlined),
            label: const Text('New group'),
          ),
        ],
      ),
    );
  }

  /// The one flat reorderable list of VISIBLE rows: each root, followed by its
  /// children when the group is expanded.
  Widget _buildList(
    BuildContext context,
    ChecklistProvider provider,
    Checklist shown,
    List<ChecklistItem> roots,
  ) {
    final rows = <_VisibleRow>[];
    for (final root in roots) {
      final children = root.isGroup
          ? shown.childrenOf(root.id)
          : const <ChecklistItem>[];
      if (_remaining &&
          (children.isEmpty
              ? root.isChecked
              : children.every((c) => c.isChecked))) {
        continue;
      }
      final expanded = !_collapsed.contains(root.id);
      rows.add(
        _VisibleRow(
          item: root,
          isChild: false,
          groupChildren: children,
          groupExpanded: expanded,
        ),
      );
      if (root.isGroup && expanded) {
        for (final child in children) {
          if (!_remaining || !child.isChecked) {
            rows.add(_VisibleRow(item: child, isChild: true));
          }
        }
      }
    }

    if (_remaining && rows.isEmpty) {
      return Center(
        child: TextButton.icon(
          key: const ValueKey('pack-finished'),
          onPressed: () => setState(() => _remaining = false),
          icon: const Icon(Icons.done_all_rounded),
          label: const Text('All packed · Show all items'),
        ),
      );
    }
    return ReorderableListView.builder(
      key: const ValueKey('pack-rows'),
      padding:
          (isDaypass
                  ? AppSpacing.screenPadding
                  : AppSpacing.screenPaddingWithFab)
              .copyWith(top: AppSpacing.xs),
      buildDefaultDragHandles: false,
      itemCount: rows.length,
      onReorderItem: (oldIndex, newIndex) =>
          _onReorder(provider, shown, rows, oldIndex, newIndex),
      itemBuilder: (context, index) {
        final row = rows[index];
        final item = row.item;
        final rootIndex = shown.roots.indexWhere((root) => root.id == item.id);
        return _ItemRow(
          // Stable identity for a row the list is built from: items are added
          // and removed, so an unkeyed child is rebuilt rather than moved.
          key: ValueKey<String>(item.id),
          item: item,
          provider: provider,
          picker: widget.photoPicker,
          rowIndex: _remaining ? -1 : index,
          isChild: row.isChild,
          groupChildren: row.groupChildren,
          groupExpanded: row.groupExpanded,
          onToggleGroup: () => setState(() {
            if (!_collapsed.remove(item.id)) _collapsed.add(item.id);
          }),
          tickTarget: index == 0 ? 'pack.itemTick' : null,
          onRename: () => _showRenameDialog(context, provider, item),
          onAddItem: () => _showAddItemDialog(
            context,
            shown,
            parentId: item.isGroup ? item.id : null,
          ),
          onMoveToGroup: () =>
              _showMoveToGroupDialog(context, provider, shown, item),
          onDelete: () => item.isGroup
              ? _showDeleteGroupConfirmation(context, provider, item)
              : _showDeleteItemConfirmation(context, provider, item),
          onMoveUp: rootIndex > 0
              ? () => _moveRoot(provider, shown, rootIndex, -1)
              : null,
          onMoveDown: rootIndex >= 0 && rootIndex < roots.length - 1
              ? () => _moveRoot(provider, shown, rootIndex, 1)
              : null,
        );
      },
    );
  }

  /// Turns a flat-list reorder into one provider call.
  ///
  /// The dropped row decides its own parent from its neighbours: a child lands
  /// in the group whose children surround the drop point, and a drop between
  /// two roots (or on empty space) promotes it. A group always stays a root.
  void _onReorder(
    ChecklistProvider provider,
    Checklist shown,
    List<_VisibleRow> rows,
    int oldIndex,
    int newIndex,
  ) {
    if (oldIndex < 0 || oldIndex >= rows.length) return;
    // onReorderItem already adjusted newIndex for the removed row.
    if (oldIndex == newIndex) return;

    final moved = rows[oldIndex];
    final remaining = [...rows]..removeAt(oldIndex);
    final insertion = newIndex < 0
        ? 0
        : (newIndex > remaining.length ? remaining.length : newIndex);

    // A group always stays a root, and a row that is already a root stays a
    // root too: "dragging a root reorders roots". A root item is moved under a
    // group from its own Move to group… action, never by dropping it on one.
    if (moved.item.isGroup || moved.item.parentId == null) {
      // Count how many roots sit before the drop point so the row lands where
      // it was released among the root rows.
      var rootIndex = 0;
      for (var i = 0; i < insertion; i++) {
        if (remaining[i].isChild == false) rootIndex++;
      }
      final ids = [
        for (final root in shown.roots)
          if (root.id != moved.item.id) root.id,
      ]..insert(rootIndex, moved.item.id);
      provider.reorderRoots(shown.id, ids);
      return;
    }

    final after = insertion < remaining.length ? remaining[insertion] : null;
    final before = insertion > 0 ? remaining[insertion - 1] : null;

    String? parentId;
    var childIndex = 0;
    if (after != null && after.isChild) {
      parentId = after.item.parentId;
      final siblings = remaining
          .where((row) => row.isChild && row.item.parentId == parentId)
          .toList();
      childIndex = siblings.indexWhere((row) => row.item.id == after.item.id);
      if (childIndex < 0) childIndex = 0;
    } else if (before != null && before.isChild) {
      parentId = before.item.parentId;
      final siblings = remaining
          .where((row) => row.isChild && row.item.parentId == parentId)
          .toList();
      childIndex =
          siblings.indexWhere((row) => row.item.id == before.item.id) + 1;
      if (childIndex < 0) childIndex = 0;
    }
    provider.moveItemTo(moved.item.id, parentId, childIndex);
  }

  void _moveRoot(
    ChecklistProvider provider,
    Checklist shown,
    int index,
    int delta,
  ) {
    final ids = [for (final root in shown.roots) root.id];
    final target = index + delta;
    if (index < 0 || index >= ids.length) return;
    if (target < 0 || target >= ids.length) return;
    final id = ids.removeAt(index);
    ids.insert(target, id);
    provider.reorderRoots(shown.id, ids);
  }

  Future<void> _showAddItemDialog(
    BuildContext context,
    Checklist current, {
    String? parentId,
  }) async {
    final textController = TextEditingController();
    final groups = current.roots.where((root) => root.isGroup).toList();
    var selectedGroup =
        parentId != null && groups.any((group) => group.id == parentId)
        ? parentId
        : null;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Add item'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const ValueKey('add-item-name'),
                controller: textController,
                decoration: const InputDecoration(hintText: 'Enter item name'),
                autofocus: true,
              ),
              if (groups.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.md),
                Row(
                  children: [
                    const Text('Group'),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: DropdownButton<String?>(
                        key: const ValueKey('add-item-group'),
                        isExpanded: true,
                        value: selectedGroup,
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text('No group'),
                          ),
                          for (final group in groups)
                            DropdownMenuItem<String?>(
                              value: group.id,
                              child: Text(
                                group.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (value) =>
                            setDialogState(() => selectedGroup = value),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () {
                final name = textController.text.trim();
                if (name.isNotEmpty) {
                  context.read<ChecklistProvider>().addItemToChecklist(
                    current.id,
                    ChecklistItem(checklistId: current.id, name: name),
                    parentId: selectedGroup,
                  );
                  Navigator.pop(dialogContext);
                }
              },
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
    // Deliberately not disposed here: the dialog route is still animating out
    // and its TextField still listens to the controller. The controller dies
    // with this short-lived dialog (the old add-item dialog did the same).
  }

  Future<void> _showNewGroupDialog(
    BuildContext context,
    ChecklistProvider provider,
    Checklist current,
  ) async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('New group'),
        content: TextField(
          key: const ValueKey('new-group-name'),
          controller: controller,
          decoration: const InputDecoration(hintText: 'Group name'),
          autofocus: true,
          onSubmitted: (value) => Navigator.pop(dialogContext, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    final trimmed = name?.trim() ?? '';
    if (trimmed.isNotEmpty) {
      await provider.addGroup(current.id, trimmed);
    }
  }

  Future<void> _showRenameDialog(
    BuildContext context,
    ChecklistProvider provider,
    ChecklistItem item,
  ) async {
    final controller = TextEditingController(text: item.name);
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(item.isGroup ? 'Rename group' : 'Rename item'),
        content: TextField(
          key: const ValueKey('rename-item-name'),
          controller: controller,
          decoration: const InputDecoration(hintText: 'Name'),
          autofocus: true,
          onSubmitted: (value) => Navigator.pop(dialogContext, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    final trimmed = name?.trim() ?? '';
    if (trimmed.isNotEmpty) {
      await provider.renameChecklistItem(item.id, trimmed);
    }
  }

  Future<void> _showMoveToGroupDialog(
    BuildContext context,
    ChecklistProvider provider,
    Checklist current,
    ChecklistItem item,
  ) async {
    final groups = current.roots.where((root) => root.isGroup).toList();
    final chosen = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Move "${item.name}" to'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                key: const ValueKey('move-to-root'),
                title: const Text('No group (top level)'),
                onTap: () => Navigator.pop(dialogContext, ''),
              ),
              for (final group in groups)
                ListTile(
                  key: ValueKey('move-to-${group.id}'),
                  title: Text(group.name),
                  onTap: () => Navigator.pop(dialogContext, group.id),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (chosen == null) return;
    await provider.moveToGroup(
      item.id,
      parentId: chosen.isEmpty ? null : chosen,
    );
  }

  void _showDeleteItemConfirmation(
    BuildContext context,
    ChecklistProvider provider,
    ChecklistItem item,
  ) {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete item?'),
        content: Text('Are you sure you want to delete "${item.name}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              provider.deleteChecklistItem(item.id);
              Navigator.pop(dialogContext);
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  /// A group is a heading, so deleting it must not take the contents with it.
  /// The provider promotes every child to a root row; the dialog says so, so
  /// the user is not surprised by rows reappearing at the top level.
  void _showDeleteGroupConfirmation(
    BuildContext context,
    ChecklistProvider provider,
    ChecklistItem item,
  ) {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete group?'),
        content: Text(
          'Delete "${item.name}"? Its items will be kept and moved to the '
          'top level.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              provider.deleteChecklistItem(item.id);
              Navigator.pop(dialogContext);
            },
            child: const Text('Delete group'),
          ),
        ],
      ),
    );
  }

  /// Clears every ticked item, which is a delete of as many rows as are
  /// checked and therefore gets the same confirmation the single-item delete
  /// gets. It used to run the moment the menu entry was tapped: the one
  /// destructive action on this screen that had no way back.
  void _showClearPackedConfirmation(BuildContext context, Checklist current) {
    final packed = current.checkedCount;
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Clear packed items?'),
        content: Text(
          'This removes the $packed ticked '
          '${packed == 1 ? 'item' : 'items'} from this checklist. '
          'This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              // The write starts here, inside the button handler, for the same
              // reason as every other delete in this file: it belongs to the
              // zone the tap came from.
              context.read<ChecklistProvider>().clearCompletedItems(current.id);
              Navigator.pop(dialogContext);
            },
            child: const Text('Clear'),
          ),
        ],
      ),
    );
  }

  void _showResetConfirmation(BuildContext context, Checklist current) {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Reset checklist?'),
        content: const Text('This will uncheck all items. Are you sure?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              context.read<ChecklistProvider>().resetChecklist(current.id);
              Navigator.pop(dialogContext);
            },
            child: const Text('Reset'),
          ),
        ],
      ),
    );
  }

  /// Pick a source pack, show what merging would do, then merge on confirm.
  ///
  /// The source is only deleted by the provider AFTER it re-reads the target
  /// and proves every row landed, so a failure leaves the source where it was.
  Future<void> _showMergePicker(
    BuildContext context,
    ChecklistProvider provider,
    Checklist current,
  ) async {
    final sources = provider.regularChecklists
        .where((pack) => pack.id != current.id && !pack.isEverydayEssentials)
        .toList();
    if (sources.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('There is no other pack to merge')),
      );
      return;
    }

    final sourceId = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Merge another pack'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final pack in sources)
                ListTile(
                  key: ValueKey('merge-source-${pack.id}'),
                  title: Text(pack.name),
                  subtitle: Text(
                    '${pack.progressItems.length} '
                    '${pack.progressItems.length == 1 ? 'item' : 'items'}',
                  ),
                  onTap: () => Navigator.pop(dialogContext, pack.id),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (sourceId == null || !context.mounted) return;

    final preview = provider.previewMerge(sourceId, current.id);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          'Merge "${preview.sourceName}" into "${preview.targetName}"?',
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${preview.itemsToAdd} items to add'),
            const SizedBox(height: AppSpacing.xxs),
            Text('${preview.duplicatesSkipped} duplicates skipped'),
            const SizedBox(height: AppSpacing.xxs),
            Text(
              '${preview.groupsMerged} groups merged, '
              '${preview.groupsAdded} groups added',
            ),
            if (preview.sourceWasJourneyPack) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Warning: this pack belongs to a trip. Merging it removes the '
                'trip’s packing list link.',
                style: TextStyle(
                  color: Theme.of(dialogContext).colorScheme.error,
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            key: const ValueKey('merge-confirm'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Merge'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    final result = await provider.mergeChecklists(sourceId, current.id);
    if (!context.mounted) return;
    final message = result.success
        ? 'Merged ${result.itemsAdded} items, '
              'skipped ${result.duplicatesSkipped} duplicates'
        : 'Could not merge: ${result.error ?? 'unknown error'}';
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}

/// One row in the flat reorderable list. Children carry the group they belong
/// to implicitly through [ChecklistItem.parentId].
class _VisibleRow {
  const _VisibleRow({
    required this.item,
    required this.isChild,
    this.groupChildren = const <ChecklistItem>[],
    this.groupExpanded = true,
  });

  final ChecklistItem item;
  final bool isChild;
  final List<ChecklistItem> groupChildren;
  final bool groupExpanded;
}

/// One packing row: a drag handle, the checkbox (tri-state for a group), the
/// name, a child count for a group, a photo thumbnail once there is a photo,
/// and the row's own overflow.
class _ItemRow extends StatefulWidget {
  const _ItemRow({
    super.key,
    required this.item,
    required this.provider,
    required this.picker,
    required this.rowIndex,
    required this.isChild,
    required this.groupChildren,
    required this.groupExpanded,
    required this.onToggleGroup,
    required this.onRename,
    required this.onAddItem,
    required this.onMoveToGroup,
    required this.onDelete,
    required this.onMoveUp,
    required this.onMoveDown,
    this.tickTarget,
  });

  final ChecklistItem item;
  final ChecklistProvider provider;
  final PhotoPicker picker;

  /// Position in the flat visible list, for the drag listener.
  final int rowIndex;

  /// Whether this row is indented under a group.
  final bool isChild;

  /// The group's direct children (empty for a normal item).
  final List<ChecklistItem> groupChildren;

  /// Whether the group's children are on screen.
  final bool groupExpanded;

  final VoidCallback onToggleGroup;
  final VoidCallback onRename;
  final VoidCallback onAddItem;
  final VoidCallback onMoveToGroup;
  final VoidCallback onDelete;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;

  /// The tutorial registry name for this row's checkbox, or null.
  ///
  /// Only the FIRST item is a tour target: a mission teaches one tick, not a
  /// screen where every checkbox is equally spotlighted.
  final String? tickTarget;

  @override
  State<_ItemRow> createState() => _ItemRowState();
}

class _ItemRowState extends State<_ItemRow> {
  /// True while the pick is being copied into the photo folder. Copying a
  /// multi-megabyte photo is not instant, and a tap that appears to do nothing
  /// invites a second tap — and a second copy.
  bool _busy = false;

  static const double _photoSize = 40;

  Future<void> _pick() async {
    final provider = widget.provider;
    final itemId = widget.item.id;
    setState(() => _busy = true);
    try {
      final photo = await capturePhoto(
        context,
        picker: widget.picker,
        store: widget.provider.photos,
        // Recorded only if the app already has a fix. Taking a photo of a
        // charger is not a reason to ask for location permission.
        location: _existingFix(),
      );
      if (photo != null) {
        if (!mounted || !await provider.setItemPhoto(itemId, photo)) {
          await provider.photos.delete(photo);
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The fix the app is already holding, or nothing.
  ///
  /// A checklist screen can be opened without a [LocationProvider] in scope
  /// (a focused widget test, an embedded preview). That is not an error: the
  /// photo simply carries no coordinates.
  ({double? latitude, double? longitude}) _existingFix() {
    try {
      final position = context.read<LocationProvider>().currentPosition;
      return (latitude: position?.latitude, longitude: position?.longitude);
    } on ProviderNotFoundException {
      return (latitude: null, longitude: null);
    }
  }

  Future<void> _openViewer(LocalPhoto photo) async {
    final provider = widget.provider;
    final itemId = widget.item.id;
    final action = await showPhotoViewer(
      context,
      photo: photo,
      photos: provider.photos,
      onCrop: (before, after) =>
          provider.setItemPhoto(itemId, after, expected: before),
    );
    if (!mounted) return;
    switch (action) {
      case PhotoViewerAction.replace:
        await _pick();
      case PhotoViewerAction.delete:
        await widget.provider.setItemPhoto(widget.item.id, null);
      case null:
        break;
    }
  }

  Widget _menuEntry(IconData icon, String label) {
    final tokens = AppTokens.of(context);
    return Row(
      children: [
        Icon(icon, size: 20, color: tokens.textSecondary),
        const SizedBox(width: AppSpacing.sm),
        Text(label),
      ],
    );
  }

  /// The checkbox's value. A group's state is DERIVED from its children: all
  /// ticked reads checked, some ticked reads indeterminate, none ticked reads
  /// unchecked. An empty group is a row of its own, so its stored tick stands.
  bool? get _checkValue {
    if (!widget.item.isGroup) return widget.item.isChecked;
    final children = widget.groupChildren;
    if (children.isEmpty) return widget.item.isChecked;
    final checked = children.where((child) => child.isChecked).length;
    if (checked == 0) return false;
    if (checked == children.length) return true;
    return null;
  }

  String get _childCountLabel {
    final count = widget.groupChildren.length;
    return count == 0 ? 'No items' : '$count ${count == 1 ? 'item' : 'items'}';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);
    final item = widget.item;
    final photo = item.photo;
    final isGroup = item.isGroup;

    final checkbox = Checkbox(
      key: ValueKey('checkbox-${item.id}'),
      shape: isDaypass ? const CircleBorder() : null,
      value: _checkValue,
      tristate: isGroup,
      // The provider persists the toggle and notifies, which rebuilds this
      // screen from the new record. No local write is needed or wanted. A
      // partially checked group (value null) toggles to true, which checks
      // every child; the provider derives the group's own flag from them.
      onChanged: (value) async {
        AppHaptics.toggle();
        await widget.provider.toggleItem(item.id);
        if (!context.mounted) return;
        if (widget.tickTarget != null) {
          TutorialController.maybeOf(context)?.signal('pack.itemTicked');
        }
      },
    );

    final leading = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.rowIndex >= 0)
          ReorderableDragStartListener(
            key: ValueKey('drag-${item.id}'),
            index: widget.rowIndex,
            child: SizedBox(
              width: 28,
              height: 48,
              child: Center(
                child: Icon(
                  Icons.drag_indicator_rounded,
                  size: 18,
                  color: tokens.textSecondary,
                ),
              ),
            ),
          ),
        if (isGroup)
          SizedBox(
            width: 32,
            height: 48,
            child: IconButton(
              key: ValueKey('group-expand-${item.id}'),
              tooltip: widget.groupChildren.isEmpty
                  ? null
                  : (widget.groupExpanded ? 'Collapse group' : 'Expand group'),
              padding: EdgeInsets.zero,
              iconSize: 20,
              onPressed: widget.groupChildren.isEmpty
                  ? null
                  : widget.onToggleGroup,
              icon: Icon(
                widget.groupExpanded
                    ? Icons.expand_less_rounded
                    : Icons.expand_more_rounded,
              ),
            ),
          ),
        if (widget.tickTarget == null)
          checkbox
        else
          TutorialTarget(name: widget.tickTarget!, child: checkbox),
        if (_busy)
          SizedBox(
            key: ValueKey('item-photo-${item.id}'),
            width: _photoSize,
            height: _photoSize,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.xs),
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: colorScheme.primary,
              ),
            ),
          )
        else if (photo != null)
          // The only photo affordance a row shows unasked: the picture
          // itself. Tapping it opens the viewer, which owns replace/delete.
          Padding(
            padding: const EdgeInsets.only(left: AppSpacing.xxs),
            child: PhotoThumbnail(
              key: ValueKey('item-photo-${item.id}'),
              photo: photo,
              photos: widget.provider.photos,
              width: _photoSize,
              height: _photoSize,
              onTap: () => _openViewer(photo),
            ),
          ),
      ],
    );

    return ListTile(
      onTap: isGroup
          ? widget.onToggleGroup
          : () => checkbox.onChanged?.call(!item.isChecked),
      contentPadding: EdgeInsets.only(left: widget.isChild ? 20 : 0),
      tileColor: isGroup
          ? colorScheme.surfaceContainerHigh
          : isDaypass && item.isChecked
          ? colorScheme.primaryContainer.withValues(alpha: .36)
          : null,
      shape: isDaypass
          ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))
          : Border(bottom: BorderSide(color: colorScheme.outlineVariant)),
      leading: leading,
      title: isGroup
          ? Text(
              item.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w600),
            )
          : Row(
              children: [
                if (!isDaypass && widget.rowIndex >= 0)
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: Text(
                      (widget.rowIndex + 1).toString().padLeft(2, '0'),
                      style: TextStyle(
                        fontFamily: 'serif',
                        color: colorScheme.primary,
                      ),
                    ),
                  ),
                Expanded(
                  child: AppCheckableLabel(
                    text: item.name,
                    checked: item.isChecked,
                  ),
                ),
              ],
            ),
      subtitle: isGroup
          ? Text(
              _childCountLabel,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: colorScheme.onSurfaceVariant),
            )
          : null,
      trailing: PopupMenuButton<String>(
        key: ValueKey('item-menu-${item.id}'),
        tooltip: 'Item actions',
        icon: Icon(Icons.more_horiz_rounded, color: tokens.textSecondary),
        itemBuilder: (context) => isGroup
            ? [
                PopupMenuItem<String>(
                  value: 'rename',
                  child: _menuEntry(Icons.edit_outlined, 'Rename'),
                ),
                PopupMenuItem<String>(
                  value: 'add-item',
                  child: _menuEntry(Icons.add_rounded, 'Add item'),
                ),
                if (widget.onMoveUp != null)
                  PopupMenuItem<String>(
                    value: 'move-up',
                    child: _menuEntry(Icons.arrow_upward_rounded, 'Move up'),
                  ),
                if (widget.onMoveDown != null)
                  PopupMenuItem<String>(
                    value: 'move-down',
                    child: _menuEntry(
                      Icons.arrow_downward_rounded,
                      'Move down',
                    ),
                  ),
                PopupMenuItem<String>(
                  value: 'delete-group',
                  child: _menuEntry(
                    Icons.delete_outline_rounded,
                    'Delete group',
                  ),
                ),
              ]
            : [
                PopupMenuItem<String>(
                  value: 'move-to-group',
                  child: _menuEntry(
                    Icons.drive_file_move_outline,
                    'Move to group…',
                  ),
                ),
                if (photo == null)
                  PopupMenuItem<String>(
                    value: 'add-photo',
                    child: _menuEntry(Icons.add_a_photo_outlined, 'Add photo'),
                  )
                else ...[
                  PopupMenuItem<String>(
                    value: 'view-photo',
                    child: _menuEntry(Icons.photo_outlined, 'View photo'),
                  ),
                  PopupMenuItem<String>(
                    value: 'replace-photo',
                    child: _menuEntry(
                      Icons.add_a_photo_outlined,
                      'Replace photo',
                    ),
                  ),
                ],
                PopupMenuItem<String>(
                  value: 'delete',
                  child: _menuEntry(Icons.delete_outline_rounded, 'Delete'),
                ),
              ],
        onSelected: (value) async {
          switch (value) {
            case 'rename':
              widget.onRename();
              break;
            case 'add-item':
              widget.onAddItem();
              break;
            case 'move-up':
              widget.onMoveUp?.call();
              break;
            case 'move-down':
              widget.onMoveDown?.call();
              break;
            case 'delete-group':
              widget.onDelete();
              break;
            case 'move-to-group':
              widget.onMoveToGroup();
              break;
            case 'add-photo':
            case 'replace-photo':
              await _pick();
              break;
            case 'view-photo':
              if (photo != null) await _openViewer(photo);
              break;
            case 'delete':
              widget.onDelete();
              break;
          }
        },
      ),
    );
  }
}
