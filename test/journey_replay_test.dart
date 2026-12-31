import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/screens/journeys/journey_replay_screen.dart';
import 'package:daily_companion/services/journey_replay.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final start = DateTime(2026, 12, 20, 9);
  TrackPoint point(int seconds, double x) => TrackPoint(
    latitude: 20,
    longitude: 70 + x,
    at: start.add(Duration(seconds: seconds)),
  );
  final points = [
    point(0, 0),
    point(60, .01),
    point(3600, 1),
    point(3660, 1.01),
  ];
  final trip = Journey(
    id: 'trip',
    origin: 'Home',
    destination: 'Town',
    startTime: start,
    endTime: points.last.at,
    completed: true,
  );
  JourneyTrack track(
    List<TrackPoint> samples, {
    List<TrackGap> gaps = const [],
  }) => JourneyTrack(
    journeyId: 'trip',
    points: samples,
    updatedAt: points.last.at,
    gaps: gaps,
  );
  final recording = track(
    points,
    gaps: [
      TrackGap(
        fromAt: points[1].at,
        toAt: points[2].at,
        reason: 'signal unavailable',
      ),
    ],
  );
  final replay = JourneyReplay.from(trip, recording)!;

  test('the cursor holds before a gap and never counts the missing leg', () {
    expect(replay.duration, const Duration(milliseconds: 11500));
    expect(replay.at(-1).time, start);
    final hold = replay.at(.5);
    expect(hold.index, 1);
    expect(hold.fraction, 0);
    expect(hold.pause?.label, 'GPS gap');
    expect(hold.pause?.elapsed, const Duration(minutes: 59));
    expect(replay.at(.45), replay.at(.55));
    expect(replay.at(.57).index, 2);
    expect(replay.at(2).time, points.last.at);
    expect(replay.at(1).metres, closeTo(recording.distanceMeters, .001));
    expect(replay.at(1).metres, lessThan(2200));
    expect(replay.at(.25).fraction, closeTo(.575, .0001));
    expect(replay.at(.25).time, start.add(const Duration(milliseconds: 34500)));
  });

  test('confirmed stop hides wandering fixes and keeps its name', () {
    final stop = JourneyStop(
      role: JourneyStopRole.waypoint,
      name: 'Lunch',
      order: 1,
      arrivedAt: points[1].at,
      departedAt: points[2].at,
    );
    final paused = trip.copyWith(
      stops: [trip.stops.first, stop, trip.stops.last],
    );
    final original = track([
      ...points.take(2),
      point(120, 5),
      ...points.skip(2),
    ]);
    final timeline = JourneyReplay.from(paused, original)!;
    expect(timeline.at(.5).pause?.label, 'Stop · Lunch');
    expect(timeline.points, hasLength(4));
    expect(original.points, hasLength(5));
    expect(timeline.at(1).metres, closeTo(recording.distanceMeters, .001));
  });

  test('requires the right completed trip and connected movement', () {
    expect(
      JourneyReplay.from(Journey(id: 'trip', startTime: start), recording),
      isNull,
    );
    expect(
      JourneyReplay.from(Journey(id: 'other', completed: true), recording),
      isNull,
    );
    expect(JourneyReplay.from(trip, track([])), isNull);
    expect(JourneyReplay.from(trip, track([points.first])), isNull);
    expect(
      JourneyReplay.from(trip, track([points.first, point(60, 0)])),
      isNull,
    );
    expect(
      JourneyReplay.from(
        trip,
        track([points[1], points[2]], gaps: recording.gaps),
      ),
      isNull,
    );
  });

  Future<void> mount(
    WidgetTester t, {
    bool reduced = false,
    Size size = const Size(360, 640),
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = size;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: reduced,
            textScaler: TextScaler.linear(reduced ? 1.6 : 1),
          ),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  JourneyReplayScreen.open(context, trip, recording),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    expect(find.text('Journey replay'), findsOneWidget);
  }

  double position(WidgetTester t) =>
      t.widget<Slider>(find.byType(Slider)).value;
  Future<void> press(WidgetTester t, String name) async {
    await t.tap(find.byTooltip(name));
    await t.pump();
  }

  testWidgets(
    'play, pause, seek across a gap, accelerate, finish and restart',
    (t) async {
      await mount(t);
      expect(position(t), 0);
      await press(t, 'Play');
      await t.pump(const Duration(seconds: 2));
      expect(position(t), closeTo(2 / 11.5, .001));
      await press(t, 'Pause');
      final paused = position(t);
      await t.pump(const Duration(seconds: 2));
      expect(position(t), paused);
      await press(t, 'Play');
      t.widget<Slider>(find.byType(Slider)).onChanged!(.5);
      await t.pump();
      expect(find.text('GPS gap · 59 min'), findsOneWidget);
      expect(find.byTooltip('Play'), findsOneWidget);
      await press(t, 'Play');
      await t.tap(find.text('1×'));
      await t.pump();
      expect(find.text('2×'), findsOneWidget);
      await t.tap(find.text('2×'));
      await t.pump();
      expect(find.text('3×'), findsOneWidget);
      await t.pump(const Duration(seconds: 3));
      expect(position(t), 1);
      await press(t, 'Replay');
      expect(position(t), 0);
      await t.pump(const Duration(milliseconds: 500));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump();
      expect(find.byTooltip('Play'), findsOneWidget);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await press(t, 'Fit route');
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.text('Open'), findsOneWidget);
    },
  );

  for (final size in [const Size(320, 568), const Size(640, 360)]) {
    testWidgets(
      'reduced motion steps to both endpoints at 1.6x text on $size',
      (t) async {
        await mount(t, reduced: true, size: size);
        expect(find.byTooltip('Play'), findsNothing);
        for (var i = 0; i < 5; i++) {
          await press(t, 'Step forward');
        }
        expect(find.text('GPS gap · 59 min'), findsOneWidget);
        await t.pump(const Duration(seconds: 5));
        expect(position(t), .5);
        for (var i = 0; i < 5; i++) {
          await press(t, 'Step forward');
        }
        expect(position(t), 1);
        expect(
          t
              .widget<IconButton>(
                find.widgetWithIcon(IconButton, Icons.skip_next_rounded),
              )
              .onPressed,
          isNull,
        );
        await press(t, 'Step back');
        expect(position(t), .9);
        expect(t.takeException(), isNull);
      },
    );
  }
}
