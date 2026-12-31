import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/island.dart';
import '../../models/island_timing.dart';
import '../../providers/settings_provider.dart';
import '../../widgets/imported_theme_preview.dart';
import '../../utils/civil_calendar.dart';
import '../../widgets/app_snack_bar.dart';
import '../../widgets/civil_picker.dart';
import '../overview/festival_art.dart';
import '../overview/festival_calendar.dart';
import '../overview/fieldbook_cover.dart';
import '../overview_screen.dart';

class IslandStudio extends StatefulWidget {
  const IslandStudio({super.key});
  @override
  State<IslandStudio> createState() => _StudioState();
}

class _StudioState extends State<IslandStudio> {
  String filter = '';
  bool expanded = false;

  Future<void> importFile({IslandSchedule? existing, int? index}) async {
    try {
      DesignFile? file = existing?.file;
      if (file == null) {
        final result = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['json'],
        );
        if (result == null) return;
        final f = result.files.single;
        if (f.size > 2097152) throw const FormatException();
        final bytes =
            f.bytes ??
            await File(f.path!)
                .openRead(0)
                .expand((b) => b)
                .take(2097153)
                .toList();
        if (bytes.length > 2097152) throw const FormatException();
        file = DesignFile.parse(utf8.decode(bytes));
      }
      if (!mounted) return;
      final prefs = context.read<SettingsProvider>();
      final design = file;
      final timing = design.timing;
      var start = existing?.start ?? timing?.start ?? dayOnly(DateTime.now());
      var cal = existing?.calendar ?? timing?.calendar ?? CivilCalendar.display;
      var repeat = existing?.repeat ?? (timing != null ? 'file' : 'yearly');
      var variant = 0;
      final accepted = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, rebuild) {
            return AlertDialog(
              scrollable: true,
              title: Text(design.name),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (design.theme) ...[
                    ImportedThemePreview(design),
                    const Text('Choose a built-in theme to switch back.'),
                  ] else ...[
                    _ScenePreview(
                      design.scenes[variant],
                      key: ValueKey(variant),
                    ),
                    if (design.timeSlots.length > 1 &&
                        !(repeat == 'file' &&
                            timing != null &&
                            timing.dates.values.any((d) => d.scene != null)))
                      Text('From ${minuteLabel(design.scenes[variant].from)}'),
                    if (design.scenes.length > 1)
                      TextButton(
                        onPressed: () => rebuild(
                          () => variant = (variant + 1) % design.scenes.length,
                        ),
                        child: Text(
                          'Scene ${variant + 1} of ${design.scenes.length}  →',
                        ),
                      ),
                    if (timing != null)
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Use schedule from file'),
                        subtitle: Text(timing.summary),
                        value: repeat == 'file',
                        onChanged: (v) =>
                            rebuild(() => repeat = v ? 'file' : 'yearly'),
                      ),
                    if (repeat == 'file' && timing != null) ...[
                      if (timing.dates.isNotEmpty)
                        ExpansionTile(
                          title: const Text('Dates and times'),
                          tilePadding: EdgeInsets.zero,
                          children: [
                            SizedBox(
                              width: double.maxFinite,
                              height: timing.dates.length == 1 ? 100 : 184,
                              child: ListView.builder(
                                itemCount: timing.dates.length,
                                itemBuilder: (_, i) {
                                  final day = timing.orderedDays[i];
                                  final entry = timing.dates[day]!;
                                  return ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    title: Text(timing.calendar.format(day)),
                                    subtitle: Text(
                                      [
                                        timing.describe(entry),
                                        if (entry.scene != null)
                                          'Scene ${entry.scene}',
                                      ].join(' · '),
                                    ),
                                    onTap: () => rebuild(() {
                                      final at = DateTime(
                                        day.year,
                                        day.month,
                                        day.day,
                                        entry.from ~/ 60,
                                        entry.from % 60,
                                      );
                                      final drawing = IslandSchedule(
                                        design,
                                        timing.start,
                                        timing.calendar,
                                        'file',
                                        true,
                                      ).on(at);
                                      if (drawing != null) {
                                        variant = design.scenes.indexOf(
                                          drawing,
                                        );
                                      }
                                    }),
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      const Text(
                        'Times follow your phone. On overlapping days, tap the arrows on Overview to choose an island.',
                      ),
                    ] else ...[
                      DropdownButton<String>(
                        isExpanded: true,
                        value: repeat,
                        items: const [
                          DropdownMenuItem(value: 'once', child: Text('Once')),
                          DropdownMenuItem(
                            value: 'yearly',
                            child: Text('Every year'),
                          ),
                          DropdownMenuItem(
                            value: 'daily',
                            child: Text('Everyday backdrop'),
                          ),
                        ],
                        onChanged: (v) => rebuild(() => repeat = v!),
                      ),
                      DropdownButton<CivilCalendar>(
                        isExpanded: true,
                        value: cal,
                        items: [
                          for (final c in CivilCalendar.values)
                            DropdownMenuItem(value: c, child: Text(c.label)),
                        ],
                        onChanged: (v) => rebuild(() => cal = v!),
                      ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.calendar_today_outlined),
                        label: Text(cal.format(start)),
                        onPressed: () async {
                          final d = await pickCivilDate(
                            context: ctx,
                            calendar: cal,
                            initialDate: start,
                            firstDate: DateTime(2000),
                            lastDate: DateTime(2100, 12, 31),
                          );
                          if (d != null && ctx.mounted) {
                            rebuild(() => start = d);
                          }
                        },
                      ),
                      Text(
                        design.timeSlots.length > 1
                            ? 'Switches with local time. Scenes with matching times rotate on each repeat.'
                            : switch (repeat) {
                                'once' => 'Only the scene shown above will appear on this date.',
                                'daily' => 'Starts on this date. Holidays take priority. Scenes rotate daily.',
                                _ => 'Repeats in the selected calendar. Scenes rotate each year.',
                              },
                      ),
                    ],
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(design.theme ? 'Apply theme' : 'Save island'),
                ),
              ],
            );
          },
        ),
      );
      if (!mounted || accepted != true) return;
      if (design.theme) {
        await prefs.customTheme(design);
      } else {
        var chosen = design;
        if (repeat == 'once' &&
            design.scenes.length > 1 &&
            design.timeSlots.length == 1) {
          final json = jsonDecode(design.json);
          json['scenes'] = [json['scenes'][variant]];
          json.remove('metadata');
          chosen = DesignFile.parse(jsonEncode(json));
        }
        await prefs.saveIsland(
          IslandSchedule(
            chosen,
            repeat == "file" ? timing!.start : start,
            repeat == "file" ? timing!.calendar : cal,
            repeat,
            existing?.enabled ?? true,
          ),
          replace: index,
        );
      }
    } on FormatException catch (e) {
      if (mounted) {
        AppSnackBar.show(
          context,
          e.message.isNotEmpty && e.source == null ? e.message : 'Check the JSON structure and colours. Files can be up to 2 MB.',
        );
      }
    } on StateError catch (e) {
      if (mounted) {
        AppSnackBar.show(
          context,
          e.message == 'Design storage full'
              ? 'Island library is full. Remove an island before importing another.'
              : 'Could not save this design.',
        );
      }
    } catch (_) {
      if (mounted) {
        AppSnackBar.show(
          context,
          'Couldn’t import this file. Use the TBRN Carry JSON format, up to 2 MB.',
        );
      }
    }
  }

  void _showCelebration(Occasion selected, SettingsProvider settings) {
    FocusScope.of(context).unfocus();
    bool? previewB;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => ListenableBuilder(
        listenable: settings,
        builder: (_, _) => StatefulBuilder(
          builder: (ctx, refresh) {
            final option = settings.choice(selected);
            final second = previewB ?? settings.artB(selected, DateTime.now());
            final type = Theme.of(ctx).textTheme;
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 36),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(selected.label, style: type.headlineSmall),
                  const SizedBox(height: 12),
                  OverviewMonthCard(
                    key: ValueKey((selected, second)),
                    today: selected.example,
                    income: 0,
                    expenses: 0,
                    net: 0,
                    also: '',
                    currency: '',
                    preview: true,
                    hideMoney: true,
                    onCalendar: () {},
                    checkIn: const SizedBox.shrink(),
                    occasion: selected,
                    second: second,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    second ? selected.second : selected.first,
                    style: type.titleMedium,
                  ),
                  Text(
                    'Preview date · ${settings.shown(selected) ? option.label : "Hidden"}',
                    style: type.bodySmall,
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final v in IslandChoice.values)
                        ChoiceChip(
                          label: Text(v.label),
                          selected: option == v,
                          onSelected: (_) {
                            settings.pickScene(selected, v);
                            refresh(() => previewB = null);
                          },
                        ),
                      if (option == IslandChoice.rotate)
                        IconButton(
                          tooltip: 'Preview other scene',
                          icon: const Icon(Icons.swap_horiz_rounded),
                          onPressed: () => refresh(() => previewB = !second),
                        ),
                    ],
                  ),

                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Show on Overview and home screen'),
                    value: settings.shown(selected),
                    onChanged: (v) => settings.showScene(selected, v),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _backdrop(
    BuildContext context,
    SettingsProvider settings,
    String id,
    String name,
    Widget picture,
  ) {
    final selected = settings.activeBackdrop(DateTime.now()) == id;
    final c = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? c.primaryContainer : c.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => settings.chooseBackdrop(id),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 64,
                child: ColoredBox(color: c.primaryContainer, child: picture),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 9,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: MediaQuery.textScalerOf(context).scale(36),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          name,
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(
                                color: selected
                                    ? c.onPrimaryContainer
                                    : c.onSurface,
                              ),
                        ),
                      ),
                      if (selected) ...[
                        const SizedBox(width: 4),
                        Icon(
                          Icons.check_circle,
                          size: 19,
                          color: c.onPrimaryContainer,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> copy(bool theme) async {
    await Clipboard.setData(
      ClipboardData(text: theme ? themePrompt : islandPrompt),
    );
    if (mounted) {
      AppSnackBar.show(context, 'Prompt copied. Add your idea at the end.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final type = Theme.of(context).textTheme;
    final now = DateTime.now();

    final events = Occasion.values
        .where((e) => e.label.toLowerCase().contains(filter))
        .toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Overview islands'),
        actions: [
          IconButton(
            tooltip: 'Import design',
            icon: const Icon(Icons.file_open_outlined),
            onPressed: () => importFile(),
          ),
        ],
      ),
      body: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 36),
        itemCount: expanded ? events.length + 1 : 1,
        itemBuilder: (context, i) {
          if (i == 0) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Everyday scenery', style: type.titleLarge),
                const SizedBox(height: 6),
                Text(
                  'Choose one view or change it daily. Scheduled scenes and celebrations take priority.',
                  style: type.bodyMedium,
                ),
                const SizedBox(height: 12),
                LayoutBuilder(
                  builder: (context, box) {
                    final scheme = Theme.of(context).colorScheme;
                    final columns =
                        (box.maxWidth /
                                (MediaQuery.textScalerOf(context).scale(145) +
                                    8))
                            .floor()
                            .clamp(1, 4);
                    final width = (box.maxWidth - (columns - 1) * 10) / columns;
                    return Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (final e in SettingsProvider.backdrops.entries)
                          SizedBox(
                            width: width,
                            child: _backdrop(
                              context,
                              settings,
                              e.key,
                              e.value,
                              e.key == 'rotate'
                                  ? Center(
                                      child: Icon(
                                        Icons.shuffle_rounded,
                                        size: 32,
                                        color: scheme.onPrimaryContainer,
                                      ),
                                    )
                                  : CustomPaint(
                                      painter: PassPainter(
                                        scheme.primaryContainer,
                                        FieldbookCover.silhouette(scheme),
                                        scheme.tertiary,
                                        scenery: e.key,
                                        hour: now.hour,
                                      ),
                                    ),
                            ),
                          ),
                        for (final item in {
                          for (final a in settings.customIslands)
                            if (a.enabled) a.file.fingerprint: a,
                        }.values)
                          SizedBox(
                            width: width,
                            child: _backdrop(
                              context,
                              settings,
                              item.file.fingerprint,
                              'Use ${item.file.name}',
                              _SceneImage(item.file.scenes.first),
                            ),
                          ),
                      ],
                    );
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Remember scenery by theme'),
                  subtitle: Text(
                    settings.byTheme
                        ? 'Choosing for ${settings.themeName}'
                        : 'Use one choice across themes',
                  ),
                  value: settings.byTheme,
                  onChanged: settings.useThemeScenery,
                ),
                const Divider(),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  shape: const Border(),
                  collapsedShape: const Border(),
                  title: const Text('Create your own'),
                  leading: const Icon(Icons.draw_outlined),
                  children: [
                    const Text(
                      'Copy a prompt and add your idea. Ask for a JSON file, then import it to check the motion, colours and dates before saving.',
                    ),
                    Wrap(
                      children: [
                        TextButton.icon(
                          onPressed: () => copy(false),
                          icon: const Icon(Icons.copy, size: 17),
                          label: const Text('Island prompt'),
                        ),
                        TextButton.icon(
                          onPressed: () => copy(true),
                          icon: const Icon(Icons.copy, size: 17),
                          label: const Text('Theme prompt'),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: () => importFile(),
                          icon: const Icon(Icons.file_open_outlined),
                          label: const Text('Import design'),
                        ),
                      ],
                    ),
                  ],
                ),
                if (settings.themeFile case final file?)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(file.name),
                    subtitle: const Text('Imported theme'),
                    trailing: TextButton(
                      onPressed: () => settings.customTheme(null),
                      child: const Text('Reset'),
                    ),
                  ),
                if (settings.customIslands.isNotEmpty)
                  Text('Schedules and library', style: type.titleMedium),
                for (final (i, item) in settings.customIslands.indexed)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: SizedBox(
                      width: 66,
                      child: _SceneImage(item.file.scenes.first),
                    ),
                    title: Text(item.file.name),
                    subtitle: Text(
                      !item.enabled
                          ? 'Hidden'
                          : item.timing?.summary ??
                                '${item.calendar.format(item.start)} · ${item.repeat}',
                    ),
                    onTap: () => importFile(existing: item, index: i),
                    trailing: PopupMenuButton<String>(
                      onSelected: (v) async {
                        if (v == 'toggle') {
                          await settings.saveIsland(
                            item.toggle(!item.enabled),
                            replace: i,
                          );
                          return;
                        }
                        final yes = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: Text('Remove ${item.file.name}?'),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx),
                                child: const Text('Cancel'),
                              ),
                              FilledButton(
                                onPressed: () => Navigator.pop(ctx, true),
                                child: const Text('Remove'),
                              ),
                            ],
                          ),
                        );
                        if (yes == true) {
                          await settings.saveIsland(null, replace: i);
                        }
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: 'toggle',
                          child: Text(item.enabled ? 'Hide' : 'Show'),
                        ),
                        const PopupMenuItem(
                          value: 'remove',
                          child: Text('Remove'),
                        ),
                      ],
                    ),
                  ),
                const Divider(height: 1),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.celebration_outlined),
                  title: const Text('Celebrations'),
                  trailing: Icon(
                    expanded ? Icons.expand_less : Icons.expand_more,
                  ),
                  onTap: () => setState(() {
                    expanded = !expanded;
                    filter = '';
                  }),
                ),
                if (expanded) ...[
                  const Text(
                    'Tap a scene to preview it. Uncheck it to hide it on Overview and your home screen.',
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Find a celebration',
                    ),
                    onChanged: (v) =>
                        setState(() => filter = v.trim().toLowerCase()),
                  ),
                  if (events.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(20),
                      child: Text('No celebrations found.'),
                    ),
                ],
              ],
            );
          }
          final event = events[i - 1];
          final b = settings.artB(event, now);
          final scheme = Theme.of(context).colorScheme;
          final sky = FieldbookCover.paper(scheme, event, b);
          return ListTile(
            key: ValueKey('island-${event.name}'),
            contentPadding: EdgeInsets.zero,

            leading: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: ColoredBox(
                color: sky,
                child: CustomPaint(
                  size: const Size(78, 34),
                  painter: stillArt(event, b, sky, scheme.onSurface),
                ),
              ),
            ),
            title: Text(event.label),
            subtitle: Text(
              settings.choice(event) == IslandChoice.rotate
                  ? 'Alternates yearly'
                  : b
                  ? event.second
                  : event.first,
            ),
            trailing: Checkbox(
              value: settings.shown(event),
              semanticLabel: 'Show ${event.label}',
              onChanged: (v) => settings.showScene(event, v!),
            ),
            onTap: () => _showCelebration(event, settings),
          );
        },
      ),
    );
  }
}

