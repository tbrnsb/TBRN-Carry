import 'package:daily_companion/tutorial/practice_mode.dart';
import 'package:daily_companion/screens/home_screen.dart';
import 'package:daily_companion/services/daily_check_in_store.dart';
import 'package:daily_companion/models/daily_check_in.dart';
import 'package:daily_companion/models/commute.dart';
import 'package:daily_companion/providers/savings_provider.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_track_provider.dart';
import 'package:daily_companion/services/commute_provider.dart';

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/models/payment_purpose.dart';
import 'package:daily_companion/models/schedule.dart';
import 'package:daily_companion/providers/budget_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/schedule_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/utils/civil_calendar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

// The live trip dot keeps ticking, so settle only the transition being tested.
Future<void> finishTransition(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 700));
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final font = FontLoader('Bricolage')
      ..addFont(rootBundle.load('assets/fonts/BricolageGrotesque.ttf'));
    await font.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
    await initTestStorage();
  });

  final store = StorageService();
  final now = DateTime.now();
  late TransactionProvider ledger;
  late JourneyProvider journeys;
  late BudgetProvider budgets;
  late ScheduleProvider schedules;
  late ChecklistProvider checks;
  late CommuteProvider commutes;
  late Journey active;
  late JourneyTrackProvider tracks;
  late LocationProvider locations;
  setUp(() async {
    SharedPreferences.setMockInitialValues({
      DailyCheckInStore.preferenceKey: [
        for (int d = 1; d <= 6; d++) '${DailyCheckIn.dayNumber(now) - d}',
      ],
    });
    await store.clear();
    ledger = TransactionProvider();
    await ledger.initialize();
    journeys = JourneyProvider();
    budgets = BudgetProvider();
    tracks = JourneyTrackProvider();
    locations = LocationProvider();
    final home = Location(
      name: 'Home',
      description: '',
      latitude: 27.67,
      longitude: 85.32,
    );
    final college = Location(
      name: 'College',
      description: '',
      latitude: 27.68,
      longitude: 85.33,
    );
    await store.addLocation(home);
    await store.addLocation(college);
    commutes = CommuteProvider(
      journeys: journeys,
      tracks: tracks,
      locations: locations,
    );
    await commutes.initialize();
    final route = await commutes.addRoute(
      origin: home,
      destination: college,
      method: CommuteMethod.bus,
      variant: 'Via the square',
    );
    for (final i in [1, 2, 3, 4]) {
      final start = now.subtract(Duration(days: i));
      await journeys.addJourney(
        Journey(
          origin: home.name,
          destination: college.name,
          startTime: start,
          endTime: start.add(Duration(minutes: [0, 23, 17, 22, 26][i])),
          completed: true,
          commute: CommuteJourney(
            routeId: route.id,
            mode: CommuteRecordingMode.full,
          ),
        ),
      );
    }
    active = Journey(
      origin: 'Patan',
      destination: 'Thamel',
      customTitle: 'Across town',
      startTime: now.subtract(const Duration(minutes: 27)),
    );
    final sample = [
      (27.6692, 85.3201),
      (27.6706, 85.3213),
      (27.6737, 85.3191),
      (27.6756, 85.3168),
      (27.6794, 85.3166),
      (27.6811, 85.3153),
      (27.6833, 85.3152),
      (27.6854, 85.3143),
      (27.6872, 85.3147),
      (27.6890, 85.3165),
      (27.6918, 85.3162),
      (27.6933, 85.3158),
      (27.6963, 85.3148),
      (27.6981, 85.3142),
      (27.7011, 85.3139),
      (27.7015, 85.3122),
      (27.7023, 85.3112),
      (27.7038, 85.3107),
      (27.7055, 85.3116),
      (27.7068, 85.311),
      (27.7093, 85.3128),
      (27.7115, 85.3125),
      (27.7135, 85.3120),
      (27.7156, 85.3127),
    ];
    final pts = <TrackPoint>[];
    for (int i = 1; i < sample.length; i++) {
      final a = sample[i - 1], b = sample[i];
      for (int k = 0; k < 8; k++) {
        pts.add(
          TrackPoint(
            latitude: a.$1 + (b.$1 - a.$1) * k / 8,
            longitude: a.$2 + (b.$2 - a.$2) * k / 8,
            accuracy: 9,
            at: active.startTime.add(Duration(seconds: pts.length * 8)),
          ),
        );
      }
    }
    await store.saveJourneyTrack(
      JourneyTrack(journeyId: active.id, points: pts, updatedAt: pts.last.at),
    );
    await tracks.load();
    await journeys.addJourney(active);

    schedules = ScheduleProvider(store);
    final list = Checklist(
      name: 'Bandipur weekend',
      description: 'Two nights away',
    );
    await store.addChecklist(list);
    for (final item in [
      'Walking shoes',
      'Water bottle',
      'Phone charger',
      'Rain jacket',
      'Tickets',
    ]) {
      await store.addChecklistItem(
        ChecklistItem(
          name: item,
          checklistId: list.id,
          isChecked: item == 'Water bottle',
        ),
      );
    }
    checks = ChecklistProvider();
    await checks.initialize();
    for (int m = now.month; m <= now.month; m++) {
      await ledger.addTransaction(
        Income(
          date: DateTime(now.year, m, 1),
          amount: 45000,
          description: 'Salary',
          category: 'salary',
        ),
      );
      await ledger.addTransaction(
        Expense(
          date: DateTime(now.year, m, 2),
          amount: 15000,
          description: 'Rent',
          category: ExpenseCategory.housing,
        ),
      );
      await ledger.addTransaction(
        Expense(
          date: DateTime(now.year, m, 3),
          amount: 4200 + 80.0 * m,
          description: 'Bus',
          category: ExpenseCategory.travel,
        ),
      );
    }
    await ledger.addTransaction(
      Expense(
        amount: 850,
        category: ExpenseCategory.food,
        description: 'Groceries',
      ),
    );
    await ledger.addTransaction(
      Income(amount: 20000, description: 'Salary', category: 'salary'),
    );
    await ledger.addTransaction(
      Income(
        amount: 10000,
        description: 'Savings',
        category: 'investment',
        purpose: IncomePurpose.savings,
      ),
    );
    await schedules.add(
      Schedule(
        name: 'Rent',
        first: dayOnly(now),
        minor: 200000,
        currency: Currency.rs,
      ),
    );
  });
  tearDown(() {
    commutes.dispose();
    locations.dispose();
    tracks.dispose();
    checks.dispose();
    ledger.dispose();
    journeys.dispose();
    budgets.dispose();
    schedules.dispose();
  });
  Future<void> mount(
    WidgetTester t,
    Widget home, {
    bool dark = false,
    double scale = 1.6,
  }) async {
    usePhoneLayout(t, scale > 1 ? const Size(360, 640) : const Size(390, 844));
    await t.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: ledger),
          ChangeNotifierProvider.value(value: journeys),
          ChangeNotifierProvider.value(value: budgets),
          ChangeNotifierProvider.value(value: schedules),
          ChangeNotifierProvider(create: (_) => SettingsProvider()),
          ChangeNotifierProvider.value(value: checks),
          ChangeNotifierProvider(create: (_) => SavingsProvider()),
          ChangeNotifierProvider.value(value: tracks),
          ChangeNotifierProvider.value(value: locations),
          ChangeNotifierProvider.value(value: commutes),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: dark ? AppTheme.dark() : AppTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
              disableAnimations: scale > 1,
            ),
            child: RepaintBoundary(
              key: const ValueKey('capture'),
              child: child!,
            ),
          ),
          home: home,
        ),
      ),
    );

    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets(
    'check-in counts real input once, ignores practice and idle time',
    (t) async {
      final prefs = await SharedPreferences.getInstance();
      final progress = DailyCheckInStore(prefs);
      await mount(t, const HomeScreen(), scale: 1);
      expect(progress.read(now).checkedInToday, isFalse);
      final calendarDay = find.byKey(const ValueKey('overview-month-net'));
      final point = t.getCenter(calendarDay);
      PracticeMode.active = true;
      try {
        await t.dragFrom(point, const Offset(-100, 0));
        await finishTransition(t);
        expect(progress.read(now).checkedInToday, isFalse);
      } finally {
        PracticeMode.active = false;
      }
      final revision = DailyCheckInStore.revision.value;
      await t.dragFrom(point, const Offset(100, 0));
      await finishTransition(t);
      expect(progress.read(now).currentStreak, 7);
      expect(find.byTooltip('Checked in today, 7-day streak'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('overview-check-in')));
      await finishTransition(t);
      expect(find.text('Checked in today'), findsOneWidget);
      expect(DailyCheckInStore.revision.value, revision + 1);
      await t.pumpWidget(const SizedBox());
    },
  );
  for (final scale in [1.0, 1.6]) {
    for (final dark in [false, true]) {
      for (final name in ['idle', 'money', 'trips', 'pack', 'places', 'home']) {
        testWidgets('phone $name, dark=$dark scale=$scale', (t) async {
          final prefs = await SharedPreferences.getInstance();
          final progress = DailyCheckInStore(prefs);
          ledger.consumeHiddenSaveAnnouncement();
          if (name == 'idle') {
            await t.runAsync(() async {
              await journeys.completeJourney(active.id);
            });
          }
          await mount(t, const HomeScreen(), dark: dark, scale: scale);
          expect(progress.read(now).checkedInToday, isFalse);
          if (['money', 'trips', 'pack', 'places'].contains(name)) {
            final item = find.descendant(
              of: find.byType(NavigationBar),
              matching: find.text(
                name == 'money'
                    ? 'Transactions'
                    : '${name[0].toUpperCase()}${name.substring(1)}',
              ),
            );
            await t.tap(item);
            for (int i = 0; i < 8; i++) {
              await t.pump(const Duration(milliseconds: 100));
            }
          } else {
            await t.tap(
              find.descendant(
                of: find.byType(NavigationBar),
                matching: find.text('Overview'),
              ),
            );
            await finishTransition(t);
          }
          expect(progress.read(now).checkedInToday, isTrue);
          await t.pump(const Duration(seconds: 6));
          if (scale == 1) await shot(t, '$name-${dark ? 'dark' : 'light'}');
          if (name == 'trips') {
            final toggle = find.byKey(const ValueKey('trip-route-toggle'));
            await t.tap(toggle);
            await finishTransition(t);
            expect(
              find.byKey(const ValueKey('trip-route-preview')),
              findsOneWidget,
            );
            if (scale == 1 && !dark) await shot(t, 'route');
            await t.tap(toggle);
            await finishTransition(t);
            expect(
              find.byKey(const ValueKey('trip-route-preview')),
              findsNothing,
            );
          }
          expect(t.takeException(), isNull);
          await t.pumpWidget(const SizedBox());
        });
      }
    }
  }
}

Future<void> shot(WidgetTester tester, String name) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('capture')),
  );
  await tester.runAsync(() async {
    final img = await boundary.toImage(pixelRatio: 1.5);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    final dir = Directory('build/main-tabs')..createSync(recursive: true);
    File('${dir.path}/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    img.dispose();
  });
}
