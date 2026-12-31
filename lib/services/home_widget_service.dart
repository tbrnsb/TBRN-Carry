import '../models/widget_style.dart';
import '../widgets/at_a_glance.dart';

import 'package:daily_companion/utils/civil_calendar.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:home_widget/home_widget.dart';
import 'package:path_provider/path_provider.dart';

import 'package:daily_companion/models/home_widget_snapshot.dart';
import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/services/chart_image_renderer.dart';
import 'package:daily_companion/services/nudge_copy.dart';

import '../models/planning_widget.dart';
import '../providers/schedule_provider.dart';
import 'commute_provider.dart';
import 'commute_analysis.dart';

import 'package:daily_companion/services/nudge_service.dart';
import 'package:daily_companion/theme/app_chart_colors.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/theme/design_roles.dart';
import 'package:daily_companion/theme/widget_theme.dart';
import 'package:daily_companion/tutorial/practice_mode.dart';
import 'package:daily_companion/utils/format.dart';

/// The channel between the app and the Android widgets.
///
/// Kept behind this interface so the service can be tested without a platform
/// channel, while the production implementation is exercised against the real
/// `home_widget` channel in its own test.
abstract interface class HomeWidgetPlatform {
  Future<void> saveSnapshot(String json);

  Future<void> updateWidgets();
}

class HomeWidgetPluginPlatform implements HomeWidgetPlatform {
  const HomeWidgetPluginPlatform();

  static const String _snapshotKey = 'snapshot';
  static const List<String> _androidProviders = [
    'TbrnMoneyWidgetProvider',
    'TbrnJourneyWidgetProvider',
    'TbrnNudgeWidgetProvider',
    'TbrnOverviewWidgetProvider',
    'TbrnGraphWidgetProvider',
    'TbrnBudgetWidgetProvider',
    'TbrnCommuteWidgetProvider',
  ];

  @override
  Future<void> saveSnapshot(String json) async {
    await HomeWidget.saveWidgetData<String>(_snapshotKey, json);
  }

  @override
  Future<void> updateWidgets() async {
    Set<String>? installed;
    try {
      final widgets = await HomeWidget.getInstalledWidgets();
      final names = {
        for (final info in widgets)
          if (info.androidClassName != null)
            info.androidClassName!.split('.').last,
      };
      if (widgets.isEmpty || names.any(_androidProviders.contains)) {
        installed = names;
      }
    } catch (_) {
      /* Older launchers can omit their widget list. */
    }
    for (final provider in _androidProviders) {
      if (installed != null && !installed.contains(provider)) continue;
      await HomeWidget.updateWidget(androidName: provider);
    }
  }
}

/// Builds the widget snapshot from the app's live providers.
///
/// Pure except for the providers and the clock, so a test can feed it a known
/// ledger and assert every figure without touching a platform channel.
class HomeWidgetSnapshotBuilder {
  HomeWidgetSnapshotBuilder._();