class _SceneImage extends StatelessWidget {
  const _SceneImage(this.scene);
  final IslandScene scene;
  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: 3.6,
    child: ColoredBox(
      color: scene.skyFor(Theme.of(context).colorScheme),
      child: CustomPaint(
        painter: IslandPainter(scene, Theme.of(context).colorScheme),
      ),
    ),
  );
}

class _ScenePreview extends StatefulWidget {
  const _ScenePreview(this.scene, {super.key});
  final IslandScene scene;
  @override
  State<_ScenePreview> createState() => _ScenePreviewState();
}

class _ScenePreviewState extends State<_ScenePreview>
    with SingleTickerProviderStateMixin {
  bool? dark;
  late final clock = AnimationController(
    vsync: this,
    duration: widget.scene.animationDuration,
    value: widget.scene.poster,
  );
  bool? reduced;
  void play() => clock.repeat(reverse: widget.scene.motion != null);
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disabled = MediaQuery.disableAnimationsOf(context);
    if (disabled != reduced) {
      reduced = disabled;
      if (disabled) {
        clock.stop();
      } else if (widget.scene.animationDuration != null) {
        play();
      }
    }
  }

  @override
  void dispose() {
    clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final prefs = context.read<SettingsProvider>();
    final night = dark ?? Theme.of(context).brightness == Brightness.dark;
    final scheme = prefs.islandScheme(
      (night ? prefs.darkTheme : prefs.lightTheme).colorScheme,
    );
    final scene = widget.scene;
    final sky = scene.skyFor(scheme);
    final base =
        scene.footerFor(scheme) ??
        (night
            ? scheme.surfaceContainerLowest
            : Color.alphaBlend(
                scheme.primary.withValues(alpha: .32),
                scheme.onSurface,
              ));
    final fg = base.computeLuminance() > .179 ? Colors.black : Colors.white;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: ColoredBox(
            color: sky,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 2),
                  child: DefaultTextStyle(
                    style: Theme.of(context).textTheme.labelMedium!.copyWith(
                      color: FieldbookCover.lettering(
                        scheme,
                        null,
                        false,
                        scene,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const Expanded(child: Text('Monday 28')),
                            Icon(
                              Icons.local_fire_department_rounded,
                              color: FieldbookCover.lettering(
                                scheme,
                                null,
                                false,
                                scene,
                              ),
                              size: 16,
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        const Text('This month’s net'),
                        const Align(
                          alignment: Alignment.centerLeft,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              'Rs. 53,990.00',
                              style: TextStyle(
                                fontSize: 21,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                AspectRatio(
                  aspectRatio: 3.6,
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: IslandPainter(scene, scheme, clock),
                    ),
                  ),
                ),
                ColoredBox(
                  color: base,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: DefaultTextStyle(
                      style: Theme.of(context).textTheme.labelMedium!
                          .copyWith(color: fg),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          for (final (icon, text) in const [
                            (Icons.north_east_rounded, 'Spent'),
                            (Icons.south_west_rounded, 'Income'),
                          ])
                            Flexible(
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(icon, color: fg, size: 15),
                                  const SizedBox(width: 4),
                                  Flexible(child: Text(text)),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Row(
          children: [
            if (scene.animationDuration != null) ...[
              IconButton(
                tooltip: clock.isAnimating ? 'Pause preview' : 'Play preview',
                onPressed: () => setState(() {
                  if (clock.isAnimating) {
                    clock.stop();
                  } else {
                    play();
                  }
                }),
                icon: Icon(
                  clock.isAnimating
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                ),
              ),
              Expanded(
                child: AnimatedBuilder(
                  animation: clock,
                  builder: (_, _) => Semantics(
                    label: 'Preview timeline',
                    child: Slider(
                      value: clock.value,
                      onChanged: (value) => setState(() {
                        clock.value = value;
                      }),
                      semanticFormatterCallback: (v) => '${(v * 100).round()}%',
                    ),
                  ),
                ),
              ),
            ] else
              const Spacer(),
            IconButton(
              tooltip: night ? 'Preview light mode' : 'Preview dark mode',
              onPressed: () => setState(() => dark = !night),
              icon: Icon(
                night ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
