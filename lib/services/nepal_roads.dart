import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';

import '../models/journey_track.dart';
import 'local_roads.dart';
import 'road_cell.dart';

export 'road_cell.dart';

typedef RoadPair = (TrackPoint, TrackPoint);

class NepalRoads {
  NepalRoads._();
  static final instance = NepalRoads._();
  // Only cache successful reads. A transient bundle failure should be
  // retried on the next map, never replayed from a cached failed Future.
  final _files = <int, ByteData>{};
  Map<String, dynamic>? _index;
  Future<Map<String, dynamic>> _readIndex() async => jsonDecode(
    await rootBundle.loadString('assets/roads/index.json', cache: false),
  ) as Map<String, dynamic>;

  static bool covers(LatLng p) =>
      p.latitude >= 26.3 &&
      p.latitude <= 30.5 &&
      p.longitude >= 80 &&
      p.longitude <= 88.3;

  static List<String> keys(
    double south,
    double west,
    double north,
    double east,
    double zoom,
  ) {
    if (north < 26.3 ||
        south > 30.5 ||
        east < 80 ||
        west > 88.3 ||
        west > east) {
      return [];
    }
    final level = zoom >= 13.5
        ? 2
        : zoom >= 10
        ? 1
        : 0;
    if (level == 0) return ['0'];
    final scale = level == 2 ? 40 : 4;
    final minY = (math.max(south, 26.3) * scale).floor();
    final maxY = (math.min(north, 30.5) * scale).floor();
    final minX = (math.max(west, 80.0) * scale).floor();
    final maxX = (math.min(east, 88.3) * scale).floor();
    if ((maxY - minY + 1) * (maxX - minX + 1) > 42) {
      return keys(south, west, north, east, level == 2 ? 12 : 9);
    }
    return [
      for (var y = minY; y <= maxY; y++)
        for (var x = minX; x <= maxX; x++) '${level}_${y}_$x',
    ];
  }

  Future<Uint8List?> _bytes(String key) async {
    final index = _index ??= await _readIndex();
    final record = index[key] as List?;
    if (record == null) return null;
    final id = record[0] as int;
    final bytes =
        _files.remove(id) ?? await rootBundle.load('assets/roads/$id.bin');
    _files[id] = bytes;
    if (_files.length > 3) _files.remove(_files.keys.first);
    final from = record[1] as int;
    return Uint8List.sublistView(bytes, from, from + (record[2] as int));
  }

  static List<RoadCell> _decode(List<Uint8List> bytes) =>
      bytes.map(RoadCell.decode).toList();

  Future<List<RoadCell>> load(Iterable<String> ids) async {
    final data = <Uint8List>[];
    for (final id in ids) {
      final bytes = await _bytes(id);
      if (bytes != null) data.add(Uint8List.fromList(bytes));
    }
    if (data.isEmpty) return [];
    return compute(_decode, data);
  }

  /// Process one small neighbourhood at a time, even for multi-day trips.
  /// Points close to a tile edge see both streets. No track data goes online.
  Future<List<List<LatLng>>> match(JourneyTrack track, RoadMode mode) async {
    final segments = track.segments();
    final pairs = <RoadPair>[
      for (final line in segments)
        if (line.length > 1)
          for (var j = 0; j < line.length; j++)
            (line[j], line[j + 1 < line.length ? j + 1 : j - 1]),
    ];
    final projected = await matchPairs(pairs, mode);
    var index = 0;
    return [
      for (final line in segments)
        [
          for (final p in line)
            line.length == 1
                ? LatLng(p.latitude, p.longitude)
                : projected[index++],
        ],
    ];
  }

  Future<List<LatLng>> matchPairs(List<RoadPair> pairs, RoadMode mode) async {
    final result = [
      for (final (p, _) in pairs) LatLng(p.latitude, p.longitude),
    ];
    final groups = <String, List<int>>{};
    for (var i = 0; i < pairs.length; i++) {
      final p = pairs[i].$1;
      final ids = keys(
        p.latitude - .00016,
        p.longitude - .00016,
        p.latitude + .00016,
        p.longitude + .00016,
        16,
      );
      if (ids.isNotEmpty) (groups[ids.join(',')] ??= []).add(i);
    }
    for (final group in groups.entries) {
      final packed = <Uint8List>[];
      for (final id in group.key.split(',')) {
        final bytes = await _bytes(id);
        if (bytes != null) packed.add(Uint8List.fromList(bytes));
      }
      if (packed.isEmpty) continue;
      final local = [for (final index in group.value) pairs[index]];
      final snapped = await compute(_project, (packed, local, mode));
      for (var k = 0; k < snapped.length; k++) {
        result[group.value[k]] = snapped[k];
      }
    }
    return result;
  }

  static List<LatLng> _project(
    (List<Uint8List>, List<(TrackPoint, TrackPoint)>, RoadMode) input,
  ) {
    final (data, pairs, mode) = input;
    final local = LocalRoads([
      for (final cell in _decode(data))
        for (final line in cell.lines) (modes: line.modes, line: line.points),
    ]);
    return [for (final (p, q) in pairs) local.project(p, q, mode)];
  }
}
