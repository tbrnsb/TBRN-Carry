import 'package:daily_companion/utils/civil_calendar.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/budget_provider.dart';
import 'package:daily_companion/services/app_haptics.dart';
import 'package:daily_companion/screens/budgets/budgets_screen.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/transactions/expense_detail_screen.dart';
import 'package:daily_companion/screens/transactions/income_detail_screen.dart';
import 'package:daily_companion/theme/app_chart_colors.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/widgets/empty_state.dart';
import 'package:daily_companion/widgets/section_header.dart';

/// Whether the list is showing one month or the category's whole history.
enum _PeriodFilter { month, all }

/// Every transaction filed under one category.
///
/// The spend breakdown and a tile both name a category and then stop, leaving
/// the user with a total they cannot itemise. This is the list behind that
/// name: the same rows the detail screen was showing, gathered from the whole
/// ledger rather than from whichever month the Transactions tab happens to have
/// loaded.
class CategoryTransactionsScreen extends StatefulWidget {
  const CategoryTransactionsScreen({
    super.key,
    required this.meta,
    required this.isIncome,
    this.initialMonth,
    this.personalLedgerOnly = false,
  });

  /// The category being opened. [isIncome] disambiguates a name that exists on
  /// both sides, which the registry allows: an expense "Gift" and an income
  /// "Gift" are different categories with different counts.
  final CategoryMeta meta;
  final bool isIncome;

  /// The month of the transaction the user came from.
  ///
  /// "This month" means the month the ledger is browsing, not the wall clock:
  /// opening a March row while March is on screen should default to March, not
  /// to November. Null means the user asked for a category without a row, and
  /// the current month is the only sensible anchor.
  final DateTime? initialMonth;
  final bool personalLedgerOnly;

  @override
  State<CategoryTransactionsScreen> createState() =>
      _CategoryTransactionsScreenState();
}

