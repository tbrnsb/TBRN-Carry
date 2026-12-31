import '../utils/civil_calendar.dart';

import 'package:clock/clock.dart';

import '../models/money_plan.dart';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/services/csv_document.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/utils/date_window.dart';

enum TransactionFilter { all, expenses, income }

/// The balance split by how the money actually moved.
///
/// Each value is a NET answer for one bucket: income grows it, expenses shrink
/// it, so the bucket is "the balance of my cash", not "how much cash I spent".
/// A bucket can legitimately be negative — more cash spent than cash received
/// in the period — and the headline balance above it already reads that way.
///
/// The three buckets tile EVERY record exactly once, which is what makes
/// [total] reconcile with the provider's balance by construction — see
/// [TransactionProvider.paymentSplit]. Field order matters to nothing but the
/// tests; the enum stays `cash`/`online` and `null` is the only third state.
class PaymentSplit {
  const PaymentSplit({this.cash = 0, this.online = 0, this.unspecified = 0});

  final double cash;
  final double online;

  /// Records written before the field existed, left `null` on the way in —
  /// real money, but never guessed into a method. Displayed only when
  /// non-zero, because for any ledger started after this field existed it is
  /// always zero.
  final double unspecified;

  double get total => cash + online + unspecified;
}

/// The cash/online/unspecified split of [rows].
///
/// The caller supplies the ROWS, and with them the rules: the live/deleted and
/// my-ledger decisions stay with whoever already owns them — for the month
/// view that is [TransactionProvider._viewTransactions]. A second copy of
/// "which rows count" here would let this split drift from the net balance it
/// sits underneath, which is the discrepancy this whole workstream exists to
/// remove.
///
/// CASH IS NOT THE DEFAULT. A `null` payment method is not cash, it is
/// unknown: the difference between the two is exactly one honest number
/// versus one invented fact.
PaymentSplit splitByPaymentMethod(
  Iterable<Transaction> rows, {
  Currency currency = Currency.rs,
}) {
  var cash = 0;
  var online = 0;
  var unspecified = 0;

  for (final t in transactionsInCurrency(rows, currency)) {
    final signed = t.isIncome ? t.amountInMinorUnits : -t.amountInMinorUnits;
    switch (t.paymentMethod) {
      case PaymentMethod.cash:
        cash += signed;
      case PaymentMethod.online:
        online += signed;
      case null:
        unspecified += signed;
    }
  }

  return PaymentSplit(
    cash: currency.fromMinorUnits(cash),
    online: currency.fromMinorUnits(online),
    unspecified: currency.fromMinorUnits(unspecified),
  );
}

class TransactionProvider extends ChangeNotifier {
  /// [storage] is the practice instance while a tutorial runs. Null means the
  /// real singleton, which is what every production call site gets.
  ///
  /// [settings] is the live settings provider, so a currency change made through
  /// [changeCurrency] updates the same object the screens watch. Null is only
  /// used by isolated tests and the practice session; it falls back to a private
  /// provider that still persists the choice and updates [AppFormat].
  TransactionProvider({StorageService? storage, SettingsProvider? settings})
    : _storageService = storage ?? StorageService(),
      _settings = settings ?? SettingsProvider() {
    _settings.addListener(_calendarChanged);
  }

  // One event per successful write operation. Loading, edits, linking a
  // payment, undoing an archive and restoring a backup do not post new money.
  final _recorded = ValueNotifier<int>(0);
  ValueListenable<int> get recorded => _recorded;

  CivilCalendar _calendar = CivilCalendar.display;
  void _calendarChanged() {
    if (_calendar == CivilCalendar.display) return;
    final old = _currentMonth;
    final today = clock.now();
    final anchor =
        _selectedDay ?? (_calendar.sameMonth(old, today) ? today : old);
    _calendar = CivilCalendar.display;
    if (anchor == null || _allTransactions == null) return;
    _selectWindow(anchor, _allTransactions!);
    notifyListeners();
  }

  @override
  void dispose() {
    _settings.removeListener(_calendarChanged);
    _recorded.dispose();
    super.dispose();
  }

  final StorageService _storageService;

  /// The settings provider [changeCurrency] writes through.
  ///
  /// Mutable because a widget test may build the two providers separately; the
  /// Settings screen attaches its own instance before asking for a change so
  /// the currency it displays and the one the ledger writes cannot disagree.
  SettingsProvider _settings;

  /// Points currency changes at [settings].
  void attachSettings(SettingsProvider settings) {
    if (identical(settings, _settings)) return;
    _settings.removeListener(_calendarChanged);
    _settings = settings;
    _settings.addListener(_calendarChanged);
    _calendarChanged();
  }

  Currency get currency => _settings.currency;

  Iterable<Transaction> myLedgerForCurrency([Currency? currency]) =>
      transactionsInCurrency(myLedger, currency ?? this.currency);

  bool _initialized = false;
  bool _initializing = false;

  /// Whether the first successful [initialize] has happened. Screens use this
  /// to tell a loaded provider from one that has never run.
  bool get isInitialized => _initialized;

  /// Which participant is "me" on each shared trip, by journey id.
  ///
  /// The shared-trip rule cannot be evaluated without it — see
  /// `isMyLedgerEntry` — so it is read once here and handed to the predicate.
  /// Populated by [loadLocalParticipants], which [initialize] awaits.
  final Map<String, String?> _localParticipantByJourney = {};

  /// Resolves the local participant for a trip. Missing trips resolve to null,
  /// which is a real state: a journey whose participant list has not been
  /// answered yet.
  String? _localParticipantFor(String journeyId) =>
      _localParticipantByJourney[journeyId];

  /// Reads which participant the user is on every shared trip.
  ///
  /// Separate from the month load because it answers a different question, and
  /// because a trip's answer can change at any time — the user can say "that's
  /// me" long after the expenses exist. Replace the mapping on reload. A restore can change or
  /// clear the local participant on a trip with the same ID.
  Future<void> loadLocalParticipants() async {
    try {
      final journeys = await _storageService.getAllJourneys();
      _localParticipantByJourney.clear();
      for (final journey in journeys) {
        if (journey.localParticipantId != null) {
          _localParticipantByJourney[journey.id] = journey.localParticipantId;
        }
      }
    } catch (e) {
      // Non-fatal, and deliberately silent. Failing here would leave the app with
      // no ledger at all, which is a far worse outcome than falling back to "no
      // trip expenses are mine" — a conservative wrong answer rather than a
      // blank screen.
      _error = null;
    }
  }

  /// Records which participant the user is on [journeyId], without a reload.
  ///
  /// Called by the trip screen the moment the answer changes, so the ledger
  /// corrects itself immediately rather than on the next month load.
  void setLocalParticipant(String journeyId, String? participantId) {
    if (participantId == null) {
      _localParticipantByJourney.remove(journeyId);
      return;
    }
    _localParticipantByJourney[journeyId] = participantId;
  }

  /// Every transaction on the device, for periods wider than the loaded month.
  ///
  /// [transactions] holds ONE month, because the screen browsing a month should
  /// not hold three years of records. A week or a year budget cannot be answered
  /// from that, though: reading [spendIndex] with a yearly period off a list
  /// containing one month would report a year of spending as a month's worth,
  /// which is worse than reporting nothing.
  ///
  /// Loaded alongside the month and kept in step with every write, so the two
  /// caches cannot disagree. Null until first loaded.
  List<Transaction>? _allTransactions;

  List<Transaction> _transactions = [];

  /// The user's own EXPENSE categories, newest first.
  List<String> _recentCustomCategories = [];

  /// The user's own INCOME categories. Kept separate from the expense list so a
  /// category named on the income side is never offered as an expense.
  List<String> _recentIncomeCategories = [];

  bool _isLoading = false;
  String? _error;
  DateTime? _currentMonth;
  TransactionFilter _filter = TransactionFilter.all;
  DateTime? _selectedDay;
  TransactionSearchQuery _search = TransactionSearchQuery.none;

  List<Transaction> get transactions => _transactions;
  List<String> get recentCustomCategories => _recentCustomCategories;
  List<String> get recentIncomeCategories => _recentIncomeCategories;

  /// Most recently used categories, newest first.
  ///
  /// Expenses only. Both of its callers are the EXPENSE category picker (see
  /// [popularCategories]), and walking the whole ledger put income categories
  /// there: a chip named "Random" on the expense form, whose only real effect
  /// is to let an expense be filed with an income category — wrong half of the
  /// ledger, wrong balance, and nothing on screen to say so.
  List<CategoryMeta> get recentCategories {
    // [myLedger]: these chips answer "what do I spend on", so another
    // participant's trip categories must not crowd out the user's own.
    final sorted = [...myLedger.where((t) => t.isExpense)]
      ..sort((a, b) => b.date.compareTo(a.date));
    final seen = <String>{};
    final result = <CategoryMeta>[];
    for (final t in sorted) {
      final meta = t.categoryMeta;
      if (seen.add(meta.id)) result.add(meta);
      if (result.length >= 8) break;
    }
    return result;
  }

  /// Most-used categories, highest count first.
  ///
  /// Feeds the expense category picker, so the empty fallback is expense
  /// categories — income categories here would offer salary/freelance chips
  /// where food/travel belong. Counting only expenses is what keeps that
  /// promise: an income row must not win a slot and must not set the fallback.
  List<CategoryMeta> get popularCategories {
    final counts = <String, int>{};
    final metas = <String, CategoryMeta>{};
    for (final t in myLedger.where((t) => t.isExpense)) {
      final meta = t.categoryMeta;
      counts[meta.id] = (counts[meta.id] ?? 0) + 1;
      metas[meta.id] = meta;
    }
    final sorted = counts.keys.toList()
      ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
    // Four, not five: the add sheet shows these as a wrapped row of chips, and
    // five pushes the category list itself below the fold on a small phone.
    final result = sorted.take(4).map((id) => metas[id]!).toList();
    if (result.isEmpty) {
      return CategoryRegistry.expenseCategories().take(4).toList();
    }
    return result;
  }

