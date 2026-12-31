import 'package:daily_companion/models/index.dart';

/// One weighted point on the map: a transaction with coordinates.
class MapPoint {
  const MapPoint({
    required this.latitude,
    required this.longitude,
    required this.weight,
    this.label,
    this.expense,
  });

  final double latitude;
  final double longitude;
  final double weight;
  final String? label;

  /// The row this point came from, when it has one.
  ///
  /// The marker and its "Spending here" sheet need the description, date and
  /// amount; carrying the row is cheaper and less error-prone than looking it
  /// up again by id from a provider that may have moved on.
  final Expense? expense;
}

/// A grid cell's spending, at the centroid of the points that landed in it.
class MapCluster {
  const MapCluster({
    required this.latitude,
    required this.longitude,
    required this.total,
    required this.count,
    this.points = const [],
  });

  final double latitude;
  final double longitude;
  final double total;
  final int count;

  /// Every point in the cell, for the tap-through sheet.
  final List<MapPoint> points;
}

/// Pure aggregation for the optional map.
///
/// Kept out of the screen so it can be tested without a tile provider, a
/// BuildContext, or a network. The map is an OPTIONAL feature; its maths should
/// not depend on the thing that is allowed to be broken.
class MapAggregation {
  MapAggregation._();

  /// The default grid cell, in degrees. About 1.1 km at the equator, which is
  /// coarse enough that a city does not become a thousand markers and fine
  /// enough that two neighbourhoods are still two clusters.
  static const double defaultCell = 0.01;

  /// Groups [points] by a lat/lng grid and returns the cells with the most
  /// spending first.
  static List<MapCluster> cluster(
    Iterable<MapPoint> points, {
    double cellSize = defaultCell,
  }) {
    if (cellSize <= 0) return const [];
    final cells = <String, _Cell>{};

    for (final point in points) {
      if (!_isValid(point.latitude, point.longitude)) continue;
      final latCell = (point.latitude / cellSize).floor();
      final lngCell = (point.longitude / cellSize).floor();
      final cell = cells.putIfAbsent('$latCell:$lngCell', _Cell.new);
      cell
        ..total += point.weight
        ..count += 1
        ..latSum += point.latitude
        ..lngSum += point.longitude
        ..points.add(point);
    }

    final clusters = [
      for (final cell in cells.values)
        MapCluster(
          latitude: cell.latSum / cell.count,
          longitude: cell.lngSum / cell.count,
          total: cell.total,
          count: cell.count,
          points: List.unmodifiable(cell.points),
        ),
    ]..sort((a, b) => b.total.compareTo(a.total));
    return clusters;
  }

  /// The spending points the map should draw.
  ///
  /// [transactions] must already be the caller's ledger (live rows, my-ledger
  /// rule). This function only applies the map's own questions: is there a
  /// coordinate, is it in [month], is it in [categories], and is it spending?
  /// Income has no expense category and is not part of the spending heatmap.
  static List<MapPoint> transactionPoints(
    Iterable<Transaction> transactions, {
    DateTime? month,
    Set<ExpenseCategory>? categories,
  }) {
    final points = <MapPoint>[];
    for (final transaction in transactions) {
      if (transaction is! Expense) continue;
      final latitude = transaction.latitude;
      final longitude = transaction.longitude;
      if (latitude == null || longitude == null) continue;
      if (!_isValid(latitude, longitude)) continue;
      if (month != null &&
          (transaction.date.year != month.year ||
              transaction.date.month != month.month)) {
        continue;
      }
      if (categories != null && !categories.contains(transaction.category)) {
        continue;
      }
      points.add(
        MapPoint(
          latitude: latitude,
          longitude: longitude,
          weight: transaction.amount,
          label: transaction.description,
          expense: transaction,
        ),
      );
    }
    return points;
  }

  static bool _isValid(double latitude, double longitude) =>
      latitude.isFinite &&
      longitude.isFinite &&
      latitude >= -90 &&
      latitude <= 90 &&
      longitude >= -180 &&
      longitude <= 180;
}

class _Cell {
  double total = 0;
  int count = 0;
  double latSum = 0;
  double lngSum = 0;
  final List<MapPoint> points = [];
}
