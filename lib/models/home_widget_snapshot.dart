import 'package:flutter/material.dart';

import '../utils/civil_calendar.dart';

/// Reads the seven-day activity bars, tolerating snapshots written before the
/// field existed (and a malformed row) by defaulting the whole run to quiet.
List<double> _nudgeActivityFromJson(Object? raw) {
  final values = <double>[];
  if (raw is List) {
    for (final value in raw) {
      if (values.length == 7) break;
      values.add(value is num ? value.toDouble() : 0);
    }
  }
  while (values.length < 7) {
    values.add(0);
  }
  return List.unmodifiable(values);
}

/// The four weekly spending totals the Overview widget draws as bars.
///
/// Older snapshots predate the field, and a hand-written one may be short, so
/// the run is padded to exactly four quiet weeks rather than left ragged.
List<double> _monthWeeksFromJson(Object? raw) {
  final values = <double>[];
  if (raw is List) {
    for (final value in raw) {
      if (values.length == 4) break;
      values.add(value is num ? value.toDouble() : 0);
    }
  }
  while (values.length < 4) {
    values.add(0);
  }
  return List.unmodifiable(values);
}

/// The Graph widget's day series: one double per entry, tolerating a missing
/// field (an older snapshot) and a malformed row without throwing.
List<double> _daySeriesFromJson(Object? raw) {
  if (raw is! List) return const [];
  return List.unmodifiable([
    for (final value in raw) value is num ? value.toDouble() : 0.0,
  ]);
}

/// The Graph widget's spoken page summaries, tolerating a snapshot written
/// before the field existed by returning an empty list (the Kotlin factory
/// then falls back to the page question alone).
List<String> _graphDescriptionsFromJson(Object? raw) {
  if (raw is! List) return const [];
  return List.unmodifiable([
    for (final value in raw)
      if (value is String) value,
  ]);
}

/// The Graph widget's ranked slices: tolerating an older snapshot by simply
/// drawing no bars, and skipping a row that is not shaped like a slice.
List<HomeWidgetSlice> _graphRankFromJson(Object? raw) {
  if (raw is! List) return const [];
  final slices = <HomeWidgetSlice>[];
  for (final row in raw) {
    if (row is! Map) continue;
    final map = Map<String, dynamic>.from(row);
    final amount = map['amount'];
    final label = map['label'];
    if (amount is! num || label is! String) continue;
    slices.add(
      HomeWidgetSlice(
        label: label,
        amount: amount.toDouble(),
        colour: map['colour'] as String? ?? '',
      ),
    );
    if (slices.length == 4) break;
  }
  return List.unmodifiable(slices);
}

/// Everything the Android home-screen widgets draw, as one plain value.
///
/// The widgets are RemoteViews on the native side, so they cannot read a Flutter
/// provider, resolve a theme, or lay out a chart. The app builds this snapshot,
/// writes it to the widget data store, and the Kotlin providers read the same
/// keys. That is why the JSON shape is documented here and tested: it is the
/// contract between two languages.
///
/// AMOUNTS ARE ALWAYS REAL IN THE SNAPSHOT. [hideAmounts] is a separate flag the
/// native side obeys when it formats a row, so turning privacy on does not
/// destroy the numbers the app still needs when the setting is turned off again.
class HomeWidgetSnapshot {
  const HomeWidgetSnapshot({
    required this.totalBalance,
    required this.monthNet,
    this.monthSavedMinor = 0,
    required this.monthLabel,
    required this.monthSpent,
    required this.monthIncome,
    required this.daysLeft,
    required this.monthWeeks,
    required this.dailyAverage,
    required this.cashTotal,
    required this.onlineTotal,
    required this.unspecifiedTotal,
    required this.transactions,
    required this.donut,
    required this.runningBalance,
    required this.journey,
    required this.checklist,
    required this.theme,
    required this.currencySymbol,
    required this.numberStyle,
    required this.hideAmounts,
    required this.nudgeActivity,
    required this.updatedAt,
    this.alsoTotalBalance = '',
    this.alsoMonthNet = '',
    this.graphRank = const [],
    this.widgetRanks = const {},
    this.widgetPalette,
    this.graphDailyIn = const [],
    this.graphDailyOut = const [],
    this.graphRecentIn = const [],
    this.graphRecentOut = const [],
    this.graphMonthSpent = const [],
    this.graphFilter = 'all',
    this.graphDescriptions = const [],
    this.donutPath,
    this.sparklinePath,
    this.nudgeGraphPath,
    this.nudgeCoinPath,
    this.nudgeStripLargePath,
    this.nudgeWeekSpent = 0,
    this.graphRankSmallPath,
    this.graphDailySmallPath,
    this.graphBalanceSmallPath,
    this.graphHeatmapSmallPath,
    this.graphRankLargePath,
    this.graphDailyLargePath,
    this.graphBalanceLargePath,
    this.graphHeatmapLargePath,
    this.contentHash = '',
    this.nudgeTitle = 'Look at you!',
    this.nudgeBody = 'You logged something today. I noticed.',
    this.nudgeMood = 'good',
    this.nudgeAccent = '',
    this.nudgeLast = '',
    this.nudgeVoice = 'sassy',
    this.nudgeOff = false,
    this.currencySymbolAfter = false,
  });

