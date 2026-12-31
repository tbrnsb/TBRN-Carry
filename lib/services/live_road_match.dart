import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../models/journey_track.dart';
import 'local_roads.dart';
import 'nepal_roads.dart';

/// A disposable map projection. Never writes into the recorder. The point and
/// its direction neighbour are both part of the key: appending a fix changes
/// the old endpoint's direction, and closing a gap can change both ends.
class LiveRoadMatch {
  LiveRoadMatch(
    this.onChange, {
    Future<List<LatLng>> Function(List<RoadPair>, RoadMode)? project,
  }) : _project = project ?? NepalRoads.instance.matchPairs;

  final VoidCallback onChange;
  final Future<List<LatLng>> Function(List<RoadPair>, RoadMode) _project;
  final _cache = <RoadPair, LatLng>{};
  List<List<RoadPair>> _lines = [];
  RoadMode? _mode;
  String? _trip;
  bool _working = false;
  bool _disposed = false;
  int _session = 0;
  bool busy = false;
  bool failed = false;
  int adjusted = 0;
  List<List<LatLng>> segments = const [];

  void dispose() {
    _disposed = true;
    _session++;
    _cache.clear();
  }

  void update(JourneyTrack track, RoadMode? mode) {
    if (_disposed) return;
    if (mode != _mode || _trip != track.journeyId) {
      _session++;
      _cache.clear();
      _trip = track.journeyId;
      _mode = mode;
    }
    final neighbours = <TrackPoint, TrackPoint>{};
    if (mode != null) {
      for (final line in track.segments()) {
        if (line.length < 2) continue;
        for (var i = 0; i < line.length; i++) {
          neighbours[line[i]] = line[i + 1 < line.length ? i + 1 : i - 1];
        }
      }
    }
    // Limit painting work while preserving the real heading at each vertex.
    _lines = [
      for (final line in track.simplifiedSegments())
        [for (final p in line) (p, neighbours[p] ?? p)],
    ];
    failed = false;
    _render();
    busy = mode != null && _missing.isNotEmpty;
    if (busy && !_working) unawaited(_drain());
  }

  List<RoadPair> get _missing => [
    for (final line in _lines)
      for (final pair in line)
        if (pair.$1 != pair.$2 && !_cache.containsKey(pair)) pair,
  ];

  void _render() {
    final visible = _lines.expand((line) => line).toSet();
    _cache.removeWhere((key, _) => !visible.contains(key));
    adjusted = 0;
    LatLng coordinate(RoadPair pair) {
      final original = LatLng(pair.$1.latitude, pair.$1.longitude);
      final point = _cache[pair] ?? original;
      if (point != original) adjusted++;
      return point;
    }

    segments = [for (final line in _lines) line.map(coordinate).toList()];
  }

  // A single worker absorbs rapid fixes. Only project what the newest view
  // still needs after the current batch, even if several updates arrived.
  Future<void> _drain() async {
    _working = true;
    while (!_disposed && busy) {
      final session = _session;
      final requested = _lines;
      final pending = _missing;
      try {
        final result = await _project(pending, _mode!);
        if (_session != session) continue;
        if (result.length != pending.length) {
          throw StateError('Incomplete road match');
        }
        for (var i = 0; i < pending.length; i++) {
          _cache[pending[i]] = result[i];
        }
      } catch (_) {
        if (session != _session || requested != _lines) continue;
        failed = true;
        _cache.clear();
      }
      _render();
      busy = !failed && _missing.isNotEmpty;
      if (!_disposed) onChange();
    }
    _working = false;
  }
}
