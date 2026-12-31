import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/index.dart';
import '../../models/place_card.dart';
import '../../providers/location_provider.dart';
import '../../providers/settings_provider.dart';
import '../../tutorial/practice_mode.dart';
import '../../theme/app_theme.dart';
import 'place_card_surface.dart';

Future<void> editPlaceCard(BuildContext context, Location place) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 600),
      builder: (_) => FutureBuilder<List<PlaceCardDesign>>(
        future: PlaceCardDesign.bundled,
        builder: (_, snapshot) =>
            _PlaceCardEditor(place, snapshot.data ?? const []),
      ),
    );

Future<Location?> choosePlaceCard(BuildContext context, Location place) =>
    showModalBottomSheet<Location>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 600),
      builder: (_) => FutureBuilder<List<PlaceCardDesign>>(
        future: PlaceCardDesign.bundled,
        builder: (_, snapshot) =>
            _PlaceCardEditor(place, snapshot.data ?? const [], draftOnly: true),
      ),
    );

class _PlaceCardEditor extends StatefulWidget {
  const _PlaceCardEditor(this.place, this.builtIns, {this.draftOnly = false});
  final bool draftOnly;
  final List<PlaceCardDesign> builtIns;
  final Location place;

  @override
  State<_PlaceCardEditor> createState() => _EditorState();
}

class _EditorState extends State<_PlaceCardEditor> {
  late String selected = widget.place.artwork;
  late String tint = widget.place.color ?? '';
  late bool mirror = widget.place.mirrorArtwork;
  late double strength = widget.place.artStrength;
  PlaceCardDesign? draft;
  String? iconOverride;
  String? error;
  bool busy = false;
  final scroll = ScrollController();

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void select(String key, PlaceCardDesign? design) {
    setState(() {
      error = null;
      selected = key;
      if (design != null && strength == .16) strength = .26;
      if (design != null &&
          (design.paper != null || design.nightPaper != null)) {
        tint = 'original';
      } else if (tint == 'original') {
        tint = '';
      }
    });
  }

