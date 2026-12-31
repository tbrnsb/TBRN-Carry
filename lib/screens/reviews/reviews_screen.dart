import 'package:clock/clock.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../models/index.dart';
import '../../models/review.dart';
import '../../providers/budget_provider.dart';
import '../../providers/journey_provider.dart';
import '../../providers/journey_track_provider.dart';
import '../../providers/location_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/transaction_provider.dart';
import '../../services/review_builder.dart';
import '../../services/review_notes.dart';
import '../../services/review_pdf.dart';
import '../../theme/app_theme.dart';
import '../../theme/design_roles.dart';
import '../../utils/civil_calendar.dart';
import '../../utils/format.dart';
import '../../widgets/civil_picker.dart';
import '../../widgets/edition.dart';
import '../../widgets/transaction_row.dart';
import '../journeys/journey_detail_screen.dart';
import '../transactions/expense_detail_screen.dart';
import '../transactions/income_detail_screen.dart';

part 'review_pdf_screen.dart';
part 'review_details.dart';
part 'month_comparison.dart';

class ReviewsScreen extends StatefulWidget {
  const ReviewsScreen({
    super.key,
    this.annual = false,
    this.initialDate,
    this.annualCalendar,
  });

  final bool annual;
  final DateTime? initialDate;

  /// A yearly budget has a Gregorian boundary even with BS display dates.
  final CivilCalendar? annualCalendar;

  static Future<void> open(
    BuildContext context, {
    bool annual = false,
    DateTime? initialDate,
    CivilCalendar? annualCalendar,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ReviewsScreen(
        annual: annual,
        initialDate: initialDate,
        annualCalendar: annualCalendar,
      ),
    ),
  );

  @override
  State<ReviewsScreen> createState() => _ReviewsScreenState();
}

class _ReviewsScreenState extends State<ReviewsScreen> {
  late ReviewSpan _span = widget.annual ? ReviewSpan.year : ReviewSpan.month;
  late DateTime _anchor = widget.initialDate ?? clock.now();
  Currency? _unit;
  bool _showPlaces = false;
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _changePeriod(DateTime day) {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() => _anchor = day);
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider?>();
    final ledger = context.watch<TransactionProvider>();
    final displayCalendar = settings?.displayCalendar ?? CivilCalendar.display;
    final budgetCalendar = settings?.budgetCalendar ?? BudgetCalendar.current;
    final unit = _unit ?? ledger.currency;
    final today = dayOnly(clock.now());
    final period = ReviewPeriod.at(
      _span,
      _anchor,
      _span == ReviewSpan.year
          ? widget.annualCalendar ?? displayCalendar
          : displayCalendar,
      budgetCalendar,
    );
    final review = _buildReview(context, period, budgetCalendar, unit);
    final previous = shiftDay(period.window.start, -1);