  Map<String, CategoryMeta> get categories {
    final map = <String, CategoryMeta>{};
    for (final t in myLedger) {
      if (!map.containsKey(t.effectiveCategoryName)) {
        final isExpense = t.isExpense;
        CategoryMeta meta;
        if (isExpense) {
          final expense = t as Expense;
          meta = expense.categoryMeta;
        } else {
          meta = CategoryRegistry.metaForIncome(t.effectiveCategoryName);
        }
        map[t.effectiveCategoryName] = meta;
      }
    }
    return map;
  }

  bool get isLoading => _isLoading;
  String? get error => _error;
  DateTime? get currentMonth => _currentMonth;
  TransactionFilter get filter => _filter;

  // A local view change must not rebuild the launcher, reschedule alarms
  // or recompute Overview totals on every keypress in search.
  int _revision = 0;
  int get dataRevision => _revision;
  @override
  void notifyListeners() {
    _revision++;
    super.notifyListeners();
  }

  void _viewChanged() => super.notifyListeners();
  set filter(TransactionFilter value) {
    if (_filter == value) return;
    _filter = value;
    _viewChanged();
  }

  // ===== search =====

  /// The current search, or [TransactionSearchQuery.none].
  TransactionSearchQuery get search => _search;

  bool get hasActiveSearch => _search.isNotEmpty;

  set search(TransactionSearchQuery value) {
    if (value == _search) return;
    _search = value;
    _viewChanged();
  }

  void clearSearch() {
    if (_search == TransactionSearchQuery.none) return;
    _search = TransactionSearchQuery.none;
    _viewChanged();
  }

  /// The rows a search returns, in the order the screen shows them.
  ///
  /// Read from [transactions] — the whole loaded MONTH — and not from
  /// [filteredTransactions]. `filteredTransactions` is already narrowed twice
  /// over, by a selected day and by the All/Expenses/Income chips, so searching
  /// inside it hides whatever the other two choices happen to be excluding. A
  /// search that cannot find a row because of an unrelated toggle is a search
  /// that looks broken.
  ///
  /// What IS composed in, and why each part is a separate condition rather than
  /// a fold into `filteredTransactions`:
  ///
  /// - the [TransactionFilter] chips, because those are the user's own explicit
  ///   choice about what kind of money to look at;
  /// - the shared-trip rule, [isMyLedgerEntry], as its own clause. It is NOT part
  ///   of the month or filter composition, and folding it in there would make a
  ///   correctness rule invisible and re-derivable in the wrong place. Another
  ///   participant's trip spending must not be findable and must not be counted
  ///   in any total a search shows.
  ///
  /// A selected day deliberately does NOT narrow this. The day filter is a
  /// browsing convenience; a search is a question about the month, and the user
  /// can always narrow further with the day picker.
  List<Transaction> get searchResults => searchResultsFor(_search);

  /// The rows [query] would return, without touching the stored [search].
  ///
  /// This exists so the search SCREEN can hold its own query. [searchResults]
  /// reads [_search], which is shared app state: when the search view wrote the
  /// user's typing there, the transaction list switched its whole body to the
  /// result set and stayed that way after search was closed. A search is a
  /// question asked on one screen and it must not outlive that screen, so the
  /// screen asks with an explicit query instead of moving a global.
  List<Transaction> searchResultsFor(TransactionSearchQuery query) =>
      query.resultsFor(myLedger.where(_filterAllows), fallback: currency);

  List<Transaction> historyResults(
    TransactionSearchQuery query, {
    bool respectFilter = true,
  }) => query.resultsFor(
    respectFilter
        ? allLiveMyLedgerTransactions().where(_filterAllows)
        : allLiveMyLedgerTransactions(),
    fallback: currency,
  );

  bool _filterAllows(Transaction t) => switch (_filter) {
    TransactionFilter.all => true,
    TransactionFilter.expenses => t.isExpense,
    TransactionFilter.income => t.isIncome,
  };

  /// Money out of the search result set, and money into it.
  ///
  /// Deliberately read from [searchResults] rather than recomputed, so a total
  /// shown beside search results can never disagree with the rows above it.
  double get searchTotalExpenses =>
      sumTransactionAmounts(searchResults.where((t) => t.isExpense), currency);

  double get searchTotalIncome =>
      sumTransactionAmounts(searchResults.where((t) => t.isIncome), currency);

  List<Transaction> get filteredTransactions {
    // A selected day narrows the view, so the balance, the breakdown charts and
    // the transaction list all describe the same slice. Filtering only the list
    // would leave the summary card describing the whole month next to a list of
    // one day.
    final view = _viewTransactions;
    switch (_filter) {
      case TransactionFilter.expenses:
        return view.where((t) => t.isExpense).toList();
      case TransactionFilter.income:
        return view.where((t) => t.isIncome).toList();
      case TransactionFilter.all:
        return view;
    }
  }

  /// Whether [transaction] would appear in the list on screen right now.
  ///
  /// Asks [filteredTransactions] rather than re-deriving its rules, so the
  /// two can never drift: a second copy of "what is visible" is exactly how a
  /// saved row ends up invisible while everyone believes it is shown. This is
  /// the predicate behind the banner and the SnackBar that explain a save the
  /// view cannot display.
  bool isVisibleInCurrentView(Transaction transaction) =>
      filteredTransactions.any((t) => t.id == transaction.id);

  /// The most recent write that succeeded but cannot be seen on this screen.
  ///
  /// Set by [addTransaction] and [updateTransaction] whenever the row they
  /// just wrote is not in [filteredTransactions] — hidden by the
  /// Income/Expenses chip, by a selected day, or by belonging to a month the
  /// view is not showing. The transactions screen turns this into a persistent
  /// banner and a one-shot SnackBar, which is the whole point: a save that
  /// lands behind a filter used to vanish from history while the headline
  /// balance moved by its amount, with nothing on screen to say where it went.
  ///
  /// NOT cleared when a later save IS visible. An older row can still be
  /// invisible after a newer save lands on screen, and the banner exists to
  /// explain invisible rows — every reader checks [isVisibleInCurrentView]
  /// first, so it stops mattering the moment the row itself becomes visible.
  Transaction? _lastHiddenSave;

  /// The hidden save the one-shot SnackBar has already announced.
  ///
  /// THIS LIVES HERE, not on the screen's state: the home tab rebuilds its
  /// screen state on every return, so a memo there re-announced the same row
  /// on every visit — a one-shot nudge that fired forever. The record and
  /// its announcement share an owner.
  String? _announcedHiddenSaveId;

  /// Whether the last hidden save has not been announced yet.
  ///
  /// Consuming marks it: the read and the mark are one method, because a
  /// screen that builds twice between frames cannot skip the mark.
  bool consumeHiddenSaveAnnouncement() {
    final save = _lastHiddenSave;
    if (save == null || save.id == _announcedHiddenSaveId) return false;
    _announcedHiddenSaveId = save.id;
    return true;
  }

  Transaction? get lastHiddenSave => _lastHiddenSave;

  /// Records [transaction] as hidden when the current view cannot show it.
  ///
  /// Called AFTER the caches are updated, so [isVisibleInCurrentView] judges
  /// the row against the state the next notifyListeners will deliver.
  void _noteSaveVisibility(Transaction transaction) {
    if (!isVisibleInCurrentView(transaction)) {
      _lastHiddenSave = transaction;
    }
  }

  /// MY LEDGER for the loaded month: every transaction that counts as my
  /// spending, with other participants' trip expenses removed.
  ///
  /// THIS IS THE FIX, and it is one accessor rather than a sweep, on purpose. A
  /// screen-level filter is how you end up with six screens each remembering to
  /// filter and one forgetting — and Stage 7 proved the alternative already
  /// exists in two halves: `spendIndex` applied the shared-trip rule for budgets
  /// while `_viewTransactions` returned `_transactions` raw, so for September the
  /// summary card read 21070.50 while the budget beside it read 12670.50. Two
  /// numbers for one month, on one screen.
  ///
  /// Deliberately a computed property rather than a cached list. A cache has to
  /// be invalidated by every write — add, update, trash, restore, month change —
  /// and the trashed rows have to be dropped from it by hand, which is exactly
  /// the kind of thing that is correct on five of six paths. The filter is cheap
  /// enough to run on read and cannot go stale.
  ///
  /// Note what is NOT here: the All/Expenses/Income chips. Those are the user's
  /// own explicit choice about what kind of money to look at, they are applied by
  /// [filteredTransactions], and mixing them in would make it impossible to ask
  /// "what is in my month?" independently of "what am I currently looking at?".
  List<Transaction> get myLedger {
    final raw = _transactions.where((t) => !t.isDeleted && !t.isArchived);
    return raw
        .where(isMyLedgerEntryFor(_localParticipantFor))
        .toList(growable: false);
  }

  /// Transactions in [year]/[month], read WITHOUT changing what the ledger shows.
  ///
  /// A calendar needs to know which days in *its* month have anything on them,
  /// and it must not do that by calling [loadTransactionsForMonth] — that moves
  /// the ledger to that month and drops the selected day, so merely LOOKING at
  /// August from a calendar opened on the Transactions tab would yank the screen
  /// out from under the user.
  ///
  /// The shared-trip rule is applied here for the same reason it is applied to
  /// [myLedger]: a dot on a day is a claim about the user's own spending, and
  /// somebody else's trip expense is not theirs.
  Future<List<Transaction>> peekTransactionsForMonth(
    int year,
    int month,
  ) async {
    final raw = await _storageService.getTransactionsForMonth(year, month);
    return raw
        .where((t) => !t.isDeleted && !t.isArchived)
        .where(isMyLedgerEntryFor(_localParticipantFor))
        .toList(growable: false);
  }

  /// The transactions the screen should show: the selected day if there is one,
  /// otherwise the whole of [myLedger].
  ///
  /// Every total, every chart and every list on the screen reads through here, so
  /// the shared-trip rule is applied once and a new screen is correct by
  /// default.
  List<Transaction> get _viewTransactions {
    final day = _selectedDay;
    final ledger = myLedger;
    if (day == null) return ledger;
    return ledger
        .where(
          (t) =>
              t.date.year == day.year &&
              t.date.month == day.month &&
              t.date.day == day.day,
        )
        .toList();
  }