class _CategoryTransactionsScreenState
    extends State<CategoryTransactionsScreen> {
  late DateTime _month;
  late _PeriodFilter _period;

  @override
  void initState() {
    super.initState();
    final anchor = widget.initialMonth ?? DateTime.now();
    _month = CivilCalendar.display.window(anchor).start;

    final loaded = context.read<TransactionProvider>().currentMonth;
    final now = DateTime.now();
    final sameAsLoaded = loaded != null
        ? CivilCalendar.display.sameMonth(loaded, anchor)
        : CivilCalendar.display.sameMonth(now, anchor);
    // The month filter is useful only when the user is looking at the month
    // they came from. Opened from an older row, the category's whole story is
    // the useful default, not one month of it.
    _period = sameAsLoaded || widget.personalLedgerOnly
        ? _PeriodFilter.month
        : _PeriodFilter.all;
  }

  /// The category as it is called NOW.
  ///
  /// A custom category stores the name it had when a row was written. The tile
  /// and the detail screen follow a rename through the registry, so the header
  /// must follow it too or the list would be titled with a name the category no
  /// longer answers to.
  CategoryMeta get _displayMeta {
    if (!widget.meta.id.startsWith('custom:')) return widget.meta;
    final current =
        CategoryRegistry.customById(widget.meta.id) ??
        CategoryRegistry.customByName(widget.meta.name);
    return current == null
        ? widget.meta
        : CategoryRegistry.metaForCustom(current);
  }

  void _stepMonth(int delta) {
    setState(() {
      _month = CivilCalendar.display.addMonths(_month, delta);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final meta = _displayMeta;
    final page = Theme.of(context).scaffoldBackgroundColor;
    final tint = AppCategorySurfaces.on(meta, colorScheme, page: page);

    // Watched, not read: an expense added from this screen's own row pushes
    // back into the ledger, and the list has to be the ledger it came from.
    final provider = context.watch<TransactionProvider>();
    final all =
        provider
            .transactionsForCategory(
              widget.meta,
              isIncome: widget.isIncome,
              personalLedgerOnly: widget.personalLedgerOnly,
            )
            .toList()
          ..sort((a, b) => b.date.compareTo(a.date));

    final rows = _period == _PeriodFilter.month
        ? all
              .where((t) => CivilCalendar.display.sameMonth(_month, t.date))
              .toList()
        : all;

    final totals = transactionAmountsByCurrency(rows, provider.currency);
    final single = totals.entries.length == 1 ? totals.entries.single : null;
    final budgets = widget.personalLedgerOnly && !widget.isIncome
        ? context.watch<BudgetProvider?>()
        : null;

    // Grouped by day, newest day first. The rows inside a day keep the
    // newest-first order they arrived in.
    final byDay = <DateTime, List<Transaction>>{};
    for (final transaction in rows) {
      final day = DateTime(
        transaction.date.year,
        transaction.date.month,
        transaction.date.day,
      );
      byDay.putIfAbsent(day, () => []).add(transaction);
    }
    final days = byDay.keys.toList()..sort((a, b) => b.compareTo(a));

    final peak = byDay.values.fold<int>(
      1,
      (n, list) => list.length > n ? list.length : n,
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(meta.name),
        actions: [
          if (budgets != null)
            IconButton(
              tooltip: 'Monthly limit',
              onPressed: () {
                AppHaptics.tap();
                BudgetsScreen.editCategoryLimit(context, meta: meta);
              },
              icon: const Icon(Icons.tune_rounded),
            ),
        ],
      ),
      body: ListView(
        padding: AppSpacing.screenPadding,
        children: [
          Container(
            padding: const EdgeInsets.all(AppSpacing.lg),
            decoration: BoxDecoration(
              color: tint.withValues(alpha: 0.12),
              borderRadius: AppRadii.surfaceRadius,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(meta.icon, color: tint, size: 24),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.isIncome ? 'Income' : 'Expense',
                        style: textTheme.titleMedium,
                      ),
                    ),
                    Text(
                      '${days.length} ${days.length == 1 ? 'day' : 'days'}',
                      style: textTheme.labelMedium,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                for (final MapEntry(key: unit, value: total) in totals.entries)
                  Text(
                    AppFormat.money(total, symbol: unit.symbol),
                    style: textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      fontFeatures: AppType.tabularFigures,
                    ),
                  ),
                if (days.length > 1) ...[
                  const SizedBox(height: 14),
                  Semantics(
                    label: 'Entries by active day, oldest to newest',
                    child: SizedBox(
                      height: 36,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          for (final day in days.take(31).toList().reversed)
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 1,
                                ),
                                child: Tooltip(
                                  message:
                                      '${AppFormat.shortDate(day)} · ${byDay[day]!.length}',
                                  child: Align(
                                    alignment: Alignment.bottomCenter,
                                    child: Container(
                                      width: 18,
                                      height: 36 * byDay[day]!.length / peak,
                                      decoration: BoxDecoration(
                                        color: day == days.first
                                            ? tint
                                            : tint.withValues(alpha: .55),
                                        borderRadius: BorderRadius.circular(3),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                ],
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  rows.isEmpty
                      ? 'Nothing filed in this period'
                      : '${rows.length} '
                            'transaction${rows.length == 1 ? '' : 's'}'
                            '${single == null ? '' : ', ${AppFormat.money(single.value / rows.length, symbol: single.key.symbol)} average'}',
                  style: textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          SegmentedButton<_PeriodFilter>(
            key: const ValueKey('category-period'),
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(
                value: _PeriodFilter.month,
                label: Text(
                  'This month',
                  key: ValueKey('category-period-month'),
                ),
              ),
              ButtonSegment(
                value: _PeriodFilter.all,
                label: Text('All time', key: ValueKey('category-period-all')),
              ),
            ],
            selected: {_period},
            onSelectionChanged: (selection) {
              setState(() => _period = selection.first);
            },
          ),
          if (_period == _PeriodFilter.month) ...[
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                IconButton(
                  key: const ValueKey('category-month-prev'),
                  tooltip: 'Previous month',
                  onPressed: () => _stepMonth(-1),
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                Expanded(
                  child: Text(
                    CivilCalendar.display.range(_month),
                    textAlign: TextAlign.center,
                    style: textTheme.titleSmall,
                  ),
                ),
                IconButton(
                  key: const ValueKey('category-month-next'),
                  tooltip: 'Next month',
                  onPressed: () => _stepMonth(1),
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          if (rows.isEmpty)
            EmptyState(
              key: const ValueKey('category-empty'),
              icon: meta.icon,
              title: 'No transactions in ${meta.name} yet',
            )
          else
            for (final day in days) ...[
              SectionHeader(_dayLabel(day)),
              const SizedBox(height: AppSpacing.xxs),
              for (final transaction in byDay[day]!)
                _CategoryTransactionRow(
                  key: ValueKey('category-row-${transaction.id}'),
                  transaction: transaction,
                  unit: transaction.currencyOr(provider.currency),
                  page: page,
                ),
              const SizedBox(height: AppSpacing.md),
            ],
        ],
      ),
    );
  }

  String _dayLabel(DateTime day) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final difference = today.difference(day).inDays;
    if (difference == 0) return 'Today';
    if (difference == 1) return 'Yesterday';
    // MMMd, matching the Transactions and Overview day headers: the year
    // ellipsized
    // the label at 1.3x on a 360dp phone.
    return displayDay(day, DateFormat.MMMd(), year: false);
  }
}

/// One row in the category history, drawn the way a place's history is drawn.
///
/// Deliberately the same shape as the Places list: a category tint, what the
/// transaction was, when, and a signed amount. A user arriving from either
/// screen should not have to learn a second row.
class _CategoryTransactionRow extends StatelessWidget {
  const _CategoryTransactionRow({
    super.key,
    required this.transaction,
    required this.unit,
    required this.page,
  });

  final Transaction transaction;
  final Currency unit;
  final Color page;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final meta = transaction.categoryMeta;
    final isIncome = transaction.isIncome;
    final tint = AppCategorySurfaces.on(meta, colorScheme, page: page);

    return Column(
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: CircleAvatar(
            backgroundColor: tint.withValues(alpha: 0.15),
            child: Icon(meta.icon, size: 18, color: tint),
          ),
          title: Text(
            transaction.description.isEmpty
                ? meta.name
                : transaction.description,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            '${meta.name}, ${AppFormat.shortDate(transaction.date)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          // Income positive, expense negative — the same convention as the
          // ledger, so a number read here means the same thing it does there.
          trailing: Text(
            '${isIncome ? '+' : '−'}'
            '${AppFormat.money(unit.fromMinorUnits(transaction.amountInMinorUnits), symbol: unit.symbol)}',
            style: textTheme.bodyLarge?.copyWith(
              fontWeight: FontWeight.w600,
              color: isIncome
                  ? AppTokens.of(context).income
                  : colorScheme.onSurface,
            ),
          ),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => transaction.isExpense
                  ? ExpenseDetailScreen(expense: transaction as Expense)
                  : IncomeDetailScreen(income: transaction as Income),
            ),
          ),
        ),
        const Divider(height: 1),
      ],
    );
  }
}
