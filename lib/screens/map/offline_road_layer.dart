import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import '../../services/nepal_roads.dart';

/// Paint public roads underneath the user's private pins and GPS track.
/// A pan within the current cells needs only a camera transform.
class OfflineRoadLayer extends StatefulWidget {
  const OfflineRoadLayer({super.key, this.compact = false});
  final bool compact;
  @override
  State<OfflineRoadLayer> createState() => _OfflineRoadLayerState();
}

class _OfflineRoadLayerState extends State<OfflineRoadLayer> {
  String? _key;
  Timer? _pan;
  _Geometry? _geometry;
  bool _failed = false;
  bool _loading = false;

  @override
  void dispose() {
    _pan?.cancel();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final camera = MapCamera.of(context);
    final b = camera.visibleBounds;
    final ids = NepalRoads.keys(b.south, b.west, b.north, b.east, camera.zoom);
    final key = ids.join('/');
    if (key == _key) return;
    final fresh = _key == null;
    _key = key;
    _failed = false;
    _pan?.cancel();
    if (ids.isEmpty) {
      _geometry = null;
      _loading = false;
      return;
    }
    _loading = true;
    if (fresh) {
      unawaited(_load(ids, key));
    } else {
      _pan = Timer(const Duration(milliseconds: 100), () => _load(ids, key));
    }
  }

  Future<void> _load(List<String> ids, String key) async {
    try {
      final cells = await NepalRoads.instance.load(ids);
      if (!mounted || key != _key) return;
      final geometry = _Geometry(cells);
      setState(() {
        _geometry = geometry;
        _loading = false;
      });
    } catch (_) {
      if (mounted && key == _key) {
        setState(() {
          _geometry = null;
          _failed = true;
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    final scheme = Theme.of(context).colorScheme;
    final data = _geometry;
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: scheme.surfaceContainerLow),
          if (_loading && data == null && !widget.compact)
            Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Semantics(
                  liveRegion: true,
                  child: const Text('Loading offline roads…'),
                ),
              ),
            ),
          if (data != null)
            CustomPaint(
              key: const ValueKey('offline-road-geometry'),
              painter: _RoadPainter(camera, data, scheme, widget.compact),
            ),
          if (!_loading &&
              !widget.compact &&
              (_failed || data == null || data.empty))
            Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  _failed
                      ? 'Offline roads unavailable. Your pins are still here.'
                      : 'No offline roads here. Zoom out or switch to the online map.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Geometry {
  // Zoom 15 world pixels. Work relative to a local origin to avoid precision
  // loss when paths are rasterized at street zoom.
  static const world = 256.0 * 32768;
  final paths = List.generate(4, (_) => Path());
  final labels = <RoadLabel>[];
  LatLng? origin;
  bool get empty => origin == null && labels.isEmpty;
  _Geometry(List<RoadCell> cells) {
    double mercator(double y) =>
        math.log(math.tan(math.pi / 4 + y * math.pi / 360)) *
        world /
        (2 * math.pi);
    double y0 = 0;
    for (final cell in cells) {
      labels.addAll(cell.labels);
      for (final l in cell.lines) {
        final path = paths[l.rank];
        if (origin == null) {
          origin = l.points.first;
          y0 = mercator(origin!.latitude);
        }
        var first = true;
        for (final p in l.points) {
          final x = (p.longitude - origin!.longitude) * world / 360;
          final y = y0 - mercator(p.latitude);
          if (first) {
            path.moveTo(x, y);
            first = false;
          } else {
            path.lineTo(x, y);
          }
        }
      }
    }
    labels.sort((a, b) => b.rank.compareTo(a.rank));
  }
}

class _RoadPainter extends CustomPainter {
  _RoadPainter(this.camera, this.geometry, this.scheme, this.compact);
  final MapCamera camera;
  final _Geometry geometry;
  final ColorScheme scheme;
  final bool compact;
  @override
  void paint(Canvas canvas, Size size) {
    final origin = geometry.origin;
    final view = Offset.zero & size;
    canvas.save();
    canvas.clipRect(view);
    if (origin != null) {
      canvas.save();
      final o = camera.latLngToScreenOffset(origin);
      final scale = math.pow(2, camera.zoom - 15).toDouble();
      canvas.translate(o.dx, o.dy);
      canvas.rotate(camera.rotationRad);
      canvas.scale(scale);
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      for (var rank = 0; rank < 4; rank++) {
        if (rank == 0 && camera.zoom < 14.5) continue;
        paint.color = Color.alphaBlend(
          scheme.onSurface.withValues(
            alpha: scheme.brightness == Brightness.dark
                ? const [.23, .32, .42, .55][rank]
                : const [.17, .25, .34, .46][rank],
          ),
          scheme.surfaceContainerLow,
        );
        paint.strokeWidth =
            (.7 + rank * .55) * (camera.zoom / 15).clamp(.55, 1.6) / scale;
        canvas.drawPath(geometry.paths[rank], paint);
      }
      canvas.restore();
    }
    final used = <Rect>[];
    for (final item in geometry.labels) {
      if (item.rank == 0 && camera.zoom < 14.5 ||
          item.rank == 1 && camera.zoom < 11.5 ||
          item.rank == 2 && camera.zoom < 8.5) {
        continue;
      }
      final o = camera.latLngToScreenOffset(item.point);
      if (!view.contains(o)) continue;
      final style = TextStyle(
        color: scheme.onSurfaceVariant,
        fontFamily: 'Bricolage',
        fontSize: compact ? 11 : 12.0 + item.rank,
        fontWeight: FontWeight.w600,
      );
      final label = TextPainter(
        text: TextSpan(text: item.name, style: style),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: 145);
      final area = Rect.fromCenter(
        center: o,
        width: label.width + 8,
        height: label.height + 3,
      );
      if (view.contains(area.topLeft) &&
          view.contains(area.bottomRight) &&
          !used.any((r) => r.overlaps(area))) {
        used.add(area.inflate(10));
        canvas.drawRRect(
          RRect.fromRectAndRadius(area, const Radius.circular(3)),
          Paint()..color = scheme.surfaceContainerLow.withValues(alpha: .90),
        );
        label.paint(canvas, area.topLeft + const Offset(4, 1.5));
      }
      label.dispose();
      if (used.length > 30) break;
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_RoadPainter old) =>
      old.camera != camera ||
      old.geometry != geometry ||
      old.scheme != scheme ||
      old.compact != compact;
}

class RoadCredit extends StatelessWidget {
  const RoadCredit({super.key});
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IgnorePointer(
      child: ColoredBox(
        color: scheme.surface.withValues(alpha: .93),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Text(
            '© OpenStreetMap',
            style: TextStyle(fontSize: 10, color: scheme.onSurface),
          ),
        ),
      ),
    );
  }
}