  /// Count the entries behind the printed totals, independent of ledger filters.
  int get periodEntryCount =>
      transactionsInCurrency(_viewTransactions, currency).length;

  /// The day the user narrowed the view to, or null for the whole month.
  DateTime? get selectedDay => _selectedDay;

  bool get isShowingSingleDay => _selectedDay != null;

  /// Narrows the view to one day, or back to the whole month with null.
  ///
  /// NEVER SILENT. It used to return without feedback in two cases -- a day
  /// outside the loaded month, and a day equal to the current selection -- and a
  /// tap that produces no visible change is indistinguishable from a tap that did
  /// not register. The two refusals now come back as a [DaySelectionOutcome]
  /// the caller turns into something the user can see.
  DaySelectionOutcome setSelectedDay(DateTime? day) {
    if (day == null) {
      if (_selectedDay == null) return const DaySelectionAlreadyWholeMonth();
      _selectedDay = null;
      _viewChanged();
      return const DaySelectionCleared();
    }

    // A day that has not happened is refused too, not just a day in another
    // month. `lastDate` in the picker is capped at today, so a selected day past
    // today made `initialDate` LATER than `lastDate` and the sheet asserted on
    // open -- a crash reached by selecting a day. Caught by the item 4 test.
    final now = DateTime.now();
    if (day.year > now.year ||
        (day.year == now.year && day.month > now.month) ||
        (day.year == now.year && day.month == now.month && day.day > now.day)) {
      return const DayInTheFuture();
    }

    final loaded = _currentMonth;
    if (loaded != null && !_calendar.sameMonth(loaded, day)) {
      // Refused, and SAID SO. Silently ignoring a day in another month is what
      // made this feel broken: the user taps the 14th and nothing at all happens.
      return DayOutsideLoadedMonth(loaded);
    }

    final current = _selectedDay;
    if (current != null &&
        current.year == day.year &&
        current.month == day.month &&
        current.day == day.day) {
      // Re-tapping the day you are already on. Also said out loud -- a tap with
      // no effect needs to be a tap that explains itself.
      return DayAlreadySelected(day);
    }

    _selectedDay = DateTime(day.year, day.month, day.day);
    _viewChanged();
    return DaySelected(day);
  }

  /// Every day in the loaded month that has at least one transaction, keyed by
  /// date. The day picker uses this to mark which days are worth tapping
  /// instead of offering 30 equally plausible empty cells.
  ///
  /// Built from [myLedger], and that is a DECISION rather than a consequence. A
  /// day whose only content is another participant's trip spending is not marked,
  /// because tapping it would show an empty list: the screen filters, so there is
  /// nothing there to see. Marking it would invite a tap that looks broken — the
  /// exact complaint that made the day picker's marks useful in the first place.
  Set<DateTime> get daysWithTransactions => myLedger
      .map((t) => DateTime(t.date.year, t.date.month, t.date.day))
      .toSet();

  /// Money in and out per day, oldest first, for days that have any.
  ///
  /// Only days with something on them are included. A daily chart across the
  /// whole month pads most of its width with zeroes, which is the same reason
  /// the journeys 7-day bar chart was deleted: a chart of mostly empty bars
  /// looks like a rendering fault and carries no information.
  List<({DateTime day, double income, double expenses})> get dailyTotals {
    final totals = <DateTime, ({int income, int expenses})>{};

    for (final t in transactionsInCurrency(_viewTransactions, currency)) {
      final day = DateTime(t.date.year, t.date.month, t.date.day);
      final current = totals[day] ?? (income: 0, expenses: 0);
      totals[day] = (
        income: current.income + (t.isIncome ? t.amountInMinorUnits : 0),
        expenses: current.expenses + (t.isExpense ? t.amountInMinorUnits : 0),
      );
    }

    final days = totals.keys.toList()..sort();
    return [
      for (final day in days)
        (
          day: day,
          income: currency.fromMinorUnits(totals[day]!.income),
          expenses: currency.fromMinorUnits(totals[day]!.expenses),
        ),
    ];
  }

  /// Money in and out for the current view.
  ///
  /// Follows a selected day, because the user asked to see one day and
  /// everything on screen should describe it. Deliberately does *not* follow
  /// [filter]: the All/Expenses/Income chips narrow the list below this, while
  /// this is a summary of the period. Making the balance change every time a
  /// filter is tapped reads as a fault rather than a mode.
  double get totalIncome => sumTransactionAmounts(
    _viewTransactions.where((t) => t.isIncome),
    currency,
  );

  double get totalExpenses => sumTransactionAmounts(
    _viewTransactions.where((t) => t.isExpense),
    currency,
  );

  double get balance =>
      sumTransactionAmounts(_viewTransactions, currency, signed: true);

  Map<Currency, ({double income, double expenses, double balance})>
  get periodTotalsByCurrency => _totalsByCurrency(_viewTransactions);

  /// Totals for a calendar month, independent of the ledger's selected view.
  Map<Currency, ({double income, double expenses, double balance})>
  periodTotalsByCurrencyForMonth(DateTime month) {
    final window = CivilCalendar.display.window(month);
    bool inMonth(Transaction row) =>
        !row.date.isBefore(window.start) && row.date.isBefore(window.end);
    // A selected day, another month, or loadAllTransactions() can make the
    // ledger view differ from the calendar month requested by a widget.
    if (_selectedDay == null &&
        _currentMonth == window.start &&
        _transactions.every(inMonth)) {
      return periodTotalsByCurrency;
    }
    return _totalsByCurrency(allLiveMyLedgerTransactions().where(inMonth));
  }

  Map<Currency, ({double income, double expenses, double balance})>
  _totalsByCurrency(Iterable<Transaction> rows) {
    final totals = <Currency, ({int income, int expenses})>{};
    for (final transaction in rows) {
      final unit = transaction.currencyOr(currency);
      final previous = totals[unit] ?? (income: 0, expenses: 0);
      final amount = transaction.amountInMinorUnits;
      totals[unit] = (
        income: previous.income + (transaction.isIncome ? amount : 0),
        expenses: previous.expenses + (transaction.isExpense ? amount : 0),
      );
    }
    return {
      for (final MapEntry(key: unit, value: totals) in totals.entries)
        unit: (
          income: unit.fromMinorUnits(totals.income),
          expenses: unit.fromMinorUnits(totals.expenses),
          balance: unit.fromMinorUnits(totals.income - totals.expenses),
        ),
    };
  }

  /// The REAL balance: every live record that counts as mine, across all time.
  ///
  /// [balance] above is the period's net — October's 7,400 and November's
  /// -1,210 are two answers to "how did this month go". The number a person
  /// means by "my balance" is the one they actually have, so this sums the wide
  /// cache from the beginning of the ledger instead of the month on screen.
  /// The period net stays on the card below it, labelled, so neither number
  /// replaces the other.
  MoneyPlan planFor(Currency unit) => _storageService.planFor(unit);
  bool countsForPlan(Transaction t) =>
      isMyLedgerEntry(t, localParticipantIdFor: _localParticipantFor);

  MoneySnapshot money({DateTime? at, Currency? unit, String? exclude}) {
    final chosen = unit ?? currency;
    return MoneySnapshot(
      planFor(chosen),
      allLiveMyLedgerTransactions().where(
        (t) => t.id != exclude && t.currencyOr(currency) == chosen,
      ),
      at ?? DateTime.now(),
    );
  }

  bool hasReceipt(PurchaseIdea idea) =>
      _storageService.containsTransaction(idea.receiptId);
  bool _savingPlan = false;
  Future<void> editPlan(
    MoneySnapshot expected,
    void Function(MoneyPlan) edit, {
    DateTime? now,
    bool planningOnly = false,
  }) async {
    if (_savingPlan || !_initialized) {
      throw StateError('Please wait for your ledger to finish loading.');
    }
    final at = now ?? DateTime.now();
    final before = money(at: at);
    if (before.plan.currency != expected.plan.currency ||
        before.plan.revision != expected.plan.revision ||
        before.window.start != expected.window.start ||
        !before.hasSameBalances(expected)) {
      throw StateError('Plan changed. Please reopen it.');
    }
    final fresh = MoneyPlan.read(before.plan.toJson());
    edit(fresh);
    if (!planningOnly) fresh.budgeting = true;
    fresh.revision++;
    final after = MoneySnapshot(fresh, allLiveMyLedgerTransactions(), at);
    if (after.cash < 0 && after.cash < before.cash) {
      throw StateError("This contribution exceeds your available cash.");
    }
    if ((after.free < 0 && after.free < before.free) ||
        after.pots.entries.any(
          (e) => e.value < 0 && e.value < (before.pots[e.key] ?? 0),
        )) {
      throw StateError(
        'There is not enough unallocated money. Reduce the amount or move money first.',
      );
    }
    if (after.categories.entries.any(
      (e) =>
          e.value.left < 0 &&
          e.value.left < (before.categories[e.key]?.left ?? 0) &&
          before.categories.containsKey(e.key),
    )) {
      throw StateError(
        'This would take money already spent. Reduce the transfer.',
      );
    }
    _savingPlan = true;
    try {
      await _storageService.savePlan(fresh);
      notifyListeners();
    } finally {
      _savingPlan = false;
    }
  }

  double get actualBalance => actualBalancesByCurrency[currency] ?? 0;

  Map<Currency, double> get actualBalancesByCurrency =>
      balancesFor(allLiveMyLedgerTransactions());

  Map<Currency, double> balancesFor(Iterable<Transaction> rows) {
    final totals = Map<Currency, double>.of(
      transactionAmountsByCurrency(rows, currency, signed: true),
    );
    for (final unit in _storageService.plannedCurrencies) {
      final invested = planFor(unit).invested();
      if (invested != 0) {
        totals[unit] = unit.fromMinorUnits(
          ((totals[unit] ?? 0) * 100).round() - invested,
        );
      }
    }
    return totals;
  }