  /// The running balance across every live record, mine only.
  final double totalBalance;
  final String alsoTotalBalance;

  /// Keep the full ledger net for income and spending comparisons. The
  /// illustrated island follows Overview and accounts for savings as well.
  final double monthNet;
  final int monthSavedMinor;
  double get islandAmount => ((monthNet * 100).round() - monthSavedMinor) / 100;
  String get islandLabel =>
      monthSavedMinor == 0 ? 'Monthly net' : 'After savings';
  final String alsoMonthNet;

  /// The current month's name in the app's locale, e.g. "March". The widget has
  /// no Flutter, so the label is resolved here rather than in Kotlin.
  final String monthLabel;

  /// This calendar month's two directions, mine only. [monthSpent] is the sum of
  /// expenses and [monthIncome] the sum of income; `monthSpent + monthNet`
  /// equals [monthIncome] when no row is neither.
  final double monthSpent;
  final double monthIncome;

  /// The whole days left after today in the current month. The 8th of a 31-day
  /// month is 23, matching the tab's "23 days to go".
  final int daysLeft;

  /// Spending in the four weeks of the current month, oldest first: days 1-7,
  /// 8-14, 15-21 and 22-end. Always four entries; the Overview 4x4 draws them
  /// as bars.
  final List<double> monthWeeks;

  /// This month's spending divided by the days elapsed, for the 4x4 footnote.
  final double dailyAverage;

  /// This month's money split by how it was paid. Unspecified is every row
  /// written before payment methods existed, or skipped since.
  final double cashTotal;
  final double onlineTotal;
  final double unspecifiedTotal;

  /// Newest first, capped at five. Only live rows.
  final List<HomeWidgetTransaction> transactions;

  /// The month's income and expense totals, for the donut.
  final List<HomeWidgetSlice> donut;

  /// Cumulative balance at the end of each of the last 30 days, oldest first.
  final List<double> runningBalance;

  /// The last seven days, oldest first, as activity bars: 1 when the day has
  /// any income or expense, 0 when it was quiet. Binary on purpose — the nudge
  /// card is about whether you showed up, not how much you spent.
  final List<double> nudgeActivity;

  /// The Graph widget's ranked page: at most four category totals for
  /// [graphFilter], largest first, in the same colours the app draws them.
  final List<HomeWidgetSlice> graphRank;

  /// Individual rankings for the interactive widget filters.
  final Map<String, List<HomeWidgetSlice>> widgetRanks;

  /// Widget-specific design roles, including contrast-resolved semantic inks.
  final Map<String, String>? widgetPalette;

  /// The Graph widget's day axis: one entry per day of the current month
  /// (index 0 is the 1st), split into money in and money out. Also the
  /// heatmap's daily spending, kept separate so the three readings of the same
  /// ledger cannot disagree.
  final List<double> graphDailyIn;
  final List<double> graphDailyOut;

  /// The last seven dates, including dates in the preceding month.
  final List<double> graphRecentIn;
  final List<double> graphRecentOut;
  final List<double> graphMonthSpent;

  /// The app's last Transactions filter (`all`, `expenses`, `income`). The 4x2
  /// Graph widget ranks what the app was last looking at; the 4x4 shows each
  /// page's own filter.
  final String graphFilter;

