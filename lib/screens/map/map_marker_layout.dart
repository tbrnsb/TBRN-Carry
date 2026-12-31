import 'dart:math' as math;

import 'package:daily_companion/services/map_aggregation.dart';

/// The kinds of RECORD the map can draw.
///
/// The phone's own position is deliberately not one of them: it is "you", not
/// something that was recorded, so it is never merged into a group.
enum MapRecordKind { spending, place, stop, photo }

/// One display entry on the map, before grouping.
///
/// [count] is how many records the entry stands for: a spending cluster can
/// hold several expenses, while a place, stop or photo is always one row.
/// [payload] is the screen's own object (a MapCluster, Location, JourneyStop or
/// photo pin); this file never looks inside it, so the grouping stays pure.
class MapRecord {
  const MapRecord({
    required this.kind,
    required this.latitude,
    required this.longitude,
    required this.count,
    required this.payload,
    required this.keyIndex,
  });

  final MapRecordKind kind;
  final double latitude;
  final double longitude;
  final int count;
  final Object payload;

  /// The entry's position in its own layer's list, kept so a singleton keeps
  /// its existing typed marker key (`map-spend-marker-0`, ...) even after the
  /// other layers have been grouped.
  final int keyIndex;
}

/// One rendered record marker: either a single typed marker or a count marker
/// standing for several entries.
class MapRecordGroup {
  const MapRecordGroup({
    required this.entries,
    required this.latitude,
    required this.longitude,
  });

  final List<MapRecord> entries;
  final double latitude;
  final double longitude;

  /// True when the group draws one typed marker rather than a count marker.
  bool get isSingle => entries.length == 1;

  MapRecord get single => entries.single;

  /// The records this marker stands for, across all of its entries.
  int get count => entries.fold<int>(0, (sum, entry) => sum + entry.count);
}

/// Display-only grouping for the map's record markers.
///
/// [MapAggregation] answers "which records are in this cell"; that grid is
/// fixed in degrees, so two cells can still land within a few pixels of each
/// other at low zoom and draw overlapping circles. The other layers have no
/// grid at all: a saved place, a journey stop and a photo can sit on the same
/// doorstep and used to draw three circles on top of each other. This groups
/// EVERY record type by how far apart the markers appear at the current zoom,
/// and merges the ones a finger could not tell apart. Nothing here reads a
/// provider, a tile or a BuildContext, so it is tested without a widget.
class MapMarkerLayout {
  MapMarkerLayout._();

  /// The gap a marker needs, in logical pixels. A 36dp circle plus breathing
  /// room; a merged marker uses the same circle, so the spacing is uniform.
  static const double separationPixels = 48;

  /// OSM's tile edge, in pixels. The whole slippy-map maths hangs off it.
  static const double tileSize = 256;

  /// Zoom is clamped to the range the map actually uses. Below 1 the whole
  /// world is a few pixels; above 20 a degree is wider than a street.
  static const double minZoom = 1;
  static const double maxZoom = 20;

  /// How far apart two markers must be, in DEGREES, at [zoom].
  ///
  /// One pixel is `360 / (256 * 2^zoom)` degrees at the equator, so this is
  /// the marker gap in pixels converted into the map's own units. Longitude is
  /// compared with the cosine of the latitude in the grouping, so the
  /// separation stays roughly circular away from the equator.
  static double separationDegrees(double zoom) {
    final safe = zoom.clamp(minZoom, maxZoom).toDouble();
    return separationPixels * 360 / (tileSize * math.pow(2, safe));
  }

  /// [clusters] merged until no two are closer than one marker gap at [zoom].
  ///
  /// Repeated pairwise merging, not one pass: merging two clusters moves the
  /// surviving centroid, which can bring it within reach of a third. The loop
  /// ends when a full pass finds nothing left to merge, so the returned list
  /// is guaranteed to be pairwise separated at that zoom.
  static List<MapCluster> groupForZoom(List<MapCluster> clusters, double zoom) {
    if (clusters.length < 2) return List<MapCluster>.of(clusters);
    final threshold = separationDegrees(zoom);
    final groups = List<MapCluster>.of(clusters);

    var merged = true;
    while (merged) {
      merged = false;
      for (var i = 0; i < groups.length && !merged; i++) {
        for (var j = i + 1; j < groups.length; j++) {
          if (_degreesBetween(groups[i], groups[j]) < threshold) {
            groups[i] = _merge(groups[i], groups[j]);
            groups.removeAt(j);
            merged = true;
            break;
          }
        }
      }
    }

    groups.sort((a, b) => b.total.compareTo(a.total));
    return groups;
  }

  /// Every [records] entry merged until no two markers are closer than one
  /// marker gap at [zoom], across ALL record types.
  ///
  /// The same repeated pairwise merge as [groupForZoom], weighted by record
  /// count so a merged marker sits in the middle of the records rather than
  /// being dragged toward one expensive cluster. Returned groups are pairwise
  /// separated at [zoom], and no entry is ever dropped.
  static List<MapRecordGroup> groupRecords(
    List<MapRecord> records,
    double zoom,
  ) {
    final groups = [
      for (final record in records)
        MapRecordGroup(
          entries: [record],
          latitude: record.latitude,
          longitude: record.longitude,
        ),
    ];
    if (groups.length < 2) return groups;

    final threshold = separationDegrees(zoom);
    var merged = true;
    while (merged) {
      merged = false;
      for (var i = 0; i < groups.length && !merged; i++) {
        for (var j = i + 1; j < groups.length; j++) {
          if (_groupDegreesBetween(groups[i], groups[j]) < threshold) {
            groups[i] = _mergeGroups(groups[i], groups[j]);
            groups.removeAt(j);
            merged = true;
            break;
          }
        }
      }
    }

    groups.sort((a, b) => b.count.compareTo(a.count));
    return groups;
  }

  /// The distance in degrees, with longitude scaled by the latitude's cosine.
  static double _degreesBetween(MapCluster a, MapCluster b) =>
      _degrees(a.latitude, a.longitude, b.latitude, b.longitude);

  static double _groupDegreesBetween(MapRecordGroup a, MapRecordGroup b) =>
      _degrees(a.latitude, a.longitude, b.latitude, b.longitude);

  static double _degrees(double aLat, double aLng, double bLat, double bLng) {
    final dLat = aLat - bLat;
    final dLng = (aLng - bLng) * math.cos(aLat * math.pi / 180);
    return math.sqrt(dLat * dLat + dLng * dLng);
  }

  /// One cluster at the count-weighted centre of [a] and [b].
  ///
  /// Weighted by count rather than by money: the marker's POSITION should sit
  /// in the middle of the records, not be pulled toward the expensive one.
  static MapCluster _merge(MapCluster a, MapCluster b) {
    final count = a.count + b.count;
    final aWeight = a.count / count;
    final bWeight = b.count / count;
    return MapCluster(
      latitude: a.latitude * aWeight + b.latitude * bWeight,
      longitude: a.longitude * aWeight + b.longitude * bWeight,
      total: a.total + b.total,
      count: count,
      points: [...a.points, ...b.points],
    );
  }

  /// One group at the count-weighted centre of [a] and [b].
  static MapRecordGroup _mergeGroups(MapRecordGroup a, MapRecordGroup b) {
    final count = a.count + b.count;
    final aWeight = a.count / count;
    final bWeight = b.count / count;
    return MapRecordGroup(
      entries: [...a.entries, ...b.entries],
      latitude: a.latitude * aWeight + b.latitude * bWeight,
      longitude: a.longitude * aWeight + b.longitude * bWeight,
    );
  }
}
