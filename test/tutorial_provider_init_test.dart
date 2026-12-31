import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/services/storage_service.dart';

import 'visual_smoke_test.dart' show initTestStorage;

/// Home mounts a provider with `initializeIfNeeded()`: the remount back to the
/// real app after a practice session must not re-read and re-notify, or
/// `HomeWidgetRefresh` schedules a home-widget write after the isolation
/// baseline. `initialize()` stays a real reload for imports, restores and
/// tests that write behind the provider's back.
void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await initTestStorage();
  });

  setUp(() async {
    await StorageService().clear();
    await StorageService.practice().clearPractice();
  });

  tearDown(() async {
    await StorageService.practice().clearPractice();
  });

  group('initialize() stays a real reload', () {
    test(
      'TransactionProvider picks up a row written after the first load',
      () async {
        final provider = TransactionProvider();
        addTearDown(provider.dispose);
        var notifications = 0;
        provider.addListener(() => notifications++);

        await provider.initialize();
        expect(provider.isInitialized, isTrue);
        final afterFirstLoad = notifications;
        final loaded = provider.transactions.length;
        expect(afterFirstLoad, greaterThan(0));

        await StorageService().addTransaction(
          Expense(
            amount: 12,
            category: ExpenseCategory.food,
            description: 'Written after the first load',
            date: DateTime.now(),
          ),
        );

        await provider.initialize();
        expect(provider.transactions.length, loaded + 1);
        expect(notifications, greaterThan(afterFirstLoad));
      },
    );

    test(
      'JourneyProvider picks up a journey written after the first load',
      () async {
        final provider = JourneyProvider();
        addTearDown(provider.dispose);
        var notifications = 0;
        provider.addListener(() => notifications++);

        await provider.initialize();
        final afterFirstLoad = notifications;
        final loaded = provider.journeys.length;

        await StorageService().addJourney(
          Journey(destination: 'Pokhara', origin: 'Kathmandu'),
        );

        await provider.initialize();
        expect(provider.journeys.length, loaded + 1);
        expect(notifications, greaterThan(afterFirstLoad));
      },
    );

    test(
      'ChecklistProvider picks up a pack written after the first load',
      () async {
        final provider = ChecklistProvider();
        addTearDown(provider.dispose);
        var notifications = 0;
        provider.addListener(() => notifications++);

        await provider.initialize();
        final afterFirstLoad = notifications;
        final loaded = provider.checklists.length;

        await StorageService().addChecklist(
          Checklist(name: 'Packing', description: ''),
        );

        await provider.initialize();
        expect(provider.checklists.length, loaded + 1);
        expect(notifications, greaterThan(afterFirstLoad));
      },
    );
  });

  group('initializeIfNeeded() skips after a successful load', () {
    test('TransactionProvider', () async {
      final provider = TransactionProvider();
      addTearDown(provider.dispose);
      var notifications = 0;
      provider.addListener(() => notifications++);

      await provider.initializeIfNeeded();
      final afterFirstLoad = notifications;
      final loaded = provider.transactions.length;

      await StorageService().addTransaction(
        Expense(
          amount: 12,
          category: ExpenseCategory.food,
          description: 'Written after the mount load',
          date: DateTime.now(),
        ),
      );

      await provider.initializeIfNeeded();
      expect(notifications, afterFirstLoad);
      expect(provider.transactions.length, loaded);

      // The explicit path still sees the row.
      await provider.initialize();
      expect(provider.transactions.length, loaded + 1);
    });

    test('JourneyProvider', () async {
      final provider = JourneyProvider();
      addTearDown(provider.dispose);
      var notifications = 0;
      provider.addListener(() => notifications++);

      await provider.initializeIfNeeded();
      final afterFirstLoad = notifications;
      final loaded = provider.journeys.length;

      await StorageService().addJourney(
        Journey(destination: 'Pokhara', origin: 'Kathmandu'),
      );

      await provider.initializeIfNeeded();
      expect(notifications, afterFirstLoad);
      expect(provider.journeys.length, loaded);
    });

    test('ChecklistProvider', () async {
      final provider = ChecklistProvider();
      addTearDown(provider.dispose);
      var notifications = 0;
      provider.addListener(() => notifications++);

      await provider.initializeIfNeeded();
      final afterFirstLoad = notifications;
      final loaded = provider.checklists.length;

      await StorageService().addChecklist(
        Checklist(name: 'Packing', description: ''),
      );

      await provider.initializeIfNeeded();
      expect(notifications, afterFirstLoad);
      expect(provider.checklists.length, loaded);
    });

    test('a same-frame double call loads once', () async {
      final single = TransactionProvider();
      addTearDown(single.dispose);
      var singleNotifications = 0;
      single.addListener(() => singleNotifications++);
      await single.initialize();

      final doubled = TransactionProvider();
      addTearDown(doubled.dispose);
      var doubledNotifications = 0;
      doubled.addListener(() => doubledNotifications++);
      await Future.wait([
        doubled.initializeIfNeeded(),
        doubled.initializeIfNeeded(),
      ]);

      expect(doubledNotifications, singleNotifications);
    });
  });

  group('a practice provider follows the same contract', () {
    test('initializeIfNeeded skips, initialize reloads', () async {
      final practice = StorageService.practice();
      final provider = TransactionProvider(storage: practice);
      addTearDown(provider.dispose);
      var notifications = 0;
      provider.addListener(() => notifications++);

      await provider.initializeIfNeeded();
      final afterFirstLoad = notifications;
      final loaded = provider.transactions.length;

      await practice.addTransaction(
        Expense(
          amount: 9,
          category: ExpenseCategory.food,
          description: 'Practice row',
          date: DateTime.now(),
        ),
      );

      await provider.initializeIfNeeded();
      expect(notifications, afterFirstLoad);
      expect(provider.transactions.length, loaded);

      await provider.initialize();
      expect(provider.transactions.length, loaded + 1);
    });
  });
}
