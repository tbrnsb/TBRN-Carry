// The v2 walkthrough captures real screens and interaction states at 3x.
//
// Review artifact. It is skipped in the normal suite and only runs on request:
//
//   flutter test test/v2_walkthrough_shot_test.dart --run-skipped
//
// Writes 1236x2745 PNGs (412x915 at pixelRatio 3) into
// `screenshots/v2-walkthrough/`, plus a `manifest.tsv` the composer script
// reads. The world is invented on purpose — Ostervale, Brindlecombe, Nella Ford
// and Home, with invented amounts — so no real ledger, place or pack appears
// anywhere. The fixture uses a fixed day in the current month, disables motion
// and uses bundled offline road data for the map.
//
// The contact sheet and the PDF are built by `tool/v2-walkthrough.sh`.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/budget_provider.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/journey_track_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/savings_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/checklists/add_checklist_screen.dart';
import 'package:daily_companion/screens/checklists/checklists_screen.dart';
import 'package:daily_companion/screens/home_screen.dart';
import 'package:daily_companion/screens/journeys/add_journey_screen.dart';
import 'package:daily_companion/screens/journeys/journeys_screen.dart';
import 'package:daily_companion/screens/locations/location_detail_screen.dart';
import 'package:daily_companion/screens/locations/locations_screen.dart';
import 'package:daily_companion/screens/map/map_screen.dart';
import 'package:daily_companion/screens/map/offline_road_layer.dart';
import 'package:daily_companion/screens/overview_screen.dart';
import 'package:daily_companion/screens/settings/category_management_screen.dart';
import 'package:daily_companion/screens/settings/help_screen.dart';
import 'package:daily_companion/screens/settings/nudge_voice_screen.dart';
import 'package:daily_companion/screens/settings/widgets_screen.dart';
import 'package:daily_companion/screens/settings_screen.dart';
import 'package:daily_companion/screens/transactions/archived_transactions_screen.dart';
import 'package:daily_companion/screens/transactions/expense_detail_screen.dart';
import 'package:daily_companion/screens/transactions/income_detail_screen.dart';
import 'package:daily_companion/screens/transactions/transaction_search_view.dart';
import 'package:daily_companion/screens/transactions/transactions_screen.dart';
import 'package:daily_companion/screens/trash_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/tutorial/tutorial_controller.dart';
import 'package:daily_companion/tutorial/tutorial_host.dart';
import 'package:daily_companion/tutorial/tutorial_overlay.dart';
import 'package:daily_companion/tutorial/tutorial_steps.dart';
import 'package:daily_companion/widgets/transaction_chart_area.dart';
import 'package:daily_companion/widgets/widget_preview.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

const String _outDir = 'screenshots/v2-walkthrough';
const Size _phone = Size(412, 915);
const int _pixelRatio = 3;
const int _expectedWidth = 1236;
const int _expectedHeight = 2745;

final _wallNow = DateTime.now();
final _fixedNow = DateTime(_wallNow.year, _wallNow.month, 25, 12);

DateTime _ledgerDate(int day, {int monthOffset = 0, int hour = 0}) =>
    DateTime(_fixedNow.year, _fixedNow.month + monthOffset, day, hour);

Location _place({
  required String id,
  required String name,
  required double latitude,
  required double longitude,
  String description = '',
  String? icon,
}) => Location(
  id: id,
  name: name,
  latitude: latitude,
  longitude: longitude,
  description: description,
  icon: icon,
  createdAt: _fixedNow,
  updatedAt: _fixedNow,
);

Expense _expense({
  required String id,
  required double amount,
  required ExpenseCategory category,
  required String description,
  required DateTime date,
  String? place,
  double? latitude,
  double? longitude,
  String? journeyId,
  PaymentMethod? payment,
}) => Expense(
  id: id,
  amount: amount,
  category: category,
  description: description,
  locationId: place,
  latitude: latitude,
  longitude: longitude,
  journeyId: journeyId,
  paymentMethod: payment,
  date: date,
);

Income _income({
  required String id,
  required double amount,
  required String description,
  required DateTime date,
  String? place,
  PaymentMethod? payment,
}) => Income(
  id: id,
  amount: amount,
  category: 'salary',
  description: description,
  locationId: place,
  paymentMethod: payment,
  date: date,
);

Checklist _pack({
  required String id,
  required String name,
  required int total,
  required int packed,
  bool preset = false,
  String? journeyId,
  String? place,
}) {
  const names = [
    'Water bottle',
    'Phone charger',
    'Light rain jacket',
    'Trail snacks',
    'First-aid kit',
    'Sunscreen',
    'Spare socks',
    'Reusable shopping bag',
    'Notebook',
    'Transit card',
    'Camera',
    'Power bank',
  ];
  final items = [
    for (var i = 0; i < total; i++)
      ChecklistItem(
        id: '$id-item-$i',
        checklistId: id,
        name: names[i],
        isChecked: i < packed,
        createdAt: _fixedNow,
      ),
  ];
  return Checklist(
    id: id,
    name: name,
    description: '',
    items: items,
    isPreset: preset,
    journeyId: journeyId,
    linkedLocationId: place,
    createdAt: _fixedNow,
    updatedAt: _fixedNow,
  );
}

