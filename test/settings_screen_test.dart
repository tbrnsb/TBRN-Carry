import 'package:daily_companion/models/island.dart';

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/utils/civil_calendar.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/budget_provider.dart';
import 'package:daily_companion/providers/savings_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/screens/budgets/budgets_screen.dart';
import 'package:daily_companion/screens/locations/locations_screen.dart';
import 'package:daily_companion/widgets/app_card.dart';
import 'package:daily_companion/widgets/app_gear.dart';
import 'package:daily_companion/widgets/app_switch.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/settings_screen.dart';
import 'package:daily_companion/screens/settings/nudge_voice_screen.dart';
import 'package:daily_companion/screens/theme_preview_screen.dart';
import 'package:daily_companion/services/app_haptics.dart';
import 'package:daily_companion/services/notification_service.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/design_roles.dart';
import 'package:daily_companion/widgets/settings_controls.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

Future<void> settleUi(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Lets the notification permission probe's bounded wait expire before the
/// test ends, so a pending timer cannot outlive the widget tree.
Future<void> drainNotificationProbe(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await settleUi(tester);
}

/// Scrolls the settings list until [finder] is built, then taps it.
///
/// The settings screen is a lazy ListView and the lower sections are its last
/// children, so they simply do not exist in the tree until the list is
/// scrolled down. Tapping a target that is clipped at the fold edge is
/// unreliable for the same reason.
Future<void> scrollTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    120,
    scrollable: find.byType(Scrollable).first,
    maxScrolls: 60,
  );
  await settleUi(tester);
}

Future<void> scrollToAndTap(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    120,
    scrollable: find.byType(Scrollable).first,
    maxScrolls: 60,
  );
  await settleUi(tester);
  await tester.tap(finder);
  await settleUi(tester);
}

Widget _app([Widget? home]) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => ChecklistProvider()),
      ChangeNotifierProvider(create: (_) => JourneyProvider()),
      ChangeNotifierProvider(create: (_) => LocationProvider()),
      ChangeNotifierProvider(create: (_) => TransactionProvider()),
      ChangeNotifierProvider(create: (_) => SettingsProvider()),
      // The Budgets row reads the provider to summarise what is set, and
      // BudgetsScreen needs it to open. The app provides it at the root, so a
      // harness that omits it is not a screen the app can actually show.
      ChangeNotifierProvider(create: (_) => BudgetProvider()),
      ChangeNotifierProvider(create: (_) => SavingsProvider()),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      home: home ?? const SettingsScreen(showAllSettings: true),
    ),
  );
}