  /// One spoken summary per Graph page, in page order (ranked, daily, balance,
  /// heatmap). The page PNG is the whole card, so this string is what TalkBack
  /// reads instead of "Graph page"; the amounts already honour the privacy
  /// setting when the snapshot was built.
  final List<String> graphDescriptions;

  /// The one active journey, or null when there is none.
  final HomeWidgetJourney? journey;

  /// The active journey's checklist, first five entries.
  final List<HomeWidgetChecklistEntry> checklist;

  final HomeWidgetTheme theme;

  /// The app's bare currency mark, e.g. `Rs. `, `$` or `₹`.
  final String currencySymbol;

  /// Whether [currencySymbol] follows the amount: `1,234.50 $`.
  ///
  /// False for the prefix rupees and true for every suffix currency. Defaults
  /// to false, so a snapshot written before this field existed keeps the prefix
  /// behaviour it was composed for.
  final bool currencySymbolAfter;

  /// The app's [NumberStyle] name, so the native formatter writes the same shape
  /// the app does: `commaDot`, `commaDotNoDecimals`, `spaceDot`, `spaceComma`.
  final String numberStyle;
  final bool hideAmounts;
  final DateTime updatedAt;

  /// Absolute paths to the PNGs the app rendered. Null until the service has
  /// written them.
  final String? donutPath;
  final String? sparklinePath;
  final String? nudgeGraphPath;
  final String? nudgeCoinPath;

  /// The 4x4 Nudge strip, rendered at 300x34 dp with weekday letters. The
  /// 4x2 card keeps the smaller [nudgeGraphPath].
  final String? nudgeStripLargePath;

  /// This week's expenses, Monday 00:00 up to the snapshot's clock. The Nudge
  /// 4x4 "Spent this week" row reads it; older snapshots default to zero.
  final double nudgeWeekSpent;

  /// The Graph widget's four pages, rendered once per placed size. Small is
  /// the 4x2 layout; large is 4x4. Null until the service has written them.
  final String? graphRankSmallPath;
  final String? graphDailySmallPath;
  final String? graphBalanceSmallPath;
  final String? graphHeatmapSmallPath;
  final String? graphRankLargePath;
  final String? graphDailyLargePath;
  final String? graphBalanceLargePath;
  final String? graphHeatmapLargePath;

  /// A hash of the data and theme, excluding the paths. The service regenerates
  /// the PNGs only when this changes.
  final String contentHash;

  /// The playful card's copy. Computed in Dart so the widget is a dumb view.
  final String nudgeTitle;
  final String nudgeBody;

  /// The mood state: good, calm, warn, bad or sleep.
  final String nudgeMood;

  /// `#AARRGGBB` for the mood accent, resolved from a theme role.
  final String nudgeAccent;

  /// "Momo and fruit, Nov 18", or empty when nothing has been logged.
  final String nudgeLast;

  /// The selected voice name: gentle, sassy, dramatic, plain or off.
  final String nudgeVoice;

  /// True when the voice is Off: sleep coin, "Nudges off", no notification.
  final bool nudgeOff;

