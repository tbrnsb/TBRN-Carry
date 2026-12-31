import 'dart:math' as math;

import '../utils/civil_calendar.dart';
import 'index.dart';
import 'money_plan.dart';
import 'schedule.dart';

/// All figures use minor units. Only commitments due before the next
/// budget window count. Overdue occurrences stay here until handled.
class SpendingForecast {
  SpendingForecast(this.money, Iterable<Schedule> schedules, DateTime today)
    : days = math.max(1, daysBetween(today, money.window.end)) {
    final due = <String, int>{};
    for (final schedule in schedules) {
      if (schedule.payday || schedule.currency != money.plan.currency) continue;
      for (final row in schedule.through(shiftDay(money.window.end, -1))) {
        if (row.handled) continue;
        bills += row.minor;
        due.update(
          schedule.categoryId,
          (n) => n + row.minor,
          ifAbsent: () => row.minor,
        );
        commitments.add(row);
      }
    }
    commitments.sort((a, b) => a.due.compareTo(b.due));
    for (final entry in money.categories.entries) {
      final available = math.max(0, entry.value.left);
      final held = math.min(available, due[entry.key] ?? 0);
      reserved += held;
      // A category can have more assigned than the cash left after
      // bills in other categories. Cap the purchase quote, not the ledger.
      funds[entry.key] = math.min(available - held, spendable);
    }
  }
  final MoneySnapshot money;
  final int days;
  final commitments = <Occurrence>[];
  final funds = <String, int>{};
  int bills = 0, reserved = 0;
  int get flexible => math.max(0, money.free - (bills - reserved));
  int get perDay => flexible ~/ days;

  // Money held by matching categories plus the part of free cash earmarked
  // for unpaid commitments. Never count more than the cash actually available.
  int get coveredBills => math.max(
    0,
    math.min(
      money.everyday,
      math.min(bills, reserved + math.max(0, money.free)),
    ),
  );

  int displacedBy(SpendingForecast next) => math.max(
    0,
    math.max(reserved - next.reserved, coveredBills - next.coveredBills),
  );
  int after(int cost) => money.everyday - cost;
  int needed(int cost) => math.max(0, bills - after(cost));
  int get spendable => math.max(0, money.everyday - bills);
}

/// The period limit and spend use the same window as the Budgets screen.
/// A trip crossing a boundary gets a new pace for the next period.
class TripPace {
  const TripPace(this.remaining, this.days);
  final int remaining, days;
  int get perDay => days == 0 ? 0 : math.max(0, remaining) ~/ days;
  factory TripPace.calculate({
    required DateTime today,
    required DateTime start,
    required DateTime end,
    required BudgetPeriod period,
    required int limit,
    required int spent,
  }) {
    final first = dayOnly(start.isAfter(today) ? start : today);
    final until = period.window(first).end;
    final last = shiftDay(end, 1);
    return TripPace(
      limit - spent,
      math.max(0, daysBetween(first, last.isBefore(until) ? last : until)),
    );
  }
}

/// Whitelist reusable details. The original receipt, payment source,
/// coordinates and shared-trip associations never become the new entry.
Transaction repeatDraft(
  Transaction source,
  DateTime today, {
  bool keepPlace = true,
}) {
  final custom = source.customCategoryId == null
      ? null
      : CategoryRegistry.customById(source.customCategoryId!);
  return switch (source) {
    Expense e => Expense(
      amount: e.amount,
      amountInMinorUnits: e.amountInMinorUnits,
      currency: e.currency,
      category: e.category,
      description: e.description,
      customCategoryName: custom?.name ?? e.customCategoryName,
      customCategoryId: e.customCategoryId,
      paymentMethod: e.paymentMethod,
      locationId: keepPlace ? e.locationId : null,
      destinationLabel: e.destinationLabel,
      date: today,
    ),
    Income i => Income(
      amount: i.amount,
      amountInMinorUnits: i.amountInMinorUnits,
      currency: i.currency,
      category: i.category,
      description: i.description,
      customCategoryName: custom?.name ?? i.customCategoryName,
      customCategoryId: i.customCategoryId,
      paymentMethod: i.paymentMethod,
      locationId: keepPlace ? i.locationId : null,
      date: today,
    ),
  };
}
