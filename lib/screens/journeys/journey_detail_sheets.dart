import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/journeys/journey_detail_screen.dart';
import 'package:daily_companion/screens/transactions/expense_detail_screen.dart';
import 'package:daily_companion/theme/app_chart_colors.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/widgets/amount_text.dart';

/// What happened on one day, gathered from every section.
///
/// The timeline used to be a read-only calendar: a day with a dot under it told
/// you that something happened and then nothing. This turns the dot into a way
/// in.
class DayActivitySheet extends StatelessWidget {
  const DayActivitySheet({super.key, required this.day});

  final DateTime day;

  static Future<void> show(BuildContext context, DateTime day) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => DayActivitySheet(day: day),
    );
  }

  @override
  Widget build(BuildContext context) {
    final journeys = context.watch<JourneyProvider>();
    final transactions = context.watch<TransactionProvider>();
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;

    final onDay = journeys.journeysOn(day);
    final dayGroups = _groupJourneysByDayStatus(onDay, day);

    // Only the month on screen is in memory. A day outside it has no
    // transactions to show — but saying "nothing recorded" about a day whose
    // month was simply never loaded is a lie, and it is the kind that looks
    // exactly like the truth. It reads as "you spent nothing that day" when the
    // app means "I have not looked".
    //
    // So it says which of the two it is. The honest message is less useful and
    // much better than a confident wrong one.
    final monthLoaded =
        transactions.currentMonth?.year == day.year &&
        transactions.currentMonth?.month == day.month;
    final dayTransactions = monthLoaded
        ? transactions.getTransactionsInDateRange(day, day)
        : const <Transaction>[];

    final noJourneys = onDay.isEmpty;
    final nothing = noJourneys && dayTransactions.isEmpty;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.75,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                0,
                AppSpacing.lg,
                AppSpacing.sm,
              ),
              child: Row(
                children: [
                  Container(
                    width: 52,
                    height: 60,
                    decoration: BoxDecoration(
                      color: colorScheme.primary,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '${day.day}',
                      style: textTheme.headlineMedium?.copyWith(
                        color: colorScheme.onPrimary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_dayLabel(day), style: textTheme.titleLarge),
                        if (!nothing)
                          Text(
                            [
                              '${onDay.length} ${onDay.length == 1 ? 'journey' : 'journeys'}',
                              if (monthLoaded)
                                '${dayTransactions.length} ${dayTransactions.length == 1 ? 'entry' : 'entries'}',
                            ].join('  ·  '),
                            style: textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: nothing
                  ? Padding(
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      child: Text(
                        !monthLoaded && noJourneys
                            ? 'No journeys on this day. Open the month in '
                                  'Transactions to see what was spent.'
                            : 'Nothing recorded on this day.',
                        style: textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  : ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.lg,
                        0,
                        AppSpacing.lg,
                        AppSpacing.lg,
                      ),
                      children: [
                        if (dayGroups.isNotEmpty) ...[
                          for (final group in dayGroups) ...[
                            _SectionLabel(group.label),
                            for (final j in group.journeys)
                              _JourneyRow(journey: j),
                          ],
                        ],
                        if (dayTransactions.isNotEmpty) ...[
                          _SectionLabel(
                            'Transactions (${dayTransactions.length})',
                          ),
                          for (final t in dayTransactions)
                            _TransactionRow(transaction: t),
                        ],
                        if (!monthLoaded)
                          Padding(
                            padding: const EdgeInsets.only(top: AppSpacing.sm),
                            child: Text(
                              'Transactions for this month are not loaded, so '
                              'spending for this day is not shown here.',
                              style: textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  static String _dayLabel(DateTime day) {
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    return '${day.day} ${months[day.month - 1]} ${day.year}';
  }
}

/// One day's journeys grouped under the word that says what the trip is doing
/// on that day.
///
/// The old sheet had only "Started" and "Ended", so the middle of a five-day
/// tour was invisible. A trip is on its start day "Started", on its end day
/// "Ended" only once it is actually completed, and "On the way" between them.
/// An upcoming trip is "Upcoming" on every day of its planned range: it has
/// not started, so calling its planned end day "Ended" would be a lie.
List<({String label, List<Journey> journeys})> _groupJourneysByDayStatus(
  List<Journey> journeys,
  DateTime day,
) {
  const order = ['Started', 'On the way', 'Ended', 'Upcoming'];
  final grouped = <String, List<Journey>>{};
  for (final journey in journeys) {
    grouped.putIfAbsent(_journeyDayStatus(journey, day), () => []).add(journey);
  }
  return [
    for (final label in order)
      if (grouped[label] != null) (label: label, journeys: grouped[label]!),
  ];
}

String _journeyDayStatus(Journey journey, DateTime day) {
  if (journey.status == JourneyStatus.upcoming) return 'Upcoming';
  if (_sameLocalDay(journey.startTime, day)) return 'Started';
  final end = journey.endTime;
  if (journey.completed && end != null && _sameLocalDay(end, day)) {
    return 'Ended';
  }
  return 'On the way';
}

bool _sameLocalDay(DateTime a, DateTime b) {
  final localA = a.toLocal();
  final localB = b.toLocal();
  return localA.year == localB.year &&
      localA.month == localB.month &&
      localA.day == localB.day;
}

/// A stat on the journey summary, opened for detail.
enum JourneyStat { trips, completed, averageTime, packed }

/// Explains one of the four summary numbers.
///
/// They were AppStatTiles with no tap handler, so a number that looked
/// interesting could not be followed up on.
class JourneyStatSheet extends StatelessWidget {
  const JourneyStatSheet({super.key, required this.stat});

  final JourneyStat stat;

  static Future<void> show(BuildContext context, JourneyStat stat) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => JourneyStatSheet(stat: stat),
    );
  }

  @override
  Widget build(BuildContext context) {
    final journeys = context.watch<JourneyProvider>();
    // Nullable: the sheet itself only needs journeys. The spend figures come
    // from the ledger when it is in scope, which it always is on the Journeys
    // screen; a widget test can mount the sheet with journeys alone.
    final transactions = context.watch<TransactionProvider?>();
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;

    final (title, subtitle, rows) = switch (stat) {
      JourneyStat.trips => (
        'All trips',
        // The count line is gone: the list itself is the count, and "newest
        // first" is ordering, not information.
        null,
        // COMPLETED ONLY. `journeys.journeys` already drops drafts, but an
        // upcoming trip is a real journey that has not happened yet. A list
        // headed "All trips" over a completed-count sheet that includes a trip
        // the user has not taken reads as money and dates already spent.
        journeys.journeys.where((j) => j.completed).toList(),
      ),
      JourneyStat.completed => (
        'Completed trips',
        '${journeys.completedJourneys} of ${journeys.totalJourneys} finished',
        journeys.journeys.where((j) => j.completed).toList(),
      ),
      JourneyStat.averageTime => (
        'Average trip length',
        journeys.averageJourneyMinutes > 0
            ? 'Across finished trips only'
            : 'No finished trips yet',
        const <Journey>[],
      ),
      JourneyStat.packed => (
        'Items packed',
        '${journeys.totalPackedItems} across every trip',
        const <Journey>[],
      ),
    };

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.75,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                0,
                AppSpacing.lg,
                AppSpacing.xs,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: textTheme.titleMedium),
                  if (subtitle != null) ...[
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      subtitle,
                      style: textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Flexible(
              child: switch (stat) {
                JourneyStat.averageTime => _AverageBreakdown(
                  journeys: journeys,
                ),
                JourneyStat.packed => _PackedBreakdown(journeys: journeys),
                _ =>
                  rows.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(AppSpacing.lg),
                          child: Text(
                            'Nothing here yet.',
                            style: textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        )
                      : ListView(
                          shrinkWrap: true,
                          padding: const EdgeInsets.fromLTRB(
                            AppSpacing.lg,
                            0,
                            AppSpacing.lg,
                            AppSpacing.lg,
                          ),
                          children: [
                            for (final j in rows)
                              _JourneyRow(
                                journey: j,
                                showRouteTitle: true,
                                spent:
                                    transactions?.tripSpendForJourney(j.id) ??
                                    0,
                              ),
                          ],
                        ),
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _AverageBreakdown extends StatelessWidget {
  const _AverageBreakdown({required this.journeys});

  final JourneyProvider journeys;

  @override
  Widget build(BuildContext context) {
    final finished = journeys.journeys.where((j) => j.completed).toList();
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;

    if (finished.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Text(
          'An average needs at least one finished trip.',
          style: textTheme.bodyMedium?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.lg,
      ),
      children: [
        for (final j in finished) ...[
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(j.destination.isEmpty ? 'Trip' : j.destination),
            trailing: Text(
              // durationMinutes is an int; the formatter works in doubles.
              _format(j.durationMinutes.toDouble()),
              style: textTheme.labelLarge,
            ),
          ),
          const Divider(height: 1),
        ],
      ],
    );
  }

  static String _format(double minutes) {
    if (minutes <= 0) return '0m';
    final whole = minutes.round();
    final hours = whole ~/ 60;
    final mins = whole % 60;
    return hours == 0 ? '${mins}m' : '${hours}h ${mins}m';
  }
}

class _PackedBreakdown extends StatelessWidget {
  const _PackedBreakdown({required this.journeys});

  final JourneyProvider journeys;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;

    if (journeys.journeys.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Text(
          'No trips yet.',
          style: textTheme.bodyMedium?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.lg,
      ),
      children: [
        for (final j in journeys.journeys) ...[
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(j.destination.isEmpty ? 'Trip' : j.destination),
            subtitle: Text(
              j.items.isEmpty
                  ? 'Nothing packed'
                  : j.items.take(4).join(', ') +
                        (j.items.length > 4 ? ' +${j.items.length - 4}' : ''),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: Text('${j.items.length}', style: textTheme.labelLarge),
          ),
          const Divider(height: 1),
        ],
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md, bottom: AppSpacing.xs),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// The user's currency symbol, or the app default when no settings provider is
/// in the tree.
///
/// The stats sheet is renderable on its own (a test harness, a preview); a
/// missing provider must not take the whole sheet down. Same optional-provider
/// rule as the Journeys screen.
String _currencySymbol(BuildContext context) {
  try {
    return context.select<SettingsProvider, String>((s) => s.currency.symbol);
  } on ProviderNotFoundException {
    return AppFormat.rupeeSymbol;
  }
}

class _JourneyRow extends StatelessWidget {
  const _JourneyRow({
    required this.journey,
    this.showRouteTitle = false,
    this.spent,
  });

  final Journey journey;

  /// The summary sheets name the whole route ("Home to Riverside"), because the
  /// destination alone made every row to the same place read alike. The day
  /// sheet keeps its shorter destination label.
  final bool showRouteTitle;

  /// When non-null, the row is a stats row: the date reads `Nov 16` or
  /// `Nov 3 to Nov 4`, the spent amount replaces the status icon on the right,
  /// and there is no "Started" wording.
  final double? spent;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final isStatRow = spent != null;
    final statusColor = journey.completed
        ? Theme.of(context).colorScheme.onSurfaceVariant
        : AppTokens.of(context).income;
    final title = showRouteTitle
        ? journeyRouteTitle(journey)
        : (journey.destination.isEmpty ? 'Trip' : journey.destination);
    final subtitle = isStatRow
        ? AppFormat.dayMonthRange(journey.startTime, journey.endTime)
        : journey.endTime == null
        ? 'Started ${_short(journey.startTime)}'
        : '${_short(journey.startTime)} to ${_short(journey.endTime!)}';

    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: isStatRow
          ? null
          : Icon(
              journey.completed
                  ? Icons.check_circle_rounded
                  : Icons.navigation_rounded,
              color: statusColor,
            ),
      title: Text(title),
      subtitle: Text(subtitle, style: textTheme.bodySmall),
      trailing: isStatRow
          ? AmountText(
              spent!,
              role: AmountRole.inline,
              tone: spent! > 0 ? AmountTone.negative : AmountTone.primary,
              symbol: _currencySymbol(context),
            )
          : null,
      onTap: () {
        Navigator.pop(context);
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => JourneyDetailScreen(journey: journey),
          ),
        );
      },
    );
  }

  static String _short(DateTime d) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${d.day} ${months[d.month - 1]}';
  }
}

class _TransactionRow extends StatelessWidget {
  const _TransactionRow({required this.transaction});

  final Transaction transaction;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    // The currency is a setting, so a hardcoded symbol here would quietly
    // disagree with every other amount on the screen.
    final symbol =
        transaction.currency?.symbol ??
        context.select<SettingsProvider, String>((s) => s.currency.symbol);
    final meta = transaction.categoryMeta;

    return ListTile(
      contentPadding: EdgeInsets.zero,
      // Resolved against the page: a plain ListTile in a sheet.
      leading: Icon(
        meta.icon,
        color: AppCategorySurfaces.on(
          meta,
          Theme.of(context).colorScheme,
          page: Theme.of(context).scaffoldBackgroundColor,
        ),
      ),
      title: Text(
        transaction.description.isEmpty ? meta.name : transaction.description,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        [
          if (transaction.description.trim().isNotEmpty &&
              transaction.description.trim().toLowerCase() !=
                  meta.name.toLowerCase())
            meta.name,
          TimeOfDay.fromDateTime(transaction.date).format(context),
        ].join(' · '),
        style: textTheme.bodySmall,
      ),
      trailing: AmountText(
        transaction.amount,
        sign: AmountSign.signed,
        role: AmountRole.inline,
        // Same rule as every other spending row: direction is the colour.
        tone: transaction.isIncome
            ? AmountTone.positive
            : transaction.amount == 0
            ? AmountTone.primary
            : AmountTone.negative,
        symbol: symbol,
        isExpense: transaction.isExpense,
      ),
    );
  }
}

/// One leg's own money, on one screen.
///
/// [stopId] is THE leg's end stop, exactly as `Expense.journeyStopId` names
/// it — null is the unassigned side, which is a real place in the books, not
/// an error state. The rows come from the trip's live transactions, so they
/// agree with the total log by construction: both read the same box the same
/// way.
class JourneyLegScreen extends StatelessWidget {
  const JourneyLegScreen({
    super.key,
    required this.journey,
    required this.stopId,
    required this.transactions,
  });

  final Journey journey;

  /// The leg's END stop id, or `null` for the unassigned bucket.
  final String? stopId;

  /// The trip's live expenses, as the detail screen already holds them.
  final List<Expense> transactions;

  @override
  Widget build(BuildContext context) {
    // On the leg, or off every leg — both states get their own clear headline.
    final label = stopId == null
        ? 'Unassigned'
        : journeyLegLabel(journey, stopId);
    final rows =
        transactions
            .where(
              (e) => stopId == null
                  ? e.journeyStopId == null
                  : e.journeyStopId == stopId,
            )
            .toList()
          ..sort((a, b) => b.date.compareTo(a.date));
    final symbol = context.select<SettingsProvider, String>(
      (s) => s.currency.symbol,
    );
    final total = rows.fold<int>(0, (s, e) => s + paise(e.amount));

    return Scaffold(
      appBar: AppBar(title: Text(label)),
      body: ListView(
        padding: AppSpacing.screenPadding,
        children: [
          Text(
            rows.isEmpty
                ? 'No expenses on this leg'
                : '${AppFormat.money(total / 100, symbol: symbol)} over '
                      '${rows.length} expense${rows.length == 1 ? '' : 's'}',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          if (rows.isEmpty)
            Text(
              'Nothing to list yet. An expense assigned to this leg shows '
              'here with the leg it says it happened on.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          for (final expense in rows)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                expense.categoryMeta.icon,
                color: AppCategorySurfaces.on(
                  expense.categoryMeta,
                  Theme.of(context).colorScheme,
                  page: Theme.of(context).scaffoldBackgroundColor,
                ),
              ),
              title: Text(
                expense.description,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(AppFormat.shortDate(expense.date)),
              trailing: AmountText(
                expense.amount,
                sign: AmountSign.signed,
                role: AmountRole.row,
                tone: AmountTone.negative,
                symbol: symbol,
                isExpense: true,
              ),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ExpenseDetailScreen(expense: expense),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Every expense filed against one trip, on one screen.
///
/// The spend number on a journey card is a door, and the rows behind it have to
/// be the same set of money the number counted: both read
/// `getLiveTransactionsForJourney`, so a trashed expense leaves the total and
/// the list in the same breath.
class JourneyExpensesScreen extends StatelessWidget {
  const JourneyExpensesScreen({super.key, required this.journey});

  final Journey journey;

  @override
  Widget build(BuildContext context) {
    final transactions = context.watch<TransactionProvider>();
    final symbol = context.select<SettingsProvider, String>(
      (s) => s.currency.symbol,
    );

    return Scaffold(
      appBar: AppBar(title: Text('${journey.title} spending')),
      body: FutureBuilder<List<Transaction>>(
        future: transactions.getLiveTransactionsForJourney(journey.id),
        builder: (context, snapshot) {
          final expenses =
              (snapshot.data ?? const <Transaction>[])
                  .whereType<Expense>()
                  .toList()
                ..sort((a, b) => b.date.compareTo(a.date));
          final total = expenses.fold<double>(0, (sum, e) => sum + e.amount);

          return ListView(
            padding: AppSpacing.screenPadding,
            children: [
              Text(
                expenses.isEmpty
                    ? 'No expenses on this trip yet'
                    : '${AppFormat.money(total, symbol: symbol)} over '
                          '${expenses.length} '
                          'expense${expenses.length == 1 ? '' : 's'}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              if (expenses.isEmpty)
                Text(
                  'Expenses assigned to this trip show here. Add one from the '
                  'trip card or the ledger.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              for (final expense in expenses)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    expense.categoryMeta.icon,
                    color: AppCategorySurfaces.on(
                      expense.categoryMeta,
                      Theme.of(context).colorScheme,
                      page: Theme.of(context).scaffoldBackgroundColor,
                    ),
                  ),
                  title: Text(
                    expense.description,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${AppFormat.shortDate(expense.date)}, '
                    '${journeyLegLabel(journey, expense.journeyStopId)}',
                  ),
                  trailing: AmountText(
                    expense.amount,
                    sign: AmountSign.signed,
                    role: AmountRole.row,
                    tone: AmountTone.negative,
                    symbol: symbol,
                    isExpense: true,
                  ),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ExpenseDetailScreen(expense: expense),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
