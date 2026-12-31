// Opt-in real widget captures. Set COMPANION_SHOTS to an output directory.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/main.dart';
import 'package:daily_companion/services/automatic_backup.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_track_provider.dart';
import 'package:daily_companion/screens/app_icon_screen.dart';
import 'package:daily_companion/screens/budgets/budgets_screen.dart';
import 'package:daily_companion/screens/budgets/money_plan_screen.dart';
import 'package:daily_companion/screens/checklists/add_checklist_screen.dart';
import 'package:daily_companion/screens/checklists/checklist_detail_screen.dart';
import 'package:daily_companion/screens/commutes/commute_privacy_screen.dart';
import 'package:daily_companion/screens/commutes/commutes_screen.dart';
import 'package:daily_companion/screens/journeys/add_journey_screen.dart';
import 'package:daily_companion/screens/journeys/journey_detail_sheets.dart';
import 'package:daily_companion/screens/journeys/journey_replay_screen.dart';
import 'package:daily_companion/screens/journeys/road_comparison_screen.dart';
import 'package:daily_companion/screens/journeys/trip_summary_screen.dart';
import 'package:daily_companion/screens/locations/add_location_screen.dart';
import 'package:daily_companion/screens/map/map_screen.dart';
import 'package:daily_companion/screens/overview/daily_check_in_screen.dart';
import 'package:daily_companion/screens/reviews/reviews_screen.dart';
import 'package:daily_companion/screens/settings/category_management_screen.dart';
import 'package:daily_companion/screens/settings/nudge_voice_screen.dart';
import 'package:daily_companion/screens/settings/widgets_screen.dart';
import 'package:daily_companion/screens/settings_screen.dart';
import 'package:daily_companion/screens/transactions/archived_transactions_screen.dart';
import 'package:daily_companion/screens/transactions/category_transactions_screen.dart';
import 'package:daily_companion/screens/transactions/expense_detail_screen.dart';
import 'package:daily_companion/screens/transactions/income_detail_screen.dart';
import 'package:daily_companion/screens/transactions/other_category_screen.dart';
import 'package:daily_companion/screens/trash_screen.dart';
import 'package:daily_companion/services/daily_check_in_store.dart';
import 'package:daily_companion/services/journey_replay.dart';
import 'package:provider/provider.dart';
import 'package:daily_companion/providers/schedule_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/utils/civil_calendar.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/screens/locations/location_detail_screen.dart';
import 'package:daily_companion/screens/journeys/journey_detail_screen.dart';
import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/models/schedule.dart';
import 'package:daily_companion/screens/calendar_screen.dart';
import 'package:daily_companion/screens/schedules_screen.dart';
import 'package:daily_companion/screens/settings/island_studio.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/providers/budget_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/screens/appearance_setup_screen.dart';
import 'package:daily_companion/screens/home_screen.dart';
import 'package:daily_companion/screens/settings/help_screen.dart';
import 'package:daily_companion/services/home_widget_service.dart';
import 'package:daily_companion/tutorial/tutorial_controller.dart';
import 'package:daily_companion/tutorial/tutorial_steps.dart';
import 'package:daily_companion/widgets/feedback_controls.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

