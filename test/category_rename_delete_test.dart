import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/budget_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/services/storage_service.dart';

import 'visual_smoke_test.dart' show initTestStorage;

/// Category rename and delete, at the storage/model boundary.
///
/// These are the rules the screens call into but do not own: a rename keeps the
/// id and every old row follows the new label; a delete moves rows to Other of
/// the same direction and removes that category's budgets. Tested here rather
/// than through a widget so a failure names the rule, not a tap.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
    CategoryRegistry.setCustomCategories(const []);
  });

  tearDown(() {
    CategoryRegistry.setCustomCategories(const []);
  });

  Expense coffeeExpense({
    String? id,
    String name = 'Coffee',
    DateTime? deletedAt,
  }) {
    return Expense(
      id: id,
      amount: 120,
      category: ExpenseCategory.other,
      description: 'Latte',
      customCategoryName: name,
      customCategoryId: 'custom:${name.toLowerCase()}',
      date: DateTime.now(),
      deletedAt: deletedAt,
    );
  }

  group('rename', () {
    test('an existing transaction reads the new name and keeps the id', () async {
      await StorageService().addCustomCategory(
        const CustomCategory(name: 'Coffee'),
      );

      final provider = TransactionProvider();
      await provider.initialize();
      addTearDown(provider.dispose);
      await provider.addTransaction(coffeeExpense());

      await StorageService().updateCustomCategory(
        currentName: 'Coffee',
        updated: const CustomCategory(name: 'Brew'),
      );
      await provider.loadRecentCustomCategories();

      final stored = (await StorageService().getAllTransactions()).single;
      expect(stored.customCategoryId, 'custom:coffee');
      expect(stored.effectiveCategoryName, 'Brew');
      expect(CategoryRegistry.metaById('custom:coffee')?.name, 'Brew');

      // The search/filter sees the same resolved category: a chip already
      // holding the stable id keeps matching, and the new label is searchable.
      expect(
        const TransactionSearchQuery(categories: {'expense:custom:coffee'})
            .matches(stored),
        isTrue,
      );
      expect(
        const TransactionSearchQuery(text: 'Brew').matches(stored),
        isTrue,
      );
    });

    test('a budget under the same id still resolves to the new name', () async {
      await StorageService().addCustomCategory(
        const CustomCategory(name: 'Coffee'),
      );
      SharedPreferences.setMockInitialValues({
        'budget_limit_cat:custom:coffee:month': 10000,
      });

      final provider = TransactionProvider();
      await provider.initialize();
      addTearDown(provider.dispose);

      await StorageService().updateCustomCategory(
        currentName: 'Coffee',
        updated: const CustomCategory(name: 'Brew'),
      );
      await provider.loadRecentCustomCategories();

      final budgets = BudgetProvider();
      await budgets.load();

      expect(CategoryRegistry.metaById('custom:coffee')?.name, 'Brew');
      expect(
        budgets.limitFor(label: 'custom:coffee', period: BudgetPeriod.month),
        100,
      );
    });

    test('a legacy budget key written under an old name moves to the id', () async {
      // The record a pre-stable build wrote after a rename: new name, old name
      // as an alias, no explicit id.
      await StorageService().addCustomCategory(
        const CustomCategory(name: 'Misc', aliases: ['Random']),
      );
      SharedPreferences.setMockInitialValues({
        'budget_limit_cat:custom:random:month': 25000,
      });

      final budgets = BudgetProvider();
      await budgets.load();
      final prefs = await SharedPreferences.getInstance();

      expect(
        prefs.containsKey('budget_limit_cat:custom:random:month'),
        isFalse,
      );
      expect(prefs.getInt('budget_limit_cat:custom:misc:month'), 25000);
      expect(
        budgets.limitFor(label: 'custom:misc', period: BudgetPeriod.month),
        250,
      );
    });

    test('several renames still resolve to one stable id', () async {
      await StorageService().addCustomCategory(
        const CustomCategory(name: 'Original'),
      );
      final provider = TransactionProvider();
      await provider.initialize();
      addTearDown(provider.dispose);
      await provider.addTransaction(coffeeExpense(name: 'Original'));

      await StorageService().updateCustomCategory(
        currentName: 'Original',
        updated: const CustomCategory(name: 'Middle'),
      );
      await provider.loadRecentCustomCategories();
      await StorageService().updateCustomCategory(
        currentName: 'Middle',
        updated: const CustomCategory(name: 'Final'),
      );
      await provider.loadRecentCustomCategories();

      final stored = (await StorageService().getAllTransactions()).single;
      expect(stored.customCategoryId, 'custom:original');
      expect(stored.effectiveCategoryName, 'Final');
    });
  });

  group('delete', () {
    test('moves expense and income rows to Other of their own type', () async {
      await StorageService().addCustomCategory(
        const CustomCategory(name: 'Coffee'),
      );
      await StorageService().addCustomCategory(
        const CustomCategory(name: 'Bonus', kind: CategoryKind.income),
      );

      final live = coffeeExpense(id: 'live');
      final trashed = coffeeExpense(id: 'trashed', deletedAt: DateTime.now());
      final income = Income(
        id: 'income',
        amount: 500,
        category: 'custom:bonus',
        description: 'Bonus',
        date: DateTime.now(),
      );
      await StorageService().addTransaction(live);
      await StorageService().addTransaction(trashed);
      await StorageService().addTransaction(income);

      final moved = await StorageService().deleteCustomCategory('Coffee');
      expect(
        moved,
        2,
        reason: 'the trashed row must not resurrect the category',
      );

      final afterDelete = await StorageService().getAllTransactions();
      final expenseAfter = afterDelete.whereType<Expense>().single;
      expect(expenseAfter.category, ExpenseCategory.other);
      expect(expenseAfter.customCategoryName, isNull);
      expect(expenseAfter.customCategoryId, isNull);
      expect(expenseAfter.effectiveCategoryName, 'Other');

      final trashedAfter =
          (await StorageService().getTrashedTransactions()).single;
      expect((trashedAfter as Expense).customCategoryName, isNull);
      expect(trashedAfter.customCategoryId, isNull);

      // The income category was NOT the one deleted.
      final incomeAfter = afterDelete.whereType<Income>().single;
      expect(incomeAfter.category, 'custom:bonus');
      expect(incomeAfter.effectiveCategoryName, 'Bonus');

      await StorageService().deleteCustomCategory('Bonus');
      final incomeMoved = (await StorageService().getAllTransactions())
          .whereType<Income>()
          .single;
      expect(incomeMoved.category, IncomeCategory.other.name);
      expect(incomeMoved.customCategoryName, isNull);
      expect(incomeMoved.customCategoryId, isNull);
      expect(incomeMoved.effectiveCategoryName, 'Other Income');
    });

    test(
      'a live provider reports Other immediately after a category delete',
      () async {
        await StorageService().addCustomCategory(
          const CustomCategory(name: 'Coffee'),
        );

        final provider = TransactionProvider();
        await provider.initialize();
        addTearDown(provider.dispose);
        await provider.addTransaction(coffeeExpense());

        // The row is live in the month view and reads the category's name.
        expect(provider.transactions.single.effectiveCategoryName, 'Coffee');

        await StorageService().deleteCustomCategory('Coffee');
        // What the category screen does after the storage rewrite. Without it
        // the provider kept the cached row and the UI kept the old label until
        // a month switch.
        await provider.refreshTransactions();

        final live = provider.transactions.single;
        expect(live.effectiveCategoryName, 'Other');
        expect(live.customCategoryName, isNull);
        expect(live.customCategoryId, isNull);
        expect(
          provider.balance,
          -120,
          reason: 'the rewrite changes the label, never the amount',
        );
      },
    );

    test('a deleted category stops counting in this month', () async {
      // The Categories screen counts live rows by effectiveCategoryName. A
      // delete rewrites those rows to Other in storage, so the old name has to
      // stop matching as soon as the provider has re-read — otherwise the count
      // would keep vouching for a category that no longer exists.
      await StorageService().addCustomCategory(
        const CustomCategory(name: 'Coffee'),
      );

      final provider = TransactionProvider();
      await provider.initialize();
      addTearDown(provider.dispose);
      await provider.addTransaction(coffeeExpense(id: 'one'));
      await provider.addTransaction(coffeeExpense(id: 'two'));

      int countCoffee() => provider
          .allLiveMyLedgerTransactions()
          .where((row) => row.effectiveCategoryName == 'Coffee')
          .length;

      expect(countCoffee(), 2);

      await StorageService().deleteCustomCategory('Coffee');
      await provider.refreshTransactions();

      expect(countCoffee(), 0);
      expect(
        provider.allLiveMyLedgerTransactions().where(
          (row) => row.effectiveCategoryName == 'Other',
        ),
        hasLength(2),
      );
    });

    test(
      'removes every budget for the category and keeps other budgets',
      () async {
        await StorageService().addCustomCategory(
          const CustomCategory(name: 'Coffee'),
        );
        SharedPreferences.setMockInitialValues({
          'budget_limit_cat:custom:coffee:month': 10000,
          'budget_limit_cat:custom:coffee:week': 3000,
          'budget_limit_cat:food:month': 50000,
          'budget_limit_trip:abc:month': 9000,
        });

        await StorageService().deleteCustomCategory('Coffee');
        final prefs = await SharedPreferences.getInstance();

        expect(
          prefs.containsKey('budget_limit_cat:custom:coffee:month'),
          isFalse,
        );
        expect(
          prefs.containsKey('budget_limit_cat:custom:coffee:week'),
          isFalse,
        );
        expect(prefs.getInt('budget_limit_cat:food:month'), 50000);
        expect(prefs.getInt('budget_limit_trip:abc:month'), 9000);
      },
    );

    test('a built-in cannot be deleted', () async {
      final before = CategoryRegistry.metaFor(ExpenseCategory.food);
      final moved = await StorageService().deleteCustomCategory('Food');

      expect(moved, 0);
      final after = CategoryRegistry.metaFor(ExpenseCategory.food);
      expect(after.id, before.id);
      expect(after.name, before.name);
      expect(await StorageService().getExpenseCategories(), isEmpty);
    });

    test(
      'a custom category named like a built-in leaves the built-in alone',
      () async {
        await StorageService().addCustomCategory(
          const CustomCategory(name: 'Food'),
        );
        await StorageService().addTransaction(
          Expense(
            amount: 10,
            category: ExpenseCategory.food,
            description: 'Lunch',
            date: DateTime.now(),
          ),
        );

        await StorageService().deleteCustomCategory('Food');

        final stored = (await StorageService().getAllTransactions()).single;
        expect((stored as Expense).category, ExpenseCategory.food);
        expect(stored.customCategoryName, isNull);
        expect(stored.effectiveCategoryName, 'Food');
      },
    );
  });

  group('migration', () {
    test('an old row with only a name gains the category id, once', () async {
      await StorageService().addCustomCategory(
        const CustomCategory(name: 'Coffee'),
      );
      await StorageService().addTransaction(
        Expense(
          id: 'legacy',
          amount: 70,
          category: ExpenseCategory.other,
          description: 'A coffee',
          customCategoryName: 'Coffee',
          date: DateTime.now(),
        ),
      );

      expect(await StorageService().migrateTransactionCategoryIds(), 1);
      final stored = (await StorageService().getAllTransactions()).single;
      expect(stored.customCategoryId, 'custom:coffee');
      expect(stored.effectiveCategoryName, 'Coffee');

      // Idempotent: nothing left to map.
      expect(await StorageService().migrateTransactionCategoryIds(), 0);
    });

    test('an alias is enough to map an old row', () async {
      await StorageService().addCustomCategory(
        const CustomCategory(name: 'Meals', aliases: ['Coffee']),
      );
      await StorageService().addTransaction(
        Expense(
          amount: 70,
          category: ExpenseCategory.other,
          description: 'A coffee',
          customCategoryName: 'Coffee',
          date: DateTime.now(),
        ),
      );

      expect(await StorageService().migrateTransactionCategoryIds(), 1);
      // The registry is populated by the provider in the app; publish here so the
      // label resolution is the real one rather than the snapshot fallback.
      CategoryRegistry.setCustomCategories(
        await StorageService().getCustomCategories(),
      );
      final stored = (await StorageService().getAllTransactions()).single;
      expect(stored.customCategoryId, 'custom:meals');
      expect(stored.effectiveCategoryName, 'Meals');
    });

    test('built-in rows are never given a custom id', () async {
      await StorageService().addCustomCategory(
        const CustomCategory(name: 'Coffee'),
      );
      await StorageService().addTransaction(
        Expense(
          amount: 10,
          category: ExpenseCategory.food,
          description: 'Lunch',
          date: DateTime.now(),
        ),
      );

      expect(await StorageService().migrateTransactionCategoryIds(), 0);
      final stored = (await StorageService().getAllTransactions()).single;
      expect(stored.customCategoryId, isNull);
    });

    test('an old backup restores, then maps names to ids on load', () async {
      final oldPayload = <String, dynamic>{
        'version': 1,
        'boxes': <String, dynamic>{
          'transactions': <String, dynamic>{
            'old-1': <String, dynamic>{
              'id': 'old-1',
              'amount': 95.0,
              'type': 'expense',
              'category': 'other',
              'description': 'Old coffee',
              'customCategoryName': 'Coffee',
              'date': '2026-03-04T00:00:00.000',
              'createdAt': '2026-03-04T00:00:00.000',
            },
          },
          'expense_categories': <String, dynamic>{'0': 'Coffee'},
        },
      };

      await StorageService().importBackup(oldPayload);

      // Loading the app through its own entry point is what runs the migration.
      final provider = TransactionProvider();
      await provider.initialize();
      addTearDown(provider.dispose);

      final stored = (await StorageService().getAllTransactions()).single;
      expect(stored.customCategoryId, 'custom:coffee');
      expect(stored.effectiveCategoryName, 'Coffee');
    });
  });
}
