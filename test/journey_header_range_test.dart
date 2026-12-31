// A2: one range string for a journey, and a completed header that states it.
//
// The Trips row and the detail header used to format the same dates in two
// places. These tests pin the model helper and the header, so a completed trip
// reads `Nov 30, 5:55 AM to 6:00 AM` with its duration where a running trip
// shows elapsed time, and a zero-length trip does not invent a second time.

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/journeys/journey_detail_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

typedef _Providers = ({
  JourneyProvider journeys,
  TransactionProvider transactions,
  ChecklistProvider checklists,
  LocationProvider places,
  SettingsProvider settings,
});

Future<_Providers> _providers(
  WidgetTester tester,
  List<Journey> journeys,
) async {
  await tester.runAsync(() async {
    await StorageService().clear();
    for (final journey in journeys) {
      await StorageService().addJourney(journey);
    }
  });

  final p = (await tester.runAsync(() async {
    final journeysP = JourneyProvider();
    final transactions = TransactionProvider();
    final checklists = ChecklistProvider();
    final places = LocationProvider();
    final settings = SettingsProvider();
    await journeysP.initialize();
    await transactions.initialize();
    await checklists.initialize();
    await places.initialize();
    await settings.load();
    return (
      journeys: journeysP,
      transactions: transactions,
      checklists: checklists,
      places: places,
      settings: settings,
    );
  }))!;

  addTearDown(p.journeys.dispose);
  addTearDown(p.transactions.dispose);
  addTearDown(p.checklists.dispose);
  addTearDown(p.places.dispose);

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<JourneyProvider>.value(value: p.journeys),
        ChangeNotifierProvider<TransactionProvider>.value(
          value: p.transactions,
        ),
        ChangeNotifierProvider<ChecklistProvider>.value(value: p.checklists),
        ChangeNotifierProvider<LocationProvider>.value(value: p.places),
        ChangeNotifierProvider<SettingsProvider>.value(value: p.settings),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.dark(),
        home: JourneyDetailScreen(journey: journeys.first),
      ),
    ),
  );
  await settleUi(tester);
  return p;
}

Future<void> settleUi(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Journey _trip({
  required String id,
  required DateTime start,
  DateTime? end,
  bool completed = false,
}) {
  return Journey(
    id: id,
    origin: 'Home',
    destination: 'College',
    startTime: start,
    endTime: end,
    completed: completed,
  );
}

String? _meta(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const ValueKey('journey-header-meta'))).data;

Text? _elapsed(WidgetTester tester) {
  final finder = find.byKey(const ValueKey('journey-header-elapsed'));
  if (finder.evaluate().isEmpty) return null;
  return tester.widget<Text>(finder);
}

