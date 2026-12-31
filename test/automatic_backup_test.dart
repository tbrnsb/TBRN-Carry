import 'dart:convert';
import 'dart:io';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/screens/settings/automatic_backup_panel.dart';
import 'package:daily_companion/services/app_backup_service.dart';
import 'package:daily_companion/services/automatic_backup.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'visual_smoke_test.dart' show initTestStorage;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(initTestStorage);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  test('scheduled file restores with normal restore and excludes device permissions', () async {
    final temp = await Directory.systemTemp.createTemp('companion_auto');
    addTearDown(() => temp.delete(recursive: true));
    final storage = StorageService();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('theme', 'generic');
    await storage.addTransaction(
      Expense(
        amount: 50,
        category: ExpenseCategory.food,
        description: 'Breakfast',
        date: DateTime(2026, 12, 29),
      ),
    );
    final path = await AppBackupService.stageAutomatic(
      supportDirectory: () async => temp,
      temporaryDirectory: () async => temp,
    );
    final json =
        jsonDecode(await File(path).readAsString()) as Map<String, dynamic>;
    expect(json['preferences'], containsPair('theme', 'generic'));
    expect(json.toString(), isNot(contains('content://')));
    await storage.clear();
    final result = await AppBackupService.restore(
      json,
      supportDirectory: () async => temp,
    );
    expect(result.journeySummary, '1 transaction');
    final item = (await storage.getAllTransactions()).single;
    expect(item.description, 'Breakfast');
    expect(item.amount, 50);
    await File('${temp.path}/restore-rollback.json').writeAsString('pending');
    await expectLater(
      AppBackupService.stageAutomatic(
        supportDirectory: () async => temp,
        temporaryDirectory: () async => temp,
      ),
      throwsStateError,
    );
  });

  late Map<String, dynamic> state;
  late List<MethodCall> events;
  late bool cancel;
  late bool fail;
  setUp(() {
    state = {'enabled': false, 'frequency': 'DAILY'};
    events = [];
    cancel = false;
    fail = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(AutomaticBackup.channel, (call) async {
          events.add(call);
          if (call.method == 'disable') state = {'enabled': false};
          if (call.method == 'choose' && !cancel ||
              call.method == 'frequency' ||
              call.method == 'save') {
            state = {
              'enabled': true,
              'frequency': call.arguments ?? state['frequency'],
              'folder': 'My files/Companion',
              'last': fail ? 0 : 1798552000000,
              'next': 1798638400000,
              'failed': fail,
            };
          }
          return state;
        });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(AutomaticBackup.channel, null);
  });

  Future<void> open(WidgetTester t, {bool small = false}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(small ? 320 : 390, 740);
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          brightness: small ? Brightness.dark : Brightness.light,
        ),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(small ? 1.6 : 1)),
          child: child!,
        ),
        home: const Scaffold(
          body: SingleChildScrollView(
            padding: EdgeInsets.all(16),
            child: AutomaticBackupPanel(disabled: false),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, Finder find) async {
    await t.ensureVisible(find);
    await t.pumpAndSettle();
    await t.tap(find);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  }

  final toggle = find.byKey(const ValueKey('auto-backup-switch'));
  final confirm = find.byKey(const ValueKey('backup-confirm'));

  testWidgets('no permission request on open, dismiss, or cancelled picker', (
    t,
  ) async {
    await open(t);
    expect(events.map((e) => e.method), ['status']);
    await tap(t, toggle);
    expect(find.text('Daily'), findsOneWidget);
    await tap(t, find.text('Cancel'));
    expect(events.length, 1);
    cancel = true;
    await tap(t, toggle);
    await tap(t, confirm);
    expect(events.last.method, 'choose');
    expect(events.last.arguments, 'DAILY');
    expect(find.text('Schedule'), findsNothing);
  });

  testWidgets(
    'daily first save, weekly and monthly changes, manual backup and stop',
    (t) async {
      await open(t);
      await tap(t, toggle);
      await tap(t, confirm);
      expect(find.textContaining('Last verified'), findsOneWidget);
      for (final choice in ['Weekly', 'Monthly']) {
        await tap(t, find.text('Schedule'));
        await tap(t, find.text(choice));
        await tap(t, confirm);
        expect(events.last.method, 'frequency');
        expect(events.last.arguments, choice.toUpperCase());
        expect(find.textContaining('$choice · My files'), findsOneWidget);
      }
      await tap(t, find.text('Update file'));
      expect(events.last.method, 'save');
      await tap(t, toggle);
      expect(events.last.method, 'disable');
      expect(find.text('Schedule'), findsNothing);
    },
  );

  testWidgets('small dark phone, large type, folder failure and recovery', (
    t,
  ) async {
    await open(t, small: true);
    fail = true;
    await tap(t, toggle);
    await tap(t, confirm);
    expect(find.textContaining('No verified copy'), findsOneWidget);
    fail = false;
    await tap(t, find.text('Try again'));
    expect(find.textContaining('Last verified'), findsOneWidget);
  });
}