/// The one invented world every screen draws.
class _World {
  _World({
    required this.transactions,
    required this.journeys,
    required this.checklists,
    required this.locations,
    required this.settings,
    required this.tracks,
    required this.budgets,
    required this.savings,
    required this.ostervale,
    required this.marketLunch,
    required this.pay,
  });

  final TransactionProvider transactions;
  final JourneyProvider journeys;
  final ChecklistProvider checklists;
  final LocationProvider locations;
  final SettingsProvider settings;
  final JourneyTrackProvider tracks;
  final BudgetProvider budgets;
  final SavingsProvider savings;
  final Location ostervale;
  final Expense marketLunch;
  final Income pay;
}

Future<_World> _seed(WidgetTester tester) async {
  return (await tester.runAsync(() async {
    return withClock(Clock.fixed(_fixedNow), () async {
      final transactions = TransactionProvider();
      await transactions.initialize();

      final journeys = JourneyProvider();
      await journeys.initialize();

      final checklists = ChecklistProvider();
      await checklists.initialize();

      final locations = LocationProvider();
      await locations.initialize();

      final settings = SettingsProvider();
      await settings.load();
      await settings.setPalette(AppPalette.solitude);
      await settings.setVariant(ThemeVariant.dark);
      await settings.setEnableMap(true);
      await settings.setCurrency(Currency.rs);

      final budgets = BudgetProvider();
      await budgets.load();
      await budgets.setLimit(label: 'Food', amount: 4000);
      await budgets.setLimit(label: 'Travel', amount: 2500);

      final ostervale = _place(
        id: 'ostervale',
        name: 'Ostervale',
        description: 'By the river',
        icon: 'market',
        latitude: 27.701,
        longitude: 85.301,
      );
      final brindlecombe = _place(
        id: 'brindlecombe',
        name: 'Brindlecombe',
        description: 'The market end',
        icon: 'cafe',
        latitude: 27.712,
        longitude: 85.315,
      );
      final nellaFord = _place(
        id: 'nella-ford',
        name: 'Nella Ford',
        icon: 'park',
        latitude: 27.693,
        longitude: 85.309,
      );
      final home = _place(
        id: 'home',
        name: 'Home',
        description: 'Where I live',
        icon: 'home',
        latitude: 27.724,
        longitude: 85.294,
      );
      final oldPier = _place(
        id: 'old-pier',
        name: 'Old Pier',
        description: 'Closed for the season',
        icon: 'park',
        latitude: 27.688,
        longitude: 85.318,
      );
      for (final place in [ostervale, brindlecombe, nellaFord, home, oldPier]) {
        await locations.addLocation(place);
      }
      await locations.archiveLocation(oldPier.id);

      final pay = _income(
        id: 'pay',
        amount: 24000,
        description: 'Monthly pay',
        payment: PaymentMethod.online,
        date: _ledgerDate(1),
      );
      final marketLunch = _expense(
        id: 'o-1',
        amount: 1250.50,
        category: ExpenseCategory.food,
        description: 'Market lunch',
        place: 'ostervale',
        latitude: 27.701,
        longitude: 85.301,
        payment: PaymentMethod.cash,
        date: _ledgerDate(14),
      );

      final monthRows = <Transaction>[
        pay,
        marketLunch,
        _expense(
          id: 'o-2',
          amount: 480,
          category: ExpenseCategory.travel,
          description: 'Bus fare',
          place: 'ostervale',
          latitude: 27.7012,
          longitude: 85.3008,
          payment: PaymentMethod.cash,
          date: _ledgerDate(11),
        ),
        _expense(
          id: 'o-3',
          amount: 320,
          category: ExpenseCategory.food,
          description: 'Coffee',
          place: 'ostervale',
          latitude: 27.7009,
          longitude: 85.3013,
          payment: PaymentMethod.cash,
          date: _ledgerDate(7),
        ),
        _expense(
          id: 'o-4',
          amount: 950,
          category: ExpenseCategory.utilities,
          description: 'Gas refill',
          place: 'ostervale',
          latitude: 27.7011,
          longitude: 85.3007,
          payment: PaymentMethod.online,
          date: _ledgerDate(5),
        ),
        _income(
          id: 'o-in',
          amount: 2000,
          description: 'Refund',
          place: 'ostervale',
          payment: PaymentMethod.online,
          date: _ledgerDate(8),
        ),
        _expense(
          id: 'b-1',
          amount: 220,
          category: ExpenseCategory.food,
          description: 'Market snack',
          place: 'brindlecombe',
          latitude: 27.712,
          longitude: 85.315,
          payment: PaymentMethod.cash,
          date: _ledgerDate(10),
        ),
        _expense(
          id: 'b-2',
          amount: 90.50,
          category: ExpenseCategory.travel,
          description: 'Taxi',
          place: 'brindlecombe',
          latitude: 27.7122,
          longitude: 85.3152,
          payment: PaymentMethod.cash,
          date: _ledgerDate(8),
        ),
        _expense(
          id: 'n-1',
          amount: 75,
          category: ExpenseCategory.food,
          description: 'Tea',
          place: 'nella-ford',
          latitude: 27.693,
          longitude: 85.309,
          payment: PaymentMethod.cash,
          date: _ledgerDate(19),
        ),
        _expense(
          id: 'h-1',
          amount: 1800,
          category: ExpenseCategory.shopping,
          description: 'Weekly groceries',
          place: 'home',
          latitude: 27.724,
          longitude: 85.294,
          payment: PaymentMethod.online,
          date: _ledgerDate(12),
        ),
        _expense(
          id: 'h-2',
          amount: 60,
          category: ExpenseCategory.food,
          description: 'Tea at home',
          place: 'home',
          latitude: 27.7241,
          longitude: 85.2941,
          payment: PaymentMethod.cash,
          date: _ledgerDate(22),
        ),
      ];

      // The previous month contains records for both recovery screens.
      final previousMonthRows = <Transaction>[
        _expense(
          id: 'trip-e-4',
          amount: 640,
          category: ExpenseCategory.food,
          description: 'Market snacks',
          place: 'brindlecombe',
          payment: PaymentMethod.cash,
          date: _ledgerDate(12, monthOffset: -1, hour: 12),
        ),
        _expense(
          id: 'arch-1',
          amount: 70,
          category: ExpenseCategory.food,
          description: 'Old receipt',
          place: 'old-pier',
          payment: PaymentMethod.cash,
          date: _ledgerDate(20, monthOffset: -1),
        ),
        _expense(
          id: 'trash-1',
          amount: 45,
          category: ExpenseCategory.travel,
          description: 'Parking meter',
          payment: PaymentMethod.cash,
          date: _ledgerDate(3, monthOffset: -1),
        ),
      ];

      // Rows are written into the month they belong to, so the provider never
      // records a "saved elsewhere" banner about its own seed data.
      final lastMonth = _ledgerDate(1, monthOffset: -1);
      await transactions.loadTransactionsForMonth(
        lastMonth.year,
        lastMonth.month,
      );
      for (final row in previousMonthRows) {
        await transactions.addTransaction(row);
      }
      await transactions.archiveTransaction('arch-1');
      await transactions.moveToTrash('trash-1');

      await transactions.loadTransactionsForMonth(
        _fixedNow.year,
        _fixedNow.month,
      );
      for (final row in monthRows) {
        await transactions.addTransaction(row);
      }

      // Packing lists: three unfinished, six finished and two presets.
      await checklists.addChecklist(
        _pack(
          id: 'pack-brindlecombe',
          name: 'Brindlecombe weekend',
          total: 9,
          packed: 3,
        ),
      );
      await checklists.addChecklist(
        _pack(
          id: 'pack-ostervale',
          name: 'Ostervale market',
          total: 12,
          packed: 5,
        ),
      );
      await checklists.addChecklist(
        _pack(id: 'pack-nella', name: 'Nella Ford picnic', total: 6, packed: 1),
      );
      for (var i = 0; i < 6; i++) {
        await checklists.addChecklist(
          _pack(
            id: 'pack-done-$i',
            name: 'Finished pack ${i + 1}',
            total: 2,
            packed: 2,
          ),
        );
      }
      await checklists.addChecklist(
        _pack(
          id: 'preset-camp',
          name: 'Camping',
          total: 7,
          packed: 0,
          preset: true,
        ),
      );
      await checklists.addChecklist(
        _pack(
          id: 'preset-city',
          name: 'City break',
          total: 4,
          packed: 0,
          preset: true,
        ),
      );

      // A running trip with a clean elapsed figure; the model reads the wall
      // clock for elapsed time, so the start is relative to now on purpose.
      final active = Journey(
        id: 'trip-active',
        origin: 'Brindlecombe',
        destination: 'Nella Ford',
        startTime: _wallNow.subtract(const Duration(hours: 3, minutes: 20)),
        plannedEndTime: _wallNow.add(const Duration(hours: 4)),
      );
      final upcoming = Journey(
        id: 'trip-upcoming',
        origin: 'Brindlecombe',
        destination: 'Nella Ford',
        startTime: _ledgerDate(4, monthOffset: 1, hour: 7),
        plannedEndTime: _ledgerDate(6, monthOffset: 1, hour: 18),
      );
      final pastOne = Journey(
        id: 'trip-past-one',
        origin: 'Ostervale',
        destination: 'Nella Ford',
        startTime: _ledgerDate(18, hour: 7),
        endTime: _ledgerDate(19, hour: 18),
        completed: true,
      );
      final pastTwo = Journey(
        id: 'trip-past-two',
        origin: 'Home',
        destination: 'Ostervale',
        startTime: _ledgerDate(5, hour: 9),
        endTime: _ledgerDate(5, hour: 17),
        completed: true,
      );
      final older = Journey(
        id: 'trip-older',
        origin: 'Brindlecombe',
        destination: 'Ostervale',
        startTime: _ledgerDate(12, monthOffset: -1, hour: 8),
        endTime: _ledgerDate(13, monthOffset: -1, hour: 19),
        completed: true,
      );
      for (final trip in [active, upcoming, pastOne, pastTwo, older]) {
        await journeys.addJourney(trip);
      }

      await checklists.addChecklist(
        _pack(
          id: 'trip-pack-active',
          name: 'Nella Ford pack',
          total: 7,
          packed: 2,
          journeyId: active.id,
        ),
      );
      await checklists.addChecklist(
        _pack(
          id: 'trip-pack-upcoming',
          name: 'Nella Ford list',
          total: 5,
          packed: 0,
          journeyId: upcoming.id,
        ),
      );
      await checklists.addChecklist(
        _pack(
          id: 'trip-pack-past',
          name: 'Nella Ford list',
          total: 5,
          packed: 5,
          journeyId: pastOne.id,
        ),
      );

      for (final row in [
        _expense(
          id: 'trip-e-1',
          amount: 1850,
          category: ExpenseCategory.travel,
          description: 'Bus and tea',
          date: _ledgerDate(18, hour: 9),
          journeyId: pastOne.id,
        ),
        _expense(
          id: 'trip-e-2',
          amount: 420.50,
          category: ExpenseCategory.food,
          description: 'Lunch on the road',
          date: _ledgerDate(18, hour: 13),
          journeyId: pastOne.id,
        ),
        _expense(
          id: 'trip-e-3',
          amount: 90,
          category: ExpenseCategory.travel,
          description: 'Local bus',
          date: _ledgerDate(5, hour: 10),
          journeyId: pastTwo.id,
        ),
      ]) {
        await transactions.addTransaction(row);
      }
      await transactions.loadTransactionsForMonth(
        _fixedNow.year,
        _fixedNow.month,
      );

      // Custom categories give the Categories screens a "Yours" group with a
      // colour and an icon of its own.
      await transactions.addCustomCategory('Bakery');
      await transactions.addCustomCategory(
        'Freelance',
        kind: CategoryKind.income,
      );

      final savings = SavingsProvider();
      await savings.load();
      transactions.consumeHiddenSaveAnnouncement();

      return _World(
        transactions: transactions,
        journeys: journeys,
        checklists: checklists,
        locations: locations,
        settings: settings,
        tracks: JourneyTrackProvider(),
        budgets: budgets,
        savings: savings,
        ostervale: ostervale,
        marketLunch: marketLunch,
        pay: pay,
      );
    });
  }))!;
}

