import 'dart:math' as math;

import '../utils/civil_calendar.dart';

import 'package:uuid/uuid.dart';

/// Which window a savings target is measured over.
///
/// Three periods, matching a budget's lens but a different question: a budget
/// caps spending, a savings target names a net amount to keep.
enum SavingsPeriod { day, month, year }

extension SavingsPeriodX on SavingsPeriod {
  String get label => switch (this) {
    SavingsPeriod.day => 'Today',
    SavingsPeriod.month => 'This month',
    SavingsPeriod.year => 'This year',
  };

  /// Short form for a tab row.
  String get shortLabel => switch (this) {
    SavingsPeriod.day => 'Day',
    SavingsPeriod.month => 'Month',
    SavingsPeriod.year => 'Year',
  };

  /// The half-open local window `[start, end)` this period covers.
  ///
  /// Built from the [DateTime] constructor rather than by adding a
  /// `Duration(days: 1)`. A day is not always 24 hours: on a daylight-saving
  /// boundary the local day is 23 or 25 hours, and adding a fixed duration
  /// would put the end an hour off midnight. The constructor asks for the local
  /// calendar day, which is what "reset at local midnight" means.
  ({DateTime start, DateTime end}) window(DateTime anchor) {
    switch (this) {
      case SavingsPeriod.day:
        return (
          start: DateTime(anchor.year, anchor.month, anchor.day),
          end: DateTime(anchor.year, anchor.month, anchor.day + 1),
        );
      case SavingsPeriod.month:
        return BudgetCalendar.current.window(anchor);
      case SavingsPeriod.year:
        return (start: DateTime(anchor.year), end: DateTime(anchor.year + 1));
    }
  }
}

/// One savings target: how much to keep, over which window.
///
/// This is a target, not a pot. Nothing is moved or ring-fenced; progress is
/// measured from the ledger as net saved (income minus expenses), which is why
/// the UI labels the figure rather than implying a transfer.
class SavingsGoal {
  SavingsGoal({
    String? id,
    required this.name,
    required this.period,
    required this.targetAmount,
    this.isActive = true,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : id = id ?? const Uuid().v4(),
       createdAt = createdAt ?? DateTime.now(),
       updatedAt = updatedAt ?? DateTime.now();

  final String id;
  final String name;
  final SavingsPeriod period;

  /// The net amount to save by the end of [period].
  final double targetAmount;

  /// One goal is active per period. Replaced goals stay on disk, inactive, so a
  /// replacement is reversible by editing rather than re-typing.
  final bool isActive;

  final DateTime createdAt;
  final DateTime updatedAt;

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'period': period.name,
      'targetAmount': targetAmount,
      'isActive': isActive,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
    };
  }

  factory SavingsGoal.fromJson(Map<String, dynamic> json) {
    final rawTarget = json['targetAmount'];
    return SavingsGoal(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      // An unknown period belongs to a future build. Reading it as month keeps
      // the goal visible and editable instead of dropping the record.
      period: _periodNamed(json['period']?.toString()) ?? SavingsPeriod.month,
      targetAmount: rawTarget is num ? rawTarget.toDouble() : 0,
      // Absent means active: the row existed as a goal, and a missing flag from
      // an older record is not a reason to hide it.
      isActive: json['isActive'] != false,
      createdAt: _dateOrNow(json['createdAt']),
      updatedAt: _dateOrNow(json['updatedAt']),
    );
  }

  SavingsGoal copyWith({
    String? name,
    SavingsPeriod? period,
    double? targetAmount,
    bool? isActive,
    DateTime? updatedAt,
  }) {
    return SavingsGoal(
      id: id,
      name: name ?? this.name,
      period: period ?? this.period,
      targetAmount: targetAmount ?? this.targetAmount,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  static SavingsPeriod? _periodNamed(String? name) {
    for (final period in SavingsPeriod.values) {
      if (period.name == name) return period;
    }
    return null;
  }

  static DateTime _dateOrNow(Object? raw) {
    if (raw is String) {
      final parsed = DateTime.tryParse(raw);
      if (parsed != null) return parsed;
    }
    return DateTime.now();
  }
}

/// A goal measured against what has actually been saved in its window.
///
/// A value rather than a widget computation, so the percentage, the pace and
/// the screen all read the same numbers and the tests can exercise the rules
/// without pumping a frame.
class SavingsProgress {
  const SavingsProgress({
    required this.goal,
    required this.saved,
    required this.window,
    this.expected,
  });

  /// Measures [goal] against [saved] as of [now].
  ///
  /// [saved] is passed in rather than read here: the ledger is the one place
  /// that knows the shared-trip rule, and a progress object that fetched its own
  /// total would be a second place to remember it.
  factory SavingsProgress.forGoal(
    SavingsGoal goal, {
    required double saved,
    DateTime? now,
  }) {
    final anchor = now ?? DateTime.now();
    final window = goal.period.window(anchor);

    // Pace exists only for a month: "on track" on a day is a binary already, and
    // on a year a straight-line pace would be a claim about seasonality the app
    // cannot support.
    double? expected;
    if (goal.period == SavingsPeriod.month) {
      final daysInMonth = daysBetween(window.start, window.end);
      expected =
          goal.targetAmount *
          (daysBetween(window.start, anchor) + 1) /
          daysInMonth;
    }

    return SavingsProgress(
      goal: goal,
      saved: saved,
      window: window,
      expected: expected,
    );
  }

  final SavingsGoal goal;
  final double saved;
  final ({DateTime start, DateTime end}) window;

  /// The amount that should have been saved by now for a month goal. Null for
  /// day and year goals.
  final double? expected;

  double get target => goal.targetAmount;

  /// A non-positive target is not a target. Shown as unset rather than as a
  /// permanently reached zero.
  bool get hasTarget => target > 0;

  /// Bar fill, clamped to 0..1. Negative saved draws an empty bar, and the
  /// amount itself is still shown honestly by [saved].
  double get ratio => hasTarget ? (saved / target).clamp(0.0, 1.0) : 0;

  /// The clamped percentage, exactly as the model defines it.
  double get percent => ratio * 100;

  /// What the label says.
  ///
  /// Floored below 100 so a bar at 99.96 percent cannot read "100%" while the
  /// goal is still unreached. At or above the target it is exactly 100.
  int get displayedPercent => percent >= 100 ? 100 : percent.floor();

  bool get isNegative => saved < 0;

  bool get isReached => hasTarget && saved >= target;

  /// True when the month's saved amount has kept up with its pace. Null when
  /// the period has no pace.
  bool? get onTrack => expected == null ? null : saved >= expected!;

  /// Money still to save, never negative. Zero once reached.
  double get remaining => hasTarget ? math.max(0, target - saved) : 0;
}
