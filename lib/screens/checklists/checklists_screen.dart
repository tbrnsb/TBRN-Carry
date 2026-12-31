import '../../widgets/tab_add_button.dart';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:daily_companion/services/app_haptics.dart';
import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/screens/checklists/checklist_detail_screen.dart';
import 'package:daily_companion/screens/checklists/add_checklist_screen.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/theme/design_roles.dart';
import 'package:daily_companion/tutorial/tutorial_controller.dart';
import 'package:daily_companion/tutorial/tutorial_target.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/widgets/widgets.dart';

class ChecklistsScreen extends StatefulWidget {
  const ChecklistsScreen({super.key});

  @override
  State<ChecklistsScreen> createState() => _ChecklistsScreenState();
}

class _ChecklistsScreenState extends State<ChecklistsScreen> {
  /// Whether the finished packs are showing under their `Done (n)` header.
  ///
  /// Collapsed by default: a finished pack is a record, not work, and seven
  /// cards of which three are done pushed the unfinished ones down the page.
  bool _doneExpanded = false;
  String _doneSort = "recent";
  bool _packingItem = false;

  Future<void> _packItem(ChecklistProvider provider, ChecklistItem item) async {
    if (_packingItem) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _packingItem = true);
    AppHaptics.toggle();
    try {
      await provider.toggleItem(item.id);
      if (!item.isChecked &&
          !provider.regularChecklists.any(
            (pack) =>
                pack.items.any((row) => row.id == item.id && row.isChecked),
          ) &&
          mounted) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Could not pack this item. Try again.')),
        );
      }
    } finally {
      if (mounted) setState(() => _packingItem = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Selected, not watched: this is ONE bool off the provider, and watching
    // the whole thing rebuilt the app bar and the Consumer below on every
    // checklist change in the app. The Consumer does its own watching for the
    // body; this only has to know when the list crosses the empty/not-empty
    // line, which is the same answer the empty state is built from.
    final isEmpty = context.select<ChecklistProvider, bool>(
      (p) => !p.regularChecklists.any((pack) => !pack.isEverydayEssentials),
    );

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 72,
        title: AppType.tabTitle(context, 'Pack'),
        actions: const [AppGearButton()],
      ),
      body: Consumer3<ChecklistProvider, LocationProvider, JourneyProvider>(
        builder:
            (context, checklistProvider, locationProvider, journeyProvider, _) {
              if (checklistProvider.isLoading) {
                return const Center(child: CircularProgressIndicator());
              }

              final roles = DesignRoles.of(context);

              // From the REGULAR lists, not the raw ones: a preset is a
              // template for journeys, and a template attached to the place
              // you happen to be standing in is not a packing reminder.
              final locationLinkedChecklists = checklistProvider
                  .regularChecklists
                  .where(
                    (c) =>
                        c.linkedLocationId != null &&
                        c.linkedLocationId ==
                            locationProvider.currentLocationId,
                  )
                  .toList();

              // No local `isEmpty`: the build-level one above reads the
              // same expression, and a second copy shadowed it — two answers
              // to one question, kept in step only by luck.

              return ListView(
                // Clears the FAB; see AppSpacing.screenPaddingWithFab.
                padding: AppSpacing.screenPaddingWithFab,
                children: [
                  if (checklistProvider.everydayEssentials case final daily?)
                    _buildEverydayEssentialsCard(context, daily)
                  else
                    Material(
                      color: Theme.of(context).colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(18),
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        contentPadding: const EdgeInsets.all(14),
                        leading: const _Pocket(),
                        title: Text(
                          'Everyday Essentials',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Theme.of(context)
                                .colorScheme
                                .onPrimaryContainer,
                          ),
                        ),
                        subtitle: Text(
                          'Keys, wallet, phone and more',
                          style: TextStyle(
                            color: Theme.of(context)
                                .colorScheme
                                .onPrimaryContainer,
                          ),
                        ),
                        trailing: Icon(
                          Icons.add_rounded,
                          color: Theme.of(context)
                              .colorScheme
                              .onPrimaryContainer,
                        ),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                const AddChecklistScreen(everyday: true),
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(height: 16),
                  if (isEmpty)
                    // THREE GHOST ROWS, not a centred icon: an empty pack is
                    // a list-shaped hole, so it shows the shape it will take —
                    // empty checkboxes waiting to be ticked.
                    AppEmptyState(
                      title: 'Make a list for your next trip.',
                      actionLabel: 'New pack',
                      actionTarget: 'pack.emptyAdd',
                      onAction: () => _openNewPack(context),
                      ghostRows: const [
                        _GhostPackRow(label: 'Boots'),
                        _GhostPackRow(label: 'Charger'),
                        _GhostPackRow(label: 'Passport'),
                      ],
                    )
                  else
                    ..._buildChecklistCards(context, checklistProvider),
                  if (checklistProvider.presets.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.sm),
                    _SectionLabel(label: 'Presets', color: roles.sub),
                    const SizedBox(height: AppSpacing.xs),
                    ..._buildPresetRows(context, checklistProvider),
                  ],
                  const SizedBox(height: AppSpacing.md),
                  if (locationLinkedChecklists.isNotEmpty)
                    _buildLocationReminderCard(
                      context,
                      locationLinkedChecklists,
                    ),
                ],
              );
            },
      ),
      // Hidden while the list is empty. The empty state already offers
      // "New pack" in the middle of the screen, and a FAB saying the same
      // thing underneath it gave the user two buttons doing one job on the same
      // screen. The empty state's action is the one call to action; the FAB
      // returns once there is something to add to. One action, one label.
      floatingActionButton: isEmpty
          ? null
          : TabAddButton(
              label: 'New pack',
              onPressed: () {
                AppHaptics.tap();
                _openNewPack(context);
              },
            ),
    );
  }

  /// The one way into a new pack, shared by the empty state and the FAB.
  ///
  /// Both controls name the same action and push the same screen; a second
  /// copy of the route is how one of them drifts.
  void _openNewPack(BuildContext context) {
    TutorialController.maybeOf(context)?.signal('pack.formOpened');
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const AddChecklistScreen()));
  }

  Widget _buildLocationReminderCard(
    BuildContext context,
    List<Checklist> linkedChecklists,
  ) {
    final title = linkedChecklists.length > 1
        ? 'Ready for this location'
        : 'Ready for this stop';

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: ContextCard(
        icon: Icons.location_on_rounded,
        title: 'Geofence reminder: $title',
        color: Theme.of(context).colorScheme.primaryContainer,
        onColor: Theme.of(context).colorScheme.onPrimaryContainer,
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: linkedChecklists
              .map(
                (checklist) => GestureDetector(
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) =>
                            ChecklistDetailScreen(checklist: checklist),
                      ),
                    );
                  },
                  child: Chip(
                    avatar: const Icon(Icons.checklist_rounded, size: 16),
                    label: Text(checklist.name),
                    backgroundColor: Theme.of(context).colorScheme.surface
                        .withValues(alpha: 0.6),
                    side: BorderSide.none,
                  ),
                ),
              )
              .toList(),
        ),
      ),
    );
  }

  Widget _buildEverydayEssentialsCard(
    BuildContext context,
    Checklist checklist,
  ) {
    final checked = checklist.checkedCount;
    final total = checklist.progressItems.length;
    return AppSurface(
      tier: AppSurfaceTier.raised,
      padding: EdgeInsets.zero,
      child: ListTile(
        // The primary token rather than a raw amber, so the star belongs to
        // the active palette and keeps its 4.5:1 on the light page too.
        leading: const _Pocket(),
        title: Text(
          'Everyday Essentials',
          style: Theme.of(context).textTheme.titleSmall
              ?.copyWith(fontWeight: FontWeight.w600),
        ),
        subtitle: Text('$checked/$total items ready'),
        trailing: SizedBox(
          width: 40,
          height: 40,
          child: CircularProgressIndicator(
            value: checklist.items.isEmpty ? 0 : checklist.getProgress(),
            strokeWidth: 5,
            backgroundColor: Theme.of(context)
                .colorScheme
                .surfaceContainerHighest,
          ),
        ),
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => ChecklistDetailScreen(checklist: checklist),
            ),
          );
        },
      ),
    );
  }

  List<Widget> _buildChecklistCards(
    BuildContext context,
    ChecklistProvider provider,
  ) {
    final packs = provider.regularChecklists
        .where((c) => !c.isEverydayEssentials)
        .toList();
    // A pack is DONE when it has packable rows and every one is ticked. Counted
    // from progressItems, so a group heading with children does not make a
    // finished pack look unfinished. An empty pack is still unfinished, not
    // complete: "0/0" is the start of a list, and folding it under Done would
    // hide a pack that was never packed.
    bool isDone(Checklist checklist) =>
        checklist.progressItems.isNotEmpty &&
        checklist.progressItems.every((item) => item.isChecked);
    final unfinished = packs.where((c) => !isDone(c)).toList();
    final done = packs.where(isDone).toList()
      ..sort(
        (a, b) => switch (_doneSort) {
          'name' => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          'size' => b.progressItems.length.compareTo(a.progressItems.length),
          _ => b.updatedAt.compareTo(a.updatedAt),
        },
      );
    final firstPackWithItems = unfinished.indexWhere(
      (pack) => pack.progressItems.isNotEmpty,
    );

    Widget card(
      Checklist checklist, {
      bool isFirstUnfinished = false,
      bool featured = false,
    }) {
      void open({bool unpacked = false}) {
        if (isFirstUnfinished) {
          TutorialController.maybeOf(context)?.signal('pack.opened');
        }
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => ChecklistDetailScreen(
              checklist: checklist,
              initiallyUnpacked: unpacked,
            ),
          ),
        );
      }

      final packed = Padding(
        // Stable identity: a new checklist lands at the top of this list
        // and every row underneath shifts, so an unkeyed child is rebuilt
        // from scratch instead of moved.
        key: ValueKey<String>(checklist.id),
        padding: const EdgeInsets.only(bottom: AppSpacing.xs),
        child: _PackCard(
          checklist: checklist,
          featured: featured,
          onOpen: open,
          onOpenRemaining: () => open(unpacked: true),
          onPackItem: _packingItem ? null : (item) => _packItem(provider, item),
          onEdit: () {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => AddChecklistScreen(checklist: checklist),
              ),
            );
          },
          onDelete: () => _showDeleteConfirmation(context, provider, checklist),
          onSaveAsPreset: () => _saveAsPreset(context, provider, checklist),
        ),
      );
      return isFirstUnfinished
          ? TutorialTarget(name: 'pack.card', child: packed)
          : packed;
    }

    final featuredIndex = firstPackWithItems < 0 ? 0 : firstPackWithItems;
    final roles = DesignRoles.of(context);

    return [
      _SectionLabel(label: 'Your packs', color: roles.text),
      const SizedBox(height: AppSpacing.xs),
      if (unfinished.isNotEmpty)
        card(
          unfinished[featuredIndex],
          isFirstUnfinished: true,
          featured: true,
        ),
      if (unfinished.length > 1) ...[
        const SizedBox(height: AppSpacing.md),
        for (final (index, pack) in unfinished.indexed)
          if (index != featuredIndex) card(pack),
      ],
      if (done.isNotEmpty) ...[
        if (unfinished.isNotEmpty) const SizedBox(height: AppSpacing.sm),
        _DoneHeader(
          count: done.length,
          expanded: _doneExpanded,
          onTap: () => setState(() => _doneExpanded = !_doneExpanded),
        ),
        if (_doneExpanded) ...[
          const SizedBox(height: AppSpacing.sm),
          if (done.length > 1)
            Wrap(
              spacing: 6,
              children: [
                for (final e in const {
                  'recent': 'Recent',
                  'name': 'A–Z',
                  'size': 'Most items',
                }.entries)
                  ChoiceChip(
                    label: Text(e.value),
                    selected: e.key == _doneSort,
                    onSelected: (_) => setState(() => _doneSort = e.key),
                  ),
              ],
            ),
          for (var i = 0; i < done.length; i++) ...[
            if (i > 0) const SizedBox(height: AppSpacing.sm),
            card(done[i]),
          ],
        ],
      ],
    ];
  }

  /// Saves a pack as a preset and says whether it worked.
  ///
  /// `saveAsPreset` answers a `Future<bool>` because a copy whose items failed
  /// to land is not a saved template. Discarding that answer left the menu
  /// closing on a silent success and a silent failure alike; the snackbar is
  /// the only report the user gets, so it has to state both outcomes.
  Future<void> _saveAsPreset(
    BuildContext context,
    ChecklistProvider provider,
    Checklist checklist,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final saved = await provider.saveAsPreset(checklist.id);
    if (!mounted) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(saved ? 'Preset saved' : 'Could not save the preset'),
      ),
    );
  }

  List<Widget> _buildPresetRows(
    BuildContext context,
    ChecklistProvider provider,
  ) {
    final roles = DesignRoles.of(context);

    return provider.presets.map((preset) {
      // Counted from progressItems: a preset's group heading is not an item to
      // pack, so "3 items" must not become "4" because it was organised.
      final itemCount = preset.progressItems.length;
      return ConstrainedBox(
        key: ValueKey<String>(preset.id),
        constraints: const BoxConstraints(minHeight: 64),
        child: InkWell(
          onTap: () {
            // The place to USE a preset is the journey sheet, which is
            // where the packing list is being built. Opening the editor
            // from here would let ticks on a template's items drift, and a
            // template with ticked items is a confusing thing to start a
            // trip from.
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  '"${preset.name}" is available when you start a journey',
                ),
              ),
            );
          },
          child: Row(
            children: [
              // A template is a shape, not a pack: the second surface with
              // the pack tile's 40dp control radius.
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: roles.surface2,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.playlist_add_check_rounded,
                  size: 20,
                  color: roles.text,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      preset.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Bricolage',
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        fontVariations: const [FontVariation('wght', 600)],
                        color: roles.text,
                      ),
                    ),
                    Text(
                      '$itemCount ${itemCount == 1 ? 'item' : 'items'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Bricolage',
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        fontVariations: const [FontVariation('wght', 500)],
                        color: roles.sub,
                      ),
                    ),
                  ],
                ),
              ),
              // A 48dp target for the overflow, with an 18dp mark: the row is
              // 64 high, so the touch area fits without adding a line.
              SizedBox(
                width: 48,
                height: 48,
                child: PopupMenuButton<String>(
                  tooltip: 'More options',
                  padding: EdgeInsets.zero,
                  color: roles.surface,
                  onSelected: (value) {
                    if (value == 'edit') {
                      Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => AddChecklistScreen(checklist: preset),
                        ),
                      );
                    }
                    if (value == 'delete') {
                      _showDeleteConfirmation(context, provider, preset);
                    }
                  },
                  itemBuilder: (context) => const [
                    PopupMenuItem(value: 'edit', child: Text('Edit preset')),
                    PopupMenuItem(value: 'delete', child: Text('Delete')),
                  ],
                  child: Icon(
                    Icons.more_vert_rounded,
                    size: 18,
                    color: roles.sub,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }).toList();
  }

  void _showDeleteConfirmation(
    BuildContext context,
    ChecklistProvider provider,
    Checklist checklist,
  ) {
    showDialog(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        // The noun follows the thing: "Delete preset?" reads correctly from
        // the preset section, where the row is not a checklist to the user.
        title: Text(
          checklist.isPreset ? 'Delete preset?' : 'Delete checklist?',
        ),
        content: Text(
          'Are you sure you want to delete "${checklist.name}"? This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              provider.deleteChecklist(checklist.id);
              Navigator.pop(context);
            },
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }
}