  static HomeWidgetSnapshot build({
    required TransactionProvider transactions,
    JourneyProvider? journeys,
    ChecklistProvider? checklists,
    required SettingsProvider settings,
    DateTime? now,
    NudgeMessage? nudge,
  }) {
    final at = now ?? DateTime.now();
    final currency = settings.currency;
    final allLedger = transactions.allLiveMyLedgerTransactions();
    final ledger = allLedger
        .where((row) => row.currencyOr(currency) == currency)
        .toList(growable: false);
    final balances = transactions.actualBalancesByCurrency;
    final monthTotals = transactions.periodTotalsByCurrencyForMonth(at);
    final primaryMonth = monthTotals[currency];
    final (start: monthStart, end: monthEnd) = CivilCalendar.display.window(at);
    final month = ledger
        .where((t) => !t.date.isBefore(monthStart) && t.date.isBefore(monthEnd))
        .toList(growable: false);

    double signed(Transaction t) => t.isIncome ? t.amount : -t.amount;
    double sum(Iterable<Transaction> rows) =>
        rows.fold<double>(0, (total, row) => total + signed(row));

    final totalBalance = balances[currency] ?? 0;
    final monthNet = primaryMonth?.balance ?? 0;
    final monthIncome = primaryMonth?.income ?? 0;
    final monthSpent = primaryMonth?.expenses ?? 0;
    final monthExpenses = month.where((t) => t.isExpense);

    final monthWeeks = List<double>.filled(4, 0);
    for (final row in monthExpenses) {
      // Days 1-7, 8-14, 15-21, 22-end.
      final week = (daysBetween(monthStart, row.date) ~/ 7).clamp(0, 3);
      monthWeeks[week] += row.amount;
    }
    final daysInMonth = daysBetween(monthStart, monthEnd);
    final daysLeft = daysInMonth - CivilCalendar.display.parts(at).day;
    final dailyAverage = TransactionProvider.averageDailySpendingForMonth(
      monthSpent,
      monthStart,
      at,
    );
    final monthLabel = CivilCalendar.display.range(at, year: false);

    // The Nudge 4x4's "Spent this week": Monday 00:00 up to the snapshot's
    // clock. A future-dated row must not count before it happens.
    final todayStart = DateTime(at.year, at.month, at.day);
    final monday = todayStart.subtract(Duration(days: at.weekday - 1));
    final weekSpent = ledger
        .where(
          (t) => t.isExpense && !t.date.isBefore(monday) && !t.date.isAfter(at),
        )
        .fold<double>(0, (total, row) => total + row.amount);

    // The Graph widget's day axis. One slot per calendar day, filled in the
    // same pass as everything else so the in/out page, the heatmap and the
    // month totals describe one ledger rather than three folds.
    final graphDailyIn = List<double>.filled(daysInMonth, 0);
    final graphDailyOut = List<double>.filled(daysInMonth, 0);
    final graphRecentIn = List<double>.filled(7, 0);
    final graphRecentOut = List<double>.filled(7, 0);
    final graphMonthSpent = List<double>.filled(daysInMonth, 0);
    final weekStart = DateTime.utc(at.year, at.month, at.day - 6);
    for (final row in ledger) {
      final date = row.date;
      final index = DateTime.utc(
        date.year,
        date.month,
        date.day,
      ).difference(weekStart).inDays;
      if (index < 0 || index >= 7) continue;
      (row.isIncome ? graphRecentIn : graphRecentOut)[index] += row.amount;
    }
    for (final row in month) {
      final day = daysBetween(monthStart, row.date) + 1;
      if (day < 1 || day > daysInMonth) continue;
      if (row.isIncome) {
        graphDailyIn[day - 1] += row.amount;
      } else {
        graphDailyOut[day - 1] += row.amount;
        graphMonthSpent[day - 1] += row.amount;
      }
    }

    // The ranked page honours the filter the app was last looking at. A row
    // keeps its category colour, so Food is the same warn/amber on the launcher
    // as in the app's breakdown.
    final graphFilter = transactions.filter;
    bool rankAllows(Transaction row) => switch (graphFilter) {
      TransactionFilter.all => true,
      TransactionFilter.expenses => row.isExpense,
      TransactionFilter.income => row.isIncome,
    };

    // ALL-TIME split, like the app's headline. The widget used to show this
    // month's expenses as Cash/Online under an all-time balance, so the buckets
    // did not add up to the number above them. The legacy rows with no method
    // are folded into Cash as "whatever is left after Online", which is the
    // same rule the app uses, and the split is hidden entirely when Online is
    // zero.
    final plan = transactions.planFor(currency);
    final online =
        ledger
            .where((t) => t.paymentMethod == PaymentMethod.online)
            .fold<double>(
              0,
              (total, t) => total + (t.isIncome ? t.amount : -t.amount),
            ) -
        currency.fromMinorUnits(plan.invested(method: PaymentMethod.online));
    final cash = totalBalance - online;
    const unspecified = 0.0;

    final theme = settings.activeTheme;
    final scheme = theme.colorScheme;
    // The design-final role set the screens draw from. The widget wears the
    // scheme's card surface but takes secondary ink, hairlines and the
    // spending-data accent from the same roles the Overview tab reads.
    final roles =
        theme.extension<DesignRoles>() ??
        DesignRoles.forPalette(settings.palette, scheme.brightness);
    // The widget is a piece of the app pinned to the launcher, so it wears the
    // app's raised card surface, not a fixed black. Light palettes get their
    // light card, dark palettes their dark one.
    final background = scheme.brightness == Brightness.dark
        ? scheme.surfaceContainerHigh
        : scheme.surfaceContainerLowest;
    final resolved = AppCategoryColour.allBuiltInOn(background, scheme: scheme);

    final categoryColours = AppCategoryColour.allBuiltInOn(
      roles.surface,
      scheme: scheme,
    );
    final customMetas = <String, CategoryMeta>{
      for (final row in month)
        if (!categoryColours.containsKey(row.categoryMeta.name))
          row.categoryMeta.name: row.categoryMeta,
    };
    final customColours = AppCategoryColour.resolveAll(
      customMetas.values.map((meta) => meta.color).toList(),
      roles.surface,
    );
    categoryColours.addEntries([
      for (final (index, name) in customMetas.keys.indexed)
        MapEntry(name, customColours[index]),
    ]);

    List<HomeWidgetSlice> widgetRank(Iterable<Transaction> rows) {
      final totals = <String, double>{};
      for (final row in rows) {
        final name = row.categoryMeta.name;
        totals.update(
          name,
          (value) => value + row.amount,
          ifAbsent: () => row.amount,
        );
      }
      final ranked = totals.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      return [
        for (final entry in ranked.take(8))
          HomeWidgetSlice(
            label: entry.key,
            amount: entry.value,
            colour: homeWidgetHex(categoryColours[entry.key] ?? roles.data),
          ),
      ];
    }

    String colourOf(Transaction transaction) => homeWidgetHex(
      resolved[transaction.categoryMeta.name] ?? transaction.categoryMeta.color,
    );

    // The Graph widget's ranked page, for the app's last filter. Keyed by
    // NAME: the income "Other" and the expense "Other" share an id, and
    // collapsing them would silently merge two different answers.
    final rankTotals =
        <String, ({String label, double amount, String colour})>{};
    for (final row in month.where(rankAllows)) {
      final meta = row.categoryMeta;
      final current = rankTotals[meta.name];
      rankTotals[meta.name] = (
        label: meta.name,
        amount: (current?.amount ?? 0) + row.amount,
        colour: homeWidgetHex(resolved[meta.name] ?? meta.color),
      );
    }
    final graphRank = rankTotals.values.toList()
      ..sort((a, b) => b.amount.compareTo(a.amount));

    final newestFirst = [...allLedger]
      ..sort((a, b) {
        final byDate = b.date.compareTo(a.date);
        return byDate != 0 ? byDate : b.createdAt.compareTo(a.createdAt);
      });
    final recent = newestFirst
        .take(5)
        .map(
          (t) => HomeWidgetTransaction(
            description: t.description,
            category: t.categoryMeta.name,
            amount: t.amount,
            date: t.date,
            colour: colourOf(t),
            isIncome: t.isIncome,
          ),
        )
        .toList(growable: false);

    final today = DateTime(at.year, at.month, at.day);
    final running = <double>[];
    for (var i = 29; i >= 0; i--) {
      final end = today
          .subtract(Duration(days: i))
          .add(const Duration(days: 1));
      running.add(
        sum(ledger.where((t) => t.date.isBefore(end))) -
            currency.fromMinorUnits(plan.invested(before: end)),
      );
    }

    // Seven calendar days, oldest first: did anything arrive or leave that
    // day? Income counts just as much as an expense — the card is about
    // showing up, not about spending.
    final nudgeActivity = <double>[];
    for (var i = 6; i >= 0; i--) {
      final day = today.subtract(Duration(days: i));
      final next = day.add(const Duration(days: 1));
      final logged = allLedger.any(
        (t) => !t.date.isBefore(day) && t.date.isBefore(next),
      );
      nudgeActivity.add(logged ? 1 : 0);
    }

    final active = journeys?.activeJourney;
    HomeWidgetJourney? journey;
    var checklist = <HomeWidgetChecklistEntry>[];
    if (active != null) {
      // The trip total across every payer, from the one provider definition
      // the screens read. A fold over `ledger` here was "my" ledger, so a
      // shared trip's widget could report zero while the card said Rs. 300.
      final journeySpend = transactions.tripSpendForJourney(active.id);
      final next = active.sortedStops
          .where(
            (stop) =>
                stop.role != JourneyStopRole.origin && stop.arrivedAt == null,
          )
          .firstOrNull;
      final pack = checklists?.packProgressFor(active.id);

      final privateRoute = active.commute != null && settings.hideWidgetAmounts;
      journey = HomeWidgetJourney(
        id: active.id,
        title: privateRoute
            ? 'Commute'
            : active.destination.isEmpty
            ? active.origin
            : active.destination,
        origin: privateRoute ? '' : active.origin,
        destination: privateRoute ? 'Commute' : active.destination,
        startDate: active.startTime,
        // Only an ACTUAL end belongs here. A planned end in the future made
        // the widget subtract a future instant from now and clamp to 0m;
        // while the trip is active the widget should count from now.
        endDate: active.endTime,
        stopCount: active.sortedStops.length,
        spend: journeySpend,
        nextStop: privateRoute ? null : next?.name,
        packed: pack?.packed ?? 0,
        total: pack?.total ?? 0,
      );

      for (final list
          in checklists?.getChecklistsForJourney(active.id) ??
              const <Checklist>[]) {
        for (final item in list.items) {
          if (checklist.length == 5) break;
          checklist.add(
            HomeWidgetChecklistEntry(name: item.name, checked: item.isChecked),
          );
        }
        if (checklist.length == 5) break;
      }
    }

    final newest = newestFirst.firstOrNull;
    final lastDay = newest == null
        ? null
        : DateTime(newest.date.year, newest.date.month, newest.date.day);
    final rawDaysQuiet = lastDay == null
        ? null
        : today.difference(lastDay).inDays;
    // A future-dated record makes the difference negative. Treat it as today,
    // so no line ever prints a negative day count.
    final daysQuiet = rawDaysQuiet == null
        ? null
        : (rawDaysQuiet < 0 ? 0 : rawDaysQuiet);
    final lastLabel = newest == null
        ? ''
        : NudgeCopy.lastEntry(newest.description, newest.date);
    final voice = nudge?.voice ?? settings.nudgeVoice;
    final mood =
        nudge?.mood ??
        (voice.enabled ? NudgeCopy.moodFor(daysQuiet) : NudgeMood.sleep);
    final nudgeTitle =
        nudge?.title ??
        (voice.enabled
            ? NudgeCopy.pickLine(voice: voice, mood: mood)
            : 'Nudges off');
    final nudgeBody =
        nudge?.body ??
        (lastLabel.isEmpty ? NudgeCopy.emptyLine : 'Last entry $lastLabel');
    final moodAccent =
        nudge?.accent ??
        NudgeCopy.moodColour(
          mood,
          scheme,
          tokens: theme.extension<AppTokens>(),
        );
    String descriptionMoney(double value) =>
        AppFormat.money(value, symbol: settings.currency.symbol);
    final graphDescriptions = _graphDescriptions(
      at: at,
      rank: graphRank,
      dailyIn: graphDailyIn,
      dailyOut: graphDailyOut,
      monthSpent: graphMonthSpent,
      balance: running.isEmpty ? totalBalance : running.last,
      hideAmounts: settings.hideWidgetAmounts,
      money: descriptionMoney,
    );

    return HomeWidgetSnapshot(
      totalBalance: totalBalance,
      alsoTotalBalance: settings.hideWidgetAmounts
          ? ''
          : AppFormat.alsoCurrencyBalances(
              balances,
              currency,
              style: settings.numberStyle,
            ),
      monthNet: monthNet,
      monthSavedMinor: plan.savedDuring(
        (start: monthStart, end: monthEnd),
        ledger,
        transactions.currency,
      ),
      alsoMonthNet: settings.hideWidgetAmounts
          ? ''
          : AppFormat.alsoCurrencyBalances(
              {
                for (final entry in monthTotals.entries)
                  entry.key: entry.value.balance,
              },
              currency,
              style: settings.numberStyle,
            ),
      monthLabel: monthLabel,
      monthSpent: monthSpent,
      monthIncome: monthIncome,
      daysLeft: daysLeft,
      monthWeeks: List.unmodifiable(monthWeeks),
      dailyAverage: dailyAverage,
      cashTotal: cash,
      onlineTotal: online,
      unspecifiedTotal: unspecified,
      transactions: recent,
      // The same question the app's breakdown answers: where did this month's
      // money go? Category colours, not an income/expense two-colour ring.
      // Four legend rows fit the widget; beyond four, the tail becomes Other.
      donut: _spendingSlices(monthExpenses, background, scheme),
      graphRank: [
        for (final entry in graphRank.take(4))
          HomeWidgetSlice(
            label: entry.label,
            amount: entry.amount,
            colour: entry.colour,
          ),
      ],
      graphDailyIn: List.unmodifiable(graphDailyIn),
      graphDailyOut: List.unmodifiable(graphDailyOut),
      graphRecentIn: List.unmodifiable(graphRecentIn),
      graphRecentOut: List.unmodifiable(graphRecentOut),
      graphMonthSpent: List.unmodifiable(graphMonthSpent),
      graphFilter: graphFilter.name,
      widgetRanks: {
        'all': widgetRank(month),
        'expenses': widgetRank(monthExpenses),
        'income': widgetRank(month.where((row) => row.isIncome)),
      },
      widgetPalette: widgetPaletteFor(roles, scheme),
      graphDescriptions: graphDescriptions,
      runningBalance: running,
      nudgeActivity: nudgeActivity,
      journey: journey,
      checklist: checklist,
      theme: HomeWidgetTheme(
        background: homeWidgetHex(background),
        foreground: homeWidgetHex(scheme.onSurface),
        accent: homeWidgetHex(scheme.primary),
        onAccent: homeWidgetHex(scheme.onPrimary),
        secondary: homeWidgetHex(roles.sub),
        line: homeWidgetHex(roles.line),
        // The chart's "out" series: the one blue/green the app draws spending
        // data in, and what the Overview meter and week bars read as `money`.
        money: homeWidgetHex(roles.data),
        // The app's route accent, documented on DesignRoles as the destination
        // end and the warm marker. The Journey widget paints its route and pack
        // meter from this one role.
        trip: homeWidgetHex(roles.accent),
        surface2: homeWidgetHex(roles.surface2),
        // Serif headlines and figures in Solitude and Catppuccin; Dot and
        // Gruvbox keep the body face. The native providers read this to choose
        // between two otherwise identical layout files.
        serif:
            settings.palette == AppPalette.solitude ||
            settings.palette == AppPalette.catppuccin,
        // The palette's corner radius. The boards give Dot 32 dp, Gruvbox
        // 18 dp and every other palette 22 dp.
        radius: switch (settings.palette) {
          AppPalette.dot => 32,
          AppPalette.gruvbox => 18,
          _ => 22,
        },
      ),
      currencySymbol: settings.currency.symbol,
      currencySymbolAfter: settings.currency.symbolAfter,
      numberStyle: settings.numberStyle.name,
      hideAmounts: settings.hideWidgetAmounts,
      nudgeTitle: nudgeTitle,
      nudgeBody: nudgeBody,
      nudgeMood: mood.name,
      nudgeAccent: homeWidgetHex(moodAccent),
      nudgeLast: lastLabel,
      nudgeVoice: voice.name,
      nudgeOff: !voice.enabled,
      nudgeWeekSpent: weekSpent,
      updatedAt: at,
    );
  }

