part of 'widgets_screen.dart';

class _WidgetEditor extends StatefulWidget {
  const _WidgetEditor({
    required this.card,
    required this.snapshot,
    required this.style,
  });
  final LauncherCard card;
  final HomeWidgetSnapshot? snapshot;
  final WidgetStyle style;
  @override
  State<_WidgetEditor> createState() => _WidgetEditorState();
}

class _WidgetEditorState extends State<_WidgetEditor> {
  late AppPalette? palette = widget.style.palette;
  late DesignFile? imported = widget.style.imported;
  late bool illustrated = widget.style.illustrated;
  late bool hidden = widget.style.hidden;
  late WidgetCorners corners = widget.style.corners;
  WidgetMiniatureSize size = WidgetMiniatureSize.fourByTwo;
  bool saving = false;
  String? error;
  WidgetStyle get style => WidgetStyle(
    palette: palette,
    imported: imported,
    corners: corners,
    hidden: hidden,
    illustrated: illustrated,
  );
  Future<void> save(bool pin) async {
    if (saving) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await context.read<SettingsProvider?>()?.setWidgetStyle(
        widget.card,
        style,
      );
      if (!mounted) return;
      if (pin && !await WidgetPinning.request(widget.card.provider)) {
        if (!mounted) return;
        setState(
          () => error =
              'Style saved. Long-press your home screen, open Widgets and choose ${widget.card.label} under TBRN Carry.',
        );
        return;
      }
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) setState(() => error = 'Couldn’t finish. Try again.');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider?>();
    final global = settings?.hideWidgetAmounts ?? false;
    final hide = global || hidden;
    final app = Theme.of(context);
    final theme = style.forCard(app, widget.card);
    final card = widget.card;
    final commutes = context.watch<CommuteProvider?>();

