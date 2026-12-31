@Tags(['serial'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/models/home_widget_snapshot.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/services/home_widget_service.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/tutorial/practice_mode.dart';

import 'visual_smoke_test.dart' show initTestStorage;

class _FakePlatform implements HomeWidgetPlatform {
  final List<String> saved = [];
  int updates = 0;
  bool fail = false;

  @override
  Future<void> saveSnapshot(String json) async {
    if (fail) throw StateError('channel down');
    saved.add(json);
  }

  @override
  Future<void> updateWidgets() async {
    if (fail) throw StateError('channel down');
    updates++;
  }
}

typedef _Providers = ({
  TransactionProvider transactions,
  JourneyProvider journeys,
  ChecklistProvider checklists,
  SettingsProvider settings,
});

Future<_Providers> _providers() async {
  final settings = SettingsProvider();
  await settings.load();
  await settings.setThemeMode(ThemeMode.light);
  final transactions = TransactionProvider();
  await transactions.initialize();
  final journeys = JourneyProvider();
  await journeys.initialize();
  final checklists = ChecklistProvider();
  await checklists.initialize();
  return (
    transactions: transactions,
    journeys: journeys,
    checklists: checklists,
    settings: settings,
  );
}

HomeWidgetService _service(
  _Providers providers,
  _FakePlatform platform,
  Directory dir, {
  Duration debounce = const Duration(seconds: 30),
}) {
  return HomeWidgetService(
    transactions: providers.transactions,
    journeys: providers.journeys,
    checklists: providers.checklists,
    settings: providers.settings,
    platform: platform,
    supportDirectory: () async => dir,
    debounce: debounce,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  test(
    'save and update run once, with the chart paths in the snapshot',
    timeout: const Timeout(Duration(minutes: 2)),
    () async {
      final providers = await _providers();
      await providers.transactions.addTransaction(
        Expense(
          amount: 42,
          category: ExpenseCategory.food,
          description: 'Lunch',
          date: DateTime.now(),
        ),
      );
      final platform = _FakePlatform();
      final dir = Directory.systemTemp.createTempSync('widget_service');
      addTearDown(() => dir.deleteSync(recursive: true));
      final service = _service(providers, platform, dir);

      await service.refresh();

      expect(platform.saved, hasLength(1));
      expect(platform.updates, 1);
      final json = jsonDecode(platform.saved.single) as Map<String, dynamic>;
      expect(json['donutPath'], isNotNull);
      expect(json['sparklinePath'], isNotNull);
      expect(json['nudgeGraphPath'], isNotNull);
      expect(json['nudgeCoinPath'], isNotNull);
      for (final key in [
        'graphRankSmallPath',
        'graphDailySmallPath',
        'graphBalanceSmallPath',
        'graphHeatmapSmallPath',
        'graphRankLargePath',
        'graphDailyLargePath',
        'graphBalanceLargePath',
        'graphHeatmapLargePath',
      ]) {
        expect(json[key], isNotNull, reason: '$key was not published');
        final file = File(json[key] as String);
        expect(file.existsSync(), isTrue, reason: '$key points at no file');
        expect(file.readAsBytesSync().take(4), [0x89, 0x50, 0x4E, 0x47]);
      }
      expect(
        (json['graphDailyIn'] as List).length,
        (json['graphDailyOut'] as List).length,
      );
      expect(json['graphFilter'], 'all');
      expect(json['currencySymbol'], 'Rs. ');
      expect(json['currencySymbolAfter'], isFalse);
      expect(File(json['donutPath'] as String).existsSync(), isTrue);
      expect(File(json['sparklinePath'] as String).existsSync(), isTrue);
      expect(File(json['nudgeGraphPath'] as String).existsSync(), isTrue);
      expect(File(json['nudgeCoinPath'] as String).existsSync(), isTrue);
      expect(File(json['nudgeGraphPath'] as String).readAsBytesSync().take(4), [
        0x89,
        0x50,
        0x4E,
        0x47,
      ], reason: 'the nudge strip is a real PNG, not an empty file');
      expect(json['nudgeVoice'], 'sassy');
      expect(json['nudgeMood'], isA<String>());
      expect(json['nudgeAccent'], startsWith('#'));
      // The Overview widget carries the month shape and the role colours it
      // paints from.
      expect(json['monthLabel'], isNotEmpty);
      expect(json['monthSpent'], 42);
      expect(json['monthIncome'], 0);
      expect(json['monthWeeks'], hasLength(4));
      expect(json['daysLeft'], isA<int>());
      expect(json['dailyAverage'], isA<num>());

      // The widget wears the APP theme, so a palette change re-themes the card.
      // These three keys are the contract with the Kotlin providers.
      final scheme = providers.settings.activeTheme.colorScheme;
      final theme = json['theme'] as Map<String, dynamic>;
      expect(theme['background'], homeWidgetHex(scheme.surfaceContainerLowest));
      expect(theme['foreground'], homeWidgetHex(scheme.onSurface));
      expect(theme['accent'], homeWidgetHex(scheme.primary));
      expect(theme['secondary'], startsWith('#'));
      expect(theme['line'], startsWith('#'));
      expect(theme['money'], startsWith('#'));
      expect(theme['trip'], startsWith('#'));

      final donut = File(json['donutPath'] as String);
      final sparkline = File(json['sparklinePath'] as String);
      final nudge = File(json['nudgeGraphPath'] as String);
      final coin = File(json['nudgeCoinPath'] as String);
      final graphRank = File(json['graphRankSmallPath'] as String);
      final donutTime = donut.lastModifiedSync();
      final sparklineTime = sparkline.lastModifiedSync();
      final nudgeTime = nudge.lastModifiedSync();
      final coinTime = coin.lastModifiedSync();
      final graphRankTime = graphRank.lastModifiedSync();

      // Second refresh: the snapshot is published again, but the PNGs are reused
      // because the data and theme did not change.
      await service.refresh();
      expect(platform.saved, hasLength(2));
      expect(platform.updates, 2);
      expect(donut.lastModifiedSync(), donutTime);
      expect(sparkline.lastModifiedSync(), sparklineTime);
      expect(nudge.lastModifiedSync(), nudgeTime);
      expect(coin.lastModifiedSync(), coinTime);
      expect(graphRank.lastModifiedSync(), graphRankTime);

      service.dispose();
    },
  );

  test(
    'a theme change rewrites the nudge strip in the new colours',
    timeout: const Timeout(Duration(minutes: 2)),
    () async {
      final providers = await _providers();
      await providers.transactions.addTransaction(
        Expense(
          amount: 42,
          category: ExpenseCategory.food,
          description: 'Lunch',
          date: DateTime.now(),
        ),
      );
      final platform = _FakePlatform();
      final dir = Directory.systemTemp.createTempSync('widget_theme');
      addTearDown(() => dir.deleteSync(recursive: true));
      final service = _service(providers, platform, dir);

      await service.refresh();
      final first = jsonDecode(platform.saved.last) as Map<String, dynamic>;
      final nudgeFile = File(first['nudgeGraphPath'] as String);
      final lightBytes = nudgeFile.readAsBytesSync();

      await providers.settings.setThemeMode(ThemeMode.dark);
      await service.refresh();
      final second = jsonDecode(platform.saved.last) as Map<String, dynamic>;
      final darkBytes = File(second['nudgeGraphPath'] as String)
          .readAsBytesSync();

      expect(darkBytes, isNot(lightBytes));
      expect(darkBytes.take(4), [0x89, 0x50, 0x4E, 0x47]);
      service.dispose();
    },
  );

  test('practice mode suppresses every widget write', () async {
    final providers = await _providers();
    final platform = _FakePlatform();
    final dir = Directory.systemTemp.createTempSync('widget_practice');
    addTearDown(() => dir.deleteSync(recursive: true));
    final service = _service(providers, platform, dir);
    PracticeMode.suppressed = 0;
    PracticeMode.active = true;
    addTearDown(() => PracticeMode.active = false);

    await service.refresh();

    expect(platform.saved, isEmpty);
    expect(platform.updates, 0);
    expect(PracticeMode.suppressed, 1);
    expect(Directory('${dir.path}/widget').existsSync(), isFalse);

    PracticeMode.active = false;
    service.dispose();
  });

  test(
    'a burst is debounced into one refresh',
    // Same full snapshot and PNG chain as the tests above, so it needs the
    // same budget when the whole suite runs in parallel.
    timeout: const Timeout(Duration(minutes: 2)),
    () async {
      final providers = await _providers();
      final platform = _FakePlatform();
      final dir = Directory.systemTemp.createTempSync('widget_debounce');
      addTearDown(() => dir.deleteSync(recursive: true));
      final service = _service(
        providers,
        platform,
        dir,
        debounce: const Duration(milliseconds: 20),
      );

      service.scheduleRefresh();
      service.scheduleRefresh();
      service.scheduleRefresh();

      // Let the 20ms timer fire, then await the write itself. Polling
      // `platform.saved` was not enough: in a loaded full-suite run the write
      // outlived the test, the teardown deleted its directory, and the next run
      // failed with PathNotFoundException. The idle wait is bounded so a starved
      // PNG chain cannot turn this into a test timeout.
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await service.idle.timeout(const Duration(seconds: 60), onTimeout: () {});
      await Future<void>.delayed(const Duration(milliseconds: 100));

      expect(platform.saved, hasLength(1));
      expect(platform.updates, 1);
      service.dispose();
    },
  );

  test(
    'a failing channel is swallowed',
    // This refresh builds the same snapshot and PNG chain as the two tests
    // above; under a full-suite parallel run that chain can pass the 30s
    // default test timeout even though the write path itself never throws.
    timeout: const Timeout(Duration(minutes: 2)),
    () async {
      final providers = await _providers();
      final platform = _FakePlatform()..fail = true;
      final dir = Directory.systemTemp.createTempSync('widget_failure');
      addTearDown(() => dir.deleteSync(recursive: true));
      final service = _service(providers, platform, dir);

      await expectLater(service.refresh(), completes);
      expect(platform.saved, isEmpty);
      service.dispose();
    },
  );

  testWidgets('the production platform uses the home_widget channel', (
    tester,
  ) async {
    final calls = <MethodCall>[];
    const channel = MethodChannel('home_widget');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    const platform = HomeWidgetPluginPlatform();
    await platform.saveSnapshot('{"hello":"world"}');
    await platform.updateWidgets();

    expect(calls.first.method, 'saveWidgetData');
    expect(calls.first.arguments['id'], 'snapshot');
    expect(calls.where((call) => call.method == 'updateWidget'), hasLength(7));
    expect(
      calls
          .where((call) => call.method == 'updateWidget')
          .map((call) => call.arguments['android']),
      containsAll([
        'TbrnMoneyWidgetProvider',
        'TbrnJourneyWidgetProvider',
        'TbrnNudgeWidgetProvider',
        'TbrnOverviewWidgetProvider',
        'TbrnGraphWidgetProvider',
        'TbrnBudgetWidgetProvider',
        'TbrnCommuteWidgetProvider',
      ]),
    );
  });
}
