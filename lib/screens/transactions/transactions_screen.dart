import 'package:flutter/foundation.dart' show ValueListenable;

import '../schedules_screen.dart';

import 'package:daily_companion/widgets/tab_add_button.dart';
import 'package:daily_companion/services/app_haptics.dart';
import 'package:daily_companion/utils/civil_calendar.dart';
import 'package:daily_companion/widgets/civil_picker.dart';

import 'dart:async';

import 'receipt_printer.dart';
import 'receipt_layout.dart';
import '../budgets/money_plan_screen.dart';
import '../settings/category_management_screen.dart';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/budgets/budgets_screen.dart';
import 'package:daily_companion/screens/transactions/add_transaction_sheet.dart';
import 'package:daily_companion/screens/transactions/archived_transactions_screen.dart';
import 'package:daily_companion/screens/transactions/expense_detail_screen.dart';
import 'package:daily_companion/screens/transactions/income_detail_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'package:daily_companion/theme/design_roles.dart';
import 'package:daily_companion/tutorial/tutorial_controller.dart';
import 'package:daily_companion/tutorial/tutorial_target.dart';
import 'package:daily_companion/utils/date_window.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/widgets/widgets.dart';

class TransactionsScreen extends StatefulWidget {
  const TransactionsScreen({super.key, this.active = true});

  final bool active;

  @override
  State<TransactionsScreen> createState() => TransactionsScreenState();
}

class TransactionsScreenState extends State<TransactionsScreen> {
  bool _showInsights = false;

  void showLedger() {
    if (mounted && _showInsights) setState(() => _showInsights = false);
  }

  /// The row a save just printed into the ledger, if any.
  ///
  /// UI state only: the write is already committed by the provider, and this
  /// id is used for one 220ms entrance and then dropped. It is never read by
  /// anything that decides what data exists.
  String? _printInId;

  /// How many archived transactions and places sit behind the ledger banner.
  /// Read from storage, never guessed from the live month.
  int _archivedCount = 0;

  @override
  void initState() {
    super.initState();
    _loadArchivedCount();
  }

