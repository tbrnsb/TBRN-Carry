import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/journeys/add_journey_screen.dart';
import 'package:daily_companion/screens/journeys/journeys_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

Future<void> settleUi(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// A provider whose reminder timer is cancelled when the test ends.
///
/// [JourneyProvider.initialize] starts a one-minute periodic timer, and a
/// widget test fails on a timer still pending after the tree is disposed.
Future<JourneyProvider> _provider(WidgetTester tester) async {
  final provider = JourneyProvider();
  addTearDown(provider.dispose);
  // Awaited: runAsync is reentrant-hostile, so leaving this in flight would
  // make the test's own runAsync call fail.
  await tester.runAsync(() => provider.initialize());
  return provider;
}

Widget _app(JourneyProvider journeys) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
      ChangeNotifierProvider(create: (_) => LocationProvider()),
      ChangeNotifierProvider(create: (_) => ChecklistProvider()),
      ChangeNotifierProvider(create: (_) => TransactionProvider()),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      home: const JourneysScreen(),
    ),
  );
}

/// Taps something whose handler writes to Hive.
///
/// The write must start in the real async zone: a Hive write begun in a widget
/// test's fake-async zone never completes and holds the box lock (see
/// shared_trip_ui_test.dart). The editor therefore saves through this helper.
Future<void> tapWriting(WidgetTester tester, Finder finder) async {
  await tester.runAsync(() async {
    await tester.tap(finder);
    await Future<void>.delayed(const Duration(milliseconds: 600));
  });
  await settleUi(tester);
}

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  group('the journey screen fits a small phone', () {
    testWidgets('the empty list and its FAB do not overflow at 360dp', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phoneSmall);
      final journeys = await _provider(tester);

      await tester.pumpWidget(_app(journeys));
      await settleUi(tester);

      expect(find.byKey(const ValueKey('journeys-add')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('an empty journey tab explains itself', () {
    testWidgets('the recent-journeys empty state names the next action', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phoneSmall);
      final journeys = await _provider(tester);

      await tester.pumpWidget(_app(journeys));
      await settleUi(tester);

      expect(find.text('No journeys yet'), findsOneWidget);
      // The way in is the same circular add the Transactions tab uses.
      expect(find.byKey(const ValueKey('journeys-add')), findsOneWidget);
      // And the card itself draws the first route and offers the plan action.
      expect(find.byKey(const ValueKey('journey-empty')), findsOneWidget);
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Anywhere'), findsOneWidget);
      expect(find.byKey(const ValueKey('plan-trip')), findsOneWidget);
      expect(find.text('Plan a trip'), findsOneWidget);
    });
  });

  group('the simple form does not ask what you are taking', () {
    testWidgets('packing is no longer one of the New journey questions', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final journeys = await _provider(tester);

      await tester.pumpWidget(_app(journeys));
      await settleUi(tester);
      await tapWriting(tester, find.byKey(const ValueKey('journeys-add')));

      expect(find.byType(AddJourneyScreen), findsOneWidget);
      expect(find.text('What are you taking?'), findsNothing);
      expect(find.byKey(const ValueKey('journey-item-entry')), findsNothing);
      expect(find.text('Solo trip'), findsNothing);

      // The one place packing is offered on this form is the pack link.
      await tester.tap(find.byKey(const ValueKey('more-options-toggle')));
      await settleUi(tester);
      expect(find.byKey(const ValueKey('link-pack-action')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('items on an existing journey still persist', () {
    test('the items are persisted with the journey', () async {
      // Deliberately not a widget test. Tapping "Start journey" writes to Hive
      // from inside the fake-async zone of a testWidgets body, and that write
      // never completes — it holds the box lock and the test hangs. So the save
      // is exercised through the provider, which is the layer that owns the
      // write.
      await StorageService().clear();
      final journeys = JourneyProvider();
      await journeys.initialize();

      await journeys.startJourney(
        origin: 'Kathmandu',
        destination: 'Pokhara',
        items: ['Boots', 'Tent'],
      );

      final reloaded = JourneyProvider();
      await reloaded.initialize();

      expect(reloaded.journeys.single.destination, 'Pokhara');
      expect(reloaded.journeys.single.items, ['Boots', 'Tent']);

      // The periodic reminder timer would otherwise outlive the test.
      journeys.dispose();
      reloaded.dispose();
    });
  });
}
