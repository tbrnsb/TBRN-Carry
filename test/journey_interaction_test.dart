import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/journeys/journey_detail_sheets.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

final _someDay = DateTime(2024, 3, 12);

/// A day inside the month the ledger has loaded, so "empty" and "not looked at"
/// are different states and can be told apart.
final _someDayInThisMonth = DateTime.now();

Future<void> settleUi(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// A loaded settings provider, for sheets that read the user's currency.
Future<SettingsProvider> settingsProvider(WidgetTester tester) async {
  final settings = SettingsProvider();
  await tester.runAsync(() => settings.load());
  return settings;
}

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  group('what happened on a day', () {
    test('journeys are found by start and by end', () async {
      final provider = JourneyProvider();
      final started = Journey(
        destination: 'Pokhara',
        origin: 'Kathmandu',
        startTime: DateTime(2024, 3, 12, 9),
        endTime: DateTime(2024, 3, 15, 18),
      );
      final alsoStarted = Journey(
        destination: 'Chitwan',
        origin: 'Kathmandu',
        startTime: DateTime(2024, 3, 12, 20),
      );
      final elsewhere = Journey(
        destination: 'Dhulikhel',
        origin: 'Kathmandu',
        startTime: DateTime(2024, 3, 20),
      );
      // `journeys` is a filtered copy, so seed through the provider itself.
      await provider.addJourney(started);
      await provider.addJourney(alsoStarted);
      await provider.addJourney(elsewhere);

      final the12th = DateTime(2024, 3, 12);
      expect(
        provider.journeysStartingOn(the12th).map((j) => j.destination),
        containsAll(['Pokhara', 'Chitwan']),
      );
      expect(
        provider.journeysStartingOn(the12th).map((j) => j.destination),
        isNot(contains('Dhulikhel')),
      );

      expect(
        provider.journeysEndingOn(the12th),
        isEmpty,
        reason: 'a trip that ends on the 15th did not finish on the 12th',
      );
      expect(
        provider.journeysEndingOn(DateTime(2024, 3, 15)).single.destination,
        'Pokhara',
      );

      expect(provider.hasActivityOn(the12th), isTrue);
      // Day 2 of a trip that started on the 12th is still the trip. The
      // range-aware list is what makes the middle of a multi-day journey
      // visible; an open-ended running trip extends through today.
      expect(provider.hasActivityOn(DateTime(2024, 3, 13)), isTrue);
      expect(provider.hasActivityOn(DateTime(2024, 3, 11)), isFalse);
      expect(
        provider.journeysOn(DateTime(2024, 3, 13)).map((j) => j.destination),
        containsAll(['Pokhara', 'Chitwan']),
      );
    });

    test('an open trip is not counted as ending on any day', () async {
      final provider = JourneyProvider();
      final open = Journey(
        destination: 'Pokhara',
        origin: 'Kathmandu',
        startTime: DateTime(2024, 3, 12),
      );
      await provider.addJourney(open);

      // An endTime of null means "has not finished", not "finished on the day
      // it started".
      expect(provider.journeysEndingOn(DateTime(2024, 3, 12)), isEmpty);
      expect(provider.journeysStartingOn(DateTime(2024, 3, 12)), hasLength(1));
    });

    testWidgets('the sheet lists the day\'s journeys and transactions', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final day = DateTime(2024, 3, 12);
      final journeys = JourneyProvider();
      await tester.runAsync(() async {
        await journeys.addJourney(
          Journey(destination: 'Pokhara', origin: 'Kathmandu', startTime: day),
        );
        await journeys.addJourney(
          Journey(
            destination: 'Dhulikhel',
            origin: 'Kathmandu',
            startTime: DateTime(2024, 3, 10),
            endTime: day,
            completed: true,
          ),
        );
      });

      // Every Hive write runs in real async. A write begun inside the
      // fake-async zone of a testWidgets body never completes and leaves the
      // box write lock held, which deadlocks the file.
      final transactions = TransactionProvider();
      await tester.runAsync(() async {
        await transactions.loadTransactionsForMonth(2024, 3);
        await transactions.addTransaction(
          Expense(
            amount: 150,
            category: ExpenseCategory.food,
            description: 'Groceries',
            date: day,
          ),
        );
      });

      final settings = SettingsProvider();
      await tester.runAsync(() => settings.load());

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
            ChangeNotifierProvider<TransactionProvider>.value(
              value: transactions,
            ),
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Builder(
              builder: (context) => Scaffold(body: DayActivitySheet(day: day)),
            ),
          ),
        ),
      );
      await settleUi(tester);

      expect(find.text('12 March 2024'), findsOneWidget);
      expect(find.text('Started'), findsOneWidget);
      expect(find.text('Pokhara'), findsOneWidget);
      // The trip that finished that day is reported as ended, not started.
      expect(find.text('Ended'), findsOneWidget);
      expect(find.text('Dhulikhel'), findsOneWidget);
      expect(find.text('Transactions (1)'), findsOneWidget);
      expect(find.text('Groceries'), findsOneWidget);
    });

    testWidgets('the middle day of a trip says On the way, not nothing', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final journeys = JourneyProvider();
      await tester.runAsync(() async {
        await journeys.addJourney(
          Journey(
            destination: 'Pokhara',
            origin: 'Kathmandu',
            startTime: DateTime(2024, 3, 10, 6),
            endTime: DateTime(2024, 3, 14, 18),
            completed: true,
          ),
        );
      });
      final transactions = TransactionProvider();
      final settings = SettingsProvider();
      await tester.runAsync(() => settings.load());

      Future<void> pumpDay(DateTime day) async {
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
              ChangeNotifierProvider<TransactionProvider>.value(
                value: transactions,
              ),
              ChangeNotifierProvider<SettingsProvider>.value(value: settings),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: Scaffold(body: DayActivitySheet(day: day)),
            ),
          ),
        );
        await settleUi(tester);
      }

      // Day 2 of 5: the trip is there, and its word is "On the way".
      await pumpDay(DateTime(2024, 3, 12));
      expect(find.text('Pokhara'), findsOneWidget);
      expect(find.text('On the way'), findsOneWidget);
      expect(find.text('Started'), findsNothing);
      expect(find.text('Ended'), findsNothing);

      // The last day is the only one that says Ended.
      await pumpDay(DateTime(2024, 3, 14));
      expect(find.text('Ended'), findsOneWidget);
      expect(find.text('On the way'), findsNothing);

      // And the first day is still Started.
      await pumpDay(DateTime(2024, 3, 10));
      expect(find.text('Started'), findsOneWidget);

      // A trip that has not begun says Upcoming on every day of its planned
      // range, including the planned last day: calling that day Ended would
      // claim a trip the user has not taken.
      final upcomingStart = DateTime.now().add(const Duration(days: 10));
      await tester.runAsync(
        () => journeys.addJourney(
          Journey(
            destination: 'Mustang',
            origin: 'Pokhara',
            startTime: upcomingStart,
            plannedEndTime: upcomingStart.add(const Duration(days: 4)),
          ),
        ),
      );
      final secondDay = upcomingStart.add(const Duration(days: 1));
      await pumpDay(DateTime(secondDay.year, secondDay.month, secondDay.day));
      expect(find.text('Mustang'), findsOneWidget);
      expect(find.text('Upcoming'), findsOneWidget);
      expect(find.text('On the way'), findsNothing);
      expect(find.text('Ended'), findsNothing);
    });

    testWidgets('an empty day says so rather than showing nothing', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final journeys = JourneyProvider();
      final transactions = TransactionProvider();
      final settings = SettingsProvider();
      await tester.runAsync(() => settings.load());
      // Initialised, so `currentMonth` is the month on screen and [_someDayInThisMonth]
      // really is loaded-and-empty rather than simply never looked at.
      await tester.runAsync(() => transactions.initialize());

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
            ChangeNotifierProvider<TransactionProvider>.value(
              value: transactions,
            ),
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(body: DayActivitySheet(day: _someDayInThisMonth)),
          ),
        ),
      );
      await settleUi(tester);

      // A blank sheet is indistinguishable from a broken one.
      expect(find.text('Nothing recorded on this day.'), findsOneWidget);
    });

    testWidgets('a day whose month was never loaded admits it', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final journeys = JourneyProvider();
      final transactions = TransactionProvider();
      final settings = SettingsProvider();
      await tester.runAsync(() => settings.load());
      await tester.runAsync(() => transactions.initialize());

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
            ChangeNotifierProvider<TransactionProvider>.value(
              value: transactions,
            ),
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(body: DayActivitySheet(day: _someDay)),
          ),
        ),
      );
      await settleUi(tester);

      // [_someDay] is in 2024 and the ledger holds this month, so the app has not
      // looked. Claiming "nothing recorded" there is a confident lie that reads
      // exactly like the truth — and it is what this sheet used to say.
      expect(find.text('Nothing recorded on this day.'), findsNothing);
      expect(
        find.textContaining('Open the month in Transactions'),
        findsOneWidget,
      );
    });
  });

  group('the summary stats open for detail', () {
    testWidgets('Trips lists every completed trip', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final journeys = JourneyProvider();
      await tester.runAsync(() async {
        await journeys.addJourney(
          Journey(
            destination: 'Pokhara',
            origin: 'Kathmandu',
            startTime: DateTime(2024, 3, 1),
          ),
        );
        await journeys.addJourney(
          Journey(
            destination: 'Chitwan',
            origin: 'Kathmandu',
            startTime: DateTime(2024, 2, 1),
            endTime: DateTime(2024, 2, 4),
            completed: true,
          ),
        );
      });

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
            // The spent column reads the user's currency, like every money
            // figure in the app.
            ChangeNotifierProvider<SettingsProvider>.value(
              value: await settingsProvider(tester),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(
              body: JourneyStatSheet(stat: JourneyStat.trips),
            ),
          ),
        ),
      );
      await settleUi(tester);

      expect(find.text('All trips'), findsOneWidget);
      expect(find.textContaining('recorded, newest first'), findsNothing);
      expect(find.text('Kathmandu to Chitwan'), findsOneWidget);
      expect(
        find.text('Kathmandu to Pokhara'),
        findsNothing,
        reason:
            'All trips lists completed journeys only; this one has not ended',
      );
    });

    testWidgets('Completed lists only finished trips', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final journeys = JourneyProvider();
      await tester.runAsync(() async {
        await journeys.addJourney(
          Journey(
            destination: 'Pokhara',
            origin: 'Kathmandu',
            startTime: DateTime(2024, 3, 1),
          ),
        );
        await journeys.addJourney(
          Journey(
            destination: 'Chitwan',
            origin: 'Kathmandu',
            startTime: DateTime(2024, 2, 1),
            endTime: DateTime(2024, 2, 4),
            completed: true,
          ),
        );
      });

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
            ChangeNotifierProvider<SettingsProvider>.value(
              value: await settingsProvider(tester),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(
              body: JourneyStatSheet(stat: JourneyStat.completed),
            ),
          ),
        ),
      );
      await settleUi(tester);

      expect(find.text('1 of 2 finished'), findsOneWidget);
      expect(find.text('Kathmandu to Chitwan'), findsOneWidget);
      expect(
        find.text('Kathmandu to Pokhara'),
        findsNothing,
        reason: 'an unfinished trip is not completed',
      );
    });

    testWidgets('Avg. time breaks the average down per trip', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final journeys = JourneyProvider();
      await tester.runAsync(() async {
        await journeys.addJourney(
          Journey(
            destination: 'Pokhara',
            origin: 'Kathmandu',
            startTime: DateTime(2024, 3, 1),
          ),
        );
        await journeys.addJourney(
          Journey(
            destination: 'Chitwan',
            origin: 'Kathmandu',
            startTime: DateTime(2024, 2, 1, 8),
            endTime: DateTime(2024, 2, 1, 20),
            completed: true,
          ),
        );
      });

      await tester.pumpWidget(
        ChangeNotifierProvider<JourneyProvider>.value(
          value: journeys,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(
              body: JourneyStatSheet(stat: JourneyStat.averageTime),
            ),
          ),
        ),
      );
      await settleUi(tester);

      expect(find.text('Average trip length'), findsOneWidget);
      expect(find.text('12h 0m'), findsOneWidget);
      // Only the finished trip has a length, so only it is itemised.
      expect(find.text('Chitwan'), findsOneWidget);
      expect(find.text('Pokhara'), findsNothing);
    });

    testWidgets('Packed shows the items per trip', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final journeys = JourneyProvider();
      await tester.runAsync(
        () => journeys.addJourney(
          Journey(
            destination: 'Pokhara',
            origin: 'Kathmandu',
            startTime: DateTime(2024, 3, 1),
            items: ['Boots', 'Jacket', 'Map', 'Torch', 'Rope'],
          ),
        ),
      );

      await tester.pumpWidget(
        ChangeNotifierProvider<JourneyProvider>.value(
          value: journeys,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(
              body: JourneyStatSheet(stat: JourneyStat.packed),
            ),
          ),
        ),
      );
      await settleUi(tester);

      expect(find.text('Items packed'), findsOneWidget);
      expect(find.text('5 across every trip'), findsOneWidget);
      expect(find.text('Pokhara'), findsOneWidget);
      // Long lists are abbreviated rather than pushing the sheet off screen.
      expect(find.textContaining('+1'), findsOneWidget);
    });

    testWidgets('an average with no finished trips explains itself', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final journeys = JourneyProvider();
      await tester.runAsync(
        () => journeys.addJourney(
          Journey(
            destination: 'Pokhara',
            origin: 'Kathmandu',
            startTime: DateTime(2024, 3, 1),
          ),
        ),
      );

      await tester.pumpWidget(
        ChangeNotifierProvider<JourneyProvider>.value(
          value: journeys,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(
              body: JourneyStatSheet(stat: JourneyStat.averageTime),
            ),
          ),
        ),
      );
      await settleUi(tester);

      // An unfinished trip has no length, so including it would be a fiction.
      expect(
        find.text('An average needs at least one finished trip.'),
        findsOneWidget,
      );
    });
  });
}