  /// The month's spending as at most four coloured slices.
  static List<HomeWidgetSlice> _spendingSlices(
    Iterable<Transaction> monthExpenses,
    Color background,
    ColorScheme scheme,
  ) {
    final totals = <String, ({CategoryMeta meta, double amount})>{};
    for (final row in monthExpenses.whereType<Expense>()) {
      final meta = row.categoryMeta;
      final current = totals[meta.id];
      totals[meta.id] = (
        meta: meta,
        amount: (current?.amount ?? 0) + row.amount,
      );
    }
    final ranked = totals.values.toList()
      ..sort((a, b) => b.amount.compareTo(a.amount));

    HomeWidgetSlice slice(CategoryMeta meta, double amount) => HomeWidgetSlice(
      label: meta.name,
      amount: amount,
      colour: homeWidgetHex(
        AppCategoryColour.forMeta(meta, background, scheme: scheme),
      ),
    );

    if (ranked.length <= 4) {
      return [for (final entry in ranked) slice(entry.meta, entry.amount)];
    }
    final rest = ranked.skip(3).fold<double>(0, (sum, e) => sum + e.amount);
    return [
      for (final entry in ranked.take(3)) slice(entry.meta, entry.amount),
      slice(CategoryRegistry.metaFor(ExpenseCategory.other), rest),
    ];
  }