  HomeWidgetSnapshot withCharts({
    required String? donutPath,
    required String? sparklinePath,
    required String? nudgeGraphPath,
    required String? nudgeCoinPath,
    required String? nudgeStripLargePath,
    required String? graphRankSmallPath,
    required String? graphDailySmallPath,
    required String? graphBalanceSmallPath,
    required String? graphHeatmapSmallPath,
    required String? graphRankLargePath,
    required String? graphDailyLargePath,
    required String? graphBalanceLargePath,
    required String? graphHeatmapLargePath,
    required String contentHash,
  }) {
    return HomeWidgetSnapshot(
      totalBalance: totalBalance,
      alsoTotalBalance: alsoTotalBalance,
      monthNet: monthNet,
      monthSavedMinor: monthSavedMinor,
      alsoMonthNet: alsoMonthNet,
      monthLabel: monthLabel,
      monthSpent: monthSpent,
      monthIncome: monthIncome,
      daysLeft: daysLeft,
      monthWeeks: monthWeeks,
      dailyAverage: dailyAverage,
      cashTotal: cashTotal,
      onlineTotal: onlineTotal,
      unspecifiedTotal: unspecifiedTotal,
      transactions: transactions,
      donut: donut,
      runningBalance: runningBalance,
      nudgeActivity: nudgeActivity,
      journey: journey,
      checklist: checklist,
      theme: theme,
      currencySymbol: currencySymbol,
      currencySymbolAfter: currencySymbolAfter,
      numberStyle: numberStyle,
      hideAmounts: hideAmounts,
      updatedAt: updatedAt,
      graphRank: graphRank,
      widgetRanks: widgetRanks,
      widgetPalette: widgetPalette,
      graphDailyIn: graphDailyIn,
      graphDailyOut: graphDailyOut,
      graphRecentIn: graphRecentIn,
      graphRecentOut: graphRecentOut,
      graphMonthSpent: graphMonthSpent,
      graphFilter: graphFilter,
      graphDescriptions: graphDescriptions,
      donutPath: donutPath,
      sparklinePath: sparklinePath,
      nudgeGraphPath: nudgeGraphPath,
      nudgeCoinPath: nudgeCoinPath,
      nudgeStripLargePath: nudgeStripLargePath,
      nudgeWeekSpent: nudgeWeekSpent,
      graphRankSmallPath: graphRankSmallPath,
      graphDailySmallPath: graphDailySmallPath,
      graphBalanceSmallPath: graphBalanceSmallPath,
      graphHeatmapSmallPath: graphHeatmapSmallPath,
      graphRankLargePath: graphRankLargePath,
      graphDailyLargePath: graphDailyLargePath,
      graphBalanceLargePath: graphBalanceLargePath,
      graphHeatmapLargePath: graphHeatmapLargePath,
      contentHash: contentHash,
      nudgeTitle: nudgeTitle,
      nudgeBody: nudgeBody,
      nudgeMood: nudgeMood,
      nudgeAccent: nudgeAccent,
      nudgeLast: nudgeLast,
      nudgeVoice: nudgeVoice,
      nudgeOff: nudgeOff,
    );
  }

  /// The stable JSON contract with the Kotlin providers.
  Map<String, dynamic> toJson() {
    return {
      // 5 adds the Overview month/week fields and the extra theme roles.
      // 6 adds the Graph widget's four pages and their day series.
      // 7 adds the Nudge week spend/large strip and the theme radius.
      // Readers stay tolerant of 1-6.
      'version': 7,
      'updatedAt': updatedAt.toIso8601String(),
      'hideAmounts': hideAmounts,
      'totalBalance': totalBalance,
      'alsoTotalBalance': alsoTotalBalance,
      'monthNet': monthNet,
      if (monthSavedMinor != 0) 'monthSavedMinor': monthSavedMinor,
      'alsoMonthNet': alsoMonthNet,
      'monthLabel': monthLabel,
      if (CivilCalendar.display == CivilCalendar.bs) ...{
        'monthShort': monthLabel,
        if (transactions.isNotEmpty)
          'lastEntryLabel': CivilCalendar.bs.format(
            transactions.first.date,
            year: false,
          ),
        if (journey != null)
          'journeyDateLabel': CivilCalendar.bs.format(
            journey!.startDate,
            year: false,
          ),
      },
      'monthSpent': monthSpent,
      'monthIncome': monthIncome,
      'daysLeft': daysLeft,
      'monthWeeks': monthWeeks,
      'dailyAverage': dailyAverage,
      'cashTotal': cashTotal,
      'onlineTotal': onlineTotal,
      'unspecifiedTotal': unspecifiedTotal,
      'transactions': [for (final t in transactions) t.toJson()],
      'donut': [for (final slice in donut) slice.toJson()],
      'runningBalance': runningBalance,
      'nudgeActivity': nudgeActivity,
      'graphRank': [for (final slice in graphRank) slice.toJson()],
      'widgetRanks': {
        for (final entry in widgetRanks.entries)
          entry.key: [for (final slice in entry.value) slice.toJson()],
      },
      'widgetPalette': widgetPalette,
      'graphDailyIn': graphDailyIn,
      'graphDailyOut': graphDailyOut,
      'graphRecentIn': graphRecentIn,
      'graphRecentOut': graphRecentOut,
      'graphMonthSpent': graphMonthSpent,
      'graphFilter': graphFilter,
      'graphDescriptions': graphDescriptions,
      'journey': journey?.toJson(),
      'checklist': [for (final item in checklist) item.toJson()],
      'theme': theme.toJson(),
      'currencySymbol': currencySymbol,
      'currencySymbolAfter': currencySymbolAfter,
      'numberStyle': numberStyle,
      'donutPath': donutPath,
      'sparklinePath': sparklinePath,
      'nudgeGraphPath': nudgeGraphPath,
      'nudgeCoinPath': nudgeCoinPath,
      'nudgeStripLargePath': nudgeStripLargePath,
      'nudgeWeekSpent': nudgeWeekSpent,
      'graphRankSmallPath': graphRankSmallPath,
      'graphDailySmallPath': graphDailySmallPath,
      'graphBalanceSmallPath': graphBalanceSmallPath,
      'graphHeatmapSmallPath': graphHeatmapSmallPath,
      'graphRankLargePath': graphRankLargePath,
      'graphDailyLargePath': graphDailyLargePath,
      'graphBalanceLargePath': graphBalanceLargePath,
      'graphHeatmapLargePath': graphHeatmapLargePath,
      'contentHash': contentHash,
      'nudgeTitle': nudgeTitle,
      'nudgeBody': nudgeBody,
      'nudgeMood': nudgeMood,
      'nudgeAccent': nudgeAccent,
      'nudgeLast': nudgeLast,
      'nudgeVoice': nudgeVoice,
      'nudgeOff': nudgeOff,
    };
  }

