import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/services/map_aggregation.dart';

Expense _expense(
  double amount, {
  required double? latitude,
  required double? longitude,
  ExpenseCategory category = ExpenseCategory.food,
  DateTime? date,
  String description = 'row',
}) {
  return Expense(
    amount: amount,
    category: category,
    description: description,
    date: date ?? DateTime(2026, 10, 1),
    latitude: latitude,
    longitude: longitude,
  );
}

void main() {
  group('transaction points', () {
    test('keeps only spending with a usable coordinate', () {
      final rows = [
        _expense(100, latitude: 27.7, longitude: 85.3),
        _expense(999, latitude: null, longitude: null),
        _expense(50, latitude: 100, longitude: 85.3),
        Income(
          amount: 500,
          category: 'Salary',
          description: 'income',
          date: DateTime(2026, 10, 1),
          latitude: 27.7,
          longitude: 85.3,
        ),
      ];

      final points = MapAggregation.transactionPoints(rows);

      expect(points, hasLength(1));
      expect(points.single.weight, 100);
      expect(points.single.expense, isNotNull);
      expect(points.single.expense!.description, 'row');
    });

    test('filters by month and category', () {
      final rows = [
        _expense(
          100,
          latitude: 27.7,
          longitude: 85.3,
          date: DateTime(2026, 10, 1),
        ),
        _expense(
          200,
          latitude: 27.7,
          longitude: 85.3,
          date: DateTime(2026, 9, 1),
        ),
        _expense(
          300,
          latitude: 27.7,
          longitude: 85.3,
          category: ExpenseCategory.travel,
          date: DateTime(2026, 10, 2),
        ),
      ];

      final octoberFood = MapAggregation.transactionPoints(
        rows,
        month: DateTime(2026, 10),
        categories: {ExpenseCategory.food},
      );

      expect(octoberFood, hasLength(1));
      expect(octoberFood.single.weight, 100);
    });

    test('an empty ledger is an empty map', () {
      expect(MapAggregation.transactionPoints(const []), isEmpty);
      expect(MapAggregation.cluster(const []), isEmpty);
    });
  });

  group('grid clustering', () {
    test('points in one cell become one weighted centroid', () {
      final clusters = MapAggregation.cluster(const [
        MapPoint(latitude: 27.700, longitude: 85.300, weight: 100),
        MapPoint(latitude: 27.701, longitude: 85.301, weight: 50),
      ]);

      expect(clusters, hasLength(1));
      expect(clusters.single.count, 2);
      expect(clusters.single.total, 150);
      expect(clusters.single.latitude, closeTo(27.7005, 0.0001));
      expect(clusters.single.longitude, closeTo(85.3005, 0.0001));
      // The rows are carried, not just their total: the map's tap-through
      // sheet needs the descriptions and dates.
      expect(clusters.single.points, hasLength(2));
    });

    test('separate cells stay separate, heaviest first', () {
      final clusters = MapAggregation.cluster(const [
        MapPoint(latitude: 27.70, longitude: 85.30, weight: 100),
        MapPoint(latitude: 27.80, longitude: 85.40, weight: 300),
      ]);

      expect(clusters, hasLength(2));
      expect(clusters.first.total, 300);
      expect(clusters.last.total, 100);
    });

    test('a bad coordinate is dropped, not used as a cluster', () {
      final clusters = MapAggregation.cluster(const [
        MapPoint(latitude: 120, longitude: 85.30, weight: 100),
        MapPoint(latitude: 27.70, longitude: 200, weight: 100),
      ]);

      expect(clusters, isEmpty);
    });
  });
}