  /// One TalkBack sentence per Graph page, in page order.
  ///
  /// The page itself is a PNG, so without this the launcher announces "Graph
  /// page" and nothing else. The amounts are already privacy-masked here, not
  /// left for the reader to hide after the fact.
  static List<String> _graphDescriptions({
    required DateTime at,
    required List<({String label, double amount, String colour})> rank,
    required List<double> dailyIn,
    required List<double> dailyOut,
    required List<double> monthSpent,
    required double balance,
    required bool hideAmounts,
    required String Function(double) money,
  }) {
    if (hideAmounts) {
      final names = rank.take(3).map((entry) => entry.label).join(', ');
      return List.unmodifiable([
        names.isEmpty
            ? 'Where did it go? Amounts are hidden by the widget privacy setting.'
            : 'Where did it go? $names. Amounts are hidden by the widget privacy setting.',
        'How did each day go? Amounts are hidden by the widget privacy setting.',
        'Where is my balance? Amounts are hidden by the widget privacy setting.',
        'Which day was heaviest? Amounts are hidden by the widget privacy setting.',
      ]);
    }

    final ranked = rank
        .take(3)
        .map((entry) => '${entry.label} ${money(entry.amount)}');
    final incoming = dailyIn.fold<double>(0, (sum, value) => sum + value);
    final outgoing = dailyOut.fold<double>(0, (sum, value) => sum + value);
    var heaviestDay = -1;
    var heaviest = 0.0;
    for (var index = 0; index < monthSpent.length; index++) {
      if (monthSpent[index] > heaviest) {
        heaviest = monthSpent[index];
        heaviestDay = index;
      }
    }

    final heaviestDate = shiftDay(
      CivilCalendar.display.window(at).start,
      heaviestDay,
    );
    final dateLabel = CivilCalendar.display == CivilCalendar.ad
        ? '${CivilCalendar.ad.range(at, year: false)} ${heaviestDay + 1}'
        : CivilCalendar.bs.format(heaviestDate, year: false);
    return List.unmodifiable([
      ranked.isEmpty
          ? 'Where did it go? No spending recorded this month.'
          : 'Where did it go? ${ranked.join(', ')}.',
      'How did each day go? ${money(incoming)} in and ${money(outgoing)} out this month.',
      'Where is my balance? ${money(balance)}.',
      heaviestDay < 0
          ? 'Which day was heaviest? No spending recorded this month.'
          : 'Which day was heaviest? $dateLabel, ${money(heaviest)}.',
    ]);
  }
}