void main() {
  setUpAll(() async {
    // The app's face, not Ahem. Under the test font every glyph is a full em,
    // so "Keep the home-screen figure private" measures ~429px and wraps even
    // at 1.0x, which is not a layout any phone produces.
    final font = FontLoader('Bricolage')
      ..addFont(rootBundle.load('assets/fonts/BricolageGrotesque.ttf'));
    await font.load();
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    AppHaptics.setEnabled(true);
    await StorageService().clear();
  });

  tearDown(() => AppHaptics.setEnabled(true));

  testWidgets('Receipt style switches in Appearance and survives reopening', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(360, 800));
    await tester.pumpWidget(_app(const SettingsScreen()));
    await settleUi(tester);
    await tester.tap(find.byKey(const ValueKey('settings-appearance-ticket')));
    await settleUi(tester);
    final control = find.byKey(const ValueKey('receipt-style'));
    await scrollTo(tester, control);
    for (final label in ['Classic', 'Match theme']) {
      await tester.tap(
        find.descendant(of: control, matching: find.text(label)),
      );
      await settleUi(tester);
      final prefs = SettingsProvider();
      await prefs.load();
      expect(prefs.matchReceipt, label == 'Match theme');
      prefs.dispose();
    }
    await drainNotificationProbe(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Gruvbox light receipt persists independently of app brightness and Classic',
    (tester) async {
      usePhoneLayout(tester, const Size(360, 800));
      await tester.pumpWidget(_app(const SettingsScreen()));
      await settleUi(tester);
      final settings = tester
          .element(find.byType(SettingsScreen))
          .read<SettingsProvider>();
      await settings.setPalette(AppPalette.gruvbox);
      await settleUi(tester);
      await tester.tap(
        find.byKey(const ValueKey('settings-appearance-ticket')),
      );
      await settleUi(tester);
      await scrollToAndTap(tester, find.text('Light paper'));
      final restored = SettingsProvider();
      addTearDown(restored.dispose);
      await restored.load();
      expect(restored.lightGruvboxPaper, isTrue);
      expect(restored.palette, AppPalette.gruvbox);
      expect(restored.variant, isNot(ThemeVariant.light));
      await settings.setMatchReceipt(false);
      await settleUi(tester);
      expect(find.byKey(const ValueKey('gruvbox-paper')), findsNothing);
      await drainNotificationProbe(tester);
    },
  );

  group('Settings directory', () {
    const ticketKey = ValueKey('settings-appearance-ticket');
    const themeKey = ValueKey('settings-row-theme');
    const moneyKey = ValueKey('settings-topic-money');
    const currencyKey = ValueKey('settings-row-currency');
    const allKey = ValueKey('settings-all');
    const searchKey = ValueKey('settings-search');

    testWidgets('the ticket opens Appearance and system Back returns', (
      tester,
    ) async {
      usePhoneLayout(tester, const Size(360, 800));
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(_app(const SettingsScreen()));
      await settleUi(tester);

      expect(find.byKey(ticketKey), findsOneWidget);
      expect(find.text('System · 1.0× display'), findsOneWidget);
      expect(find.text('Haptics on'), findsOneWidget);
      expect(find.byKey(themeKey), findsNothing);
      await tester.tap(find.byKey(ticketKey));
      await settleUi(tester);

      expect(find.text('Appearance'), findsOneWidget);
      expect(find.byKey(themeKey), findsOneWidget);
      expect(find.byKey(currencyKey), findsNothing);
      expect(
        ModalRoute.of(tester.element(find.byKey(themeKey)))?.settings.name,
        '/settings/appearance',
      );
      await tester.binding.handlePopRoute();
      await settleUi(tester);
      expect(find.byKey(ticketKey), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the money topic and complete index are both reachable', (
      tester,
    ) async {
      usePhoneLayout(tester, const Size(412, 915));
      await tester.pumpWidget(_app(const SettingsScreen()));
      await settleUi(tester);

      await scrollToAndTap(tester, find.byKey(moneyKey));
      expect(find.text('Money and dates'), findsOneWidget);
      expect(find.byKey(currencyKey), findsOneWidget);
      expect(find.byKey(themeKey), findsNothing);

      await tester.binding.handlePopRoute();
      await settleUi(tester);
      await tester.tap(find.byKey(allKey));
      await settleUi(tester);
      expect(find.text('All settings'), findsOneWidget);
      expect(find.text('Display scale'), findsOneWidget);
      expect(find.byTooltip('Filter by section'), findsOneWidget);
      await drainNotificationProbe(tester);
    });

    testWidgets(
      'search surfaces live controls and clear returns to the ticket',
      (tester) async {
        usePhoneLayout(tester, const Size(412, 915));
        await tester.pumpWidget(_app(const SettingsScreen()));
        await settleUi(tester);

        await tester.enterText(find.byKey(searchKey), 'haptic vibration');
        await settleUi(tester);
        final haptic = find.byKey(
          const ValueKey('settings-row-haptic-feedback'),
        );
        expect(haptic, findsOneWidget);
        expect(find.byKey(ticketKey), findsNothing);
        expect(find.text('2 matching settings'), findsOneWidget);
        expect(find.text('Vibration and volume'), findsOneWidget);
        await tester.tap(haptic);
        await settleUi(tester);
        final settings = tester.element(haptic).read<SettingsProvider>();
        expect(settings.hapticFeedbackEnabled, isFalse);

        await tester.tap(find.byKey(const ValueKey('settings-search-clear')));
        await settleUi(tester);
        expect(find.byKey(ticketKey), findsOneWidget);
        expect(find.text('Haptics off'), findsOneWidget);
      },
    );

    testWidgets('search uses the sections that contain the controls', (
      tester,
    ) async {
      usePhoneLayout(tester, const Size(412, 915));
      await tester.pumpWidget(_app(const SettingsScreen()));
      await settleUi(tester);

      final search = find.byKey(searchKey);
      final hiddenAmounts = find.byKey(
        const ValueKey('settings-row-hide-widget-amounts'),
      );
      await tester.enterText(search, 'currency');
      await settleUi(tester);
      expect(find.byKey(currencyKey), findsOneWidget);
      expect(find.text('Money and dates · Formats'), findsOneWidget);
      expect(find.text('Appearance'), findsNothing);

      await tester.enterText(search, 'privacy');
      await settleUi(tester);
      expect(hiddenAmounts, findsOneWidget);
      expect(find.text('Widgets · Privacy'), findsOneWidget);
      expect(find.byKey(currencyKey), findsNothing);

      await tester.tap(find.byKey(allKey));
      await settleUi(tester);
      await tester.tap(find.byTooltip('Filter by section'));
      await settleUi(tester);
      await tester.tap(find.widgetWithText(PopupMenuItem<String>, 'Privacy'));
      await settleUi(tester);
      expect(hiddenAmounts, findsOneWidget);
      expect(
        find.byWidgetPredicate((w) => w is Text && w.data == 'Privacy'),
        findsOneWidget,
      );
      expect(find.byKey(currencyKey), findsNothing);
      await drainNotificationProbe(tester);
    });

    testWidgets('the Widgets topic opens the gallery directly', (tester) async {
      usePhoneLayout(tester, const Size(412, 915));
      await tester.pumpWidget(_app(const SettingsScreen()));
      await settleUi(tester);

      await scrollToAndTap(
        tester,
        find.byKey(const ValueKey('settings-topic-widgets')),
      );
      expect(find.text('Widgets'), findsOneWidget);
      expect(find.byKey(const ValueKey('shelf-overview')), findsOneWidget);
      expect(find.text('Choose a preset'), findsNothing);
    });
  });

  group('the screen is organised, not a list of options', () {
    // The complaint the redesign answers: the page was as long as the
    // implementation. Four theme families with a tagline and a swatch strip
    // each, then a variant control, then three currency rows -- and nine
    // currencies as rows would have been worse. One row per setting means the
    // page stops being a list of how many options it has.
    testWidgets('every setting is ONE row, whatever it offers', (tester) async {
      usePhoneLayout(tester, const Size(412, 2600));
      await tester.pumpWidget(_app());
      await settleUi(tester);

      for (final key in [
        'settings-row-theme',
        'settings-row-brightness',
        'settings-row-number-style',
        'settings-row-currency',
      ]) {
        expect(
          find.byKey(ValueKey(key)),
          findsOneWidget,
          reason: '$key is not on the screen as a single row',
        );
      }
    });

    testWidgets(
      'the page has accessible section headings and full-size controls',
      (tester) async {
        usePhoneLayout(tester, const Size(412, 2600));
        await tester.pumpWidget(_app());
        await settleUi(tester);

        final roles = DesignRoles.of(tester.element(find.text('Alerts')));

        // No cards anywhere: the page is one column of rows.
        expect(find.byType(Card), findsNothing);
        expect(find.byType(AppCard), findsNothing);

        final header = find.text('Alerts');
        expect(
          find.ancestor(
            of: header,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Semantics && widget.properties.header == true,
            ),
          ),
          findsOneWidget,
        );

        // 52dp rows, 56 with a subtitle.
        expect(
          tester
              .getSize(find.byKey(const ValueKey('settings-row-theme')))
              .height,
          greaterThanOrEqualTo(52),
        );
        expect(
          tester
              .getSize(find.byKey(const ValueKey('settings-data-toggle')))
              .height,
          greaterThanOrEqualTo(56),
        );

        expect(find.byType(Divider), findsAtLeastNWidgets(3));

        final value = tester.widget<Text>(find.text('7 presets'));
        expect(value.style?.color, roles.sub);

        // Switches are the toggles; chevrons are only on rows that open more.
        expect(find.byType(AppSwitch), findsAtLeastNWidgets(4));
        await drainNotificationProbe(tester);
      },
    );

    testWidgets('the Number format value survives 360 logical pixels', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phoneSmall);
      await tester.pumpWidget(_app());
      await settleUi(tester);

      const rowKey = ValueKey('settings-row-number-style');
      await tester.scrollUntilVisible(
        find.byKey(rowKey),
        120,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 60,
      );
      await settleUi(tester);

      // The default is now Auto, and the row still states the shape in one
      // word rather than an example that a 360dp phone would cut off.
      expect(find.text('Auto'), findsOneWidget);
      expect(
        find.ancestor(of: find.text('Auto'), matching: find.byType(FittedBox)),
        findsOneWidget,
        reason: 'the value scales to fit rather than ellipsising',
      );

      // Still one flat tappable row: it opens the choice sheet as before.
      await tester.tap(find.byKey(rowKey));
      await settleUi(tester);
      expect(find.text('Commas, dot decimal'), findsOneWidget);
    });

    testWidgets('a dropdown opens a sheet listing the choices', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await tester.pumpWidget(_app());
      await settleUi(tester);

      await scrollToAndTap(
        tester,
        find.byKey(const ValueKey('settings-row-currency')),
      );

      // Nine currencies, all reachable, and none of them a row on the page.
      for (final currency in Currency.values) {
        expect(
          find.textContaining(currency.title),
          findsWidgets,
          reason: '${currency.title} is not offered',
        );
      }
      expect(find.text('2,350.00'), findsNothing);
    });

    testWidgets('choosing a currency asks what happens to history', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await tester.pumpWidget(_app());
      await settleUi(tester);

      await scrollToAndTap(
        tester,
        find.byKey(const ValueKey('settings-row-currency')),
      );
      // Tapped by its visible text rather than by the row's composed key, so the
      // test does not break when a label gains a space or a currency is added.
      await tester.tap(find.text('₹  Indian Rupee'));
      await settleUi(tester);

      expect(find.text('Change currency to Indian Rupee?'), findsOneWidget);
      expect(find.text('Only new entries'), findsOneWidget);
      expect(find.text('Relabel existing entries'), findsOneWidget);

      // The safe choice is the filled primary; relabelling rewrites history
      // and stays a text action.
      expect(
        tester.widget(find.byKey(const ValueKey('settings-currency-only-new'))),
        isA<FilledButton>(),
      );
      expect(
        tester.widget(
          find.byKey(const ValueKey('settings-currency-change-all')),
        ),
        isA<TextButton>(),
      );

      await tester.tap(find.text('Only new entries'));
      await settleUi(tester);

      // The row now reports the choice, which is the whole point of the row: you
      // can see what is selected without opening the sheet again. The row shows
      // the SHORT mark -- the full name lives in the sheet, and a row that
      // spelled out "₹ Indian Rupee" would be a paragraph.
      expect(find.text('₹'), findsOneWidget);
    });

    testWidgets('choosing the currency already in force does nothing', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await tester.pumpWidget(_app());
      await settleUi(tester);

      await scrollToAndTap(
        tester,
        find.byKey(const ValueKey('settings-row-currency')),
      );
      await tester.tap(find.text('Rs.  Nepalese Rupee'));
      await settleUi(tester);

      expect(find.textContaining('Change currency to'), findsNothing);
    });

    testWidgets('a dark-only family does not offer Light', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await tester.pumpWidget(_app());
      await settleUi(tester);

      await scrollToAndTap(
        tester,
        find.byKey(const ValueKey('settings-row-theme')),
      );
      await tester.tap(find.byKey(const ValueKey('settings-option-Gruvbox')));
      await settleUi(tester);

      await scrollToAndTap(
        tester,
        find.byKey(const ValueKey('settings-row-brightness')),
      );

      // ABSENT, not disabled. A "Light" a dark-only family cannot honour is a
      // promise the app cannot keep, and being snapped back to dark is worse
      // than never offering it.
      expect(find.text('Light'), findsNothing);
      expect(find.text('Dark'), findsWidgets);
    });
  });

  group('settings navigation and selectors', () {
    testWidgets('categories and budgets are rows, not dropdowns', (
      tester,
    ) async {
      usePhoneLayout(tester, const Size(412, 2600));
      await tester.pumpWidget(_app());
      await settleUi(tester);

      // A chevron and a sheet are different promises: a chevron says "there is
      // more here", a dropdown says "pick one of these". Widgets, Nudge voice,
      // App icon, Categories, budgets, the manual and the always-present
      // Archived entry, reviews, offline roads and commute privacy open screens.
      // Festival dates opens the update controls, including a manual check.
      expect(find.byIcon(Icons.chevron_right_rounded), findsNWidgets(12));
      expect(
        find.widgetWithText(SettingsNavRow, 'Festival dates'),
        findsOneWidget,
      );
      // The four existing selectors plus display and budget calendars.
      expect(find.byIcon(Icons.expand_more_rounded), findsNWidgets(6));
      for (final label in ['Display calendar', 'Budget calendar']) {
        final row = find.widgetWithText(
          SettingsOptionRow<CivilCalendar>,
          label,
        );
        expect(
          find.descendant(
            of: row,
            matching: find.byIcon(Icons.expand_more_rounded),
          ),
          findsOneWidget,
        );
      }
    });

    testWidgets('Money and dates opens the festival update controls', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phoneSmall);
      await tester.pumpWidget(_app(const SettingsScreen()));
      await settleUi(tester);
      final money = find.byKey(const ValueKey('settings-topic-money'));
      await scrollTo(tester, money);
      await tester.tap(money);
      await settleUi(tester);
      final dates = find.text('Festival dates');
      await scrollTo(tester, dates);
      await tester.tap(dates);
      await settleUi(tester);
      expect(find.text('Automatic updates'), findsOneWidget);
      expect(find.text('Check now'), findsOneWidget);
      await drainNotificationProbe(tester);
    });

    testWidgets(
      'BS display leaves budgets alone until a future switch is confirmed',
      (tester) async {
        final oldDisplay = CivilCalendar.display;
        final oldBudget = BudgetCalendar.current;
        addTearDown(() {
          CivilCalendar.display = oldDisplay;
          BudgetCalendar.current = oldBudget;
        });
        CivilCalendar.display = CivilCalendar.ad;
        BudgetCalendar.current = BudgetCalendar();
        usePhoneLayout(tester, TestViewports.phoneSmall);
        tester.platformDispatcher.textScaleFactorTestValue = 1.6;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpWidget(_app());
        await settleUi(tester);

        Future<void> chooseBS(String label) async {
          await scrollToAndTap(tester, find.text(label));
          await tester.tap(
            find.byKey(const ValueKey('settings-option-Bikram Sambat BS')),
          );
          await settleUi(tester);
        }

        await chooseBS('Display calendar');
        expect(CivilCalendar.display, CivilCalendar.bs);
        expect(BudgetCalendar.current.changes, isEmpty);
        await chooseBS('Budget calendar');
        expect(find.text('Switch budget months?'), findsOneWidget);
        expect(find.textContaining('The current budget ends'), findsOneWidget);
        expect(BudgetCalendar.current.changes, isEmpty);
        await tester.tap(find.text('Back'));
        await settleUi(tester);
        expect(BudgetCalendar.current.changes, isEmpty);
        await chooseBS('Budget calendar');
        await tester.tap(find.text('Confirm'));
        await settleUi(tester);
        final now = DateTime.now();
        expect(BudgetCalendar.current.at(now), CivilCalendar.ad);
        expect(
          BudgetCalendar.current.changes.keys.single,
          DateTime(now.year, now.month + 1),
        );
        expect(BudgetCalendar.current.changes.values.single, CivilCalendar.bs);
        await drainNotificationProbe(tester);
      },
    );

    testWidgets('categories opens its own screen with a way back', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await tester.pumpWidget(_app());
      await settleUi(tester);

      await scrollToAndTap(
        tester,
        find.byKey(const ValueKey('settings-nav-Categories')),
      );

      expect(find.text('Categories'), findsWidgets);
      expect(find.byType(BackButton), findsOneWidget);
    });

    testWidgets('the categories row prints a short count, never truncated', (
      tester,
    ) async {
      usePhoneLayout(tester, const Size(412, 2600));
      await tester.pumpWidget(_app());
      await settleUi(tester);

      // With no custom categories the value is the built-in total alone; a
      // zero count is a number that repeats the row it sits under. "15 built
      // in" was the string that ellipsised on a 360dp phone.
      expect(find.textContaining('yours'), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('settings-nav-Categories')),
          matching: find.text('15'),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('built in'), findsNothing);
      expect(find.textContaining('custom'), findsNothing);
    });

    testWidgets('custom categories are counted as yours', (tester) async {
      usePhoneLayout(tester, const Size(360, 2600));
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.runAsync(() async {
        await StorageService().addCustomCategory(
          const CustomCategory(name: 'Coffee', kind: CategoryKind.expense),
        );
        await StorageService().addCustomCategory(
          const CustomCategory(name: 'Tea', kind: CategoryKind.expense),
        );
      });
      await tester.pumpWidget(_app());
      await settleUi(tester);

      expect(
        find.descendant(
          of: find.byKey(const ValueKey('settings-nav-Categories')),
          matching: find.text('2 yours'),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('built in'), findsNothing);
      expect(find.textContaining('custom'), findsNothing);
    });

    testWidgets('budgets opens the budgets screen', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await tester.pumpWidget(_app());
      await settleUi(tester);

      await scrollToAndTap(
        tester,
        find.byKey(const ValueKey('settings-nav-Budgets')),
      );

      expect(find.byType(BudgetsScreen), findsOneWidget);
    });
  });

  group('the gear is not offered on the screen it opens', () {
    testWidgets('the gear is gone inside Settings', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      // PUSHED, the way the app reaches it. Asked from the route rather than a
      // flag, so the answer is a property of WHERE the screen is and not
      // something a screen has to remember to set -- and so it is still true for
      // a screen opened from Settings.
      await tester.pumpWidget(_app(const LocationsScreen()));
      await settleUi(tester);
      expect(
        AppGearButton.isSettingsOpen(
          tester.element(find.byType(LocationsScreen)),
        ),
        isFalse,
        reason: 'the gear must be there on an ordinary screen',
      );

      // NOT awaited: `open` resolves when the pushed route is POPPED, so
      // awaiting it here would wait forever.
      unawaited(
        AppGearButton.open(tester.element(find.byType(LocationsScreen))),
      );
      await settleUi(tester);

      expect(
        AppGearButton.isSettingsOpen(tester.element(find.text('Settings'))),
        isTrue,
      );
    });
  });

  group('the destructive actions live in a menu', () {
    // A full-width button each put "Remove all data" on screen at the same
    // weight and size as "Export this month as CSV", and the destructive one is
    // the one a thumb reaches for by accident.
    testWidgets('they are not on the page at all', (tester) async {
      usePhoneLayout(tester, const Size(412, 2600));
      await tester.pumpWidget(_app());
      await settleUi(tester);

      expect(find.text('Remove all data'), findsNothing);
      expect(find.text('Export this month as CSV'), findsNothing);
      // The whole Data module is behind ONE row: expand it and the menu is
      // there.
      await tester.ensureVisible(
        find.byKey(const ValueKey('settings-data-toggle')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('settings-data-toggle')));
      await settleUi(tester);
      expect(find.byKey(const ValueKey('settings-data-menu')), findsOneWidget);
    });

    testWidgets('backup is visible and the menu keeps CSV and the wipe', (
      tester,
    ) async {
      usePhoneLayout(tester, const Size(412, 2600));
      await tester.pumpWidget(_app());
      await settleUi(tester);

      await tester.ensureVisible(
        find.byKey(const ValueKey('settings-data-toggle')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('settings-data-toggle')));
      await settleUi(tester);
      // Backup and restore are the two things people come here for, so they
      // are on the page; the destructive action stays behind the menu.
      expect(find.byKey(const ValueKey('settings-backup-all')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('settings-restore-backup')),
        findsOneWidget,
      );
      expect(find.text('Back up all data'), findsOneWidget);
      expect(find.text('Restore from backup'), findsOneWidget);

      await scrollToAndTap(
        tester,
        find.byKey(const ValueKey('settings-data-menu')),
      );

      expect(find.text('Export this month as CSV'), findsOneWidget);
      expect(find.text('Import transactions from CSV'), findsOneWidget);
      expect(find.text('Remove all records'), findsOneWidget);
    });
  });

  group('large settings text', () {
    testWidgets('feedback caption wraps at 1.6x without shrinking', (
      tester,
    ) async {
      usePhoneLayout(tester, const Size(320, 3400));
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(_app());
      await settleUi(tester);

      final caption = find.text(
        'Light vibration on taps, selections and saves',
      );
      final paragraph = tester.renderObject<RenderParagraph>(caption);
      expect(paragraph.didExceedMaxLines, isFalse);
      expect(tester.getSize(caption).height, greaterThan(1.6 * 13 * 1.75));
      expect(
        find.ancestor(of: caption, matching: find.byType(FittedBox)),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
      await drainNotificationProbe(tester);
    });

    testWidgets('1.3x text wraps the long alerts and widget labels whole', (
      tester,
    ) async {
      // At 1.3x the alerts label clipped to "Notification permissi..." and the
      // widget switch's caption to "Keep the home-screen figure pri...". Both
      // may now use a second line; the strings render in full and the rows
      // stay large enough to tap.
      usePhoneLayout(tester, const Size(360, 3400));
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(_app());
      await settleUi(tester);

      for (final label in ['Notification permission']) {
        final finder = find.text(label);
        expect(finder, findsOneWidget, reason: 'no "$label" row');
        final paragraph = tester.renderObject<RenderParagraph>(finder);
        expect(
          paragraph.didExceedMaxLines,
          isFalse,
          reason: '"$label" must render in full at 1.3x, not ellipsize',
        );
      }

      expect(
        tester
            .getSize(find.byKey(const ValueKey('settings-row-notifications')))
            .height,
        greaterThanOrEqualTo(48),
        reason: 'the wrapped alerts row is still a full-size tap target',
      );
      expect(tester.takeException(), isNull);
    });
  });
  // The row that answers the question the rest of the app never asked: CAN the
  // phone show an alert at all? Everything else here — the per-place toggle,
  // the trip reminders — is silently void while that permission is off, and
  // until this row existed no screen said so.
  group('the alerts row reports what the phone will actually do', () {
    const channel = MethodChannel('dexterous.com/flutter/local_notifications');
    final calls = <MethodCall>[];

    /// What `areNotificationsEnabled` will say.
    var enabled = true;

    /// Whether it never says anything at all — a platform channel that has
    /// stalled, which is how the row used to sit on "Checking…" forever.
    var hang = false;

    /// What the permission prompt will answer.
    var grantOnRequest = true;

    setUpAll(() {
      // The plugin resolves its implementation from the target platform, and
      // nothing registers a plugin in a test: the Android implementation has
      // to be installed by hand.
      FlutterLocalNotificationsPlatform.instance =
          AndroidFlutterLocalNotificationsPlugin();
    });

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      NotificationService.resetForTesting();
      calls.clear();
      enabled = true;
      hang = false;
      grantOnRequest = true;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            switch (call.method) {
              case 'areNotificationsEnabled':
                if (hang) {
                  // Never answered: the row's read is now waiting on a
                  // platform that is not going to reply.
                  return Completer<dynamic>().future;
                }
                return enabled;
              case 'requestNotificationsPermission':
                // Answering the prompt is what changes the state the row
                // then reads back, so the grant has to move the switch.
                enabled = grantOnRequest;
                return grantOnRequest;
              default:
                return null;
            }
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    /// Runs [body] as if it were running on Android.
    ///
    /// The plugin resolves its implementation from the target platform and
    /// this machine reports linux — a platform with nothing to ask — so the
    /// override has to be on while the row is built and tapped. It must be
    /// OFF again before the test body ends: flutter_test checks every
    /// foundation debug variable before `tearDown` runs, and a leftover
    /// override fails the test as "changed by the test".
    Future<void> onAndroid(Future<void> Function() body) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        await body();
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    }

    testWidgets('the directory reports permission and refreshes on return', (
      tester,
    ) {
      return onAndroid(() async {
        usePhoneLayout(tester, const Size(412, 915));
        enabled = false;
        await tester.pumpWidget(_app(const SettingsScreen()));
        await settleUi(tester);

        final alerts = find.byKey(const ValueKey('settings-topic-alerts'));
        expect(find.text('Notifications off · reminders'), findsOneWidget);
        await scrollToAndTap(tester, alerts);
        expect(find.text('Notification permission'), findsOneWidget);
        expect(find.text('Off'), findsOneWidget);

        enabled = true;
        await tester.binding.handlePopRoute();
        await settleUi(tester);
        expect(find.text('Notifications on · reminders'), findsOneWidget);
        await drainNotificationProbe(tester);
      });
    });

    testWidgets('it says On when the phone will show alerts', (tester) {
      return onAndroid(() async {
        usePhoneLayout(tester, const Size(412, 2600));
        await tester.pumpWidget(_app());
        await settleUi(tester);

        final row = find.byKey(const ValueKey('settings-row-notifications'));
        expect(row, findsOneWidget);
        expect(find.text('On'), findsOneWidget);
        expect(find.text('Off'), findsNothing);
      });
    });

    testWidgets('it says Off, and the tap asks for the permission', (tester) {
      return onAndroid(() async {
        usePhoneLayout(tester, const Size(412, 2600));
        enabled = false;
        await tester.pumpWidget(_app());
        await settleUi(tester);

        expect(find.text('Off'), findsOneWidget);
        expect(find.text('Allow notifications'), findsOneWidget);
        expect(find.text('Trip and arrival alerts'), findsNothing);

        await tester.tap(
          find.byKey(const ValueKey('settings-row-notifications')),
        );
        await settleUi(tester);

        expect(
          calls.map((c) => c.method),
          contains('requestNotificationsPermission'),
          reason:
              'a permission that was never asked for must be asked for on the '
              'tap that offers to enable it',
        );
        // The prompt was granted, and the row reports the new state rather
        // than sitting on the one it read at startup.
        expect(find.text('On'), findsOneWidget);
      });
    });

    testWidgets('once the prompt has been answered, a tap goes to Settings', (
      tester,
    ) {
      return onAndroid(() async {
        usePhoneLayout(tester, const Size(412, 2600));
        // Android answers the prompt at most once, so a second attempt is a
        // dialog nobody sees — the only route left is system Settings. The
        // geolocator settings intent has no plugin behind it in a test, which
        // is fine: what this asserts is that the tap does NOT ask again and
        // does not blow up on the way.
        SharedPreferences.setMockInitialValues({
          'notification_permission_asked': true,
        });
        NotificationService.resetForTesting();
        enabled = false;
        await tester.pumpWidget(_app());
        await settleUi(tester);

        expect(find.text('Off'), findsOneWidget);
        expect(find.text('Open phone settings'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('settings-row-notifications')),
        );
        await settleUi(tester);

        expect(
          calls.where((c) => c.method == 'requestNotificationsPermission'),
          isEmpty,
          reason: 'the prompt has been used up; asking again is a no-op',
        );
        expect(tester.takeException(), isNull);

        // The intent never comes back here, and the tap path is bounded for
        // the same reason the read is: a Settings call that never returns
        // would leave `_busy` set and this row un-tappable for the rest of the
        // screen's life. Wait out the deadline and it is live again.
        await tester.pump(const Duration(seconds: 5));
        await settleUi(tester);
        expect(
          tester
              .widget<InkWell>(
                find.byKey(const ValueKey('settings-row-notifications')),
              )
              .onTap,
          isNotNull,
          reason: 'the row recovers its tap once the bounded wait is over',
        );
      });
    });

    testWidgets('a phone that never answers is reported as unknown, never '
        'as Off — and a second tap re-reads it', (tester) {
      return onAndroid(() async {
        usePhoneLayout(tester, const Size(412, 2600));
        // THE FAULT. `_bounded` mapped a timeout AND a thrown channel to
        // `false`, `_refresh` stored that into `_enabled`, and nothing read
        // the phone again: a slow plugin at startup painted "Off" in the
        // error colour with "Tap to turn them on" on a phone whose
        // notifications ARE on, permanently. A read that gave up has not read
        // anything — it may not claim "Off", it must say so honestly, and it
        // has to hand the user the retry the old row never offered.
        hang = true;
        await tester.pumpWidget(_app());
        await settleUi(tester);

        // Honest while it waits — the read really is still outstanding.
        expect(find.text('Checking\u2026'), findsOneWidget);

        // And bounded: app-time is advanced in slices until the row settles,
        // and it is given a few seconds' worth of clock and no more.
        for (
          var i = 0;
          i < 20 && find.text('Checking\u2026').evaluate().isNotEmpty;
          i++
        ) {
          await tester.pump(const Duration(milliseconds: 500));
        }

        expect(
          find.text('Checking\u2026'),
          findsNothing,
          reason:
              'a hung read must resolve; "Checking…" is a moment, not a place '
              'the row can sit',
        );
        expect(
          find.text('Off'),
          findsNothing,
          reason:
              'nothing was read, so nothing here may report the permission as '
              'missing — that is the defect: an unknown reported as Off, in '
              'the error colour, forever',
        );
        expect(find.text('On'), findsNothing);
        expect(
          find.text('Unknown'),
          findsOneWidget,
          reason: 'a read that gave up has to say what it does not know',
        );
        // And it is not painted as Off either. The error colour is what this
        // row uses for "this is what is costing you your alerts", and nothing
        // was read, so there is no such claim to make.
        final scheme = Theme.of(tester.element(find.text('Unknown')))
            .colorScheme;
        expect(
          tester.widget<Text>(find.text('Unknown')).style?.color,
          scheme.onSurfaceVariant,
          reason: 'an unknown is not an error the user caused',
        );
        expect(find.text('Check again'), findsOneWidget);
        // The retry: the phone answers this time.
        hang = false;
        await tester.tap(
          find.byKey(const ValueKey('settings-row-notifications')),
        );
        await settleUi(tester);

        expect(
          find.text('On'),
          findsOneWidget,
          reason: 'the second tap re-reads the phone instead of guessing',
        );
        expect(
          calls.where((c) => c.method == 'requestNotificationsPermission'),
          isEmpty,
          reason:
              're-reading is not asking: the retry must never spend the '
              'one-shot permission prompt on a row that only wanted to check',
        );
        expect(tester.takeException(), isNull);
      });
    });
  });

  testWidgets('the page holds at 320dp and 1.6x text', (tester) async {
    // J8's consistency pass: the settings page is a scrollable column of cards
    // and rows, and the narrow phone at a large system font is where a row's
    // trailing value or a group heading runs out of room.
    usePhoneLayout(tester, const Size(320, 900));
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(_app());
    await settleUi(tester);
    // The notifications row starts a four-second permission probe. Let it
    // finish, or the test ends with a pending timer and fails for a reason that
    // has nothing to do with layout.
    await tester.pump(const Duration(seconds: 5));
    await settleUi(tester);

    // The shared section header is sentence case now, with no tracked caps.
    expect(find.text('Alerts'), findsOneWidget);
    expect(find.text('ALERTS'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the groups are flat, ordered and sentence-case', (tester) async {
    usePhoneLayout(tester, const Size(412, 3200));
    await tester.pumpWidget(_app());
    await settleUi(tester);

    const headers = [
      'Display',
      'Feedback',
      'Alerts',
      'Appearance',
      'Widgets',
      'Privacy',
      'Formats',
      'Calendars',
      'Spending',
      'Journeys',
      'Data and backup',
      'Help',
    ];
    final tops = <double>[];
    for (final header in headers) {
      final finder = find.text(header);
      expect(
        finder,
        findsWidgets,
        reason: 'the "$header" group is missing or is not sentence case',
      );
      tops.add(tester.getTopLeft(finder.first).dy);
    }
    for (var i = 1; i < tops.length; i++) {
      expect(
        tops[i],
        greaterThan(tops[i - 1]),
        reason: '${headers[i]} must follow ${headers[i - 1]}',
      );
    }
    await drainNotificationProbe(tester);
  });

  group('haptic feedback setting', () {
    testWidgets('Feedback follows Display and its switch defaults ON', (
      tester,
    ) async {
      usePhoneLayout(tester, const Size(412, 2600));
      await tester.pumpWidget(_app());
      await settleUi(tester);

      expect(find.text('Feedback'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Feedback')).dy,
        greaterThan(tester.getTopLeft(find.text('Display')).dy),
      );
      expect(
        tester.getTopLeft(find.text('Feedback')).dy,
        lessThan(tester.getTopLeft(find.text('Alerts')).dy),
      );

      const rowKey = ValueKey('settings-row-haptic-feedback');
      final row = find.byKey(rowKey);
      expect(row, findsOneWidget);
      expect(
        find.descendant(of: row, matching: find.text('Haptic feedback')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: row,
          matching: find.text('Light vibration on taps, selections and saves'),
        ),
        findsOneWidget,
      );
      final toggle = find.descendant(of: row, matching: find.byType(AppSwitch));
      expect(tester.widget<AppSwitch>(toggle).value, isTrue);
      await drainNotificationProbe(tester);
    });

    testWidgets(
      'toggling persists the choice and silences or confirms haptics',
      (tester) async {
        final vibrates = <MethodCall>[];
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          if (call.method == 'HapticFeedback.vibrate') vibrates.add(call);
          return null;
        });
        addTearDown(() {
          messenger.setMockMethodCallHandler(SystemChannels.platform, null);
          AppHaptics.setEnabled(true);
        });

        usePhoneLayout(tester, const Size(412, 3200));
        await tester.pumpWidget(_app());
        await settleUi(tester);

        final settings = Provider.of<SettingsProvider>(
          tester.element(find.byType(SettingsScreen)),
          listen: false,
        );
        expect(settings.hapticFeedbackEnabled, isTrue);
        expect(AppHaptics.enabled, isTrue);

        const rowKey = ValueKey('settings-row-haptic-feedback');
        final row = find.byKey(rowKey);
        final toggle = find.descendant(
          of: row,
          matching: find.byType(AppSwitch),
        );

        // OFF: the switch's own toggle buzz is the last one felt; the flag and
        // the persisted value both go false and nothing fires after.
        await tester.tap(toggle);
        await settleUi(tester);
        expect(settings.hapticFeedbackEnabled, isFalse);
        expect(AppHaptics.enabled, isFalse);
        expect(tester.widget<AppSwitch>(toggle).value, isFalse);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool('haptic_feedback'), isFalse);
        expect(vibrates.map((call) => call.arguments), [
          'HapticFeedbackType.selectionClick',
        ]);

        // The next control is silent while the setting is off.
        vibrates.clear();
        final otherSwitch = find.descendant(
          of: find.byKey(const ValueKey('settings-row-hide-widget-amounts')),
          matching: find.byType(AppSwitch),
        );
        await scrollTo(tester, otherSwitch);
        await tester.tap(otherSwitch);
        await settleUi(tester);
        expect(vibrates, isEmpty);

        // ON: enabling confirms itself with one light tap, after the flag is
        // back on and persisted.
        await scrollTo(tester, toggle);
        await tester.tap(toggle);
        await settleUi(tester);
        expect(settings.hapticFeedbackEnabled, isTrue);
        expect(AppHaptics.enabled, isTrue);
        expect(tester.widget<AppSwitch>(toggle).value, isTrue);
        expect(prefs.getBool('haptic_feedback'), isTrue);
        expect(vibrates.map((call) => call.arguments), [
          'HapticFeedbackType.lightImpact',
        ]);
        await drainNotificationProbe(tester);
      },
    );

    testWidgets('searching vibration finds the Feedback row', (tester) async {
      usePhoneLayout(tester, const Size(412, 2600));
      await tester.pumpWidget(_app());
      await settleUi(tester);

      final search = find.byKey(const ValueKey('settings-search'));
      await tester.enterText(search, 'vibration');
      await settleUi(tester);

      expect(
        find.byKey(const ValueKey('settings-row-haptic-feedback')),
        findsOneWidget,
      );
      expect(find.text('Feedback'), findsOneWidget);
      expect(find.text('Alerts'), findsNothing);
      await drainNotificationProbe(tester);
    });
  });

  testWidgets('the display scale row persists the slider and shows it', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 1200));
    await tester.pumpWidget(_app());
    await settleUi(tester);

    // The group leads the page and the row states its current value.
    expect(find.text('Display'), findsOneWidget);
    expect(find.text('Display scale'), findsOneWidget);
    expect(find.text('Applies to every screen'), findsOneWidget);
    expect(find.text('1.0×'), findsOneWidget);

    final slider = find.byKey(const ValueKey('settings-display-scale-slider'));
    expect(slider, findsOneWidget);
    final control = tester.widget<Slider>(slider);
    expect(control.min, 0.5);
    expect(control.max, 1.5);
    expect(control.divisions, 4);

    // All five zoom stops are labelled.
    final stops = find.byKey(const ValueKey('settings-display-scale-stops'));
    expect(stops, findsOneWidget);
    for (final stop in ['0.5×', '0.75×', '1×', '1.25×', '1.5×']) {
      expect(
        find.descendant(of: stops, matching: find.text(stop)),
        findsOneWidget,
        reason: 'the $stop stop label is missing',
      );
    }

    // The thumb starts at 1.0 (the centre). A long drag right clamps to 1.5.
    await tester.drag(slider, const Offset(400, 0));
    await settleUi(tester);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble('display_scale'), 1.5);
    // 1.5× now reads twice: the row's current value and the 1.5× stop label.
    expect(find.text('1.5×'), findsNWidgets(2));
    expect(find.text('1.0×'), findsNothing);
    await drainNotificationProbe(tester);
  });

  testWidgets('the display scale stops fit on a 360dp phone', (tester) async {
    usePhoneLayout(tester, const Size(360, 1200));
    await tester.pumpWidget(_app());
    await settleUi(tester);

    final stops = find.byKey(const ValueKey('settings-display-scale-stops'));
    expect(stops, findsOneWidget);
    Rect? previous;
    for (final stop in ['0.5×', '0.75×', '1×', '1.25×', '1.5×']) {
      final label = find.descendant(of: stops, matching: find.text(stop));
      expect(label, findsOneWidget, reason: 'the $stop stop is missing');
      final rect = tester.getRect(label);
      if (previous != null) {
        expect(
          rect.left,
          greaterThan(previous.right),
          reason: 'the stops must not run into each other',
        );
      }
      previous = rect;
    }
    expect(previous!.right, lessThanOrEqualTo(tester.getRect(stops).right));
    expect(tester.takeException(), isNull);
    await drainNotificationProbe(tester);
  });

  testWidgets('navigation rows carry no "Open" value', (tester) async {
    usePhoneLayout(tester, const Size(412, 3200));
    await tester.pumpWidget(_app());
    await settleUi(tester);

    // The chevron is the promise; a literal "Open" beside it is noise.
    expect(find.text('Open'), findsNothing);
    expect(find.text('Open map'), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-row-help')), findsOneWidget);
    await drainNotificationProbe(tester);
  });

  testWidgets('Theme leads with the default palette, and the sheet shows '
      'colour swatches', (tester) async {
    usePhoneLayout(tester, const Size(412, 3200));
    await tester.pumpWidget(_app());
    await settleUi(tester);

    // Fresh installs show the default palette's own name.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('settings-row-theme')),
        matching: find.text(AppTheme.defaultPalette.label),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('settings-row-theme')),
        matching: find.text('Default'),
      ),
      findsNothing,
      reason: 'the tag belongs beside the family in the sheet, not the value',
    );

    await tester.tap(find.byKey(const ValueKey('settings-row-theme')));
    await settleUi(tester);

    final defaultOption = find.byKey(
      ValueKey('settings-option-${AppTheme.defaultPalette.label}'),
    );
    final fieldbook = find.byKey(const ValueKey('settings-option-Fieldbook'));
    expect(defaultOption, findsOneWidget);
    expect(fieldbook, findsOneWidget);
    expect(
      tester.getTopLeft(defaultOption).dy,
      lessThan(tester.getTopLeft(fieldbook).dy),
    );
    expect(
      find.descendant(
        of: defaultOption,
        matching: find.byKey(const ValueKey('settings-badge-Default')),
      ),
      findsOneWidget,
    );
    expect(find.text(AppTheme.defaultPalette.description), findsOneWidget);
    expect(
      find.byKey(ValueKey('settings-swatch-${AppTheme.defaultPalette.name}')),
      findsOneWidget,
    );
    // Every family still has a live strip, not just the default.
    expect(
      find.byKey(const ValueKey('settings-swatch-gruvbox')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('settings-option-Gruvbox')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('settings-option-Dot')), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-swatch-dot')), findsOneWidget);
    // Solitude still has its own swatch.
    expect(
      find.byKey(const ValueKey('settings-option-Solitude')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('settings-swatch-solitude')),
      findsOneWidget,
    );
    await drainNotificationProbe(tester);
  });

  testWidgets('Preview opens over the theme sheet without applying', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 3200));
    await tester.pumpWidget(_app());
    await settleUi(tester);

    await tester.tap(find.byKey(const ValueKey('settings-row-theme')));
    await settleUi(tester);

    final previewCatppuccin = find.byKey(
      const ValueKey('settings-option-preview-Catppuccin'),
    );
    expect(previewCatppuccin, findsOneWidget);
    expect(tester.getSize(previewCatppuccin), isA<Size>());
    expect(tester.getSize(previewCatppuccin).height, greaterThanOrEqualTo(48));

    await tester.tap(previewCatppuccin);
    await settleUi(tester);

    expect(find.byType(ThemePreviewScreen), findsOneWidget);
    // The sheet is still under the preview, not dismissed by the tap. It is
    // offstage behind the opaque route, so the finder has to look there.
    expect(
      find.byKey(
        const ValueKey('settings-option-Solitude'),
        skipOffstage: false,
      ),
      findsOneWidget,
    );
    final settings = Provider.of<SettingsProvider>(
      tester.element(find.byType(ThemePreviewScreen)),
      listen: false,
    );
    expect(settings.palette, AppTheme.defaultPalette);

    await tester.tap(find.byKey(const ValueKey('theme-preview-back')));
    await settleUi(tester);

    expect(find.byType(ThemePreviewScreen), findsNothing);
    expect(
      find.byKey(const ValueKey('settings-option-Solitude')),
      findsOneWidget,
      reason: 'Back leaves the sheet open',
    );
    await drainNotificationProbe(tester);
  });

  testWidgets('every Preview button ends on one right edge, selected too', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 3200));
    await tester.pumpWidget(_app());
    await settleUi(tester);

    // Make Fieldbook the row in force: its check used to push that row's
    // Preview button left of the others, breaking the column at the one
    // option that has a check.
    await tester.tap(find.byKey(const ValueKey('settings-row-theme')));
    await settleUi(tester);
    await tester.tap(find.byKey(const ValueKey('settings-option-Fieldbook')));
    await settleUi(tester);

    await tester.tap(find.byKey(const ValueKey('settings-row-theme')));
    await settleUi(tester);

    final settings = Provider.of<SettingsProvider>(
      tester.element(find.byType(SettingsScreen)),
      listen: false,
    );
    expect(settings.palette, AppPalette.fieldbook);

    final previews = [
      for (final title in [
        'Solitude',
        'Catppuccin',
        'Gruvbox',
        'Dot',
        'Fieldbook',
      ])
        find.byKey(ValueKey('settings-option-preview-$title')),
    ];
    for (final preview in previews) {
      expect(preview, findsOneWidget);
    }

    final edges = [
      for (final preview in previews) tester.getRect(preview).right,
    ];
    final spread =
        edges.reduce((a, b) => a > b ? a : b) -
        edges.reduce((a, b) => a < b ? a : b);
    expect(
      spread,
      lessThanOrEqualTo(0.5),
      reason:
          'Preview buttons must share one right edge at 412dp; '
          'edges were $edges',
    );
    await drainNotificationProbe(tester);
  });

  testWidgets('Use this theme applies and dismisses the sheet', (tester) async {
    usePhoneLayout(tester, const Size(412, 3200));
    await tester.pumpWidget(_app());
    await settleUi(tester);

    await tester.tap(find.byKey(const ValueKey('settings-row-theme')));
    await settleUi(tester);
    await tester.tap(
      find.byKey(const ValueKey('settings-option-preview-Catppuccin')),
    );
    await settleUi(tester);

    await tester.tap(find.byKey(const ValueKey('theme-preview-use')));
    await settleUi(tester);

    expect(find.byType(ThemePreviewScreen), findsNothing);
    expect(
      find.byKey(
        const ValueKey('settings-option-Solitude'),
        skipOffstage: false,
      ),
      findsNothing,
      reason: 'Use this theme closes the sheet as well as the preview',
    );
    final settings = Provider.of<SettingsProvider>(
      tester.element(find.byType(SettingsScreen)),
      listen: false,
    );
    expect(settings.palette, AppPalette.catppuccin);
    await drainNotificationProbe(tester);
  });

  testWidgets(
    'imported theme is selectable again after switching to a built-in palette',
    (t) async {
      usePhoneLayout(t, const Size(412, 3200));
      await t.pumpWidget(_app());
      await settleUi(t);
      final key = find.byKey(const ValueKey('settings-row-theme'));
      final settings = t.element(key).read<SettingsProvider>();
      await settings.customTheme(
        DesignFile.parse(
          '{"version":1,"name":"Epic grade","light":"#006688","dark":"#CCAA88"}',
        ),
      );
      await settleUi(t);
      expect(
        find.descendant(of: key, matching: find.text('Epic grade')),
        findsOneWidget,
      );
      await settings.setPalette(AppPalette.solitude);
      await settleUi(t);
      await t.tap(key);
      await settleUi(t);
      await t.tap(find.text('Epic grade'));
      await settleUi(t);
      expect(settings.themeName, 'Epic grade');
      await drainNotificationProbe(t);
    },
  );

  testWidgets('the 40dp theme swatch uses one solid accent', (tester) async {
    usePhoneLayout(tester, const Size(412, 3200));
    await tester.pumpWidget(_app());
    await settleUi(tester);

    await tester.tap(find.byKey(const ValueKey('settings-row-theme')));
    await settleUi(tester);

    final finder = find.byKey(const ValueKey('settings-swatch-solitude'));
    expect(finder, findsOneWidget);
    // Same 40dp control as every other chosen thing, not a collapsed child.
    expect(tester.getSize(finder), const Size(40, 40));

    final swatch = tester.widget<Container>(finder);
    final decoration = swatch.decoration! as BoxDecoration;
    expect(decoration.borderRadius, AppRadii.controlRadius);
    expect(decoration.border, isNotNull);

    expect(decoration.gradient, isNull);
    expect(decoration.color, AppPalettes.darkFor(AppPalette.solitude).primary);

    await drainNotificationProbe(tester);
  });

  testWidgets('Data is collapsed until its row is tapped', (tester) async {
    usePhoneLayout(tester, const Size(412, 3200));
    await tester.pumpWidget(_app());
    await settleUi(tester);

    expect(find.byKey(const ValueKey('settings-data-toggle')), findsOneWidget);
    // The long per-box counts are gone; the menu is not built while collapsed.
    expect(find.byKey(const ValueKey('settings-data-menu')), findsNothing);
    expect(find.text('Checklist items'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('settings-data-toggle')));
    await settleUi(tester);
    expect(find.byKey(const ValueKey('settings-data-menu')), findsOneWidget);
    await drainNotificationProbe(tester);
  });

  testWidgets('holds at 360dp and 1.3x text', (tester) async {
    usePhoneLayout(tester, TestViewports.phoneSmall);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(_app());
    await settleUi(tester);
    // Let the bounded notification probe finish before the test ends.
    await tester.pump(const Duration(seconds: 5));
    await settleUi(tester);

    expect(find.text('Alerts'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('search', () {
    testWidgets('finds rows by label and value, hides the rest, clears back', (
      tester,
    ) async {
      usePhoneLayout(tester, const Size(412, 2600));
      await tester.pumpWidget(_app());
      await settleUi(tester);

      final search = find.byKey(const ValueKey('settings-search'));
      expect(search, findsOneWidget);

      // A label search keeps the matching row and its section, and drops the
      // rest of the page.
      await tester.enterText(search, 'Currency');
      await settleUi(tester);
      expect(
        find.byKey(const ValueKey('settings-row-currency')),
        findsOneWidget,
      );
      expect(find.text('Formats'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('settings-row-number-style')),
        findsNothing,
      );
      expect(find.text('Alerts'), findsNothing);

      // Value search: "number format" is the row's own label too, but the
      // point is that a query is matched against everything the row says.
      await tester.enterText(search, 'format auto');
      await settleUi(tester);
      expect(
        find.byKey(const ValueKey('settings-row-number-style')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('settings-row-currency')), findsNothing);

      // A value, not only a label: the number style's current value.
      await tester.enterText(search, 'Auto');
      await settleUi(tester);
      expect(
        find.byKey(const ValueKey('settings-row-number-style')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('settings-row-brightness')),
        findsNothing,
      );

      // Nothing matches: the page says so quietly instead of going blank.
      await tester.enterText(search, 'xylophone');
      await settleUi(tester);
      expect(find.text('No settings found'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('settings-search-empty')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('settings-search-clear')));
      await settleUi(tester);
      expect(find.byKey(const ValueKey('settings-search-empty')), findsNothing);
      expect(find.text('Alerts'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('settings-row-currency')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('settings-row-number-style')),
        findsOneWidget,
      );

      await drainNotificationProbe(tester);
    });

    testWidgets('the section filter shows only the chosen section', (
      tester,
    ) async {
      usePhoneLayout(tester, const Size(412, 2600));
      await tester.pumpWidget(_app());
      await settleUi(tester);

      await tester.tap(find.byTooltip('Filter by section'));
      await settleUi(tester);
      await tester.tap(find.widgetWithText(PopupMenuItem<String>, 'Display'));
      await settleUi(tester);

      expect(find.text('Display scale'), findsOneWidget);
      expect(find.text('Display calendar'), findsNothing);
      expect(find.text('1 matching setting'), findsOneWidget);

      await tester.tap(find.byTooltip('Clear search'));
      await settleUi(tester);
      expect(find.text('Display calendar'), findsOneWidget);
      await drainNotificationProbe(tester);
    });

    testWidgets('results cross-fade and keep the search field', (tester) async {
      usePhoneLayout(tester, const Size(412, 2600));
      await tester.pumpWidget(_app());
      await settleUi(tester);

      // The results area is a switcher, so a query change settles rather than
      // snapping from one list to another.
      expect(find.byType(AnimatedSwitcher), findsOneWidget);

      final search = find.byKey(const ValueKey('settings-search'));
      await tester.enterText(search, 'xylophone');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));

      // Halfway through the 180ms fade both the outgoing list and the incoming
      // empty state are in the tree, and the field itself never left it.
      expect(find.byKey(const ValueKey('settings-search')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('settings-search-empty')),
        findsOneWidget,
      );
      expect(find.text('Alerts'), findsOneWidget);
      expect(find.byType(FadeTransition), findsWidgets);

      await settleUi(tester);
      expect(find.text('Alerts'), findsNothing);
      expect(find.byKey(const ValueKey('settings-search')), findsOneWidget);
      expect(tester.widget<TextField>(search).controller?.text, 'xylophone');

      await drainNotificationProbe(tester);
    });

    testWidgets('a switch keeps its value through a search and back', (
      tester,
    ) async {
      usePhoneLayout(tester, const Size(412, 2600));
      await tester.pumpWidget(_app());
      await settleUi(tester);

      const rowKey = ValueKey('settings-row-hide-widget-amounts');
      final toggle = find.descendant(
        of: find.byKey(rowKey),
        matching: find.byType(AppSwitch),
      );
      expect(tester.widget<AppSwitch>(toggle).value, isFalse);
      await tester.tap(toggle);
      await settleUi(tester);
      expect(tester.widget<AppSwitch>(toggle).value, isTrue);

      final search = find.byKey(const ValueKey('settings-search'));
      await tester.enterText(search, 'Currency');
      await settleUi(tester);
      expect(find.text('Hide widget amounts'), findsNothing);

      await tester.enterText(search, '');
      await settleUi(tester);
      expect(find.text('Hide widget amounts'), findsOneWidget);
      expect(
        tester
            .widget<AppSwitch>(
              find.descendant(
                of: find.byKey(rowKey),
                matching: find.byType(AppSwitch),
              ),
            )
            .value,
        isTrue,
      );

      await drainNotificationProbe(tester);
    });

    testWidgets('nudge voice is a direct row and opens its setting', (
      tester,
    ) async {
      usePhoneLayout(tester, const Size(412, 2600));
      await tester.pumpWidget(_app());
      await settleUi(tester);

      final search = find.byKey(const ValueKey('settings-search'));
      await tester.enterText(search, 'nudge voice');
      await settleUi(tester);

      expect(
        find.byKey(const ValueKey('settings-row-widgets')),
        findsNothing,
        reason: 'searching a voice should not keep the Widgets row',
      );
      final row = find.byKey(const ValueKey('settings-row-nudge-voice'));
      expect(row, findsOneWidget);
      expect(find.text('Nudge voice'), findsOneWidget);
      expect(
        find.descendant(of: row, matching: find.text('Sassy')),
        findsOneWidget,
        reason: 'the row states the current voice',
      );
      expect(find.text('No settings found'), findsNothing);

      await tester.tap(row);
      await settleUi(tester);
      expect(find.byType(NudgeVoiceScreen), findsOneWidget);
      expect(find.text('Nudge voice'), findsWidgets);

      await drainNotificationProbe(tester);
    });
  });

  testWidgets('the Archived row is always visible and opens the archive', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 3200));
    await tester.pumpWidget(_app());
    await settleUi(tester);

    // Nothing is archived, and the entry is still there, stating None.
    final entry = find.byKey(const ValueKey('settings-archived-entry'));
    await scrollTo(tester, entry);
    expect(entry, findsOneWidget);
    expect(find.text('Archived'), findsOneWidget);
    expect(
      find.descendant(of: entry, matching: find.text('None')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: entry,
        matching: find.text('Hidden from totals, restorable'),
      ),
      findsOneWidget,
      reason: 'the always-visible archive entry needs to say why to open it',
    );

    await tester.tap(entry);
    await settleUi(tester);
    expect(find.text('Archived'), findsWidgets);

    await drainNotificationProbe(tester);
  });

  testWidgets('an archived place alone states its count and opens it', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 3200));
    await tester.runAsync(
      () => StorageService().addLocation(
        Location(
          id: 'archived-place',
          name: 'Ostervale',
          latitude: 27.7,
          longitude: 85.3,
          description: 'By the river',
          archivedAt: DateTime(2026, 12, 1),
        ),
      ),
    );

    await tester.pumpWidget(_app());
    await settleUi(tester);

    final entry = find.byKey(const ValueKey('settings-archived-entry'));
    await scrollTo(tester, entry);
    expect(entry, findsOneWidget);
    expect(find.text('Archived'), findsOneWidget);
    expect(
      find.descendant(of: entry, matching: find.text('1 item')),
      findsOneWidget,
    );

    await tester.tap(entry);
    await settleUi(tester);
    expect(find.text('Archived'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('archive-tab-places')));
    await settleUi(tester);
    expect(find.text('Ostervale'), findsWidgets);

    await drainNotificationProbe(tester);
  });
}
