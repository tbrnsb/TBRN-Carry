import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:clock/clock.dart';

import '../../providers/budget_provider.dart';
import '../../providers/transaction_provider.dart';
import '../../models/purchase_planning.dart';
import '../../utils/civil_calendar.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/screens/journeys/journey_detail_sheets.dart';
import 'package:daily_companion/screens/transactions/expense_detail_screen.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/widgets/widgets.dart';

/// The trip's headline: what it has cost, at Display 36/700.
///
/// The label is the small word; the number is the screen's one big figure.
/// Above zero it wears the expense pigment — the money went out — and at zero
/// it stays in primary ink, because "Rs. 0.00" is a fact rather than a loss.
class JourneySpentHero extends StatelessWidget {
  const JourneySpentHero({
    super.key,
    required this.spent,
    required this.currencySymbol,
  });

  final double spent;
  final String currencySymbol;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);

    return Column(
      key: const ValueKey('journey-spent-hero'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Spent',
          style: AppType.label(scheme).copyWith(color: tokens.textSecondary),
        ),
        const SizedBox(height: 2),
        AmountText(
          spent,
          key: const ValueKey('journey-spent-amount'),
          role: AmountRole.card,
          tone: spent > 0 ? AmountTone.negative : AmountTone.primary,
          symbol: currencySymbol,
        ),
      ],
    );
  }
}

/// The trip's expenses, oldest first, under a header that carries their total.
///
/// The rows are the app's one shared transaction row — the same 40dp tile and
/// the same amount column as Transactions and Overview. The newest expense is
/// LAST: the list reads as a history of the trip, and the latest thing that
/// happened is at the end of it.
class JourneySpendingSection extends StatelessWidget {
  const JourneySpendingSection({
    super.key,
    required this.journey,
    required this.expenses,
    required this.total,
    required this.currencySymbol,
  });

  final Journey journey;
  final List<Expense> expenses;
  final double total;
  final String currencySymbol;

  @override
  Widget build(BuildContext context) {
    return AppSection(
      key: const ValueKey('journey-spending'),
      title: 'Journey spending',
      trailing: InkWell(
        // The trip's spend is a door: it opens the expense list it is the
        // total of. The same key the old facts row carried, so the function
        // did not lose its call site when the row became a header.
        key: ValueKey('journey-spend-${journey.id}'),
        borderRadius: AppRadii.controlRadius,
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => JourneyExpensesScreen(journey: journey),
          ),
        ),
        child: AmountText(
          total,
          key: const ValueKey('journey-spending-total'),
          role: AmountRole.row,
          tone: total > 0 ? AmountTone.negative : AmountTone.primary,
          symbol: currencySymbol,
        ),
      ),
      children: [
        for (final expense in expenses)
          TransactionRow(
            key: ValueKey('journey-expense-${expense.id}'),
            transaction: expense,
            currencySymbol: currencySymbol,
            title: _journeyExpenseTitle(expense),
            meta: _journeyExpenseMeta(journey, expense),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => ExpenseDetailScreen(expense: expense),
              ),
            ),
          ),
      ],
    );
  }
}

String _journeyExpenseTitle(Expense expense) {
  final description = expense.description.trim();
  final category = expense.categoryMeta.name;
  return description.isEmpty || description == category
      ? category
      : description;
}

/// The second line: the category only when the title is a real description,
/// then when the money was spent.
///
/// On the start day of a multi-day trip the clock is the useful fact — the
/// header already states the date — so it reads `Food, 7:24 AM`. Any other
/// day keeps the app's short date. "The trip's day" is deliberately the START
/// day only; a multi-day trip names the date for everything after it, and the
/// start-day clock must not be taken as a per-day clock.
String _journeyExpenseMeta(Journey journey, Expense expense) {
  final description = expense.description.trim();
  final category = expense.categoryMeta.name;
  final hasRealDescription = description.isNotEmpty && description != category;
  final start = journey.startTime.toLocal();
  final at = expense.date.toLocal();
  final onTripDay =
      start.year == at.year && start.month == at.month && start.day == at.day;
  return [
    if (hasRealDescription) category,
    onTripDay
        ? AppFormat.time(expense.date)
        : AppFormat.shortDate(expense.date),
  ].join(', ');
}

class JourneyBudgetPace extends StatelessWidget {
  const JourneyBudgetPace({super.key, required this.journey});
  final Journey journey;
  @override
  Widget build(BuildContext context) {
    final budgets = context.watch<BudgetProvider?>();
    final end = journey.plannedEndTime;
    final now = clock.now();
    if (budgets == null ||
        end == null ||
        journey.isDraft ||
        journey.status == JourneyStatus.completed ||
        end.isBefore(now) ||
        end.isBefore(journey.startTime)) {
      return const SizedBox.shrink();
    }
    final ledger = context.watch<TransactionProvider>();
    final anchor = journey.startTime.isAfter(now) ? journey.startTime : now;
    final lines = <Widget>[];
    for (final limit in budgets.budgets.where(
      (b) => b.scope == journey.id && b.limit != null,
    )) {
      final period = limit.period;
      final unit = budgets.tripCurrency(journey.id, period, ledger.currency);
      final paid = ledger
          .spendIndex(period: period, anchor: anchor, currency: unit)
          .forJourney(journey.id);
      final pace = TripPace.calculate(
        today: now,
        start: journey.startTime,
        end: end,
        period: period,
        limit: limitToUnits(limit.limit),
        spent: limitToUnits(paid),
      );
      if (pace.days == 0) continue;
      String money(int n) =>
          AppFormat.money(unit.fromMinorUnits(n), symbol: unit.symbol);
      final last = shiftDay(anchor, pace.days - 1);
      lines.add(
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Your trip budget · ${period.shortLabel} · ${unit.code}',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              Text(
                pace.remaining < 0
                    ? '${money(-pace.remaining)} over budget'
                    : '${money(pace.remaining)} left',
              ),
              Text(
                '${money(pace.perDay)} per day through ${AppFormat.shortDate(last)}',
              ),
            ],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: lines,
    );
  }
}