  factory HomeWidgetSnapshot.fromJson(Map<String, dynamic> json) {
    return HomeWidgetSnapshot(
      totalBalance: (json['totalBalance'] as num).toDouble(),
      alsoTotalBalance: json['alsoTotalBalance'] as String? ?? '',
      monthNet: (json['monthNet'] as num).toDouble(),
      monthSavedMinor: (json['monthSavedMinor'] as num?)?.toInt() ?? 0,
      alsoMonthNet: json['alsoMonthNet'] as String? ?? '',
      monthLabel: json['monthLabel'] as String? ?? '',
      monthSpent: (json['monthSpent'] as num?)?.toDouble() ?? 0,
      monthIncome: (json['monthIncome'] as num?)?.toDouble() ?? 0,
      daysLeft: json['daysLeft'] as int? ?? 0,
      monthWeeks: _monthWeeksFromJson(json['monthWeeks']),
      dailyAverage: (json['dailyAverage'] as num?)?.toDouble() ?? 0,
      cashTotal: (json['cashTotal'] as num).toDouble(),
      onlineTotal: (json['onlineTotal'] as num).toDouble(),
      unspecifiedTotal: (json['unspecifiedTotal'] as num).toDouble(),
      transactions: [
        for (final row in json['transactions'] as List)
          HomeWidgetTransaction.fromJson(Map<String, dynamic>.from(row as Map)),
      ],
      donut: [
        for (final row in json['donut'] as List)
          HomeWidgetSlice.fromJson(Map<String, dynamic>.from(row as Map)),
      ],
      runningBalance: [
        for (final value in json['runningBalance'] as List)
          (value as num).toDouble(),
      ],
      nudgeActivity: _nudgeActivityFromJson(json['nudgeActivity']),
      graphRank: _graphRankFromJson(json['graphRank']),
      widgetRanks: {
        if (json['widgetRanks'] case final Map<String, dynamic> ranks)
          for (final entry in ranks.entries)
            entry.key: _graphRankFromJson(entry.value),
      },
      widgetPalette: (json['widgetPalette'] as Map<String, dynamic>?)
          ?.cast<String, String>(),
      graphDailyIn: _daySeriesFromJson(json['graphDailyIn']),
      graphDailyOut: _daySeriesFromJson(json['graphDailyOut']),
      graphRecentIn: _daySeriesFromJson(json['graphRecentIn']),
      graphRecentOut: _daySeriesFromJson(json['graphRecentOut']),
      graphMonthSpent: _daySeriesFromJson(json['graphMonthSpent']),
      graphFilter: json['graphFilter'] as String? ?? 'all',
      graphDescriptions: _graphDescriptionsFromJson(json['graphDescriptions']),
      journey: json['journey'] == null
          ? null
          : HomeWidgetJourney.fromJson(
              Map<String, dynamic>.from(json['journey'] as Map),
            ),
      checklist: [
        for (final row in json['checklist'] as List)
          HomeWidgetChecklistEntry.fromJson(
            Map<String, dynamic>.from(row as Map),
          ),
      ],
      theme: HomeWidgetTheme.fromJson(
        Map<String, dynamic>.from(json['theme'] as Map),
      ),
      currencySymbol: json['currencySymbol'] as String? ?? 'Rs. ',
      currencySymbolAfter: json['currencySymbolAfter'] as bool? ?? false,
      numberStyle: json['numberStyle'] as String? ?? 'commaDot',
      hideAmounts: json['hideAmounts'] as bool? ?? false,
      updatedAt: DateTime.parse(json['updatedAt'] as String),
      donutPath: json['donutPath'] as String?,
      sparklinePath: json['sparklinePath'] as String?,
      nudgeGraphPath: json['nudgeGraphPath'] as String?,
      nudgeCoinPath: json['nudgeCoinPath'] as String?,
      nudgeStripLargePath: json['nudgeStripLargePath'] as String?,
      nudgeWeekSpent: (json['nudgeWeekSpent'] as num?)?.toDouble() ?? 0,
      graphRankSmallPath: json['graphRankSmallPath'] as String?,
      graphDailySmallPath: json['graphDailySmallPath'] as String?,
      graphBalanceSmallPath: json['graphBalanceSmallPath'] as String?,
      graphHeatmapSmallPath: json['graphHeatmapSmallPath'] as String?,
      graphRankLargePath: json['graphRankLargePath'] as String?,
      graphDailyLargePath: json['graphDailyLargePath'] as String?,
      graphBalanceLargePath: json['graphBalanceLargePath'] as String?,
      graphHeatmapLargePath: json['graphHeatmapLargePath'] as String?,
      contentHash: json['contentHash'] as String? ?? '',
      nudgeTitle: json['nudgeTitle'] as String? ?? 'Look at you!',
      nudgeBody:
          json['nudgeBody'] as String? ??
          'You logged something today. I noticed.',
      nudgeMood: json['nudgeMood'] as String? ?? 'good',
      nudgeAccent: json['nudgeAccent'] as String? ?? '',
      nudgeLast: json['nudgeLast'] as String? ?? '',
      nudgeVoice: json['nudgeVoice'] as String? ?? 'sassy',
      nudgeOff: json['nudgeOff'] as bool? ?? false,
    );
  }
}

