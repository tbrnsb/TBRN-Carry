import '../map/offline_road_layer.dart';
import '../../services/nepal_roads.dart';

import 'dart:isolate';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/journey_track.dart';
import '../../services/local_roads.dart';
import '../../theme/app_theme.dart';

class RoadComparisonScreen extends StatefulWidget {
  const RoadComparisonScreen({super.key, this.track});
  final JourneyTrack? track;
  @override
  State<RoadComparisonScreen> createState() => _RoadComparisonState();
}

enum _View { recorded, matched, compare }

class _RoadComparisonState extends State<RoadComparisonScreen> {
  LocalRoads? roads;
  List<List<LatLng>>? matched;
  RoadMode mode = RoadMode.walking;
  _View view = _View.compare;
  String? error;
  int bytes = 0;
  bool busy = true;
  int generation = 0;
  String get key => 'road_method_${widget.track?.journeyId}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool download = false, bool remove = false}) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final file = await LocalRoads.file();
      if (remove && await file.exists()) await file.delete();
      if (download) await LocalRoads.download();
      final exists = await file.exists();
      final path = file.path;
      final next = exists ? await _readPack(path) : null;
      final size = exists ? await file.length() : 0;
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(key);
      if (!mounted) return;
      setState(() {
        bytes = size;
        roads = next;
        mode =
            RoadMode.values.where((m) => m.name == saved).firstOrNull ??
            RoadMode.walking;
        matched = null;
      });
      await _match();
    } catch (errorDetail) {
      debugPrint('Road data unavailable: ${errorDetail.runtimeType}');
      if (mounted) {
        setState(
          () => error = download
              ? 'Couldn’t download Patan roads. Check your connection and try again.'
              : remove
              ? 'Couldn’t remove the road data. Try again.'
              : 'Couldn’t read the saved roads. Your recording is safe. Try downloading the area again.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  // Keep the worker closures out of the State's async scope. Sending that
  // scope can also capture a BuildContext, which cannot cross isolates.
  static Future<LocalRoads> _readPack(String path) =>
      Isolate.run(() => LocalRoads.read(File(path).readAsStringSync()));
  static Future<List<List<LatLng>>> _matchPack(
    LocalRoads local,
    JourneyTrack track,
    RoadMode method,
  ) => Isolate.run(() => local.match(track, method));

  Future<void> _match() async {
    final track = widget.track, local = roads, selected = mode;
    final current = ++generation;
    if (track == null) return;
    final lines = await NepalRoads.instance.match(track, selected);
    if (local != null && mounted && current == generation) {
      // An optional refreshed Patan extract supersedes only its own area.
      final fresh = await _matchPack(local, track, selected);
      for (var i = 0; i < lines.length; i++) {
        for (var j = 0; j < lines[i].length; j++) {
          final p = fresh[i][j];
          if (p.latitude >= 27.665 &&
              p.latitude <= 27.679 &&
              p.longitude >= 85.319 &&
              p.longitude <= 85.331) {
            lines[i][j] = p;
          }
        }
      }
    }
    if (mounted && current == generation) setState(() => matched = lines);
  }

  Future<void> _select(RoadMode value) async {
    setState(() {
      mode = value;
      matched = null;
      busy = true;
      error = null;
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, value.name);
      await _match();
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Couldn’t match this path. Showing recorded GPS.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final track = widget.track;
    final scheme = Theme.of(context).colorScheme;
    final original = [
      for (final segment in track?.segments() ?? <List<TrackPoint>>[])
        [for (final p in segment) LatLng(p.latitude, p.longitude)],
    ];
    final points = original.expand((e) => e).toList();
    final corrected = matched;
    final comparing = view == _View.compare && corrected != null;
    final endpoints = view == _View.matched && corrected != null
        ? corrected.expand((segment) => segment).toList()
        : points;
    final different =
        corrected != null &&
        (corrected.length != original.length ||
            original.asMap().entries.any(
              (e) =>
                  corrected[e.key].length != e.value.length ||
                  e.value.asMap().entries.any(
                    (p) => p.value != corrected[e.key][p.key],
                  ),
            ));
    return Scaffold(
      appBar: AppBar(
        title: Text(track == null ? 'Offline roads' : 'Compare paths'),
      ),
      body: SafeArea(
        child: ListView(
          padding: AppSpacing.screenPadding,
          children: [
            if (points.isNotEmpty) ...[
              if (corrected != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    comparing
                        ? 'Dashed lines show recorded GPS. The solid line estimates the road taken. Pinch to inspect a turn.'
                        : view == _View.matched
                        ? 'Estimated from nearby roads. Your recording stays intact.'
                        : 'Original GPS points. Gaps are breaks in recording.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              if (corrected != null)
                Wrap(
                  spacing: 8,
                  children: [
                    for (final e in _View.values)
                      ChoiceChip(
                        label: Text(switch (e) {
                          _View.recorded => 'Recorded GPS',
                          _View.matched => 'Road-matched',
                          _View.compare => 'Compare',
                        }),
                        selected: view == e,
                        onSelected: (_) => setState(() => view = e),
                      ),
                  ],
                ),
              const SizedBox(height: 12),
              SizedBox(
                height: 305,
                child: ClipRRect(
                  borderRadius: AppRadii.controlRadius,
                  child: FlutterMap(
                    options: MapOptions(
                      backgroundColor: scheme.surfaceContainer,
                      initialCenter: points.first,
                      initialZoom: 17,
                      initialCameraFit: points.toSet().length < 2
                          ? null
                          : CameraFit.bounds(
                              bounds: LatLngBounds.fromPoints(points),
                              padding: const EdgeInsets.all(30),
                              maxZoom: 17.5,
                            ),
                    ),
                    children: [
                      const OfflineRoadLayer(compact: true),
                      if (roads != null)
                        PolylineLayer(
                          polylines: [
                            for (final way in roads!.ways)
                              Polyline(
                                points: way.line,
                                strokeWidth: 1.5,
                                color: scheme.outlineVariant,
                              ),
                          ],
                        ),
                      PolylineLayer(
                        polylines: [
                          if (view != _View.matched || corrected == null)
                            for (final s in original)
                              if (s.length >= 2)
                                Polyline(
                                  points: s,
                                  color: scheme.onSurface,
                                  strokeWidth: 4.5,
                                  pattern: comparing
                                      ? StrokePattern.dashed(
                                          segments: const [10, 8],
                                        )
                                      : const StrokePattern.solid(),
                                ),
                          if (view != _View.recorded && corrected != null)
                            for (final s in corrected)
                              if (s.length >= 2)
                                Polyline(
                                  points: s,
                                  color: scheme.error,
                                  strokeWidth: 2.5,
                                ),
                        ],
                      ),
                      MarkerLayer(
                        markers: [
                          if (endpoints.length > 1)
                            for (final start in [true, false])
                              Marker(
                                point: start ? endpoints.first : endpoints.last,
                                width: 20,
                                height: 20,
                                alignment: Alignment.center,
                                child: CircleAvatar(
                                  backgroundColor: scheme.surface,
                                  child: Icon(
                                    start
                                        ? Icons.trip_origin
                                        : Icons.flag_rounded,
                                    size: 16,
                                    color: scheme.onSurface,
                                    semanticLabel: start
                                        ? 'Start of path'
                                        : 'End of path',
                                  ),
                                ),
                              ),
                          for (final s in original)
                            if (s.length == 1)
                              Marker(
                                point: s.first,
                                child: Icon(
                                  Icons.location_on,
                                  color: scheme.onSurface,
                                ),
                              ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              Wrap(
                spacing: 16,
                children: [
                  if (view != _View.matched || corrected == null)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (comparing) ...[
                          for (var i = 0; i < 3; i++)
                            Padding(
                              padding: const EdgeInsetsDirectional.only(end: 3),
                              child: ColoredBox(
                                color: scheme.onSurface,
                                child: const SizedBox(width: 6, height: 3),
                              ),
                            ),
                          const SizedBox(width: 3),
                        ],
                        const Text('Recorded GPS'),
                      ],
                    ),
                  if (view != _View.recorded && corrected != null)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (comparing) ...[
                          ColoredBox(
                            color: scheme.error,
                            child: const SizedBox(width: 24, height: 3),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Text(
                          'Road-matched',
                          style: TextStyle(color: scheme.error),
                        ),
                      ],
                    ),
                ],
              ),
              if (corrected != null) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<RoadMode>(
                  initialValue: mode,
                  decoration: const InputDecoration(labelText: 'Travel method'),
                  items: [
                    for (final m in RoadMode.values)
                      DropdownMenuItem(
                        value: m,
                        child: Text(switch (m) {
                          RoadMode.walking => 'Walking',
                          RoadMode.cycling => 'Cycling',
                          RoadMode.driving => 'Driving',
                        }),
                      ),
                  ],
                  onChanged: busy
                      ? null
                      : (m) {
                          if (m != null) _select(m);
                        },
                ),
                const SizedBox(height: 8),
                Text(
                  different
                      ? 'Uncertain points stay on the recorded path. Distances use the original GPS.'
                      : 'No reliable corrections for this path and travel method. Showing the original GPS.',
                ),
              ],
              const Divider(height: 32),
            ],
            Text(
              'Nepal · included',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 6),
            const Text(
              'Roads, walking paths and place labels work offline. Zoom in for smaller roads. Outside Nepal, use the online map for more detail.',
            ),
            const SizedBox(height: 12),
            const Text(
              '© OpenStreetMap contributors · ODbL 1.0. Nepal extract from Geofabrik, 20 December 2026.',
            ),
            const Divider(height: 32),
            Text(
              'Patan road updates',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            const Text(
              'Optionally refresh the streets near Patan Durbar Square for matching. Only the fixed area is requested. Your GPS positions stay on this phone.',
            ),
            const SizedBox(height: 8),
            if (busy) const LinearProgressIndicator(),
            if (error != null)
              Text(error!, style: TextStyle(color: scheme.error)),
            if (bytes > 0) Text('${(bytes / 1024).ceil()} KB on this phone'),
            Wrap(
              spacing: 12,
              children: [
                TextButton.icon(
                  onPressed: busy ? null : () => _load(download: true),
                  icon: const Icon(Icons.download_outlined),
                  label: Text(
                    bytes == 0 ? 'Refresh Patan · about 9 MB' : 'Update roads',
                  ),
                ),
                if (bytes > 0)
                  TextButton(
                    onPressed: busy ? null : () => _load(remove: true),
                    child: const Text('Remove download'),
                  ),
                TextButton(
                  onPressed: () => launchUrl(
                    Uri.parse('https://www.openstreetmap.org/copyright'),
                  ),
                  child: const Text('© OpenStreetMap contributors · ODbL'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