class _NoLauncher implements HomeWidgetPlatform {
  @override
  Future<void> saveSnapshot(String json) async {}
  @override
  Future<void> updateWidgets() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final directory = Platform.environment['COMPANION_SHOTS'];
  testWidgets('First launch, practice, theme settings and touch feedback', (
    t,
  ) async {
    usePhoneLayout(t, const Size(390, 844));
    SharedPreferences.setMockInitialValues({});
    final root = GlobalKey();
    final temp = Directory.systemTemp.createTempSync('companion-first');
    final messenger = t.binding.defaultBinaryMessenger;
    // Use the real UI with a fake Android directory grant and no disk export.
    var backupOn = false;
    messenger.setMockMethodCallHandler(AutomaticBackup.channel, (call) async {
      if (call.method == 'choose') backupOn = true;
      if (call.method == 'disable') backupOn = false;
      return {
        'enabled': backupOn,
        'frequency': 'DAILY',
        'last': DateTime(2026, 12, 29, 9, 30).millisecondsSinceEpoch,
        'next': DateTime(2026, 12, 30, 9, 30).millisecondsSinceEpoch,
        'folder': 'Documents/Carry',
      };
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(AutomaticBackup.channel, null),
    );
    var feeds = 0;
    const audio = MethodChannel('companion/receipt');
    messenger.setMockMethodCallHandler(audio, (call) async {
      if (call.method == 'feed') feeds++;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(audio, null));
    const path = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(path, (call) async => temp.path);
    addTearDown(() {
      messenger.setMockMethodCallHandler(path, null);
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    });
    final settings = SettingsProvider();
    final budgets = BudgetProvider();
    await t.runAsync(() async {
      await initTestStorage();
      await StorageService.practice().initializePractice();
      for (final font in [
        ('Bricolage', 'assets/fonts/BricolageGrotesque.ttf'),
        ('Doto', 'assets/fonts/Doto.ttf'),
        ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
      ]) {
        await (FontLoader(font.$1)..addFont(rootBundle.load(font.$2))).load();
      }
      final mono = Platform.environment['COMPANION_MONO'];
      if (mono != null) {
        await (FontLoader('monospace')..addFont(
              File(mono)
                  .readAsBytes()
                  .then((data) => ByteData.sublistView(data)),
            ))
            .load();
      }
      await settings.load();
      await budgets.load();
    });
    Future<void> settle([bool Function()? check]) async {
      for (var i = 0; i < 250; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await t.pump(const Duration(milliseconds: 150));
        if (check == null || check()) break;
      }
      if (check != null) expect(check(), isTrue);
      await t.pumpAndSettle();
    }

    // Recheck late screens without encoding every earlier PNG again.
    final from =
        int.tryParse(Platform.environment['COMPANION_FROM'] ?? '') ?? 1;
    Future<void> shot(String name, {bool inMotion = false}) async {
      if (!inMotion) await settle();
      final number = int.tryParse(name.split('-').first);
      if (number != null && number < from) return;
      final boundary =
          root.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await t.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        final out = File('$directory/$name.png');
        await out.create(recursive: true);
        await out.writeAsBytes(data!.buffer.asUint8List());
      });
      expect(t.takeException(), isNull);
    }

    // Render actual Flutter frames at fixed intervals, independent of host
    // screenshot overhead. The ordinary stills run does not capture frames.
    final motion = Platform.environment['COMPANION_MOTION'] == '1';
    Future<void> recordTap(Finder target, String label) async {
      await t.tap(target);
      await t.pump();
      for (var i = 0; i < 22; i++) {
        await shot(
          'motion/$label-${i.toString().padLeft(2, '0')}',
          inMotion: true,
        );
        await t.pump(const Duration(microseconds: 16667));
      }
      await settle();
    }

    Finder key(String name) => find.byKey(ValueKey(name));
    Future<void> tap(Finder f) async {
      if (f.hitTestable().evaluate().isEmpty) await t.ensureVisible(f.first);
      await t.pumpAndSettle();
      await t.tap(f.first);
      await settle();
    }

    await t.pumpWidget(
      RepaintBoundary(
        key: root,
        child: MainApp(
          settings: settings,
          budgets: budgets,
          homeWidgetPlatform: _NoLauncher(),
        ),
      ),
    );
    await settle(
      () => find.byType(AppearanceSetupScreen).evaluate().isNotEmpty,
    );
    final controller = TutorialController.maybeOf(
      t.element(find.byType(HomeScreen, skipOffstage: false)),
    )!;
    await shot('01-setup');
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    t.view.physicalSize = const Size(360, 640);
    t.platformDispatcher.textScaleFactorTestValue = 1.6;
    await shot('11-large-type');
    t.platformDispatcher.clearTextScaleFactorTestValue();
    t.view.physicalSize = const Size(390, 844);
    await settle();
    await tap(key('theme-card-catppuccin'));
    await shot('02-selection');
    await tap(key('theme-card-generic'));
    await tap(key('appearance-setup-save'));
    await settle(() => controller.currentStep?.id == 'around.transactions');
    await shot('03-tour');
    if (motion) {
      await recordTap(find.text('Next'), 'tour');
    } else {
      await tap(find.text('Next'));
    }
    await shot('25-trips-tour');
    t.view.physicalSize = const Size(360, 640);
    t.platformDispatcher.textScaleFactorTestValue = 1.6;
    await shot('26-tour-large');
    expect(
      t.getBottomLeft(find.text(controller.currentStep!.body)).dy,
      lessThanOrEqualTo(t.getTopLeft(find.text('Skip section')).dy),
    );
    t.platformDispatcher.clearTextScaleFactorTestValue();
    t.view.physicalSize = const Size(390, 844);
    await settle();
    await t.runAsync(() => t.tap(find.text('Skip section')));
    await settle(() => controller.mission?.id == TutorialMissions.moneyId);
    await shot('04-practice');
    await t.runAsync(() => t.tap(find.text('Skip tutorial')));
    await settle(() => controller.phase == TutorialPhase.idle);
    await tap(find.byTooltip('Settings'));
    await tap(key('settings-appearance-ticket'));
    await shot('05-appearance');
    final appearance = Scrollable.of(t.element(key('settings-row-theme')));
    await t.ensureVisible(find.text('Receipt style'));
    await shot('65-paper-setting');
    // Theme can leave the lazy list's cache while the receipt options are in view.
    appearance.position.jumpTo(0);
    await settle();
    await tap(key('settings-row-theme'));
    await shot('06-themes');
    await tap(key('settings-option-preview-Catppuccin'));
    await shot('10-preview');
    await tap(key('theme-preview-back'));
    await tap(key('settings-option-Catppuccin'));
    await settings.setThemeMode(ThemeMode.dark);
    await shot('07-night');
    await t.scrollUntilVisible(
      find.byType(FeedbackControls),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tap(find.byType(FeedbackControls));
    await shot('08-haptics');
    controller.navigatorKey.currentState!.pop();
    await settle();
    controller.navigatorKey.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const HelpScreen()),
    );
    await shot('09-replay');
    await tap(key('help-practice-controls'));
    await shot('49-sample');
    await tap(find.text('Weathered'));
    await tap(find.text('Add sample coffee'));
    await shot('50-weathered');
    await tap(key('controls-next'));
    await shot('51-sample-debt');
    await tap(find.text('Mark sample paid'));
    expect(find.text('Paid Asha'), findsOneWidget);
    await tap(key('controls-next'));
    await tap(find.byTooltip('Wallet'));
    await shot('52-sample-icons');
    await tap(key('controls-next'));
    await tap(find.text('Pine ridge'));
    await shot('53-sample-view');
    await tap(key('controls-next'));
    await settle(() => find.text('Ginkgo').evaluate().isNotEmpty);
    await tap(find.text('Ginkgo'));
    await shot('54-sample-place');
    await tap(key('controls-next'));
    expect(feeds, 0);
    expect(settings.backdrop, 'mountains-cycle');
    await t.ensureVisible(key('help-search'));
    await t.enterText(key('help-search'), 'Event icons');
    await settle();
    await tap(find.text('Calendar and event icons'));
    await shot('55-guide');
    await tap(find.text('Open').first);
    await tap(key('calendar-open-selected-day'));
    expect(key('transactions-add'), findsOneWidget);
    controller.navigatorKey.currentState!.context
        .read<TransactionProvider>()
        .setSelectedDay(null);
    controller.navigatorKey.currentState!.pop();
    await settle();
    await t.enterText(key('help-search'), 'Receipt printer');
    await settle();
    await tap(find.text('Receipt printer').last);
    await shot('56-guide-print');
    final nav = controller.navigatorKey.currentState!;
    nav.popUntil((route) => route.isFirst);
    await settle();
    await settings.setPalette(AppPalette.generic);
    await settings.setThemeMode(ThemeMode.light);
    await shot('12-overview');
    final schedules = nav.context.read<ScheduleProvider>();
    final now = DateTime.now();
    final today = dayOnly(now);
    final due = today;
    final ledger = nav.context.read<TransactionProvider>();
    await t.runAsync(() async {
      await ledger.addTransactionsInBulk([
        Income(
          category: 'salary',
          amount: 5260,
          description: 'Pay',
          date: today,
        ),
        Expense(
          category: ExpenseCategory.food,
          amount: 450,
          description: 'Lunch',
          date: today,
        ),
        Expense(
          category: ExpenseCategory.travel,
          amount: 6500,
          description: 'Bus tickets',
          date: today,
        ),
      ]);
    });
    expect(settings.backdrop, 'mountains-cycle');
    await settings.chooseBackdrop('mountains');
    await shot('36-classic');
    expect(feeds, 1);
    await settings.setThemeMode(ThemeMode.dark);
    await shot('45-classic-dark');
    await settings.setThemeMode(ThemeMode.light);
    await settings.chooseBackdrop('mountains-cycle');
    await shot('46-cycle');
    await settings.chooseBackdrop('mountains');
    await settle();
    await tap(find.text('Transactions').last);
    await shot('37-none');
    expect(key('debt-count'), findsNothing);
    final printerTop = t.getTopLeft(key('summary-period'));
    await tap(find.text('Overview').last);
    final first = DateTime(today.year, today.month);
    DateTime sampleDay(int d) => shiftDay(first, d - 1);
    await t.runAsync(() async {
      for (final (name, day, amount, collect) in [
        ('Asha', due, 50000, false),
        ('Rohan', due, 120000, true),
        ('Maya', shiftDay(today, 4), 75000, true),
      ]) {
        await schedules.add(
          Schedule(
            name: name,
            first: day,
            end: day,
            minor: amount,
            currency: Currency.rs,
            debt: true,
            payday: collect,
          ),
        );
      }
      await schedules.add(
        Schedule(
          name: 'Studio salary',
          first: sampleDay(6),
          minor: 4500000,
          currency: Currency.rs,
          unit: RepeatUnit.week,
          every: 2,
          payday: true,
        ),
      );
      await settings.setBirthday(sampleDay(12), CivilCalendar.ad, true);
      await settings.setBirthday(sampleDay(20), CivilCalendar.ad, true);
    });
    await shot('38-agenda');
    expect(find.text('Repay Asha'), findsOneWidget);
    expect(find.text('Collect from Rohan'), findsOneWidget);
    await tap(key('overview-add'));
    await shot('13-chooser');
    expect(
      t.getBottomLeft(find.text('Pending')).dy,
      lessThan(t.getTopLeft(key('add-transaction-out')).dy),
    );
    nav.pop();
    await settle();
    await shot('17-receipt');
    expect(
      feeds,
      1,
      reason: 'Opening or cancelling the form and changing tabs are silent.',
    );
    expect(find.text('Property of TBRN'), findsOneWidget);
    expect(t.getTopLeft(key('summary-period')), printerTop);
    expect(
      find.descendant(of: key('debt-count'), matching: find.text('3')),
      findsOneWidget,
    );
    await tap(key('transactions-debts'));
    await shot('39-debts');
    await tap(key('debts-collect'));
    await shot('57-collect');
    await tap(key('debts-collect'));
    t.view.physicalSize = const Size(320, 680);
    t.platformDispatcher.textScaleFactorTestValue = 1.4;
    await shot('58-compact-debt');
    t.platformDispatcher.clearTextScaleFactorTestValue();
    t.view.physicalSize = const Size(390, 844);
    await settle();
    nav.pop();
    await settle();
    await settings.setPalette(AppPalette.fieldbook);
    await settings.setThemeMode(ThemeMode.dark);
    await shot('40-night');
    await settings.setMatchReceipt(false);
    await shot('59-ivory');
    await settings.setMatchReceipt(true);
    t.view.physicalSize = const Size(320, 680);
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    await settle();
    expect(t.takeException(), isNull);
    // Scroll the printer away to inspect the shortcuts and the filters.
    await t.drag(key('summary-period'), const Offset(0, -190));
    await shot('41-compact');
    expect(key('transactions-debts').hitTestable(), findsOneWidget);
    expect(key('ledger-filter-income').hitTestable(), findsOneWidget);
    expect(find.text('Insights'), findsOneWidget);
    expect(
      t.getSize(key('transactions-ledger')).width,
      greaterThanOrEqualTo(48),
    );
    t.platformDispatcher.clearTextScaleFactorTestValue();
    t.view.physicalSize = const Size(390, 844);
    await settings.setPalette(AppPalette.generic);
    await settings.setThemeMode(ThemeMode.light);
    await settle();
    await t.drag(key('summary-period'), const Offset(0, 410));
    await settle();
    expect(feeds, 1);
    await t.runAsync(
      () => ledger.addTransaction(
        Expense(
          category: ExpenseCategory.food,
          amount: 250,
          description: 'Coffee',
          date: today,
        ),
      ),
    );
    await t.pump();
    expect(feeds, 2);
    if (Platform.environment['COMPANION_FEED'] == '1') {
      for (var i = 0; i < 30; i++) {
        await shot(
          'feed/frame-${i.toString().padLeft(2, '0')}',
          inMotion: true,
        );
        await t.pump(const Duration(milliseconds: 50));
      }
    }
    await settle();
    await tap(find.text('Overview').last);
    expect(feeds, 2);
    nav.push(MaterialPageRoute<void>(builder: (_) => const IslandStudio()));
    await shot('14-islands');
    await tap(find.text('Celebrations'));
    await t.drag(find.text('Create your own'), const Offset(0, -250));
    await shot('60-celebrations');
    await tap(find.text('Celebrations'));
    await settle();
    await tap(find.text('Pine ridge'));
    nav.pop();
    await settle();
    await shot('15-pine');
    await settings.chooseBackdrop('dots');
    await shot('61-dots');
    await settings.setThemeMode(ThemeMode.dark);
    await shot('62-dot-dark');
    await settings.chooseBackdrop('forest');
    await shot('63-pine-dark');
    await settings.setThemeMode(ThemeMode.light);
    await settings.chooseBackdrop('mountains');
    nav.push(
      MaterialPageRoute<void>(builder: (_) => CalendarScreen(initialDay: due)),
    );
    await shot('16-calendar');
    await tap(key('calendar-icons'));
    await shot('64-event-icons');
    await tap(key('event-payday-Wallet'));
    await tap(find.byTooltip('Close').last);
    await tap(find.byKey(CalendarScreen.dayKey(20)));
    await shot('42-birthday');
    await tap(key('calendar-view'));
    await shot('43-week');
    await tap(key('calendar-view'));
    await settings.setThemeMode(ThemeMode.dark);
    await shot('44-calendar-dark');
    await settings.setThemeMode(ThemeMode.light);
    nav.pop();
    await settle();
    await settings.setDisplayCalendar(CivilCalendar.bs);
    nav.push(
      MaterialPageRoute<void>(builder: (_) => CalendarScreen(initialDay: due)),
    );
    await shot('47-calendar-bs');
    expect(find.byKey(ValueKey('calendar-debt-${due.day}')), findsOneWidget);
    expect(find.text(CivilCalendar.bs.title(due)), findsOneWidget);
    nav.pop();
    await settle();
    await settings.setDisplayCalendar(CivilCalendar.ad);
    await settle();
    final place = Location(
      name: 'Garden of Dreams',
      latitude: 27.7141,
      longitude: 85.3145,
      description: 'Meet at the front gate',
      pinned: true,
      artwork: 'street',
      color: '#165A50',
      notificationsEnabled: false,
    );
    await t.runAsync(
      () => nav.context.read<LocationProvider>().addLocation(place),
    );
    nav.push(
      MaterialPageRoute<void>(
        builder: (_) => LocationDetailScreen(location: place),
      ),
    );
    await shot('18-place');
    await tap(find.byTooltip('Customise place card'));
    await shot('19-place-art');
    for (final label in ['Stillwater', 'Switchbacks', 'Ginkgo']) {
      expect(find.text(label), findsOneWidget);
    }
    if (motion) {
      await recordTap(find.text('Distance rings'), 'rings');
      await recordTap(find.byTooltip('Indigo'), 'colour');
      await recordTap(find.text('Palm frond'), 'frond');
      await recordTap(find.text('Terraces'), 'terraces');
      await recordTap(find.text('Distance rings'), 'return');
    } else {
      await tap(find.text('Distance rings'));
      await tap(find.byTooltip('Indigo'));
    }
    await tap(find.byTooltip('Change place icon'));
    await shot('33-icon');
    await tap(find.byTooltip('garden'));
    await tap(find.text('Save design'));
    await settle(
      () =>
          nav.context
              .read<LocationProvider>()
              .getLocationById(place.id)
              ?.color ==
          '#29446B',
    );
    expect(
      nav.context.read<LocationProvider>().getLocationById(place.id)?.icon,
      'garden',
    );
    await shot('20-place-saved');
    await tap(find.byTooltip('Customise place card'));
    await tap(find.byTooltip('Import card'));
    await shot('27-card-import');
    final design = File('examples/Stillwater.card.json')
        .readAsStringSync()
        .replaceFirst('Stillwater', 'Blue hour');
    messenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async =>
          call.method == 'Clipboard.getData' ? {'text': design} : null,
    );
    await tap(find.text('Paste JSON'));
    expect(find.text('Blue hour'), findsOneWidget);
    await shot('28-card-preview');
    await tap(find.text('Save design'));
    await settle(
      () =>
          settings.placeCards.isNotEmpty &&
          find.text('Save design').evaluate().isEmpty,
    );
    await shot('29-card');
    await settings.setThemeMode(ThemeMode.dark);
    await shot('30-card-night');
    await tap(find.byTooltip('Customise place card'));
    await shot('31-editor-night');
    t.view.physicalSize = const Size(320, 600);
    t.platformDispatcher.textScaleFactorTestValue = 1.6;
    await shot('32-editor-large');
    t.platformDispatcher.clearTextScaleFactorTestValue();
    t.view.physicalSize = const Size(390, 844);
    await settle();
    await tap(find.byTooltip('Close').last);
    await settings.setThemeMode(ThemeMode.light);
    await settle();
    for (final (name, label) in [
      ('Stillwater', '48-stillwater'),
      ('Switchbacks', '34-switchbacks'),
      ('Ginkgo', '35-ginkgo'),
    ]) {
      await tap(find.byTooltip('Customise place card'));
      await tap(find.text(name));
      await tap(find.text('Save design'));
      await settle(() => find.text('Save design').evaluate().isEmpty);
      expect(settings.placeCards.single.name, 'Blue hour');
      await shot(label);
    }
    nav.pop();
    await settle();
    await settings.setEnableMap(true);
    final start = now.subtract(const Duration(hours: 3));
    DateTime elapsed(int minutes) => start.add(Duration(minutes: minutes));
    // Fictional coordinates and times, used only with the offline basemap.
    const points = [
      (27.7141, 85.3145),
      (27.7135, 85.3155),
      (27.7111, 85.3159),
      (27.7094, 85.3164),
      (27.7064, 85.3167),
      (27.7049, 85.3151),
      (27.7016, 85.3148),
      (27.7000, 85.3157),
      (27.6987, 85.3189),
      (27.6972, 85.3211),
      (27.6952, 85.3221),
      (27.6943, 85.3224),
      (27.6910, 85.3206),
      (27.6874, 85.3199),
      (27.6844, 85.3194),
      (27.6829, 85.3199),
      (27.6792, 85.3189),
      (27.6773, 85.3183),
      (27.6751, 85.3201),
      (27.6738, 85.3225),
      (27.6727, 85.3250),
    ];
    final journey = Journey(
      customTitle: 'A walk to Patan',
      participants: [
        TripParticipant(id: 'me', name: 'Sam', createdAt: start),
        TripParticipant(id: 'friend', name: 'Asha', createdAt: start),
      ],
      localParticipantId: 'me',
      stops: [
        JourneyStop(
          role: JourneyStopRole.origin,
          order: 0,
          name: 'Thamel',
          latitude: points.first.$1,
          longitude: points.first.$2,
          departedAt: start,
        ),
        JourneyStop(
          role: JourneyStopRole.waypoint,
          order: 1,
          name: 'Thapathali',
          latitude: points[10].$1,
          longitude: points[10].$2,
          arrivedAt: elapsed(50),
          departedAt: elapsed(70),
          notes: 'Tea by the river',
        ),
        JourneyStop(
          role: JourneyStopRole.destination,
          order: 2,
          name: 'Mangal Bazaar',
          latitude: points.last.$1,
          longitude: points.last.$2,
          arrivedAt: elapsed(120),
        ),
      ],
      origin: 'Thamel',
      destination: 'Mangal Bazaar',
      startTime: now.subtract(const Duration(hours: 3)),
      endTime: now.subtract(const Duration(hours: 1)),
      completed: true,
      notes: 'Stop for tea on the way back.',
    );
    await t.runAsync(
      () => nav.context.read<JourneyProvider>().addJourney(journey),
    );
    final track = JourneyTrack(
      journeyId: journey.id,
      updatedAt: elapsed(120),
      points: [
        for (final (i, xy) in points.indexed)
          TrackPoint(
            latitude: xy.$1,
            longitude: xy.$2,
            at: elapsed(i * 5 + (i > 10 ? 20 : 0)),
            accuracy: 5,
          ),
      ],
    );
    final tea = Expense(
      amount: 150,
      category: ExpenseCategory.food,
      description: 'Milk tea',
      paidByParticipantId: 'me',
      date: elapsed(58),
      journeyId: journey.id,
      journeyStopId: journey.stops[1].id,
    );
    await t.runAsync(() async {
      await StorageService().saveJourneyTrack(track);
      await nav.context.read<JourneyTrackProvider>().load();
      await ledger.addTransaction(tea);
    });
    nav.push(
      MaterialPageRoute<void>(
        builder: (_) => JourneyDetailScreen(journey: journey),
      ),
    );
    await shot('21-journey');
    await tap(key('journey-details-toggle'));
    await shot('22-details');
    nav.pop();
    await settle();
    await tap(find.text('Share journey'));
    await shot('23-share');
    await tap(find.text('Journey book'));
    await tap(find.text('Include journey name'));
    await tap(find.text('Show stop names'));
    await tap(find.byTooltip('Jump to preview'));
    await shot('24-journal');
    expect(
      find.descendant(
        of: key('journey-summary-image'),
        matching: find.text('Mangal Bazaar'),
      ),
      findsOneWidget,
    );
    nav.popUntil((route) => route.isFirst);
    await settle();
    Future<void> closePage() async {
      nav.pop();
      await settle();
    }

