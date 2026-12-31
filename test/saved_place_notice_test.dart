import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/screens/journeys/journeys_screen.dart';
import 'package:daily_companion/screens/locations/add_location_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

/// The Trips screen's saved-place notice honours its persisted dismissal.
///
/// THE BUG: the notice gate read only the screen's local mirror field, which
/// resets on a fresh State. The persisted flag
/// (`SettingsProvider.savedPlaceNoticeDismissed`) was written on dismissal but
/// read by no widget, so the notice came back on every relaunch.
///
/// The fixture needs no geolocation mock: with an active trip whose
/// destination has no matching saved place, `LocationProvider
/// .getGeofenceAlertForJourney` already returns the "Add a place named …"
/// sentence, which is exactly the condition the screen gates on.
void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
  });

  const noticeKey = ValueKey('launch');

  /// A fresh `SettingsProvider` loaded from the mock prefs, which is what a
  /// relaunch constructs: the local State does not exist yet, the persisted
  /// flag does.
  Future<SettingsProvider?> seedSettings(WidgetTester tester, bool dismissed) {
    return tester.runAsync(() async {
      final settings = SettingsProvider();
      addTearDown(settings.dispose);
      if (dismissed) {
        SharedPreferences.setMockInitialValues({
          'saved_place_notice_dismissed': true,
        });
      }
      await settings.load();
      return settings;
    });
  }

  /// An active trip with a destination and no saved places, so the geofence
  /// alert — and therefore the notice — is on screen.
  Future<JourneyProvider?> seedActiveJourney(WidgetTester tester) {
    return tester.runAsync(() async {
      final journeys = JourneyProvider();
      addTearDown(journeys.dispose);
      await StorageService().clear();
      await journeys.initialize();
      await journeys.startJourney(
        origin: 'Kathmandu',
        destination: 'Pokhara',
        items: ['Boots'],
      );
      return journeys;
    });
  }

  /// The screen with the providers it reads, mounted under [key] so a second
  /// pump with a different key is a FRESH State — the same element tree is not
  /// reused, which is what a relaunch is.
  Widget app(SettingsProvider settings, JourneyProvider journeys, {Key? key}) =>
      MultiProvider(
        providers: [
          ChangeNotifierProvider<SettingsProvider>.value(value: settings),
          ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
          ChangeNotifierProvider(create: (_) => LocationProvider()),
          // The hero card selects pack progress without a fallback, so the tree
          // needs it even though this test never opens the Pack tab.
          ChangeNotifierProvider(create: (_) => ChecklistProvider()),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.dark(),
          home: JourneysScreen(key: key),
        ),
      );

  group('the saved-place notice honours the persisted dismissal', () {
    testWidgets('a persisted dismissal hides the notice on a fresh State', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final settings = (await seedSettings(tester, true))!;
      expect(
        settings.savedPlaceNoticeDismissed,
        isTrue,
        reason: 'fixture must reproduce the relaunch state: flag loaded true',
      );
      final journeys = (await seedActiveJourney(tester))!;

      // A fresh State — this is the moment the old gate resurrected the
      // notice, because its local mirror restarted at false.
      await tester.pumpWidget(app(settings, journeys, key: noticeKey));
      await tester.pump();

      expect(
        find.byTooltip('Dismiss'),
        findsNothing,
        reason:
            'the persisted flag is true, so a relaunch must not bring the '
            'notice back',
      );
      expect(
        find.textContaining('Save Pokhara for arrival alerts'),
        findsNothing,
      );
    });

    testWidgets('an undismissed session still shows the notice', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final settings = (await seedSettings(tester, false))!;
      final journeys = (await seedActiveJourney(tester))!;

      await tester.pumpWidget(app(settings, journeys, key: noticeKey));
      await tester.pump();

      expect(find.byTooltip('Dismiss'), findsOneWidget);
      expect(
        find.textContaining('Save Pokhara for arrival alerts'),
        findsOneWidget,
      );
    });

    testWidgets('the save action and dismiss button share one row', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final settings = (await seedSettings(tester, false))!;
      final journeys = (await seedActiveJourney(tester))!;

      await tester.pumpWidget(app(settings, journeys, key: noticeKey));
      await tester.pump();

      final hint = tester.getRect(
        find.textContaining('Save Pokhara for arrival alerts'),
      );
      final close = tester.getRect(find.byTooltip('Dismiss'));
      final add = tester.getRect(
        find.byKey(const ValueKey('add-destination-place')),
      );

      expect(close.center.dy, closeTo(add.center.dy, 0.5));
      expect(close.left, greaterThanOrEqualTo(add.right));
      expect(add.contains(hint.center), isTrue);
      expect(add.height, greaterThanOrEqualTo(48));
    });

    testWidgets('the one-row hint holds at 360dp and 1.3x text', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phoneSmall);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final settings = (await seedSettings(tester, false))!;
      final journeys = (await seedActiveJourney(tester))!;

      await tester.pumpWidget(app(settings, journeys, key: noticeKey));
      await tester.pump();

      expect(
        find.textContaining('Save Pokhara for arrival alerts'),
        findsOneWidget,
      );
      expect(find.text('Save Pokhara for arrival alerts'), findsOneWidget);
      expect(find.byTooltip('Dismiss'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a second mount under the same provider stays hidden', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final settings = (await seedSettings(tester, true))!;
      final journeys = (await seedActiveJourney(tester))!;

      await tester.pumpWidget(
        app(settings, journeys, key: const ValueKey('first')),
      );
      await tester.pumpWidget(
        app(settings, journeys, key: const ValueKey('second-launch')),
      );
      await tester.pump();

      // A different key rebuilt the screen from scratch: new State, same
      // provider. The persisted flag — not the mirror — is what keeps the
      // notice down.
      expect(find.byTooltip('Dismiss'), findsNothing);
    });
  });

  group('dismissing the notice', () {
    testWidgets('hides it and records the dismissal in the provider', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final settings = (await seedSettings(tester, false))!;
      final journeys = (await seedActiveJourney(tester))!;

      await tester.pumpWidget(app(settings, journeys, key: noticeKey));
      await tester.pump();
      expect(find.byTooltip('Dismiss'), findsOneWidget);

      await tester.tap(find.byTooltip('Dismiss'));
      await tester.pump();

      expect(
        find.byTooltip('Dismiss'),
        findsNothing,
        reason: 'the notice must hide on the tap, not after the write lands',
      );
      expect(
        settings.savedPlaceNoticeDismissed,
        isTrue,
        reason: 'dismissal must reach the provider so it can persist',
      );

      // The provider wrote it through, so a later launch reads true.
      final stored = await tester.runAsync(
        () => SharedPreferences.getInstance().then(
          (prefs) => prefs.getBool('saved_place_notice_dismissed'),
        ),
      );
      expect(stored, isTrue);
    });

    testWidgets('the hint\u2019s Add action opens the place form', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final settings = (await seedSettings(tester, false))!;
      final journeys = (await seedActiveJourney(tester))!;

      await tester.pumpWidget(app(settings, journeys, key: noticeKey));
      await tester.pump();

      final add = find.byKey(const ValueKey('add-destination-place'));
      expect(add, findsOneWidget);
      expect(find.text('Save Pokhara for arrival alerts'), findsOneWidget);

      expect(add.hitTestable(), findsOneWidget);
      await tester.tap(add);
      await tester.pumpAndSettle();

      // The one action the hint carries is the real Add place route — the
      // hint is advice, not a dead end.
      expect(find.byType(AddLocationScreen), findsOneWidget);
      expect(find.widgetWithText(TextFormField, 'Pokhara'), findsOneWidget);
    });
  });
}
