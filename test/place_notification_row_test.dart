import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/locations/location_detail_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/app_switch.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

/// The place screen's "Notify when I arrive" row, as GEOMETRY rather than as
/// copy.
///
/// The row shipped as the app's one and only `SwitchListTile`, and it looked
/// wrong in a way a copy test cannot see: its label started 16 pixels to the
/// left of every other label/value row in the app, and its Switch sat on the
/// middle of a two-line block instead of on the label it switches. Both are
/// pixel facts, so they are locked here as pixel facts — measured against a
/// real settings row, and against the label's own first line.
void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  Location place({bool notificationsEnabled = true}) => Location(
    id: 'home',
    name: 'Home',
    latitude: 27.7100,
    longitude: 85.3000,
    description: 'Where I live',
    icon: 'home',
    notificationsEnabled: notificationsEnabled,
  );

  /// The place screen on its own.
  ///
  /// The place is written through STORAGE first, so the provider reads what it
  /// draws rather than a list the test filled in by hand.
  Future<LocationProvider> pumpPlace(
    WidgetTester tester,
    Location location,
  ) async {
    final locations = (await tester.runAsync(() async {
      await StorageService().addLocation(location);
      final p = LocationProvider();
      await p.initialize();
      return p;
    }))!;

    final settings = (await tester.runAsync(() async {
      final s = SettingsProvider();
      await s.load();
      return s;
    }))!;

    final transactions = (await tester.runAsync(() async {
      final p = TransactionProvider();
      await p.initialize();
      return p;
    }))!;

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<LocationProvider>.value(value: locations),
          ChangeNotifierProvider<TransactionProvider>.value(
            value: transactions,
          ),
          ChangeNotifierProvider<SettingsProvider>.value(value: settings),
          ChangeNotifierProvider(create: (_) => JourneyProvider()),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: LocationDetailScreen(location: location),
        ),
      ),
    );
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    return locations;
  }

  group('the arrival row shares the geometry of the app\'s other rows', () {
    testWidgets('its label starts at 16 and its switch ends at 396 on 412', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await pumpPlace(tester, place());

      final labelLeft = tester.getTopLeft(find.text('Notify when I arrive')).dx;
      expect(labelLeft, closeTo(AppSpacing.md, 0.01));

      final switchRight = tester.getRect(find.byType(AppSwitch)).right;
      expect(switchRight, closeTo(412 - AppSpacing.md, 0.01));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the switch is centred on its label, and the row is flat', (
      tester,
    ) async {
      usePhoneLayout(
        tester,
        Size(
          TestViewports.phoneSmall.width,
          TestViewports.phonePortrait.height,
        ),
      );
      await pumpPlace(tester, place());

      // --- GEOMETRY -------------------------------------------------------
      //
      // Measured, not eyeballed: the switch TRACK's centre line against the
      // label's centre line. "On the label" means sharing its axis, which is
      // the one thing that separates this from the fault — a switch floating
      // between a label and a caption, belonging to neither. The 48dp TAP
      // TARGET is deliberately NOT what is measured: it is taller than the
      // text, so its box top says nothing about where the switch looks.
      void expectSwitchOnLabel(String state) {
        final labelBox = tester.getRect(find.text('Notify when I arrive'));
        final trackRect = tester.getRect(find.byKey(AppSwitch.trackKey));
        final offAxis = trackRect.center.dy - labelBox.center.dy;

        expect(
          offAxis.abs(),
          lessThanOrEqualTo(1),
          reason:
              'the switch track is centred at ${trackRect.center.dy}px and '
              'the label at ${labelBox.center.dy}px, so the switch is '
              '${offAxis.abs().toStringAsFixed(1)}px off the label it '
              'switches ($state).',
        );
      }

      // --- COPY, enabled --------------------------------------------------
      expect(find.text('Notify when I arrive'), findsOneWidget);
      // FLAT: no supporting sentence in either state, and no bordered card
      // around the row. The radius is stated once in the header.
      expect(find.text('Within 50 m, while the app is running'), findsNothing);
      expect(find.text('Turned off for this place'), findsNothing);
      expect(tester.widget<AppSwitch>(find.byType(AppSwitch)).value, isTrue);
      expectSwitchOnLabel('enabled');

      // --- ACCESSIBILITY ---------------------------------------------------
      //
      // ONE announcement, label and state together — the pattern
      // [SettingsOptionRow] uses ("$label, currently $value"). A switch whose
      // semantics are only a role and a position says what state the row is in
      // without ever saying which setting that is about. Read off the row's own
      // Semantics widget, so the assertion is on what the row ASKS to be
      // announced rather than on how a reader happens to assemble it.
      Semantics arrivalSemantics() => tester.widget<Semantics>(
        find.descendant(
          of: find.byKey(const ValueKey('place-notifications-toggle')),
          matching: find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.label != null,
          ),
          matchRoot: true,
        ),
      );

      void expectAnnouncement(String state) {
        expect(
          arrivalSemantics().properties.label,
          'Notify when I arrive, currently $state',
          reason:
              'the row must announce which setting it is AND its state, as '
              'one thing, the way every other settings row does',
        );
        expect(arrivalSemantics().properties.toggled, state == 'on');
      }

      expectAnnouncement('on');

      // --- COPY, disabled -------------------------------------------------
      //
      // The tap is wrapped in `runAsync` for the same reason the other place
      // tests wrap it: the write goes to storage and the permission read
      // crosses a method channel, neither of which a fake-async pump alone
      // drives to completion.
      await tester.runAsync(() async {
        await tester.tap(
          find.byKey(const ValueKey('place-notifications-toggle')),
        );
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.text('Turned off for this place'), findsNothing);
      expect(find.textContaining('while the app is running'), findsNothing);
      expect(tester.widget<AppSwitch>(find.byType(AppSwitch)).value, isFalse);
      // No caption appeared or disappeared, so the row's height did not
      // change under the switch — it still has to sit on the label.
      expectSwitchOnLabel('disabled');
      expectAnnouncement('off');
    });

    testWidgets('the header quotes the place radius, not a fixed one', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await pumpPlace(tester, place().copyWith(radiusMeters: 120));

      expect(
        find.text('120 m radius'),
        findsOneWidget,
        reason:
            'the radius is the field the user edits, so changing it must '
            'change the header line',
      );
      expect(find.text('50 m radius'), findsNothing);
      // And the switch says nothing about it: one fact, stated once.
      expect(find.textContaining('120 m, while the app'), findsNothing);
    });
  });
}
