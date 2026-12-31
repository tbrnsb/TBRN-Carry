import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/overview_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/widgets/amount_text.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:daily_companion/screens/settings/widgets_screen.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/widget_preview.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'transactions_hidden_save_test.dart' show pumpScreen;
import 'visual_smoke_test.dart' show initTestStorage;

const _channel = MethodChannel('com.tbrnsb.daily_companion/widgets');
const _package = 'com.tbrnsb.daily_companion';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final loader = FontLoader('Bricolage')
      ..addFont(rootBundle.load('assets/fonts/BricolageGrotesque.ttf'));
    await loader.load();
  });

  Future<void> show(
    WidgetTester tester, {
    Size viewport = const Size(400, 2400),
  }) async {
    await tester.binding.setSurfaceSize(viewport);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.dark(), home: const WidgetSizesScreen()),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('every footprint renders a real-size tile for every provider', (
    tester,
  ) async {
    await show(tester);
    final menu = find.byType(DropdownMenu<WidgetMiniatureSize>);
    final options = tester
        .widget<DropdownMenu<WidgetMiniatureSize>>(menu)
        .dropdownMenuEntries;
    expect(options.map((item) => item.value), WidgetMiniatureSize.values);
    expect(find.byType(WidgetMiniature), findsNWidgets(5));

    for (final size in WidgetMiniatureSize.values) {
      tester.widget<DropdownMenu<WidgetMiniatureSize>>(menu).onSelected!(size);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: size.label);
      for (final tile in tester.widgetList<WidgetMiniature>(
        find.byType(WidgetMiniature),
      )) {
        expect(tile.size, size);
        final dimensions = tester.getSize(find.byKey(tile.key!));
        expect(
          dimensions,
          Size(size.columns * tile.cell, size.rows * tile.cell),
        );
        expect(
          find.ancestor(
            of: find.byKey(tile.key!),
            matching: find.byType(FittedBox),
          ),
          findsNothing,
        );
      }
    }
  });

  testWidgets('Graph daily chart gains space and filters at 4×4', (
    tester,
  ) async {
    await show(tester);
    final menu = find.byType(DropdownMenu<WidgetMiniatureSize>);
    double? shortHeight;
    for (final size in [
      WidgetMiniatureSize.fourByTwo,
      WidgetMiniatureSize.fourByFour,
    ]) {
      tester.widget<DropdownMenu<WidgetMiniatureSize>>(menu).onSelected!(size);
      await tester.pumpAndSettle();
      final graph = find.byKey(
        ValueKey(
          'widget-preview-$_package.TbrnGraphWidgetProvider-${size.label}',
        ),
      );
      Finder within(Finder child) =>
          find.descendant(of: graph, matching: child);
      expect(tester.getSize(graph), Size(320, size.rows * 80.0));
      final next = within(find.byIcon(Icons.chevron_right));
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(within(find.text('Daily in / out')), findsOneWidget);
      expect(within(find.text('2 of 4')), findsOneWidget);
      final chart = within(
        find.byWidgetPredicate(
          (w) =>
              w is Semantics &&
              w.properties.label == 'Daily income and spending',
        ),
      );
      final rect = tester.getRect(chart);
      expect(rect.height, greaterThan(0));
      expect(rect.bottom, lessThanOrEqualTo(tester.getTopLeft(next).dy));
      final filters = within(find.text('Income'));
      if (size.rows == 2) {
        shortHeight = rect.height;
        expect(filters, findsNothing);
      } else {
        expect(rect.height, greaterThan(shortHeight!));
        expect(tester.getBottomLeft(filters).dy, lessThanOrEqualTo(rect.top));
        await tester.tap(filters);
        await tester.pumpAndSettle();
        expect(chart, findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
    'gallery agrees with ledger per day and separates month from all-time balances',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final settings = SettingsProvider();
      final ledger = TransactionProvider(settings: settings);
      final journeys = JourneyProvider();
      final now = DateTime.now();
      await tester.runAsync(() async {
        await initTestStorage();
        SharedPreferences.setMockInitialValues({});
        await StorageService().clear();
        await settings.load();
        await ledger.initialize();
        for (final (date, amount, unit) in [
          (now, now.day * 12.25, Currency.rs),
          (now, 7.25, Currency.usd),
          (DateTime(now.year, now.month - 1), 15.0, Currency.usd),
          (DateTime(now.year, now.month - 1), 100.0, Currency.rs),
        ]) {
          expect(
            await ledger.addTransaction(
              Expense(
                amount: amount,
                date: date,
                currency: unit,
                category: ExpenseCategory.food,
                description: 'Coffee',
              ),
            ),
            isTrue,
          );
        }
      });
      await pumpScreen(tester, withProvider: ledger);
      final dailyMetric = find
          .ancestor(of: find.text('Per day'), matching: find.byType(Row))
          .first;
      final daily = tester
          .widget<AmountText>(
            find.descendant(of: dailyMetric, matching: find.byType(AmountText)),
          )
          .value;
      expect(daily, 12.25);
      expect(find.text('Also: USD -22.25'), findsOneWidget);
      await tester.runAsync(
        () => ledger.loadTransactionsForMonth(now.year, now.month - 1),
      );
      Future<void> render(Widget screen) async {
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider.value(value: settings),
              ChangeNotifierProvider.value(value: ledger),
              ChangeNotifierProvider.value(value: journeys),
            ],
            child: MaterialApp(theme: AppTheme.light(), home: screen),
          ),
        );
        await tester.pumpAndSettle();
      }

      await render(OverviewScreen(onOpenTab: (_) {}, onAddTransaction: () {}));
      expect(find.text('Also: USD -7.25'), findsOneWidget);
      expect(
        tester
            .widget<AmountText>(
              find.byKey(const ValueKey('overview-month-net')),
            )
            .value,
        -now.day * 12.25,
      );
      await render(const WidgetSizesScreen());
      tester
          .widget<DropdownMenu<WidgetMiniatureSize>>(
            find.byType(DropdownMenu<WidgetMiniatureSize>),
          )
          .onSelected!(WidgetMiniatureSize.fourByFour);
      await tester.pumpAndSettle();
      final money = find.byKey(
        const ValueKey('widget-preview-$_package.TbrnMoneyWidgetProvider-4×4'),
      );
      expect(
        find.descendant(of: money, matching: find.text(AppFormat.money(daily))),
        findsOneWidget,
      );
      expect(
        find.descendant(of: money, matching: find.text('Also: USD -22.25')),
        findsOneWidget,
      );
      expect(find.text('Also: USD -7.25'), findsOneWidget);
      // A second balance must still fit at large accessibility scales.
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final size in [
        WidgetMiniatureSize.twoByTwo,
        WidgetMiniatureSize.fourByTwo,
        WidgetMiniatureSize.fourByFour,
      ]) {
        tester
            .widget<DropdownMenu<WidgetMiniatureSize>>(
              find.byType(DropdownMenu<WidgetMiniatureSize>),
            )
            .onSelected!(size);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: size.label);
      }
      await settings.setHideWidgetAmounts(true);
      await tester.pumpAndSettle();
      expect(find.textContaining('Also:'), findsNothing);
      expect(find.text(AppFormat.money(daily)), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('small phone exposes the footprint picker at 160% text', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await show(tester, viewport: const Size(320, 640));
    await tester.tap(find.byType(DropdownMenu<WidgetMiniatureSize>));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('1×1').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('1×1').last);
    await tester.pumpAndSettle();
    expect(
      tester
          .widgetList<WidgetMiniature>(find.byType(WidgetMiniature))
          .every((tile) => tile.size == WidgetMiniatureSize.oneByOne),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Add keeps the five existing provider class names', (
    tester,
  ) async {
    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
    await show(tester);
    for (final kind in ['Overview', 'Money', 'Graph', 'Nudge', 'Journey']) {
      final provider = '$_package.Tbrn${kind}WidgetProvider';
      await tester.tap(find.byKey(ValueKey('widget-add-$provider')));
      await tester.pumpAndSettle();
      expect(calls.last.method, 'requestPin');
      expect(calls.last.arguments, {'provider': provider});
    }
    expect(calls, hasLength(5));
  });

  testWidgets('launchers without pin support show the picker instructions', (
    tester,
  ) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (_) async => false);
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
    await show(tester);
    await tester.tap(
      find.byKey(
        const ValueKey('widget-add-$_package.TbrnMoneyWidgetProvider'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Add it from the launcher'), findsOneWidget);
    expect(find.textContaining('pick Transactions'), findsOneWidget);
  });
}
