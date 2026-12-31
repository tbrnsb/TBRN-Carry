import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/journey_track_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/journeys/journey_detail_screen.dart';
import 'package:daily_companion/screens/journeys/journey_summary_sheet.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/screens/journeys/route_sketch.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/tutorial/practice_mode.dart';
import 'package:daily_companion/widgets/app_button.dart';

import 'visual_smoke_test.dart' show initTestStorage;

const _overflow = ValueKey('journey-overflow');
const _image = ValueKey('journey-summary-image');

Finder _imageText(String text) =>
    find.descendant(of: find.byKey(_image), matching: find.text(text));

void main() {
  setUpAll(initTestStorage);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  testWidgets('journey overflow previews only selected summary fields', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final start = DateTime(2025, 8, 10, 8);
    final end = start.add(const Duration(hours: 2, minutes: 15));
    final journey = Journey(
      customTitle: 'Private weekend',
      origin: 'Home address',
      destination: 'Private destination',
      notes: 'Private journey note',
      startTime: start,
      endTime: end,
      completed: true,
      participants: [TripParticipant.create(name: 'Private person')],
    );
    final recordedJourney = journey.copyWith(
      stops: [
        journey.stops.first.copyWith(arrivedAt: start),
        JourneyStop(
          journeyId: journey.id,
          role: JourneyStopRole.waypoint,
          name: 'Private fuel stop',
          departedAt: start.add(const Duration(minutes: 28)),
          order: 1,
          arrivedAt: start.add(const Duration(minutes: 15)),
        ),
        JourneyStop(
          journeyId: journey.id,
          role: JourneyStopRole.waypoint,
          name: 'Reached Private destination',
          order: 2,
          arrivedAt: end,
        ),
        journey.stops.last.copyWith(order: 3, arrivedAt: end),
      ],
    );
    final track = JourneyTrack(
      journeyId: journey.id,
      points: [
        TrackPoint(latitude: 0, longitude: 0, at: start),
        TrackPoint(
          latitude: 0.001,
          longitude: 0,
          at: start.add(const Duration(minutes: 5)),
        ),
        TrackPoint(latitude: 0.04, longitude: 0, at: end),
      ],
      gaps: [
        TrackGap(fromAt: start.add(const Duration(minutes: 6)), toAt: end),
      ],
      updatedAt: end,
    );
    const packId = 'summary-pack';
    final pack = Checklist(
      id: packId,
      name: 'Private pack name',
      description: '',
      journeyId: journey.id,
      items: [
        ChecklistItem(
          id: 'clothes',
          checklistId: packId,
          name: 'Private group name',
          isGroup: true,
        ),
        ChecklistItem(
          checklistId: packId,
          name: 'Private packed item',
          parentId: 'clothes',
          isChecked: true,
        ),
        ChecklistItem(checklistId: packId, name: 'Private unpacked item'),
      ],
    );

    final journeys = JourneyProvider();
    final transactions = TransactionProvider();
    final locations = LocationProvider();
    final settings = SettingsProvider();
    final tracks = JourneyTrackProvider();
    final checklists = ChecklistProvider();
    addTearDown(journeys.dispose);
    addTearDown(transactions.dispose);
    addTearDown(locations.dispose);
    addTearDown(settings.dispose);
    addTearDown(tracks.dispose);
    addTearDown(checklists.dispose);

    await tester.runAsync(() async {
      final storage = StorageService();
      await storage.addJourney(recordedJourney);
      await storage.saveJourneyTrack(track);
      await storage.addChecklist(pack);
      for (final item in pack.items) {
        await storage.addChecklistItem(item);
      }
      await Future.wait([
        journeys.loadJourneys(),
        transactions.initialize(),
        locations.initialize(),
        settings.load(),
        tracks.load(),
        checklists.initialize(),
      ]);
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: journeys),
          ChangeNotifierProvider.value(value: transactions),
          ChangeNotifierProvider.value(value: locations),
          ChangeNotifierProvider.value(value: settings),
          ChangeNotifierProvider.value(value: tracks),
          ChangeNotifierProvider.value(value: checklists),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: JourneyDetailScreen(journey: recordedJourney),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Rename'), findsNothing);
    final edit = find.byKey(const ValueKey('journey-rename'));
    final title = find.byKey(const ValueKey('journey-header-title'));
    expect(tester.getCenter(edit).dx, greaterThan(tester.getCenter(title).dx));
    await tester.tap(edit);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('edit-journey-title')), findsOneWidget);
    Navigator.of(
      tester.element(find.byKey(const ValueKey('edit-journey-title'))),
    ).pop();
    await tester.pumpAndSettle();
    final replay = tester.getCenter(find.text('Replay journey'));
    final compare = tester.getCenter(find.text('Compare paths'));
    final share = tester.getCenter(find.text('Share journey'));
    expect(compare.dy, closeTo(replay.dy, 1));
    expect(share.dy, closeTo(replay.dy, 1));
    expect(compare.dx, greaterThan(replay.dx));
    expect(share.dx, greaterThan(compare.dx));

    // Return from the private replay before opening the share preview.
    expect(find.text('Compare paths'), findsOneWidget);
    await tester.ensureVisible(find.text('Replay journey'));
    await tester.tap(find.text('Replay journey'));
    await tester.pumpAndSettle();
    expect(find.text('Journey replay'), findsOneWidget);
    expect(find.byTooltip('Play'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    Future<void> openPreview() async {
      await tester.tap(find.byKey(_overflow));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Share summary'));
      await tester.pumpAndSettle();
    }

    await openPreview();
    expect(_imageText('Journey summary'), findsOneWidget);
    expect(_imageText('Completed'), findsOneWidget);
    expect(_imageText('2h 15m'), findsOneWidget);
    expect(_imageText('Recorded distance'), findsOneWidget);
    expect(_imageText('111 m'), findsOneWidget);
    expect(_imageText('Stops visited'), findsOneWidget);
    expect(_imageText('2'), findsOneWidget);
    expect(_imageText('1 of 2'), findsOneWidget);
    for (final privateText in [
      'Private weekend',
      'Home address',
      'Private destination',
      'Private journey note',
      'Private person',
      'Private fuel stop',
      'Private pack name',
      'Private packed item',
    ]) {
      expect(_imageText(privateText), findsNothing);
    }

    for (final mode in ['Road', 'Trace', 'Icon', 'Photo']) {
      expect(find.text(mode), findsOneWidget);
    }
    final road = find.byKey(const ValueKey('summary-route-sketch'));
    expect(road, findsNothing);
    final full = find.text('Show full route');
    await tester.ensureVisible(full);
    await tester.tap(full);
    await tester.pumpAndSettle();
    RouteSketch drawing() =>
        tester.widget<CustomPaint>(road).painter! as RouteSketch;
    expect(drawing().pins, isEmpty);
    final places = find.text('Show stop names');
    await tester.ensureVisible(places);
    await tester.tap(places);
    await tester.pumpAndSettle();
    expect(drawing().pins.keys, [1]);
    expect(_imageText('Private fuel stop'), findsOneWidget);
    expect(_imageText('Stayed 13 min'), findsOneWidget);
    final book = find.text('Journey book');
    await tester.ensureVisible(book);
    await tester.tap(book);
    await tester.pumpAndSettle();
    expect(_imageText('Journey book'), findsOneWidget);
    expect(drawing().pins.keys, [1]);
    expect(_imageText('Stayed 13 min'), findsOneWidget);
    final hide = find.byTooltip('Hide this stop').first;
    await tester.ensureVisible(hide);
    await tester.tap(hide);
    await tester.pumpAndSettle();
    expect(drawing().pins, isEmpty);
    expect(_imageText('Home address'), findsNothing);
    expect(_imageText('Private fuel stop'), findsOneWidget);
    expect(_imageText('Stayed 13 min'), findsOneWidget);
    await tester.ensureVisible(places);
    await tester.tap(places);
    await tester.pumpAndSettle();
    await tester.ensureVisible(full);
    await tester.tap(full);
    await tester.pumpAndSettle();
    expect(road, findsNothing);
    await tester.ensureVisible(find.text('Include journey name'));
    final includeName = find.widgetWithText(
      SwitchListTile,
      'Include journey name',
    );
    await tester.tap(includeName);
    await tester.pumpAndSettle();
    expect(_imageText('Private weekend'), findsOneWidget);
    expect(_imageText('Private person'), findsNothing);
    expect(_imageText('Private destination'), findsNothing);

    Navigator.of(tester.element(find.byKey(_image))).pop();
    await tester.pumpAndSettle();
    await openPreview();
    expect(_imageText('Private weekend'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('practice mode previews a legacy journey and disables sharing', (
    tester,
  ) async {
    PracticeMode.active = true;
    addTearDown(() => PracticeMode.active = false);

    final journey = Journey(
      startTime: DateTime(2025, 8, 10, 8),
      plannedEndTime: DateTime(2025, 8, 10, 10),
      completed: true,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showJourneySummarySheet(context, journey: journey),
              child: const Text('Open preview'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open preview'));
    await tester.pumpAndSettle();
    expect(_imageText('Journey summary'), findsOneWidget);
    expect(_imageText('Duration'), findsNothing);
    expect(_imageText('Recorded distance'), findsNothing);
    expect(_imageText('Pack progress'), findsNothing);
    expect(find.text('Include journey name'), findsNothing);
    expect(tester.widget<AppButton>(find.byType(AppButton)).onPressed, isNull);
    expect(
      find.text('Image sharing is unavailable in practice mode.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