/// Writes the snapshot and the two chart PNGs, then asks Android to redraw.
class HomeWidgetService {
  HomeWidgetService({
    required this.transactions,
    required this.journeys,
    required this.checklists,
    required this.settings,
    this.schedules,
    this.commutes,
    HomeWidgetPlatform? platform,
    Future<Directory> Function()? supportDirectory,
    this.debounce = const Duration(milliseconds: 250),
  }) : _platform = platform ?? const HomeWidgetPluginPlatform(),
       _supportDirectory = supportDirectory ?? getApplicationSupportDirectory;

  final TransactionProvider transactions;
  final JourneyProvider journeys;
  final ChecklistProvider checklists;
  final SettingsProvider settings;
  final ScheduleProvider? schedules;
  final CommuteProvider? commutes;
  final HomeWidgetPlatform _platform;
  final _islandForecast = IslandForecast();
  final Future<Directory> Function() _supportDirectory;
  final Duration debounce;

  Timer? _timer;
  bool _running = false;
  bool _pending = false;
  bool _disposed = false;
  Future<void>? _activeRefresh;

  /// The full refresh chain, including a follow-up that a coalesced call
  /// started. Tests await this before deleting a temp directory; without the
  /// loop the write can outlive the test that started it.
  Future<void> get idle async {
    while (_running || _pending) {
      final active = _activeRefresh;
      if (active != null) await active;
      // Yield so a follow-up started in `whenComplete` is observed before the
      // loop condition is read again.
      await Future<void>.delayed(Duration.zero);
    }
  }

  /// Coalesces a burst of provider notifications into one refresh.
  void scheduleRefresh() {
    if (_disposed) return;
    _timer?.cancel();
    _timer = Timer(debounce, () => unawaited(refresh()));
  }

  /// Builds, renders and publishes. Never throws: a widget is an accessory, and
  /// a failure here must not surface as a transaction that could not be saved.
  Future<void> refresh() {
    if (_disposed) return Future<void>.value();
    // The tutorial's practice session must never touch the launcher. Return
    // before building, before writing files, and before any platform call;
    // `suppressed` is how a test proves this gate ran.
    if (PracticeMode.active) {
      PracticeMode.suppressed++;
      return Future<void>.value();
    }
    if (_running) {
      _pending = true;
      return _activeRefresh ?? Future<void>.value();
    }
    _running = true;
    final future = _refreshOnce()
        .catchError((Object error, StackTrace stack) {
          debugPrint('HomeWidgetService.refresh failed: $error\n$stack');
        })
        .whenComplete(() {
          _running = false;
          if (_pending) {
            _pending = false;
            if (!_disposed) unawaited(refresh());
          }
        });
    _activeRefresh = future;
    return future;
  }

