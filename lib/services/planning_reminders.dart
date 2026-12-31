import '../models/index.dart';
import '../models/schedule.dart';
import '../providers/budget_provider.dart';
import '../providers/transaction_provider.dart';
import '../utils/civil_calendar.dart';
import '../utils/format.dart';
import 'journey_start_reminder.dart';

class PlanningReminder {
  const PlanningReminder(
    this.key,
    this.at,
    this.title,
    this.body,
    this.route, {
    this.occurrence,
    this.journey = false,
  });
  final String key, title, body, route;
  final DateTime at;
  final Occurrence? occurrence;
  final bool journey;
  String get identity => '$key@${at.toIso8601String()}';
  String get payload {
    final uri = Uri.parse(route);
    return uri
        .replace(
          queryParameters: {...uri.queryParameters, 'reminder': identity},
        )
        .toString();
  }

  bool pending(DateTime now) => !at.isAfter(now);
  bool scheduleOnDevice(DateTime now, bool visible) =>
      at.isAfter(visible ? now.add(const Duration(minutes: 2)) : now);
}

/// Keep a due inexact alarm (or its delivered notification) on Android
/// until the app becomes visible or the underlying item is handled.
Set<String> alarmsToCancel({
  required Set<String> armed,
  required Iterable<PlanningReminder> reminders,
  required Set<String> desired,
  required bool visible,
  required DateTime now,
}) {
  final stale = armed.difference(desired);
  for (final r in reminders) {
    if (!visible && r.pending(now)) stale.remove(r.key);
    // JourneyProvider can also arm a new alarm from an explicit user tap.
    if (visible && r.journey && !r.scheduleOnDevice(now, true)) {
      stale.add(r.key);
    }
  }
  return stale;
}

