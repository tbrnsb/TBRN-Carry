import 'package:daily_companion/widgets/tab_add_button.dart';

import 'dart:async';

import 'package:daily_companion/screens/budgets/money_plan_screen.dart';
import 'package:daily_companion/utils/civil_calendar.dart';
import 'package:clock/clock.dart';

import '../providers/schedule_provider.dart';
import '../models/schedule.dart';

import 'overview/overview_today.dart';
import 'overview/fieldbook_cover.dart';
import 'overview/festival_art.dart';
import 'overview/occasion.dart';
import '../models/island.dart';
import '../services/festival_updates.dart';
import 'settings/festival_settings.dart';
import 'schedules_screen.dart';
import 'reviews/reviews_screen.dart';
import 'checklists/checklist_detail_screen.dart';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/budget_provider.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/budgets/budgets_screen.dart';
import 'package:daily_companion/screens/calendar_screen.dart';
import 'package:daily_companion/screens/journeys/add_journey_screen.dart';
import 'package:daily_companion/screens/journeys/heading_home_sheet.dart';
import 'package:daily_companion/screens/journeys/journey_detail_screen.dart';

import 'package:daily_companion/screens/transactions/expense_detail_screen.dart';
import 'package:daily_companion/screens/transactions/income_detail_screen.dart';
import 'package:daily_companion/services/app_haptics.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/design_roles.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/widgets/widgets.dart';

/// The home tab brings today's actions, journeys, and the ledger together.
class OverviewScreen extends StatefulWidget {
  const OverviewScreen({
    super.key,
    required this.onOpenTab,
    required this.onAddTransaction,
    this.onAddExpense,
  });

  /// 0 money, 1 trips, 3 pack, 4 places.
  final ValueChanged<int> onOpenTab;

  /// Opens the transaction chooser through the Transactions screen, which owns
  /// the sheet. The ledger here shows both directions, so it asks which.
  final VoidCallback onAddTransaction;
  final VoidCallback? onAddExpense;

  @override
  State<OverviewScreen> createState() => _OverviewScreenState();
}