class HomeWidgetTransaction {
  const HomeWidgetTransaction({
    required this.description,
    required this.category,
    required this.amount,
    required this.date,
    required this.colour,
    required this.isIncome,
  });

  final String description;
  final String category;
  final double amount;
  final DateTime date;

  /// `#AARRGGBB`, already resolved against the widget background.
  final String colour;
  final bool isIncome;

  Map<String, dynamic> toJson() => {
    'description': description,
    'category': category,
    'amount': amount,
    'date': date.toIso8601String(),
    'colour': colour,
    'isIncome': isIncome,
  };

  factory HomeWidgetTransaction.fromJson(Map<String, dynamic> json) {
    return HomeWidgetTransaction(
      description: json['description'] as String,
      category: json['category'] as String,
      amount: (json['amount'] as num).toDouble(),
      date: DateTime.parse(json['date'] as String),
      colour: json['colour'] as String,
      isIncome: json['isIncome'] as bool,
    );
  }
}

class HomeWidgetSlice {
  const HomeWidgetSlice({
    required this.label,
    required this.amount,
    required this.colour,
  });

  final String label;
  final double amount;
  final String colour;

  Map<String, dynamic> toJson() => {
    'label': label,
    'amount': amount,
    'colour': colour,
  };

  factory HomeWidgetSlice.fromJson(Map<String, dynamic> json) {
    return HomeWidgetSlice(
      label: json['label'] as String,
      amount: (json['amount'] as num).toDouble(),
      colour: json['colour'] as String,
    );
  }
}

class HomeWidgetJourney {
  const HomeWidgetJourney({
    required this.id,
    required this.title,
    required this.origin,
    required this.destination,
    required this.startDate,
    required this.endDate,
    required this.stopCount,
    required this.spend,
    required this.nextStop,
    required this.packed,
    required this.total,
  });

  final String id;
  final String title;

  /// The route's starting stop. The widget draws `from` and `to` from these
  /// two names; [title] alone could not say which end it described.
  final String origin;
  final String destination;
  final DateTime startDate;
  final DateTime? endDate;
  final int stopCount;
  final double spend;

  /// The next unarrived stop, or null when every stop has an arrival.
  final String? nextStop;