/// A single ordering for the in-app queue and Android alarms. Completed
/// occurrences are excluded before deciding which surface owns a reminder.
List<PlanningReminder> planningReminders({
  required DateTime now,
  required Iterable<Schedule> schedules,
  required Iterable<Journey> trips,
  required Iterable<SavingsGoal> goals,
  required TransactionProvider ledger,
  required BudgetProvider budgets,
}) {
  final result = <PlanningReminder>[];
  for (final s in schedules) {
    if (s.leadDays == null || s.paused || s.cancelled) continue;
    for (final item in s.through(shiftDay(now, 366 + s.leadDays!))) {
      final at = item.remindAt;
      if (at == null) continue;
      result.add(
        PlanningReminder(
          item.key,
          at,
          s.name,
          s.debt
              ? '${s.payday ? "Collection" : "Repayment"} due ${AppFormat.shortDate(item.due)} · Tap to review your balance'
              : '${s.payday ? "Payday" : "Due"} · ${AppFormat.shortDate(item.due)}',
          'dailycompanion://bills/${Uri.encodeComponent(item.key)}',
          occurrence: item,
        ),
      );
    }
  }
  for (final trip in trips) {
    final lead = trip.startReminderLeadMinutes;
    if (!trip.startReminderEnabled ||
        lead == null ||
        lead <= 0 ||
        trip.isDraft ||
        trip.completed ||
        trip.endTime != null ||
        !trip.startTime.isAfter(now)) {
      continue;
    }
    result.add(
      PlanningReminder(
        journeyStartReminderId(trip.id),
        trip.startTime.subtract(Duration(minutes: lead)),
        journeyStartReminderTitle,
        '${trip.title} · ${AppFormat.time(trip.startTime)}',
        'dailycompanion://journey/${trip.id}',
        journey: true,
      ),
    );
  }
  for (final goal in goals.where((g) => g.isActive)) {
    var period = goal.period.window(now);
    final horizon = shiftDay(now, 366);
    // Future periods have no ledger entries yet. Re-evaluate today's net
    // on each write, without scanning the entire ledger for each future day.
    for (var i = 0; i <= 64; i++) {
      final last = shiftDay(period.end, -1);
      if (last.isAfter(horizon)) break;
      if (i > 0 ||
          ledger.netForWindow(period.start, period.end) < goal.targetAmount) {
        result.add(
          PlanningReminder(
            'saving-${goal.id}-${period.start.toIso8601String()}',
            DateTime(last.year, last.month, last.day, 9),
            goal.name,
            'Savings target due · ${AppFormat.shortDate(last)}',
            'dailycompanion://budgets?period=${goal.period.name}&anchor=${period.start.toIso8601String()}',
          ),
        );
      }
      period = goal.period.window(period.end);
    }
  }
  final money = ledger.money(at: now);
  if (money.active) {
    final plan = money.plan;
    final code = plan.currency.code;
    String format(int amount) => AppFormat.money(
      plan.currency.fromMinorUnits(amount),
      symbol: plan.currency.symbol,
    );
    void warning(String id, String name, int spent, int available) {
      if (spent <= 0 || available <= 0) return;
      final exhausted = spent >= available;
      if (exhausted
          ? !plan.warnEmpty
          : (!plan.warnNear || spent * 5 < available * 4)) {
        return;
      }
      result.add(
        PlanningReminder(
          'budget-plan-$code-$id-${exhausted ? 100 : 80}',
          money.window.start,
          exhausted ? '$name exhausted' : '$name · 80% spent',
          exhausted
              ? (spent == available
                    ? 'No money left.'
                    : 'Short by ${format(spent - available)}')
              : '${format(available - spent)} remaining.',
          'dailycompanion://plan',
        ),
      );
    }

    warning(
      'everyday',
      'Everyday money',
      money.spent,
      money.spent + money.everyday,
    );
    for (final e in money.categories.entries) {
      final label = CategoryRegistry.metaById(e.key)?.name ?? e.key;
      warning(e.key, label, e.value.spent, e.value.available);
    }
    if (plan.warnSavings && money.savingsUsed > 0) {
      result.add(
        PlanningReminder(
          'budget-plan-$code-savings',
          money.window.start,
          'Protected savings used',
          '${format(money.savingsUsed)} used this month. ${format(money.protected)} remains.',
          'dailycompanion://plan?savings=1',
        ),
      );
    }
    for (final e in plan.pots.entries) {
      final pot = e.value;
      final d = pot.deadline;
      if (d == null ||
          pot.target == null ||
          (money.pots[e.key] ?? 0) >= pot.target!) {
        continue;
      }
      result.add(
        PlanningReminder(
          'saving-pot-$code-${e.key}',
          DateTime(d.year, d.month, d.day, 9),
          pot.name,
          'Savings due · ${AppFormat.shortDate(d)}',
          'dailycompanion://plan?savings=1',
        ),
      );
    }
  }
  final indexes = <(BudgetPeriod, Currency), BudgetSpendIndex>{};
  for (final b in budgets.budgets) {
    final unit = b.isJourneyLevel
        ? budgets.tripCurrency(b.scope!, b.period, ledger.currency)
        : ledger.currency;
    final index = indexes.putIfAbsent((
      b.period,
      unit,
    ), () => ledger.spendIndex(period: b.period, anchor: now, currency: unit));
    final spent = b.isJourneyLevel
        ? index.forJourney(b.scope!)
        : b.label == allCategoriesKey
        ? index.total
        : index.forCategoryId(b.label);
    final limit = b.limit ?? 0;
    if (limit <= 0 || spent < limit * .8) continue;
    final label = b.isJourneyLevel
        ? trips.where((j) => j.id == b.scope).firstOrNull?.title ?? 'Trip'
        : b.label == allCategoriesKey
        ? 'Spending'
        : CategoryRegistry.metaById(b.label)?.name ?? b.label;
    final threshold = spent >= limit ? 100 : 80;
    result.add(
      PlanningReminder(
        'budget-${unit.code}-${b.storageKey}-$threshold',
        b.period.window(now).start,
        '$label budget',
        threshold == 100
            ? 'You reached your limit.'
            : 'You used at least 80% of your limit.',
        'dailycompanion://budgets?period=${b.period.name}&anchor=${b.period.window(now).start.toIso8601String()}',
      ),
    );
  }
  result.sort((a, b) => a.at.compareTo(b.at));
  return result;
}

/// The first day can be a short bridge between AD and BS budget months.
/// Include the most recent due reminder for people without Android alerts.
Iterable<PlanningReminder> reviewReminders({
  required DateTime now,
  required DateTime? enabledAt,
  required BudgetCalendar calendar,
  required bool hasRecords,
}) sync* {
  if (enabledAt == null || !hasRecords) return;
  var boundary = calendar.window(now).start;
  for (var i = 0; i <= 12; i++) {
    final at = DateTime(boundary.year, boundary.month, boundary.day, 9);
    if (!at.isBefore(enabledAt)) {
      final previous = shiftDay(
        boundary,
        -1,
      ).toIso8601String().split('T').first;
      yield PlanningReminder(
        'review-$previous',
        at,
        'Monthly review',
        'See how you spent and saved last month.',
        'dailycompanion://review/$previous',
      );
    }
    boundary = calendar.window(boundary).end;
  }
}