class _OverviewScreenState extends State<OverviewScreen>
    with WidgetsBindingObserver {
  final _day = ValueNotifier(dayOnly(clock.now().toLocal()));
  Timer? _midnight;
  Timer? _sceneTimer;
  DateTime? _nextSceneRefresh;

  Future<void> _chooseIsland(
    SettingsProvider settings,
    List<Object> options,
    DateTime now,
  ) async {
    final scheme = settings.islandScheme(Theme.of(context).colorScheme);
    final index = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: ListView.builder(
          shrinkWrap: true,
          itemCount: options.length + 2,
          itemBuilder: (_, i) {
            if (i == 0) {
              return Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Today’s island',
                      style: Theme.of(ctx).textTheme.headlineSmall,
                    ),
                    const Text(
                      'Pick a scene for Overview and the At a glance widget. You’ll see it until midnight or the event ends.',
                    ),
                  ],
                ),
              );
            }
            if (i > options.length) {
              return TextButton(
                onPressed: () => Navigator.pop(ctx, -1),
                child: const Text('Use automatic order'),
              );
            }
            final item = options[i - 1];
            final scene = item is IslandSchedule ? item.on(now) : null;
            final event = item is Occasion ? item : null;
            final second = event != null && settings.artB(event, now);
            final sky = FieldbookCover.paper(scheme, event, second, scene);
            return ListTile(
              leading: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: ColoredBox(
                  color: sky,
                  child: CustomPaint(
                    size: const Size(84, 32),
                    painter: scene != null
                        ? IslandPainter(scene, scheme)
                        : stillArt(event!, second, sky, scheme.primary),
                  ),
                ),
              ),
              title: Text(
                item is IslandSchedule ? item.file.name : event!.label,
              ),
              subtitle: Text(
                item is IslandSchedule
                    ? item.timing?.currentHours(now) ??
                          item.calendar.format(item.start)
                    : 'Celebration',
              ),
              selected: i == 1,
              trailing: i == 1 ? const Icon(Icons.check_rounded) : null,
              onTap: () => Navigator.pop(ctx, i - 1),
            );
          },
        ),
      ),
    );
    if (mounted && index != null) {
      await settings.chooseIsland(now, index < 0 ? null : options[index]);
    }
  }

  void _watchScene(SettingsProvider settings, DateTime now) {
    // The classic cutout needs no hourly refresh. Still honour custom start
    // and end times on top of it, and leave midnight to _watchDay.
    DateTime? next;
    if (settings.backdrop != 'mountains' && now.hour < 23) {
      next = DateTime(now.year, now.month, now.day, now.hour + 1);
    }
    for (final start in settings.sceneChanges(now)) {
      final at = DateTime(
        now.year,
        now.month,
        now.day,
        start ~/ 60,
        start % 60,
      );
      if (!at.isAfter(now)) continue;
      if (next == null || at.isBefore(next)) next = at;
      break;
    }
    if (next == _nextSceneRefresh && (_sceneTimer?.isActive ?? false)) {
      return;
    }
    _sceneTimer?.cancel();
    _nextSceneRefresh = next;
    _sceneTimer = next == null
        ? null
        : Timer(next.difference(now), () {
            if (mounted) setState(() {});
          });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _watchDay();
  }

  void _watchDay() {
    _midnight?.cancel();
    final now = clock.now().toLocal();
    final today = dayOnly(now);
    if (today != _day.value) {
      unawaited(context.read<FestivalUpdates?>()?.refresh());
      _day.value = today;
      setState(() {});
    }
    _midnight = Timer(shiftDay(today, 1).difference(now), _watchDay);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _sceneTimer?.cancel();
      _watchDay();
      setState(() {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _midnight?.cancel();
    _sceneTimer?.cancel();
    _day.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final transactions = context
        .select<TransactionProvider, (TransactionProvider, int)>(
          (p) => (p, p.dataRevision),
        )
        .$1;
    final journeys = context.watch<JourneyProvider>();
    final settings = context.watch<SettingsProvider>();
    final checklists = _optional<ChecklistProvider>(context);

    final now = clock.now().toLocal();
    final live = transactions.allLiveMyLedgerTransactions();
    final plan = transactions.money(at: now, unit: settings.currency);
    final payments =
        context
            .watch<ScheduleProvider?>()
            ?.between(null, shiftDay(plan.window.end, -1))
            .where((item) => !item.handled)
            .toList() ??
        const <Occurrence>[];
    final monthTotals = transactions.periodTotalsByCurrencyForMonth(now);
    final primary = monthTotals[settings.currency];
    final monthExpenses = primary?.expenses ?? 0;
    final saved = plan.plan.savedDuring(
      CivilCalendar.display.window(now),
      live,
      transactions.currency,
    );

    final trips = journeys.journeys;
    final providerActive = journeys.activeJourney;
    final running = providerActive?.status == JourneyStatus.active
        ? providerActive
        : trips
              .where((trip) => trip.status == JourneyStatus.active)
              .firstOrNull;
    final future =
        trips.where((trip) => trip.status == JourneyStatus.upcoming).toList()
          ..sort((a, b) => a.startTime.compareTo(b.startTime));
    final upcoming = future.firstOrNull;
    final recent = <Transaction>[];
    for (final t in live) {
      if (recent.length == 3 && !t.date.isAfter(recent.last.date)) continue;
      final i = recent.indexWhere((row) => t.date.isAfter(row.date));
      recent.insert(i < 0 ? recent.length : i, t);
      if (recent.length > 3) recent.removeLast();
    }
    // Give the first entry a visible name when both floating actions fit.
    final nameAddAction =
        recent.isEmpty &&
        MediaQuery.sizeOf(context).width >= 360 &&
        MediaQuery.textScalerOf(context).scale(14) <= 15.5;
    void addEntry() {
      AppHaptics.tap();
      widget.onAddTransaction();
    }

    final currency = settings.currency.symbol;
    final budgetLimit = _optional<BudgetProvider>(context)
        ?.limitFor(label: allCategoriesKey);

    final budgetSpent = budgetLimit == null
        ? 0.0
        : transactions.spendIndex(anchor: now).total;
    void openCalendar() =>
        CalendarScreen.open(context, onOpenLedger: () => widget.onOpenTab(0));
    final updated = context.watch<FestivalUpdates?>()?.onDay(now);
    final options = settings.scenesFor(now, [
      for (final payment in payments)
        if (DateUtils.isSameDay(payment.due, now)) payment.schedule.name,
    ], updates: updated?.keys);
    final active = options.firstOrNull;
    final activeEvent = active is Occasion ? active : null;
    final personal = active is IslandSchedule ? active : null;
    _watchScene(settings, now);
    final monthCard = OverviewMonthCard(
      scenery: settings.landscapeOn(now),
      today: now,
      income: primary?.income ?? 0,
      expenses: monthExpenses,
      net: ((primary?.balance ?? 0) * 100 - saved).round() / 100,
      afterSavings: saved != 0,
      also: AppFormat.alsoCurrencyBalances(
        {
          for (final entry in monthTotals.entries)
            entry.key: entry.value.balance,
        },
        settings.currency,
        style: settings.numberStyle,
      ),
      currency: currency,
      checkIn: DailyCheckInButton(now: now, day: _day),
      occasion: activeEvent,
      scene: personal?.on(now),
      sceneName: personal?.file.name,
      second: activeEvent != null && settings.artB(activeEvent, now),
      next: options.length < 2
          ? null
          : () => _chooseIsland(settings, options, now),
      onCalendar: openCalendar,
    );

    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 72,
        title: AppType.tabTitle(context, 'Overview'),
        actions: [
          IconButton(
            key: const ValueKey('overview-calendar'),
            tooltip: 'Calendar',
            icon: const Icon(Icons.calendar_month_outlined),
            onPressed: openCalendar,
          ),
          const AppSearchButton(),
          const AppGearButton(),
        ],
      ),
      // Measure both actions at the current text size. The list scrolls
      // above them, so a recent payee or amount never hides behind a button.
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Row(
            children: [
              Expanded(
                child: Align(
                  heightFactor: 1,
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    key: ValueKey(
                      running == null
                          ? 'start-journey'
                          : 'overview-open-running',
                    ),
                    onPressed: running == null
                        ? () => _startJourney(context)
                        : () => _openJourney(context, running),
                    icon: Icon(
                      running == null
                          ? Icons.near_me_rounded
                          : Icons.route_rounded,
                    ),
                    label: Text(
                      running == null ? 'Start a journey' : 'Open journey',
                    ),
                    style: FilledButton.styleFrom(
                      elevation: 3,
                      minimumSize: const Size(0, 50),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              if (nameAddAction)
                FilledButton.icon(
                  key: const ValueKey('overview-add'),
                  onPressed: addEntry,
                  icon: const AddMark(Icons.receipt_long_outlined),
                  style: FilledButton.styleFrom(
                    elevation: 3,
                    minimumSize: const Size(0, 50),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                  ),
                  label: const Text('Add entry'),
                )
              else
                FloatingActionButton(
                  heroTag: 'overview-add',
                  key: const ValueKey('overview-add'),
                  tooltip: 'Add transaction',
                  shape: const StadiumBorder(),
                  onPressed: addEntry,
                  child: const AddMark(Icons.receipt_long_outlined),
                ),
            ],
          ),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Theme(
              data: theme.copyWith(
                colorScheme: settings.islandScheme(theme.colorScheme),
              ),
              child: monthCard,
            ),
            if (updated?[activeEvent] case final source?)
              Align(
                alignment: Alignment.centerRight,
                child: FestivalCredit(source),
              ),
            const SizedBox(height: 8),
            if (running != null)
              ActiveJourneyCard(
                overview: true,
                journey: running,
                spent: transactions.tripSpendForJourney(running.id),
                currencySymbol: currency,
                packLabel: _packLabelFor(checklists, running.id),
                onOpen: () => _openJourney(context, running),
                onHeadingHome: () => HeadingHomeSheet.show(context, running),
                onComplete: () =>
                    context.read<JourneyProvider>().completeJourney(running.id),
              )
            else if (upcoming != null)
              _UpcomingJourneyCard(
                journey: upcoming,
                onOpen: () => _openJourney(context, upcoming),
              ),
            if (running != null || upcoming != null)
              const SizedBox(height: AppSpacing.md),
            OverviewToday(
              now: now,
              transactionCount: transactions.isInitialized
                  ? live
                        .where(
                          (entry) =>
                              DateUtils.isSameDay(entry.date.toLocal(), now),
                        )
                        .length
                  : null,
              payments: payments,
              checklists: checklists?.checklists ?? const [],
              runningJourney: running,
              upcomingJourney: upcoming,
              onOpenToday: () => CalendarScreen.open(
                context,
                onOpenLedger: () => widget.onOpenTab(0),
              ),
              onOpenJourney: (trip) => _openJourney(context, trip),
              onOpenPack: (pack) => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => ChecklistDetailScreen(checklist: pack),
                ),
              ),
              onOpenPayment: (item) =>
                  SchedulesScreen.open(context, focusKey: item.key),
            ),
            const SizedBox(height: AppSpacing.xs),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final action in [
                  (
                    'budgets',
                    Icons.savings_outlined,
                    budgetLimit == null
                        ? 'Budgets & savings'
                        : budgetSpent > budgetLimit
                        ? 'Over budget · ${AppFormat.money(budgetSpent - budgetLimit, symbol: currency)}'
                        : 'Budget left · ${AppFormat.money(budgetLimit - budgetSpent, symbol: currency)}',
                    () => BudgetsScreen.open(context),
                  ),
                  (
                    'plan',
                    Icons.account_balance_wallet_outlined,
                    'Money plan',
                    () => MoneyPlanScreen.open(context),
                  ),
                  (
                    'reviews',
                    Icons.auto_stories_outlined,
                    'Review',
                    () => ReviewsScreen.open(context),
                  ),
                ])
                  Expanded(
                    child: TextButton(
                      key: ValueKey('overview-${action.$1}'),
                      style: TextButton.styleFrom(
                        alignment: Alignment.topCenter,
                        minimumSize: const Size(0, 56),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 2,
                          vertical: 8,
                        ),
                      ),
                      onPressed: action.$4,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(action.$2, size: 20),
                          const SizedBox(height: 5),
                          Text(
                            action.$3,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: theme.colorScheme.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            if (plan.plan.showDaily) DailySpendingRow(snapshot: plan, now: now),
            if (recent.isNotEmpty) ...[
              const SizedBox(height: 4),
              _RecentHeader(onSeeAll: () => widget.onOpenTab(0)),
              for (final transaction in recent)
                _RecentRow(transaction: transaction, currency: currency),
            ],
          ],
        ),
      ),
    );
  }

  void _openJourney(BuildContext context, Journey journey) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => JourneyDetailScreen(journey: journey),
      ),
    );
  }

  Future<void> _startJourney(BuildContext context) async {
    final journey = await Navigator.of(context).push<Journey>(
      MaterialPageRoute<Journey>(builder: (_) => const AddJourneyScreen()),
    );
    if (context.mounted && journey?.status == JourneyStatus.active) {
      _openJourney(context, journey!);
    }
  }

  /// A provider the screen can work without.
  ///
  /// Overview's tests (and a bare harness) do not always supply a checklist
  /// provider; the card then simply has no pack line, the same state as a trip
  /// with no linked pack.
  T? _optional<T>(BuildContext context) {
    try {
      return context.watch<T>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  /// "Pack 4/9" when the trip has a pack with at least one item, else null.
  String? _packLabelFor(ChecklistProvider? checklists, String journeyId) {
    final progress = checklists?.packProgressFor(journeyId);
    if (progress == null || progress.total == 0) return null;
    return 'Pack ${progress.packed}/${progress.total}';
  }
}

/// A planned trip, not a running one: the same slot, stating only what is
/// true — the route and when it starts.
class _UpcomingJourneyCard extends StatelessWidget {
  const _UpcomingJourneyCard({required this.journey, required this.onOpen});

  final Journey journey;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return ListTile(
      key: const ValueKey('open-journey'),
      contentPadding: EdgeInsets.zero,
      leading: Icon(Icons.departure_board_outlined, color: scheme.primary),
      title: Text(journey.title, style: AppType.rowTitle(scheme)),
      subtitle: Text(
        'Starts ${displayDay(journey.startTime, DateFormat('MMM d, h:mm a'), year: false, time: 'h:mm a')}',
        style: AppType.meta(scheme),
      ),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: onOpen,
    );
  }
}

