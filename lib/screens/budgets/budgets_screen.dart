import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/budget_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/services/app_haptics.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_chart_colors.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/widgets/widgets.dart';
import 'package:daily_companion/widgets/edition.dart';

import '../reviews/reviews_screen.dart';
import 'money_plan_screen.dart';
import 'savings_section.dart';
import '../../utils/civil_calendar.dart';

/// Budgets, in two scopes that never mix: an app-level limit per expense
/// category, and one optional limit per trip.
///
/// Every figure on this screen comes from [TransactionProvider.spendIndex]. The
/// screen holds no totals of its own, so adding an expense moves the bar and
/// nothing has to be recomputed here.
class BudgetsScreen extends StatefulWidget {
  const BudgetsScreen({
    super.key,
    this.initialPeriod = BudgetPeriod.month,
    this.initialAnchor,
  });
  final BudgetPeriod initialPeriod;
  final DateTime? initialAnchor;

  static Future<void> open(BuildContext context, {Uri? reminder}) {
    final period = BudgetPeriod.values
        .where((p) => p.name == reminder?.queryParameters['period'])
        .firstOrNull;
    final date = DateTime.tryParse(reminder?.queryParameters['anchor'] ?? '');
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BudgetsScreen(
          initialPeriod: period ?? BudgetPeriod.month,
          initialAnchor: date != null && CivilCalendar.supported(date)
              ? date
              : null,
        ),
      ),
    );
  }

  static Future<void> editCategoryLimit(
    BuildContext context, {
    required CategoryMeta meta,
    BudgetPeriod period = BudgetPeriod.month,
    DateTime? anchor,
  }) async {
    final budgets = context.read<BudgetProvider>();
    final ledger = context.read<TransactionProvider>();
    final readingDate = anchor ?? DateTime.now();
    final spending = ledger.spendIndex(period: period, anchor: readingDate);
    final current = budgets.limitFor(label: meta.id, period: period);
    final result = await showModalBottomSheet<double?>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _LimitEditor(
        title: meta.name,
        current: current,
        currencySymbol: ledger.currency.symbol,
        spent: isAllCategories(meta.id)
            ? spending.total
            : spending.forCategoryId(meta.id),
        period: period,
        window: period.window(readingDate),
      ),
    );
    if (result == null || !context.mounted) return;
    await budgets.setLimit(
      label: meta.id,
      amount: result < 0 ? null : result,
      period: period,
    );
  }

  @override
  State<BudgetsScreen> createState() => _BudgetsScreenState();
}

/// The ids of the built-in expense categories.
///
/// "Is this the user's own category?" has to have ONE answer in this file. The
/// list and the row's subtitle each decided it separately and disagreed, so a
/// Coffee budget appeared in the picker and then described itself as a stock
/// category.
///
/// NOT a `custom:` prefix test: a name the user happens to match to one the app
/// suggests is stored as `suggested:<name>`, so a prefix check silently treated
/// the user's own category as a built-in one.
Set<String> get _builtInCategoryIds => {
  for (final category in budgetableCategories())
    CategoryRegistry.metaFor(category).id,
};

/// Whether [id] is one of the app's own categories rather than the user's.
bool isBuiltInCategory(String id) => _builtInCategoryIds.contains(id);

/// The pseudo-category for "no category chosen".
///
/// Tinted from the scheme rather than pinned in a [CategoryMeta] literal: this
/// is a row that means "everything", so it wears the app's own neutral ink and
/// follows the palette.
CategoryMeta allCategoriesMeta(ColorScheme scheme) => CategoryMeta(
  id: allCategoriesKey,
  name: 'All categories',
  icon: Icons.pie_chart_outline_rounded,
  color: scheme.onSurfaceVariant,
  popularity: 0,
);

class _BudgetsScreenState extends State<BudgetsScreen> {
  /// The primary control. A limit belongs to a period, so the period decides
  /// which limit you are looking at and which spending it is measured against;
  /// it is not a filter over a list of every category at once.
  late BudgetPeriod _period = widget.initialPeriod;
  final _chosenAnchors = <BudgetPeriod, DateTime>{};

  /// The secondary control, and the ONLY category control on this screen.
  ///
  /// One budget is judged at a time because a limit is a question about one
  /// category — "am I near my food limit" — and nine rows of bars answering nine
  /// questions at once makes the one that matters impossible to find. The earlier
  /// version listed every category with a bar and no way to tell which was the
  /// subject, which is a dashboard, not a budget.
  ///
  /// Whether the trip budgets are open. Closed by default: they are secondary,
  /// and a list of trips above the fold pushes the primary reading off it.
  bool _tripsOpen = false;

  /// The built-in expense categories, in the app's own order.
  List<CategoryMeta> get _builtInMetas => [
    for (final category in budgetableCategories())
      CategoryRegistry.metaFor(category),
  ];

