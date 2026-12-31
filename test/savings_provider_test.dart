import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/savings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/services/storage_service.dart';

import 'visual_smoke_test.dart' show initTestStorage;

SavingsGoal _goal({
  String id = 'goal-1',
  String name = 'Rainy day',
  SavingsPeriod period = SavingsPeriod.month,
  double target = 1000,
  bool isActive = true,
  DateTime? updatedAt,
}) {
  return SavingsGoal(
    id: id,
    name: name,
    period: period,
    targetAmount: target,
    isActive: isActive,
    createdAt: DateTime(2024, 1, 1),
    updatedAt: updatedAt ?? DateTime(2024, 1, 2),
  );
}

Expense _expense(
  double amount, {
  required DateTime date,
  String? journeyId,
  String? paidBy,
  String description = 'Test expense',
}) {
  return Expense(
    amount: amount,
    category: ExpenseCategory.food,
    description: description,
    date: date,
    journeyId: journeyId,
    paidByParticipantId: paidBy,
  );
}

Income _income(double amount, {required DateTime date}) {
  return Income(
    amount: amount,
    category: 'salary',
    description: 'Test income',
    date: date,
  );
}

Future<SavingsProvider> _loaded() async {
  final provider = SavingsProvider();
  await provider.load();
  return provider;
}

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    await StorageService().clear();
  });

  group('the provider stores goals in their own box', () {
    test('a saved goal is readable after a fresh load', () async {
      final writer = await _loaded();
      await writer.saveGoal(
        _goal(name: 'Trip fund', period: SavingsPeriod.year, target: 40000),
      );

      final reader = await _loaded();
      final goal = reader.activeGoalFor(SavingsPeriod.year);

      expect(goal, isNotNull);
      expect(goal!.name, 'Trip fund');
      expect(goal.targetAmount, 40000);
      expect(goal.period, SavingsPeriod.year);
    });

    test('deleting a goal removes it from storage', () async {
      final provider = await _loaded();
      await provider.saveGoal(_goal());

      expect(await provider.deleteGoal('goal-1'), isTrue);
      expect(provider.activeGoalFor(SavingsPeriod.month), isNull);

      final reader = await _loaded();
      expect(reader.goals, isEmpty);
    });

    test(
      'editing the same goal updates it instead of adding a second',
      () async {
        final provider = await _loaded();
        await provider.saveGoal(_goal(name: 'Rainy day'));

        final edited = provider
            .activeGoalFor(SavingsPeriod.month)!
            .copyWith(name: 'Rainy year', targetAmount: 5000);
        await provider.saveGoal(edited);

        expect(provider.goals.length, 1);
        expect(provider.activeGoalFor(SavingsPeriod.month)!.name, 'Rainy year');
        expect(provider.activeGoalFor(SavingsPeriod.month)!.targetAmount, 5000);
      },
    );
  });

  group('one active goal per period', () {
    test('adding a second goal for a period deactivates the first', () async {
      final provider = await _loaded();
      await provider.saveGoal(_goal(id: 'day-a', name: 'Old day'));
      await provider.saveGoal(_goal(id: 'day-b', name: 'New day'));

      final active = provider.activeGoalFor(SavingsPeriod.month);
      expect(active!.id, 'day-b');
      expect(provider.goals.length, 2);
      expect(
        provider.goals.firstWhere((g) => g.id == 'day-a').isActive,
        isFalse,
        reason: 'the replaced goal still exists, but is no longer active',
      );
    });

    test('another period is untouched by a replacement', () async {
      final provider = await _loaded();
      await provider.saveGoal(
        _goal(id: 'day', period: SavingsPeriod.day, name: 'Daily'),
      );
      await provider.saveGoal(
        _goal(id: 'month-a', period: SavingsPeriod.month, name: 'Month A'),
      );
      await provider.saveGoal(
        _goal(id: 'month-b', period: SavingsPeriod.month, name: 'Month B'),
      );

      expect(provider.activeGoalFor(SavingsPeriod.day)!.id, 'day');
      expect(provider.activeGoalFor(SavingsPeriod.month)!.id, 'month-b');
      expect(provider.activeGoalFor(SavingsPeriod.year), isNull);
    });

    test(
      'an inactive goal can be stored without replacing the active one',
      () async {
        final provider = await _loaded();
        await provider.saveGoal(_goal(id: 'active', name: 'Active'));
        await provider.saveGoal(
          _goal(id: 'paused', name: 'Paused', isActive: false),
        );

        expect(provider.activeGoalFor(SavingsPeriod.month)!.id, 'active');
        expect(provider.goals.length, 2);
      },
    );

    test('the replacement survives a reload', () async {
      final writer = await _loaded();
      await writer.saveGoal(_goal(id: 'first', name: 'First'));
      await writer.saveGoal(_goal(id: 'second', name: 'Second'));

      final reader = await _loaded();
      expect(reader.activeGoalFor(SavingsPeriod.month)!.id, 'second');
      expect(reader.goals.firstWhere((g) => g.id == 'first').isActive, isFalse);
    });
  });

  group('net saved for a window', () {
    test('income minus expenses, and nothing outside the window', () async {
      final provider = TransactionProvider();
      await provider.initialize();

      await provider.addTransaction(_income(1000, date: DateTime(2024, 1, 5)));
      await provider.addTransaction(_expense(300, date: DateTime(2024, 1, 20)));
      await provider.addTransaction(
        _expense(
          200,
          date: DateTime(2023, 12, 31),
          description: 'Before start',
        ),
      );
      await provider.addTransaction(
        _expense(500, date: DateTime(2024, 2, 1), description: 'At the end'),
      );

      expect(provider.netForWindow(DateTime(2024, 1), DateTime(2024, 2)), 700);
    });

    test('a transaction exactly at the start is inside the period', () async {
      final provider = TransactionProvider();
      await provider.initialize();

      await provider.addTransaction(
        _expense(100, date: DateTime(2024, 1, 1), description: 'At start'),
      );

      expect(provider.netForWindow(DateTime(2024, 1), DateTime(2024, 2)), -100);
    });

    test('another participant trip expense is not my saving', () async {
      final provider = TransactionProvider();
      await provider.initialize();
      provider.setLocalParticipant('trip-1', 'me');

      await provider.addTransaction(_income(1000, date: DateTime(2024, 1, 5)));
      await provider.addTransaction(
        _expense(
          100,
          date: DateTime(2024, 1, 6),
          journeyId: 'trip-1',
          paidBy: 'me',
          description: 'My boat',
        ),
      );
      await provider.addTransaction(
        _expense(
          800,
          date: DateTime(2024, 1, 7),
          journeyId: 'trip-1',
          paidBy: 'someone-else',
          description: 'Their boat',
        ),
      );

      expect(provider.netForWindow(DateTime(2024, 1), DateTime(2024, 2)), 900);
    });

    test('the period window feeds the same answer to progress', () async {
      final provider = TransactionProvider();
      await provider.initialize();
      await provider.addTransaction(_income(1200, date: DateTime(2024, 1, 3)));
      await provider.addTransaction(_expense(200, date: DateTime(2024, 1, 4)));

      final goal = _goal(target: 2000, period: SavingsPeriod.month);
      final window = goal.period.window(DateTime(2024, 1, 15));
      final saved = provider.netForWindow(window.start, window.end);
      final progress = SavingsProgress.forGoal(
        goal,
        saved: saved,
        now: DateTime(2024, 1, 15),
      );

      expect(progress.saved, 1000);
      expect(progress.percent, 50);
    });
  });
}