  final int packed;
  final int total;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'origin': origin,
    'destination': destination,
    'startDate': startDate.toIso8601String(),
    'endDate': endDate?.toIso8601String(),
    'stopCount': stopCount,
    'spend': spend,
    'nextStop': nextStop,
    'packed': packed,
    'total': total,
  };

  factory HomeWidgetJourney.fromJson(Map<String, dynamic> json) {
    return HomeWidgetJourney(
      id: json['id'] as String,
      title: json['title'] as String,
      // Older snapshots only carried the title/destination; reading the
      // origin as empty keeps them drawable instead of throwing.
      origin: json['origin'] as String? ?? '',
      destination: json['destination'] as String,
      startDate: DateTime.parse(json['startDate'] as String),
      endDate: json['endDate'] == null
          ? null
          : DateTime.parse(json['endDate'] as String),
      stopCount: json['stopCount'] as int,
      spend: (json['spend'] as num).toDouble(),
      nextStop: json['nextStop'] as String?,
      packed: json['packed'] as int,
      total: json['total'] as int,
    );
  }
}

class HomeWidgetChecklistEntry {
  const HomeWidgetChecklistEntry({required this.name, required this.checked});

  final String name;
  final bool checked;

  Map<String, dynamic> toJson() => {'name': name, 'checked': checked};

  factory HomeWidgetChecklistEntry.fromJson(Map<String, dynamic> json) {
    return HomeWidgetChecklistEntry(
      name: json['name'] as String,
      checked: json['checked'] as bool,
    );
  }
}

class HomeWidgetTheme {
  const HomeWidgetTheme({
    required this.background,
    required this.foreground,
    required this.accent,
    this.onAccent = '#FFFFFFFF',
    this.secondary = '',
    this.line = '',
    this.money = '',
    this.trip = '',
    this.surface2 = '',
    this.serif = false,
    this.radius = 22,
  });

  /// `#AARRGGBB` hex strings. The native side parses them with
  /// `Color.parseColor`, which is why they are strings rather than ints: a
  /// signed 32-bit int in JSON is unreadable in a log and easy to get wrong.
  final String background;
  final String foreground;
  final String accent;

  /// The ink that sits on [accent], for the nudge's ink button.
  final String onAccent;

  /// The secondary ink, the hairline and the spending-data accent the Overview
  /// widget reads from the app's role set. Empty means "derive from
  /// [foreground]/[accent]", which keeps an older snapshot readable.
  final String secondary;
  final String line;
  final String money;

  /// The route accent: the Journey widget's departure line, route dots and
  /// pack meter. Empty means "derive from [accent]" for older snapshots.
  final String trip;

  /// The second surface step, for the heatmap's empty cells.
  final String surface2;

  /// True for the palettes whose headlines and figures are set in a serif:
  /// Solitude and Catppuccin. Dot and Gruvbox keep the body face. The native
  /// providers use this to choose a layout variant; RemoteViews cannot change
  /// a TextView's family at runtime.
  final bool serif;

  /// The palette's corner radius in dp: 32 for Dot, 18 for Gruvbox, 22 for the
  /// rest. The native providers swap between the six clip/ring drawables.
  final int radius;

  Map<String, dynamic> toJson() => {
    'background': background,
    'foreground': foreground,
    'accent': accent,
    'onAccent': onAccent,
    'secondary': secondary,
    'line': line,
    'money': money,
    'trip': trip,
    'surface2': surface2,
    'serif': serif,
    'radius': radius,
  };

  factory HomeWidgetTheme.fromJson(Map<String, dynamic> json) {
    return HomeWidgetTheme(
      background: json['background'] as String,
      foreground: json['foreground'] as String,
      accent: json['accent'] as String,
      onAccent: json['onAccent'] as String? ?? '#FFFFFFFF',
      secondary: json['secondary'] as String? ?? '',
      line: json['line'] as String? ?? '',
      money: json['money'] as String? ?? '',
      trip: json['trip'] as String? ?? '',
      surface2: json['surface2'] as String? ?? '',
      serif: json['serif'] as bool? ?? false,
      radius: json['radius'] as int? ?? 22,
    );
  }
}

/// The one place a colour becomes the widget's hex string.
String homeWidgetHex(Color colour) =>
    '#${colour.toARGB32().toRadixString(16).padLeft(8, '0')}';
