import "dart:typed_data";
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:isolate';

import 'package:latlong2/latlong.dart';
import 'package:path_provider/path_provider.dart';

import '../models/journey_track.dart';

enum RoadMode { walking, cycling, driving }

typedef LocalWay = ({int modes, List<LatLng> line});

/// A small, fixed public area. Neither the request nor the cache contains a
/// journey, the device's position or the names attached to any map objects.
class LocalRoads {
  static final uri = Uri.https('api.openstreetmap.org', '/api/0.6/map.json', {
    'bbox': '85.319,27.665,85.331,27.679',
  });
  static Future<File> file() async => File(
    '${(await getApplicationSupportDirectory()).path}/patan-roads-v1.json',
  );
  static Future<int> download() async {
    final target = await file();
    final temp = File('${target.path}.part');
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..userAgent = 'TbrnCarry/2.0 (Patan roads pilot)';
    try {
      final request = await client.getUrl(uri);
      request.followRedirects = false;
      final response = await request.close().timeout(
        const Duration(seconds: 25),
      );
      if (response.statusCode != 200) {
        throw const HttpException('Roads unavailable');
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(const Duration(seconds: 20))) {
        if (bytes.length + chunk.length > 18000000) {
          throw const FormatException('Too large');
        }
        bytes.add(chunk);
      }
      final raw = bytes.takeBytes();
      final packed = await Isolate.run(() => pack(utf8.decode(raw)));
      await temp.writeAsString(packed, flush: true);
      await temp.rename(target.path);
      return raw.length;
    } finally {
      client.close(force: true);
      if (await temp.exists()) await temp.delete();
    }
  }

  static String pack(String raw) {
    final elements = (jsonDecode(raw)['elements'] as List).cast<Map>();
    final nodes = {
      for (final e in elements)
        if (e['type'] == 'node') e['id']: [e['lat'], e['lon']],
    };
    final output = <List>[];
    for (final e in elements) {
      if (e['type'] != 'way') continue;
      final t = e['tags'] as Map?;
      if (t == null ||
          t['area'] == 'yes' ||
          ['private', 'no'].contains(t['access'])) {
        continue;
      }
      final type = t['highway'];
      var mask = switch (type) {
        'steps' || 'footway' || 'pedestrian' => 1,
        'cycleway' => 2,
        'path' || 'bridleway' => 3,
        'motorway' || 'motorway_link' || 'trunk' || 'trunk_link' => 4,
        'primary' ||
        'secondary' ||
        'tertiary' ||
        'unclassified' ||
        'residential' ||
        'service' ||
        'living_street' ||
        'track' ||
        'road' ||
        'primary_link' ||
        'secondary_link' ||
        'tertiary_link' => 7,
        _ => 0,
      };
      if (mask == 0) continue;
      for (final entry in {
        'foot': 1,
        'bicycle': 2,
        'motor_vehicle': 4,
      }.entries) {
        final access = t[entry.key];
        if (['no', 'private'].contains(access)) {
          mask &= ~entry.value;
        }
        if (['yes', 'designated'].contains(access)) {
          mask |= entry.value;
        }
      }
      final line = [for (final id in e['nodes'] as List) nodes[id]];
      if (mask != 0 && line.length >= 2 && !line.contains(null)) {
        output.add([mask, line]);
      }
    }
    if (output.isEmpty) throw const FormatException('No roads');
    return jsonEncode(output);
  }

  LocalRoads(this.ways) {
    for (final way in ways) {
      for (var i = 1; i < way.line.length; i++) {
        final a = way.line[i - 1], b = way.line[i];
        final cells = math.max(
          ((a.latitude - b.latitude).abs() * 4000).ceil(),
          ((a.longitude - b.longitude).abs() * 4000).ceil(),
        );
        if (cells > 300 || cells == 0) continue;
        for (var j = 0; j <= cells; j++) {
          final key = (
            ((a.latitude + (b.latitude - a.latitude) * j / cells) * 2000)
                .floor(),
            ((a.longitude + (b.longitude - a.longitude) * j / cells) * 2000)
                .floor(),
          );
          (_grid[key] ??= {}).add((way.modes, a, b));
        }
      }
    }
  }
  factory LocalRoads.read(String packed) => LocalRoads([
    for (final e in jsonDecode(packed) as List)
      (
        modes: e[0] as int,
        line: [
          for (final pair in e[1] as List)
            LatLng((pair[0] as num).toDouble(), (pair[1] as num).toDouble()),
        ],
      ),
  ]);
  final List<LocalWay> ways;
  final _grid = <(int, int), Set<(int, LatLng, LatLng)>>{};

  /// Require a nearby, similarly directed segment and reject competing
  /// parallel streets. No new track points, route interpolation or gap joins.
  LatLng project(TrackPoint p, TrackPoint neighbour, RoadMode mode) {
    final raw = LatLng(p.latitude, p.longitude);
    final error = p.accuracy;
    if (error == null ||
        !error.isFinite ||
        error <= 0 ||
        error > 22 ||
        (p.at.difference(neighbour.at).inSeconds).abs() > 40) {
      return raw;
    }
    const x = 98600.0, y = 111200.0;
    final dx = (neighbour.longitude - p.longitude) * x,
        dy = (neighbour.latitude - p.latitude) * y;
    final length = math.sqrt(dx * dx + dy * dy);
    if (length < 3 || length > 110) return raw;
    final lat = (p.latitude * 2000).floor(), lon = (p.longitude * 2000).floor();
    final candidates = <(double, LatLng)>[];
    for (var i = lat - 1; i <= lat + 1; i++) {
      for (var j = lon - 1; j <= lon + 1; j++) {
        final edges = _grid[(i, j)];
        if (edges == null) continue;
        for (final (mask, a, b) in edges) {
          if (mask & (1 << mode.index) == 0) continue;
          final ax = (a.longitude - p.longitude) * x,
              ay = (a.latitude - p.latitude) * y;
          final vx = (b.longitude - a.longitude) * x,
              vy = (b.latitude - a.latitude) * y;
          final d = vx * vx + vy * vy;
          if (d < 1) continue;
          final alignment = (vx * dx + vy * dy).abs() / (length * math.sqrt(d));
          if (alignment < .84) continue;
          final t = -(ax * vx + ay * vy) / d;
          if (t < 0 || t > 1) continue;
          final u = ax + vx * t, v = ay + vy * t;
          final dist = math.sqrt(u * u + v * v);
          if (dist > math.min(12, math.max(3, error))) continue;
          candidates.add((
            dist + 5 * (1 - alignment),
            LatLng(p.latitude + v / y, p.longitude + u / x),
          ));
        }
      }
    }
    candidates.sort((a, b) => a.$1.compareTo(b.$1));
    if (candidates.isEmpty) return raw;
    final best = candidates.first;
    for (final c in candidates.skip(1)) {
      if (c.$1 - best.$1 > 2.5) break;
      if ((c.$2.latitude - best.$2.latitude).abs() * y > 2 ||
          (c.$2.longitude - best.$2.longitude).abs() * x > 2) {
        return raw;
      }
    }
    return best.$2;
  }

  List<List<LatLng>> match(JourneyTrack track, RoadMode mode) => [
    for (final segment in track.segments())
      [
        for (var i = 0; i < segment.length; i++)
          if (segment.length < 2)
            LatLng(segment[i].latitude, segment[i].longitude)
          else
            project(
              segment[i],
              segment[i + 1 < segment.length ? i + 1 : i - 1],
              mode,
            ),
      ],
  ];
}
