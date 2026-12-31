import 'services/place_timeline.dart';
import 'services/app_haptics.dart';
import 'services/printer_audio.dart';
import 'services/commute_provider.dart';

import 'dart:async';

import 'services/automatic_backup.dart';

import 'providers/schedule_provider.dart';
import 'widgets/planning_reminder_host.dart';

import 'package:flutter/foundation.dart'
    show LicenseEntryWithLineBreaks, LicenseRegistry, kReleaseMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:provider/provider.dart';
import 'package:daily_companion/providers/budget_provider.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/journey_track_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/providers/savings_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/services/app_backup_service.dart';
import 'package:daily_companion/services/home_widget_service.dart';
import 'package:daily_companion/services/launcher_icon_scheduler.dart';
import 'package:daily_companion/services/launcher_icon_service.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/services/notification_service.dart';
import 'package:daily_companion/services/reminder_service.dart';
import 'package:daily_companion/screens/home_screen.dart';
import 'package:daily_companion/tutorial/tutorial_controller.dart';
import 'package:daily_companion/tutorial/tutorial_host.dart';
import 'package:daily_companion/tutorial/tutorial_overlay.dart';
import 'package:daily_companion/tutorial/tutorial_session.dart';
import 'package:daily_companion/widgets/app_snack_bar.dart';
import 'package:daily_companion/widgets/display_scale.dart';
import 'package:daily_companion/widgets/home_widget_refresh.dart';
import 'package:daily_companion/widgets/journey_live_update_watcher.dart';
import 'package:daily_companion/widgets/journey_arrival_watcher.dart';
import 'package:daily_companion/widgets/journey_track_sync.dart';

/// Registers the bundled font's licence so it appears on the licenses page.
///
/// The OFL text is shipped as an asset rather than copied into Dart, so the
/// screen shows the same file the font was distributed with. Registering
/// before `runApp` means the page has it even if the user opens Flutter's
/// licenses view immediately.
void registerBundledLicenses() {
  LicenseRegistry.addLicense(() async* {
    final text = await rootBundle.loadString('assets/fonts/OFL.txt');
    yield LicenseEntryWithLineBreaks(['Bricolage Grotesque'], text);
  });
  LicenseRegistry.addLicense(() async* {
    final text = await rootBundle.loadString('assets/fonts/Doto-OFL.txt');
    yield LicenseEntryWithLineBreaks(['Doto'], text);
  });
}

@pragma('vm:entry-point')
Future<void> backupJob() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AutomaticBackup.runHeadless();
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  AppHaptics.androidBridge = true;
  registerBundledLicenses();
  await AutomaticBackup.beforeOpeningStorage();
  await StorageService().initialize();
  await AppBackupService.recoverInterruptedRestore();
  await StorageService().recoverSchedulePayments();
  await StorageService().recoverPurchases();
  // A tour that died mid-session leaves nothing behind: the marker is checked
  // after the real boxes are open and before the first frame, so Home never
  // renders a practice row and the first-run rule can tell a crash from a
  // fresh install.
  await TutorialSession.cleanupOnLaunch();

  // Awaited before the first frame so the app never renders with default
  // currency/theme and then flashes to the persisted values.
  final settings = SettingsProvider();

  // Budgets are limits the user set, loaded before the first frame for the same
  // reason the currency is: a budget bar that renders unset and then snaps to
  // the real limit is a flash of a wrong number.
  final budgets = BudgetProvider();
  await Future.wait([
    budgets.load(),
    NotificationService.initialize(),
    settings.load().then(
      (_) => StorageService().migrateTransactionMoney(settings.currency),
    ),
  ]);
  runApp(MainApp(settings: settings, budgets: budgets));
  // Use cached dates on the first frame. Network availability never gates startup.
  unawaited(settings.festivals.refresh());
  // The two daily reminders are already persisted; make sure the OS schedule
  // matches them. Cheap when nothing changed (one stable id each).
  unawaited(ReminderService.sync(settings));
  // Widget taps arrive either at launch or while the app is running. The
  // service keeps the last one for a screen that subscribes after it arrived.
  unawaited(HomeWidgetService.listenForClicks());
}

