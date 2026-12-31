import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:image_picker/image_picker.dart' show ImagePicker, ImageSource;
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/services/commute_provider.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/tutorial/practice_mode.dart';
import 'package:daily_companion/widgets/widgets.dart';

import 'route_sketch.dart';
import '../overview/fieldbook_cover.dart';

Future<void> showJourneySummarySheet(
  BuildContext context, {
  required Journey journey,
  JourneyTrack? track,
  PackProgress? pack,
}) {
  final privacy = context.read<CommuteProvider?>();
  final hideName =
      journey.commute != null && (privacy?.hideSharedEndpoints ?? true);
  final sketch = track == null
      ? const <List<Offset>>[]
      : summarySketch(journey, track, privacy);
  final running = journey.isRunning;
  final duration = running || journey.endTime != null
      ? journey.durationText
      : null;
  final distance =
      track != null && track.journeyId == journey.id && !track.isEmpty
      ? track.distanceText
      : null;
  // Legacy completed trips can carry their arrival on the trip itself.
  // Match the detail timeline without inventing arrival times for waypoints.
  bool arrived(JourneyStop stop) =>
      stop.arrivedAt != null ||
      (stop.role == JourneyStopRole.destination &&
          journey.completed &&
          journey.endTime != null);
  final stops = journey.displayRouteStops
      .where((stop) => stop.role != JourneyStopRole.origin && arrived(stop))
      .length;

  final title = journey.customTitle;
  final origin = journey.origin.trim();
  final destination = journey.destination.trim();
  final names = [
    if (origin.isNotEmpty && origin != 'Start') origin,
    if (destination.isNotEmpty && destination != 'Destination') destination,
  ];
  final journeyName = title.isNotEmpty ? title : names.join(' to ');

  final stopsToShare = <JourneyStop>[
    if (!hideName)
      for (final s in journey.displayRouteStops)
        if ((arrived(s) || s.role == JourneyStopRole.origin) &&
            s.name.trim().isNotEmpty)
          s,
  ];
  final composer = _JourneySummarySheet(
    journeyName: hideName ? '' : journeyName,
    sketch: sketch,
    whole: track == null || journey.commute != null
        ? const []
        : summarySketch(journey, track, privacy, fullRoute: true),
    stays: [for (final stop in stopsToShare) stop.dwellTime],
    places: [for (final stop in stopsToShare) stop.name.trim()],
    pins: track == null ? const {} : roadStopPins(journey, track, stopsToShare),
    status: running ? 'In progress' : 'Completed',
    facts: [
      if (duration != null) (label: 'Duration', value: duration),
      if (distance != null) (label: 'Recorded distance', value: distance),
      (label: 'Stops visited', value: '$stops'),
      if (pack != null)
        (
          label: 'Pack progress',
          value: pack.total == 0
              ? 'Nothing to pack'
              : '${pack.packed} of ${pack.total}',
        ),
    ],
  );
  return Navigator.of(context).push<void>(
    MaterialPageRoute(fullscreenDialog: true, builder: (_) => composer),
  );
}

typedef _Fact = ({String label, String value});

class _JourneySummarySheet extends StatefulWidget {
  const _JourneySummarySheet({
    required this.journeyName,
    required this.status,
    required this.facts,
    required this.sketch,
    required this.whole,
    required this.places,
    required this.stays,
    required this.pins,
  });

  final String journeyName;
  final String status;
  final List<_Fact> facts;
  final List<List<Offset>> sketch, whole;
  final List<String> places;
  final List<Duration?> stays;
  final Map<int, Offset> pins;

  @override
  State<_JourneySummarySheet> createState() => _JourneySummarySheetState();
}

class _JourneySummarySheetState extends State<_JourneySummarySheet> {
  static const _fileName = 'tbrn-journey-summary.png';