/// The Recent header: a quiet label and the ledger's door on the right.
///
/// Both sit on ONE line — the PDF's wrapped "See all" is an export glitch —
/// and the action keeps a full 48dp row to tap even though its visual is a
/// short word.
class _RecentHeader extends StatelessWidget {
  const _RecentHeader({required this.onSeeAll});

  final VoidCallback onSeeAll;

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);

    return SizedBox(
      height: 48,
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Recent',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Bricolage',
                fontSize: 13,
                fontWeight: FontWeight.w500,
                fontVariations: const [FontVariation('wght', 500)],
                color: roles.sub,
              ),
            ),
          ),
          InkWell(
            key: const ValueKey('see-all'),
            onTap: onSeeAll,
            borderRadius: BorderRadius.circular(12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
              child: Align(
                alignment: Alignment.centerRight,
                child: Text(
                  'See all',
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Bricolage',
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    fontVariations: const [FontVariation('wght', 500)],
                    color: roles.data,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The month as ONE flat card: the net figure, the two directions, and the
/// calendar's door.
///
/// Spent and Income explain the net figure.
class OverviewMonthCard extends StatelessWidget {
  const OverviewMonthCard({
    super.key,
    required this.today,
    required this.income,
    required this.expenses,
    required this.net,
    this.afterSavings = false,
    required this.also,
    required this.currency,
    required this.onCalendar,
    required this.checkIn,
    required this.occasion,
    this.second = false,
    this.hideMoney = false,
    this.preview = false,
    this.scene,
    this.scenery = 'mountains',
    this.sceneName,
    this.next,
  });

  final DateTime today;
  final double income;
  final double expenses;
  final double net;
  final bool afterSavings;
  final String also;
  final String currency;
  final VoidCallback onCalendar;
  final Widget checkIn;
  final Occasion? occasion;
  final bool second, preview, hideMoney;
  final IslandScene? scene;
  final String scenery;
  final String? sceneName;
  final VoidCallback? next;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = FieldbookCover.lettering(scheme, occasion, second, scene);
    final footerInk = FieldbookCover.footerInk(context, scene);
    Widget metric(String key, String label, double amount, IconData icon) =>
        Column(
          key: ValueKey(key),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: footerInk, size: 16),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    label,
                    style: AppType.label(scheme).copyWith(color: footerInk),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 3),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: AmountText(
                amount,
                role: AmountRole.metric,
                color: footerInk,
                symbol: currency,
              ),
            ),
          ],
        );
    final spent = metric(
      'overview-month-spent',
      'Spent',
      expenses,
      Icons.north_east_rounded,
    );
    final received = metric(
      'overview-month-income',
      'Income',
      income,
      Icons.south_west_rounded,
    );
    return FieldbookCover(
      scenery: scenery,
      hour: today.hour,
      previewMidnight: preview,
      scene: scene,
      occasion: occasion,
      second: second,
      footer: hideMoney
          ? null
          : MediaQuery.textScalerOf(context).scale(16) > 23
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [spent, const SizedBox(height: 12), received],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: spent),
                const SizedBox(width: 16),
                Expanded(child: received),
              ],
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final caption = sceneName ?? occasion?.label;
              final stacked =
                  caption != null &&
                  (constraints.maxWidth < 305 ||
                      MediaQuery.textScalerOf(context).scale(14) > 16 ||
                      (next != null && caption.length > 20 ||
                          sceneName != null));
              final name = caption == null
                  ? null
                  : Text(
                      caption,
                      style: AppType.label(scheme)
                          .copyWith(color: ink, fontWeight: FontWeight.w700),
                    );
              final switcher = next == null
                  ? null
                  : IconButton(
                      tooltip: 'Choose today’s island',
                      icon: const Icon(Icons.swap_horiz_rounded),
                      color: ink,
                      onPressed: next,
                    );
              final date = Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  MediaQuery.withClampedTextScaling(
                    maxScaleFactor: 1.15,
                    child: FestiveDay(
                      occasion: occasion,
                      day: CivilCalendar.display.parts(today).day.toString(),
                      style: AppType.screenTitleOf(context)
                          .copyWith(fontSize: 38, height: 1, color: ink),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          DateFormat.EEEE().format(today),
                          style: AppType.label(scheme).copyWith(color: ink),
                        ),
                        Text(
                          CivilCalendar.display
                              .title(today)
                              .replaceFirst(' BS', '\u00a0BS'),
                          style: AppType.meta(scheme)
                              .copyWith(fontSize: 12, color: ink),
                        ),
                        if (!stacked && name != null) name,
                      ],
                    ),
                  ),
                ],
              );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: preview ? null : onCalendar,
                          borderRadius: BorderRadius.circular(8),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 48),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: date,
                            ),
                          ),
                        ),
                      ),
                      if (!stacked && switcher != null) switcher,
                      checkIn,
                    ],
                  ),
                  if (stacked)
                    Row(
                      children: [
                        Expanded(child: name!),
                        ?switcher,
                      ],
                    ),
                ],
              );
            },
          ),
          if (!hideMoney) ...[
            const SizedBox(height: 8),
            Text(
              afterSavings ? 'This month after savings' : 'This month’s net',
              style: AppType.meta(scheme).copyWith(color: ink),
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: AmountText(
                net,
                key: const ValueKey('overview-month-net'),
                role: AmountRole.card,
                color: ink,
                symbol: currency,
              ),
            ),
            if (also.isNotEmpty)
              Text(also, style: AppType.meta(scheme).copyWith(color: ink)),
          ],
        ],
      ),
    );
  }
}

class _RecentRow extends StatelessWidget {
  const _RecentRow({required this.transaction, required this.currency});

  final Transaction transaction;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final category = transaction.effectiveCategoryName.trim();
    final description = transaction.description.trim();
    final hasDescription = description.isNotEmpty;
    final day = displayDay(transaction.date, DateFormat.MMMd(), year: false);
    final repeatsCategory = description.toLowerCase() == category.toLowerCase();
    return TransactionRow(
      key: ValueKey('overview-txn-${transaction.id}'),
      transaction: transaction,
      currencySymbol: currency,
      title: hasDescription ? description : category,
      meta: hasDescription && !repeatsCategory ? '$category, $day' : day,
      surfaceTier: AppSurfaceTier.flat,
      horizontalPadding: 0,
      onTap: () {
        final route = switch (transaction) {
          Expense expense => MaterialPageRoute<void>(
            builder: (_) => ExpenseDetailScreen(expense: expense),
          ),
          Income income => MaterialPageRoute<void>(
            builder: (_) => IncomeDetailScreen(income: income),
          ),
        };
        Navigator.of(context).push(route);
      },
    );
  }
}