Future<void> _settle(WidgetTester tester, {int frames = 20}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Gives a real storage write/read (Hive) a turn of the real event loop.
///
/// Widget-test time is fake, so a Future waiting on the file-backed store can
/// stay pending through any number of `pump`s. This yields to the real loop,
/// then lets the resulting frame paint.
Future<void> _allowStorage(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 60)),
  );
  await _settle(tester, frames: 6);
}

Future<void> _waitForOfflineRoads(WidgetTester tester) async {
  final geometry = find.descendant(
    of: find.byType(OfflineRoadLayer),
    matching: find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.painter != null,
    ),
  );
  for (
    var attempt = 0;
    geometry.evaluate().isEmpty && attempt < 30;
    attempt++
  ) {
    await _allowStorage(tester);
  }
  expect(geometry, findsOneWidget, reason: 'Bundled roads must render');
}

Widget _shell({
  required _World world,
  required Widget home,
  required GlobalKey boundaryKey,
  GlobalKey<NavigatorState>? navigatorKey,
  TutorialController? tutorial,
}) {
  Widget app = MultiProvider(
    providers: [
      ChangeNotifierProvider<TransactionProvider>.value(
        value: world.transactions,
      ),
      ChangeNotifierProvider<JourneyProvider>.value(value: world.journeys),
      ChangeNotifierProvider<ChecklistProvider>.value(value: world.checklists),
      ChangeNotifierProvider<LocationProvider>.value(value: world.locations),
      ChangeNotifierProvider<SettingsProvider>.value(value: world.settings),
      ChangeNotifierProvider<JourneyTrackProvider>.value(value: world.tracks),
      ChangeNotifierProvider<BudgetProvider>.value(value: world.budgets),
      ChangeNotifierProvider<SavingsProvider>.value(value: world.savings),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      navigatorKey: navigatorKey,
      theme: AppTheme.forVariant(AppPalette.solitude, ThemeVariant.dark),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(1), disableAnimations: true),
        child: Stack(
          fit: StackFit.expand,
          children: [
            child!,
            if (tutorial != null) TutorialOverlay(controller: tutorial),
          ],
        ),
      ),
      home: home,
    ),
  );
  if (tutorial != null) {
    app = TutorialHost(controller: tutorial, child: app);
  }
  return RepaintBoundary(key: boundaryKey, child: app);
}