  final _imageKey = GlobalKey();
  final _shareKey = GlobalKey();
  bool _includeName = false;
  bool _includeSketch = false;
  bool _full = false;
  _PrintStyle style = _PrintStyle.road;
  final marks = <int, _Mark>{};
  _Mark cover = const _Mark(Icons.landscape_outlined, '');
  Future<void> editMark([int? i]) async {
    final prior = i == null
        ? cover
        : marks[i] ?? const _Mark(Icons.place_outlined, '');
    final selected = await showModalBottomSheet<_Mark>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _MarkEditor(
        prior,
        i == null ? 'Cover' : widget.places[i],
        cover: i == null,
      ),
    );
    if (!mounted || selected == null) return;
    setState(() {
      if (i == null) {
        if (selected.bytes != null && selected.bytes != cover.bytes) {
          style = _PrintStyle.photo;
        }
        if (selected.bytes == null &&
            (selected.icon != cover.icon || cover.bytes != null)) {
          style = _PrintStyle.icon;
        }
        cover = selected;
      } else {
        marks[i] = selected;
      }
    });
  }

  bool _includeStops = false;
  final _hiddenStops = <int>{};
  bool _sharing = false;
  String? _error;

  // Share Plus supports sharing files on all of its platforms except Linux.
  bool get _saveOnly =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.linux;

  Future<void> _shareImage() async {
    if (_sharing || PracticeMode.active) return;

    setState(() {
      _sharing = true;
      _error = null;
    });
    try {
      if (_imageKey.currentContext != null) {
        await Scrollable.ensureVisible(
          _imageKey.currentContext!,
          duration: Duration.zero,
        );
      }
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || ModalRoute.isCurrentOf(context) != true) return;

      final boundary = _imageKey.currentContext?.findRenderObject();
      if (boundary is! RenderRepaintBoundary) {
        throw StateError('Summary image is unavailable.');
      }
      final pixels = boundary.size.width * boundary.size.height;
      final image = await boundary.toImage(
        pixelRatio: math.min(3.0, math.sqrt(6000000 / pixels)),
      );
      final ByteData? png;
      try {
        png = await image.toByteData(format: ui.ImageByteFormat.png);
      } finally {
        image.dispose();
      }
      if (!mounted || ModalRoute.isCurrentOf(context) != true) return;
      if (PracticeMode.active) return;
      if (png == null) throw StateError('Could not encode the summary image.');
      final bytes = Uint8List.sublistView(png);

      if (_saveOnly) {
        await FilePicker.platform.saveFile(
          dialogTitle: 'Save journey summary',
          fileName: _fileName,
          type: FileType.custom,
          allowedExtensions: const ['png'],
          bytes: bytes,
        );
        return;
      }

      final anchor = _shareKey.currentContext?.findRenderObject();
      final bounds = anchor is RenderBox && anchor.hasSize
          ? anchor.localToGlobal(Offset.zero) & anchor.size
          : null;
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(bytes, mimeType: 'image/png')],
          fileNameOverrides: const [_fileName],
          sharePositionOrigin: bounds,
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = _saveOnly
              ? 'Couldn’t save the image. Try again.'
              : 'Couldn’t share the image. Try again.';
        });
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shown = [
      for (int i = 0; i < widget.places.length; i++)
        if (!_hiddenStops.contains(i)) i,
    ];
    final preview = RepaintBoundary(
      key: _imageKey,
      child: _JourneySummaryImage(
        key: const ValueKey('journey-summary-image'),
        name: _includeName ? widget.journeyName : null,
        status: widget.status,
        facts: widget.facts,
        sketch: !style.route
            ? const []
            : _full
            ? widget.whole
            : _includeSketch
            ? widget.sketch
            : const [],
        style: style,
        cover: cover,
        marks: {
          for (final (n, i) in shown.indexed)
            if (marks[i] != null) n: marks[i]!,
        },
        stays: [for (final i in shown) widget.stays[i]],
        pins:
            (style == _PrintStyle.road || style == _PrintStyle.book) &&
                _full &&
                _includeStops
            ? {
                for (final (n, i) in shown.indexed)
                  if (widget.pins[i + 1] != null) n + 1: widget.pins[i + 1]!,
              }
            : const {},
        places: _includeStops && style != _PrintStyle.trace
            ? [for (final i in shown) widget.places[i]]
            : const [],
      ),
    );
    final needsPhoto = style == _PrintStyle.photo && cover.bytes == null;
    final practice = PracticeMode.active;
    final message =
        _error ??
        (practice ? 'Image sharing is unavailable in practice mode.' : null);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Share a journey'),
        actions: [
          IconButton(
            tooltip: 'Jump to preview',
            icon: const Icon(Icons.visibility_outlined),
            onPressed: () {
              final image = _imageKey.currentContext;
              if (image != null) {
                Scrollable.ensureVisible(
                  image,
                  duration: AppMotion.enabled(context)
                      ? AppMotion.fast
                      : Duration.zero,
                );
              }
            },
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(20, 8, 20, 16),
        child: AppButton.primary(
          key: _shareKey,
          label: _sharing
              ? 'Preparing image…'
              : needsPhoto
              ? 'Choose cover photo'
              : _saveOnly
              ? 'Save image'
              : 'Share image',
          icon: needsPhoto
              ? Icons.photo_outlined
              : _saveOnly
              ? Icons.download_outlined
              : Icons.share_outlined,
          onPressed: _sharing || practice
              ? null
              : needsPhoto
              ? () => editMark()
              : _shareImage,
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LayoutBuilder(
                  builder: (_, box) {
                    final unit = MediaQuery.textScalerOf(context).scale(13);
                    final columns = box.maxWidth >= 24 * unit
                        ? 5
                        : box.maxWidth >= 17 * unit
                        ? 3
                        : 2;
                    return Wrap(
                      spacing: 5,
                      runSpacing: 8,
                      children: [
                        for (final option in _PrintStyle.values)
                          SizedBox(
                            width: (box.maxWidth - (columns - 1) * 5) / columns,
                            child: Semantics(
                              selected: style == option,
                              button: true,
                              child: Tooltip(
                                message: option.hint,
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(12),
                                  onTap: _sharing
                                      ? null
                                      : () => setState(() => style = option),
                                  child: AnimatedContainer(
                                    duration: AppMotion.enabled(context)
                                        ? AppMotion.fast
                                        : Duration.zero,
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 9,
                                      horizontal: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: style == option
                                          ? scheme.primaryContainer
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Column(
                                      children: [
                                        Icon(
                                          option.glyph,
                                          color: style == option
                                              ? scheme.onPrimaryContainer
                                              : scheme.onSurfaceVariant,
                                        ),
                                        const SizedBox(height: 5),
                                        Text(
                                          option.label,
                                          textAlign: TextAlign.center,
                                          style: Theme.of(context)
                                              .textTheme
                                              .labelMedium
                                              ?.copyWith(
                                                color: style == option
                                                    ? scheme.onPrimaryContainer
                                                    : scheme.onSurfaceVariant,
                                                fontWeight: style == option
                                                    ? FontWeight.bold
                                                    : FontWeight.normal,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: preview,
                ),
                const SizedBox(height: 20),
                if (!style.route)
                  OutlinedButton.icon(
                    onPressed: _sharing ? null : () => editMark(),
                    icon: const Icon(Icons.edit_outlined),
                    label: Text(
                      style == _PrintStyle.photo
                          ? 'Choose photo or caption'
                          : 'Change icon or caption',
                    ),
                  ),
                if (style.route &&
                    !_full &&
                    !_includeSketch &&
                    (widget.whole.isNotEmpty || widget.sketch.isNotEmpty))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      'Your route is hidden. Choose which details to share below.',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                if (widget.whole.isNotEmpty ||
                    widget.sketch.isNotEmpty ||
                    widget.journeyName.isNotEmpty)
                  Text(
                    'Choose what to include',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                if (widget.journeyName.isNotEmpty)
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Include journey name'),
                    subtitle: const Text(
                      'Shows the saved title or route name.',
                    ),
                    value: _includeName,
                    onChanged: _sharing
                        ? null
                        : (value) => setState(() => _includeName = value),
                  ),
                if ((style == _PrintStyle.road || style == _PrintStyle.book) &&
                    widget.whole.isNotEmpty &&
                    widget.pins.isNotEmpty)
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Stops along the route'),
                    subtitle: const Text(
                      'Share the full path, endpoints, names and recorded stop times. Only GPS-matched stops get pins.',
                    ),
                    value: _full && _includeStops,
                    onChanged: _sharing
                        ? null
                        : (v) => setState(() {
                            _includeStops = v;
                            _full = v;
                            if (v) _includeSketch = false;
                          }),
                  ),
                if (style.route && widget.sketch.isNotEmpty)
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Include route sketch'),
                    subtitle: const Text(
                      'Hides at least 300 m around both ends. The route may still be recognisable.',
                    ),
                    value: _includeSketch,
                    onChanged: _sharing
                        ? null
                        : (value) => setState(() {
                            _includeSketch = value;
                            if (value) _full = false;
                          }),
                  ),
                if (style.route && widget.whole.isNotEmpty)
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Show full route'),
                    subtitle: const Text(
                      'Includes your start and finish. Anyone with the image can see both.',
                    ),
                    value: _full,
                    onChanged: _sharing
                        ? null
                        : (v) => setState(() {
                            _full = v;
                            if (v) _includeSketch = false;
                          }),
                  ),
                if (style.route &&
                    widget.whole.isEmpty &&
                    widget.sketch.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('No route is available to share.'),
                  ),
                if (style != _PrintStyle.trace && widget.places.isNotEmpty)
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Show stop names'),
                    subtitle: const Text(
                      'Includes recorded stay lengths. Add photos and notes below the preview.',
                    ),
                    value: _includeStops,
                    onChanged: _sharing
                        ? null
                        : (v) => setState(() => _includeStops = v),
                  ),
                const SizedBox(height: 12),
                if (_includeStops && style != _PrintStyle.trace)
                  Padding(
                    padding: const EdgeInsets.only(top: 16, bottom: 6),
                    child: Text(
                      'Tap a stop to edit its sticker. Hiding a stop removes its label and sticker. The route line stays visible.',
                      style: AppType.meta(scheme),
                    ),
                  ),
                if (_includeStops && style != _PrintStyle.trace)
                  for (final (i, name) in widget.places.indexed)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: _Badge(
                        marks[i] ?? const _Mark(Icons.place_outlined, ''),
                      ),
                      title: Text(name),
                      subtitle: Text(
                        marks[i]?.text.isNotEmpty == true
                            ? marks[i]!.text
                            : 'Add a note, photo or icon',
                      ),
                      trailing: IconButton(
                        tooltip: _hiddenStops.contains(i)
                            ? 'Show this stop'
                            : 'Hide this stop',
                        icon: Icon(
                          _hiddenStops.contains(i)
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                        ),
                        onPressed: _sharing
                            ? null
                            : () => setState(() {
                                if (!_hiddenStops.remove(i)) {
                                  _hiddenStops.add(i);
                                }
                              }),
                      ),
                      onTap: _sharing ? null : () => editMark(i),
                    ),
                if (message != null)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      message,
                      style: AppType.meta(
                        scheme,
                      ).copyWith(color: _error != null ? scheme.error : null),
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

class _JourneySummaryImage extends StatelessWidget {
  const _JourneySummaryImage({
    super.key,
    required this.name,
    required this.status,
    required this.facts,
    required this.sketch,
    required this.style,
    required this.marks,
    required this.cover,
    required this.places,
    required this.stays,
    required this.pins,
  });

  final String? name;
  final String status;
  final List<_Fact> facts;
  final List<List<Offset>> sketch;
  final _PrintStyle style;
  final _Mark cover;
  final Map<int, _Mark> marks;
  bool get road => style == _PrintStyle.road || style == _PrintStyle.book;
  final List<String> places;
  final List<Duration?> stays;
  final Map<int, Offset> pins;

  // Only use real, explicitly shared pins. Leave space around the numbered
  // stop and the road. A busy stop keeps its full sticker in the list below.
  Iterable<Widget> _stickers(RouteSketch drawing, Size size) sync* {
    if (sketch.every((line) => line.isEmpty)) return;
    final map = drawing.projection(size);
    final centers = pins.values.map(map).toList();
    final roadPoints = sketch.expand((l) => l).map(map).toList();
    final used = <Rect>[];
    for (final pin in pins.entries) {
      final sticker = marks[pin.key - 1];
      if (sticker == null) continue;
      final here = map(pin.value);
      for (final shift in const [
        Offset(0, -38),
        Offset(38, 0),
        Offset(-38, 0),
        Offset(0, 38),
      ]) {
        final rect = Rect.fromCenter(
          center: here + shift,
          width: 42,
          height: 42,
        );
        if (!(Offset.zero & size).contains(rect.topLeft) ||
            !(Offset.zero & size).contains(rect.bottomRight)) {
          continue;
        }
        if (used.any(rect.inflate(5).overlaps) ||
            centers.any(rect.inflate(12).contains) ||
            roadPoints.any(rect.inflate(3).contains)) {
          continue;
        }
        used.add(rect);
        yield Positioned.fromRect(
          rect: rect,
          child: Transform.rotate(
            angle: pin.key.isOdd ? -.08 : .08,
            child: Material(
              color: drawing.paper,
              borderRadius: BorderRadius.circular(6),
              elevation: 2,
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: _Badge(sticker, large: true),
              ),
            ),
          ),
        );
        break;
      }
      if (used.length == 5) break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final book = style == _PrintStyle.book;
    final reversed = style == _PrintStyle.trace;
    final ink = reversed ? scheme.onPrimary : scheme.onSurface;
    final bg = reversed
        ? scheme.primary
        : book
        ? Color.lerp(scheme.surface, scheme.tertiary, .045)!
        : scheme.surfaceContainerLow;
    final accent = reversed
        ? scheme.onPrimary
        : book
        ? Color.lerp(
            ink,
            scheme.brightness == Brightness.dark
                ? const Color(0xffffb269)
                : const Color(0xff9d451d),
            .84,
          )!
        : scheme.primary;
    final caption = AppType.meta(scheme).copyWith(color: ink);
    return CustomPaint(
      painter: book ? _JournalPaper(bg, accent) : null,
      child: ColoredBox(
        color: book ? Colors.transparent : bg,
        child: Padding(
          padding: book
              ? const EdgeInsets.fromLTRB(29, 20, 16, 20)
              : const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    book ? Icons.menu_book_outlined : Icons.route_rounded,
                    color: accent,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      book ? 'Journey book' : 'TBRN Carry',
                      style: caption.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  Flexible(
                    child: Text(
                      status,
                      textAlign: TextAlign.end,
                      style: caption,
                    ),
                  ),
                ],
              ),
              if (book)
                Divider(height: 22, color: ink.withValues(alpha: .18))
              else
                const SizedBox(height: 12),
              Text(
                name ?? 'Journey summary',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  color: ink,
                  fontWeight: FontWeight.w800,
                  letterSpacing: book ? -.7 : null,
                  height: 1.06,
                ),
              ),
              if (style.route && sketch.isEmpty) ...[
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(9),
                  child: ColoredBox(
                    color: scheme.primaryContainer,
                    child: CustomPaint(
                      size: const Size(double.infinity, 96),
                      painter: PassPainter(
                        scheme.primaryContainer,
                        FieldbookCover.silhouette(scheme),
                        scheme.tertiary,
                        scenery: book
                            ? 'harbour'
                            : reversed
                            ? 'forest'
                            : 'valley',
                      ),
                    ),
                  ),
                ),
              ],
              if (!style.route) ...[
                const SizedBox(height: 16),
                if (style == _PrintStyle.photo && cover.bytes != null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.memory(
                      cover.bytes!,
                      width: double.infinity,
                      height: 200,
                      fit: BoxFit.cover,
                      cacheWidth: 1040,
                    ),
                  )
                else
                  Center(
                    child: Container(
                      width: 120,
                      height: 120,
                      decoration: BoxDecoration(
                        color: scheme.primaryContainer,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        style == _PrintStyle.photo
                            ? Icons.add_photo_alternate_outlined
                            : cover.icon,
                        size: 64,
                        color: scheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                if (cover.text.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(cover.text, style: caption),
                  ),
              ],
              if (sketch.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  child: LayoutBuilder(
                    builder: (_, box) {
                      final size = Size(
                        box.maxWidth,
                        (box.maxWidth * (reversed ? .91 : .69)).clamp(
                          172.0,
                          340.0,
                        ),
                      );
                      final drawing = RouteSketch(
                        sketch,
                        book
                            ? accent
                            : road
                            ? ink
                            : accent,
                        bg,
                        road: road,
                        journal: book,
                        pins: pins,
                        fontFamily: caption.fontFamily,
                      );
                      return Stack(
                        children: [
                          CustomPaint(
                            key: const ValueKey('summary-route-sketch'),
                            size: size,
                            painter: drawing,
                          ),
                          if (road && marks.isNotEmpty && pins.isNotEmpty)
                            ..._stickers(drawing, size),
                        ],
                      );
                    },
                  ),
                ),
              if (book && places.isNotEmpty) ...[
                Divider(height: 26, color: accent.withValues(alpha: .5)),
                Text(
                  'Along the route',
                  style: caption.copyWith(
                    letterSpacing: 1.1,
                    color: accent,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
              for (final (i, name) in places.indexed)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: ink.withValues(alpha: .18)),
                    ),
                  ),
                  child: Row(
                    children: [
                      if (book) ...[
                        Text(
                          (i + 1).toString().padLeft(2, '0'),
                          style: caption.copyWith(
                            color: accent,
                            fontWeight: FontWeight.w700,
                            fontFeatures: AppType.tabularFigures,
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Transform.rotate(
                        angle: i.isEven ? -.055 : .045,
                        child: _Badge(
                          marks[i] ?? const _Mark(Icons.place_outlined, ''),
                          large: true,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              style: caption.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            if (stays[i] case final d?)
                              Text(_stay(d), style: caption),
                            if (marks[i]?.text.isNotEmpty == true)
                              Text(marks[i]!.text, style: caption),
                          ],
                        ),
                      ),
                      if (!book)
                        Text(
                          (i + 1).toString().padLeft(2, '0'),
                          style: caption,
                        ),
                    ],
                  ),
                ),
              if (places.isEmpty)
                Divider(height: 24, color: ink.withValues(alpha: .28))
              else
                const SizedBox(height: 16),
              LayoutBuilder(
                builder: (_, bounds) {
                  final width = bounds.maxWidth;
                  final cols =
                      facts.length == 1 ||
                          width < MediaQuery.textScalerOf(context).scale(220)
                      ? 1
                      : 2;
                  return Wrap(
                    spacing: 16,
                    runSpacing: 14,
                    children: [
                      for (final fact in facts)
                        SizedBox(
                          width: (width - (cols - 1) * 16) / cols,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                fact.value,
                                style: Theme.of(context).textTheme.titleLarge
                                    ?.copyWith(
                                      color: ink,
                                      fontFeatures: AppType.tabularFigures,
                                    ),
                              ),
                              Text(fact.label, style: caption),
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// A stitched spine and ruled margin print into the same image as the route.
class _JournalPaper extends CustomPainter {
  const _JournalPaper(this.paper, this.thread);
  final Color paper, thread;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = paper;
    canvas.drawRect(Offset.zero & size, paint);
    canvas.drawRect(
      Rect.fromLTWH(0, 0, 13, size.height),
      paint..color = thread,
    );
    canvas.drawLine(
      const Offset(20, 0),
      Offset(20, size.height),
      paint
        ..strokeWidth = 1
        ..color = thread.withValues(alpha: .33),
    );
    for (double y = 16; y + 6 < size.height; y += 18) {
      canvas.drawLine(
        Offset(6, y),
        Offset(6, y + 6),
        paint
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 1.6
          ..color = paper.withValues(alpha: .8),
      );
    }
  }

  @override
  bool shouldRepaint(_JournalPaper old) =>
      paper != old.paper || thread != old.thread;
}

String _stay(Duration d) => d.inMinutes == 0
    ? 'Stayed ${d.inSeconds}s'
    : d.inHours == 0
    ? 'Stayed ${d.inMinutes} min'
    : 'Stayed ${d.inHours}h ${d.inMinutes % 60}m';

enum _PrintStyle {
  road('Road', true, Icons.add_road_rounded, 'Stop stickers'),
  trace('Trace', true, Icons.gesture_rounded, 'Route line'),
  photo('Photo', false, Icons.photo_outlined, 'Cover photo'),
  icon('Icon', false, Icons.interests_outlined, 'Trip badge'),
  book(
    'Journey book',
    true,
    Icons.menu_book_outlined,
    'Route and stop journal',
  );

  const _PrintStyle(this.label, this.route, this.glyph, this.hint);
  final IconData glyph;
  final String hint;
  final String label;
  final bool route;
}

class _Mark {
  const _Mark(this.icon, this.text, [this.bytes]);
  final IconData icon;
  final String text;
  final Uint8List? bytes;
}

class _Badge extends StatelessWidget {
  const _Badge(this.mark, {this.large = false});
  final bool large;
  final _Mark mark;
  @override
  Widget build(BuildContext context) {
    if (mark.bytes == null) {
      return CircleAvatar(radius: 19, child: Icon(mark.icon, size: 20));
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(large ? 5 : 19),
      child: Image.memory(
        mark.bytes!,
        width: large ? 62 : 38,
        height: large ? 60 : 38,
        fit: BoxFit.cover,
        cacheWidth: 152,
      ),
    );
  }
}

class _MarkEditor extends StatefulWidget {
  const _MarkEditor(this.mark, this.name, {required this.cover});
  final _Mark mark;
  final String name;
  final bool cover;
  @override
  State<_MarkEditor> createState() => _MarkEditorState();
}

class _MarkEditorState extends State<_MarkEditor> {
  late IconData icon = widget.mark.icon;
  late Uint8List? bytes = widget.mark.bytes;
  late final note = TextEditingController(text: widget.mark.text);
  bool busy = false;
  String? error;
  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  Future<void> pick() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: widget.cover ? 1200 : 240,
        maxHeight: widget.cover ? 1200 : 240,
        imageQuality: 84,
        requestFullMetadata: false,
      );
      if (file == null || !mounted) return;
      final data = await file.readAsBytes();
      if (!mounted) return;
      await precacheImage(
        MemoryImage(data),
        context,
        onError: (_, _) => error = 'Choose a readable photo.',
      );
      if (mounted && error == null) bytes = data;
    } catch (_) {
      error = 'Couldn’t open this photo. Choose another.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        18,
        0,
        18,
        MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _Badge(_Mark(icon, '', bytes)),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  widget.name,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ],
          ),
          const SizedBox(height: 15),
          TextField(
            controller: note,
            maxLength: 100,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Caption',
              hintText: 'A detail to remember',
            ),
          ),
          Wrap(
            children: [
              for (final k in PlaceIcons.keys.take(22))
                IconButton(
                  tooltip: k,
                  isSelected: icon == PlaceIcons.resolve(k) && bytes == null,
                  style: IconButton.styleFrom(
                    backgroundColor:
                        icon == PlaceIcons.resolve(k) && bytes == null
                        ? Theme.of(context).colorScheme.primaryContainer
                        : null,
                  ),
                  onPressed: busy
                      ? null
                      : () => setState(() {
                          icon = PlaceIcons.resolve(k);
                          bytes = null;
                        }),
                  icon: Icon(PlaceIcons.resolve(k)),
                ),
            ],
          ),
          if (error != null) Text(error!),
          if (!PracticeMode.active)
            OutlinedButton.icon(
              icon: const Icon(Icons.add_photo_alternate_outlined),
              label: Text(
                widget.cover ? 'Choose photo' : 'Make a photo sticker',
              ),
              onPressed: busy ? null : pick,
            ),
          FilledButton(
            onPressed: busy
                ? null
                : () => Navigator.pop(
                    context,
                    _Mark(icon, note.text.trim(), bytes),
                  ),
            child: const Text('Apply to image'),
          ),
        ],
      ),
    );
  }
}
