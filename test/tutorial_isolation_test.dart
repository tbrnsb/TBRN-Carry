@Tags(['serial'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/main.dart';
import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/budget_provider.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/home_screen.dart';
import 'package:daily_companion/services/home_widget_service.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/tutorial/practice_mode.dart';
import 'package:daily_companion/tutorial/practice_seed.dart';
import 'package:daily_companion/tutorial/tutorial_controller.dart';
import 'package:daily_companion/tutorial/tutorial_session.dart';

import 'seed_fixture.dart';
import 'visual_smoke_test.dart' show initTestStorage;

/// THE ISOLATION GATE (plan §9.2).
///
/// A practice session writes through the same three real provider classes, the
/// real scope wrappers and the real `MainApp`. What it must not do is reach the
/// real boxes, any user preference, the static `CategoryRegistry`, or any
/// notification, geolocator or different home-widget content after the
/// pre-session baseline.
class _RecordingHomeWidgetPlatform implements HomeWidgetPlatform {
  int saved = 0;
  int updates = 0;

  /// The last snapshot exactly as the service wrote it. A refresh that writes
  /// the same content is not a widget change, and the timestamp it carries is
  /// not content.
  String? lastSnapshot;

  @override
  Future<void> saveSnapshot(String json) async {
    saved++;
    lastSnapshot = json;
  }

  @override
  Future<void> updateWidgets() async => updates++;
}

/// The snapshot without its clock: two writes with identical content but a
/// later `updatedAt` are the same widget.
String? _snapshotContent(String? json) {
  if (json == null) return null;
  final decoded = jsonDecode(json) as Map<String, dynamic>..remove('updatedAt');
  return jsonEncode(decoded);
}

/// Real async for the Hive write a real tap starts, then frames for the UI,
/// including a lazy list's retry and the chart scroll's trailing activity.
Future<void> _settleMission(WidgetTester tester, {int ms = 400}) async {
  // A proxied tutorial tap is forwarded after one frame.
  await tester.pump();
  await tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
  await tester.pump();
  await tester.pump(Duration(milliseconds: ms));
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Finder _navLabel(String label) =>
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

/// Waits until the recorder stops changing, so a slow start-up refresh is part
/// of the baseline rather than a false side effect after it.
///
/// A widget test's fake clock drives the debounce, while the PNG chain runs in
/// real async; the two can finish after a fixed wait under load. Ten unchanged
/// 100ms ticks (or [timeout]) mean real quiet, and any change resets the count.
Future<void> _drainHomeWidgets(
  WidgetTester tester,
  _RecordingHomeWidgetPlatform platform, {
  Duration timeout = const Duration(seconds: 10),
  int quietTicks = 10,
}) async {
  const tick = Duration(milliseconds: 100);
  var elapsed = Duration.zero;
  var stableTicks = 0;
  var last = (saved: platform.saved, updates: platform.updates);
  while (stableTicks < quietTicks && elapsed < timeout) {
    await tester.runAsync(() => Future<void>.delayed(tick));
    // Advance the fake clock too, or a debounce scheduled by a late provider
    // notification can never fire while we wait.
    await tester.pump(tick);
    elapsed += tick;
    final now = (saved: platform.saved, updates: platform.updates);
    if (now == last) {
      stableTicks++;
    } else {
      stableTicks = 0;
      last = now;
    }
  }
}

/// The user a returning install looks like. Every non-tutorial key the first-run
/// rule knows about is present, so the prompt rule has a realistic answer.
Map<String, Object> _userPreferences() => {
  'currency_name': 'NPR',
  'theme_mode': 2,
  'theme_palette_name': 'solitude',
  'number_style': 'commaDot',
  'hide_widget_amounts': false,
  'enable_map': true,
  'record_trip_path': false,
  'auto_save_stops': false,
  'saved_place_notice_dismissed': true,
  'reminder_transaction_enabled': true,
  'reminder_transaction_times': <String>['1200'],
  'reminder_journey_enabled': true,
  'reminder_journey_times': <String>['480'],
};

Map<String, Object?> _prefSnapshot(SharedPreferences prefs) => {
  for (final key in prefs.getKeys())
    if (!key.startsWith('tutorial.')) key: prefs.get(key),
};

/// One built-in and one user-made category, so an emptied registry cannot pass.
String _registrySample() {
  final food = CategoryRegistry.metaFor(ExpenseCategory.food);
  final custom = CategoryRegistry.customByName('Fixture Coffee');
  return [
    food.id,
    food.name,
    food.color.toARGB32(),
    food.icon.codePoint,
    if (custom != null) ...[
      custom.id,
      custom.name,
      custom.resolvedColor.toARGB32(),
      custom.icon.codePoint,
    ],
  ].join('|');
}

void main() {
  final notifications = <MethodCall>[];
  final geolocator = <MethodCall>[];
  final platform = _RecordingHomeWidgetPlatform();
  late Directory hiveDir;

  setUpAll(() async {
    hiveDir = Directory.systemTemp.createTempSync('tutorial_isolation');
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues(_userPreferences());
    notifications.clear();
    geolocator.clear();
    await StorageService().clear();
    await StorageService.practice().initializePractice();
    await StorageService.practice().clearPractice();
    PracticeMode.active = false;

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    void record(String channel, List<MethodCall> into) {
      messenger.setMockMethodCallHandler(MethodChannel(channel), (call) async {
        into.add(call);
        return null;
      });
    }

    record('dexterous.com/flutter/local_notifications', notifications);
    record('flutter.baseflow.com/geolocator', geolocator);
    record('flutter.baseflow.com/geolocator_android', geolocator);
    // The home-widget service renders PNGs to the support directory before it
    // calls the injected platform. Without this mock the refresh fails before
    // the recording platform, and the recorder would prove nothing.
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => switch (call.method) {
        'getApplicationSupportDirectory' ||
        'getTemporaryDirectory' => hiveDir.path,
        _ => null,
      },
    );
  });

  tearDown(() async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final channel in const [
      'dexterous.com/flutter/local_notifications',
      'flutter.baseflow.com/geolocator',
      'flutter.baseflow.com/geolocator_android',
      'plugins.flutter.io/path_provider',
    ]) {
      messenger.setMockMethodCallHandler(MethodChannel(channel), null);
    }
  });

  testWidgets('a practice session leaves real data, prefs and effects alone', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await SeedFixture.seed();
      await StorageService().addCustomCategory(
        const CustomCategory(
          name: 'Fixture Coffee',
          kind: CategoryKind.expense,
          colorValue: 0xFF3366AA,
        ),
      );
      // HEAL THE FIXTURE IN THE REAL ZONE. Reading journeys rewrites a row
      // that carried an end time without `completed`, and the category
      // migration writes transaction rows. Both are one-time repairs; running
      // them here keeps the later in-widget reads read-only, which is what
      // lets the follow-up test clear the boxes without waiting on a write
      // started in a fake-async zone.
      await StorageService().getAllJourneys();
      await StorageService().migrateTransactionCategoryIds();
    });

    final settings = (await tester.runAsync(() async {
      final provider = SettingsProvider();
      await provider.load();
      return provider;
    }))!;
    final budgets = (await tester.runAsync(() async {
      final provider = BudgetProvider();
      await provider.load();
      return provider;
    }))!;

    await tester.pumpWidget(
      MainApp(
        settings: settings,
        budgets: budgets,
        homeWidgetPlatform: platform,
      ),
    );
    await tester.pump();

    // Let Home's post-frame provider load and the first debounced home-widget
    // refresh finish, so the baseline is the settled real app, not a partial
    // start-up.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pump();

    // THE REAL INSTANCES are the ones Home created and `HomeWidgetRefresh`
    // listens to. Wait until the seeded data is loaded, so the baseline is a
    // settled app and the later second `initialize()` is unambiguously a
    // second call rather than a concurrent one.
    final homeContext = tester.element(find.byType(HomeScreen));
    final realTransactions = Provider.of<TransactionProvider>(
      homeContext,
      listen: false,
    );
    final realJourneys = Provider.of<JourneyProvider>(
      homeContext,
      listen: false,
    );
    final realChecklists = Provider.of<ChecklistProvider>(
      homeContext,
      listen: false,
    );
    for (var attempt = 0; attempt < 40; attempt++) {
      if (realTransactions.transactions.isNotEmpty &&
          realJourneys.journeys.isNotEmpty &&
          realChecklists.checklists.isNotEmpty) {
        break;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    expect(realTransactions.transactions, isNotEmpty);
    expect(realJourneys.journeys, isNotEmpty);
    expect(realChecklists.checklists, isNotEmpty);

    // Let the app's own start-up refresh finish before the explicit baseline.
    // It builds its snapshot before the providers load, and its PNG chain can
    // save seconds later; a short quiet window would let that save land after
    // the baseline and look like the session changed the widget. Wait for the
    // first real save, then for a long quiet window so a second, stale start-up
    // write has also landed.
    // The start-up PNG chain can exceed 30s under parallel test load.
    for (var i = 0; i < 600 && platform.saved == 0; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      // Move fake time with the real wait so the widget debounce actually runs.
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(
      platform.saved,
      greaterThan(0),
      reason: 'the app never wrote a start-up widget snapshot',
    );
    await _drainHomeWidgets(
      tester,
      platform,
      quietTicks: 60,
      timeout: const Duration(seconds: 30),
    );

    // PROVE THE RECORDER SEES THE REAL WRITE PATH. The wrapper's own first
    // refresh needs an event loop a fake-async widget test does not give it, so
    // a zero baseline would make "nothing fired" true by accident. One refresh
    // through the SAME injected platform, the same providers and the same
    // service establishes a non-zero baseline; any later content change still
    // shows up.
    final baselineService = HomeWidgetService(
      transactions: realTransactions,
      journeys: realJourneys,
      checklists: realChecklists,
      settings: settings,
      platform: platform,
      supportDirectory: () async => hiveDir,
    );
    await tester.runAsync(() => baselineService.refresh());
    baselineService.dispose();
    expect(
      platform.saved,
      greaterThan(0),
      reason: 'the home-widget recorder never saw the real write path',
    );

    await _drainHomeWidgets(tester, platform);

    final baselineSnapshot = _snapshotContent(platform.lastSnapshot);
    expect(
      baselineSnapshot,
      isNotNull,
      reason: 'the recorder never saw a home-widget snapshot',
    );
    final baseline = (
      notifications: notifications.length,
      geolocator: geolocator.length,
    );

    final prefs = await SharedPreferences.getInstance();
    final prefsBefore = _prefSnapshot(prefs);
    final boxesBefore = (await tester.runAsync(
      () => StorageService().exportBackup(),
    ))!;
    final registryBefore = _registrySample();

    final practice = StorageService.practice();
    late StorageCounts duringSession;
    await tester.runAsync(() async {
      await TutorialSession.start();
      expect(TutorialSession.isActive, isTrue);
      expect(PracticeMode.active, isTrue);

      final transactions = TransactionProvider(storage: practice);
      final journeys = JourneyProvider(storage: practice);
      final checklists = ChecklistProvider(storage: practice);
      await transactions.initialize();
      await journeys.initialize();
      await checklists.initialize();

      expect(
        await transactions.addTransaction(
          Expense(
            amount: 42,
            category: ExpenseCategory.food,
            description: 'Practice coffee',
            date: DateTime.now(),
          ),
        ),
        isTrue,
      );
      expect(
        await journeys.startUpcomingJourney(PracticeSeed.journeyId),
        isNotNull,
      );

      final pack = Checklist(
        name: 'Practice pack',
        description: 'Practice list.',
        journeyId: PracticeSeed.journeyId,
      );
      await checklists.addChecklist(pack);
      await checklists.addItemToChecklist(
        pack.id,
        ChecklistItem(checklistId: pack.id, name: 'Passport'),
      );

      duringSession = await practice.getStorageCounts();

      journeys.dispose();
      transactions.dispose();
      checklists.dispose();
    });

    // The session's own rows live in the practice boxes while it runs.
    expect(duringSession.transactions, 1);
    expect(duringSession.journeys, 1);
    expect(duringSession.checklists, 1);
    expect(duringSession.checklistItems, 1);

    // The REAL instances are the ones Home created and `HomeWidgetRefresh`
    // listens to. Calling the mount-time initialiser again here is the remount
    // that §3.1.9 guards; a notify would schedule a widget refresh after the
    // baseline. The explicit `initialize()` would legitimately reload.
    await tester.runAsync(() async {
      await realTransactions.initializeIfNeeded();
      await realJourneys.initializeIfNeeded();
      await realChecklists.initializeIfNeeded();
    });

    // Give any debounced refresh a real and a fake chance to fire.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await _drainHomeWidgets(tester, platform);

    expect(
      (notifications: notifications.length, geolocator: geolocator.length),
      baseline,
      reason: 'a notification or GPS side effect fired after the baseline',
    );
    // A late refresh is allowed: the debounce runs in real time and can land
    // after the drain under load. It must write the same widget, though. Only
    // the timestamp may differ.
    expect(
      _snapshotContent(platform.lastSnapshot),
      baselineSnapshot,
      reason: 'home-widget content changed after the pre-session baseline',
    );

    await tester.runAsync(() async {
      await TutorialSession.end();
    });
    expect(TutorialSession.isActive, isFalse);
    expect(PracticeMode.active, isFalse);
    expect(prefs.getBool(TutorialSession.sessionOpenKey), isNull);

    final afterSession = await tester.runAsync(
      () => practice.getStorageCounts(),
    );
    expect(afterSession!.total, 0);
    expect(afterSession.transactions, 0);
    expect(afterSession.journeys, 0);
    expect(afterSession.checklists, 0);
    expect(afterSession.checklistItems, 0);

    // Two different objects over two different box names.
    expect(StorageService.practice(), isNot(same(StorageService())));
    expect(practice.isPractice, isTrue);
    expect(StorageService().isPractice, isFalse);

    final boxesAfter = (await tester.runAsync(
      () => StorageService().exportBackup(),
    ))!;
    expect(boxesAfter['boxes'], boxesBefore['boxes']);
    expect(_prefSnapshot(prefs), prefsBefore);
    expect(_registrySample(), registryBefore);

    // Dispose the app's periodic home-widget timers before the test ends.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();

    // Leave the shared Hive directory clean for whatever runs next in this
    // file. Real-zone, because a write started under fake async can leave the
    // box queue waiting.
    await tester.runAsync(() => StorageService().clear());
  });

  testWidgets(
    'a mission started through MainApp scopes the screens to practice',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(412, 915);
      addTearDown(tester.view.reset);
      final settings = (await tester.runAsync(() async {
        final provider = SettingsProvider();
        await provider.load();
        return provider;
      }))!;
      final budgets = (await tester.runAsync(() async {
        final provider = BudgetProvider();
        await provider.load();
        return provider;
      }))!;

      await tester.pumpWidget(
        MainApp(
          settings: settings,
          budgets: budgets,
          homeWidgetPlatform: platform,
        ),
      );
      await tester.pump();

      final homeContext = tester.element(find.byType(HomeScreen));
      final controller = TutorialController.maybeOf(homeContext);
      expect(controller, isNotNull);
      final realTransactions = Provider.of<TransactionProvider>(
        homeContext,
        listen: false,
      );

      // The same path the prompt's Start button takes.
      await tester.runAsync(() => controller!.startMission('money'));
      await _settleMission(tester);

      // Home was remounted inside the practice scope; its provider is a different
      // instance over the practice boxes.
      final practiceContext = tester.element(find.byType(HomeScreen));
      final practiceTransactions = Provider.of<TransactionProvider>(
        practiceContext,
        listen: false,
      );
      expect(practiceTransactions, isNot(same(realTransactions)));

      // THE REAL UI PATH, not a direct provider call: dock, FAB, chooser, save.
      // The practice overlay forwards the touch to the real control. Verify
      // the actual target centre is inside the overlay before sending a tap.
      Future<void> tapSpotlight(Finder target) async {
        final point = tester.getCenter(target);
        final proxy = tester.getRect(
          find.byKey(const ValueKey('tutorial-proxy')),
        );
        expect(
          proxy.contains(point),
          isTrue,
          reason: 'Spotlight missed $target',
        );
        await tester.tapAt(point);
      }

      expect(find.text('Open Transactions'), findsOneWidget);
      await tapSpotlight(_navLabel('Transactions'));
      await _settleMission(tester);
      // The summary explainer comes before the add step.
      await tester.tap(find.text('Next'));
      await _settleMission(tester);
      await tapSpotlight(find.byKey(const ValueKey('transactions-add')));
      await _settleMission(tester);
      await tapSpotlight(find.byKey(const ValueKey('add-transaction-out')));
      await _settleMission(tester);
      expect(find.text('Practice. Nothing is saved.'), findsOneWidget);
      // Real async: the save's Hive write must not be left pending in the
      // fake-async zone, or the next test's clear hangs on the locked box.
      await tester.runAsync(() async {
        await tapSpotlight(find.text('Save expense'));
        await Future<void>.delayed(const Duration(milliseconds: 700));
      });
      await _settleMission(tester);

      await tester.runAsync(() async {
        expect((await StorageService().getStorageCounts()).transactions, 0);
        expect(
          (await StorageService.practice().getStorageCounts()).transactions,
          1,
        );
      });

      await tester.runAsync(() => controller!.skip());
      await tester.pump();
      await tester.pump();

      await tester.runAsync(() async {
        expect((await StorageService().getStorageCounts()).total, 0);
        expect((await StorageService.practice().getStorageCounts()).total, 0);
      });
      expect(controller!.phase, TutorialPhase.idle);

      // Dispose the app's periodic home-widget timers before the test ends.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  test('a crashed session is cleared on the next launch', () async {
    final practice = StorageService.practice();
    await TutorialSession.start();
    expect((await practice.getStorageCounts()).journeys, 1);
    PracticeMode.active = false;

    // The process "dies": the marker remains and the practice row is still
    // there. `main()` calls this before `runApp`.
    await TutorialSession.cleanupOnLaunch();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(TutorialSession.sessionOpenKey), isNull);
    expect((await practice.getStorageCounts()).total, 0);
  });
}