    final spanControl = Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final span in ReviewSpan.values)
          ChoiceChip(
            label: Text(span == ReviewSpan.month ? 'Monthly' : 'Yearly'),
            selected: span == _span,
            onSelected: (_) => setState(() => _span = span),
          ),
      ],
    );
    final annual = _span == ReviewSpan.year;
    final periodControl = _PeriodControl(
      period: period,
      previous: CivilCalendar.supported(previous)
          ? () => _changePeriod(previous)
          : null,
      next: period.window.end.isAfter(today)
          ? null
          : () => _changePeriod(period.window.end),
      onPick: () async {
        final selection = await _pickReviewDate(
          context,
          _anchor,
          period.calendar,
        );
        if (mounted && selection != null) _changePeriod(selection);
      },
    );
    final currencyPicker = _CurrencyPicker(
      currency: unit,
      onChanged: (currency) => setState(() => _unit = currency),
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(annual && isDaypass ? 'Annual review' : 'Reviews'),
        actions: [
          IconButton(
            tooltip: 'Export PDF',
            icon: const Icon(Icons.picture_as_pdf_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => _ReviewPdfScreen(
                  span: _span,
                  anchor: _anchor,
                  calendar: period.calendar,
                  currency: unit,
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              controller: _scroll,
              padding: AppSpacing.screenPadding,
              children: [
                periodControl,
                Wrap(
                  spacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [spanControl, currencyPicker],
                ),
                if (ledger.isLoading && review.ledger.isEmpty)
                  const LinearProgressIndicator()
                else if (ledger.error != null && review.ledger.isEmpty)
                  OutlinedButton(
                    onPressed: ledger.refreshTransactions,
                    child: const Text('Reload transactions'),
                  )
                else ...[
                  if (review.ledger.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text('No transactions in this period.'),
                    ),
                  _ReviewReadout(
                    review: review,
                    showPlaces: _showPlaces,
                    onShowPlaces: (value) =>
                        setState(() => _showPlaces = value),
                  ),
                ],
                _ReviewNote(
                  key: ValueKey((period.span, period.window.start, unit)),
                  period: period,
                  unit: unit,
                ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

MoneyReview _buildReview(
  BuildContext context,
  ReviewPeriod period,
  BudgetCalendar budgetCalendar,
  Currency currency,
) {
  final ledger = context.watch<TransactionProvider>();
  final limits = context.watch<BudgetProvider?>();
  final annual = period.span == ReviewSpan.year;
  return buildMoneyReview(
    period: period,
    budgetCalendar: budgetCalendar,
    legacyCurrency: ledger.currency,
    plan: ledger.planFor(currency),
    personalLedger: ledger.allLiveMyLedgerTransactions(),
    now: clock.now(),
    categoryBudgets: limits?.budgets ?? const [],
    journeys: annual
        ? context.watch<JourneyProvider?>()?.journeys ?? const []
        : const [],
    trackFor: annual ? context.watch<JourneyTrackProvider?>()?.trackFor : null,
  );
}

Future<DateTime?> _pickReviewDate(
  BuildContext context,
  DateTime anchor,
  CivilCalendar calendar,
) => pickCivilDate(
  context: context,
  initialDate: anchor,
  firstDate: DateTime(1914, 1),
  lastDate: clock.now(),
  helpText: 'Choose a date in the reporting period',
  calendar: calendar,
);

class _PeriodControl extends StatelessWidget {
  const _PeriodControl({
    required this.period,
    required this.previous,
    required this.next,
    required this.onPick,
  });

  final ReviewPeriod period;
  final VoidCallback? previous, next;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final unit = period.span == ReviewSpan.month ? 'month' : 'year';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: InkWell(
                  onTap: onPick,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        period.name,
                        style: theme.textTheme.headlineMedium?.copyWith(
                          fontFamily:
                              !isDaypass && period.span == ReviewSpan.year
                              ? 'serif'
                              : null,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Previous $unit',
              onPressed: previous,
              icon: const Icon(Icons.chevron_left),
            ),
            IconButton(
              tooltip: 'Next $unit',
              onPressed: next,
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        if (period.dates != period.name)
          Text(period.dates, style: theme.textTheme.bodyMedium),
      ],
    );
  }
}

class _CurrencyPicker extends StatelessWidget {
  const _CurrencyPicker({
    required this.currency,
    required this.onChanged,
    this.enabled = true,
  });

  final Currency currency;
  final ValueChanged<Currency> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) => PopupMenuButton<Currency>(
    tooltip: 'Reporting currency',
    enabled: enabled,
    initialValue: currency,
    onSelected: onChanged,
    itemBuilder: (context) => [
      for (final unit in Currency.values)
        PopupMenuItem(value: unit, child: Text('${unit.code} · ${unit.title}')),
    ],
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(currency.code, style: Theme.of(context).textTheme.labelLarge),
          const Icon(Icons.arrow_drop_down),
        ],
      ),
    ),
  );
}

class _ReviewReadout extends StatelessWidget {
  const _ReviewReadout({
    required this.review,
    required this.showPlaces,
    required this.onShowPlaces,
  });

  final MoneyReview review;
  final bool showPlaces;
  final ValueChanged<bool> onShowPlaces;

  Widget amount(String label, ReviewAmount amount, {bool strong = false}) =>
      _AmountRow(review, label, amount, strong: strong);

  @override
  Widget build(BuildContext context) {
    final month = review.period.span == ReviewSpan.month;
    final compareTitle = month ? 'Previous month' : 'Previous year';
    final change = review.largestSpendingChange;
    final hasEarlier =
        review.previousIncome.records.isNotEmpty ||
        review.previousSpending.records.isNotEmpty;
    final changeCopy = change == null
        ? ''
        : 'You spent ${_money(review.currency, change.change.abs())} '
              '${change.change > 0 ? 'more' : 'less'} on ${change.name} than '
              '${month ? 'last month' : 'last year'}.';
    final netLabel = review.savingsChange.minor == 0
        ? 'Income less spending'
        : 'After savings';
    final annualPass = isDaypass && !month;
    final highlights = <Widget>[
      if (review.bestMonth case final best?)
        amount(
          review.hasMonthlySavings
              ? 'Most left after savings · ${best.name}'
              : 'Highest net · ${best.name}',
          best.available,
        ),
      if (review.mostExpensiveMonth case final highest?)
        amount('Most spent · ${highest.name}', highest.spending),
    ];
    final hasMonths = !month && review.months.any((month) => month.hasEntries);
    final monthBreakdown = hasMonths
        ? _ReviewSection(
            title: 'Months',
            children: [
              _MonthComparison(
                review,
                key: ValueKey((review.period.name, review.currency)),
              ),
              if (annualPass && highlights.isNotEmpty)
                _ReviewExpansion(
                  title: 'Monthly highlights',
                  subtitle: review.hasMonthlySavings
                      ? 'After savings and most spent'
                      : 'Highest net and most spent',
                  children: highlights,
                )
              else
                ...highlights,
            ],
          )
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (annualPass) ...[
          const SizedBox(height: 12),
          _AnnualStatement(review: review),
          ?monthBreakdown,
        ],
        if (!isDaypass && monthBreakdown != null) monthBreakdown,
        if (!annualPass || hasEarlier)
          _ReviewSection(
            title: annualPass ? 'Year over year' : 'Summary',
            children: [
              if (!annualPass) ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    children: [
                      if (month) ...[
                        Row(
                          children: [
                            const Icon(Icons.receipt_long_outlined, size: 18),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Monthly receipt',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                            Text(review.currency.code),
                          ],
                        ),
                        const Divider(height: 20),
                      ],
                      amount('Income', review.income),
                      amount('Spending', review.spending),
                      const Divider(height: 8),
                      if (review.savingsChange.minor != 0)
                        amount('Net to savings', review.savingsChange),
                      amount(netLabel, review.afterSavings, strong: true),
                      if (month) ...[
                        const Divider(height: 20),
                        Text(
                          '${review.ledger.length} entries · ${review.period.dates}',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              if (hasEarlier) ...[
                _ReviewExpansion(
                  title: compareTitle,
                  subtitle: review.previousPeriod.name,
                  children: [
                    amount('Income', review.previousIncome),
                    amount('Spending', review.previousSpending),
                    amount(
                      'Change in income',
                      review.income.minus(review.previousIncome),
                    ),
                    amount(
                      'Change in spending',
                      review.spending.minus(review.previousSpending),
                    ),
                  ],
                ),
                if (change != null)
                  _OpenSource(
                    review: review,
                    title: changeCopy,
                    amount: change.difference,
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(changeCopy),
                      trailing: const Icon(Icons.chevron_right),
                    ),
                  ),
              ],
            ],
          ),
        if (review.paymentMethods.isNotEmpty)
          _ReviewSection(
            title: 'Payment methods',
            children: [
              for (final row in review.paymentMethods)
                _ReviewExpansion(
                  title: row.label,
                  subtitle:
                      '${_money(review.currency, row.spending.minor)} spent',
                  children: [
                    amount('Income', row.income),
                    amount('Spending', row.spending),
                  ],
                ),
            ],
          ),
        if (review.sources.isNotEmpty)
          _ReviewSection(
            title: 'Income sources',
            children: [
              for (final row in review.sources)
                if (row.current.records.isNotEmpty)
                  amount(row.name, row.current),
            ],
          ),
        if (review.groups.isNotEmpty)
          _ReviewSection(
            title: 'Spending by current group',
            children: [
              for (final row in review.groups)
                if (row.current.records.isNotEmpty)
                  amount(row.name, row.current),
            ],
          ),
        if (review.categories.isNotEmpty)
          _ReviewSection(
            title: month ? 'Spending by category' : 'Category trends',
            children: [
              for (final row in review.categories)
                if (row.current.records.isNotEmpty || hasEarlier)
                  _ReviewExpansion(
                    title: row.name,
                    subtitle: _money(review.currency, row.current.minor),
                    children: [
                      amount('This period', row.current),
                      if (hasEarlier) ...[
                        amount(compareTitle, row.previous),
                        amount('Change in spending', row.difference),
                      ],
                      for (final spending in row.months.entries)
                        amount(spending.key, spending.value),
                    ],
                  ),
            ],
          ),
        if (month && review.allocations.isNotEmpty)
          _ReviewSection(
            title: 'Money plan',
            children: [
              amount('Carried into this period', review.carriedIn),
              amount('Left to carry forward', review.carriedOut),
              for (final row in review.allocations)
                _ReviewExpansion(
                  title: row.name,
                  subtitle: row.released
                      ? 'Released from plan'
                      : _variance(review.currency, row.fundsLeft.minor),
                  children: [
                    amount('Original allocation', row.original),
                    if (!row.released) amount('Latest allocation', row.target),
                    if (!row.released && row.targetChange.minor != 0)
                      amount('Allocation change', row.targetChange),
                    if (row.moved.minor != 0 || row.moved.records.isNotEmpty)
                      amount('Net transfers and purchase funding', row.moved),
                    if (!row.released)
                      amount('Carried into this period', row.carried),
                    amount(
                      row.released
                          ? 'Spending this period'
                          : 'Spending after enrolment',
                      row.spent,
                    ),
                    if (!row.released)
                      amount(
                        _varianceLabel(row.fundsLeft.minor),
                        row.fundsLeft,
                      ),
                  ],
                ),
            ],
          ),
        if (month && review.categoryLimits.isNotEmpty)
          _ReviewSection(
            title: 'Monthly limits',
            children: [
              for (final row in review.categoryLimits)
                _ReviewExpansion(
                  title: row.name,
                  subtitle: _variance(review.currency, row.left.minor),
                  children: [
                    amount('Current limit', row.limit),
                    amount('Spending', row.spent),
                    amount(_varianceLabel(row.left.minor), row.left),
                  ],
                ),
            ],
          ),
        _ReviewSection(
          title: 'Savings',
          children: [
            amount('Income set aside for savings', review.savedIncome),
            if (review.manualSavings.records.isNotEmpty)
              amount('Manual deposits less releases', review.manualSavings),
            amount('Protected savings used', review.protectedUsed),
            if (!month)
              for (final pot in review.savings)
                if (pot.balance.minor != 0 || pot.target != null)
                  _ReviewExpansion(
                    title: pot.name,
                    subtitle:
                        'Current balance · ${_money(review.currency, pot.balance.minor)}',
                    children: [
                      amount('Current balance', pot.balance),
                      if (pot.target case final target?)
                        amount('Current goal', target),
                    ],
                  ),
            if (review.contributions.records.isNotEmpty)
              amount('Investment contributions', review.contributions),
            if (review.withdrawals.records.isNotEmpty)
              amount('Investment withdrawals', review.withdrawals),
            if (review.investmentIncome.records.isNotEmpty)
              amount('Investment income', review.investmentIncome),
          ],
        ),
        if (review.largestPurchases.isNotEmpty)
          _ReviewSection(
            title: 'Largest purchases',
            children: [
              for (final expense in review.largestPurchases)
                _ReviewTransaction(review: review, transaction: expense),
            ],
          ),
        if (review.travel case final travel?)
          _JourneyReview(
            review: review,
            travel: travel,
            showPlaces: showPlaces,
            onShowPlaces: onShowPlaces,
          ),
      ],
    );
  }
}

class _AnnualStatement extends StatelessWidget {
  const _AnnualStatement({required this.review});

  final MoneyReview review;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final backdrop = AppTheme.banner(context);
    const amber = Color(0xFFFFD971);
    const navy = Color(0xFF103438);
    final netLabel = review.savingsChange.minor == 0
        ? 'Income less spending'
        : 'After savings';
    return Material(
      color: backdrop,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 9, 16, 9),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final compact =
                    constraints.maxWidth <
                    MediaQuery.textScalerOf(context).scale(240);
                final income = _AnnualMetric(review, 'Income', review.income);
                final spending = _AnnualMetric(
                  review,
                  'Spending',
                  review.spending,
                );
                return compact
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          income,
                          const Divider(color: Colors.white38, height: 1),
                          spending,
                        ],
                      )
                    : Row(
                        children: [
                          Expanded(child: income),
                          const SizedBox(width: 12),
                          Expanded(child: spending),
                        ],
                      );
              },
            ),
          ),
          Material(
            color: amber,
            child: _OpenSource(
              review: review,
              title: netLabel,
              amount: review.afterSavings,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            netLabel,
                            style: AppType.label(scheme).copyWith(color: navy),
                          ),
                          Text(
                            _money(review.currency, review.afterSavings.minor),
                            style: AppType.cardFigure(scheme)
                                .copyWith(color: navy),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Icon(
                      Icons.arrow_outward_rounded,
                      color: navy,
                      size: 20,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AnnualMetric extends StatelessWidget {
  const _AnnualMetric(this.review, this.label, this.amount);

  final MoneyReview review;
  final String label;
  final ReviewAmount amount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _OpenSource(
      review: review,
      title: label,
      amount: amount,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Flexible(
                  child: Text(
                    label,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 17,
                  color: Colors.white,
                ),
              ],
            ),
            Text(
              _money(review.currency, amount.minor),
              style: theme.textTheme.titleMedium?.copyWith(color: Colors.white),
            ),
          ],
        ),
      ),
    );
  }
}

String _varianceLabel(int minor) => minor < 0 ? 'Over budget' : 'Under budget';

String _variance(Currency unit, int minor) => minor == 0
    ? 'On budget'
    : '${_money(unit, minor.abs())} ${minor < 0 ? 'over' : 'under'}';

String _money(Currency unit, int minor) =>
    AppFormat.money(unit.fromMinorUnits(minor), symbol: unit.symbol);