  PaymentSplit get actualPaymentSplit {
    final split = splitByPaymentMethod(
      allLiveMyLedgerTransactions(),
      currency: currency,
    );
    final plan = planFor(currency);
    return PaymentSplit(
      cash:
          split.cash -
          currency.fromMinorUnits(plan.invested(method: PaymentMethod.cash)),
      online:
          split.online -
          currency.fromMinorUnits(plan.invested(method: PaymentMethod.online)),
      unspecified: split.unspecified,
    );
  }

  /// The balance above, split by how the money actually moved.
  ///
  /// Reads [_viewTransactions] — the SAME list every total on the screen
  /// reads — so the shared-trip rule, the trash and a selected day all apply
  /// exactly as they do to [balance]. That is what makes the invariant hold:
  /// each record has exactly one payment bucket, so `cash + online +
  /// unspecified == balance`, row for row, always. Deriving the split from any
  /// narrower or wider list would let the summary scene disagree with its own
  /// headline, which is the two-numbers-on-one-screen fault the `myLedger`
  /// accessor was written to end — do not re-derive anything here.
  ///
  /// Like [balance], this follows a selected day and deliberately ignores the
  /// All/Expenses/Income chips: it answers "how did the money in this period
  /// move", not "what am I currently looking at".
  PaymentSplit get paymentSplit =>
      splitByPaymentMethod(_viewTransactions, currency: currency);

  /// Reloads the provider. Always a real read: callers such as imports and
  /// tests depend on a second call picking up what storage now holds.
  Future<void> initialize() async {
    _currentMonth = DateTime.now();
    // Before the month load, because a trip expense is only ever classified once
    // the map that says who "me" is has been read.
    await loadLocalParticipants();
    await loadRecentCustomCategories();
    await loadMonthContaining(_currentMonth!);
    _initialized = true;
  }

  /// The mount-time initialiser. Home calls this on every mount, including the
  /// remount back to real data after a practice session. The second call must
  /// not notify listeners, or `HomeWidgetRefresh` would schedule a widget write
  /// after the isolation baseline. An explicit [initialize] still reloads.
  Future<void> initializeIfNeeded() async {
    if (_initialized || _initializing) return;
    _initializing = true;
    try {
      await initialize();
    } finally {
      _initializing = false;
    }
  }

  /// Re-reads the user's own categories from storage.
  ///
  /// ALSO republishes them to [CategoryRegistry], which is what makes a colour
  /// or icon chosen in Settings show up in a breakdown, a budget row and a
  /// transaction tile. The registry is static and every one of those readers has
  /// no way to reach storage, so this is the one place the two are joined.
  ///
  /// PUBLIC and re-callable on purpose. It used to run once in [initialize], so a
  /// category added later -- from Settings, say -- was written to storage and
  /// never reached the pickers: the "Other" screen said "None saved yet" while
  /// Settings listed it. A cache that is only ever filled at startup is a cache
  /// that lies after the first write.
  Future<void> loadRecentCustomCategories() async {
    try {
      final stored = await _storageService.getCustomCategories();
      // The two kinds are kept apart from here all the way to the pickers.
      //
      // "Random" was saved under Income in Settings and then offered when adding
      // an EXPENSE. The flattened list was the cause: a category carries a
      // `kind`, and it was dropped at the one point every consumer read through,
      // so the expense form could not have known better. A category named in the
      // income form is money coming IN, and offering it for an expense is not a
      // harmless extra choice -- it is a transaction filed under the wrong half
      // of the ledger, which then misreports the balance and every budget.
      //
      // Same name in both halves is allowed and stays allowed: they are
      // different lists drawn in different charts, and a user may genuinely have
      // a "Refund" on each side.
      _recentCustomCategories = [
        for (final category in stored)
          if (category.kind == CategoryKind.expense) category.name,
      ];
      _recentIncomeCategories = [
        for (final category in stored)
          if (category.kind == CategoryKind.income) category.name,
      ];
      // A practice provider must still fill its own lists -- the mission's form
      // needs them -- but the registry is static and shared with every real
      // screen. Letting an empty practice box publish would blank the user's
      // colours and icons for as long as the tour runs.
      if (!_storageService.isPractice) {
        CategoryRegistry.setCustomCategories(stored);
      }
      // ONE-TIME (idempotent) repair of rows written before categories had a
      // stable id. It runs here because this is the point where the categories
      // and the rows are both reachable, and it also covers a restored backup:
      // the restore reload path calls this method. A practice provider skips
      // it: the static registry was not touched, and rewriting practice rows
      // during a tour buys nothing.
      if (!_storageService.isPractice) {
        try {
          await _storageService.migrateTransactionCategoryIds(stored);
        } catch (error) {
          // Non-fatal, and never thrown at the user: rendering already resolves
          // by name/alias, so a failure leaves the app correct and simply retries
          // the write next time. Named in the log so a repeating failure is
          // visible instead of vanishing.
          debugPrint('Category id migration failed: $error');
        }
      }
      notifyListeners();
    } catch (e) {
      _error = 'Failed to load custom categories: $e';
    }
  }

  Future<CategoryMeta?> createTransactionCategory(
    CustomCategory category,
  ) async {
    try {
      await _storageService.addCustomCategory(category);
      await loadRecentCustomCategories();
      // Storage may suffix a reused ID after a rename or a cross-kind collision.
      final stored = await _storageService.getCustomCategories();
      final saved = stored
          .where(
            (c) =>
                c.kind == category.kind &&
                c.name.trim().toLowerCase() ==
                    category.name.trim().toLowerCase(),
          )
          .firstOrNull;
      return saved == null ? null : CategoryRegistry.metaForCustom(saved);
    } catch (e) {
      _error = 'Failed to save custom category: $e';
      notifyListeners();
      return null;
    }
  }

  Future<void> addCustomCategory(
    String categoryName, {
    CategoryKind kind = CategoryKind.expense,
  }) async {
    final cleaned = categoryName.trim();
    if (cleaned.isEmpty) return;
    try {
      await _storageService.addCustomCategory(
        CustomCategory(name: cleaned, kind: kind),
      );
      // Re-read rather than patch the cache: the name is now in storage, and the
      // record that came back carries the colour and icon too. Patching by hand
      // is what put an income category in the expense picker -- the hand had no
      // way to know which of the two lists it belonged to.
      await loadRecentCustomCategories();
    } catch (e) {
      _error = 'Failed to save custom category: $e';
      notifyListeners();
    }
  }

  /// The loaded month as CSV, in the format `CsvImporter` reads back.
  ///
  /// WRITTEN BY THE IMPORTER, NOT BY HAND. The header, the column order, the
  /// quoting and the amount format are all [CsvDocument.header] and friends, so
  /// export and import cannot disagree about the format — the round trip is the
  /// thing that has to hold, and two hand-written versions of a CSV format
  /// drift the first time somebody adds a column.
  ///
  /// TWO DATA-QUALITY RULES, applied here:
  ///
  /// - A trashed record is not exported. It is not in the user's ledger and the
  ///   file is meant to be a copy of the ledger.
  /// - Another participant's trip expense is NOT exported. It is not the user's
  ///   spending — see `isMyLedgerEntry`. Exporting it would put a stranger's
  ///   expense into a file the user then shares, and re-importing that file would
  ///   bring it back as if it were theirs. The trip's own costs belong to the
  ///   trip's own share file, which is `TripSnapshot` and not this.
  String exportCurrentMonthCsv({List<Location> locations = const []}) {
    final live = _transactions
        .where((t) => !t.isDeleted && !t.isArchived)
        .where(isMyLedgerEntryFor(_localParticipantFor))
        .toList();

    // Saved places are not owned here, so the caller passes them in. The id is
    // what the transaction stores; the NAME is what the file shows a human and
    // what import resolves back to the same saved place.
    final placeNames = {
      for (final location in locations) location.id: location.name,
    };

    final csvRows = <String>[
      CsvDocument.header,
      for (final t in live)
        CsvDocument.encodeRow(
          t,
          fallbackCurrency: currency,
          placeName: t.locationId == null ? null : placeNames[t.locationId],
        ),
    ];
    return csvRows.join('\n');
  }

  /// Every live, my-ledger transaction on [month], for the CSV importer.
  ///
  /// Reads the month from storage rather than from [transactions], because an
  /// import can carry records from any month and the duplicate check has to see
  /// what is already on the device — not only what the user happens to be looking
  /// at. Without that, importing a file twice while browsing October would add
  /// the same September row a second time.
  Future<List<Transaction>> existingLedgerForImport() async {
    final all = await _storageService.getAllTransactions();
    return all
        .where((t) => !t.isDeleted && !t.isArchived)
        .where(isMyLedgerEntryFor(_localParticipantFor))
        .toList();
  }

  /// Writes [items] in one pass, folding each into the loaded month.
  ///
  /// Add-only by construction: every item is a NEW record with its own id, so
  /// nothing existing is overwritten. Returns the ids actually written, so the
  /// caller can report a real count rather than the number it hoped to write.
  ///
  /// One pass rather than a loop over [addTransaction] because each call there
  /// notifies listeners, and a 200-row import would rebuild the screen 200 times
  /// — which on this provider means re-slicing the charts on every frame.
  Future<List<String>> addTransactionsInBulk(List<Transaction> items) async {
    if (items.isEmpty) return [];
    final written = <String>[];
    try {
      for (final row in items) {
        final item = row.currency == null ? row.inCurrency(currency) : row;
        if (!await _storageService.addTransactionIfAbsent(item)) continue;
        written.add(item.id);
        if (_isInLoadedMonth(item.date)) {
          _transactions.add(item);
        }
        _allTransactions?.add(item);
      }
    } catch (e) {
      _error = 'Failed to import transactions: $e';
    }
    // A batch may have committed some rows before an error. Signal once,
    // even for a large import, and stay silent on a duplicate-only batch.
    if (written.isNotEmpty) _recorded.value++;
    notifyListeners();
    return written;
  }

  /// Registers [name] as a custom expense category, if it is not one already.
  ///
  /// The importer's custom categories go through the SAME registry path the
  /// "Other" screen uses, so a name imported from a file behaves exactly like one
  /// typed by hand — offered as a suggestion, filed as `ExpenseCategory.other`
  /// with a `customName`, never added as a new `ExpenseCategory` value.
  Future<void> registerImportedCategory(String name) => addCustomCategory(name);

