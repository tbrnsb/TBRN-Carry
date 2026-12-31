import 'dart:async';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/transactions/add_expense_sheet.dart';
import 'package:daily_companion/screens/transactions/income_detail_screen.dart';
import 'package:daily_companion/services/location_insight_service.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/services/transaction_location_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:provider/provider.dart';

import 'transactions_hidden_save_test.dart' show settleUi, useTallPhone;
import 'visual_smoke_test.dart' show initTestStorage;

const _gps = MethodChannel('flutter.baseflow.com/geolocator');

Map<String, Object> _position({int age = 0, double accuracy = 8}) => {
  'latitude': 27.7172,
  'longitude': 85.3240,
  'timestamp': DateTime.now()
      .subtract(Duration(seconds: age))
      .millisecondsSinceEpoch,
  'accuracy': accuracy,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await initTestStorage();
  });
  setUp(() => StorageService().clear());
  tearDown(() => messenger.setMockMethodCallHandler(_gps, null));

  testWidgets(
    'From Money plan debits Kitchen exactly once and keeps the note',
    (tester) async {
      useTallPhone(tester);
      final ledger = TransactionProvider();
      final settings = SettingsProvider();
      final locations = LocationProvider();
      addTearDown(ledger.dispose);
      addTearDown(settings.dispose);
      addTearDown(locations.dispose);
      late final CategoryMeta kitchen;
      await tester.runAsync(() async {
        SharedPreferences.setMockInitialValues({});
        await settings.load();
        await locations.initialize();
        await ledger.initialize();
        await ledger.addTransaction(
          Income(amount: 80000, category: 'salary', description: 'Salary'),
        );
        kitchen = (await ledger.createTransactionCategory(
          const CustomCategory(
            name: 'Kitchen',
            iconKey: 'restaurant',
            colorValue: 0xffb54422,
          ),
        ))!;
        final s = ledger.money();
        await ledger.editPlan(s, (plan) {
          plan.groups['home'] = 'Home';
          plan.changeGroup('home', s.window.start, 1200000);
          plan.fundCategory(kitchen.id, 'home', s.window.start, 500000);
        });
      });
      final free = ledger.money().free;
      final saved = (await tester.runAsync(() async => Completer<void>()))!;
      ledger.addListener(() {
        if (!saved.isCompleted &&
            ledger.allLiveTransactions().whereType<Expense>().isNotEmpty) {
          saved.complete();
        }
      });
      messenger.setMockMethodCallHandler(_gps, (call) async => false);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: ledger),
            ChangeNotifierProvider.value(value: settings),
            ChangeNotifierProvider.value(value: locations),
            ChangeNotifierProvider(create: (_) => JourneyProvider()),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => AddExpenseSheet.show(context),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await settleUi(tester);
      await tester.enterText(find.byType(TextFormField).first, '500');
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'Rice and spices',
      );
      await tester.pump();
      expect(find.text('From Money plan'), findsOneWidget);
      await tester.ensureVisible(find.text('Kitchen').first);
      await tester.tap(find.text('Kitchen').first);
      await settleUi(tester);
      expect(
        find.byKey(ValueKey('category-selected-${kitchen.id}')),
        findsOneWidget,
      );
      expect(find.textContaining('After purchase ·'), findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(find.text('Save expense'));
      });
      for (var i = 0; i < 90 && !saved.isCompleted; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump(const Duration(milliseconds: 30));
      }
      await settleUi(tester);
      expect(saved.isCompleted, isTrue);
      expect(ledger.money().free, free);
      expect(ledger.money().categories[kitchen.id]!.left, 450000);
      expect(ledger.money().groupHeld('home'), 1150000);
      expect(ledger.money().purchases.single.description, 'Rice and spices');
      final reloaded = TransactionProvider();
      await tester.runAsync(reloaded.initialize);
      expect(reloaded.money().categories[kitchen.id]!.left, 450000);
      reloaded.dispose();
    },
  );

  test('permission denied never requests a fix or a new permission', () async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(_gps, (call) async {
      calls.add(call.method);
      return call.method == 'isLocationServiceEnabled' ? true : 0;
    });
    expect(await TransactionLocationService.capturePosition(), isNull);
    expect(calls, ['isLocationServiceEnabled', 'checkPermission']);
  });

  test(
    'stale or imprecise cache cannot substitute for a missing fix',
    () async {
      for (final cache in [_position(age: 60), _position(accuracy: 250)]) {
        messenger.setMockMethodCallHandler(
          _gps,
          (call) async => switch (call.method) {
            'isLocationServiceEnabled' => true,
            'checkPermission' => 2,
            'getLastKnownPosition' => cache,
            _ => throw MissingPluginException(call.method),
          },
        );
        expect(await TransactionLocationService.capturePosition(), isNull);
      }
    },
  );

  test(
    'the last purchase never triggers a suggestion for a different place',
    () {
      final history = [
        for (int i = 0; i < 5; i++)
          Expense(
            amount: 10,
            category: ExpenseCategory.food,
            description: 'Lunch',
            latitude: 27.7,
            longitude: 85.3,
          ),
        Expense(
          amount: 250,
          category: ExpenseCategory.travel,
          description: 'Bus',
          latitude: 28.2,
          longitude: 84.9,
        ),
      ];
      expect(
        TransactionLocationService.clusterAfterSave(
          transactions: history,
          savedLocations: [],
          transactionId: history.last.id,
        ),
        isNull,
      );
      expect(
        TransactionLocationService.clusterAfterSave(
          transactions: history,
          savedLocations: [],
          transactionId: history.first.id,
        )?.transactionCount,
        5,
      );
    },
  );

  for (final income in [false, true]) {
    final type = income ? 'income' : 'expense';
    testWidgets(
      'a nearby $type saves first and links only after confirmation',
      (tester) async {
        useTallPhone(tester);
        final place = Location(
          name: 'Tea house',
          latitude: 27.7172,
          longitude: 85.3240,
          description: '',
        );
        final ledger = TransactionProvider();
        final locations = LocationProvider();
        final settings = SettingsProvider();
        addTearDown(ledger.dispose);
        addTearDown(locations.dispose);
        addTearDown(settings.dispose);

        late final Completer<void> saved, located, linked;
        late final Completer<Map<String, Object>> position;
        await tester.runAsync(() async {
          await StorageService().addLocation(place);
          await locations.initialize();
          await ledger.initialize();
          await settings.load();
          saved = Completer();
          located = Completer();
          linked = Completer();
          position = Completer();
        });
        ledger.addListener(() {
          final row = ledger.allLiveTransactions().firstOrNull;
          if (row == null) return;
          if (!saved.isCompleted) saved.complete();
          if (row.hasCoordinates && !located.isCompleted) located.complete();
          if (row.locationId != null && !linked.isCompleted) linked.complete();
        });
        // Expense uses fresh GPS, income simulates a poor indoor signal.
        messenger.setMockMethodCallHandler(_gps, (call) async {
          switch (call.method) {
            case 'isLocationServiceEnabled':
              return true;
            case 'checkPermission':
              return 2;
            case 'getCurrentPosition':
              if (income) throw PlatformException(code: 'no-fix');
              return position.future;
            case 'getLastKnownPosition':
              return position.future;
            default:
              throw MissingPluginException(call.method);
          }
        });
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider.value(value: ledger),
              ChangeNotifierProvider.value(value: locations),
              ChangeNotifierProvider.value(value: settings),
              ChangeNotifierProvider(create: (_) => JourneyProvider()),
            ],
            child: MaterialApp(
              theme: AppTheme.dark(),
              home: Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: TextButton(
                      onPressed: () {
                        if (income) {
                          IncomeEditSheet.show(context: context);
                        } else {
                          AddExpenseSheet.show(context);
                        }
                      },
                      child: const Text('Open'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await settleUi(tester);
        await tester.enterText(find.byType(TextFormField).first, '350');
        await tester.pump();

        const timeout = Duration(seconds: 2);
        await tester.runAsync(() async {
          await tester.tap(find.text('Save $type'));
          await saved.future.timeout(timeout);
        });
        await settleUi(tester);
        expect(find.text('Save $type'), findsNothing);
        expect(ledger.allLiveTransactions().single.locationId, isNull);
        await tester.runAsync(() async {
          position.complete(_position());
          await located.future.timeout(timeout);
        });
        await settleUi(tester);
        expect(find.text('Are you at Tea house?'), findsOneWidget);
        expect(ledger.allLiveTransactions().single.locationId, isNull);
        await tester.runAsync(() async {
          await tester.tap(find.text('Link place'));
          await linked.future.timeout(timeout);
        });
        await settleUi(tester);
        final row = ledger.allLiveTransactions().single;
        expect(row.locationId, place.id);
        expect(StorageService().getTransaction(row.id)?.locationId, place.id);
        expect(row.amount, 350);
        expect(LocationInsightService.isCheckpointDeclined(place.id), isFalse);
      },
    );
  }
}