  @override
  void didUpdateWidget(covariant TransactionsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) unawaited(_loadArchivedCount());
  }

  /// Opens the expense form, for the home-screen widget's Add action.
  ///
  /// Public because `HomeScreen` owns the tab and routes the deep link through a
  /// `GlobalKey` to this state. The app bar's Add uses the chooser; the widget's
  /// button says "Add expense", so it goes straight to the expense form.
  Future<void> openAddExpense() async {
    final id = await AddTransactionSheet.showExpense(context);
    _printedIn(id);
  }

  /// The app bar's Add: the Expense/Income chooser, then the form.
  Future<void> _openAddTransaction() async {
    TutorialController.maybeOf(context)?.signal('money.addOpened');
    final id = await AddTransactionSheet.show(context);
    _printedIn(id);
  }

  /// Opens the chooser, for the Overview tab's Add.
  ///
  /// Public for the same reason as [openAddExpense]: `HomeScreen` owns the tab
  /// and reaches this state through a `GlobalKey`. The sheet is "Add
  /// transaction" and the Overview ledger shows both directions, so the
  /// direction is a real question here and gets asked.
  Future<void> openAddTransaction() => _openAddTransaction();

  /// Remembers a just-saved expense so its row can print in.
  ///
  /// A null id (income, cancel, edit) simply clears the mark: nothing new
  /// landed in this ledger.
  void _printedIn(String? id) {
    if (!mounted) return;
    setState(() => _printInId = id);
  }

  /// Re-reads how much sits in the archive so the banner can appear, change
  /// its count, or vanish after an archive, trash or restore.
  Future<void> _loadArchivedCount() async {
    try {
      final counts = await StorageService().getStorageCounts();
      final total = counts.archivedTransactions + counts.archivedPlaces;
      if (!mounted || total == _archivedCount) return;
      setState(() => _archivedCount = total);
    } catch (_) {
      // The count only drives an optional banner; a storage read that fails
      // must not take the ledger down with it.
    }
  }

  @override
  Widget build(BuildContext context) {
    final tutorialStep = TutorialController.maybeOf(context)?.currentStep?.id;
    final chartStep =
        tutorialStep == 'money.when' || tutorialStep == 'money.where';
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 72,
        title: AppType.tabTitle(context, 'Transactions'),
        actionsPadding: const EdgeInsets.only(right: AppSpacing.xs),
        actions: [
          const AppSearchButton(),
          AppCalendarButton(onOpenLedger: showLedger),
          const AppGearButton(),
        ],
      ),
      floatingActionButton: TutorialTarget(
        name: 'transactions.add',
        child: FloatingActionButton(
          key: const ValueKey('transactions-add'),
          tooltip: 'Add transaction',
          shape: const CircleBorder(),
          onPressed: () {
            AppHaptics.tap();
            _openAddTransaction();
          },
          child: const AddMark(Icons.receipt_long_outlined),
        ),
      ),
      body: Selector<TransactionProvider, (TransactionProvider, int, TransactionFilter, DateTime?)>(
        selector: (_, p) => (p, p.dataRevision, p.filter, p.selectedDay),
        builder: (context, selected, _) {
          final provider = selected.$1;
          if (provider.isLoading) {
            return const Center(child: CircularProgressIndicator());
          }
          if (provider.error != null) {
            return _ErrorState(
              message: provider.error!,
              onRetry: () => provider.goToCurrentMonth(),
            );
          }

          final currentMonth = provider.currentMonth ?? clock.now();
          // The list is the month, always. It used to switch to the search
          // result set whenever the provider said a search was active, which
          // meant leaving the search screen could leave you here looking at a
          // search you had already closed.
          final transactions = provider.filteredTransactions;

          // A SAVED ROW THE VIEW CANNOT SHOW is explained, never dropped in
          // silence. The provider records the last such write; the banner
          // below is the persistent half of the explanation and the SnackBar
          // the one-shot half. The announce memo lives on the provider — the
          // state this screen draws returns with the tab.
          final hiddenSave = provider.lastHiddenSave;
          if (widget.active &&
              hiddenSave != null &&
              provider.consumeHiddenSaveAnnouncement()) {
            if (!provider.isVisibleInCurrentView(hiddenSave)) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!mounted || !widget.active) return;
                _announceHiddenSave(provider, hiddenSave);
              });
            }
          }

          final currency = context.select<SettingsProvider, Currency>(
            (s) => s.currency,
          );
          final currencySymbol = currency.symbol;
          final entries = provider.allLiveMyLedgerTransactions();
          final balances = provider.balancesFor(entries);
          final today = clock.now();
          final funds = provider.money(unit: currency, at: today);
          final day = provider.selectedDay;
          final saved = funds.plan.savedDuring(
            day == null
                ? CivilCalendar.display.window(currentMonth)
                : (start: dayOnly(day), end: shiftDay(dayOnly(day), 1)),
            entries,
            provider.currency,
          );
          DateTime? last;
          for (final entry in entries) {
            if (!entry.date.isAfter(today) &&
                (last == null || entry.date.isAfter(last))) {
              last = entry.date;
            }
          }
          final idleDays = last == null ? 0 : today.difference(last).inDays;
          final currentCurrencyRows = provider.myLedger.where(
            (row) => row.currencyOr(currency) == currency,
          );
          final cashCount = currentCurrencyRows
              .where((row) => row.paymentMethod == PaymentMethod.cash)
              .length;
          final onlineCount = currentCurrencyRows
              .where((row) => row.paymentMethod == PaymentMethod.online)
              .length;
          final paymentSplit = onlineCount > 0
              ? provider.actualPaymentSplit
              : null;

          late final dailyTotals = [
            for (final total in provider.dailyTotals)
              DayTotal(
                date: total.day,
                income: total.income,
                expenses: total.expenses,
              ),
          ];

          // The pager's two pages, resolved once. The chips do not narrow
          // these: they are the month's categories, both directions.
          late final expenseSegments = _expenseSegments(provider);
          late final incomeSegments = _incomeSegments(provider);
          final hasInsights = provider.periodEntryCount > 0;
          final showInsights = hasInsights && (_showInsights || chartStep);

          final rows = showInsights
              ? const <Widget>[]
              : _groupTransactions(transactions, currency);

          // A tap on the page ground dismisses an open tray. Child tap handlers
          // win the arena, so this only fires where nothing else claimed the
          // tap; taps on a row or its actions behave as before.
          return GestureDetector(
            key: const ValueKey('ledger-dismiss-layer'),
            behavior: HitTestBehavior.translucent,
            onTap: SwipeActionRow.closeOpenRow,
            child: RefreshIndicator(
              onRefresh: () => provider.loadMonthContaining(currentMonth),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.only(bottom: 88),
                children: [
                  TutorialTarget(
                    name: 'money.summary',
                    child: _LedgerSummary(
                      recorded: provider.recorded,
                      idleDays: idleDays,
                      count: provider.periodEntryCount,
                      through:
                          provider.selectedDay ??
                          (CivilCalendar.display.sameMonth(
                                currentMonth,
                                clock.now(),
                              )
                              ? clock.now()
                              : shiftDay(
                                  CivilCalendar.display
                                      .window(currentMonth)
                                      .end,
                                  -1,
                                )),
                      active: widget.active,
                      monthSwitcher: _MonthSwitcher(
                        month: currentMonth,
                        onPrevious: provider.previousMonth,
                        onNext: provider.nextMonth,
                        canGoPrevious: provider.canGoToPreviousMonth,
                        canGoNext: provider.canGoToNextMonth,
                        onPickDay: () => _pickDay(context, provider),
                        selectedDayLabel: provider.selectedDay == null
                            ? null
                            : displayDay(
                                provider.selectedDay!,
                                DateFormat.yMMMMd(),
                              ),
                        onClearDay: () => _applyDaySelection(
                          ScaffoldMessenger.of(context),
                          provider,
                          provider.setSelectedDay(null),
                        ),
                      ),
                      income: provider.totalIncome,
                      spent: provider.totalExpenses,
                      saved: saved / 100,
                      protected: funds.protected / 100,
                      net: (provider.balance * 100 - saved).round() / 100,
                      netLabel: provider.selectedDay != null
                          ? 'Day’s net'
                          : CivilCalendar.display.sameMonth(
                              currentMonth,
                              clock.now(),
                            )
                          ? 'This month’s net'
                          : 'Month’s net',
                      perDay: provider.getAverageDailySpending(),
                      balance: balances[currency] ?? 0,
                      otherBalances: AppFormat.alsoCurrencyBalances(
                        balances,
                        currency,
                      ),
                      currencySymbol: currencySymbol,
                      paymentBreakdown: paymentSplit == null
                          ? null
                          : _PaymentSplitStrip(
                              key: const ValueKey('summary-payment-split'),
                              cash:
                                  (balances[currency] ?? 0) -
                                  paymentSplit.online,
                              online: paymentSplit.online,
                              cashCount: cashCount,
                              onlineCount: onlineCount,
                              currencySymbol: currencySymbol,
                            ),
                    ),
                  ),
                  _MoneySections(
                    showInsights: showInsights,
                    hasInsights: hasInsights,
                    onSelect: (value) {
                      SwipeActionRow.closeOpenRow();
                      setState(() => _showInsights = value);
                    },
                  ),
                  for (final child in <Widget>[
                    if (showInsights) ...[
                      const SizedBox(height: AppSpacing.md),
                      TransactionChartArea(
                        expenseSegments: expenseSegments,
                        incomeSegments: incomeSegments,
                        currencySymbol: currencySymbol,
                        dailyTotals: dailyTotals,
                        highlightedDate: provider.selectedDay,
                        onSelectDay: (day) => _applyDaySelection(
                          ScaffoldMessenger.of(context),
                          provider,
                          provider.setSelectedDay(day),
                        ),
                      ),
                    ] else ...[
                      if (hiddenSave != null &&
                          !provider.isVisibleInCurrentView(hiddenSave)) ...[
                        const SizedBox(height: AppSpacing.xs),
                        HiddenByFilterBanner(
                          message: _hiddenBannerMessage(provider, hiddenSave),
                          actionLabel: _hiddenBannerAction(
                            provider,
                            hiddenSave,
                          ),
                          onAction: () =>
                              _revealHiddenSave(provider, hiddenSave),
                        ),
                      ],
                      const TripOutstandingCard(),
                      const SizedBox(height: AppSpacing.xs),
                      if (_archivedCount > 0) ...[
                        _ArchivedLedgerBanner(
                          count: _archivedCount,
                          onTap: () => _openArchived(context),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                      ],
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _LedgerHeading(
                            title:
                                'Recent ${switch (provider.filter) {
                                  TransactionFilter.income => 'income',
                                  TransactionFilter.expenses => 'expenses',
                                  TransactionFilter.all => 'entries',
                                }}',
                            count: provider.selectedDay != null
                                ? '${transactions.length} on this day'
                                : _monthCountLabel(
                                    transactions.length,
                                    currentMonth,
                                  ),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          // THE LEDGER FILTER, now directly under its heading and
                          // over the list it filters. It still never narrows the
                          // charts above: the graphs carousel keeps its own
                          // Expenses/Income sub-tabs.
                          SlideSegmented(
                            key: const ValueKey('ledger-filters'),
                            labels: const ['All', 'Expenses', 'Income'],
                            selectedIndex: provider.filter.index,
                            onChanged: (index) => provider.filter =
                                TransactionFilter.values[index],
                            height: 48,
                            labelSize: 14,
                            outerRadius: 16,
                            indicatorRadius: 12,
                            indicatorKey: const ValueKey(
                              'ledger-filter-indicator',
                            ),
                            segmentKeys: const [
                              ValueKey('ledger-filter-all'),
                              ValueKey('ledger-filter-expenses'),
                              ValueKey('ledger-filter-income'),
                            ],
                          ),
                          // THE LEDGER FADES BETWEEN FILTERS.
                          //
                          // The rows under the chips answer a different question
                          // after a tap, so the whole block cross-fades in 200ms
                          // and each row slides its 8dp into place on a 20ms
                          // stagger (capped at eight, which is all that is
                          // legible at once).
                          AnimatedSwitcher(
                            duration: AppMotion.enabled(context)
                                ? const Duration(milliseconds: 200)
                                : Duration.zero,
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeOutCubic,
                            child: transactions.isEmpty
                                ? KeyedSubtree(
                                    key: ValueKey(
                                      'ledger-empty-${provider.filter.name}',
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        const SizedBox(height: AppSpacing.md),
                                        // There is no "nothing matched" state
                                        // HERE, and its absence is the fix. This
                                        // screen cannot be narrowed by a search
                                        // any more, so an empty list means the
                                        // month really is empty, and the one
                                        // message that is true is the one below.
                                        EmptyState(
                                          icon: Icons.receipt_long_rounded,
                                          // A DAY IS A DIFFERENT QUESTION.
                                          title: provider.selectedDay != null
                                              ? 'Nothing on ${displayDay(provider.selectedDay!, DateFormat.MMMd(), year: false)}'
                                              : provider.filter ==
                                                    TransactionFilter.income
                                              ? 'No income recorded'
                                              : provider.filter ==
                                                    TransactionFilter.expenses
                                              ? 'No expenses recorded'
                                              : 'No transactions yet',
                                        ),
                                      ],
                                    ),
                                  )
                                : KeyedSubtree(
                                    key: ValueKey(
                                      'ledger-${provider.filter.name}',
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        const SizedBox(height: AppSpacing.xs),
                                        for (
                                          var i = 0;
                                          i < rows.length &&
                                              i < _LedgerReveal._maxStaggered;
                                          i++
                                        )
                                          _LedgerReveal(
                                            key: ValueKey(
                                              'ledger-reveal-${provider.filter.name}-$i',
                                            ),
                                            index: i,
                                            child: rows[i],
                                          ),
                                      ],
                                    ),
                                  ),
                          ),
                        ],
                      ),
                      // Let ListView mount the rest on demand. Keep only the
                      // staggered entrance in the filter transition above.
                      ...rows.skip(_LedgerReveal._maxStaggered),
                    ],
                  ])
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                      ),
                      child: child,
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// Expense breakdown, resolved to real expense categories.
  ///
  /// The provider owns the slicing: `ExpenseCategory.other` rows can each carry
  /// a different custom name ("Coffee", "Groceries"), so they arrive here as
  /// separate segments that match the transaction tiles. Picking a single name
  /// for the whole bucket is what used to make the chart disagree with them.
  ///
  /// NOT narrowed by the type chips: the pager shows both directions of the
  /// month whatever the ledger is filtered to.
  List<CategoryBarSegment> _expenseSegments(TransactionProvider provider) {
    return provider
        .getSpendingBreakdownSlices()
        .map(
          (slice) => CategoryBarSegment(meta: slice.meta, amount: slice.amount),
        )
        .toList(growable: false);
  }

  /// Income breakdown, keyed by income category id so metadata resolves.
  List<CategoryBarSegment> _incomeSegments(TransactionProvider provider) {
    return provider.getIncomeBreakdown().map((entry) {
      return CategoryBarSegment(
        meta: CategoryRegistry.metaForIncome(entry.key),
        amount: entry.value,
      );
    }).toList();
  }

  /// Opens the day picker, starting on the month on screen.
  ///
  /// NAVIGABLE, because a picker scoped to one month cannot reach any day
  /// outside it. "Jump to the 12th" and the 12th is in August while September
  /// is on screen, so the answer is to go back a month on the card first, then
  /// open this — a two-step errand for a one-step question, and the old build
  /// proved it worse than that: it drew chevrons that did nothing.
  ///
  /// Bounded by [AppDateWindow], the same floor and ceiling the month chevrons
  /// on the card use. A day filter is a view of recorded transactions, so it
  /// stops at the earliest month the app will let you record anything in and at
  /// the current month, because a future month is not a thing that has happened.
  ///
  /// Days that actually have transactions are marked, so the picker is not 30
  /// equally plausible empty cells. Only days up to today are offered: a
  /// transaction cannot have been recorded on a day that has not happened.
  Future<void> _pickDay(
    BuildContext context,
    TransactionProvider provider,
  ) async {
    // Captured before the sheet opens, so nothing reads `context` after an await.
    final messenger = ScaffoldMessenger.of(context);

    final picked = await showModalBottomSheet<DayPick>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => _DayPickerSheet(
        initialMonth: provider.currentMonth ?? clock.now(),
        selectedDay: provider.selectedDay,
        daysWithData: provider.daysWithTransactions,
      ),
    );

    // A DISMISS and a "Whole month" are different intentions, and for a long
    // time they were both null. Swiping the sheet away silently cleared the day
    // filter, so selecting a day and then changing your mind about the sheet
    // changed the view anyway.
    if (picked == null || picked.isDismissed) return;
    if (picked.result == DayPickResult.wholeMonth) {
      _applyDaySelection(messenger, provider, provider.setSelectedDay(null));
      return;
    }
    // The day may be in a month the ledger is not showing — the picker spans the
    // whole [AppDateWindow] precisely so that it can. `setSelectedDay` REFUSES a
    // day outside the loaded month, which is right: it cannot show a day whose
    // transactions it has not read. So the month is loaded first, and the two
    // steps cannot be separated or the tap silently does nothing — which is the
    // symptom this was reported as.
    final day = picked.day;
    // Non-null only for [DayPickResult.day], which is the only branch left here.
    if (day == null) return;
    final loaded = provider.currentMonth;
    if (loaded != null && !CivilCalendar.display.sameMonth(loaded, day)) {
      await provider.loadMonthContaining(day);
    }
    if (!context.mounted) return;
    _applyDaySelection(messenger, provider, provider.setSelectedDay(day));
  }

  /// Makes the outcome of a day tap VISIBLE.
  ///
  /// A tap that changes nothing must say so. Without this, selecting a day in
  /// another month, or re-tapping the day already on screen, did nothing at all
  /// and was indistinguishable from a tap that had not registered -- which is how
  /// a working control comes to look broken.
  void _applyDaySelection(
    ScaffoldMessengerState messenger,
    TransactionProvider provider,
    DaySelectionOutcome outcome,
  ) {
    final message = switch (outcome) {
      DayOutsideLoadedMonth(:final loadedMonth) =>
        'That day is in ${CivilCalendar.display.range(loadedMonth)}, which is not '
            'the month on screen.',
      DayInTheFuture() => 'That day has not happened yet.',
      DayAlreadySelected() => 'Already showing that day.',
      DaySelectionAlreadyWholeMonth() => 'Already showing the whole month.',
      DaySelected() || DaySelectionCleared() => null,
    };
    if (message == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  // ===== explaining a save the view cannot show (B4) =====

  /// True when the All/Expenses/Income chip itself excludes [row].
  bool _typeFilterHides(TransactionFilter filter, Transaction row) =>
      switch (filter) {
        TransactionFilter.all => false,
        TransactionFilter.expenses => !row.isExpense,
        TransactionFilter.income => !row.isIncome,
      };

  /// True when [row] belongs to a month other than the one on screen.
  bool _otherMonth(TransactionProvider provider, Transaction row) {
    final month = provider.currentMonth;
    return !CivilCalendar.display.sameMonth(month, row.date);
  }

  /// The banner copy: what is hiding the row, and that it exists at all.
  ///
  /// The chip case is phrased exactly as the spec's example — `1 transaction
  /// hidden by the Income filter` — because naming the chip is what turns a
  /// mysterious empty list into a toggle the user can read.
  String _hiddenBannerMessage(TransactionProvider provider, Transaction row) {
    if (_otherMonth(provider, row) && !_typeFilterHides(provider.filter, row)) {
      // The row's own month, but the SAME phrasing the SnackBar uses: "saved
      // in September" read as a double verb and answered the wrong question —
      // the save happened NOW, the row BELONGS to September.
      return '1 transaction hidden — it belongs to ${CivilCalendar.display.range(row.date, year: false)}';
    }
    return '1 transaction ${_hiddenReason(provider, row)}';
  }

  /// The banner's action: what the one tap will do.
  String _hiddenBannerAction(TransactionProvider provider, Transaction row) {
    if (_typeFilterHides(provider.filter, row)) return 'Show all';
    if (_otherMonth(provider, row)) {
      return 'Open ${CivilCalendar.display.range(row.date, year: false)}';
    }
    return 'Show ${displayDay(row.date, DateFormat.MMMd(), year: false)}';
  }

  /// Why the row is not on screen, phrased for a one-line explanation.
  String _hiddenReason(TransactionProvider provider, Transaction row) {
    if (_typeFilterHides(provider.filter, row)) {
      return 'hidden by the ${_filterName(provider.filter)} filter';
    }
    if (provider.selectedDay != null && !_otherMonth(provider, row)) {
      return 'hidden by the day filter';
    }
    if (_otherMonth(provider, row)) {
      // "saved in <month>" repeated the verb of the sentence it was glued
      // onto (`Expense saved for Sep 5 — saved in September`); a reason the
      // reader answers with a second name is stated as belonging.
      return 'it belongs to ${CivilCalendar.display.range(row.date, year: false)}';
    }
    return 'hidden by the current view';
  }

  String _filterName(TransactionFilter filter) => switch (filter) {
    TransactionFilter.income => 'Income',
    TransactionFilter.expenses => 'Expenses',
    TransactionFilter.all => 'all',
  };

  /// The one-shot SnackBar: the row was saved, here is why you cannot see it.
  void _announceHiddenSave(TransactionProvider provider, Transaction row) {
    final kind = row.isExpense ? 'Expense' : 'Income';
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          duration: AppSnackBar.duration,
          content: Text(
            '$kind saved for ${displayDay(row.date, DateFormat.MMMd(), year: false)} — '
            '${_hiddenReason(provider, row)}',
          ),
          action: SnackBarAction(
            label: _otherMonth(provider, row)
                ? 'Open ${CivilCalendar.display.range(row.date, year: false)}'
                : 'Show',
            onPressed: () => _revealHiddenSave(provider, row),
          ),
        ),
      );
  }

  /// Brings the just-saved row back on screen, doing everything it takes.
  ///
  /// One action performing every step — clear the type chip, clear the day
  /// filter, move to the row's month — so "Show all" on a September row
  /// cannot clear the chips and leave the row still off screen. The month
  /// move is a READ of another month, never a write, so it is safe to run
  /// straight from a tap or a SnackBar action.
  Future<void> _revealHiddenSave(
    TransactionProvider provider,
    Transaction row,
  ) async {
    if (provider.filter != TransactionFilter.all) {
      provider.filter = TransactionFilter.all;
    }
    final day = provider.selectedDay;
    if (day != null &&
        (day.year != row.date.year ||
            day.month != row.date.month ||
            day.day != row.date.day)) {
      // Cleared rather than re-pointed at the row's day: the point is that
      // nothing hides the row any more, and a whole month is the honest
      // default view. `setSelectedDay` also refuses days outside the loaded
      // month, so loading first and selecting after would be two coupled
      // steps where one clear is enough.
      provider.setSelectedDay(null);
    }
    if (_otherMonth(provider, row)) {
      await provider.loadMonthContaining(row.date);
    }
  }

  List<Widget> _groupTransactions(
    List<Transaction> transactions,
    Currency currency,
  ) {
    final sorted = transactionsNewestFirst(transactions);

    // The day's signed NET, summed once for the header that names the day.
    // Expense rows are negative, income rows positive, so the header states the
    // same number the rows under it add up to: a spend-only day is an outflow,
    // an income-only day is money in, and a mixed day is its net. Totalled from
    // the same sorted list that is about to be grouped, so header and rows
    // cannot disagree.
    final dayNet = <DateTime, Map<Currency, double>>{};
    for (final transaction in sorted) {
      final day = DateTime(
        transaction.date.year,
        transaction.date.month,
        transaction.date.day,
      );
      final signed = transaction.isExpense
          ? -transaction.amount
          : transaction.amount;
      final totals = dayNet.putIfAbsent(day, () => {});
      totals.update(
        transaction.currencyOr(currency),
        (sum) => sum + signed,
        ifAbsent: () => signed,
      );
    }

    final widgets = <Widget>[];
    DateTime? lastDay;

    for (final transaction in sorted) {
      final day = DateTime(
        transaction.date.year,
        transaction.date.month,
        transaction.date.day,
      );
      if (day != lastDay) {
        lastDay = day;
        final totals = dayNet[day]!;
        final firstCurrency = totals.containsKey(currency)
            ? currency
            : totals.keys.first;
        widgets.add(
          // THE DAY: date left, the day's signed net right, no leader.
          // Keyed so adding a transaction to an earlier day cannot make the
          // header under it rebuild as a different day.
          TransactionDayHeader(
            key: ValueKey<String>('day-${day.toIso8601String()}'),
            label: _dayLabel(day),
            horizontalPadding: 0,
            total: totals[firstCurrency]!,
            currencySymbol: firstCurrency.symbol,
            additionalTotals: [
              for (final entry in totals.entries)
                if (entry.key != firstCurrency)
                  (amount: entry.value, symbol: entry.key.symbol),
            ],
          ),
        );
      }
      widgets.add(
        Builder(
          key: ValueKey('ledger-entry-${transaction.id}'),
          builder: (_) {
            final title = _rowTitle(transaction);
            final tile = SwipeActionRow(
              // Stable identity for a row that moves: a new transaction, a delete or
              // a month change all reorder this list. The inner row keeps the id key
              // the existing tests and print-in animation look up.
              key: ValueKey<String>('swipe-wrapper-${transaction.id}'),
              id: transaction.id,
              title: title,
              onDetail: () => _openTransaction(context, transaction),
              onArchive: () => _archiveTransaction(context, transaction),
              onDelete: () => _trashTransaction(context, transaction),
              child: TransactionRow(
                key: ValueKey<String>(transaction.id),
                transaction: transaction,
                currencySymbol: currency.symbol,
                title: title,
                meta: _rowMeta(transaction),
                onTap: () => _openTransaction(context, transaction),
                horizontalPadding: 0,
              ),
            );
            return transaction.id == _printInId
                ? PrintInRow(
                    key: ValueKey<String>('print-in-${transaction.id}'),
                    // Drop the mark once it has played, so scrolling this row out
                    // of the lazy list and back cannot replay it — and a later
                    // save of a different row still gets its own entrance.
                    onFinished: () {
                      if (_printInId == transaction.id) {
                        setState(() => _printInId = null);
                      }
                    },
                    child: tile,
                  )
                : tile;
          },
        ),
      );
    }
    return widgets;
  }

  /// The row's title: a real description, or the category when the form
  /// stored the category name in an empty description.
  String _rowTitle(Transaction transaction) {
    final description = transaction.description.trim();
    final meta = transaction.categoryMeta;
    final hasRealDescription =
        description.isNotEmpty &&
        description.toLowerCase() != meta.name.trim().toLowerCase();
    return hasRealDescription ? description : meta.name;
  }

  /// The row's second line, in prose order and without middle dots.
  String _rowMeta(Transaction transaction) {
    final meta = transaction.categoryMeta;
    final description = transaction.description.trim();
    final hasRealDescription =
        description.isNotEmpty &&
        description.toLowerCase() != meta.name.trim().toLowerCase();
    final locationName = transaction.locationId == null
        ? null
        : context
              .read<LocationProvider>()
              .getLocationById(transaction.locationId!)
              ?.name;
    return [
      if (hasRealDescription) meta.name,
      AppFormat.time(transaction.date),
      ?locationName,
    ].join(', ');
  }

  void _openTransaction(BuildContext context, Transaction transaction) {
    // Tapping another row is a tap outside the open tray; the static notifier
    // closes it before this route pushes.
    SwipeActionRow.closeOpenRow();
    final route = switch (transaction) {
      Expense expense => MaterialPageRoute<void>(
        builder: (_) => ExpenseDetailScreen(expense: expense),
      ),
      Income income => MaterialPageRoute<void>(
        builder: (_) => IncomeDetailScreen(income: income),
      ),
    };
    Navigator.of(context).push(route);
  }

  /// Opens the archive and re-reads its count on the way back, because a
  /// restore there is what makes the banner disappear.
  Future<void> _openArchived(BuildContext context) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const ArchivedTransactionsScreen(),
      ),
    );
    await _loadArchivedCount();
  }

  /// Archives [transaction] and offers the one tap back.
  Future<void> _archiveTransaction(
    BuildContext context,
    Transaction transaction,
  ) async {
    final provider = context.read<TransactionProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final archived = await provider.archiveTransaction(transaction.id);
    if (!context.mounted || !archived) return;
    // Refresh the banner without making the Undo wait on a storage count.
    unawaited(_loadArchivedCount());

    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('"${_rowTitle(transaction)}" archived.'),
          behavior: SnackBarBehavior.floating,
          duration: AppSnackBar.duration,
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => provider.unarchiveTransaction(transaction.id),
          ),
        ),
      );
  }

  /// Moves [transaction] to the trash and offers the one tap back.
  Future<void> _trashTransaction(
    BuildContext context,
    Transaction transaction,
  ) async {
    final provider = context.read<TransactionProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final moved = await provider.moveToTrash(transaction.id);
    if (!context.mounted || !moved) return;
    unawaited(_loadArchivedCount());

    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('"${_rowTitle(transaction)}" moved to trash.'),
          behavior: SnackBarBehavior.floating,
          duration: AppSnackBar.duration,
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => provider.restoreFromTrash(transaction.id),
          ),
        ),
      );
  }

  String _dayLabel(DateTime day) {
    final now = clock.now();
    final today = DateTime(now.year, now.month, now.day);
    final diff = today.difference(day).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    // MMMd, not yMMMd: the year was never the useful part of a day header on
    // the month you are already browsing, and "Nov 18, 2026" ellipsized to
    // "Nov 18, ..." at 1.3x. The month view above states the year.
    return displayDay(day, DateFormat.MMMd(), year: false);
  }
}