/// The text scale asked for on the command line, if any.
///
/// `flutter run --dart-define=TEXT_SCALE=1.3` is how the design captures are
/// taken at 1.3x without changing a device setting. Debug-only: [kReleaseMode]
/// short-circuits it, so a release build ignores the define entirely.
const String _debugTextScaleRaw = String.fromEnvironment('TEXT_SCALE');

/// Parses [raw] into a usable text scale, or null when it is absent or not a
/// sane value.
///
/// Public because the guard is the part worth testing: a typo (`1,3`), a
/// negative number or a 10x scale must fall back to the platform's own scale
/// rather than making the app unreadable.
double? parseDebugTextScale(String raw) {
  final value = double.tryParse(raw.trim());
  if (value == null || !value.isFinite) return null;
  if (value < 0.8 || value > 2.0) return null;
  return value;
}

/// The debug text scale in force, or null for the platform default.
double? get debugTextScale =>
    kReleaseMode ? null : parseDebugTextScale(_debugTextScaleRaw);

class MainApp extends StatefulWidget {
  const MainApp({
    super.key,
    required this.settings,
    required this.budgets,
    this.homeWidgetPlatform,
  });

  final SettingsProvider settings;
  final BudgetProvider budgets;

  /// Injected only by the isolation test, which counts home-widget calls. Null
  /// in production, where [HomeWidgetRefresh] uses the plugin.
  final HomeWidgetPlatform? homeWidgetPlatform;

  @override
  State<MainApp> createState() => _MainAppState();
}

class _MainAppState extends State<MainApp> with WidgetsBindingObserver {
  late final TutorialController _tutorial;
  late final TutorialRouteObserver _routeObserver;
  final LauncherIconService _launcherIcon = LauncherIconService();
  final LauncherIconScheduler _launcherIconScheduler = LauncherIconScheduler();