  Future<void> _refreshOnce() async {
    // iOS has no WidgetKit extension. Skip Android snapshots and their charts
    // while keeping the reminder sync in HomeWidgetRefresh active.
    if (Platform.isIOS && _platform is HomeWidgetPluginPlatform) return;
    final now = DateTime.now();
    final hasLedger = transactions.allLiveMyLedgerTransactions().isNotEmpty;
    final daysQuiet = NudgeService.daysQuietFor(transactions, now);
    final lastEntry = NudgeService.lastEntryFor(transactions);
    final nudge = await NudgeService.resolve(
      settings: settings,
      daysQuiet: daysQuiet,
      lastEntry: lastEntry,
      hasLedger: hasLedger,
      now: now,
    );
    final snapshot = HomeWidgetSnapshotBuilder.build(
      transactions: transactions,
      journeys: journeys,
      checklists: checklists,
      settings: settings,
      now: now,
      nudge: nudge,
    );

    final support = await _supportDirectory();
    final widgetDir = Directory('${support.path}/widget');
    await widgetDir.create(recursive: true);

    final donutFile = File('${widgetDir.path}/donut.png');
    final sparklineFile = File('${widgetDir.path}/sparkline.png');
    final nudgeFile = File('${widgetDir.path}/nudgeGraph.png');
    final nudgeLargeFile = File('${widgetDir.path}/nudgeStripLarge.png');
    final coinFile = File('${widgetDir.path}/nudgeCoin.png');
    final graphDir = Directory('${widgetDir.path}/graph');
    // The Graph widget's four pages, rendered once per placed size. Small is
    // the 4x2 body; large is 4x4.
    final graphFiles = <String, File>{
      'rankSmall': File('${graphDir.path}/rank_small.png'),
      'dailySmall': File('${graphDir.path}/daily_small.png'),
      'balanceSmall': File('${graphDir.path}/balance_small.png'),
      'heatmapSmall': File('${graphDir.path}/heatmap_small.png'),
      'rankLarge': File('${graphDir.path}/rank_large.png'),
      'dailyLarge': File('${graphDir.path}/daily_large.png'),
      'balanceLarge': File('${graphDir.path}/balance_large.png'),
      'heatmapLarge': File('${graphDir.path}/heatmap_large.png'),
    };
    final hashFile = File('${widgetDir.path}/content.hash');

    final hash = _contentHash(snapshot);
    final nativeBoard =
        _platform is HomeWidgetPluginPlatform && Platform.isAndroid;
    if (!nativeBoard) {
      final previous = await hashFile.exists()
          ? await hashFile.readAsString()
          : '';
      final missingGraph = graphFiles.values.any((file) => !file.existsSync());
      if (hash != previous ||
          !await donutFile.exists() ||
          !await sparklineFile.exists() ||
          !await nudgeFile.exists() ||
          !await nudgeLargeFile.exists() ||
          !await coinFile.exists() ||
          missingGraph) {
        await graphDir.create(recursive: true);
        final donut = await ChartImageRenderer.renderDonut(
          values: [for (final slice in snapshot.donut) slice.amount],
          colours: [
            for (final slice in snapshot.donut) homeWidgetColor(slice.colour),
          ],
          background: homeWidgetColor(snapshot.theme.background),
          size: 320,
        );
        final sparkline = await ChartImageRenderer.renderSparkline(
          points: snapshot.runningBalance,
          colour: homeWidgetColor(snapshot.theme.accent),
          background: homeWidgetColor(snapshot.theme.background),
          width: 720,
          height: 200,
        );
        // The Nudge strip: the theme is part of the content hash, so a palette
        // change (or light/dark) regenerates these bars in the right colours.
        // The 4x2 card draws 132x20 dp and the 4x4 300x34 dp (with weekday
        // letters), both at 3x. The opaque background is the same 8% mood blend
        // the provider paints on the card, so the bitmap has no seam.
        final nudgeSub = snapshot.theme.secondary.isEmpty
            ? homeWidgetColor(snapshot.theme.foreground)
            : homeWidgetColor(snapshot.theme.secondary);
        final nudgeBackground = Color.lerp(
          homeWidgetColor(snapshot.theme.background),
          homeWidgetColor(snapshot.nudgeAccent),
          0.08,
        )!;
        final nudgeStrip = await ChartImageRenderer.renderNudgeActivity(
          values: snapshot.nudgeActivity,
          accent: homeWidgetColor(snapshot.nudgeAccent),
          foreground: homeWidgetColor(snapshot.theme.foreground),
          background: nudgeBackground,
          width: 396,
          height: 60,
        );
        final nudgeStripLarge = await ChartImageRenderer.renderNudgeActivity(
          values: snapshot.nudgeActivity,
          accent: homeWidgetColor(snapshot.nudgeAccent),
          foreground: homeWidgetColor(snapshot.theme.foreground),
          background: nudgeBackground,
          width: 900,
          height: 102,
          showLetters: true,
          letterColor: nudgeSub,
        );
        final coin = await ChartImageRenderer.renderNudgeCoin(
          mood: NudgeMood.byName(snapshot.nudgeMood),
          colour: homeWidgetColor(snapshot.nudgeAccent),
          size: 192,
        );

        // The Graph widget's four pages, at both placed sizes. Everything is
        // drawn from the snapshot's own colours, so a palette or light/dark
        // change lands in the same content hash and the pages regenerate.
        final background = homeWidgetColor(snapshot.theme.background);
        final text = homeWidgetColor(snapshot.theme.foreground);
        final sub = snapshot.theme.secondary.isEmpty
            ? text
            : homeWidgetColor(snapshot.theme.secondary);
        final line = snapshot.theme.line.isEmpty
            ? sub
            : homeWidgetColor(snapshot.theme.line);
        final data = snapshot.theme.money.isEmpty
            ? homeWidgetColor(snapshot.theme.accent)
            : homeWidgetColor(snapshot.theme.money);
        final surface2 = snapshot.theme.surface2.isEmpty
            ? line
            : homeWidgetColor(snapshot.theme.surface2);
        final primary = homeWidgetColor(snapshot.theme.accent);
        final onPrimary = homeWidgetColor(snapshot.theme.onAccent);
        String money(double value) =>
            AppFormat.money(value, symbol: snapshot.currencySymbol);
        final firstWeekday =
            CivilCalendar.display.window(now).start.weekday - 1;
        final daysInMonth = daysBetween(
          CivilCalendar.display.window(now).start,
          CivilCalendar.display.window(now).end,
        );

        for (final large in [false, true]) {
          final width = 876;
          final height = large ? 570 : 138;
          final suffix = large ? 'Large' : 'Small';
          final rank = await ChartImageRenderer.renderGraphRank(
            labels: [for (final slice in snapshot.graphRank) slice.label],
            amounts: [for (final slice in snapshot.graphRank) slice.amount],
            colours: [
              for (final slice in snapshot.graphRank)
                homeWidgetColor(slice.colour),
            ],
            total: snapshot.graphRank.fold<double>(
              0,
              (sum, slice) => sum + slice.amount,
            ),
            background: background,
            text: text,
            sub: sub,
            line: line,
            primary: primary,
            onPrimary: onPrimary,
            formatMoney: money,
            hideAmounts: snapshot.hideAmounts,
            showFilter: false,
            width: width,
            height: height,
          );
          final daily = await ChartImageRenderer.renderGraphDaily(
            income: snapshot.graphDailyIn,
            expenses: snapshot.graphDailyOut,
            background: background,
            line: line,
            sub: sub,
            data: data,
            primary: primary,
            onPrimary: onPrimary,
            formatMoney: money,
            hideAmounts: snapshot.hideAmounts,
            showFilter: false,
            width: width,
            height: height,
          );
          final balance = await ChartImageRenderer.renderGraphBalance(
            values: snapshot.runningBalance,
            background: background,
            line: line,
            data: data,
            sub: sub,
            primary: primary,
            onPrimary: onPrimary,
            showFilter: false,
            width: width,
            height: height,
          );
          final heatmap = await ChartImageRenderer.renderGraphHeatmap(
            values: snapshot.graphMonthSpent,
            firstWeekday: firstWeekday,
            daysInMonth: daysInMonth,
            background: background,
            surface2: surface2,
            data: data,
            line: line,
            sub: sub,
            text: text,
            primary: primary,
            onPrimary: onPrimary,
            formatMoney: money,
            hideAmounts: snapshot.hideAmounts,
            showFilter: false,
            width: width,
            height: height,
          );
          await graphFiles['rank$suffix']!.writeAsBytes(rank, flush: true);
          await graphFiles['daily$suffix']!.writeAsBytes(daily, flush: true);
          await graphFiles['balance$suffix']!.writeAsBytes(
            balance,
            flush: true,
          );
          await graphFiles['heatmap$suffix']!.writeAsBytes(
            heatmap,
            flush: true,
          );
        }

        await donutFile.writeAsBytes(donut, flush: true);
        await sparklineFile.writeAsBytes(sparkline, flush: true);
        await nudgeFile.writeAsBytes(nudgeStrip, flush: true);
        await nudgeLargeFile.writeAsBytes(nudgeStripLarge, flush: true);
        await coinFile.writeAsBytes(coin, flush: true);
        await hashFile.writeAsString(hash, flush: true);
      }
    }

    // A refresh that started before the tour can still be in flight when the
    // practice session begins. Publishing now would put practice data on the
    // launcher after the session started, so the gate is repeated at the
    // boundary that actually writes to Android.
    if (PracticeMode.active) {
      PracticeMode.suppressed++;
      return;
    }
    // A widget scheduled a refresh, then the owning screen disposed the
    // service. Do not publish a snapshot after teardown (a test or the app may
    // already have removed the storage the files live in).
    if (_disposed) return;

    final published = snapshot.withCharts(
      donutPath: donutFile.path,
      sparklinePath: sparklineFile.path,
      nudgeGraphPath: nudgeFile.path,
      nudgeCoinPath: coinFile.path,
      nudgeStripLargePath: nudgeLargeFile.path,
      graphRankSmallPath: graphFiles['rankSmall']!.path,
      graphDailySmallPath: graphFiles['dailySmall']!.path,
      graphBalanceSmallPath: graphFiles['balanceSmall']!.path,
      graphHeatmapSmallPath: graphFiles['heatmapSmall']!.path,
      graphRankLargePath: graphFiles['rankLarge']!.path,
      graphDailyLargePath: graphFiles['dailyLarge']!.path,
      graphBalanceLargePath: graphFiles['balanceLarge']!.path,
      graphHeatmapLargePath: graphFiles['heatmapLarge']!.path,
      contentHash: hash,
    );
    final route = commutes?.widgetRoute;
    final payload = published.toJson();
    payload['styles'] = launcherStyles(settings);
    if (nativeBoard) {
      final style = settings.widgetStyle(LauncherCard.overview);
      final scheme = style
          .forCard(settings.activeTheme, LauncherCard.overview)
          .colorScheme;
      final names = schedules
          ?.between(dayOnly(now), shiftDay(now, 7))
          .where((i) => !i.handled)
          .toList();
      final amount = style.hidden || snapshot.hideAmounts
          ? null
          : AppFormat.money(
              snapshot.islandAmount,
              symbol: snapshot.currencySymbol,
              symbolAfter: snapshot.currencySymbolAfter,
            );
      try {
        final forecast = await _islandForecast.build(
          now,
          scheme,
          settings,
          (day) =>
              names
                  ?.where((i) => DateUtils.isSameDay(day, i.due))
                  .map((i) => i.schedule.name) ??
              const [],
          amount,
        );
        payload['island'] = {
          ...forecast,
          if (amount != null) 'amountLabel': snapshot.islandLabel,
        };
      } catch (e) {
        debugPrint('Widget illustration unavailable: $e');
      }
      if (_disposed ||
          PracticeMode.active ||
          settings.hideWidgetAmounts != snapshot.hideAmounts ||
          settings.widgetStyle(LauncherCard.overview).hidden != style.hidden) {
        return;
      }
    }
    payload['plan'] = planningWidget(
      money: transactions.money(at: now, unit: settings.currency),
      schedules: schedules?.schedules ?? const [],
      now: now,
      hidden: settings.hideWidgetAmounts,
      pinned: settings.pinnedBudget,
    );
    if (route != null && !settings.hideWidgetAmounts) {
      final times = commutes?.predictionFor(route.id, now);
      payload['commute'] = {
        'name': route.name,
        'id': route.id,
        'method': route.methodAndVariant,
        if (times != null) ...{
          'typical': commuteDuration(times.typical),
          'previous': commuteDuration(times.previous),
        },
        'origin': route.originName,
        'destination': route.destinationName,
      };
    }
    await _platform.saveSnapshot(jsonEncode(payload));
    await _platform.updateWidgets();
  }