  /// Re-reads the loaded month and the wide cache from storage.
  ///
  /// For writes that happen OUTSIDE this provider. Deleting a custom category
  /// rewrites every row filed under it to Other in the storage box, but the
  /// provider's caches still hold the old records — so the Transactions tab kept
  /// showing the deleted category's name until a month switch reloaded it. The
  /// storage rewrite stays the source of truth; this is only how the live view
  /// hears about it.
  ///
  /// Unlike [loadTransactionsForMonth], this is not navigation: it keeps the
  /// loaded month and the selected day, and does not flash the loading state.
  /// It notifies once, after both caches are in step again.
  Future<void> refreshTransactions() async {
    final month = _currentMonth;
    if (month == null) return;
    try {
      await _readLedgerMonth(month);
      notifyListeners();
    } catch (e) {
      _error = 'Failed to refresh transactions: $e';
      notifyListeners();
    }
  }

  /// Keeps each entry's currency, or relabels historical amounts to [next].
  Future<void> changeCurrency(
    Currency next, {
    required bool updateExisting,
  }) async {
    if (next == currency) return;
    try {
      await _storageService.migrateTransactionMoney(
        currency,
        relabelAs: updateExisting ? next : null,
        preserveLegacySymbols: !updateExisting,
      );
      await _settings.setCurrency(next);
      if (_currentMonth == null) {
        notifyListeners();
        return;
      }
      await refreshTransactions();
    } catch (e) {
      _error = 'Failed to change currency: $e';
      notifyListeners();
    }
  }