/// The next unfinished pack has a direct entry to its unpacked items.
class _PackCard extends StatelessWidget {
  const _PackCard({
    required this.checklist,
    required this.featured,
    required this.onOpen,
    required this.onOpenRemaining,
    required this.onPackItem,
    required this.onEdit,
    required this.onDelete,
    required this.onSaveAsPreset,
  });

  final Checklist checklist;
  final bool featured;
  final VoidCallback onOpen;
  final VoidCallback onOpenRemaining;
  final ValueChanged<ChecklistItem>? onPackItem;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onSaveAsPreset;

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);
    final tokens = AppTokens.of(context);

    final journey = checklist.journeyId == null
        ? null
        : context.read<JourneyProvider>().getJourneyById(checklist.journeyId!);
    final place = checklist.linkedLocationId == null
        ? null
        : context.read<LocationProvider>().getLocationById(
            checklist.linkedLocationId!,
          );

    // ONE second line: when the pack belongs to. A linked trip contributes its
    // DATE (`Nov 16`), which is the fact that tells four packs all named "Pack
    // for Riverside" apart; the trip title was already in the pack's own name
    // and repeating it as `For Riverside` cost a line to say nothing. A pack
    // with no trip falls back to its place or its description. Never a third
    // line.
    final linkName = place?.name;
    final repeatsTitle =
        linkName != null &&
        linkName.trim().toLowerCase() == checklist.name.trim().toLowerCase();
    // An auto-created pack describes itself as "Packing list for <trip>" —
    // the third copy of the same title on one card. The PREFIX is the marker,
    // not the linked trip's current title: a trip renamed after the pack was
    // made (or a pack whose link is gone) kept the old sentence, and matching
    // the whole string exactly let it through. A description the user typed
    // is not dropped.
    final isAutoDescription = checklist.description
        .trim()
        .toLowerCase()
        .startsWith('packing list for ');
    final description = isAutoDescription ? '' : checklist.description;
    final secondLine = journey != null
        ? AppFormat.dayMonth(journey.startTime)
        : repeatsTitle
        ? (description.isNotEmpty ? description : null)
        : place != null
        ? place.name
        : description.isNotEmpty
        ? description
        : null;

    final checked = checklist.checkedCount;
    final total = checklist.progressItems.length;
    final remaining = total - checked;
    final count = total == 0 ? 'No items yet' : '$checked/$total packed';
    final scheme = Theme.of(context).colorScheme;
    final ink = featured ? roles.onPrimary : roles.text;
    final headerMeta = AppType.meta(scheme)
        .copyWith(color: featured ? roles.onPrimary : roles.sub);
    final nextItems = featured
        ? checklist.roots
              .expand((item) {
                final children = checklist.childrenOf(item.id);
                return children.isEmpty ? [item] : children;
              })
              .where((item) => !item.isChecked)
              .take(2)
        : const <ChecklistItem>[];

    return AppCard(
      color: featured ? roles.surface : Colors.transparent,
      borderColor: featured ? roles.line : Colors.transparent,
      radius: featured ? tokens.cardRadius : 0,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: featured ? roles.primary : Colors.transparent,
            child: InkWell(
              onTap: onOpen,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  featured ? 16 : 0,
                  featured ? 12 : 0,
                  featured ? 8 : 0,
                  featured ? 16 : 12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            checklist.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppType.screenTitleOf(context).copyWith(
                              color: ink,
                              fontSize: featured ? 28 : 18,
                              letterSpacing: featured ? -.7 : 0,
                              height: 1.1,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 48,
                          height: 48,
                          child: PopupMenuButton<String>(
                            tooltip: 'More options',
                            padding: EdgeInsets.zero,
                            color: roles.surface,
                            icon: Icon(Icons.more_horiz_rounded, color: ink),
                            onSelected: (value) {
                              if (value == 'edit') onEdit();
                              if (value == 'delete') onDelete();
                              if (value == 'preset') onSaveAsPreset();
                            },
                            itemBuilder: (context) => const [
                              PopupMenuItem(value: 'edit', child: Text('Edit')),
                              PopupMenuItem(
                                value: 'delete',
                                child: Text('Delete'),
                              ),
                              PopupMenuItem(
                                value: 'preset',
                                child: Text('Save as preset'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (remaining > 0 || total == 0)
                      AppProgressBar(
                        key: ValueKey<String>('pack-progress-${checklist.id}'),
                        value: checklist.getProgress(),
                        minHeight: featured ? 4 : 3,
                        color: featured ? roles.onPrimary : roles.primary,
                        trackColor: featured
                            ? roles.onPrimary.withValues(alpha: .30)
                            : roles.surface2,
                      ),
                    const SizedBox(height: AppSpacing.xs),
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xxs,
                      children: [
                        Text(
                          count,
                          key: ValueKey<String>('pack-count-${checklist.id}'),
                          maxLines: 1,
                          style: headerMeta,
                        ),
                        if (secondLine != null)
                          Text(
                            secondLine,
                            key: ValueKey<String>('pack-link-${checklist.id}'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: headerMeta,
                          ),
                        if (!featured && remaining > 0)
                          Text(
                            '$remaining left to pack',
                            style: AppType.label(scheme),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (featured) ...[
            for (final item in nextItems) ...[
              CheckboxListTile(
                key: ValueKey<String>('pack-quick-item-${item.id}'),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                value: item.isChecked,
                onChanged: onPackItem == null ? null : (_) => onPackItem!(item),
                title: Text(
                  item.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: item.parentId == null
                    ? null
                    : Text(
                        checklist.items
                                .where((row) => row.id == item.parentId)
                                .firstOrNull
                                ?.name ??
                            '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
              ),
              Divider(height: 1, indent: 16, endIndent: 16, color: roles.line),
            ],
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                children: [
                  FilledButton(
                    key: ValueKey<String>('pack-open-${checklist.id}'),
                    style: FilledButton.styleFrom(
                      backgroundColor: scheme.primaryContainer,
                      foregroundColor: scheme.onPrimaryContainer,
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: onOpen,
                    child: const Text('Open pack'),
                  ),
                  if (remaining > 0)
                    TextButton.icon(
                      key: ValueKey<String>('pack-remaining-${checklist.id}'),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: onOpenRemaining,
                      iconAlignment: IconAlignment.end,
                      icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                      label: Text('$remaining left to pack'),
                    ),
                ],
              ),
            ),
          ] else
            Divider(height: 1, color: roles.line),
        ],
      ),
    );
  }
}

/// The pack list's quiet section label (13sp, secondary ink).
class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: AppType.label(Theme.of(context).colorScheme)
          .copyWith(color: color, fontWeight: FontWeight.w700),
    );
  }
}

/// The finished packs' collapsed row: 48dp, hairline above, chevron at right.
class _DoneHeader extends StatelessWidget {
  const _DoneHeader({
    required this.count,
    required this.expanded,
    required this.onTap,
  });

  final int count;
  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);

    return Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: roles.line)),
      ),
      child: InkWell(
        key: const ValueKey('pack-done-header'),
        onTap: onTap,
        child: SizedBox(
          height: 48,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Done ($count)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Bricolage',
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                    fontVariations: const [FontVariation('wght', 500)],
                    color: roles.text,
                  ),
                ),
              ),
              Icon(
                expanded
                    ? Icons.expand_less_rounded
                    : Icons.expand_more_rounded,
                size: 20,
                color: roles.sub,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What a pack looks like before there is one: an empty checkbox and a thing
/// you would put in it.
///
/// Drawn at the same weight as a real item row so the shape reads as the list
/// it will become; [AppEmptyState] dims the whole group, so it can never be
/// mistaken for a record.
class _GhostPackRow extends StatelessWidget {
  const _GhostPackRow({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final scheme = Theme.of(context).colorScheme;

    return Row(
      children: [
        Icon(
          Icons.check_box_outline_blank_rounded,
          size: 20,
          color: tokens.textSecondary,
        ),
        const SizedBox(width: AppSpacing.xs),
        Expanded(child: Text(label, style: AppType.body(scheme))),
      ],
    );
  }
}

class _Pocket extends StatelessWidget {
  const _Pocket();
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return SizedBox(
      width: 54,
      height: 48,
      child: Stack(
        alignment: Alignment.bottomCenter,
        children: [
          Positioned(
            top: 1,
            left: 0,
            child: Transform.rotate(
              angle: -.34,
              child: Icon(
                Icons.key_rounded,
                color: c.onPrimaryContainer,
                size: 28,
              ),
            ),
          ),
          Positioned(
            top: 2,
            right: 3,
            child: Transform.rotate(
              angle: .2,
              child: Icon(
                Icons.phone_android_rounded,
                color: c.onPrimaryContainer,
                size: 29,
              ),
            ),
          ),
          Container(
            width: 50,
            height: 27,
            decoration: BoxDecoration(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(3),
                bottom: Radius.circular(10),
              ),
              color: c.primary,
            ),
            child: Icon(Icons.more_horiz, color: c.onPrimary),
          ),
        ],
      ),
    );
  }
}