  /// The custom categories worth offering, and where they come from.
  ///
  /// TWO sources, because either alone is wrong:
  ///
  ///  - What has been SPENT in this period, so a category with money in it can
  ///    never be missing from the list. This is the integration the user asked
  ///    for: anything added as a category on an expense appears here.
  ///  - What the user has RECENTLY typed, so a category they use but have not
  ///    spent this period is still reachable. Offered because it was named, not
  ///    because it has a figure, and it will read zero.
  ///
  /// Deduplicated by NAME, not by id — and it has to be. The two sources
  /// disagree about the id for the same category: spending keys it as
  /// `suggested:coffee` because the registry gives a recognised name its own
  /// icon, while the recent-typed list holds the bare name. A set of ids
  /// therefore held BOTH, and the device showed "Coffee" twice in the list —
  /// two entries, two different budgets, one category.
  ///
  /// Sorted by name so the list does not reshuffle as amounts change; a control
  /// that reorders itself under the user's thumb gets tapped by accident.
  List<CategoryMeta> _customMetas(
    BudgetSpendIndex index,
    TransactionProvider transactions,
  ) {
    final byName = <String, String>{};

    // Spending first: a category with money in it is the one that must appear,
    // and its id is the one the figures are already filed under.
    for (final key in index.byCategory.keys) {
      if (isBuiltInCategory(key)) continue;
      final name = CategoryRegistry.metaById(key)?.name;
      if (name == null || name.trim().isEmpty) continue;
      byName.putIfAbsent(name.toLowerCase(), () => key);
    }
    // Then the recent names, only filling gaps.
    for (final category in CategoryRegistry.customCategories) {
      if (category.kind != CategoryKind.expense) continue;
      byName.putIfAbsent(category.name.toLowerCase(), () => category.id);
    }
    for (final raw in transactions.recentCustomCategories) {
      final name = raw.trim();
      if (name.isEmpty || isBuiltInCategory(name)) continue;
      if (byName.containsKey(name.toLowerCase())) continue;
      byName[name.toLowerCase()] = 'custom:${name.toLowerCase()}';
    }

    final metas = <CategoryMeta>[
      for (final id in byName.values) ?CategoryRegistry.metaById(id),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return metas;
  }

  /// Every budgetable category, in the order the spend section draws them.
  ///
  /// The user's own categories are in the list because a category typed into an
  /// expense has to be budgetable, or the money is real and unaccountable. And
  /// [CategoryRegistry.othersLast] is applied to the COMBINED list, so Other is
  /// last overall rather than merely last among the built-ins.
  List<CategoryMeta> _orderedCategories(
    BudgetSpendIndex index,
    TransactionProvider transactions,
  ) => CategoryRegistry.othersLast([
    ..._builtInMetas,
    ..._customMetas(index, transactions),
  ], isOther: (m) => m.id == CategoryRegistry.otherId);

  /// The pseudo-category for "no category chosen".
  ///
  /// Its colour is a warm brown that reads as "unremarkable" against the
  /// original cream page and as a smudge on Gruvbox's grey, Catppuccin's blue and
  /// Solitude's blue-grey — it is a fixed literal in a screen that otherwise
  /// takes everything from the scheme.
  ///
  /// Tinted from the scheme here rather than in the [CategoryMeta] literal,
  /// because `const` is exactly what made it fixed: this is a row that means
  /// "everything", so it wears the app's own neutral ink. The row resolves it
  /// per surface through `AppCategorySurfaces.on`.
  @override
  Widget build(BuildContext context) {
    final transactions = context.watch<TransactionProvider>();
    final journeys = context.watch<JourneyProvider>();
    final currency = context.select<SettingsProvider, String>(
      (s) => s.currency.symbol,
    );
    final theme = Theme.of(context);
    final now = DateTime.now();

    // Day and Week measure NOW — today, and the week containing today — so a
    // budget judged on the 20th must not be fed the 1st. Month and Year follow
    // the month being browsed, not the wall clock: browsing to March should
    // judge March's limit against March's spending. The SAME anchor goes to
    // the index and to the window, so the label, the range line and the total
    // all agree.
    final routeAnchor = _period == widget.initialPeriod
        ? widget.initialAnchor
        : null;
    final anchor =
        _chosenAnchors[_period] ??
        routeAnchor ??
        switch (_period) {
          BudgetPeriod.day || BudgetPeriod.week => now,
          BudgetPeriod.month =>
            transactions.selectedDay ??
                (DateUtils.isSameMonth(transactions.currentMonth, now)
                    ? now
                    : transactions.currentMonth ?? now),
          BudgetPeriod.year => transactions.currentMonth ?? now,
        };
    final index = transactions.spendIndex(period: _period, anchor: anchor);
    final journeyLabels = {
      for (final journey in journeys.journeys) journey.id: journey.title,
    };

    final window = _period.window(anchor);

    final scheme = theme.colorScheme;
    final range = Row(
      children: [
        Expanded(
          child: Text(
            _rangeLabel(window.start, window.end, _period),
            key: const ValueKey('budget-range-label'),
            style: isDaypass
                ? theme.textTheme.titleMedium?.copyWith(color: scheme.onPrimary)
                : theme.textTheme.headlineSmall,
          ),
        ),
        if (_period == BudgetPeriod.month || _period == BudgetPeriod.year) ...[
          IconButton(
            tooltip: 'Previous budget ${_period.name}',
            color: isDaypass ? scheme.onPrimary : null,
            disabledColor: isDaypass
                ? scheme.onPrimary.withValues(alpha: .44)
                : null,
            onPressed: CivilCalendar.supported(shiftDay(window.start, -1))
                ? () {
                    AppHaptics.select();
                    setState(
                      () =>
                          _chosenAnchors[_period] = shiftDay(window.start, -1),
                    );
                  }
                : null,
            icon: const Icon(Icons.chevron_left_rounded),
          ),
          IconButton(
            tooltip: 'Next budget ${_period.name}',
            color: isDaypass ? scheme.onPrimary : null,
            disabledColor: isDaypass
                ? scheme.onPrimary.withValues(alpha: .44)
                : null,
            onPressed: window.end.isAfter(now)
                ? null
                : () {
                    AppHaptics.select();
                    setState(() => _chosenAnchors[_period] = window.end);
                  },
            icon: const Icon(Icons.chevron_right_rounded),
          ),
        ],
      ],
    );

    final periods = PeriodTabs<BudgetPeriod>(
      key: const ValueKey('budget-period-control'),
      values: const [
        BudgetPeriod.day,
        BudgetPeriod.week,
        BudgetPeriod.month,
        BudgetPeriod.year,
      ],
      selected: _period,
      labelOf: (period) => period.shortLabel,
      onChanged: (period) {
        AppHaptics.select();
        setState(() => _period = period);
      },
    );
    final savings = SavingsSection(
      period: _period.toSavingsPeriod,
      anchor: anchor,
      onOpenPots: () => MoneyPlanScreen.open(context, tab: 1),
    );
    final categories = _orderedCategories(index, transactions);
    final all = allCategoriesMeta(scheme);
    final total = _CategoryLine(
      meta: all,
      spent: index.total,
      period: _period,
      anchor: anchor,
      currencySymbol: currency,
      storageKey: BudgetKey.forCategory(all.id, _period).raw,
      isAll: true,
    );
    final spending = _SpendBudgetsSection(
      index: index,
      period: _period,
      anchor: anchor,
      currencySymbol: currency,
      categories: categories,
    );
    final review = _period == BudgetPeriod.month || _period == BudgetPeriod.year
        ? TextButton.icon(
            icon: const Icon(Icons.auto_stories_outlined),
            label: Text(
              _period == BudgetPeriod.year
                  ? 'Year in review'
                  : 'Monthly review',
            ),
            onPressed: () => ReviewsScreen.open(
              context,
              annual: _period == BudgetPeriod.year,
              initialDate: anchor,
              annualCalendar: _period == BudgetPeriod.year
                  ? CivilCalendar.ad
                  : null,
            ),
          )
        : null;
    final trips = Builder(
      builder: (context) {
        final budgets = context.watch<BudgetProvider>();
        final indexes = {transactions.currency: index};
        BudgetSpendIndex tripIndex(String id) {
          final unit = budgets.tripCurrency(id, _period, transactions.currency);
          return indexes.putIfAbsent(
            unit,
            () => transactions.spendIndex(
              period: _period,
              anchor: anchor,
              currency: unit,
            ),
          );
        }

        final anyTripOver = journeys.journeys.any(
          (journey) => BudgetStatus(
            label: journey.title,
            limit: budgets.limitFor(
              scope: journey.id,
              label: journey.id,
              period: _period,
            ),
            spent: tripIndex(journey.id).forJourney(journey.id),
            period: _period,
          ).isOverspent,
        );
        final open = _tripsOpen || anyTripOver;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _DisclosureRow(
              key: const ValueKey('budget-trips-toggle'),
              label: 'Trip budgets (${journeys.journeys.length})',
              open: open,
              onTap: () => setState(() => _tripsOpen = !_tripsOpen),
            ),
            if (open) ...[
              const SizedBox(height: AppSpacing.xs),
              _JourneyBudgets(
                tripIndex: tripIndex,
                period: _period,
                window: window,
                journeyLabels: journeyLabels,
                currencySymbol: currency,
              ),
            ],
          ],
        );
      },
    );
    final plan = TextButton.icon(
      onPressed: () => MoneyPlanScreen.open(context),
      icon: const Icon(Icons.account_balance_wallet_outlined),
      label: const Text('Money plan'),
    );
    final shortcuts = Wrap(spacing: AppSpacing.xs, children: [plan, ?review]);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Budgets'),
        actions: const [AppGearButton()],
      ),
      body: ListView(
        padding: AppSpacing.screenPadding,
        children: [
          if (isDaypass) ...[
            Material(
              color: scheme.primary,
              borderRadius: BorderRadius.circular(20),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    range,
                    Divider(color: scheme.onPrimary.withValues(alpha: .25)),
                    total,
                    if (index.total > 0)
                      _SpendingStrip(index: index, categories: categories),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            periods,
            shortcuts,
            const SizedBox(height: AppSpacing.sm),
            spending,
            const SizedBox(height: AppSpacing.md),
            const Divider(height: 20),
            savings,
            const Divider(height: 26),
            trips,
          ] else ...[
            range,
            periods,
            const SizedBox(height: 14),
            Material(
              color: scheme.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    total,
                    if (index.total > 0) ...[
                      const Divider(height: 20),
                      Text('Share of spending', style: AppType.meta(scheme)),
                      const SizedBox(height: 6),
                      for (final item
                          in (categories
                                  .where((e) => index.forCategoryId(e.id) > 0)
                                  .toList()
                                ..sort(
                                  (a, b) => index
                                      .forCategoryId(b.id)
                                      .compareTo(index.forCategoryId(a.id)),
                                ))
                              .take(3))
                        InkWell(
                          onTap: () => BudgetsScreen.editCategoryLimit(
                            context,
                            meta: item,
                            period: _period,
                            anchor: anchor,
                          ),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 48),
                            child: Row(
                              children: [
                                Expanded(
                                  flex: 4,
                                  child: Text(
                                    item.name,
                                    style: AppType.rowTitle(scheme),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  flex: 5,
                                  child: LinearProgressIndicator(
                                    value:
                                        (index.forCategoryId(item.id) /
                                                index.total)
                                            .clamp(0, 1),
                                    minHeight: 7,
                                    color: scheme.primary,
                                    backgroundColor:
                                        scheme.surfaceContainerHighest,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  '${(100 * index.forCategoryId(item.id) / index.total).round()}%',
                                  style: AppType.label(scheme),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            shortcuts,
            const Divider(height: 28),
            savings,
            const Divider(height: 28),
            spending,
            const Divider(height: 26),
            trips,
          ],
        ],
      ),
    );
  }

  String _rangeLabel(DateTime start, DateTime end, BudgetPeriod period) {
    switch (period) {
      case BudgetPeriod.day:
        return DateUtils.isSameDay(start, DateTime.now())
            ? 'Today'
            : AppFormat.shortDate(start);
      case BudgetPeriod.month:
        return BudgetCalendar.current.monthLabel((start: start, end: end));
      case BudgetPeriod.week:
        final lastDay = shiftDay(end, -1);
        return '${displayDay(start, DateFormat.MMMd(), year: false)} – ${displayDay(lastDay, DateFormat.MMMd(), year: false)}';
      case BudgetPeriod.year:
        final year = DateFormat.y().format(start);
        return CivilCalendar.display == CivilCalendar.bs ? '$year AD' : year;
    }
  }
}

/// The screen's one period, read through the section that needs it.
///
/// Savings has no week of its own, so a Week pick shows the month target — the
/// row itself says "This month", so the reading never claims to be a week.
extension _BudgetPeriodToSavings on BudgetPeriod {
  SavingsPeriod get toSavingsPeriod => switch (this) {
    BudgetPeriod.day => SavingsPeriod.day,
    BudgetPeriod.week => SavingsPeriod.month,
    BudgetPeriod.month => SavingsPeriod.month,
    BudgetPeriod.year => SavingsPeriod.year,
  };
}

/// The spend budgets, as ONE LINE PER CATEGORY.
///
/// The list used to give every category a bar, a caption and its own Set limit
/// button — one and a half screens of controls above the trip section, most of
/// it for categories with no money and no limit. The reading is a leader row
/// now: dot, name, dots, amount. The row itself is the control — tapping it
/// opens the same limit editor the button used to — so the screen has one
/// affordance per fact instead of one per line.
///
/// ORDER: categories with money or a limit come first, because those are the
/// only ones with a reading; the rest collapse under "Other categories (N)".
/// The aggregate leads at all times: the total is the context for every row
/// below it.
class _SpendBudgetsSection extends StatefulWidget {
  const _SpendBudgetsSection({
    required this.index,
    required this.period,
    required this.anchor,
    required this.currencySymbol,
    required this.categories,
  });

  final BudgetSpendIndex index;
  final BudgetPeriod period;
  final DateTime anchor;
  final String currencySymbol;

  /// Every budgetable category, in the registry's order (Other last).
  final List<CategoryMeta> categories;

  @override
  State<_SpendBudgetsSection> createState() => _SpendBudgetsSectionState();
}

class _SpendBudgetsSectionState extends State<_SpendBudgetsSection> {
  /// Closed by default: an unspent, unlimited category is not a reading, it
  /// is a list of everything the user has not done.
  bool _othersOpen = false;

  @override
  Widget build(BuildContext context) {
    final budgets = context.watch<BudgetProvider>();
    final scheme = Theme.of(context).colorScheme;

    bool hasReading(CategoryMeta meta) =>
        widget.index.forCategoryId(meta.id) > 0 ||
        budgets.hasLimit(label: meta.id, period: widget.period);

    final active = [
      for (final meta in widget.categories)
        if (hasReading(meta)) meta,
    ];
    final others = [
      for (final meta in widget.categories)
        if (!hasReading(meta)) meta,
    ];

    String storageKeyOf(CategoryMeta meta) =>
        BudgetKey.forCategory(meta.id, widget.period).raw;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            'Spend budgets',
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        if (active.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
            child: Text(
              'No category activity for this period.',
              style: AppType.meta(scheme),
            ),
          ),
        if (active.isNotEmpty) ...[
          for (final meta in active)
            _CategoryLine(
              meta: meta,
              spent: widget.index.forCategoryId(meta.id),
              period: widget.period,
              anchor: widget.anchor,
              currencySymbol: widget.currencySymbol,
              storageKey: storageKeyOf(meta),
            ),
        ],
        if (others.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xs),
          // THE REST, one disclosure. The count is the fact that says whether
          // opening it is worth a tap; the rows are identical when it is.
          _DisclosureRow(
            key: const ValueKey('budget-other-toggle'),
            label: 'Other categories (${others.length})',
            open: _othersOpen,
            onTap: () => setState(() => _othersOpen = !_othersOpen),
          ),
          if (_othersOpen)
            for (final meta in others)
              _CategoryLine(
                meta: meta,
                spent: widget.index.forCategoryId(meta.id),
                period: widget.period,
                anchor: widget.anchor,
                currencySymbol: widget.currencySymbol,
                storageKey: storageKeyOf(meta),
              ),
        ],
      ],
    );
  }
}

class _SpendingStrip extends StatelessWidget {
  const _SpendingStrip({required this.index, required this.categories});

  final BudgetSpendIndex index;
  final List<CategoryMeta> categories;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final amounts = [
      for (final category in categories)
        if (index.forCategoryId(category.id) > 0)
          (category: category, amount: index.forCategoryId(category.id)),
    ];
    if (amounts.isEmpty) return const SizedBox.shrink();
    amounts.sort((a, b) => b.amount.compareTo(a.amount));
    final biggest = amounts.first;
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            label: 'Spending by category',
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                height: 12,
                child: Row(
                  children: [
                    for (final share in amounts)
                      Expanded(
                        flex: (10000 * share.amount / index.total).ceil(),
                        child: Tooltip(
                          message:
                              '${share.category.name} · ${(100 * share.amount / index.total).round()}%',
                          child: Container(
                            decoration: BoxDecoration(
                              color: share.category.color,
                              border: Border(
                                right: BorderSide(
                                  color: scheme.primary,
                                  width: 1,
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
          ),
          const SizedBox(height: 8),
          Text(
            '${biggest.category.name} · ${(100 * biggest.amount / index.total).round()}% of spending',
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(color: scheme.onPrimary),
          ),
        ],
      ),
    );
  }
}

/// One flat disclosure row: a label, a chevron, no card, no leader dots.
///
/// "Other categories" and "Trip budgets" are the same control. Sharing it
/// means the two disclosures cannot disagree about height, ink or tap target.
class _DisclosureRow extends StatelessWidget {
  const _DisclosureRow({
    super.key,
    required this.label,
    required this.open,
    required this.onTap,
  });

  final String label;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);

    return InkWell(
      borderRadius: AppRadii.controlRadius,
      onTap: () {
        AppHaptics.select();
        onTap();
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: [
            Expanded(child: Text(label, style: AppType.label(scheme))),
            Icon(
              open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
              size: 20,
              color: tokens.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}

/// The bar and the sentence that go under a budget's amount.
///
/// One widget for the category rows and the trip rows, because "how much is
/// left" is the same fact on both. A category prints the short reading
/// ("Rs. 750.00 left", right-aligned under its amount); a trip keeps the longer
/// sentence and the Edit limit button. The colour is the state: primary while
/// there is room, warning from 80%, expense once the limit is passed.
class _BudgetMeter extends StatelessWidget {
  const _BudgetMeter({
    required this.storageKey,
    required this.status,
    required this.currencySymbol,
    this.trailing,
    this.compact = false,
  });

  final String storageKey;
  final BudgetStatus status;
  final String currencySymbol;
  final Widget? trailing;

  /// True for a spend-category row: the caption sits under the amount, with no
  /// second control on the line.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);

    String money(double value) =>
        AppFormat.money(value, symbol: currencySymbol);

    final caption = compact
        ? status.isOverspent
              ? 'Over budget: ${money(status.spent - status.limit!)}'
              : 'Budget left: ${money(status.remaining)}'
        : status.describe(money);

    // Near and over are DIFFERENT states, not two shades of red. The warning
    // tone is the "last fifth" signal; the expense tone is the passed limit.
    final stateInk = status.isOverspent
        ? tokens.expense
        : status.isNearLimit
        ? tokens.warning
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppProgressBar(
          key: ValueKey('budget-bar-$storageKey'),
          value: status.progress,
          minHeight: AppSpacing.xxs,
          color: stateInk ?? tokens.primary,
        ),
        Row(
          children: [
            Expanded(
              child: Text(
                caption,
                key: ValueKey('budget-caption-$storageKey'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: compact ? TextAlign.end : TextAlign.start,
                style: AppType.meta(scheme).copyWith(color: stateInk),
              ),
            ),
            ?trailing,
          ],
        ),
      ],
    );
  }
}

/// One budget, as a single leader line.
///
/// The dot is the category, the name is the subject, the leader is the
/// receipt language, the amount is the reading. A category with no limit and
/// nothing spent has no amount to report — it says "No limit" in the muted
/// tone rather than a zero that reads like a budget of zero.
class _CategoryLine extends StatelessWidget {
  const _CategoryLine({
    required this.meta,
    required this.spent,
    required this.period,
    required this.anchor,
    required this.currencySymbol,
    required this.storageKey,
    this.isAll = false,
  });

  final CategoryMeta meta;
  final double spent;
  final BudgetPeriod period;
  final DateTime anchor;
  final String currencySymbol;
  final String storageKey;

  /// True for the all-categories total, whose spend figure is the one total on
  /// the screen and therefore carries [ValueKey('budget-total-line')].
  final bool isAll;

  @override
  Widget build(BuildContext context) {
    final budgets = context.watch<BudgetProvider>();
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);

    final limit = budgets.limitFor(label: meta.id, period: period);
    final hasLimit = budgets.hasLimit(label: meta.id, period: period);
    final status = BudgetStatus(
      label: meta.name,
      limit: limit,
      spent: spent,
      period: period,
    );

    // Resolved against the `flat` tier: the row is on the page, not a card.
    final colour = AppCategorySurfaces.on(
      meta,
      scheme,
      tier: AppSurfaceTier.flat,
    );

    // The aggregate always prints its total: it is the period's reading, not a
    // category that may have neither a limit nor money. "No limit" belongs to
    // a category whose row would otherwise print a zero.
    final showNoLimit = !isAll && !hasLimit && spent == 0;

    if (isAll && isDaypass) {
      final theme = Theme.of(context);
      final foreground = scheme.onPrimary;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            key: ValueKey(
              hasLimit ? 'budget-tune-$storageKey' : 'budget-edit-$storageKey',
            ),
            borderRadius: BorderRadius.circular(8),
            onTap: () {
              AppHaptics.tap();
              BudgetsScreen.editCategoryLimit(
                context,
                meta: meta,
                period: period,
                anchor: anchor,
              );
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'All categories',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: foreground,
                          ),
                        ),
                        Text(
                          AppFormat.money(spent, symbol: currencySymbol),
                          key: const ValueKey('budget-total-line'),
                          style: theme.textTheme.headlineMedium?.copyWith(
                            color: foreground,
                            fontFeatures: AppType.tabularFigures,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.tune_rounded, color: foreground),
                ],
              ),
            ),
          ),
          if (hasLimit)
            Material(
              color: scheme.surface,
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: _BudgetMeter(
                  storageKey: storageKey,
                  status: status,
                  currencySymbol: currencySymbol,
                  compact: true,
                ),
              ),
            ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LeaderRow(
          key: ValueKey(
            hasLimit ? 'budget-tune-$storageKey' : 'budget-edit-$storageKey',
          ),
          // Flush with the page's own 16dp content edge: the disclosure rows
          // above and below carry their chevrons at that edge, and amounts
          // sitting 16dp further in made the section look ragged on the right.
          horizontalPadding: 0,
          onTap: () => BudgetsScreen.editCategoryLimit(
            context,
            meta: meta,
            period: period,
            anchor: anchor,
          ),
          // Centred on the label's reading line. The Row baseline-aligns the
          // text and top-aligns a mark with no baseline of its own, so the dot
          // needs the half-line offset stated here; it scales with the text so
          // a 1.3x label keeps the dot on its line.
          leading: Padding(
            padding: EdgeInsets.only(
              top: MediaQuery.textScalerOf(context).scale(6.5),
            ),
            child: Container(
              key: ValueKey('budget-dot-$storageKey'),
              width: 10,
              height: 10,
              decoration: BoxDecoration(color: colour, shape: BoxShape.circle),
            ),
          ),
          label: isAll && MediaQuery.textScalerOf(context).scale(16) >= 20
              ? 'Total'
              : meta.name,
          valueWidget: showNoLimit
              ? Text(
                  'No limit',
                  key: ValueKey('budget-nolimit-$storageKey'),
                  style: AppType.meta(scheme)
                      .copyWith(color: tokens.textSecondary),
                )
              : Text(
                  AppFormat.money(spent, symbol: currencySymbol),
                  key: isAll
                      ? const ValueKey('budget-total-line')
                      : ValueKey('budget-spent-$storageKey'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.rowTitle(scheme).copyWith(
                    fontFeatures: AppType.tabularFigures,
                    fontSize: isAll ? 17 : null,
                    color: status.isOverspent ? tokens.expense : null,
                  ),
                ),
        ),
        // A limit is the only thing a bar can be a percentage OF, so a row
        // without one stays exactly as it was: one line, no empty track, no
        // implied budget of zero. The meter is the same widget the trip row
        // uses, so "left", "near" and "over" cannot mean two things on one
        // screen.
        if (hasLimit)
          _BudgetMeter(
            storageKey: storageKey,
            status: status,
            currencySymbol: currencySymbol,
            compact: true,
          ),
      ],
    );
  }
}

/// One limit per journey, over the trip's whole cost.
///
/// A separate pool from the category budgets: the trip's expenses are counted
/// here whatever the category, and nowhere against a category limit — except
/// the ones I paid, which are my spending and do count there. Both facts are
/// true at once and the two rows showing them is what makes that visible.
class _JourneyBudgets extends StatelessWidget {
  const _JourneyBudgets({
    required this.tripIndex,
    required this.period,
    required this.window,
    required this.journeyLabels,
    required this.currencySymbol,
  });

  final BudgetSpendIndex Function(String id) tripIndex;
  final BudgetPeriod period;
  final DateWindow window;
  final Map<String, String> journeyLabels;
  final String currencySymbol;

  @override
  Widget build(BuildContext context) {
    final budgets = context.watch<BudgetProvider>();
    final journeys = context.watch<JourneyProvider>();

    if (journeys.journeys.isEmpty) {
      return Text(
        'No trips yet. A trip gets its own limit here, over its whole cost.',
        style: AppType.meta(Theme.of(context).colorScheme),
      );
    }

    return Column(
      children: [
        for (final journey in journeys.journeys)
          _BudgetRow(
            storageKey: BudgetKey.forJourney(journey.id, period).raw,
            colour: Theme.of(context).colorScheme.primary,
            title: journey.title,
            limit: budgets.limitFor(
              scope: journey.id,
              label: journey.id,
              period: period,
            ),
            hasLimit: budgets.hasLimit(
              scope: journey.id,
              label: journey.id,
              period: period,
            ),
            spent: tripIndex(journey.id).forJourney(journey.id),
            period: period,
            window: window,
            currencySymbol: budgets
                .tripCurrency(
                  journey.id,
                  period,
                  CurrencyX.fromSymbol(currencySymbol) ?? Currency.rs,
                )
                .symbol,
            onChanged: (amount) async {
              await budgets.setLimit(
                scope: journey.id,
                label: journey.id,
                currency: CurrencyX.fromSymbol(currencySymbol),
                amount: amount,
                period: period,
              );
              // The reminder host reads the updated limit and current ledger
              // together, including category and journey thresholds.
            },
          ),
      ],
    );
  }
}

/// One budget: its limit, the bar, the sentence, and the control that sets it.
class _BudgetRow extends StatelessWidget {
  const _BudgetRow({
    required this.storageKey,
    required this.colour,
    required this.title,
    required this.limit,
    required this.hasLimit,
    required this.spent,
    required this.period,
    required this.window,
    required this.currencySymbol,
    required this.onChanged,
  });

  final String storageKey;
  final Color colour;
  final String title;
  final double? limit;
  final bool hasLimit;
  final double spent;
  final BudgetPeriod period;
  final DateWindow window;
  final String currencySymbol;
  final ValueChanged<double?> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final status = BudgetStatus(
      label: title,
      limit: limit,
      spent: spent,
      period: period,
    );

    final tokens = AppTokens.of(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xxs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LeaderRow(
            horizontalPadding: 0,
            leading: Padding(
              padding: EdgeInsets.only(
                top: MediaQuery.textScalerOf(context).scale(6.5),
              ),
              child: Container(
                key: ValueKey('budget-dot-$storageKey'),
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: colour,
                  shape: BoxShape.circle,
                ),
              ),
            ),
            label: title,
            valueWidget: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                // FLEXIBLE, not intrinsic: amount and percentage share one
                // fixed right-hand column, and at 360dp the pair used to run
                // 20px past the row once every category had a row. The amount
                // is the figure that must stay whole as long as it can; it
                // ellipsises only at true exhaustion.
                Flexible(
                  child: Text(
                    AppFormat.money(spent, symbol: currencySymbol),
                    key: ValueKey('budget-spent-$storageKey'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.rowTitle(scheme).copyWith(
                      fontFeatures: AppType.tabularFigures,
                      color: status.isOverspent ? tokens.expense : null,
                    ),
                  ),
                ),
                if (hasLimit) ...[
                  const SizedBox(width: AppSpacing.xs),
                  Text(
                    '${percentOf(spent, limit!)}%',
                    key: ValueKey('budget-percent-$storageKey'),
                    style: AppType.rowTitle(scheme).copyWith(
                      color: status.isOverspent
                          ? scheme.error
                          : tokens.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          // The bar is only meaningful against a limit. With no limit there is
          // nothing to be a percentage OF, so showing an empty track would
          // imply a zero budget rather than an absent one. The limit case is
          // the same meter a spend category draws, so the two sections cannot
          // disagree about where "near" becomes "over".
          if (hasLimit)
            _BudgetMeter(
              storageKey: storageKey,
              status: status,
              currencySymbol: currencySymbol,
              trailing: AppButton.tertiary(
                key: ValueKey('budget-tune-$storageKey'),
                label: 'Edit limit',
                onPressed: () => _editLimit(context),
              ),
            )
          else
            Row(
              children: [
                Expanded(
                  child: Text(
                    'No limit set',
                    key: ValueKey('budget-caption-$storageKey'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.meta(scheme),
                  ),
                ),
                // The absence of a limit is an ACTION, not a label: "No
                // limit" told the reader what they did not have.
                AppButton.tertiary(
                  key: ValueKey('budget-edit-$storageKey'),
                  label: 'Set limit',
                  onPressed: () => _editLimit(context),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Future<void> _editLimit(BuildContext context) async {
    final result = await showModalBottomSheet<double?>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _LimitEditor(
        title: title,
        current: limit,
        currencySymbol: currencySymbol,
        spent: spent,
        period: period,
        window: window,
      ),
    );
    if (result == null) return;
    if (result < 0) {
      // -1 is the editor's "clear" escape, which cannot be a real limit: limits
      // are positive by definition and a negative one would make a progress bar
      // read as overspent before a rupee was spent.
      onChanged(null);
      return;
    }
    onChanged(result);
  }
}

/// Sets or clears one limit.
class _LimitEditor extends StatefulWidget {
  const _LimitEditor({
    required this.title,
    required this.current,
    required this.currencySymbol,
    required this.spent,
    required this.period,
    required this.window,
  });

  final String title;
  final double? current;
  final String currencySymbol;
  final double spent;

  final BudgetPeriod period;
  final DateWindow window;

  @override
  State<_LimitEditor> createState() => _LimitEditorState();
}

class _LimitEditorState extends State<_LimitEditor> {
  late final TextEditingController _controller = TextEditingController(
    text: switch (widget.current) {
      0 => '',
      final value? when value == value.roundToDouble() => value.toStringAsFixed(
        0,
      ),
      final value? => value.toStringAsFixed(2),
      null => '',
    },
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final recurring = switch (widget.period) {
      BudgetPeriod.day => 'Daily',
      BudgetPeriod.week => 'Weekly',
      BudgetPeriod.month => 'Monthly',
      BudgetPeriod.year => 'Yearly',
    };
    final start = CivilCalendar.display.format(widget.window.start);
    final last = CivilCalendar.display.format(shiftDay(widget.window.end, -1));
    final interval =
        CivilCalendar.display == CivilCalendar.bs &&
            widget.window == BudgetCalendar.current.window(widget.window.start)
        ? BudgetCalendar.current.monthLabel(widget.window)
        : start == last
        ? start
        : '$start – $last';
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$recurring limit for ${widget.title}',
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: AppSpacing.xxs),
              Text(
                'Spent ${AppFormat.money(widget.spent, symbol: widget.currencySymbol)} · '
                '$interval',
                key: const ValueKey('limit-editor-spent'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Applies every ${widget.period.name}.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                key: const ValueKey('limit-editor-field'),
                controller: _controller,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
                ],
                decoration: InputDecoration(
                  labelText: 'Limit',
                  hintText: 'No limit',
                  prefixText: widget.currencySymbol,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  if (widget.current != null)
                    Expanded(
                      child: TextButton(
                        key: const ValueKey('limit-editor-clear'),
                        onPressed: () => Navigator.pop(context, -1.0),
                        child: const Text('Clear'),
                      ),
                    ),
                  if (widget.current != null)
                    const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: FilledButton(
                      key: const ValueKey('limit-editor-save'),
                      onPressed: () {
                        final parsed = double.tryParse(_controller.text.trim());
                        Navigator.pop(context, parsed);
                      },
                      child: const Text('Save'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
