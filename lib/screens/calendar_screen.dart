import 'dart:math' as math;

import '../models/calendar_event.dart';

import '../models/schedule.dart';
import '../providers/schedule_provider.dart';
import '../providers/savings_provider.dart';
import '../utils/civil_calendar.dart';
import 'schedules_screen.dart';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:daily_companion/services/app_haptics.dart';
import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/journeys/journey_detail_screen.dart';
import 'package:daily_companion/screens/transactions/expense_detail_screen.dart';
import 'package:daily_companion/screens/transactions/income_detail_screen.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/utils/date_window.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/widgets/app_button.dart';
import 'package:daily_companion/widgets/edition.dart';
import 'package:daily_companion/widgets/leader_row.dart';
import 'package:daily_companion/widgets/transaction_row.dart';
import 'package:provider/provider.dart';

/// A month of activity with the selected day’s transactions and trips.
class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key, this.onOpenLedger, this.initialDay});

  final VoidCallback? onOpenLedger;
  final DateTime? initialDay;

  /// Key for tests. An explicit key, never `find.byIcon`: this screen is full of
  /// chevrons and so is every icon button around it.
  static const Key calendarIconKey = ValueKey('calendar-button');

  /// The month/day/chevron keys, so a test can drive the grid without depending
  /// on layout order.
  static const Key monthLabelKey = ValueKey('calendar-month-label');
  static const Key prevMonthKey = ValueKey('calendar-prev-month');
  static const Key nextMonthKey = ValueKey('calendar-next-month');

  /// A day's key, because the day number is only known at build time.
  static Key dayKey(int day) => ValueKey('calendar-day-$day');

  /// Opens the calendar.
  static Future<void> open(
    BuildContext context, {
    VoidCallback? onOpenLedger,
    DateTime? initialDay,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            CalendarScreen(onOpenLedger: onOpenLedger, initialDay: initialDay),
      ),
    );
  }

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  final calendar = CivilCalendar.display;
  late DateTime _month;

  /// The day the screen is answering for.
  ///
  /// The requested date, or today on entry: the summary is always visible, so opening to an empty
  /// "nothing selected" panel would make the calendar look broken. A month
  /// change CLEARS it — a day does not survive a different month's grid.
  DateTime? _selected;

  Map<DateTime, List<Transaction>> _transactionsByDay = const {};

  bool _showMonth = true;
  bool _loading = false;
  bool _openingLedger = false;
  int _loadToken = 0;

  DateTime get _floor =>
      calendar.window(AppDateWindow.monthFloor(DateTime.now())).start;
  DateTime get _ceiling =>
      calendar.window(AppDateWindow.tripLast(DateTime.now())).start;

  bool get _canGoBack => _month.isAfter(_floor);
  bool get _canGoForward => _month.isBefore(_ceiling);

  @override
  void initState() {
    super.initState();
    final day = widget.initialDay ?? DateTime.now();
    _month = calendar.window(day).start;
    _selected = dayOnly(day);
    _load();
  }

  Future<void> _load() async {
    final token = ++_loadToken;
    final month = _month;
    final transactions = context.read<TransactionProvider>();
    setState(() => _loading = true);
    final rows = [
      ...await transactions.peekTransactionsForMonth(month.year, month.month),
    ];
    final last = shiftDay(calendar.window(month).end, -1);
    if (!DateUtils.isSameMonth(month, last)) {
      rows.addAll(
        await transactions.peekTransactionsForMonth(last.year, last.month),
      );
    }
    rows.removeWhere(
      (t) => dayOnly(t.date).isBefore(month) || dayOnly(t.date).isAfter(last),
    );
    if (!mounted || token != _loadToken) return;

    final byDay = <DateTime, List<Transaction>>{};
    for (final row in transactionsNewestFirst(rows)) {
      byDay.putIfAbsent(DateUtils.dateOnly(row.date), () => []).add(row);
    }
    setState(() {
      _transactionsByDay = byDay;
      _loading = false;
    });
  }

  void _step(int delta) {
    final next = calendar.addMonths(_month, delta);
    if (next.isBefore(_floor) || next.isAfter(_ceiling)) return;
    if (next == _month) return;
    AppHaptics.select();
    // The selected day belongs to the month it was tapped in. Keeping it
    // across a step left the panel answering for a day that is not on screen.
    setState(() {
      _month = next;
      _selected = null;
      _transactionsByDay = const {};
    });
    _load();
  }

  void _selectDay(DateTime day) {
    AppHaptics.select();
    setState(() => _selected = day);
  }

  Future<void> _birthday(DateTime date) async {
    final settings = context.read<SettingsProvider>();
    final saved = settings.birthdayCalendar(date);
    final source = saved ?? calendar;
    final label = source.format(date, year: false);
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(saved == null ? 'Mark a birthday?' : 'Remove birthday?'),
        content: Text(
          saved == null
              ? 'Show the birthday scene on Overview every $label (${source.label}). Only the month and day are saved on this phone.'
              : 'Stop showing the birthday scene every $label (${source.label}).',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(saved == null ? 'Mark birthday' : 'Remove birthday'),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted) return;
    await settings.setBirthday(date, source, saved == null);
  }

  Future<void> _openSelectedDay() async {
    final day = _selected;
    if (day == null || _openingLedger) return;
    final transactions = context.read<TransactionProvider>();
    setState(() => _openingLedger = true);
    try {
      if (!CivilCalendar.display.sameMonth(transactions.currentMonth, day)) {
        await transactions.loadMonthContaining(day);
      }
      if (!mounted) return;
      if (transactions.error != null) return;
      final selection = transactions.setSelectedDay(day);
      if (selection is DayInTheFuture || selection is DayOutsideLoadedMonth) {
        return;
      }
      transactions.filter = TransactionFilter.all;
      final openLedger = widget.onOpenLedger;
      Navigator.of(context).pop();
      openLedger?.call();
    } finally {
      if (mounted) setState(() => _openingLedger = false);
    }
  }

  Future<void> _openTransaction(Transaction row) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => switch (row) {
          Expense expense => ExpenseDetailScreen(expense: expense),
          Income income => IncomeDetailScreen(income: income),
        },
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final first = _month;
    final lastDay = daysBetween(first, calendar.window(first).end);
    final plans = context.watch<ScheduleProvider?>();
    final goals =
        context.watch<SavingsProvider?>()?.goals ?? const <SavingsGoal>[];
    final byDay = <DateTime, List<Occurrence>>{};
    for (final item
        in plans?.between(first, shiftDay(first, lastDay - 1)) ??
            const <Occurrence>[]) {
      (byDay[item.due] ??= []).add(item);
    }
    final settings = context.watch<SettingsProvider>();
    final notes = <DateTime, List<String>>{};
    final symbols = <DateTime, Set<CalendarEvent>>{};
    final plannedDates = <DateTime>{};
    final money = context.watch<TransactionProvider>().money();
    for (var i = 0; i < lastDay; i++) {
      final d = shiftDay(first, i);
      final birthday = settings.birthdayCalendar(d) != null;
      final labels = [
        if (birthday) 'Birthday',
        if (BudgetPeriod.month.window(d).start == d) 'Budget month starts',
        for (final e in money.plan.pots.entries)
          if (e.value.deadline == d)
            'Savings · ${e.value.name} · ${e.value.target != null && (money.pots[e.key] ?? 0) >= e.value.target! ? "Target reached" : "Due"}',
        for (final goal in goals)
          if (goal.isActive &&
              !d.isBefore(dayOnly(goal.createdAt)) &&
              goal.period.window(d).end == shiftDay(d, 1))
            'Savings due · ${goal.name} · ${AppFormat.money(goal.targetAmount, symbol: context.read<SettingsProvider>().currency.symbol)}',
      ];
      if (labels.isNotEmpty) notes[d] = labels;
      if (labels.length > (birthday ? 1 : 0)) plannedDates.add(d);
      final events = <CalendarEvent>{if (birthday) CalendarEvent.birthday};
      for (final item in byDay[d] ?? const <Occurrence>[]) {
        if (item.change.skipped) continue;
        if (item.schedule.debt) {
          if (!item.handled) events.add(CalendarEvent.debt);
        } else if (item.schedule.payday) {
          events.add(CalendarEvent.payday);
        } else {
          plannedDates.add(d);
        }
      }
      if (events.isNotEmpty) symbols[d] = events;
    }
    final leading = first.weekday % DateTime.daysPerWeek;
    final cells = ((leading + lastDay) / 7).ceil() * 7;

    const weekdays = ['S', 'M', 'T', 'W', 'T', 'F', 'S'];

    // The scale the tints read against: the heaviest day ON THE GRID. A month
    // of small spends and a month of large ones tint by themselves.
    final currency = context.select<SettingsProvider, Currency>(
      (s) => s.currency,
    );
    final journeys = context.watch<JourneyProvider>().journeys;
    final spendByDay = _transactionsByDay.map(
      (day, rows) => MapEntry(
        day,
        sumTransactionAmounts(rows.where((row) => row.isExpense), currency),
      ),
    );
    final maxSpend = spendByDay.values.fold<double>(0, math.max);
    final selected = _selected;

    final today = dayOnly(DateTime.now());
    final todaySelected = selected == today;
    void goToToday() {
      final month = calendar.window(today).start;
      if (month == _month) {
        _selectDay(today);
        return;
      }
      AppHaptics.select();
      setState(() {
        _month = month;
        _selected = today;
        _transactionsByDay = const {};
      });
      _load();
    }

    final plansButton = plans == null
        ? null
        : TextButton.icon(
            onPressed: () async {
              await SchedulesScreen.open(context, date: _selected ?? _month);
              if (mounted) await _load();
            },
            icon: const Icon(Icons.event_note_outlined),
            label: const Text('Bills & paydays'),
          );
    final dayPanel = _SelectedDayPanel(
      day: selected,
      plans: byDay[selected] ?? const [],
      notes: notes[selected] ?? const [],
      reload: _load,
      transactions: _transactionsByDay[selected] ?? const [],
      journeys: selected == null
          ? const []
          : journeys.where((journey) => journey.coversDay(selected)).toList(),
      currency: currency,
      loading: _loading,
      onOpen:
          selected == null ||
              selected.isAfter(DateTime.now()) ||
              !AppDateWindow.isNavigable(selected, DateTime.now()) ||
              _loading ||
              _openingLedger
          ? null
          : _openSelectedDay,
      onOpenTransaction: _openTransaction,
    );
    final Color monthInk = isDaypass ? Colors.white : scheme.onSurface;
    final Widget previous = IconButton(
      key: CalendarScreen.prevMonthKey,
      color: monthInk,
      disabledColor: monthInk.withValues(alpha: .45),
      tooltip: _canGoBack
          ? 'Previous month'
          : 'Earliest month is ${calendar.title(_floor)}',
      onPressed: _canGoBack ? () => _step(-1) : null,
      icon: const Icon(Icons.chevron_left_rounded),
    );
    final Widget next = IconButton(
      key: CalendarScreen.nextMonthKey,
      color: monthInk,
      disabledColor: monthInk.withValues(alpha: .45),
      tooltip: _canGoForward ? 'Next month' : 'Last planning month',
      onPressed: _canGoForward ? () => _step(1) : null,
      icon: const Icon(Icons.chevron_right_rounded),
    );
    final monthLabel = Text(
      calendar.title(_month),
      key: CalendarScreen.monthLabelKey,
      textAlign: TextAlign.center,
      style: AppType.screenTitleOf(context)
          .copyWith(color: monthInk, fontFamily: isDaypass ? null : 'serif'),
    );
    final todayButton = TextButton.icon(
      onPressed: todaySelected ? null : goToToday,
      icon: const Icon(Icons.today_outlined),
      label: const Text('Today'),
    );
    final legend = Builder(
      builder: (context) {
        final tokens = AppTokens.of(context);
        return Wrap(
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.xxs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _LegendMarker.spending(
              color: tokens.expense,
              label: 'Transactions',
            ),
            _LegendMarker.journey(color: tokens.primary, label: 'Journey'),
            // The FILL is a second spend dimension: the dot says a day
            // has spending, the wash says how heavy the day was. A key
            // that named only the dot left the tint unreadable.
            if (plannedDates.isNotEmpty)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox.square(
                    dimension: 7,
                    child: ColoredBox(color: tokens.primary),
                  ),
                  const SizedBox(width: 6),
                  Text('Plans', style: AppType.meta(scheme)),
                ],
              ),
            for (final event in CalendarEvent.values)
              if (symbols.values.any((set) => set.contains(event)))
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      settings.eventIcon(event),
                      size: 15,
                      color: scheme.primary,
                    ),
                    const SizedBox(width: 4),
                    Text(event.label, style: AppType.meta(scheme)),
                  ],
                ),
            _LegendMarker.intensity(
              color: tokens.textPrimary.withValues(alpha: _DayCell.tints),
              label: 'Spend intensity (${currency.code})',
            ),
          ],
        );
      },
    );
    final anchor = selected ?? first;
    final number = daysBetween(first, anchor) + 1;
    // Keep the week's positions fixed while selecting days within the strip.
    final start = ((number - 1) ~/ 7 * 7).clamp(0, lastDay - 7);
    void move(int delta) {
      final target = shiftDay(anchor, delta);
      final month = calendar.window(target).start;
      if (month.isBefore(_floor) || month.isAfter(_ceiling)) return;
      if (month != first) _step(delta.sign);
      _selectDay(target);
    }

    final toggle = TextButton.icon(
      key: const ValueKey('calendar-view'),
      icon: Icon(
        _showMonth
            ? (isDaypass ? Icons.view_week_outlined : Icons.menu_book_outlined)
            : Icons.calendar_month_outlined,
      ),
      label: Text(_showMonth ? (isDaypass ? 'Week' : 'Journal') : 'Month'),
      onPressed: () => setState(() => _showMonth = !_showMonth),
    );
    final toolbar = Wrap(
      spacing: 4,
      children: [toggle, todayButton, ?plansButton],
    );
    final monthRow = Row(
      children: [
        previous,
        Expanded(
          child: FittedBox(fit: BoxFit.scaleDown, child: monthLabel),
        ),
        next,
      ],
    );
    final indexDates =
        [for (var i = lastDay - 1; i >= 0; i--) shiftDay(first, i)].where(
          (date) =>
              date != selected &&
              (_transactionsByDay.containsKey(date) ||
                  byDay.containsKey(date) ||
                  notes.containsKey(date) ||
                  journeys.any((j) => j.coversDay(date))),
        );
    final step = isDaypass ? 7 : 1;
    final unit = isDaypass ? 'week' : 'day';
    final browse = Row(
      children: [
        IconButton(
          tooltip: 'Previous $unit',
          onPressed: _canGoBack || number > step ? () => move(-step) : null,
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        Expanded(
          child: Center(
            child: Text(
              isDaypass
                  ? '${start + 1} – ${start + 7}'
                  : 'Page $number of $lastDay',
              style: AppType.meta(scheme),
            ),
          ),
        ),
        IconButton(
          tooltip: 'Next $unit',
          onPressed: _canGoForward || number + step <= lastDay
              ? () => move(step)
              : null,
          icon: const Icon(Icons.arrow_forward_rounded),
        ),
      ],
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('Calendar'),
        actions: [
          IconButton(
            key: const ValueKey('calendar-icons'),
            tooltip: 'Event icons',
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              showDragHandle: true,
              useSafeArea: true,
              isScrollControlled: true,
              constraints: const BoxConstraints(maxWidth: 480),
              builder: (_) => ChangeNotifierProvider.value(
                value: settings,
                child: const _EventIcons(),
              ),
            ),
            icon: const Icon(Icons.tune_rounded),
          ),
          if (selected != null)
            IconButton(
              key: const ValueKey('calendar-birthday'),
              tooltip: settings.birthdayCalendar(selected) == null
                  ? 'Mark birthday'
                  : 'Remove birthday',
              icon: Icon(
                settings.birthdayCalendar(selected) == null
                    ? Icons.cake_outlined
                    : Icons.cake,
              ),
              onPressed: () => _birthday(selected),
            ),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          MediaQuery.sizeOf(context).width < 376 ? 8 : 16,
          0,
          MediaQuery.sizeOf(context).width < 376 ? 8 : 16,
          28,
        ),
        children: [
          if (isDaypass)
            Material(
              color: AppTheme.banner(context),
              borderRadius: BorderRadius.circular(22),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    monthRow,
                    if (!_showMonth)
                      GestureDetector(
                        onHorizontalDragEnd: (e) {
                          final v = e.primaryVelocity ?? 0;
                          if (v.abs() > 100) move(v < 0 ? 7 : -7);
                        },
                        child: Row(
                          children: [
                            for (var i = start; i < start + 7; i++)
                              Expanded(
                                child: Builder(
                                  builder: (context) {
                                    final d = shiftDay(first, i);
                                    final active = d == selected;
                                    final events =
                                        symbols[d] ?? const <CalendarEvent>{};
                                    final hasEntry =
                                        _transactionsByDay.containsKey(d) ||
                                        plannedDates.contains(d) ||
                                        journeys.any((j) => j.coversDay(d));
                                    final ink = active
                                        ? scheme.onPrimaryContainer
                                        : Colors.white;
                                    return Semantics(
                                      selected: active,
                                      onTap: () => _selectDay(d),
                                      button: true,
                                      label: [
                                        calendar.format(d),
                                        for (final e in events) e.label,
                                        if (hasEntry) 'activity',
                                      ].join(', '),
                                      excludeSemantics: true,
                                      child: InkWell(
                                        key: ValueKey('week-day-${i + 1}'),
                                        onTap: () => _selectDay(d),
                                        child: Container(
                                          decoration: BoxDecoration(
                                            color: active
                                                ? scheme.primaryContainer
                                                : null,
                                            borderRadius: BorderRadius.circular(
                                              22,
                                            ),
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 10,
                                          ),
                                          child: Column(
                                            children: [
                                              Text(
                                                weekdays[d.weekday % 7],
                                                style: TextStyle(color: ink),
                                              ),
                                              const SizedBox(height: 5),
                                              FittedBox(
                                                child: Text(
                                                  '${i + 1}',
                                                  style: TextStyle(
                                                    color: ink,
                                                    fontSize: 18,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(height: 5),
                                              _DayMarks(
                                                date: d,
                                                events: events,
                                                ink: ink,
                                                extra: [
                                                  if (hasEntry)
                                                    Container(
                                                      width: 5,
                                                      height: 5,
                                                      decoration: BoxDecoration(
                                                        shape: BoxShape.circle,
                                                        color: ink,
                                                      ),
                                                    ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            )
          else ...[
            monthRow,
            Divider(height: 1, color: scheme.outlineVariant),
          ],
          if (!_showMonth && isDaypass) browse,
          toolbar,
          if (_showMonth) ...[
            Row(
              spacing: 4,
              children: weekdays
                  .map(
                    (d) => Expanded(
                      child: Center(
                        child: Text(d, style: AppType.meta(scheme)),
                      ),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: AppSpacing.xs),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7,
                mainAxisExtent: 50,
                crossAxisSpacing: 4,
                mainAxisSpacing: 4,
              ),
              itemCount: cells,
              itemBuilder: (context, index) {
                final dayNumber = index - leading + 1;
                if (dayNumber < 1 || dayNumber > lastDay) {
                  return const SizedBox.shrink();
                }
                final date = shiftDay(first, dayNumber - 1);
                return _DayCell(
                  date: date,
                  number: dayNumber,
                  planned: plannedDates.contains(date),
                  events: symbols[date] ?? const {},
                  spend: spendByDay[date] ?? 0,
                  maxSpend: maxSpend,
                  tint: _DayCell.tintFor(
                    spendByDay[date] ?? 0,
                    maxOf: maxSpend,
                  ),
                  hasSpending: _transactionsByDay.containsKey(date),
                  hasJourney: journeys.any(
                    (journey) => journey.coversDay(date),
                  ),
                  selected: _selected == date,
                  onTap: () => _selectDay(date),
                );
              },
            ),
            const SizedBox(height: AppSpacing.md),
            legend,
            const SizedBox(height: AppSpacing.sm),
          ] else if (!isDaypass) ...[
            if (selected != null)
              Row(
                children: [
                  Text(
                    number.toString().padLeft(2, '0'),
                    style: TextStyle(
                      fontFamily: 'serif',
                      height: 1.1,
                      fontSize: 62,
                      color: scheme.primary,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          DateFormat.EEEE().format(anchor),
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontFamily: 'serif',
                          ),
                        ),
                        Text(
                          todaySelected ? 'Today' : 'Daily journal',
                          style: AppType.meta(scheme),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            browse,
            Divider(height: 1, color: scheme.primary),
          ],
          dayPanel,
          if (!isDaypass && !_showMonth && indexDates.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text(
              'Other days this month',
              style: theme.textTheme.titleLarge?.copyWith(fontFamily: 'serif'),
            ),
            const SizedBox(height: 8),
            for (final d in indexDates)
              Builder(
                builder: (context) {
                  final entries = _transactionsByDay[d]?.length ?? 0;
                  final labels = [
                    if (entries > 0)
                      '$entries ${entries == 1 ? "entry" : "entries"}',
                    if (journeys.any((j) => j.coversDay(d))) 'Trip',
                    if (notes.containsKey(d) || byDay.containsKey(d)) 'Plans',
                  ];
                  return Column(
                    children: [
                      const Divider(height: 1),
                      ListTile(
                        key: ValueKey('journal-day-${calendar.parts(d).day}'),
                        contentPadding: EdgeInsets.zero,
                        leading: Text(
                          calendar.parts(d).day.toString().padLeft(2, '0'),
                          style: TextStyle(
                            fontFamily: 'serif',
                            fontSize: 24,
                            color: scheme.primary,
                          ),
                        ),
                        title: Text(DateFormat.EEEE().format(d)),
                        subtitle: Text(labels.join(' · ')),
                        trailing: const Icon(Icons.north_east_rounded),
                        onTap: () {
                          final position = Scrollable.of(context).position;
                          _selectDay(d);
                          position.jumpTo(0);
                        },
                      ),
                    ],
                  );
                },
              ),
          ],
        ],
      ),
    );
  }
}

class _EventIcons extends StatelessWidget {
  const _EventIcons();
  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final theme = Theme.of(context);
    final c = theme.colorScheme;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Event icons',
                    style: theme.textTheme.headlineSmall,
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            for (final event in CalendarEvent.values) ...[
              const SizedBox(height: 16),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 8,
                children: [
                  Text(event.label, style: theme.textTheme.titleMedium),
                  Text(
                    settings.eventChoice(event),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: c.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                runSpacing: 4,
                children: [
                  for (final choice in event.choices.entries)
                    IconButton(
                      key: ValueKey('event-${event.name}-${choice.key}'),
                      tooltip: '${event.label} · ${choice.key}',
                      isSelected: settings.eventChoice(event) == choice.key,
                      icon: Icon(choice.value),
                      style: IconButton.styleFrom(
                        minimumSize: const Size.square(48),
                        backgroundColor:
                            settings.eventChoice(event) == choice.key
                            ? c.primary
                            : c.surfaceContainerHigh,
                        foregroundColor:
                            settings.eventChoice(event) == choice.key
                            ? c.onPrimary
                            : c.onSurface,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: () => settings.setEventIcon(event, choice.key),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 20),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed:
                    CalendarEvent.values.any(
                      (e) => settings.eventChoice(e) != e.defaultChoice,
                    )
                    ? () async {
                        await Future.wait([
                          for (final e in CalendarEvent.values)
                            settings.setEventIcon(e, e.defaultChoice),
                        ]);
                      }
                    : null,
                child: const Text('Restore default icons'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Only the markers shrink when several events land on the same day.
class _DayMarks extends StatelessWidget {
  const _DayMarks({
    required this.date,
    required this.events,
    required this.ink,
    required this.extra,
  });
  final DateTime date;
  final Set<CalendarEvent> events;
  final Color ink;
  final List<Widget> extra;
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 16,
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 2,
        children: [
          for (final event in events)
            Icon(
              context.read<SettingsProvider>().eventIcon(event),
              key: ValueKey('calendar-${event.name}-${date.day}'),
              color: ink,
              size: 15,
            ),
          ...extra,
        ],
      ),
    ),
  );
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.date,
    required this.number,
    required this.planned,
    required this.events,
    required this.spend,
    required this.maxSpend,
    required this.tint,
    required this.hasSpending,
    required this.hasJourney,
    required this.onTap,
    this.selected = false,
  });

  final DateTime date;
  final int number;
  final bool planned;
  final Set<CalendarEvent> events;

  /// The day's own expense total, for the tint step and the dot's size. A day
  /// with income only has a zero spend and takes the plainest tint.
  final double spend;

  /// The heaviest day on the grid, so the dot can scale relative to the month.
  final double maxSpend;

  /// Which of three tints the day earns, decided by the SCREEN against the
  /// heaviest day of the month — a cell cannot see its neighbours, and a month
  /// of small spends and a month of large ones should tint by themselves.
  final int tint;
  final bool hasSpending;
  final bool hasJourney;
  final VoidCallback onTap;

  /// The day is HELD -- chosen, not yet opened.
  ///
  /// Outlined, not filled: a fill means "spending happened here" and is already
  /// spoken for. So the selection is a ring around the cell, which cannot be
  /// confused with the data the cell is reporting.
  final bool selected;

  /// How much of [AppTokens.textPrimary] each spend step blends in.
  ///
  /// NEUTRAL on purpose: the old tint was primary, the same hue as the journey
  /// bar and ring, so a day with spending and a day with a journey both looked
  /// amber. The tint now carries only intensity; expense (the spend dot) and
  /// primary (the journey bar and selection ring) keep their meanings.
  static const List<double> _tints = [0.10, 0.20, 0.30];

  /// The strongest tint, for the legend's key. Named so the key and the grid
  /// cannot drift apart.
  static double get tints => _tints.last;

  /// The dot's diameter for [spend], against the heaviest day of the grid.
  ///
  /// The SIZE is the reading: a month of small spends and a month of large
  /// ones both fill the range, and a heavy day is a bigger mark rather than
  /// only a darker one. 3dp is the floor so a day with any spend is visible.
  static double dotSizeFor(double spend, {required double maxOf}) {
    if (spend <= 0) return 0;
    if (maxOf <= 0) return 3;
    final share = (spend / maxOf).clamp(0.0, 1.0);
    return 3 + (share * 4);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);
    final isToday = DateUtils.isSameDay(date, DateTime.now());

    final tinted = hasSpending && tint >= 0;
    // SELECTED IS A RING, NOTHING ELSE. A selected day used to keep its spend
    // wash, so the one shape that means "held" was also the shape that means
    // "money happened here". The wash is data; the ring is choice.
    final fill = tinted && !selected
        ? tokens.textPrimary.withValues(alpha: _tints[tint])
        : null;
    final ink = scheme.onSurface;
    final dotSize = hasSpending ? dotSizeFor(spend, maxOf: maxSpend) : 0.0;

    return Semantics(
      button: true,
      label:
          '$number'
          '${planned ? ', planned items' : ''}'
          '${events.map((e) => ', ${e.label}').join()}'
          '${hasSpending ? ', has transactions' : ''}'
          '${hasJourney ? ', journey' : ''}'
          '${selected ? ', selected' : ''}'
          '${isToday ? ', today' : ''}',
      selected: selected,
      child: InkWell(
        key: CalendarScreen.dayKey(number),
        borderRadius: AppRadii.controlRadius,
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            color:
                fill ??
                (events.isNotEmpty && !selected
                    ? scheme.primaryContainer.withValues(alpha: .86)
                    : isDaypass
                    ? scheme.primaryContainer.withValues(alpha: .30)
                    : null),
            borderRadius: isDaypass ? BorderRadius.circular(10) : null,
            // The selected ring is primary and is the ONLY thing selection
            // draws. Today has no outline of its own: a second stroke on the
            // cell competed with the ring, and "today" is already stated in
            // the number's weight and the mark beneath it.
            border: selected
                ? Border.all(color: scheme.primary, width: 2)
                : isDaypass
                ? null
                : Border(bottom: BorderSide(color: scheme.outlineVariant)),
          ),
          alignment: Alignment.center,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '$number',
                    style: AppType.body(scheme).copyWith(
                      color: ink,
                      fontWeight:
                          tinted || isToday || selected || events.isNotEmpty
                          ? FontWeight.w600
                          : FontWeight.w400,
                    ),
                  ),
                ),
              ),
              _DayMarks(
                date: date,
                events: events,
                ink: tinted || selected ? ink : scheme.onPrimaryContainer,
                extra: [
                  if (planned)
                    Container(width: 6, height: 6, color: tokens.primary),
                  if (isToday && !selected)
                    Container(
                      key: ValueKey('calendar-today-dot-${date.day}'),
                      width: 3,
                      height: 3,
                      decoration: BoxDecoration(
                        color: tokens.textSecondary,
                        shape: BoxShape.circle,
                      ),
                    ),
                  if (hasSpending)
                    Container(
                      key: ValueKey('calendar-spend-dot-${date.day}'),
                      width: math.max(3, dotSize),
                      height: math.max(3, dotSize),
                      decoration: BoxDecoration(
                        color: tokens.expense,
                        shape: BoxShape.circle,
                      ),
                    ),
                ],
              ),
              if (hasJourney)
                Container(
                  key: ValueKey('calendar-journey-bar-${date.day}'),
                  width: 14,
                  height: 3,
                  decoration: BoxDecoration(
                    color: tokens.primary,
                    borderRadius: AppRadii.slipRadius,
                  ),
                )
              else
                const SizedBox(height: 3),
            ],
          ),
        ),
      ),
    );
  }

  /// Which of the three tint steps [spend] earns, against [maxOf] — the
  /// heaviest day of the month. Negative is "no tint": the day has no spending.
  static int tintFor(double spend, {required double maxOf}) {
    if (spend <= 0) return -1;
    if (maxOf <= 0) return 0;
    final share = spend / maxOf;
    if (share > 2 / 3) return 2;
    if (share > 1 / 3) return 1;
    return 0;
  }
}

/// One entry in the key under the grid.
///
/// The two markers differ in SHAPE, not only in tone: spending is the round
/// wash a tinted cell reads as, a journey day is the bar under its number.
class _LegendMarker extends StatelessWidget {
  const _LegendMarker.spending({required this.color, required this.label})
    : shape = _LegendShape.dot;

  const _LegendMarker.journey({required this.color, required this.label})
    : shape = _LegendShape.bar;

  const _LegendMarker.intensity({required this.color, required this.label})
    : shape = _LegendShape.tile;

  final Color color;
  final String label;
  final _LegendShape shape;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        switch (shape) {
          _LegendShape.bar => Container(
            width: 14,
            height: 3,
            decoration: BoxDecoration(
              color: color,
              borderRadius: AppRadii.slipRadius,
            ),
          ),
          // The intensity key is the WASH itself: a tile filled like a day
          // with spend. It is square so it cannot be read as the spend dot.
          _LegendShape.tile => Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: color,
              borderRadius: AppRadii.controlRadius,
            ),
          ),
          _LegendShape.dot => Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
        },
        const SizedBox(width: AppSpacing.xs),
        // The key can sit on a 360dp phone at 1.3x, where the longest label
        // ("Spend intensity (NPR)") is wider than the row. It ellipsises
        // instead of painting a stripe across the calendar.
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppType.meta(Theme.of(context).colorScheme),
          ),
        ),
      ],
    );
  }
}

enum _LegendShape { dot, bar, tile }

/// The held day's answer: which day, what it cost, its rows, and the one
/// button that commits it.
class _SelectedDayPanel extends StatelessWidget {
  const _SelectedDayPanel({
    required this.day,
    required this.plans,
    required this.notes,
    required this.reload,
    required this.transactions,
    required this.journeys,
    required this.currency,
    required this.loading,
    required this.onOpen,
    required this.onOpenTransaction,
  });

  /// The held day, or null after a month change cleared it.
  final DateTime? day;
  final List<Occurrence> plans;
  final List<String> notes;
  final Future<void> Function() reload;
  final List<Transaction> transactions;
  final List<Journey> journeys;
  final Currency currency;
  final bool loading;
  final ValueChanged<Transaction> onOpenTransaction;

  /// Null when no day is held: the action is present but disabled, because the
  /// summary itself is always present.
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final spent = transactionAmountsByCurrency(
      transactions.where((row) => row.isExpense),
      currency,
    );
    final income = transactionAmountsByCurrency(
      transactions.where((row) => row.isIncome),
      currency,
    );

    final panelColor = scheme.surfaceContainerLow;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: panelColor,
        borderRadius: isDaypass ? BorderRadius.circular(16) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final title = Text(
                day == null
                    ? 'No day selected'
                    : CivilCalendar.display == CivilCalendar.bs
                    ? AppFormat.dayMonth(day!)
                    : DateFormat('EEEE, MMMM d').format(day!),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppType.rowTitle(scheme),
              );
              final open = AppButton.tertiary(
                key: const ValueKey('calendar-open-selected-day'),
                label: 'Open transactions',
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                onPressed: onOpen,
              );
              if (constraints.maxWidth <
                  MediaQuery.textScalerOf(context).scale(326)) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(fit: BoxFit.scaleDown, child: title),
                    Align(alignment: Alignment.centerRight, child: open),
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(
                    child: FittedBox(
                      alignment: Alignment.centerLeft,
                      fit: BoxFit.scaleDown,
                      child: title,
                    ),
                  ),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: constraints.maxWidth * .58,
                    ),
                    child: open,
                  ),
                ],
              );
            },
          ),
          if (loading)
            const LinearProgressIndicator(minHeight: 2)
          else if (day != null) ...[
            for (final total in spent.entries)
              LeaderRow(
                label: 'Spent that day',
                horizontalPadding: 0,
                value: AppFormat.money(total.value, symbol: total.key.symbol),
              ),
            for (final total in income.entries)
              LeaderRow(
                label: 'Income that day',
                horizontalPadding: 0,
                value: AppFormat.money(total.value, symbol: total.key.symbol),
              ),
          ],
          for (final label in notes)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: label == CalendarEvent.birthday.label
                  ? Row(
                      children: [
                        Icon(
                          context.read<SettingsProvider>().eventIcon(
                            CalendarEvent.birthday,
                          ),
                          size: 22,
                        ),
                        const SizedBox(width: 18),
                        Expanded(child: Text(label)),
                      ],
                    )
                  : Text(label),
            ),
          for (final item in plans)
            OccurrenceTile(item: item, onChanged: reload),
          if (day != null &&
              plans.isEmpty &&
              notes.isEmpty &&
              !loading &&
              transactions.isEmpty &&
              journeys.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: Text('Nothing recorded', style: AppType.meta(scheme)),
            ),
          if (!loading)
            for (var i = 0; i < transactions.length; i++) ...[
              if (i > 0) Divider(height: 1, color: scheme.outlineVariant),
              // The shared row, with its own inset removed because the panel is
              // already padded. Its tinted category tile is what makes this read
              // as a receipt line rather than a bare icon and two strings.
              TransactionRow(
                key: ValueKey('calendar-row-${transactions[i].id}'),
                transaction: transactions[i],
                currencySymbol: currency.symbol,
                onTap: () => onOpenTransaction(transactions[i]),
                title: transactions[i].description.isEmpty
                    ? transactions[i].categoryMeta.name
                    : transactions[i].description,
                meta:
                    '${transactions[i].categoryMeta.name}, '
                    '${AppFormat.time(transactions[i].date)}',
                horizontalPadding: 0,
                // Resolved against the panel itself, so the tint sits on the
                // card's surface instead of the page behind it.
                surface: panelColor,
              ),
            ],
          if (journeys.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Text('Trips', style: AppType.rowTitle(scheme)),
            for (final journey in journeys)
              // The panel paints its own field colour, so the tile needs a
              // Material inside that decoration for its ink to be visible.
              Material(
                color: Colors.transparent,
                child: ListTile(
                  key: ValueKey('calendar-journey-${journey.id}'),
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.route_rounded),
                  title: Text(journey.title),
                  subtitle: Text(
                    DateUtils.isSameDay(day, journey.startTime)
                        ? journey.status == JourneyStatus.upcoming
                              ? 'Planned start'
                              : 'Started'
                        : DateUtils.isSameDay(day, journey.endTime)
                        ? 'Ended'
                        : journey.status == JourneyStatus.upcoming
                        ? 'Planned'
                        : 'On this day',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => JourneyDetailScreen(journey: journey),
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
