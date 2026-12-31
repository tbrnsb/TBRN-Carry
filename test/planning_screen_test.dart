import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/models/schedule.dart';
import 'package:daily_companion/models/payment_purpose.dart';
import 'package:daily_companion/providers/budget_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/savings_provider.dart';
import 'package:daily_companion/providers/schedule_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/calendar_screen.dart';
import 'package:daily_companion/screens/schedules_screen.dart';
import 'package:daily_companion/services/planning_reminders.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/utils/civil_calendar.dart';
import 'package:daily_companion/widgets/civil_picker.dart';
import 'package:daily_companion/widgets/planning_reminder_host.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

// The test binding advances timers synchronously. Run the actual Hive write
// on the real clock after confirming which occurrence the sheet selected.
class _PaymentProbe extends ScheduleProvider {
  _PaymentProbe(super.storage);
  Future<void> Function()? confirm;
  @override
  Future<void> pay(
    Occurrence item,
    TransactionProvider ledger, {
    String? link,
    ExpenseCover? cover,
  }) async {
    expect(confirm, isNull);
    confirm = () => super.pay(item, ledger, link: link, cover: cover);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final store = StorageService();
  setUpAll(() async {
    final font = FontLoader('Bricolage')
      ..addFont(rootBundle.load('assets/fonts/BricolageGrotesque.ttf'));
    await font.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
    await initTestStorage();
  });
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await store.clear();
  });
  tearDown(() {
    CivilCalendar.display = CivilCalendar.ad;
    BudgetCalendar.current = BudgetCalendar();
  });
  Future<ScheduleProvider> mount(
    WidgetTester tester,
    Widget home, {
    bool dark = false,
    double scale = 1.6,
  }) async {
    usePhoneLayout(tester, TestViewports.phoneSmall);
    final ledger = TransactionProvider();
    await tester.runAsync(ledger.initialize);
    final plans = _PaymentProbe(store);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: ledger),
          ChangeNotifierProvider<ScheduleProvider>.value(value: plans),
          ChangeNotifierProvider(create: (_) => SettingsProvider()),
          ChangeNotifierProvider(create: (_) => BudgetProvider()),
          ChangeNotifierProvider(create: (_) => SavingsProvider()),
          ChangeNotifierProvider(create: (_) => JourneyProvider()),
        ],
        child: MaterialApp(
          theme: dark ? AppTheme.dark() : AppTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
              disableAnimations: true,
            ),
            child: child!,
          ),
          home: home,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return plans;
  }

  for (final dark in [false, true]) {
    testWidgets(
      'Calendar, bill and payday forms at 360dp, 160% text, dark=$dark',
      (tester) async {
        CivilCalendar.display = dark ? CivilCalendar.bs : CivilCalendar.ad;
        await mount(tester, const CalendarScreen(), dark: dark);
        expect(find.text('Bills & paydays'), findsOneWidget);
        await tester.tap(find.text('Bills & paydays'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Add bill'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField).at(0), 'Internet');
        await tester.enterText(find.byType(TextFormField).at(1), '1500.50');
        await tester.ensureVisible(find.text('First due date'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('First due date'));
        await tester.pumpAndSettle();
        expect(
          find.byType(dark ? NepaliPicker : CalendarDatePicker),
          findsOneWidget,
        );
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Save bill'));
        await tester.pumpAndSettle();
        expect(find.text('1500.50'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tester.tap(find.text('Add payday'));
        await tester.pumpAndSettle();
        expect(find.text('Income source'), findsOneWidget);
        expect(store.schedules, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'scheduled payment offers mark and link without recording on open',
    (tester) async {
      final item = Schedule(
        name: 'Internet',
        minor: 150000,
        first: dayOnly(DateTime.now()),
        currency: Currency.rs,
      );
      await tester.runAsync(() => store.saveSchedule(item));
      final plans = await mount(
        tester,
        const SchedulesScreen(),
        dark: true,
      ) as _PaymentProbe;
      await tester.tap(find.text('Internet').first);
      await tester.pumpAndSettle();
      expect(find.text('Mark paid today'), findsOneWidget);
      expect(find.text('Link existing expense'), findsOneWidget);
      expect(store.containsTransaction(item.occurrence(0).key), false);
      expect(plans.confirm, isNull);
      await tester.tap(find.text('Mark paid today'));
      await tester.pumpAndSettle();
      expect(plans.confirm, isNotNull);
      await tester.runAsync(plans.confirm!);
      await tester.pumpAndSettle();
      expect(store.schedules.single.occurrence(0).handled, true);
      expect(store.containsTransaction(item.occurrence(0).key), true);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('pending banner stays behind the editor, then reappears', (
    tester,
  ) async {
    final item = Schedule(
      name: 'Internet',
      minor: 150000,
      first: dayOnly(DateTime.now()),
      currency: Currency.rs,
      leadDays: 2,
      end: dayOnly(DateTime.now()),
    );
    await tester.runAsync(() => store.saveSchedule(item));
    await mount(
      tester,
      const PlanningReminderHost(child: Scaffold(body: Text('Home'))),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('Internet'), findsOneWidget);
    final nav = Navigator.of(tester.element(find.text('Home')));
    nav.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: TextField()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Unsaved draft');
    await tester.pump(const Duration(minutes: 1));
    await tester.pump();
    expect(find.text('Internet'), findsNothing);
    expect(find.text('Unsaved draft'), findsOneWidget);
    nav.pop();
    await tester.pumpAndSettle();
    expect(find.text('Internet'), findsOneWidget);
    final occurrence = item.occurrence(0);
    final alert = PlanningReminder(
      occurrence.key,
      occurrence.remindAt!,
      item.name,
      'Due',
      'dailycompanion://bills/${occurrence.key}',
    );
    PlanningReminderHost.acknowledge(
      tester.element(find.text('Home')),
      Uri.parse(alert.payload),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('Internet'), findsNothing);
    expect(store.schedules.single.occurrence(0).handled, false);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('only a visible threshold is remembered after restart', (
    t,
  ) async {
    final ledger = TransactionProvider();
    await t.runAsync(() async {
      await ledger.initialize();
      await ledger.addTransaction(
        Income(
          amount: 100,
          category: 'salary',
          description: 'Pay',
          purpose: IncomePurpose.plan,
        ),
      );
      await ledger.addTransaction(
        Expense(
          amount: 80,
          category: ExpenseCategory.food,
          description: 'Lunch',
        ),
      );
    });
    ledger.dispose();
    const host = PlanningReminderHost(child: Scaffold(body: Text('Home')));
    await mount(t, host);
    final nav = Navigator.of(t.element(find.text('Home')));
    nav.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Editor')),
      ),
    );
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 1));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('planning_shown_thresholds'), isNull);
    nav.pop();
    await t.pumpAndSettle();
    expect(find.text('Everyday money · 80% spent'), findsOneWidget);
    expect(prefs.getStringList('planning_shown_thresholds'), hasLength(1));
    await t.pumpWidget(const SizedBox());
    await mount(t, host);
    await t.pump(const Duration(seconds: 1));
    await t.pump();
    expect(find.text('Everyday money · 80% spent'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });
  test('one reminder queue for budgets, bills, trips and savings', () async {
    final now = DateTime(2026, 10, 18, 8, 59);
    final b = Schedule(
      name: 'Rent',
      minor: 1000,
      currency: Currency.rs,
      first: DateTime(2026, 10, 20),
      leadDays: 2,
      end: DateTime(2026, 10, 20),
    );
    final trip = Journey(
      origin: 'Home',
      destination: 'College',
      startTime: DateTime(2026, 10, 18, 9, 10),
      startReminderEnabled: true,
      startReminderLeadMinutes: 10,
    );
    final budgets = BudgetProvider();
    await budgets.setLimit(label: 'food', amount: 100);
    final ledger = TransactionProvider();
    await ledger.initialize();
    await ledger.addTransaction(
      Expense(
        amount: 90,
        category: ExpenseCategory.food,
        description: 'Lunch',
        date: now,
      ),
    );
    final reminders = planningReminders(
      now: now,
      schedules: [b],
      trips: [trip],
      goals: [
        SavingsGoal(
          name: 'Laptop',
          period: SavingsPeriod.month,
          targetAmount: 1000,
        ),
      ],
      ledger: ledger,
      budgets: budgets,
    );
    expect(reminders.where((r) => !r.key.startsWith('saving-')), hasLength(3));
    final savings = reminders.where((r) => r.key.startsWith('saving-'));
    expect(savings.first.at, DateTime(2026, 10, 31, 9));
    expect(savings.elementAt(1).at, DateTime(2026, 11, 30, 9));
    final rent = reminders.singleWhere((r) => r.occurrence != null);
    expect(Uri.parse(rent.route).pathSegments.single, b.occurrence(0).key);
    final due = DateTime(2026, 10, 18, 9, 1);
    final tripKey = reminders.singleWhere((r) => r.journey).key;
    final armed = {rent.key, tripKey, 'obsolete'};
    expect(
      alarmsToCancel(
        armed: armed,
        reminders: reminders,
        desired: {},
        visible: false,
        now: due,
      ),
      {'obsolete'},
    );
    expect(
      alarmsToCancel(
        armed: armed,
        reminders: reminders,
        desired: {},
        visible: true,
        now: due,
      ),
      armed,
    );
    expect(rent.scheduleOnDevice(now, true), false);
    expect(rent.scheduleOnDevice(now, false), true);
    expect(rent.pending(DateTime(2026, 10, 18, 9)), true);
    final warning = reminders.where((r) => r.pending(now)).single;
    expect(warning.title, 'Food budget');
    expect(Uri.parse(warning.payload).queryParameters['period'], 'month');
    expect(
      Uri.parse(warning.payload).queryParameters['reminder'],
      warning.identity,
    );
    final daily = planningReminders(
      now: DateTime(2026, 10, 18, 15),
      schedules: [],
      trips: [],
      goals: [
        SavingsGoal(
          name: 'Daily',
          period: SavingsPeriod.day,
          targetAmount: 100,
        ),
      ],
      ledger: ledger,
      budgets: BudgetProvider(),
    );
    expect(
      daily.firstWhere((r) => r.at.isAfter(DateTime(2026, 10, 18, 15))).at,
      DateTime(2026, 10, 19, 9),
    );
  });
}