  Future<void> _import() async {
    final card = await showModalBottomSheet<PlaceCardDesign>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _ImportCard(),
    );
    if (!mounted || card == null) return;
    final existing = context.read<SettingsProvider>().placeCard(card.id);
    final builtIn = widget.builtIns.any((d) => d.id == card.id);
    draft = existing == null && !builtIn ? card : null;
    select(card.id, card);
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  Future<void> _save() async {
    if (busy) return;
    final places = context.read<LocationProvider>();
    final settings = context.read<SettingsProvider>();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (draft case final design? when design.id == selected) {
        if (PracticeMode.active) {
          throw const FormatException(
            'Finish practice to save imported cards.',
          );
        }
        await settings.addPlaceCard(design);
      }
      if (!mounted) return;
      final latest = widget.draftOnly
          ? widget.place
          : places.getLocationById(widget.place.id);
      if (latest == null) {
        throw const FormatException('This place no longer exists.');
      }
      final changed = latest.copyWith(
        icon: iconOverride,
        artwork: selected,
        color: tint,
        mirrorArtwork: mirror,
        artStrength: strength,
      );
      if (widget.draftOnly) {
        Navigator.pop(context, changed);
        return;
      }
      await places.updateLocation(changed);
      final saved = places.getLocationById(latest.id);
      if (saved?.icon != changed.icon ||
          saved?.artwork != selected ||
          saved?.color != tint ||
          saved?.mirrorArtwork != mirror ||
          saved?.artStrength != strength) {
        throw StateError('Update failed');
      }
      if (mounted) Navigator.pop(context);
    } on FormatException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) setState(() => error = 'Couldn’t save the card. Try again.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _remove(PlaceCardDesign design) async {
    final places = context.read<LocationProvider>();
    final settings = context.read<SettingsProvider>();
    if ([
      ...places.locations,
      ...places.archivedLocations,
    ].any((p) => p.artwork == design.id)) {
      setState(
        () => error = 'Change the design on places using this card before removing it. Check archived places too.',
      );
      return;
    }
    final remove = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove ${design.name}?'),
        content: const Text('You can import it again from the original JSON.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (remove != true || !mounted) return;
    try {
      await settings.removePlaceCard(design.id);
      if (mounted && selected == design.id) select('contours', null);
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Couldn’t remove the card. Try again.');
      }
    }
  }

  Future<void> _pickIcon() async {
    final active = iconOverride ?? widget.place.icon ?? PlaceIcons.defaultKey;
    final choice = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 600),
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final colors = theme.colorScheme;
        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Place icon', style: theme.textTheme.titleLarge),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  alignment: WrapAlignment.center,
                  children: [
                    for (final e in PlaceIcons.catalogue.entries)
                      IconButton(
                        isSelected: active == e.key,
                        style: IconButton.styleFrom(
                          minimumSize: const Size.square(48),
                          backgroundColor: active == e.key
                              ? colors.primary
                              : null,
                          foregroundColor: active == e.key
                              ? colors.onPrimary
                              : colors.onSurface,
                        ),
                        tooltip: e.key.replaceAll('_', ' '),
                        icon: Icon(e.value),
                        onPressed: () => Navigator.pop(ctx, e.key),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
    if (mounted && choice != null) setState(() => iconOverride = choice);
  }

  Widget _preview(Color paper, Color ink, PlaceCardDesign? custom) {
    final place = widget.place;
    final large = MediaQuery.textScalerOf(context).scale(14) > 18;
    final type = Theme.of(context).textTheme;
    return PlaceCardSurface(
      key: const ValueKey('place-card-preview'),
      paper: paper,
      ink: ink,
      artwork: selected,
      custom: custom,
      mirror: mirror,
      strength: strength,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    place.name,
                    maxLines: large ? null : 2,
                    overflow: large ? TextOverflow.clip : TextOverflow.ellipsis,
                    style: (large ? type.titleLarge : type.headlineMedium)
                        ?.copyWith(color: ink),
                  ),
                ),
                IconButton.outlined(
                  onPressed: busy ? null : _pickIcon,
                  tooltip: 'Change place icon',
                  style: IconButton.styleFrom(
                    side: BorderSide(color: ink.withValues(alpha: .5)),
                    minimumSize: const Size.square(58),
                  ),
                  icon: Icon(
                    PlaceIcons.resolve(iconOverride ?? place.icon),
                    color: ink,
                  ),
                ),
              ],
            ),
            Divider(color: ink.withValues(alpha: .35), height: 24),
            Text(
              '${place.latitude.toStringAsFixed(4)}, ${place.longitude.toStringAsFixed(4)}',
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: ink),
            ),
            const SizedBox(height: 4),
            Text(
              '${place.radiusMeters.toStringAsFixed(0)} m radius',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: ink),
            ),
            if (place.description.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                place.description,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: ink),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _tile(
    String key,
    String name,
    PlaceCardDesign? design,
    Color paper,
    Color ink,
    bool large,
  ) {
    final active = key == selected;
    if (active && design != null) {
      (paper, ink) = placeCardColors(
        Theme.of(context).colorScheme,
        tint,
        design,
      );
    }
    final c = Theme.of(context).colorScheme;
    return Semantics(
      selected: active,
      button: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => select(key, design),
          borderRadius: BorderRadius.circular(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Stack(
                alignment: Alignment.center,
                children: [
                  PlaceCardSurface(
                    paper: paper,
                    ink: ink,
                    custom: design,
                    small: true,
                    artwork: key,
                    strength: .32,
                    mirror: mirror,
                    child: const SizedBox(width: double.infinity, height: 56),
                  ),
                  if (active)
                    Positioned(
                      top: 5,
                      right: 5,
                      child: CircleAvatar(
                        radius: 10,
                        backgroundColor: ink,
                        child: Icon(
                          Icons.check_rounded,
                          size: 16,
                          color: paper,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                name,
                textAlign: TextAlign.center,
                style:
                    (large
                            ? Theme.of(context).textTheme.labelSmall
                            : Theme.of(context).textTheme.labelMedium)
                        ?.copyWith(
                          color: active ? c.primary : c.onSurface,
                          fontWeight: active
                              ? FontWeight.w800
                              : FontWeight.w500,
                        ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final cards = [
      if (draft != null && settings.placeCard(draft!.id) == null) draft!,
      for (final d in settings.placeCards)
        if (!widget.builtIns.any((b) => b.id == d.id)) d,
    ];
    final custom = widget.builtIns
        .followedBy(cards)
        .where((d) => d.id == selected)
        .firstOrNull;
    final c = Theme.of(context).colorScheme;
    final type = Theme.of(context).textTheme;
    final (paper, ink) = placeCardColors(c, tint, custom);
    final large = MediaQuery.textScalerOf(context).scale(14) > 18;
    final preview = _preview(paper, ink, custom);
    final fixedPreview = MediaQuery.sizeOf(context).height > 700 && !large;
    final slider = Slider(
      min: .06,
      max: .32,
      value: strength,
      semanticFormatterCallback: (s) => '${(s * 100).round()} percent',
      onChanged: (value) => setState(() => strength = value),
    );

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!fixedPreview) preview,
        const SizedBox(height: 14),
        Row(
          children: [
            Text('Colour', style: type.titleMedium),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                tint == 'original'
                    ? 'From file'
                    : placePapers[tint] ?? 'Follow theme',
                textAlign: TextAlign.end,
                style: type.labelLarge?.copyWith(color: c.onSurfaceVariant),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final choice in {
                if (custom != null &&
                    (custom.paper != null || custom.nightPaper != null))
                  'original': 'From file',
                ...placePapers,
              }.entries)
                _colour(choice.key, choice.value, c, custom),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Text('Pattern', style: type.titleMedium),
            if (selected == 'plain' || large)
              const Spacer()
            else
              Expanded(
                child: Semantics(
                  label: 'Pattern strength',
                  child: Tooltip(message: 'Pattern strength', child: slider),
                ),
              ),
            IconButton(
              isSelected: mirror,
              tooltip: 'Flip pattern',
              onPressed: selected == 'plain'
                  ? null
                  : () => setState(() => mirror = !mirror),
              icon: const Icon(Icons.flip_rounded),
              selectedIcon: const Icon(Icons.flip_rounded),
              style: IconButton.styleFrom(
                backgroundColor: mirror ? c.primaryContainer : null,
                foregroundColor: mirror ? c.onPrimaryContainer : null,
              ),
            ),
          ],
        ),
        if (selected != 'plain' && large) ...[
          Text('Pattern strength', style: type.titleSmall),
          slider,
        ],
        if (cards.isNotEmpty) ...[
          for (final d in cards)
            Semantics(
              selected: selected == d.id,
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: large
                    ? null
                    : SizedBox(
                        width: 78,
                        height: 48,
                        child: PlaceCardSurface(
                          paper: placeCardColors(c, 'original', d).$1,
                          ink: placeCardColors(c, 'original', d).$2,
                          artwork: d.id,
                          custom: d,
                          mirror: false,
                          strength: .32,
                          small: true,
                          child: const SizedBox.expand(),
                        ),
                      ),
                title: Text(d.name),
                subtitle: Text(
                  d == draft ? 'Preview · save to keep' : 'Imported',
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (selected == d.id)
                      Icon(Icons.check_circle_rounded, color: c.primary),
                    if (d != draft && !PracticeMode.active)
                      IconButton(
                        tooltip: 'Remove ${d.name}',
                        onPressed: busy ? null : () => _remove(d),
                        icon: const Icon(Icons.delete_outline_rounded),
                      ),
                  ],
                ),
                onTap: () => select(d.id, d),
              ),
            ),
          const SizedBox(height: 8),
        ],
        LayoutBuilder(
          builder: (_, box) {
            final count = large || box.maxWidth < 300
                ? 2
                : box.maxWidth < 370
                ? 3
                : 4;
            final cell = (box.maxWidth - 10 * (count - 1)) / count;
            return Wrap(
              spacing: 10,
              runSpacing: 12,
              children: [
                for (final d in widget.builtIns)
                  SizedBox(
                    width: cell,
                    child: _tile(
                      d.id,
                      d.name,
                      d,
                      placeCardColors(c, 'original', d).$1,
                      placeCardColors(c, 'original', d).$2,
                      large,
                    ),
                  ),
                for (final e in placePatterns.entries)
                  SizedBox(
                    width: cell,
                    child: _tile(e.key, e.value, null, paper, ink, large),
                  ),
                if (!PracticeMode.active)
                  SizedBox(
                    width: count == 3 ? cell : box.maxWidth,
                    child: TextButton(
                      onPressed: busy ? null : _import,
                      style: TextButton.styleFrom(
                        minimumSize: Size(0, count == 3 ? 76 : 52),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 6,
                        ),
                        backgroundColor: c.surfaceContainerHighest,
                        foregroundColor: c.onSurface,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Flex(
                        mainAxisSize: MainAxisSize.min,
                        direction: count == 3 ? Axis.vertical : Axis.horizontal,
                        children: [
                          const Icon(Icons.draw_outlined, size: 20),
                          const SizedBox(width: 8, height: 4),
                          if (count == 3)
                            Text(
                              'Create or import',
                              style: type.labelMedium,
                              textAlign: TextAlign.center,
                            )
                          else
                            const Flexible(
                              child: Text(
                                'Create or import a card',
                                textAlign: TextAlign.center,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
      ],
    );
    return SafeArea(
      top: false,
      child: FractionallySizedBox(
        heightFactor: .94,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: Text('Place card', style: type.titleLarge)),
                  if (!PracticeMode.active)
                    IconButton(
                      tooltip: 'Import card',
                      onPressed: busy ? null : _import,
                      icon: const Icon(Icons.file_open_outlined),
                    ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: busy ? null : () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              if (fixedPreview) preview,
              Expanded(
                child: SingleChildScrollView(
                  controller: scroll,
                  child: AbsorbPointer(absorbing: busy, child: body),
                ),
              ),
              if (error != null)
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * .14,
                  ),
                  child: SingleChildScrollView(
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        error!,
                        style: type.bodyMedium?.copyWith(color: c.error),
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 12),
                child: FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
                  onPressed: busy ? null : _save,
                  child: Text(busy ? 'Saving…' : 'Save design'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _colour(
    String code,
    String name,
    ColorScheme c,
    PlaceCardDesign? design,
  ) {
    final (bg, fg) = placeCardColors(c, code, design);
    final active = code == tint;
    return Semantics(
      selected: active,
      child: Tooltip(
        message: name,
        child: InkResponse(
          onTap: () => setState(() => tint = code),
          child: SizedBox.square(
            dimension: 48,
            child: Center(
              child: AnimatedContainer(
                duration: AppMotion.enabled(context)
                    ? AppMotion.fast
                    : Duration.zero,
                curve: Curves.easeOutCubic,
                width: active ? 44 : 36,
                height: active ? 44 : 36,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: bg,
                  border: Border.all(color: c.outlineVariant),
                ),
                child: Icon(
                  active
                      ? Icons.check_rounded
                      : code.isEmpty
                      ? Icons.brightness_auto_outlined
                      : code == 'original'
                      ? Icons.file_open_outlined
                      : null,
                  color: fg,
                  size: 19,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ImportCard extends StatefulWidget {
  const _ImportCard();
  @override
  State<_ImportCard> createState() => _ImportCardState();
}

class _ImportCardState extends State<_ImportCard> {
  String? error;
  bool busy = false, copied = false;
  Future<void> _read({bool paste = false}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      String? raw;
      if (paste) {
        raw = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
        if (raw == null || raw.trim().isEmpty) {
          throw const FormatException('Copy a place card JSON first.');
        }
      } else {
        final files = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['json'],
        );
        if (files == null) return;
        final f = files.files.single;
        if (f.size > PlaceCardDesign.maxBytes) {
          throw const FormatException('Choose a file under 32 KB.');
        }
        final bytes =
            f.bytes ??
            await File(f.path!)
                .openRead()
                .expand((b) => b)
                .take(PlaceCardDesign.maxBytes + 1)
                .toList();
        raw = utf8.decode(bytes);
      }
      final card = PlaceCardDesign.parse(raw);
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context, card);
      }
    } on FormatException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Couldn’t read this card. Try copying its JSON and pasting it here.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Custom place card',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 10),
            const Text(
              'Use the prompt to design a background, then open the JSON here. Your place name and coordinates stay on your phone.',
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              icon: const Icon(Icons.content_copy_rounded),
              label: Text(copied ? 'Prompt copied' : 'Copy card prompt'),
              onPressed: () async {
                await Clipboard.setData(
                  const ClipboardData(text: placeCardPrompt),
                );
                if (mounted) setState(() => copied = true);
              },
            ),
            if (error != null)
              Semantics(
                liveRegion: true,
                child: Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            const SizedBox(height: 12),
            FilledButton.icon(
              icon: const Icon(Icons.file_open_outlined),
              label: const Text('Open JSON file'),
              onPressed: busy ? null : () => _read(),
            ),
            TextButton.icon(
              icon: const Icon(Icons.content_paste_rounded),
              label: const Text('Paste JSON'),
              onPressed: busy ? null : () => _read(paste: true),
            ),
          ],
        ),
      ),
    );
  }
}