Future<GlobalKey> _pump(
  WidgetTester tester,
  _World world,
  Widget home, {
  GlobalKey<NavigatorState>? navigatorKey,
  TutorialController? tutorial,
}) async {
  final key = GlobalKey();
  await tester.pumpWidget(
    _shell(
      world: world,
      home: home,
      boundaryKey: key,
      navigatorKey: navigatorKey,
      tutorial: tutorial,
    ),
  );
  await _settle(tester);
  return key;
}

Future<void> _capture(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String number,
  String fileName,
  String label,
) async {
  final boundary =
      boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  late ui.Image image;
  late ByteData? bytes;
  await tester.runAsync(() async {
    image = await boundary.toImage(pixelRatio: _pixelRatio.toDouble());
    bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  });
  expect(
    image.width,
    _expectedWidth,
    reason: '$number must be a 3x 412dp phone shot',
  );
  expect(
    image.height,
    _expectedHeight,
    reason: '$number must be a 3x 412dp phone shot',
  );

  final file = File('$_outDir/$fileName');
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(bytes!.buffer.asUint8List());
  final length = file.lengthSync();
  expect(length, greaterThan(20000), reason: '$number must not be blank');

  File('$_outDir/manifest.tsv').writeAsStringSync(
    '$number\t$fileName\t$label\n',
    mode: FileMode.append,
    flush: true,
  );
  // ignore: avoid_print
  print('wrote ${file.path} (${image.width}x${image.height}, $length bytes)');
  image.dispose();
}