  @override
  void initState() {
    super.initState();
    _tutorial = TutorialController();
    _routeObserver = TutorialRouteObserver(_tutorial);
    WidgetsBinding.instance.addObserver(this);
    // The saved palette is loaded before the first frame, so the startup sync
    // covers a theme changed in a previous session. Later changes are only
    // RECORDED: flipping the launcher activity-alias while the app is visible
    // restarts the task, so the new icon is applied on the next pause instead
    // (see didChangeAppLifecycleState). The icon therefore changes when the
    // user leaves the app, which is intended.
    widget.settings.addListener(_onSettingsChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(AutomaticBackup.listen());
      unawaited(_launcherIconScheduler.syncNow(_launcherIcon, widget.settings));
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.settings.removeListener(_onSettingsChanged);
    _tutorial.dispose();
    super.dispose();
  }

  /// Settings changed while the app is on screen. Do not touch the channel
  /// yet; the alias flip would reload the task under the user.
  void _onSettingsChanged() {
    _launcherIconScheduler.markDirty();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(AutomaticBackup.catchUp());
      unawaited(widget.settings.festivals.refresh());
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      // The app is no longer visible, so a launcher reload is invisible. The
      // scheduler clears its pending flag, and the service's tuple cache skips
      // an unchanged payload, so repeated pauses are cheap.
      unawaited(
        _launcherIconScheduler.syncOnPause(_launcherIcon, widget.settings),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return TutorialHost(
      controller: _tutorial,
      child: MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => ChecklistProvider()),
          ChangeNotifierProvider(create: (_) => JourneyTrackProvider()..load()),
          ChangeNotifierProvider(
            create: (context) {
              final recorder = context.read<JourneyTrackProvider>();
              return JourneyProvider(
                recorder: recorder,
                resyncRecording: (active) => recorder.sync(
                  activeJourney: active,
                  enabled: widget.settings.recordTripPath,
                  watchArrivals: widget.settings.autoSaveStops,
                ),
              );
            },
          ),
          ChangeNotifierProvider(create: (_) => LocationProvider()),
          ChangeNotifierProvider(
            lazy: false,
            create: (context) =>
                PlaceTimeline(context.read<LocationProvider>())..initialize(),
          ),
          ChangeNotifierProvider(
            create: (context) => CommuteProvider(
              journeys: context.read<JourneyProvider>(),
              locations: context.read<LocationProvider>(),
              tracks: context.read<JourneyTrackProvider>(),
            )..initialize(),
          ),
          ChangeNotifierProvider(
            // Only the real ledger plays audio. The tutorial uses a separate
            // provider. A hidden or recycled receipt never queues up sounds.
            create: (_) =>
                TransactionProvider(settings: widget.settings)
                  ..recorded.addListener(PrinterAudio.play),
          ),
          ChangeNotifierProvider(create: (_) => SavingsProvider()),
          ChangeNotifierProvider(
            create: (_) => ScheduleProvider(StorageService()),
          ),
          ChangeNotifierProvider.value(value: widget.settings),
          ChangeNotifierProvider.value(value: widget.settings.festivals),
          ChangeNotifierProvider.value(value: widget.budgets),
        ],
        child: JourneyLiveUpdateWatcher(
          child: JourneyTrackSync(
            child: JourneyArrivalWatcher(
              navigatorKey: _tutorial.navigatorKey,
              child: HomeWidgetRefresh(
                platform: widget.homeWidgetPlatform,
                child:
                    Selector<
                      SettingsProvider,
                      ({
                        ThemeMode themeMode,
                        ThemeData lightTheme,
                        ThemeData darkTheme,
                        double displayScale,
                      })
                    >(
                      selector: (_, s) => (
                        themeMode: s.themeMode,
                        lightTheme: s.lightTheme,
                        darkTheme: s.darkTheme,
                        displayScale: s.displayScale,
                      ),
                      builder: (context, settings, _) {
                        // The controller's epoch changes the practice scope and the
                        // keyed subtree, so the app has to rebuild when it notifies.
                        return ListenableBuilder(
                          listenable: _tutorial,
                          builder: (context, _) => MaterialApp(
                            title: 'TBRN Carry',
                            debugShowCheckedModeBanner: false,
                            themeMode: settings.themeMode,
                            theme: settings.lightTheme,
                            darkTheme: settings.darkTheme,
                            navigatorKey: _tutorial.navigatorKey,
                            // A message from the screen the user just left must not
                            // travel with them to the next one.
                            navigatorObservers: [
                              _routeObserver,
                              AppSnackBarObserver(),
                            ],
                            // EVERY ROUTE SEES THE DEBUG SCALE. Applied above the
                            // navigator, so a pushed screen is not a different size
                            // than the one that pushed it.
                            builder: (context, child) {
                              // The notification accent follows the active theme. Set
                              // on every build, before the scale's early return, so a
                              // theme change reaches notifications posted later.
                              NotificationService.setAccentColor(
                                Theme.of(context).colorScheme.primary,
                              );
                              final scale = debugTextScale;
                              var content = child ?? const SizedBox.shrink();
                              if (scale != null) {
                                content = MediaQuery(
                                  data: MediaQuery.of(context).copyWith(
                                    textScaler: TextScaler.linear(scale),
                                  ),
                                  child: content,
                                );
                              }
                              // The scrim blocks touch; this blocks the keyboard and
                              // the accessibility tree. The overlay stays outside, so
                              // its bubble and proxy are still reachable.
                              content = TutorialContainment(
                                active: _tutorial.isMissionRunning,
                                excludeFocus:
                                    _tutorial.isMissionRunning &&
                                    !_tutorial.currentStepAcceptsText,
                                proxyFocus: _tutorial.proxyFocusNode,
                                child: content,
                              );
                              return DisplayScale(
                                // The owner's app-wide zoom. At 1.0 this returns the
                                // previous tree unchanged, so existing tests and
                                // goldens see exactly what they saw before. Above
                                // the Navigator, so every pushed route, sheet and
                                // dialog inherits the same logical screen.
                                scale: settings.displayScale,
                                child: PracticeScope(
                                  active: _tutorial.isPracticing,
                                  storage: _tutorial.practiceStorage,
                                  child: KeyedSubtree(
                                    key: ValueKey(
                                      'tutorial-scope-${_tutorial.epoch}',
                                    ),
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        content,
                                        TutorialOverlay(controller: _tutorial),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                            home: const PlanningReminderHost(
                              child: HomeScreen(runFirstRunSetup: true),
                            ),
                          ),
                        );
                      },
                    ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