/// "Jump to a day", navigable across months.
///
/// The picker's OWN header does the navigating: [CalendarDatePicker] renders a
/// month label with working chevrons, and it drives them from [firstDate] and
/// [lastDate]. The first version of this sheet added a SECOND row of chevrons
/// above the picker and left the built-in one underneath, so the device showed
/// two month navigators, one of which could not move. One row, driven by the
/// range, is both fewer controls and the framework's own — which means the
/// chevrons disable themselves at the ends for free.
///
/// So the range IS the fix. [firstDate] is the floor and [lastDate] is today,
/// both from [AppDateWindow] — the same window the month chevrons on the card
/// use. A picker scoped to the month already on screen could not reach any day
/// outside it: "jump to the 12th", with the 12th in another month, was
/// unanswerable, and the build before that drew chevrons that did nothing at
/// all.

class _DayPickerSheet extends StatefulWidget {
  const _DayPickerSheet({
    required this.initialMonth,
    required this.selectedDay,
    required this.daysWithData,
  });

  /// The month on the card behind the sheet.
  ///
  /// This is what the picker OPENS on, and it is a different thing from the
  /// range below. Someone who paged back twice and then opens the picker is
  /// looking for a day in the month in front of them; opening on today instead
  /// would drop them somewhere they were not, which is the same mistake as
  /// scoping the range in the first place.
  final DateTime initialMonth;