/// Brings a lazy list's target into view before a tap or capture.
Future<void> _show(
  WidgetTester tester,
  Finder target, {
  Finder? scrollable,
  double alignment = 0,
}) async {
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      target,
      200,
      scrollable: scrollable ?? find.byType(Scrollable).first,
    );
  }
  await Scrollable.ensureVisible(tester.element(target), alignment: alignment);
  await _settle(tester, frames: 4);
}

Future<void> _showLedgerTop(WidgetTester tester) => _show(
  tester,
  find.byKey(const ValueKey('ledger-filters')),
  alignment: 0.08,
);

Future<void> _showChart(WidgetTester tester, int index) async {
  await _show(tester, find.byKey(const ValueKey('transaction-chart-area')));
  final card = find.byKey(ValueKey('graph-card-$index'));
  expect(card, findsOneWidget);
  expect(
    (Offset.zero & _phone).contains(tester.getCenter(card)),
    isTrue,
    reason: 'Insights card $index must be visible',
  );
}

Future<void> _selectChartDot(WidgetTester tester, int dot) async {
  final button = find.byKey(ValueKey('chart-dot-$dot'));
  await tester.ensureVisible(button);
  await _settle(tester, frames: 4);
  await tester.tap(button);
  await _settle(tester, frames: 6);
}

Future<void> _selectWidgetSize(
  WidgetTester tester,
  WidgetMiniatureSize size,
) async {
  final menu = find.byType(DropdownMenu<WidgetMiniatureSize>);
  tester.widget<DropdownMenu<WidgetMiniatureSize>>(menu).onSelected!(size);
  await _settle(tester, frames: 6);
  expect(
    tester.widget<WidgetMiniature>(find.byType(WidgetMiniature).first).size,
    size,
  );
}

/// Drags one ledger row open and leaves its Detail/Archive/Delete tray on
/// screen.
Future<void> _openRowTray(WidgetTester tester, String id) async {
  final row = find.byKey(ValueKey('swipe-wrapper-$id'));
  await _show(tester, row, alignment: 0.4);
  await tester.drag(row, const Offset(-220, 0));
  await _settle(tester, frames: 6);
  expect(
    find.byKey(ValueKey('swipe-action-delete-$id')),
    findsOneWidget,
    reason: 'the swipe tray should be open',
  );
}

