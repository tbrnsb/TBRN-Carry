import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/models/index.dart';

SavingsGoal _goal({
  SavingsPeriod period = SavingsPeriod.month,
  double target = 1000,
  bool isActive = true,
}) {
  return SavingsGoal(
    id: 'goal-1',
    name: 'Rainy day',
    period: period,
    targetAmount: target,
    isActive: isActive,
    createdAt: DateTime(2024, 1, 1),
    updatedAt: DateTime(2024, 1, 2),
  );
}

void main() {
  group('a savings goal survives storage', () {
    test('every field round-trips', () {
      final goal = _goal(period: SavingsPeriod.year, target: 25000);
      final restored = SavingsGoal.fromJson(goal.toJson());

      expect(restored.id, goal.id);
      expect(restored.name, goal.name);
      expect(restored.period, SavingsPeriod.year);
      expect(restored.targetAmount, 25000);
      expect(restored.isActive, isTrue);
      expect(restored.createdAt, goal.createdAt);
      expect(restored.updatedAt, goal.updatedAt);
    });

    test('an inactive goal stays inactive', () {
      final restored = SavingsGoal.fromJson(_goal(isActive: false).toJson());
      expect(restored.isActive, isFalse);
    });

    test('a record written before a field existed still reads back', () {
      // `isActive` and the timestamps are the fields a future or older record
      // could be missing. A missing active flag must mean ACTIVE: the row was
      // a goal, and hiding it would look like data loss.
      final restored = SavingsGoal.fromJson({
        'id': 'legacy',
        'name': 'Old goal',
        'period': 'day',
        'targetAmount': 50,
      });

      expect(restored.isActive, isTrue);
      expect(restored.period, SavingsPeriod.day);
      expect(restored.createdAt, isNotNull);
      expect(restored.updatedAt, isNotNull);
    });

    test('an unknown period does not lose the goal', () {
      final restored = SavingsGoal.fromJson({
        'id': 'future',
        'name': 'Future goal',
        'period': 'quarter',
        'targetAmount': 500,
      });

      expect(restored.period, SavingsPeriod.month);
    });
  });

  group('period boundaries are local', () {
    test('a day starts at local midnight and ends at the next one', () {
      final window = SavingsPeriod.day.window(DateTime(2024, 1, 15, 18, 30));

      expect(window.start, DateTime(2024, 1, 15));
      expect(window.end, DateTime(2024, 1, 16));
    });

    test('a month starts on the first and ends on the first of the next', () {
      final window = SavingsPeriod.month.window(DateTime(2024, 1, 15));

      expect(window.start, DateTime(2024, 1));
      expect(window.end, DateTime(2024, 2));
    });

    test('a December month crosses the year boundary without arithmetic', () {
      final window = SavingsPeriod.month.window(DateTime(2024, 12, 31));

      expect(window.start, DateTime(2024, 12));
      expect(window.end, DateTime(2025, 1));
    });

    test('a year is the whole calendar year', () {
      final window = SavingsPeriod.year.window(DateTime(2024, 7, 4));

      expect(window.start, DateTime(2024));
      expect(window.end, DateTime(2025));
    });

    test('a day window is half open at both ends', () {
      final window = SavingsPeriod.day.window(DateTime(2024, 1, 15));

      bool inside(DateTime at) =>
          !at.isBefore(window.start) && at.isBefore(window.end);

      expect(inside(DateTime(2024, 1, 15)), isTrue);
      expect(inside(DateTime(2024, 1, 15, 23, 59, 59)), isTrue);
      expect(inside(DateTime(2024, 1, 14, 23, 59, 59)), isFalse);
      expect(inside(DateTime(2024, 1, 16)), isFalse);
    });
  });

  group('progress is honest about saved money', () {
    test('half the target reads 50 percent', () {
      final progress = SavingsProgress.forGoal(
        _goal(target: 1000),
        saved: 500,
        now: DateTime(2024, 1, 15),
      );

      expect(progress.percent, 50);
      expect(progress.displayedPercent, 50);
      expect(progress.isReached, isFalse);
    });

    test(
      'saving more than the target clamps the percentage, not the money',
      () {
        final progress = SavingsProgress.forGoal(
          _goal(target: 1000),
          saved: 1500,
          now: DateTime(2024, 1, 15),
        );

        expect(progress.saved, 1500);
        expect(progress.percent, 100);
        expect(progress.displayedPercent, 100);
        expect(progress.isReached, isTrue);
      },
    );

    test('a negative saved amount clamps the bar but is still negative', () {
      final progress = SavingsProgress.forGoal(
        _goal(target: 1000),
        saved: -250,
        now: DateTime(2024, 1, 15),
      );

      expect(progress.saved, -250);
      expect(progress.percent, 0);
      expect(progress.displayedPercent, 0);
      expect(progress.isNegative, isTrue);
      expect(progress.isReached, isFalse);
    });

    test('a zero target is zero percent rather than a division by zero', () {
      final progress = SavingsProgress.forGoal(
        _goal(target: 0),
        saved: 500,
        now: DateTime(2024, 1, 15),
      );

      expect(progress.hasTarget, isFalse);
      expect(progress.percent, 0);
      expect(progress.displayedPercent, 0);
      expect(progress.isReached, isFalse);
    });

    test('a negative target behaves like no target', () {
      final progress = SavingsProgress.forGoal(
        _goal(target: -100),
        saved: 50,
        now: DateTime(2024, 1, 15),
      );

      expect(progress.hasTarget, isFalse);
      expect(progress.percent, 0);
    });

    test('the displayed percentage never rounds up to a hundred early', () {
      final progress = SavingsProgress.forGoal(
        _goal(target: 1000),
        saved: 999.6,
        now: DateTime(2024, 1, 15),
      );

      expect(progress.percent, closeTo(99.96, 0.001));
      expect(
        progress.displayedPercent,
        99,
        reason: 'a bar at 99.96 percent must not claim the target was reached',
      );
    });
  });

  group('month pace', () {
    test('expected is the target prorated by day of month', () {
      final goal = _goal(target: 3100, period: SavingsPeriod.month);
      final progress = SavingsProgress.forGoal(
        goal,
        saved: 1500,
        now: DateTime(2024, 1, 15),
      );

      // January has 31 days; half way through the month, half the target.
      expect(progress.expected, closeTo(1500, 0.001));
      expect(progress.onTrack, isTrue);
    });

    test('saved below the pace is behind', () {
      final progress = SavingsProgress.forGoal(
        _goal(target: 3100, period: SavingsPeriod.month),
        saved: 1000,
        now: DateTime(2024, 1, 15),
      );

      expect(progress.onTrack, isFalse);
    });

    test('the expected figure is in money, not a ratio', () {
      final progress = SavingsProgress.forGoal(
        _goal(target: 3100, period: SavingsPeriod.month),
        saved: 0,
        now: DateTime(2024, 1, 10),
      );

      expect(progress.expected, closeTo(1000, 0.001));
    });

    test('day and year goals have no month pace', () {
      for (final period in [SavingsPeriod.day, SavingsPeriod.year]) {
        final progress = SavingsProgress.forGoal(
          _goal(target: 1000, period: period),
          saved: 0,
          now: DateTime(2024, 1, 15),
        );
        expect(progress.expected, isNull, reason: '${period.name} has no pace');
        expect(progress.onTrack, isNull);
      }
    });

    test('the last day of the month expects the whole target', () {
      final progress = SavingsProgress.forGoal(
        _goal(target: 3100, period: SavingsPeriod.month),
        saved: 3000,
        now: DateTime(2024, 1, 31),
      );

      expect(progress.expected, closeTo(3100, 0.001));
      expect(progress.onTrack, isFalse);
    });

    test('February uses its own number of days', () {
      final progress = SavingsProgress.forGoal(
        _goal(target: 2900, period: SavingsPeriod.month),
        saved: 1400,
        now: DateTime(2024, 2, 14),
      );

      // 2024 is a leap year: 29 days.
      expect(progress.expected, closeTo(1400, 0.001));
      expect(progress.onTrack, isTrue);
    });
  });
}