  final DateTime? selectedDay;

  /// Days with something on them, so the picker is not 30 equally plausible
  /// empty cells.
  final Set<DateTime> daysWithData;

  @override
  State<_DayPickerSheet> createState() => _DayPickerSheetState();
}

class _DayPickerSheetState extends State<_DayPickerSheet> {
  /// The day tapped in the grid but not yet committed.
  ///
  /// Starts EMPTY rather than at [widget.selectedDay], so opening the sheet to
  /// change your mind and leaving it alone does not re-apply the filter you were
  /// trying to clear. The Apply button says which day it will apply, so the held
  /// value is never a secret.
  DateTime? _pending;

  @override
  Widget build(BuildContext context) {
    final initialMonth = widget.initialMonth;
    final selectedDay = widget.selectedDay;
    final daysWithData = widget.daysWithData;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final now = clock.now();

    final first = AppDateWindow.monthFloor(now);
    // Today, not the end of the month: a transaction cannot have been recorded
    // on a day that has not happened.
    final last = now;

    // Where it OPENS: the day already chosen, else somewhere inside the month
    // the card is showing. Clamped, because `initialDate` outside
    // [firstDate, lastDate] asserts, and a month older than the floor is exactly
    // the case that reaches here.
    final initial = _clampTo(
      selectedDay ?? CivilCalendar.display.window(initialMonth).start,
      first,
      last,
    );

    final marked = daysWithData.length;

    return SafeArea(
      // Scrollable, because a month grid plus a header does not fit on a short
      // phone, and an overflowing bottom sheet is both an error stripe and an
      // unreachable calendar.
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.8,
        ),
        child: SingleChildScrollView(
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
                    Expanded(
                      child: Text(
                        'Jump to a day',
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    if (selectedDay != null)
                      TextButton(
                        key: const ValueKey('day-picker-whole-month'),
                        // An EXPLICIT result, distinct from a dismiss. Both used
                        // to be null, so swiping the sheet away cleared the day
                        // filter.
                        onPressed: () =>
                            Navigator.pop(context, const DayPick.wholeMonth()),
                        child: const Text('Whole month'),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                child: CivilCalendar.display == CivilCalendar.bs
                    ? NepaliPicker(
                        initial: _pending ?? initial,
                        first: first,
                        last: last,
                        onSelected: (day) => setState(() => _pending = day),
                      )
                    : CalendarDatePicker(
                        key: const ValueKey('day-picker-calendar'),
                        initialDate: _pending ?? initial,
                        firstDate: first,
                        lastDate: last,
                        // SELECTS, DOES NOT CLOSE.
                        //
                        // `onDateChanged` used to pop the sheet, so a single tap both
                        // chose a day and dismissed the thing you choose it in -- and
                        // one stray tap on a grid of thirty cells silently narrowed
                        // the whole month. The day is now HELD, shown above, and
                        // applied by the button, so choosing is a separate act from
                        // committing and a mis-tap costs nothing.
                        onDateChanged: (day) {
                          AppHaptics.select();
                          setState(() => _pending = day);
                        },
                      ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.sm,
                  AppSpacing.lg,
                  0,
                ),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const ValueKey('day-picker-apply'),
                    // Nothing chosen, nothing to apply. Disabled rather than
                    // applying the first of the month, which would be a
                    // different day from the one the grid is showing.
                    onPressed: _pending == null
                        ? null
                        : () => Navigator.pop(context, DayPick.day(_pending!)),
                    child: Text(
                      _pending == null
                          ? 'Pick a day'
                          : 'Show ${displayDay(_pending!, DateFormat.yMMMMd())}',
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  0,
                  AppSpacing.lg,
                  AppSpacing.sm,
                ),
                child: Text(
                  marked == 0
                      ? 'Nothing recorded in the months you can reach.'
                      : '$marked day${marked == 1 ? ' has' : 's have'} '
                            'transactions',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// [value] held inside [lo]..[hi].
  static DateTime _clampTo(DateTime value, DateTime lo, DateTime hi) {
    if (value.isBefore(lo)) return lo;
    if (value.isAfter(hi)) return hi;
    return value;
  }
}

class _LedgerSummary extends StatelessWidget {
  final bool active;
  final ValueListenable<int> recorded;
  final int idleDays;
  const _LedgerSummary({
    required this.idleDays,
    required this.recorded,
    required this.active,
    required this.monthSwitcher,
    required this.count,
    required this.through,
    required this.income,
    required this.spent,
    required this.net,
    required this.netLabel,
    required this.saved,
    required this.protected,
    required this.perDay,
    required this.balance,
    required this.otherBalances,
    required this.currencySymbol,
    this.paymentBreakdown,
  });

  final Widget monthSwitcher;
  final int count;
  final DateTime through;
  final double income;
  final double spent;
  final double net;
  final String netLabel;
  final double saved, protected;
  final double perDay;
  final double balance;
  final String otherBalances;
  final String currencySymbol;
  final Widget? paymentBreakdown;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final roles = DesignRoles.of(context);
    final preferences = context.watch<SettingsProvider?>();
    final stock =
        preferences != null &&
            preferences.matchReceipt &&
            preferences.themeFile == null
        ? preferences.palette
        : null;
    final colours = ReceiptColours.resolve(
      scheme,
      palette: stock,
      imported:
          preferences?.matchReceipt == true && preferences?.themeFile != null,
      customPaper: preferences?.themeFile?.roles(theme.brightness)['receipt'],
      lightGruvbox: preferences?.lightGruvboxPaper ?? false,
    );
    final band = colours.paper;
    final ink = colours.ink;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Column(
          key: const ValueKey('summary-period'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: ReceiptPrinter(
                recorded: recorded,
                idleDays: idleDays,
                active: active,
                housing: colours.housing,
                child: Material(
                  key: const ValueKey('summary-balance-band'),
                  color: band,
                  child: ReceiptLayout(
                    palette: stock,
                    ink: ink,
                    paper: band,
                    monthSwitcher: monthSwitcher,
                    entries: count == 1 ? '1 entry' : '$count entries',
                    through:
                        'Through ${displayDay(through, DateFormat("d MMM"))}',
                    netLabel: saved == 0 ? netLabel : 'After savings',
                    net: net,
                    symbol: currencySymbol,
                    rows: [
                      (
                        'Income',
                        AppFormat.money(income, symbol: currencySymbol),
                      ),
                      (
                        'Spent',
                        '${spent > 0 ? "− " : ""}${AppFormat.money(spent, symbol: currencySymbol)}',
                      ),
                      if (saved != 0)
                        (
                          saved > 0 ? 'Saved' : 'From savings',
                          '${saved > 0 ? "−" : "+"} ${AppFormat.money(saved.abs(), symbol: currencySymbol)}',
                        ),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xs,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text('Per day', style: AppType.label(scheme)),
                  ),
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: AmountText(
                        perDay,
                        role: AmountRole.row,
                        symbol: currencySymbol,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Divider(height: 1, color: roles.line),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        protected > 0 ? 'Everyday balance' : 'All-time balance',
                        style: AppType.label(scheme),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerEnd,
                        child: AmountText(
                          balance - protected,
                          key: const ValueKey('summary-actual-balance'),
                          role: AmountRole.metric,
                          tone: balance - protected < 0
                              ? AmountTone.negative
                              : AmountTone.primary,
                          symbol: currencySymbol,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (otherBalances.isNotEmpty) ...[
                Text(otherBalances, style: AppType.meta(scheme)),
                const SizedBox(height: AppSpacing.xs),
              ],
              if (protected > 0 && paymentBreakdown != null)
                Text(
                  'Cash and online totals include savings.',
                  style: AppType.meta(scheme),
                ),
              if (paymentBreakdown != null) ...[
                paymentBreakdown!,
                const SizedBox(height: AppSpacing.xs),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _MoneySections extends StatelessWidget {
  const _MoneySections({
    required this.showInsights,
    required this.hasInsights,
    required this.onSelect,
  });

  final bool showInsights;
  final bool hasInsights;
  final ValueChanged<bool> onSelect;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = DesignRoles.of(context);
    final style = TextButton.styleFrom(
      minimumSize: const Size(48, 48),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
      textStyle: AppType.label(scheme),
      shape: const RoundedRectangleBorder(),
    );

    final width = MediaQuery.sizeOf(context).width;
    final compact = width < 370;
    final inset = compact ? 4.0 : AppSpacing.md;
    final short =
        width - 2 * inset - 4 * 48 <
        MediaQuery.textScalerOf(context).scale(150);

    Widget tab({required bool insights, required String label}) {
      final selected = insights == showInsights;
      return Expanded(
        flex: short ? (insights ? 5 : 4) : (insights ? 3 : 2),
        child: Semantics(
          selected: selected,
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  width: 3,
                  color: selected ? roles.primary : Colors.transparent,
                ),
              ),
            ),
            child: TextButton(
              key: ValueKey(
                insights ? 'transactions-insights' : 'transactions-ledger',
              ),
              style: style.copyWith(
                foregroundColor: WidgetStateProperty.resolveWith((states) {
                  if (states.contains(WidgetState.disabled)) {
                    return roles.sub.withValues(alpha: 0.6);
                  }
                  return selected ? roles.text : roles.sub;
                }),
              ),
              onPressed: insights && !hasInsights
                  ? null
                  : () {
                      if (!selected) onSelect(insights);
                    },
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  short && insights ? 'Insights' : label,
                  maxLines: 1,
                  semanticsLabel: label,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: inset),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: roles.line)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            tab(insights: false, label: 'Ledger'),
            tab(insights: true, label: 'View insights'),
            IconButton(
              tooltip: 'Money plan',
              onPressed: () => MoneyPlanScreen.open(context),
              icon: const Icon(Icons.account_balance_wallet_outlined, size: 21),
            ),
            IconButton(
              tooltip: 'Categories',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const CategoryManagementScreen(),
                ),
              ),
              icon: const Icon(Icons.category_outlined, size: 21),
            ),
            IconButton(
              key: const ValueKey('transactions-budgets'),
              tooltip: 'Budgets & savings',
              onPressed: () => BudgetsScreen.open(context),
              icon: const Icon(Icons.savings_outlined, size: 21),
            ),
            const DebtShortcut(),
          ],
        ),
      ),
    );
  }
}

class _LedgerMetric extends StatelessWidget {
  const _LedgerMetric({
    super.key,
    required this.label,
    required this.amount,
    required this.currencySymbol,
  });

  final String label;
  final double amount;
  final String currencySymbol;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.textTheme.bodySmall),
        const SizedBox(height: AppSpacing.xxs),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: AmountText(
            amount,
            role: AmountRole.row,
            symbol: currencySymbol,
          ),
        ),
      ],
    );
  }
}

// Ledger windows are Gregorian even when the displayed range is in BS.
String _monthCountLabel(int count, DateTime month) {
  final now = clock.now();
  return CivilCalendar.display.sameMonth(month, now)
      ? '$count this month'
      : '$count in ${CivilCalendar.display.range(month, year: false)}';
}

class _LedgerHeading extends StatelessWidget {
  const _LedgerHeading({required this.title, required this.count});

  final String title;
  final String count;

  @override
  Widget build(BuildContext context) {
    final type = Theme.of(context).textTheme;
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.xxs,
      children: [
        Semantics(header: true, child: Text(title, style: type.titleLarge)),
        Text(count, style: type.bodySmall),
      ],
    );
  }
}

/// The payment buckets belong with the all-time balance. A tie keeps cash
/// first, and the predominant method has room for a longer amount.
class _PaymentSplitStrip extends StatelessWidget {
  const _PaymentSplitStrip({
    super.key,
    required this.cash,
    required this.online,
    required this.cashCount,
    required this.onlineCount,
    required this.currencySymbol,
  });