  /// The data and theme, without the clock or the paths.
  ///
  /// `updatedAt` changes every minute; including it would regenerate both PNGs
  /// on every refresh and defeat the cache.
  String _contentHash(HomeWidgetSnapshot snapshot) {
    final payload = snapshot.toJson()
      ..remove('updatedAt')
      ..remove('donutPath')
      ..remove('sparklinePath')
      ..remove('nudgeGraphPath')
      ..remove('nudgeCoinPath')
      ..remove('nudgeStripLargePath')
      ..remove('graphRankSmallPath')
      ..remove('graphDailySmallPath')
      ..remove('graphBalanceSmallPath')
      ..remove('graphHeatmapSmallPath')
      ..remove('graphRankLargePath')
      ..remove('graphDailyLargePath')
      ..remove('graphBalanceLargePath')
      ..remove('graphHeatmapLargePath')
      ..remove('contentHash');
    return sha256.convert(utf8.encode(jsonEncode(payload))).toString();
  }

  void dispose() {
    _timer?.cancel();
    _disposed = true;
  }

  // ===== deep links =====

  static final StreamController<Uri> _clicks =
      StreamController<Uri>.broadcast();
  static StreamSubscription<Uri?>? _clickSubscription;
  static Uri? _pendingClick;

  /// Widget taps, for the screen that can route them.
  static Stream<Uri> get clicks => _clicks.stream;