    Future<void> visit(
      String name,
      Widget page, {
      Future<void> Function()? explore,
      bool Function()? ready,
      Future<void> Function()? beforeShot,
    }) async {
      nav.push(MaterialPageRoute<void>(builder: (_) => page));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      await settle(ready);
      await beforeShot?.call();
      await shot(name);
      await explore?.call();
      await closePage();
    }

    await visit(
      '66-settings',
      const SettingsScreen(),
      explore: () async {
        for (final (topic, id) in [
          ('money', 67),
          ('alerts', 68),
          ('journeys', 69),
          ('data', 70),
        ]) {
          final row = key('settings-topic-$topic');
          if (row.hitTestable().evaluate().isEmpty) {
            await t.scrollUntilVisible(
              row,
              160,
              scrollable: find.byType(Scrollable).first,
            );
          }
          await tap(row);
          await shot('$id-$topic');
          if (topic == 'data') {
            await tap(key('auto-backup-switch'));
            await shot('114-backup-permission');
            await tap(key('backup-confirm'));
            await shot('115-backup-active');
            await tap(find.text('Schedule'));
            await shot('116-backup-frequency');
            await tap(find.text('Cancel'));
          }
          await closePage();
        }
      },
    );
    await visit(
      '71-widgets',
      const WidgetsScreen(),
      explore: () async {
        await tap(key('shelf-overview'));
        await shot('72-edit-widget');
        await closePage();
      },
    );
    await visit('73-widget-sizes', const WidgetSizesScreen());
    await visit('74-voice', const NudgeVoiceScreen());
    await visit('75-app-icon', const AppIconScreen());
    await visit('76-all-settings', const SettingsScreen(showAllSettings: true));
    final day = ValueNotifier(today);
    addTearDown(day.dispose);
    final prefs = await SharedPreferences.getInstance();
    await visit(
      '77-check-in',
      DailyCheckInScreen(store: DailyCheckInStore(prefs), day: day),
    );
    final bag = Checklist(
      id: 'demo-bag',
      name: 'Bandipur weekend',
      description: 'Two nights in the hills',
      items: [
        for (final (i, name) in [
          'Water bottle',
          'Power bank',
          'Sunglasses',
          'Light jacket',
          'Trekking shoes',
          'First aid kit',
          'Trail mix',
        ].indexed)
          ChecklistItem(
            checklistId: 'demo-bag',
            name: name,
            order: i,
            isChecked: i < 3,
          ),
      ],
    );
    await t.runAsync(
      () => nav.context.read<ChecklistProvider>().addChecklist(bag),
    );
    for (final (label, file) in [
      ('Trips', '78-trips'),
      ('Pack', '79-pack'),
      ('Places', '80-places'),
    ]) {
      await tap(find.text(label).last);
      if (label == 'Places') {
        await settle(() => key('offline-road-geometry').evaluate().isNotEmpty);
      }
      await shot(file);
    }
    await visit('81-checklist', ChecklistDetailScreen(checklist: bag));
    await visit('82-add-pack', const AddChecklistScreen());
    await visit(
      '83-add-place',
      const AddLocationScreen(
        initialName: 'Courtyard',
        initialLatitude: 27.6727,
        initialLongitude: 85.3250,
      ),
    );
    await visit('84-routes', const CommutesScreen());
    await visit('85-privacy', const CommutePrivacyScreen());
    await visit('86-new-trip', const AddJourneyScreen());
    await visit('87-log', JourneyLogScreen(journey: journey));
    await visit('88-expenses', JourneyExpensesScreen(journey: journey));
    await visit(
      '89-leg',
      JourneyLegScreen(
        journey: journey,
        stopId: journey.stops[1].id,
        transactions: [tea],
      ),
    );
    await visit('90-summary', TripSummaryScreen(journeyId: journey.id));
    await visit(
      '91-map',
      MapScreen(journeyId: journey.id),
      ready: () =>
          key('offline-road-geometry').evaluate().isNotEmpty &&
          find.textContaining('Checking roads').evaluate().isEmpty,
    );
    // Give the road worker time outside the simulated frame clock. An
    // indeterminate progress indicator can't settle until matching finishes.
    await visit(
      '92-paths',
      RoadComparisonScreen(track: track),
      ready: () =>
          find.text('Travel method').evaluate().isNotEmpty &&
          key('offline-road-geometry').evaluate().isNotEmpty,
    );
    await visit(
      '93-replay',
      JourneyReplayScreen(
        title: journey.customTitle,
        replay: JourneyReplay.from(journey, track)!,
      ),
      ready: () => key('offline-road-geometry').evaluate().isNotEmpty,
      beforeShot: () async {
        final slider = find.byType(Slider);
        await t.tapAt(t.getCenter(slider));
        await settle();
        expect(t.widget<Slider>(slider).value, greaterThan(0));
      },
    );
    await tap(find.text('Transactions').last);
    await visit('94-schedule', const SchedulesScreen());
    await visit('95-budgets', const BudgetsScreen());
    await visit('96-plan', const MoneyPlanScreen());
    await visit('97-savings', const MoneyPlanScreen(tab: 1));
    await visit('98-purchase', const PurchasePlanner());
    await visit(
      '99-payday',
      const MoneyPlanScreen(payday: true),
      explore: closePage, // The payday options sheet is above Money plan.
    );
    final coffee = ledger.filteredTransactions.whereType<Expense>().firstWhere(
      (e) => e.description == 'Coffee',
    );
    final salary = ledger.filteredTransactions.whereType<Income>().first;
    await visit('100-expense', ExpenseDetailScreen(expense: coffee));
    await visit('101-income', IncomeDetailScreen(income: salary));
    await visit(
      '102-category-history',
      CategoryTransactionsScreen(
        meta: CategoryRegistry.metaFor(ExpenseCategory.food),
        isIncome: false,
      ),
    );
    await visit(
      '103-other-category',
      const OtherCategoryScreen(),
      explore: () async {
        expect(
          t.getSize(find.text('Vegetables')).height,
          t.getSize(find.text('Fruits')).height,
        );
      },
    );
    await visit('104-archived', const ArchivedTransactionsScreen());
    await visit('105-trash', const TrashScreen());
    await visit(
      '106-review',
      const ReviewsScreen(),
      explore: () async {
        await tap(find.byTooltip('Export PDF'));
        await shot('107-pdf');
        await closePage();
      },
    );
    await visit('108-annual', const ReviewsScreen(annual: true));
    for (final (kind, index) in [('out', 109), ('in', 110)]) {
      await tap(key('transactions-add'));
      await tap(key('add-transaction-$kind'));
      await shot('$index-new-$kind');
      await closePage();
    }
    await t.runAsync(() async {
      for (final (i, item) in [
        ('Climbing', 'fitness', 0xffee9777),
        ('Books', 'book', 0xffeaa652),
        ('Cycling', 'bike', 0xffd99381),
        ('Photography', 'camera', 0xff90adb3),
        ('Weekend train', 'train', 0xffa5bd93),
        ('Stationery', 'school', 0xffbdafd6),
      ].indexed) {
        final category = await ledger.createTransactionCategory(
          CustomCategory(name: item.$1, iconKey: item.$2, colorValue: item.$3),
        );
        await ledger.addTransaction(
          Expense(
            amount: (6 - i) * 145.0,
            category: ExpenseCategory.other,
            description: item.$1,
            date: today,
            customCategoryName: item.$1,
            customCategoryId: category!.id,
          ),
        );
      }
    });
    await visit(
      '111-categories',
      const CategoryManagementScreen(),
      explore: () async {
        await tap(key('category-create'));
        await t.enterText(key('category-name-field'), 'Morning coffee');
        await shot('112-new-category');
        await closePage();
      },
    );
    await tap(key('transactions-insights'));
    await t.drag(key('summary-period'), const Offset(0, -330));
    await shot('113-insights');
    ledger.filter = TransactionFilter.income;
    await tap(key('calendar-button'));
    await tap(key('calendar-open-selected-day'));
    expect(ledger.filter, TransactionFilter.all);
    expect(ledger.selectedDay, DateUtils.dateOnly(DateTime.now()));
    expect(key('ledger-filters'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
  }, skip: directory == null);
}