  Future<void> loadAllTransactions() async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final all = await _storageService.getAllTransactions();
      _transactions = [...all];
      _allTransactions = all;
    } catch (e) {
      _error = 'Failed to load transactions: $e';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Both views must reflect the same live rows, including external edits.
  /// Decode Hive once, then select the month from that snapshot.
  void _selectWindow(DateTime anchor, List<Transaction> all) {
    _calendar = CivilCalendar.display;
    final w = _calendar.window(anchor);
    _currentMonth = w.start;
    _transactions = [
      for (final row in all)
        if (!row.date.isBefore(w.start) && row.date.isBefore(w.end)) row,
    ];
  }

  Future<void> _readLedgerMonth(DateTime anchor) async {
    final all = await _storageService.getAllTransactions();
    _selectWindow(anchor, all);
    _allTransactions = all;
  }

  Future<void> loadTransactionsForMonth(int year, int month) =>
      loadMonthContaining(DateTime(year, month));

  Future<void> loadMonthContaining(DateTime anchor) async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      await _readLedgerMonth(anchor);
      // A day belongs to a month. Moving months has to drop the selection, or
      // the view stays narrowed to a day that is not loaded.
      _selectedDay = null;
    } catch (e) {
      _error = 'Failed to load transactions: $e';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// True when [date] falls inside the month currently on screen.
  ///
  /// [transactions] is the *month view*, not a global list, so anything outside
  /// [currentMonth] must not be folded into it.
  bool _isInLoadedMonth(DateTime date) {
    final month = _currentMonth;
    if (month == null) return false;
    return _calendar.sameMonth(month, date);
  }

  /// Writes [transaction] and folds it into the loaded month view.
  ///
  /// Returns whether the write actually reached storage. Callers may ignore the
  /// result, but the add/edit sheets must not: the write used to fail silently
  /// into [error] while the sheet popped anyway, so a failed save threw away
  /// the amount the user had just typed and left the button disabled forever.
  ///
  /// A record dated outside [currentMonth] is deliberately NOT appended to
  /// [transactions]. The add sheets let the user pick any past date, so this is
  /// routine — and appending anyway put a foreign row into this month's totals,
  /// breakdown chart and list, which then disagreed with storage until the month
  /// was reloaded. The write still happens — to storage, to the
  /// all-transactions cache and to the listeners — so the record is there when
  /// the user visits the month it belongs to, and a hidden-save explanation is
  /// recorded ([lastHiddenSave]) so the screen can say where the row went
  /// instead of letting it vanish while the balance moves.
  Future<bool> addTransaction(Transaction row) async {
    try {
      final transaction = row.currency == null ? row.inCurrency(currency) : row;
      // A retried save must not append a second in-memory row while
      // overwriting the same ID on disk. Edits use updateTransaction.
      if (!await _storageService.addTransactionIfAbsent(transaction)) {
        _error = transaction.id.startsWith('purchase-')
            ? 'This purchase has already been recorded.'
            : 'This transaction has already been recorded.';
        notifyListeners();
        return false;
      }
      if (transaction.id.startsWith('purchase-')) {
        // The receipt is durable even if cleanup must wait for restart.
        try {
          await _storageService.recoverPurchases(unit: transaction.currency);
        } catch (_) {
          debugPrint('Purchase idea cleanup deferred until restart.');
        }
      }
      if (_isInLoadedMonth(transaction.date)) {
        _transactions.add(transaction);
      }
      // The wide cache has to hear about the write too, or a year budget would
      // keep reporting the figure from before this expense existed.
      _allTransactions?.add(transaction);
      _recorded.value++;
      _noteSaveVisibility(transaction);
      notifyListeners();
      return true;
    } catch (e) {
      _error = 'Failed to add transaction: $e';
      notifyListeners();
      return false;
    }
  }

  /// Writes [transaction] and keeps the loaded month view consistent.
  ///
  /// Re-dating a record out of [currentMonth] drops the stale row, and re-dating
  /// one into it adds the new row. Both directions used to leave the month view
  /// disagreeing with storage: the first left a duplicate counting towards the
  /// totals, the second made a just-saved record invisible.
  Future<bool> updateTransaction(Transaction row) async {
    try {
      final existing = _storageService.getTransaction(row.id);
      final unit = existing?.currency ?? row.currency ?? currency;
      final transaction = row.currency == unit ? row : row.inCurrency(unit);
      await _storageService.updateTransaction(transaction);
      _cacheStoredTransaction(transaction);
      if (!transaction.isDeleted && !transaction.isArchived) {
        _noteSaveVisibility(transaction);
      }
      notifyListeners();
      return true;
    } catch (e) {
      _error = 'Failed to update transaction: $e';
      notifyListeners();
      return false;
    }
  }

  Future<bool> enrichTransactionLocation(
    String id, {
    required double latitude,
    required double longitude,
    required DateTime locationCapturedAt,
    String? expectedLocationId,
    String? locationId,
  }) async {
    try {
      final replacement = await _storageService.enrichTransactionLocation(
        id,
        latitude: latitude,
        longitude: longitude,
        locationCapturedAt: locationCapturedAt,
        expectedLocationId: expectedLocationId,
        locationId: locationId,
      );
      if (replacement == null) return false;
      final current = _storageService.getTransaction(id);
      if (current != null) _cacheStoredTransaction(current);
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Deletes a transaction.
  ///
  /// When it is an expense on a SHARED trip, the trip is also told it was
  /// deleted. That tombstone is what stops the next file a friend shares from
  /// putting the expense straight back: an import only ever adds, so without a
  /// record of the deletion the user would watch it reappear every time, with
  /// nothing they can do about it.
  ///
  /// Returns whether the storage delete succeeded. A failed delete must not be
  /// mistaken for a success by the permanent-delete paths, which tombstone the
  /// journey only once the row is really gone.
  Future<bool> deleteTransaction(String id) async {
    final transaction = _transactions
        .where((t) => t.id == id)
        .cast<Transaction?>()
        .firstWhere((_) => true, orElse: () => null);

    try {
      await _storageService.deleteTransaction(id);
      _transactions.removeWhere((t) => t.id == id);
      _allTransactions?.removeWhere((t) => t.id == id);
      notifyListeners();

      if (transaction != null) {
        await _noteRemovalOnJourney(transaction);
      }
      return true;
    } catch (e) {
      _error = 'Failed to delete transaction: $e';
      notifyListeners();
      return false;
    }
  }

  /// The trashed records, newest deletion first.
  ///
  /// A separate read rather than a filter of [transactions], because the whole
  /// point is that trashed rows are NOT in [transactions] — they were dropped
  /// from both caches when they were trashed, and from every storage query. The
  /// trash screen is the one place that wants them back.
  Future<List<Transaction>> loadTrashedTransactions() async {
    try {
      return await _storageService.getTrashedTransactions();
    } catch (e) {
      _error = 'Failed to load the trash: $e';
      notifyListeners();
      return [];
    }
  }

  /// Moves [id] to the trash. It disappears from the ledger immediately.
  ///
  /// SOFT: the row stays on disk with a `deletedAt` stamp, so restoring it is a
  /// flag change rather than a re-typed record. A hard delete cannot be undone
  /// and a mistake with it is unrecoverable — which is exactly what a personal
  /// finance ledger must not offer.
  ///
  /// Dropped from BOTH caches and written in one pass, because a cache that kept
  /// the row would keep counting it against every wide-period budget while the
  /// month list showed it correctly gone. Two screens disagreeing about whether
  /// an expense exists is worse than either answer alone.
  ///
  /// NOT tombstoned on the journey, unlike [deleteTransaction]. The trip's
  /// `removedIds` exists to stop an IMPORT resurrecting an expense the user
  /// really did remove from a shared file; a trashed record is still on disk and
  /// still in the trip, so tombstoning it would make a restore come back as a
  /// duplicate of something the importer already knows it may not re-add.
  Future<bool> moveToTrash(String id) async {
    // An archived row is in NEITHER cache — archiving drops it from both — so
    // deleting one from the Archived screen has to reach storage to find it.
    final target = _findInCaches(id) ?? await _findArchived(id);
    if (target == null || target.isDeleted) return false;

    try {
      // Clearing the archive flag on the way to the trash is deliberate: a row
      // restored from the trash belongs back in the live ledger, not silently
      // back in the archive where the ledger still cannot show it.
      final trashed = target.withDeletedAt(DateTime.now()).withArchivedAt(null);
      await _storageService.updateTransaction(trashed);

      // Dropped from BOTH caches by hand rather than delegated to
      // [updateTransaction], which by design KEEPS a row whose date is in the
      // loaded month — correct for an edit, wrong for a trash, because a trashed
      // row must not stay in any live list. One flag, one place that decides
      // what happens to a trashed record in the caches.
      _transactions.removeWhere((t) => t.id == id);
      _allTransactions?.removeWhere((t) => t.id == id);

      notifyListeners();
      return true;
    } catch (e) {
      _error = 'Failed to move to trash: $e';
      notifyListeners();
      return false;
    }
  }

  /// Puts [id] back into the ledger.
  ///
  /// Re-inserted into both caches and, if it belongs to a month other than the
  /// one on screen, it simply is not in the month list — which is correct. The
  /// user restores it and then sees it again when they navigate to the month it
  /// belongs to, rather than it appearing on a screen whose month says otherwise.
  Future<bool> restoreFromTrash(String id) async {
    final target = await _findTrashed(id);
    if (target == null || !target.isDeleted) return false;

    try {
      // Also clears an archive flag, so "restored" always means "back in the
      // live ledger" even if a record somehow carried both flags.
      final live = target.withDeletedAt(null).withArchivedAt(null);
      await _storageService.updateTransaction(live);

      // Re-inserted into both caches. Into the MONTH list only when its date
      // belongs to the month on screen — restoring a March expense while looking
      // at October should not put it in an October list.
      _allTransactions?.removeWhere((t) => t.id == id);
      _allTransactions?.add(live);
      _transactions.removeWhere((t) => t.id == id);
      if (_isInLoadedMonth(live.date)) {
        _transactions.add(live);
      }

      notifyListeners();
      return true;
    } catch (e) {
      _error = 'Failed to restore: $e';
      notifyListeners();
      return false;
    }
  }

  /// The archived records, newest archive first.
  ///
  /// A separate read rather than a filter of [transactions], because archived
  /// rows are dropped from both caches and from every live storage query. The
  /// Archived screen is the one place that wants them back.
  Future<List<Transaction>> loadArchivedTransactions() async {
    try {
      return await _storageService.getArchivedTransactions();
    } catch (e) {
      _error = 'Failed to load the archive: $e';
      notifyListeners();
      return [];
    }
  }

  /// Hides [id] from the ledger without deleting it.
  ///
  /// Not a trash: the row stays visible on the Archived screen and can be
  /// restored in one tap. Dropped from both caches for the same reason a trash
  /// is — a cache that kept it would keep counting it in the month total and
  /// every wide-period budget while the list showed it gone.
  Future<bool> archiveTransaction(String id) async {
    final target = _findInCaches(id);
    if (target == null || target.isDeleted || target.isArchived) return false;

    try {
      final archived = target.withArchivedAt(DateTime.now());
      await _storageService.updateTransaction(archived);

      _transactions.removeWhere((t) => t.id == id);
      _allTransactions?.removeWhere((t) => t.id == id);

      notifyListeners();
      return true;
    } catch (e) {
      _error = 'Failed to archive: $e';
      notifyListeners();
      return false;
    }
  }

  /// Puts [id] back into the live ledger.
  ///
  /// Re-inserted into both caches, into the month list only when its date
  /// belongs to the month on screen — restoring a March row while looking at
  /// October should not put it in an October list.
  Future<bool> unarchiveTransaction(String id) async {
    final target = await _findArchived(id);
    if (target == null || target.isDeleted || !target.isArchived) return false;

    try {
      final live = target.withArchivedAt(null);
      await _storageService.updateTransaction(live);

      _allTransactions?.removeWhere((t) => t.id == id);
      _allTransactions?.add(live);
      _transactions.removeWhere((t) => t.id == id);
      if (_isInLoadedMonth(live.date)) {
        _transactions.add(live);
      }

      notifyListeners();
      return true;
    } catch (e) {
      _error = 'Failed to restore from the archive: $e';
      notifyListeners();
      return false;
    }
  }

  /// Permanently removes [id]. Used by the trash screen's own delete action.
  ///
  /// The only irreversible path, and it is a deliberate tap behind the trash
  /// rather than a stray swipe. Tombstones the journey exactly as
  /// [deleteTransaction] does, because at this point the row really is going.
  Future<bool> deleteForever(String id) async {
    final target = await _findTrashed(id);
    if (target == null) return false;
    try {
      final deleted = await deleteTransaction(id);
      // The storage delete can fail; tombstoning then would make a re-shared
      // file refuse to restore a row the user still has.
      if (!deleted) return false;
      // The row is trashed, so it is in NEITHER cache: `deleteTransaction`
      // found nothing to tombstone. The trashed record carries the journeyId,
      // and this is the last moment it exists.
      await _noteRemovalOnJourney(target);
      return true;
    } catch (e) {
      _error = 'Failed to delete: $e';
      notifyListeners();
      return false;
    }
  }

  /// Empties the trash. Every trashed record, permanently.
  Future<int> emptyTrash() async {
    try {
      final trashed = await _storageService.getTrashedTransactions();
      for (final t in trashed) {
        final deleted = await deleteTransaction(t.id);
        // Tombstone the shared-trip rows that really did go. A trashed row is
        // in neither cache, so `deleteTransaction` cannot do this itself.
        if (deleted) {
          await _noteRemovalOnJourney(t);
        }
      }
      return trashed.length;
    } catch (e) {
      _error = 'Failed to empty the trash: $e';
      notifyListeners();
      return 0;
    }
  }

  /// The record with [id] from whichever cache has it, live or trashed.
  ///
  /// A trashed row is in NEITHER cache — that is the point of trashing it — so
  /// this has to be able to look in the storage trash as well, or the trash
  /// screen's buttons would find nothing to act on.
  Future<Transaction?> _findTrashed(String id) async {
    final inCache = _findInCaches(id);
    if (inCache != null) return inCache;
    final trashed = await _storageService.getTrashedTransactions();
    for (final t in trashed) {
      if (t.id == id) return t;
    }
    return null;
  }

  /// The archived record with [id], which is in NEITHER cache.
  Future<Transaction?> _findArchived(String id) async {
    final inCache = _findInCaches(id);
    if (inCache != null) return inCache;
    final archived = await _storageService.getArchivedTransactions();
    for (final t in archived) {
      if (t.id == id) return t;
    }
    return null;
  }

  Transaction? _findInCaches(String id) {
    for (final t in _transactions) {
      if (t.id == id) return t;
    }
    for (final t in _allTransactions ?? const <Transaction>[]) {
      if (t.id == id) return t;
    }
    return null;
  }

  /// Writes the tombstone directly to storage.
  ///
  /// Deliberately not through [JourneyProvider]: that provider caches journeys
  /// and re-saving one from a stale copy here would overwrite whatever else
  /// changed since it was loaded. Read, append one id, write back — three
  /// statements against the source of truth.
  Future<void> _noteRemovalOnJourney(Transaction transaction) async {
    final journeyId = transaction.journeyId;
    if (journeyId == null) return;

    try {
      final journey = await _storageService.getJourney(journeyId);
      if (journey == null || !journey.isShared) return;

      // withRemoved is the only way to add a tombstone, so the size cap lives
      // with the data rather than at each call site.
      await _storageService.updateJourney(journey.withRemoved(transaction.id));
    } catch (_) {
      // The deletion already succeeded. Failing here would report a problem the
      // user cannot act on, and the cost is only that a re-shared file might
      // offer the expense back once. The READ is inside the same try as the
      // WRITE: a journey read that throws must not turn a successful delete
      // into a reported failure, or the permanent-delete paths would skip the
      // tombstone they only write after a confirmed delete.
    }
  }

  void _cacheStoredTransaction(Transaction transaction) {
    final live = !transaction.isDeleted && !transaction.isArchived;
    final id = transaction.id;
    _putInCache(
      _transactions,
      transaction,
      keep: live && _isInLoadedMonth(transaction.date),
    );
    final all = _allTransactions;
    if (all != null) {
      _putInCache(all, transaction, keep: live);
    }
    if (!live && _lastHiddenSave?.id == id) _lastHiddenSave = null;
  }

  void _putInCache(
    List<Transaction> cache,
    Transaction transaction, {
    required bool keep,
  }) {
    final index = cache.indexWhere((row) => row.id == transaction.id);
    if (index == -1) {
      if (keep) cache.add(transaction);
    } else if (keep) {
      cache[index] = transaction;
    } else {
      cache.removeAt(index);
    }
  }

  /// Expenses with coordinates, from [myLedger].
  ///
  /// Built with `whereType<Expense>` rather than a downcast on a
  /// `List<Transaction>`: `myLedger` is correctly typed `List<Transaction>`, and
  /// `as List<Expense>` on one of those fails at runtime rather than at compile
  /// time. Routing this through `myLedger` is what exposed it — the map would
  /// have thrown on every build the moment another participant's trip expense
  /// was involved.
  List<Expense> get locatedExpenses =>
      myLedger.whereType<Expense>().where((e) => e.hasCoordinates).toList();

  Future<List<Expense>> getAllLocatedExpenses() async {
    try {
      final all = await _storageService.getAllTransactions();
      return all
              .where((t) => t.isExpense && (t as Expense).hasCoordinates)
              .toList()
          as List<Expense>;
    } catch (e) {
      _error = 'Failed to load transactions: $e';
      notifyListeners();
      return [];
    }
  }

  List<Transaction> get recentTransactions {
    // The shared rule, not a private copy: one definition of "first" across
    // every screen that reads the ledger.
    return transactionsNewestFirst(myLedger);
  }

  /// The live expense total filed under [journeyId], across every month and
  /// every payer.
  ///
  /// ONE DEFINITION of "what this trip cost" for display. The active card, the
  /// Trips row, the Overview card, the detail hero and the home widget all call
  /// this, so a shared trip cannot show the trip total on one screen and the
  /// local person's share on another. The shared-trip ledger rule is
  /// deliberately NOT applied here: a co-traveller's payment is still money the
  /// trip spent. "Your share" is the summary's question, not the trip's.
  ///
  /// SYNCHRONOUS and over the wide cache, because the lists draw during a build
  /// and cannot await a box read. Trashed rows are excluded, because they are
  /// gone from the user's ledger. Settlement keeps its own wider, trashed-
  /// inclusive query: the money really was spent on the trip, but the display
  /// has to agree with the live expense list beside it.
  double tripSpendForJourney(String journeyId) =>
      sumTransactionAmounts(_liveTripExpenses(journeyId), currency);

  Map<Currency, double> tripSpendsByCurrency(String journeyId) =>
      transactionAmountsByCurrency(_liveTripExpenses(journeyId), currency);

  Iterable<Expense> _liveTripExpenses(String journeyId) =>
      (_allTransactions ?? _transactions).whereType<Expense>().where(
        (expense) =>
            !expense.isDeleted &&
            !expense.isArchived &&
            expense.journeyId == journeyId,
      );

  /// The trip's expenses, trashed ones included.
  ///
  /// Unfiltered ON PURPOSE — this feeds the trip's settlement, which must keep
  /// counting an expense the user deleted from their own ledger, because the
  /// money really was spent on the trip. See [getLiveTransactionsForJourney] for
  /// the display half.
  Future<List<Transaction>> getTransactionsByJourney(String journeyId) async {
    try {
      return await _storageService.getTransactionsByJourney(journeyId);
    } catch (e) {
      _error = 'Failed to get transactions: $e';
      notifyListeners();
      return [];
    }
  }

  /// The trip's expenses for DISPLAY — live rows only.
  Future<List<Transaction>> getLiveTransactionsForJourney(
    String journeyId,
  ) async {
    try {
      return await _storageService.getLiveTransactionsByJourney(journeyId);
    } catch (e) {
      _error = 'Failed to get transactions: $e';
      notifyListeners();
      return [];
    }
  }

  Future<List<Transaction>> getTransactionsByLocation(String locationId) async {
    try {
      return await _storageService.getTransactionsByLocation(locationId);
    } catch (e) {
      _error = 'Failed to get transactions: $e';
      notifyListeners();
      return [];
    }
  }

  /// Everything ever recorded at [locationId], both directions.
  ///
  /// SYNCHRONOUS, and over EVERY month rather than the loaded one. A saved place
  /// is a place the user keeps going to, so "what happened here" is a question
  /// about all of its history — answering it from the month currently on screen
  /// would make a place with a year of history look empty on all but one day of
  /// the month. That is why this is not `filteredTransactions`: the month
  /// navigator must not decide what a place contains.
  ///
  /// BOTH directions, because income records a location too. Reading it from the
  /// provider's own cache rather than hitting the box is what lets the place
  /// screen paint during a build instead of flashing empty on every open.
  List<Transaction> transactionsAtLocation(String locationId) {
    final all = _allTransactions;
    if (all == null) return const [];
    return all
        .where(
          (t) => !t.isDeleted && !t.isArchived && t.locationId == locationId,
        )
        .toList();
  }

  /// Every live transaction filed under [meta]'s category.
  ///
  /// Like [transactionsAtLocation], this answers a question about the whole
  /// history rather than the loaded month, so it reads [_allTransactions] and
  /// never [filteredTransactions]. A category's total must not change because
  /// the user browsed to another month or left the Income chip on.
  ///
  /// The match is on the SAME resolved category the row displays. A custom
  /// category is stored on an old row as the name it had when the row was
  /// written, while the registry follows renames — so the id is compared
  /// first, and a custom row is also accepted when its current label is the
  /// category's current name. A built-in id is stable and is never name-matched,
  /// which keeps a custom "Food" from absorbing the built-in Food rows.
  ///
  /// [isIncome] narrows to one direction. It is optional because a metadata id
  /// already carries its side in practice, and a caller that has checked the
  /// side should not have to say it twice.
  List<Transaction> transactionsForCategory(
    CategoryMeta meta, {
    bool? isIncome,
    bool personalLedgerOnly = false,
  }) {
    final all = _allTransactions ?? _transactions;
    final isCustom =
        meta.id.startsWith('custom:') || meta.id.startsWith('suggested:');
    final custom = isCustom
        ? CategoryRegistry.customById(meta.id) ??
              CategoryRegistry.customByName(meta.name)
        : null;

    return all.where((transaction) {
      if (transaction.isDeleted || transaction.isArchived) return false;
      if (isIncome != null && transaction.isIncome != isIncome) return false;
      if (personalLedgerOnly && !countsForPlan(transaction)) return false;

      final rowMeta = transaction.categoryMeta;
      if (rowMeta.id == meta.id || rowMeta.id == custom?.id) return true;
      if (!isCustom) return false;
      final isCustomRow =
          rowMeta.id.startsWith('custom:') ||
          rowMeta.id.startsWith('suggested:');
      return isCustomRow &&
          transaction.effectiveCategoryName == (custom?.name ?? meta.name);
    }).toList();
  }

  /// EVERY transaction on record, both directions, live only.
  ///
  /// FOR WHOLE-HISTORY QUESTIONS — the "you have been spending here a lot"
  /// cluster check being the one that matters.
  ///
  /// NOT `filteredTransactions`. That is the month on screen narrowed by the
  /// All/Expenses/Income chip and by any selected day, which is right for a list
  /// and wrong here: the cluster was checked against that narrowed view, so
  /// leaving the "Income" chip on hid every expense from the count, and picking
  /// a day on the calendar cut the history down to one day. Either could silence
  /// a prompt the user was waiting for, silently, for no visible reason. A
  /// question about "how much have I spent at this spot" cannot be answered by
  /// whichever filter happens to be active.
  List<Transaction> allLiveTransactions() {
    final all = _allTransactions;
    if (all == null) {
      return _transactions.where((t) => !t.isDeleted && !t.isArchived).toList();
    }
    return all.where((t) => !t.isDeleted && !t.isArchived).toList();
  }

  /// Every live transaction that counts as MY ledger, across all loaded months.
  ///
  /// The wide cache is what makes a whole-history question answerable; the
  /// shared-trip rule is what makes the answer the user's own. [myLedger] is the
  /// same rule for one month, and this is the whole-history counterpart the home
  /// widget needs for a running balance.
  List<Transaction> allLiveMyLedgerTransactions() {
    final source = _allTransactions ?? _transactions;
    return source
        .where((t) => !t.isDeleted && !t.isArchived)
        .where(isMyLedgerEntryFor(_localParticipantFor))
        .toList(growable: false);
  }

  double getSpendingByCategory() {
    return totalExpenses;
  }

  /// Net money kept in `[start, end)` — income minus expenses, my ledger only.
  ///
  /// This is the figure a savings target is measured against. It reads the SAME
  /// wide cache and the SAME shared-trip rule as [spendIndex], because "what I
  /// saved" and "what I spent" must not disagree about which rows are mine: a
  /// co-traveller's expense is not my spending and must not reduce my saving.
  ///
  /// The all-transactions cache is used even for a day or a month that is
  /// loaded, because a target's window is anchored on the wall clock rather than
  /// on the month the user happens to be browsing. Falling back to the loaded
  /// month keeps the reading available before the wide cache is first filled,
  /// and is documented on [_allTransactions] as possibly incomplete.
  ///
  /// Half-open at the end, like every other window in the app: a row at exactly
  /// [end] belongs to the next period, not this one.
  double netForWindow(DateTime start, DateTime end) => sumTransactionAmounts(
    allLiveMyLedgerTransactions().where(
      (t) => !t.date.isBefore(start) && t.date.isBefore(end),
    ),
    currency,
    signed: true,
  );

  // ===== the one spending accessor =====

  /// THE accessor. Everything that measures money reads through here.
  ///
  /// Budgets read this and nothing else — no reaching into [_transactions], no
  /// recomputing a sum at a call site. That is the whole point: the set of
  /// transactions that counts as my spending is a DATA-LAYER decision (see
  /// `isMyLedgerEntry`), and a rule that lives in one place is a rule that every
  /// consumer picks up at once. A budget that folded its own sum would need
  /// editing the day that rule changed, and would be the one place left
  /// disagreeing with the month total printed above it.
  ///
  /// Scoped by [period] and anchored on [currentMonth] when no anchor is given,
  /// so a budget follows the month the user is browsing rather than the wall
  /// clock — browsing to March should show March's spending, not a March limit
  /// judged against today's numbers.
  ///
  /// Two pools, never mixed:
  /// - [BudgetSpendIndex.byCategory] is app-level spending. It INCLUDES trip
  ///   expenses I paid, because that money left my account and the month total
  ///   directly above the budget counts it. It EXCLUDES expenses another
  ///   participant paid, which is not my spending anywhere in the app.
  /// - [BudgetSpendIndex.byJourney] is the trip's costs **that are mine or
  ///   unattributed**. The shared-trip rule applies to it too: "another
  ///   participant's trip expense counts NOWHERE, ever" is the stated rule, and a
  ///   budget is one of the places it counts. This comment previously said
  ///   "whoever paid", which the code did not do — the rule is the one the user
  ///   decided and the implementation is what they asked for.
  BudgetSpendIndex spendIndex({
    BudgetPeriod period = BudgetPeriod.month,
    DateTime? anchor,
    Currency? currency,
  }) {
    final unit = currency ?? this.currency;
    final now = DateTime.now();
    final loadedMonth = _currentMonth;
    final month =
        anchor ??
        (period == BudgetPeriod.month && _calendar.sameMonth(loadedMonth, now)
            ? now
            : loadedMonth ?? now);
    // The REAL anchor, day included. Month and year ignore it in `window`, but
    // Day and Week must not: normalizing to the 1st first made `Day` measure
    // the 1st and `Week` measure the week containing the 1st.
    final window = period.window(month);

    // The source list, chosen by whether the loaded month can answer the window.
    //
    // [transactions] holds ONE month — the one on screen. It can answer a month
    // period only when asked about that same month. In every other case the
    // window silently clips to whatever happens to be in the loaded list, so a
    // yearly budget would report a year of spending as a month's worth, and a
    // month budget anchored on a month the user is not browsing would report
    // nothing at all. The all-transactions cache is what makes those honest.
    final anchorMonth = DateTime(month.year, month.month);
    final loaded = _currentMonth;
    final loadedIsAnchor =
        loaded != null &&
        loaded.year == anchorMonth.year &&
        loaded.month == anchorMonth.month;
    final canUseLoaded =
        _calendar == CivilCalendar.ad &&
        period == BudgetPeriod.month &&
        loadedIsAnchor &&
        window.start == anchorMonth &&
        window.end == DateTime(month.year, month.month + 1);

    // Falls back to the loaded month when the wide cache has not been read, so
    // an index is still produced rather than nothing. It will be incomplete for
    // a wide period, and that is documented on [_allTransactions].
    final source = canUseLoaded
        ? myLedger
        : myLedgerOf(
            _allTransactions ?? _transactions,
            localParticipantIdFor: _localParticipantFor,
          );

    var total = 0;
    final byCategory = <String, int>{};
    final byJourney = <String, int>{};

    for (final t in transactionsInCurrency(source, unit)) {
      if (!t.isExpense) continue;
      // A trashed record is never spending. The storage layer already filters
      // these out and `myLedger` filters them again, so this line cannot be
      // reached today — but the wide branch walks a CACHE, and a cache is only as
      // correct as the writes that maintain it. If one write path ever forgets to
      // drop a trashed row, this is what stops a deleted expense being counted
      // against a yearly budget. A month-scoped test would never reach it.
      if (t.isDeleted || t.isArchived) continue;
      // The shared-trip rule, applied here and nowhere else. Another
      // participant's trip expense is excluded from BOTH pools: it is not my
      // spending, and it is not the trip's cost either — the trip's costs are
      // the expenses, and this one is already counted against the person who
      // paid it.
      if (!isMyLedgerEntry(t, localParticipantIdFor: _localParticipantFor)) {
        continue;
      }
      if (t.date.isBefore(window.start) || !t.date.isBefore(window.end)) {
        continue;
      }

      total += t.amountInMinorUnits;
      // Keyed by the category's META id, not the enum name.
      //
      // The enum name put every custom category under "other", because they all
      // ARE `ExpenseCategory.other` with a different `customCategoryName`. So a
      // "Coffee" expense landed in the other budget, no budget could be set for
      // Coffee, and the money was unfalsifiably attributed. This is the same key
      // the spending breakdown uses, so a slice and a budget are the same thing.
      final expense = t as Expense;
      final key = expense.categoryMeta.id;
      byCategory[key] = (byCategory[key] ?? 0) + expense.amountInMinorUnits;
      final journeyId = t.journeyId;
      if (journeyId != null) {
        byJourney[journeyId] =
            (byJourney[journeyId] ?? 0) + t.amountInMinorUnits;
      }
    }

    return BudgetSpendIndex(
      period: period,
      anchorMonth: DateTime(month.year, month.month),
      total: unit.fromMinorUnits(total),
      byCategory: Map.unmodifiable(
        byCategory.map((k, v) => MapEntry(k, unit.fromMinorUnits(v))),
      ),
      byJourney: Map.unmodifiable(
        byJourney.map((k, v) => MapEntry(k, unit.fromMinorUnits(v))),
      ),
    );
  }

  /// App-level spend for one category in one period.
  ///
  /// A convenience over [spendIndex] for the call sites that only need one
  /// number. It still reads the same index rather than summing, so a
  /// single-category caller cannot drift from the list it sits in.
  double categorySpend(
    ExpenseCategory category, {
    BudgetPeriod period = BudgetPeriod.month,
    DateTime? anchor,
  }) => spendIndex(period: period, anchor: anchor).forCategory(category);

  /// Total expense spend in one period.
  double totalSpend({
    BudgetPeriod period = BudgetPeriod.month,
    DateTime? anchor,
  }) => spendIndex(period: period, anchor: anchor).total;

  /// Total income recorded under [category], which is an income category id
  /// such as `salary` (see `IncomeCategory`).
  double getIncomeByCategory(String category) => sumTransactionAmounts(
    myLedger.whereType<Income>().where((t) => t.category == category),
    currency,
  );

  List<MapEntry<ExpenseCategory, double>> getSpendingBreakdown() {
    final spending = <ExpenseCategory, int>{};
    for (final expense in myLedgerForCurrency().whereType<Expense>()) {
      spending.update(
        expense.category,
        (units) => units + expense.amountInMinorUnits,
        ifAbsent: () => expense.amountInMinorUnits,
      );
    }
    return _sortedAmounts(spending);
  }

  /// Expense breakdown resolved to distinct categories, largest first.
  List<CategorySlice> getSpendingBreakdownSlices() {
    final totals = <String, ({CategoryMeta meta, int units})>{};
    for (final expense in transactionsInCurrency(
      _viewTransactions,
      currency,
    ).whereType<Expense>()) {
      if (expense.amountInMinorUnits <= 0) continue;
      final meta = expense.categoryMeta;
      final units = (totals[meta.id]?.units ?? 0) + expense.amountInMinorUnits;
      totals[meta.id] = (meta: meta, units: units);
    }
    final sorted = totals.values.toList()
      ..sort((a, b) => b.units.compareTo(a.units));
    return List.unmodifiable([
      for (final item in sorted)
        CategorySlice(
          meta: item.meta,
          amount: currency.fromMinorUnits(item.units),
        ),
    ]);
  }

  /// Income totals keyed by category ID, largest first.
  List<MapEntry<String, double>> getIncomeBreakdown() {
    final income = <String, int>{};
    for (final entry in transactionsInCurrency(
      _viewTransactions,
      currency,
    ).whereType<Income>()) {
      income.update(
        entry.category,
        (units) => units + entry.amountInMinorUnits,
        ifAbsent: () => entry.amountInMinorUnits,
      );
    }
    return _sortedAmounts(income);
  }

  List<MapEntry<T, double>> _sortedAmounts<T>(Map<T, int> amounts) {
    final entries = amounts.entries.where((entry) => entry.value > 0).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return [
      for (final entry in entries)
        MapEntry(entry.key, currency.fromMinorUnits(entry.value)),
    ];
  }

  /// Spending per day across the current view.
  ///
  /// For a whole month that is the month's spending over its length. A current
  /// month is only partly lived, so it divides by TODAY's day-of-month instead
  /// of the full length — November on the 10th answers "about how much a day",
  /// not "how much a day will it have been by the 30th". A selected day is
  /// simply that day's spending, because dividing one day's spend by 30 would be
  /// meaningless.
  double getAverageDailySpending() {
    final day = _selectedDay;
    if (day != null) return getSpendingByCategory();

    final month = _currentMonth;
    if (month == null) return 0;

    final now = clock.now();
    return averageDailySpendingForMonth(getSpendingByCategory(), month, now);
  }

  static double averageDailySpendingForMonth(
    double expenses,
    DateTime month,
    DateTime now,
  ) {
    final window = CivilCalendar.display.window(month);
    final divisor = CivilCalendar.display.sameMonth(month, now)
        ? daysBetween(window.start, now) + 1
        : daysBetween(window.start, window.end);
    return expenses / divisor;
  }

  /// Transactions between [startDate] and [endDate], both inclusive.
  ///
  /// The start is compared with `isBefore` rather than `isAfter` so that a
  /// one-day range works. `isAfter` is strict, so a transaction recorded at
  /// exactly midnight on the boundary was excluded and `getTransactionsInDateRange(d, d)`
  /// returned nothing at all — a silent empty result rather than an error.
  List<Transaction> getTransactionsInDateRange(
    DateTime startDate,
    DateTime endDate,
  ) {
    return myLedger
        .where(
          (t) =>
              !t.date.isBefore(startDate) &&
              t.date.isBefore(endDate.add(const Duration(days: 1))),
        )
        .toList();
  }

  /// The earliest month the view can reach, as the first of that month.
  ///
  /// The SAME floor the date pickers use ([AppDateWindow.monthFloor]), not a
  /// second copy of the arithmetic. A chevron that pages back past it lands on a
  /// month the user then cannot record anything in, which is a dead end rather
  /// than a boundary.
  DateTime get earliestMonth =>
      _calendar.addMonths(latestMonth, -12 * AppDateWindow.yearsBack);

  /// The latest month the view can reach: the current one.
  ///
  /// This is the CHANGE that fixes September 2046. `nextMonth` used to be
  /// unbounded, so holding the chevron walked the calendar forward without end
  /// and the header would eventually read a year nobody is budgeting for. The
  /// month formatting was never wrong; the navigation had no wall.
  DateTime get latestMonth => _calendar.window(clock.now()).start;

  /// Whether there is a month before the one on screen.
  bool get canGoToPreviousMonth {
    final month = _currentMonth;
    if (month == null) return false;
    return month.isAfter(earliestMonth);
  }

  /// Whether there is a month after the one on screen.
  bool get canGoToNextMonth {
    final month = _currentMonth;
    if (month == null) return false;
    return month.isBefore(latestMonth);
  }

  Future<void> previousMonth() async {
    final month = _currentMonth;
    if (month == null) return;
    if (!canGoToPreviousMonth) return;
    await loadMonthContaining(_calendar.addMonths(month, -1));
  }

  Future<void> nextMonth() async {
    final month = _currentMonth;
    if (month == null) return;
    if (!canGoToNextMonth) return;
    await loadMonthContaining(_calendar.addMonths(month, 1));
  }

  Future<void> goToCurrentMonth() async {
    final now = DateTime.now();
    await loadMonthContaining(now);
  }

  double getTotalSpending() {
    return getSpendingByCategory();
  }
}

/// The ledger's reading order, Newest FIRST.
///
/// THE ONE DEFINITION of how rows line up, extracted here because it is a rule
/// and not an implementation detail: within a day group the rows sort by the
/// FULL timestamp, so a 14:30 expense sits above a 9:15 one — which is only
/// possible at all while the stored row keeps its own hour, and silently wrong
/// the moment anything truncates to midnight. A day group sorted by anything
/// other than the stored moment is a ledger that lies about what came first.
///
/// Pure: sorts a copy, never the ledger itself.
List<Transaction> transactionsNewestFirst(Iterable<Transaction> source) {
  return [...source]..sort((a, b) => b.date.compareTo(a.date));
}