    final ledger = context.watch<TransactionProvider?>();
    final schedules = context.watch<ScheduleProvider?>();
    final cell = ((MediaQuery.sizeOf(context).width - 48) / size.columns).clamp(
      66.0,
      80.0,
    );
    final preview = _launcherPreview(
      card: card,
      size: size,
      cell: cell,
      style: style,
      hide: hide,
      snapshot: widget.snapshot,
      settings: settings,
      ledger: ledger,
      commutes: commutes,
      schedules: schedules,
    );
    Widget heading(String label) => Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 8),
      child: Text(label, style: app.textTheme.titleMedium),
    );
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(card.label, style: app.textTheme.headlineSmall),
                ),
                IconButton(
                  tooltip: 'Close',
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 8),
                    Center(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Theme(data: theme, child: preview),
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<WidgetMiniatureSize>(
                      decoration: const InputDecoration(
                        labelText: 'Preview size',
                      ),
                      initialValue: size,
                      items: [
                        for (final s in WidgetMiniatureSize.values)
                          DropdownMenuItem(value: s, child: Text(s.label)),
                      ],
                      onChanged: (s) => setState(() => size = s ?? size),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Resize on your home screen. All copies of this widget share the same style.',
                      style: app.textTheme.bodySmall,
                    ),
                    ListTile(
                      key: const ValueKey('widget-theme'),
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        backgroundColor: theme.colorScheme.primary,
                        child: Icon(
                          Icons.palette_outlined,
                          color: theme.colorScheme.onPrimary,
                        ),
                      ),
                      title: const Text('Theme'),
                      subtitle: Text(
                        imported?.name ?? palette?.label ?? 'Follow app',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () async {
                        final files =
                            settings?.themeFiles ?? const <DesignFile>[];
                        final next = await showModalBottomSheet<int>(
                          context: context,
                          useSafeArea: true,
                          isScrollControlled: true,
                          builder: (context) => SafeArea(
                            child: FractionallySizedBox(
                              heightFactor: .75,
                              child: ListView(
                                padding: const EdgeInsets.all(18),
                                children: [
                                  Text(
                                    'Widget theme',
                                    style: app.textTheme.headlineSmall,
                                  ),
                                  const SizedBox(height: 12),
                                  for (final (index, file) in files.indexed)
                                    ListTile(
                                      selected: imported == file,
                                      leading: CircleAvatar(
                                        backgroundColor:
                                            app.brightness == Brightness.light
                                            ? file.light
                                            : file.dark,
                                      ),
                                      title: Text(file.name),
                                      trailing: imported == file
                                          ? const Icon(Icons.check_rounded)
                                          : null,
                                      onTap: () => Navigator.pop(
                                        context,
                                        AppPalette.values.length + index,
                                      ),
                                    ),
                                  for (final p in [null, ...AppPalette.values])
                                    ListTile(
                                      key: ValueKey('theme-${p?.name}'),
                                      selected:
                                          imported == null && palette == p,
                                      leading: CircleAvatar(
                                        backgroundColor: WidgetStyle(palette: p)
                                            .theme(app)
                                            .colorScheme
                                            .primary,
                                      ),
                                      title: Text(p?.label ?? 'Follow app'),
                                      trailing: imported == null && palette == p
                                          ? const Icon(Icons.check_rounded)
                                          : null,
                                      onTap: () => Navigator.pop(
                                        context,
                                        p?.index ?? -1,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        );
                        if (mounted && next != null) {
                          setState(() {
                            imported = next >= AppPalette.values.length
                                ? files[next - AppPalette.values.length]
                                : null;
                            palette = next < 0 || imported != null
                                ? null
                                : AppPalette.values[next];
                          });
                        }
                      },
                    ),
                    heading('Corners'),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final c in WidgetCorners.values)
                          ChoiceChip(
                            label: Text(c.label),
                            side: BorderSide(
                              color: corners == c
                                  ? app.colorScheme.primary
                                  : Colors.transparent,
                              width: 1.5,
                            ),
                            selected: corners == c,
                            onSelected: (_) => setState(() => corners = c),
                          ),
                      ],
                    ),
                    if (const {
                      LauncherCard.money,
                      LauncherCard.graph,
                      LauncherCard.nudge,
                    }.contains(widget.card))
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Illustrated style'),
                        subtitle: Text(illustrated ? 'Illustrated' : 'Classic'),
                        value: illustrated,
                        onChanged: (v) => setState(() => illustrated = v),
                      ),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        card == LauncherCard.commute ||
                                card == LauncherCard.journey
                            ? 'Hide locations and amounts'
                            : card == LauncherCard.overview
                            ? 'Hide money'
                            : 'Hide amounts',
                      ),
                      subtitle: global
                          ? const Text('Hidden for all widgets')
                          : card == LauncherCard.overview
                          ? const Text('Keep just the date and scenery')
                          : null,
                      value: hide,
                      onChanged: global
                          ? null
                          : (v) => setState(() => hidden = v),
                    ),
                    if (card == LauncherCard.budget ||
                        card == LauncherCard.commute)
                      TextButton(
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => const WidgetSizesScreen(),
                          ),
                        ),
                        child: Text(
                          card == LauncherCard.budget
                              ? 'Budget settings in All sizes'
                              : 'Commute settings in All sizes',
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (error != null)
              Text(
                error!,
                semanticsLabel: error,
                style: app.textTheme.bodyMedium,
              ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: saving ? null : () => save(false),
                    child: const Text('Save style'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: saving ? null : () => save(true),
                    child: const Text('Save and add'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

Widget _launcherPreview({
  required LauncherCard card,
  required WidgetMiniatureSize size,
  required double cell,
  required WidgetStyle style,
  required bool hide,
  HomeWidgetSnapshot? snapshot,
  SettingsProvider? settings,
  TransactionProvider? ledger,
  CommuteProvider? commutes,
  ScheduleProvider? schedules,
}) {
  final route = commutes?.widgetRoute;
  return switch (card) {
    LauncherCard.budget => PlanningWidgetPreview.budget(
      size: size,
      cell: cell,
      hidden: hide,
      radius: style.corners.radius,
      plan: ledger == null
          ? const {}
          : planningWidget(
              money: ledger.money(),
              schedules: schedules?.schedules ?? const [],
              now: DateTime.now(),
              hidden: hide,
              pinned: settings?.pinnedBudget,
            ),
    ),
    LauncherCard.commute => PlanningWidgetPreview.commute(
      size: size,
      cell: cell,
      hidden: hide,
      radius: style.corners.radius,
      route: route,
      prediction: hide || route == null
          ? null
          : commutes?.predictionFor(route.id, DateTime.now()),
    ),
    _ => WidgetMiniature(
      kind: WidgetMiniatureKind.values.byName(card.name),
      size: size,
      cell: cell,
      snapshot: snapshot,
      radius: style.corners.radius,
      illustrated: style.illustrated,
      previewStyle: style,
      state: hide ? WidgetPreviewState.private : WidgetPreviewState.normal,
    ),
  };
}