  /// The most recent tap, if the screen subscribed after it arrived.
  static Uri? takePendingClick() {
    final pending = _pendingClick;
    _pendingClick = null;
    return pending;
  }

  /// Starts listening for the launch intent and later taps.
  ///
  /// Safe to call once at startup. Failures are swallowed: a phone without the
  /// Android widget channel should not stop the app from launching.
  static Future<void> listenForClicks() async {
    if (Platform.isIOS) return;
    try {
      final initial = await HomeWidget.initiallyLaunchedFromHomeWidget();
      if (initial != null) _publish(initial);
    } catch (error) {
      debugPrint('HomeWidgetService launch intent failed: $error');
    }
    try {
      _clickSubscription ??= HomeWidget.widgetClicked.listen(
        (uri) {
          if (uri != null) _publish(uri);
        },
        onError: (Object error) {
          debugPrint('HomeWidgetService click stream failed: $error');
        },
      );
    } catch (error) {
      debugPrint('HomeWidgetService click listener failed: $error');
    }
  }

  static void _publish(Uri uri) {
    _pendingClick = uri;
    if (!_clicks.isClosed) _clicks.add(uri);
  }

  @visibleForTesting
  static void resetDeepLinksForTest() {
    _pendingClick = null;
    _clickSubscription?.cancel();
    _clickSubscription = null;
  }

  /// Delivers a tap as the widget channel would, for the screen that routes it.
  @visibleForTesting
  static void publishClickForTest(Uri uri) => _publish(uri);
}

Map<String, String> widgetPaletteFor(DesignRoles roles, ColorScheme scheme) {
  final widgetColours = WidgetColours(roles, scheme);
  return {
    'surface': homeWidgetHex(roles.surface),
    'surface2': homeWidgetHex(roles.surface2),
    'text': homeWidgetHex(roles.text),
    'line': homeWidgetHex(roles.line),
    'primary': homeWidgetHex(roles.primary),
    'onPrimary': homeWidgetHex(widgetColours.onPrimary),
    'sub': homeWidgetHex(widgetColours.sub),
    'data': homeWidgetHex(widgetColours.data),
    'heat': homeWidgetHex(roles.data),
    'green': homeWidgetHex(widgetColours.green),
    'error': homeWidgetHex(widgetColours.error),
  };
}

Map<String, Object> launcherStyles(SettingsProvider settings) {
  final styles = <String, Object>{};
  final app = settings.activeTheme;
  for (final card in LauncherCard.values) {
    final style = settings.widgetStyle(card);
    final theme = style.forCard(app, card);
    styles[card.name] = {
      'widgetPalette': widgetPaletteFor(
        theme.extension<DesignRoles>()!,
        theme.colorScheme,
      ),
      'radius': style.corners.radius,
      'hidden': style.hidden,
      'illustrated': style.illustrated,
    };
  }
  return styles;
}
