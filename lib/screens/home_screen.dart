import 'commutes/commutes_screen.dart';
import 'reviews/reviews_screen.dart';

import 'dart:async';

import '../tutorial/practice_mode.dart';
import '../services/daily_check_in_store.dart';
import '../widgets/planning_reminder_host.dart';
import 'schedules_screen.dart';
import 'budgets/budgets_screen.dart';
import 'budgets/money_plan_screen.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show KeyDownEvent;
import 'package:clock/clock.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:provider/provider.dart';
import 'package:daily_companion/services/app_haptics.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/savings_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/appearance_setup_screen.dart';
import 'package:daily_companion/screens/checklists/checklists_screen.dart';
import 'package:daily_companion/screens/journeys/journey_detail_screen.dart';
import 'package:daily_companion/screens/journeys/journeys_screen.dart';
import 'package:daily_companion/screens/locations/locations_screen.dart';
import 'package:daily_companion/screens/overview_screen.dart';
import 'package:daily_companion/screens/transactions/add_transaction_sheet.dart';
import 'package:daily_companion/screens/transactions/transactions_screen.dart';
import 'package:daily_companion/services/appearance_setup_store.dart';
import 'package:daily_companion/services/home_widget_service.dart';
import 'package:daily_companion/services/notification_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/tutorial/tutorial_controller.dart';
import 'package:daily_companion/tutorial/tutorial_steps.dart';
import 'package:daily_companion/tutorial/tutorial_store.dart';
import 'package:daily_companion/tutorial/tutorial_target.dart';
import 'package:daily_companion/widgets/app_snack_bar.dart';
import 'package:daily_companion/widgets/swipe_action_row.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.runFirstRunSetup = false});

  final bool runFirstRunSetup;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  // Overview is the home tab and the launch screen. The other four are
  // workspaces reached from it or from the dock.
  int _selectedIndex = 2;
  final Set<int> _visitedTabs = {2};

  DateTime? _lastUse;
  bool _recording = false;

  // A foreground interaction counts once per local day. Loading data, resuming
  // the app and walking through a practice mission never trigger a check-in.
  Future<void> _recordUse() async {
    final now = clock.now().toLocal();
    if (_recording ||
        DateUtils.isSameDay(now, _lastUse) ||
        PracticeMode.active ||
        _tutorial?.currentStep != null) {
      return;
    }
    _recording = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || PracticeMode.active || _tutorial?.currentStep != null) {
        return;
      }
      final store = DailyCheckInStore(prefs);
      if (await store.checkIn(now) || store.read(now).checkedInToday) {
        _lastUse = now;
      }
    } catch (_) {
      // A failed write should never block the action. Retry on the next use.
    } finally {
      _recording = false;
    }
  }

  void _selectTab(int index) {
    if (index == _selectedIndex) return;
    SwipeActionRow.closeOpenRow();
    setState(() {
      _selectedIndex = index;
      _visitedTabs.add(index);
    });
  }

  /// The transactions screen, so a widget deep link can open its expense form
  /// even when the tab was not the one on screen.
  final _transactionsKey = GlobalKey<TransactionsScreenState>();
  StreamSubscription<Uri>? _widgetClicks;
  StreamSubscription<String>? _notificationTaps;
  final _pendingLinks = <Uri>[];

  void _acceptNotification(Uri uri) {
    if (!mounted) return;
    PlanningReminderHost.acknowledge(context, uri);
    if (ModalRoute.of(context)?.isCurrent == false) {
      if (!_pendingLinks.contains(uri)) _pendingLinks.add(uri);
      return;
    }
    _handleWidgetLink(uri);
  }

  /// The tour asks for a destination when a fallback's Show me cannot find its
  /// target. Null when no host is mounted, which is every non-tutorial test
  /// harness.
  TutorialController? _tutorial;

  @override
  void initState() {
    super.initState();
    // A launch from the widget can arrive before this state exists. The service
    // keeps the last one; consume it once the first frame is on screen.
    final pending = HomeWidgetService.takePendingClick();
    if (pending != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _handleWidgetLink(pending),
      );
    }
    _widgetClicks = HomeWidgetService.clicks.listen(_handleWidgetLink);
    _notificationTaps = NotificationService.taps.listen((payload) {
      final uri = Uri.tryParse(payload);
      if (uri != null) _acceptNotification(uri);
    });
    // Defer initialization to after first frame to avoid "setState during build" error
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_initializeProviders());
      if (widget.runFirstRunSetup) unawaited(_runFirstRunSetup());
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.isCurrentOf(context) == true && _pendingLinks.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            _pendingLinks.isNotEmpty &&
            ModalRoute.of(context)?.isCurrent == true) {
          _handleWidgetLink(_pendingLinks.removeAt(0));
        }
      });
    }
    final tutorial = TutorialController.maybeOf(context);
    if (!identical(tutorial, _tutorial)) {
      _tutorial?.removeListener(_onTutorialChanged);
      _tutorial = tutorial;
      _tutorial?.addListener(_onTutorialChanged);
    }
  }

  @override
  void dispose() {
    _tutorial?.removeListener(_onTutorialChanged);
    _widgetClicks?.cancel();
    _notificationTaps?.cancel();
    super.dispose();
  }

  /// Selects the destination a fallback asked for.
  ///
  /// This is a state change, not a rebuild side effect; the controller clears
  /// the request in [TutorialController.takeRequestedTab] so a later rebuild
  /// cannot move the user again.
  void _onTutorialChanged() {
    if (!mounted) return;
    // A mission ending is the one event that moves the user: practice routes
    // are gone and the real Home must show its Overview tab. A normal resume
    // never sets this flag.
    if (_tutorial?.takeHomeReset() ?? false) {
      _selectTab(2);
      _tutorial?.takeRequestedTab();
      return;
    }
    final tab = _tutorial?.takeRequestedTab();
    if (tab == null || tab == _selectedIndex) return;
    _selectTab(tab);
  }

  /// Routes `dailycompanion://add-expense` and `dailycompanion://journey/<id>`.
  ///
  /// The tab switch is a state change; the action that follows it is a frame
  /// later, because the target screen is not mounted until that frame.
  void _handleWidgetLink(Uri uri) {
    if (!mounted || uri.scheme != 'dailycompanion') return;

    if (uri.host == 'review') {
      final day = DateTime.tryParse(uri.pathSegments.firstOrNull ?? '');
      if (day != null && day.year >= 1900 && day.year <= 2200) {
        ReviewsScreen.open(context, initialDate: day);
      }
      return;
    }
    if (uri.host == 'commutes') {
      final path = uri.pathSegments;
      if (path.length == 2 && path.first == 'start') {
        showCommuteStart(context, path.last);
      } else {
        Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => CommutesScreen(
              focusRouteId: path.length == 2 ? path.last : null,
            ),
          ),
        );
      }
      return;
    }
    if (uri.host == 'bills') {
      SchedulesScreen.open(context, focusKey: uri.pathSegments.firstOrNull);
      return;
    }
    if (uri.host == 'plan') {
      MoneyPlanScreen.open(
        context,
        tab: uri.queryParameters.containsKey('savings') ? 1 : 0,
      );
      return;
    }
    if (uri.host == 'budgets') {
      BudgetsScreen.open(context, reminder: uri);
      return;
    }
    if (uri.host == 'add-expense') {
      unawaited(_recordUse());
      _openAddExpense();
      return;
    }

    if (uri.host == 'transactions' || uri.host == 'open') {
      AppSnackBar.hideCurrent(context);
      _selectTab(0);
      return;
    }

    if (uri.host == 'start-journey') {
      AppSnackBar.hideCurrent(context);
      _selectTab(1);
      return;
    }

    if (uri.host == 'overview') {
      AppSnackBar.hideCurrent(context);
      _selectTab(2);
      return;
    }

    if (uri.host == 'journey' && uri.pathSegments.isNotEmpty) {
      final journey = context.read<JourneyProvider>().getJourneyById(
        uri.pathSegments.first,
      );
      if (journey == null) return;
      AppSnackBar.hideCurrent(context);
      _selectTab(1);
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => JourneyDetailScreen(journey: journey),
        ),
      );
    }
  }

  /// Switches to Transactions and opens the expense form once that tab's state
  /// exists.
  ///
  /// The home-screen widget's button says "Add expense", so this path skips the
  /// Money out / Money in chooser: the tap already answered it.
  void _openAddExpense() {
    AppSnackBar.hideCurrent(context);
    _selectTab(0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _transactionsKey.currentState?.openAddExpense();
    });
  }

  /// Switches to Transactions and opens the transaction chooser.
  ///
  /// This is the Overview FAB: the ledger shows both directions, so the
  /// direction is a question the user has not answered yet.
  void _openAddTransaction() {
    AppSnackBar.hideCurrent(context);
    _selectTab(0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _transactionsKey.currentState?.openAddTransaction();
    });
  }

  Future<void> _runFirstRunSetup() async {
    final tutorial = _tutorial;
    const appearance = AppearanceSetupStore();
    if (tutorial == null ||
        tutorial.isPracticing ||
        !await TutorialStore.shouldPrompt() ||
        !await appearance.shouldShow() ||
        !mounted ||
        ModalRoute.isCurrentOf(context) != true) {
      return;
    }

    final settings = context.read<SettingsProvider>();
    var practice = true;
    final setup = MaterialPageRoute<void>(
      builder: (_) => AppearanceSetupScreen(
        settings: settings,
        store: appearance,
        onPracticeChanged: (value) => practice = value,
      ),
    );
    await Navigator.of(context).push(setup);
    await setup.completed;

    // System Back leaves setup unanswered. Only a completed choice can start practice.
    if (!await appearance.shouldShow() && mounted) {
      if (practice) {
        await tutorial.startMission(TutorialMissions.aroundId);
      } else {
        await TutorialStore.dismiss();
      }
    }
  }

  Future<void> _initializeProviders() async {
    // Initialize all providers. The three writers use the mount-time form so a
    // remount does not re-read and re-notify; Location and Savings are outside
    // the home-widget sources and keep their existing calls.
    if (!mounted) return;
    // These read independent stores. In particular the ledger shouldn't wait
    // behind Android journey-reminder cleanup on a cold launch.
    await Future.wait([
      context.read<TransactionProvider>().initializeIfNeeded(),
      context.read<JourneyProvider>().initializeIfNeeded(),
      context.read<ChecklistProvider>().initializeIfNeeded(),
      context.read<LocationProvider>().initialize(),
      context.read<SavingsProvider>().load(),
    ]);
    if (!mounted) return;
    // A notification that launched the app is handled only after the journey
    // it names has loaded; before that the lookup would find nothing.
    final pending = NotificationService.takePendingPayload();
    if (pending != null) {
      final uri = Uri.tryParse(pending);
      if (uri != null) _acceptNotification(uri);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final wide = MediaQuery.sizeOf(context).width >= 720;
    const tabs = [
      (
        'money',
        'Transactions',
        Icons.receipt_long_outlined,
        Icons.receipt_long_rounded,
      ),
      ('trips', 'Trips', Icons.route_outlined, Icons.route_rounded),
      (
        'overview',
        'Overview',
        Icons.dashboard_outlined,
        Icons.dashboard_rounded,
      ),
      ('pack', 'Pack', Icons.checklist_rounded, Icons.checklist_rounded),
      ('places', 'Places', Icons.place_outlined, Icons.place_rounded),
    ];
    void select(int index) {
      unawaited(_recordUse());
      AppHaptics.tap();
      AppSnackBar.hideCurrent(context);
      _selectTab(index);
      switch (tabs[index].$1) {
        case 'money':
          _tutorial?.signal('nav.money');
        case 'trips':
          _tutorial?.signal('nav.trips');
        case 'pack':
          _tutorial?.signal('nav.pack');
      }
    }

    // Keep the same stack mounted as the rail enters or leaves on rotation.
    final stack = IndexedStack(
      index: _selectedIndex,
      children: [
        for (var index = 0; index < 5; index++)
          if (_visitedTabs.contains(index))
            TickerMode(
              enabled: index == _selectedIndex,
              child: ExcludeFocus(
                excluding: index != _selectedIndex,
                child: HeroMode(
                  enabled: index == _selectedIndex,
                  child: _TabArrival(
                    active: index == _selectedIndex,
                    child: _buildBody(index),
                  ),
                ),
              ),
            )
          else
            const SizedBox.shrink(),
      ],
    );
    final slot =
        (MediaQuery.sizeOf(context).width -
            MediaQuery.paddingOf(context).horizontal) /
        tabs.length;
    final labelSize = (MediaQuery.sizeOf(context).width / 34).clamp(9.5, 12.0);
    final selected = AppType.label(scheme).copyWith(
      color: scheme.primary,
      fontSize: labelSize,
      fontWeight: FontWeight.w700,
    );
    final resting = selected.copyWith(
      color: scheme.onSurfaceVariant,
      fontWeight: FontWeight.w500,
    );
    final scaffold = Scaffold(
      body: Row(
        children: [
          if (wide)
            SafeArea(
              right: false,
              child: NavigationRail(
                scrollable: true,
                selectedIndex: _selectedIndex,
                onDestinationSelected: select,
                backgroundColor: scheme.surface,
                labelType: NavigationRailLabelType.all,
                selectedLabelTextStyle: selected,
                unselectedLabelTextStyle: resting,
                indicatorColor: scheme.primaryContainer,
                selectedIconTheme: IconThemeData(
                  color: scheme.onPrimaryContainer,
                ),
                destinations: [
                  for (final tab in tabs)
                    NavigationRailDestination(
                      icon: TutorialTarget(
                        name: 'nav.${tab.$1}',
                        child: Icon(tab.$3),
                      ),
                      selectedIcon: TutorialTarget(
                        name: 'nav.${tab.$1}',
                        child: Icon(tab.$4),
                      ),
                      label: Text(tab.$2),
                    ),
                ],
              ),
            ),
          Expanded(key: const ValueKey('tab-pages'), child: stack),
        ],
      ),
      bottomNavigationBar: wide
          ? null
          : DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.surface,
                border: Border(top: BorderSide(color: scheme.outlineVariant)),
              ),
              child: SafeArea(
                top: false,
                bottom: false,
                child: NavigationBarTheme(
                  data: NavigationBarThemeData(
                    labelTextStyle: WidgetStateProperty.resolveWith(
                      (states) => states.contains(WidgetState.selected)
                          ? selected
                          : resting,
                    ),
                    iconTheme: WidgetStateProperty.resolveWith(
                      (states) => IconThemeData(
                        size: 24,
                        color: states.contains(WidgetState.selected)
                            ? scheme.onPrimaryContainer
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                    indicatorShape: const StadiumBorder(),
                  ),
                  child: NavigationBar(
                    height: 72,
                    elevation: 0,
                    backgroundColor: Colors.transparent,
                    surfaceTintColor: Colors.transparent,
                    indicatorColor: scheme.primaryContainer,
                    animationDuration: AppMotion.enabled(context)
                        ? AppMotion.medium
                        : Duration.zero,
                    selectedIndex: _selectedIndex,
                    onDestinationSelected: select,
                    destinations: [
                      for (final tab in tabs)
                        TutorialTarget(
                          name: 'nav.${tab.$1}',
                          // Only the long label needs a tighter limit. The
                          // page and all other destinations keep their scale.
                          child: MediaQuery.withClampedTextScaling(
                            maxScaleFactor: tab.$1 == 'money'
                                ? ((slot - 3) / (labelSize * 5.85)).clamp(
                                    .7,
                                    1.3,
                                  )
                                : 1.3,
                            child: NavigationDestination(
                              icon: Icon(tab.$3),
                              selectedIcon: Icon(tab.$4),
                              label: tab.$2,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
    );
    return Focus(
      canRequestFocus: false,
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent) unawaited(_recordUse());
        return KeyEventResult.ignored;
      },
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => unawaited(_recordUse()),
        child: scaffold,
      ),
    );
  }

  late final _overview = OverviewScreen(
    onOpenTab: (index) {
      if (index == 0) _transactionsKey.currentState?.showLedger();
      _selectTab(index);
    },
    onAddTransaction: _openAddTransaction,
    onAddExpense: () => AddTransactionSheet.showExpense(context),
  );
  Widget _buildBody(int index) {
    // Indexed to match `destinations` above. Kept adjacent to it deliberately:
    // these two lists have to stay in the same order, and when they drifted the
    // dock showed one label while the body showed another.
    switch (index) {
      case 0:
        return TransactionsScreen(
          key: _transactionsKey,
          active: _selectedIndex == index,
        );
      case 1:
        return const JourneysScreen();
      case 2:
        return _overview;
      case 3:
        return const ChecklistsScreen();
      case 4:
        return LocationsScreen(
          active: _selectedIndex == index,
          useJourneyFeed:
              context.select<JourneyProvider, bool>(
                (p) => p.activeJourney?.isRunning == true,
              ) &&
              context.select<SettingsProvider, bool>(
                (s) => s.autoSaveStops || s.recordTripPath,
              ),
          showMap: context.select<SettingsProvider, bool>((s) => s.enableMap),
        );
      default:
        return const SizedBox.shrink();
    }
  }
}

/// Keep scroll positions, focus and nested navigators alive between visits.
class _TabArrival extends StatefulWidget {
  const _TabArrival({required this.active, required this.child});
  final bool active;
  final Widget child;
  @override
  State<_TabArrival> createState() => _TabArrivalState();
}

class _TabArrivalState extends State<_TabArrival>
    with SingleTickerProviderStateMixin {
  late final _animation = AnimationController(
    vsync: this,
    duration: AppMotion.fast,
    value: 1,
  );
  bool _motion = false;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motion = AppMotion.enabled(context);
    if (!_motion) {
      _animation.value = 1;
    } else if (!_started && widget.active) {
      _animation.forward(from: .35);
    }
    _started = true;
  }

  @override
  void didUpdateWidget(_TabArrival old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active && _motion) _animation.forward(from: 0);
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SlideTransition(
    position: Tween(
      begin: const Offset(0, .018),
      end: Offset.zero,
    ).chain(CurveTween(curve: Curves.easeOutCubic)).animate(_animation),
    child: RepaintBoundary(child: widget.child),
  );
}