void main() {
  const notifications = MethodChannel(
    'dexterous.com/flutter/local_notifications',
  );

  setUpAll(() async {
    // No plugin is registered in a test, so install the Android implementation
    // by hand; otherwise Settings' permission row paints whichever state the
    // host happens to produce.
    FlutterLocalNotificationsPlatform.instance =
        AndroidFlutterLocalNotificationsPlugin();
    await initTestStorage();
    final bricolage = FontLoader('Bricolage')
      ..addFont(rootBundle.load('assets/fonts/BricolageGrotesque.ttf'));
    await bricolage.load();
    final doto = FontLoader('Doto')
      ..addFont(rootBundle.load('assets/fonts/Doto.ttf'));
    await doto.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });

  setUp(() async {
    TransactionChartArea.resetLastTab();
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(notifications, (call) async {
          if (call.method == 'areNotificationsEnabled') return true;
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(notifications, null);
  });

  testWidgets(
    'writes the v2 walkthrough states',
    (tester) async {
      usePhoneLayout(tester, _phone);
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      final world = await _seed(tester);
      final manifest = File('$_outDir/manifest.tsv');
      manifest.parent.createSync(recursive: true);
      manifest.writeAsStringSync('# number\tfile\tlabel\n', flush: true);

      // Every capture runs under the pinned clock: a filter tap or a sheet
      // rebuild reads clock.now() for its day labels and month wording.
      await withClock(Clock.fixed(_fixedNow), () async {
        // 01-03 — the ledger's three filters at the top of the list.
        world.transactions.filter = TransactionFilter.all;
        var key = await _pump(tester, world, const TransactionsScreen());
        await _allowStorage(tester);
        expect(
          find.byKey(const ValueKey('summary-actual-balance')),
          findsOneWidget,
        );
        await _capture(
          tester,
          key,
          '01',
          '01-transactions-ledger-all.png',
          'Transactions ledger — All',
        );

        await _showLedgerTop(tester);
        await tester.tap(find.byKey(const ValueKey('ledger-filter-expenses')));
        await _settle(tester, frames: 6);
        expect(world.transactions.filter, TransactionFilter.expenses);
        await _capture(
          tester,
          key,
          '02',
          '02-transactions-ledger-expenses.png',
          'Transactions ledger — Expenses filter',
        );

        await tester.tap(find.byKey(const ValueKey('ledger-filter-income')));
        await _settle(tester, frames: 6);
        expect(world.transactions.filter, TransactionFilter.income);
        await _capture(
          tester,
          key,
          '03',
          '03-transactions-ledger-income.png',
          'Transactions ledger — Income filter',
        );

        // 04 — one row's swipe tray, Detail / Archive / Delete.
        await tester.tap(find.byKey(const ValueKey('ledger-filter-all')));
        await _settle(tester, frames: 6);
        await _openRowTray(tester, 'o-1');
        await _capture(
          tester,
          key,
          '04',
          '04-transactions-row-swipe-tray.png',
          'Transactions row — swipe tray open',
        );

        // 05–10 — open Insights from the ledger, then use its chart controls.
        TransactionChartArea.resetLastTab();
        key = await _pump(tester, world, const TransactionsScreen());
        final insights = find.byKey(const ValueKey('transactions-insights'));
        await _show(tester, insights);
        await tester.tap(insights);
        await _settle(tester, frames: 6);
        await _showChart(tester, 0);
        await _capture(
          tester,
          key,
          '05',
          '05-transactions-chart-expenses-bars.png',
          'Insights — Expenses bars',
        );

        await _selectChartDot(tester, 3);
        await _showChart(tester, 3);
        await _capture(
          tester,
          key,
          '06',
          '06-transactions-chart-income-donut.png',
          'Insights — Income donut',
        );

        final when = find.byKey(const ValueKey('transaction-chart-tab-when'));
        await tester.ensureVisible(when);
        await tester.tap(when);
        await _settle(tester, frames: 6);
        await _showChart(tester, 4);
        await _capture(
          tester,
          key,
          '07',
          '07-transactions-chart-in-out-by-day.png',
          'Insights — In and out by day',
        );

        await _selectChartDot(tester, 1);
        await _showChart(tester, 5);
        await _capture(
          tester,
          key,
          '08',
          '08-transactions-chart-running-balance.png',
          'Insights — Net change this month',
        );

        await _selectChartDot(tester, 2);
        await _showChart(tester, 6);
        await _capture(
          tester,
          key,
          '09',
          '09-transactions-chart-heatmap.png',
          'Insights — Heatmap',
        );

        await _selectChartDot(tester, 3);
        await _showChart(tester, 7);
        await _capture(
          tester,
          key,
          '10',
          '10-transactions-chart-by-week.png',
          'Insights — By week',
        );

        // 11-12 — the receipt slip in both directions.
        key = await _pump(
          tester,
          world,
          ExpenseDetailScreen(expense: world.marketLunch),
        );
        await _capture(
          tester,
          key,
          '11',
          '11-transaction-detail-expense.png',
          'Transaction detail — expense receipt',
        );

        key = await _pump(tester, world, IncomeDetailScreen(income: world.pay));
        await _capture(
          tester,
          key,
          '12',
          '12-transaction-detail-income.png',
          'Transaction detail — income receipt',
        );

        // 13 — the Undo snackbar after a delete. Undo is tapped after the shot
        // so later states still see the complete world.
        world.transactions.filter = TransactionFilter.all;
        key = await _pump(tester, world, const TransactionsScreen());
        await _openRowTray(tester, 'o-1');
        await tester.tap(find.byKey(const ValueKey('swipe-action-delete-o-1')));
        await _allowStorage(tester);
        await _settle(tester, frames: 6);
        expect(find.text('Undo'), findsOneWidget);
        await _capture(
          tester,
          key,
          '13',
          '13-transactions-delete-undo.png',
          'Transactions delete — Undo snackbar',
        );
        await tester.tap(find.text('Undo'));
        await _allowStorage(tester);

        // 14-15 — the archive, its two tabs.
        key = await _pump(tester, world, const ArchivedTransactionsScreen());
        await _allowStorage(tester);
        expect(
          find.byKey(const ValueKey('archived-row-arch-1')),
          findsOneWidget,
        );
        await _capture(
          tester,
          key,
          '14',
          '14-archived-transactions.png',
          'Archived screen — Transactions tab',
        );

        key = await _pump(tester, world, const ArchivedTransactionsScreen());
        await _allowStorage(tester);
        await tester.tap(find.byKey(const ValueKey('archive-tab-places')));
        await _settle(tester, frames: 6);
        expect(
          find.byKey(const ValueKey('archived-place-row-old-pier')),
          findsOneWidget,
        );
        await _capture(
          tester,
          key,
          '15',
          '15-archived-places.png',
          'Archived screen — Places tab',
        );

        // 16-18 — the places list, one place, and the map focused on it.
        key = await _pump(tester, world, const LocationsScreen(showMap: true));
        await _waitForOfflineRoads(tester);
        expect(
          find.byKey(const ValueKey('place-row-ostervale')),
          findsOneWidget,
        );
        await _capture(
          tester,
          key,
          '16',
          '16-places-list.png',
          'Places — offline map and saved places',
        );

        key = await _pump(
          tester,
          world,
          LocationDetailScreen(location: world.ostervale),
        );
        await _capture(
          tester,
          key,
          '17',
          '17-place-detail.png',
          'Place detail',
        );

        key = await _pump(
          tester,
          world,
          MapScreen(
            focus: LatLng(world.ostervale.latitude, world.ostervale.longitude),
            focusName: world.ostervale.name,
          ),
        );
        await _waitForOfflineRoads(tester);
        await _capture(
          tester,
          key,
          '18',
          '18-map-focused-on-place.png',
          'Map focused on a place',
        );

        // 19-23 — Overview, Trips, Pack and the two new-record forms.
        key = await _pump(
          tester,
          world,
          OverviewScreen(onOpenTab: (_) {}, onAddTransaction: () {}),
        );
        await _capture(
          tester,
          key,
          '19',
          '19-overview.png',
          'Overview — active trip and month totals',
        );

        key = await _pump(tester, world, const JourneysScreen());
        await _capture(tester, key, '20', '20-trips.png', 'Trips');

        key = await _pump(tester, world, const ChecklistsScreen());
        await _capture(tester, key, '21', '21-pack.png', 'Pack');

        key = await _pump(tester, world, const AddJourneyScreen());
        await _capture(tester, key, '22', '22-new-journey.png', 'New journey');

        key = await _pump(tester, world, const AddChecklistScreen());
        await _capture(tester, key, '23', '23-new-pack.png', 'New pack');

        // 24–25 — the top of Settings and its lower controls.
        key = await _pump(tester, world, const SettingsScreen());
        await _settle(tester, frames: 40);
        await _capture(
          tester,
          key,
          '24',
          '24-settings-top.png',
          'Settings — top',
        );

        await _show(tester, find.byKey(const ValueKey('settings-row-help')));
        await _capture(
          tester,
          key,
          '25',
          '25-settings-lower.png',
          'Settings — lower controls and Help',
        );

        // 26-28 — the widget gallery at its three sizes.
        key = await _pump(tester, world, const WidgetsScreen());
        expect(
          tester
              .widget<WidgetMiniature>(find.byType(WidgetMiniature).first)
              .size,
          WidgetMiniatureSize.twoByTwo,
        );
        await _capture(
          tester,
          key,
          '26',
          '26-widget-gallery-2x2.png',
          'Widget gallery — 2x2',
        );
        await _selectWidgetSize(tester, WidgetMiniatureSize.fourByTwo);
        await _capture(
          tester,
          key,
          '27',
          '27-widget-gallery-4x2.png',
          'Widget gallery — 4x2',
        );
        await _selectWidgetSize(tester, WidgetMiniatureSize.fourByFour);
        await _capture(
          tester,
          key,
          '28',
          '28-widget-gallery-4x4.png',
          'Widget gallery — 4x4',
        );

        // 29 — the nudge voice screen.
        key = await _pump(tester, world, const NudgeVoiceScreen());
        await _capture(
          tester,
          key,
          '29',
          '29-nudge-voice.png',
          'Nudge voice screen',
        );

        // 30-32 — categories in both directions and the editor sheet.
        key = await _pump(tester, world, const CategoryManagementScreen());
        await _settle(tester);
        await _capture(
          tester,
          key,
          '30',
          '30-categories-expenses.png',
          'Categories — Expenses',
        );
        await tester.tap(find.byKey(const ValueKey('category-kind-income')));
        await _settle(tester);
        await _capture(
          tester,
          key,
          '31',
          '31-categories-income.png',
          'Categories — Income',
        );

        key = await _pump(tester, world, const CategoryManagementScreen());
        await _settle(tester);
        await tester.tap(find.text('New category'));
        await _settle(tester, frames: 12);
        await _capture(
          tester,
          key,
          '32',
          '32-category-editor-sheet.png',
          'Category editor — colours and icons',
        );

        // 33 — the Add transaction direction chooser.
        key = await _pump(tester, world, const TransactionsScreen());
        await tester.tap(find.byKey(const ValueKey('transactions-add')));
        await _settle(tester, frames: 12);
        await _capture(
          tester,
          key,
          '33',
          '33-add-transaction-sheet.png',
          'Add transaction — expense/income chooser',
        );

        // 34 — search results for the invented market rows.
        key = await _pump(tester, world, const TransactionSearchView());
        await tester.enterText(
          find.byKey(const ValueKey('search-view-field')),
          'Market',
        );
        await _settle(tester, frames: 6);
        expect(find.byKey(const ValueKey('search-result-o-1')), findsOneWidget);
        await _capture(
          tester,
          key,
          '34',
          '34-search-results.png',
          'Search results',
        );

        // 35 — the trash with the one deleted record.
        key = await _pump(tester, world, const TrashScreen());
        await _allowStorage(tester);
        expect(find.byKey(const ValueKey('trash-row-trash-1')), findsOneWidget);
        await _capture(tester, key, '35', '35-trash.png', 'Trash');

        // 36 — the guide.
        key = await _pump(tester, world, const HelpScreen());
        await _capture(tester, key, '36', '36-help.png', 'Help / manual');

        // 37 — the first step of the first-run tutorial over Home.
        final tutorial = TutorialController();
        addTearDown(tutorial.dispose);
        tutorial.debugBegin(
          TutorialMissions.around,
          source: TutorialSource.prompt,
        );
        key = await _pump(
          tester,
          world,
          const HomeScreen(),
          navigatorKey: tutorial.navigatorKey,
          tutorial: tutorial,
        );
        await _settle(tester, frames: 12);
        expect(find.byKey(const ValueKey('tutorial-bubble')), findsOneWidget);
        await _capture(
          tester,
          key,
          '37',
          '37-first-run-tutorial.png',
          'First tutorial step over Home',
        );

        // 38 — choose a different currency and capture its confirmation.
        key = await _pump(tester, world, const SettingsScreen());
        final currency = find.byKey(const ValueKey('settings-row-currency'));
        await _show(tester, currency, alignment: 0.35);
        await tester.tap(currency);
        await _settle(tester, frames: 6);
        final indianRupee = find.text('₹  Indian Rupee');
        final picker = find.descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(Scrollable),
        );
        await _show(tester, indianRupee, scrollable: picker, alignment: 0.5);
        await tester.tap(indianRupee);
        await _allowStorage(tester);
        expect(
          find.byKey(const ValueKey('settings-currency-only-new')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('settings-currency-change-all')),
          findsOneWidget,
        );
        await _capture(
          tester,
          key,
          '38',
          '38-currency-change-prompt.png',
          'Currency change — Only new entries or Relabel existing entries',
        );
      });

      // Hand the platform back before the test's invariant check, which runs
      // before addTearDown. Leaving the override on fails the harness even
      // when every capture landed.
      debugDefaultTargetPlatformOverride = null;
      expect(tester.takeException(), isNull);
    },
    skip: true,
    timeout: const Timeout(Duration(minutes: 15)),
  );
}
