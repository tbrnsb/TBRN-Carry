import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/services/storage_service.dart';

import 'visual_smoke_test.dart' show initTestStorage;

/// J5: the save-time rules that turn the start/end a user enters into a
/// status, and keep a completed journey out of the active slot.
void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  Future<Journey> create({required DateTime start, DateTime? end}) async {
    final provider = JourneyProvider();
    addTearDown(provider.dispose);
    return provider.startJourney(
      destination: 'Pokhara',
      origin: 'Kathmandu',
      plannedStart: start,
      plannedEnd: end,
    );
  }

  test('a journey entirely in the past is saved completed', () async {
    final start = DateTime(2026, 10, 18, 8);
    final end = DateTime(2026, 10, 20, 18);

    final journey = await create(start: start, end: end);

    expect(journey.completed, isTrue);
    expect(journey.endTime, end);
    expect(journey.plannedEndTime, end);
    expect(journey.status, JourneyStatus.completed);
  });

  test('a journey that has not started reads upcoming', () async {
    final now = DateTime.now();
    final start = now.add(const Duration(days: 1));
    final end = now.add(const Duration(days: 4));

    final journey = await create(start: start, end: end);

    expect(journey.completed, isFalse);
    expect(journey.endTime, isNull);
    expect(journey.plannedEndTime, end);
    expect(journey.status, JourneyStatus.upcoming);
  });

  test('a journey between its dates reads active', () async {
    final now = DateTime.now();
    final start = now.subtract(const Duration(days: 1));
    final end = now.add(const Duration(days: 1));

    final journey = await create(start: start, end: end);

    expect(journey.completed, isFalse);
    expect(journey.endTime, isNull);
    expect(journey.plannedEndTime, end);
    expect(journey.status, JourneyStatus.active);
  });

  test('a past start with no end is the plain active journey', () async {
    final journey = await create(
      start: DateTime.now().subtract(const Duration(hours: 2)),
    );

    expect(journey.completed, isFalse);
    expect(journey.endTime, isNull);
    expect(journey.plannedEndTime, isNull);
    expect(journey.status, JourneyStatus.active);
  });

  test('an end before the start is refused rather than saved', () async {
    final start = DateTime.now().subtract(const Duration(hours: 2));

    final journey = await create(
      start: start,
      end: start.subtract(const Duration(hours: 1)),
    );

    expect(journey.plannedEndTime, isNull);
    expect(journey.endTime, isNull);
    expect(journey.status, JourneyStatus.active);
  });

  test('a completed journey never occupies the active slot', () async {
    final provider = JourneyProvider();
    addTearDown(provider.dispose);
    final completed = await provider.startJourney(
      destination: 'Pokhara',
      origin: 'Kathmandu',
      plannedStart: DateTime(2026, 9, 1, 8),
      plannedEnd: DateTime(2026, 9, 2, 8),
    );
    final running = await provider.startJourney(
      destination: 'Chitwan',
      origin: 'Kathmandu',
      plannedStart: DateTime.now().subtract(const Duration(hours: 1)),
    );

    expect(completed.status, JourneyStatus.completed);
    expect(provider.activeJourney?.id, running.id);
  });

  test('when every journey is completed there is no active one', () async {
    final provider = JourneyProvider();
    addTearDown(provider.dispose);
    await provider.startJourney(
      destination: 'Pokhara',
      origin: 'Kathmandu',
      plannedStart: DateTime(2026, 9, 1, 8),
      plannedEnd: DateTime(2026, 9, 2, 8),
    );

    expect(provider.activeJourney, isNull);
  });

  test(
    'an expense inside a completed trip counts for trip and month',
    () async {
      final now = DateTime.now();
      final month = DateTime(now.year, now.month - 1);
      final journeys = JourneyProvider();
      addTearDown(journeys.dispose);
      final trip = await journeys.startJourney(
        destination: 'Pokhara',
        origin: 'Kathmandu',
        plannedStart: DateTime(month.year, month.month, 10, 8),
        plannedEnd: DateTime(month.year, month.month, 12, 18),
      );
      expect(trip.status, JourneyStatus.completed);

      final transactions = TransactionProvider();
      addTearDown(transactions.dispose);
      await transactions.initialize();
      await transactions.loadTransactionsForMonth(month.year, month.month);

      final spentAt = DateTime(month.year, month.month, 11, 13);
      expect(
        trip.containsDate(spentAt),
        isTrue,
        reason: 'the expense date has to be inside the recorded trip',
      );
      await transactions.addTransaction(
        Expense(
          amount: 450,
          category: ExpenseCategory.food,
          description: 'Thali',
          date: spentAt,
          journeyId: trip.id,
        ),
      );

      // The month's balance moved, and the trip's own spend — read back through
      // the same live query the detail screen uses — includes it.
      expect(transactions.balance, -450);
      final live = await StorageService().getLiveTransactionsByJourney(trip.id);
      expect(live.single.amount, 450);
    },
  );
}