  final double cash;
  final double online;
  final int cashCount;
  final int onlineCount;
  final String currencySymbol;

  @override
  Widget build(BuildContext context) {
    final onlineDominant = onlineCount > cashCount;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 7,
          child: _LedgerMetric(
            key: ValueKey(onlineDominant ? 'summary-online' : 'summary-cash'),
            label: onlineDominant ? 'Online' : 'Cash',
            amount: onlineDominant ? online : cash,
            currencySymbol: currencySymbol,
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          flex: 3,
          child: KeyedSubtree(
            key: const ValueKey('summary-payment-tag'),
            child: _LedgerMetric(
              key: ValueKey(onlineDominant ? 'summary-cash' : 'summary-online'),
              label: onlineDominant ? 'Cash' : 'Online',
              amount: onlineDominant ? cash : online,
              currencySymbol: currencySymbol,
            ),
          ),
        ),
      ],
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: AppSpacing.screenPadding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.error_outline_rounded,
              size: 40,
              color: colorScheme.error,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Something went wrong',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: AppSpacing.xxs),
            Text(
              'Your expenses could not be loaded. Please try again.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: AppSpacing.md),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}

/// The month name opens the day picker. The two arrows browse months.
class _MonthSwitcher extends StatelessWidget {
  const _MonthSwitcher({
    required this.month,
    required this.onPrevious,
    required this.onNext,
    required this.canGoPrevious,
    required this.canGoNext,
    required this.onPickDay,
    required this.selectedDayLabel,
    required this.onClearDay,
  });

  final DateTime month;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final bool canGoPrevious;
  final bool canGoNext;
  final VoidCallback onPickDay;
  final String? selectedDayLabel;
  final VoidCallback onClearDay;

  @override
  Widget build(BuildContext context) {
    final ink = DefaultTextStyle.of(context).style.color!;
    final iconStyle = IconButton.styleFrom(
      foregroundColor: ink,
      disabledForegroundColor: ink.withValues(alpha: 0.4),
      minimumSize: const Size(48, 48),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: TextButton(
                onPressed: onPickDay,
                style: TextButton.styleFrom(
                  foregroundColor: ink,
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(0, 48),
                  alignment: AlignmentDirectional.centerStart,
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    CivilCalendar.display.range(month),
                    key: const ValueKey('month-label'),
                    maxLines: 1,
                    style: AppType.screenTitleOf(context)
                        .copyWith(color: ink, fontSize: 18),
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            IconButton(
              key: const ValueKey('month-previous'),
              style: iconStyle,
              tooltip: canGoPrevious ? 'Previous month' : 'Earliest month',
              onPressed: canGoPrevious
                  ? () {
                      AppHaptics.select();
                      onPrevious();
                    }
                  : null,
              icon: const Icon(Icons.chevron_left_rounded),
            ),
            IconButton(
              key: const ValueKey('month-next'),
              style: iconStyle,
              tooltip: canGoNext ? 'Next month' : 'Latest month',
              onPressed: canGoNext
                  ? () {
                      AppHaptics.select();
                      onNext();
                    }
                  : null,
              icon: const Icon(Icons.chevron_right_rounded),
            ),
          ],
        ),
        if (selectedDayLabel != null) ...[
          const SizedBox(height: AppSpacing.xxs),
          // The escape hatch from a day view. Without it there is no way back
          // to the month except the calendar.
          Align(
            alignment: Alignment.centerLeft,
            child: InputChip(
              avatar: const Icon(Icons.event_rounded, size: 18),
              label: Text(selectedDayLabel!),
              onDeleted: onClearDay,
              deleteButtonTooltipMessage: 'Show the whole month',
              onPressed: onPickDay,
            ),
          ),
        ],
      ],
    );
  }
}

/// The compact archive entry above the ledger heading: 48dp, archive glyph,
/// a count and a chevron. It is the discoverable path to the archive; the app
/// bar deliberately keeps its three existing actions.
class _ArchivedLedgerBanner extends StatelessWidget {
  const _ArchivedLedgerBanner({required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = DesignRoles.of(context);
    final label = count == 1 ? '1 archived item' : '$count archived items';

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        key: const ValueKey('transactions-archived-entry'),
        borderRadius: AppRadii.controlRadius,
        onTap: onTap,
        child: SizedBox(
          height: 48,
          child: Row(
            children: [
              Icon(Icons.archive_outlined, size: 18, color: roles.sub),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.meta(scheme).copyWith(color: roles.text),
                ),
              ),
              Icon(Icons.chevron_right_rounded, size: 20, color: roles.sub),
            ],
          ),
        ),
      ),
    );
  }
}

/// A ledger row's filter-change entrance: fade in and slide 8dp, 20ms after
/// the row before it.
///
/// Reduced motion puts the row in place on the first frame; the filter change
/// still swaps the content, it simply does not animate.
class _LedgerReveal extends StatelessWidget {
  const _LedgerReveal({super.key, required this.index, required this.child});

  final int index;
  final Widget child;

  static const double _slide = 8;
  static const int _maxStaggered = 8;

  @override
  Widget build(BuildContext context) {
    if (!AppMotion.enabled(context)) return child;
    final position = index < _maxStaggered ? index : _maxStaggered - 1;
    // 160ms of motion with a 20ms delay per row.
    final total = 160 + 20 * (_maxStaggered - 1);
    final start = (position * 20) / total;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(start, 1, curve: Curves.easeOutCubic),
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, _slide * (1 - value)),
          child: child,
        ),
      ),
      child: child,
    );
  }
}