/// The header's range and duration are on screen, in full, at [width] dp.
///
/// The 1.6x golden caught a completed range ellipsised to
/// `1 May, 6:44 AM to 12 M...`: the widget still held the full string, so a
/// plain `Text.data` assertion passed while the user could not read the end
/// date. This checks the RENDERED paragraph.
void expectHeaderFits(WidgetTester tester, Journey trip, double width) {
  final metaFinder = find.byKey(const ValueKey('journey-header-meta'));
  expect(metaFinder, findsOneWidget);
  expect(tester.widget<Text>(metaFinder).data, journeyRangeLabel(trip));
  final meta = tester.renderObject<RenderParagraph>(metaFinder);
  expect(
    meta.didExceedMaxLines,
    isFalse,
    reason: 'the full date range must render, not ellipsise',
  );
  expect(tester.getRect(metaFinder).right, lessThanOrEqualTo(width));

  final elapsedFinder = find.byKey(const ValueKey('journey-header-elapsed'));
  expect(elapsedFinder, findsOneWidget);
  expect(tester.widget<Text>(elapsedFinder).data, trip.durationText);
  final elapsed = tester.renderObject<RenderParagraph>(elapsedFinder);
  expect(
    elapsed.didExceedMaxLines,
    isFalse,
    reason: 'the duration must stay visible beside the range',
  );
  expect(tester.getRect(elapsedFinder).right, lessThanOrEqualTo(width));
}

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
  });

  group('a completed journey header', () {
    testWidgets('states the same-day range and its duration', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final start = DateTime(2026, 11, 30, 5, 55);
      final end = DateTime(2026, 11, 30, 6, 0);
      final trip = _trip(
        id: 'same-day',
        start: start,
        end: end,
        completed: true,
      );
      await _providers(tester, [trip]);

      expect(_meta(tester), 'Nov 30, 5:55 AM to 6:00 AM');
      // Under an hour the completed header spells the unit out. The compact
      // `5m` belongs to the running card and the widget, not this record.
      expect(_elapsed(tester)?.data, '5 min');
      expect(find.text('5 min'), findsOneWidget);
      expect(find.text('5m'), findsNothing);
      expect(find.text('Left Nov 30, 5:55 AM'), findsNothing);
    });

    testWidgets('keeps the compact style once the trip passes an hour', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final start = DateTime(2026, 11, 30, 5, 0);
      final end = DateTime(2026, 11, 30, 6, 5);
      final trip = _trip(id: 'long', start: start, end: end, completed: true);
      await _providers(tester, [trip]);

      expect(_elapsed(tester)?.data, '1h 5m');
      expect(_elapsed(tester)?.data, trip.durationText);
    });

    testWidgets('a zero-length trip states the start only, without 0m', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final start = DateTime(2026, 11, 30, 6, 9);
      final trip = _trip(id: 'zero', start: start, end: start, completed: true);
      await _providers(tester, [trip]);

      expect(_meta(tester), 'Nov 30, 6:09 AM');
      expect(_meta(tester), isNot(contains(' to ')));
      expect(_elapsed(tester), isNull);
      expect(find.text('0m'), findsNothing);
    });

    testWidgets('a cross-day trip names both days and both clocks', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final trip = _trip(
        id: 'overnight',
        start: DateTime(2026, 11, 3, 22, 0),
        end: DateTime(2026, 11, 4, 2, 15),
        completed: true,
      );
      await _providers(tester, [trip]);

      // A cross-day range keeps the times: "Nov 3 to Nov 4" could not say
      // whether the trip ended in the morning or the evening.
      expect(_meta(tester), '3 Nov, 10:00 PM to 4 Nov, 2:15 AM');
    });

    testWidgets('the full range and duration render at 1.6x on 320dp', (
      tester,
    ) async {
      usePhoneLayout(tester, const Size(320, 900));
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final trip = _trip(
        id: 'defect',
        start: DateTime(2026, 5, 1, 6, 44),
        end: DateTime(2026, 5, 12, 18, 44),
        completed: true,
      );
      await _providers(tester, [trip]);

      expectHeaderFits(tester, trip, 320);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the full range and duration render at 1.6x on 412dp', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      // The exact record the dark/light 1.6x goldens truncated.
      final trip = _trip(
        id: 'golden-defect',
        start: DateTime(2026, 5, 1, 6, 44),
        end: DateTime(2026, 5, 12, 18, 44),
        completed: true,
      );
      await _providers(tester, [trip]);

      expectHeaderFits(tester, trip, 412);
      expect(tester.takeException(), isNull);
    });
  });

  group('the running and upcoming headers keep their words', () {
    testWidgets('active says Left and shows elapsed', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final start = DateTime.now().subtract(const Duration(hours: 2));
      final trip = _trip(id: 'active', start: start);
      await _providers(tester, [trip]);

      expect(
        _meta(tester),
        'Left ${DateFormat('MMM d, h:mm a').format(start.toLocal())}',
      );
      expect(_elapsed(tester)?.data, trip.durationText);
    });

    testWidgets('upcoming says Starts and has no duration', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final start = DateTime.now().add(const Duration(days: 1));
      final trip = _trip(id: 'upcoming', start: start);
      await _providers(tester, [trip]);

      expect(
        _meta(tester),
        'Starts ${DateFormat('MMM d, h:mm a').format(start.toLocal())}',
      );
      expect(_elapsed(tester), isNull);
    });
  });
}
