import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/services/printer_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:daily_companion/models/commute.dart';
import 'package:daily_companion/screens/transactions/receipt_printer.dart';
import 'package:daily_companion/screens/journeys/route_sketch.dart';
import 'package:daily_companion/screens/overview/occasion.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('full route retains recorded turns, gaps and commute privacy', () {
    final now = DateTime(2026, 12, 26);
    Journey trip([CommuteJourney? commute]) => Journey(
      id: 'track',
      origin: 'A',
      destination: 'B',
      startTime: now,
      commute: commute,
    );
    final points = [
      for (int i = 0; i < 5; i++)
        TrackPoint(
          latitude: 27 + (i == 1 ? .001 : 0),
          longitude: 85 + .001 * i,
          at: now.add(Duration(seconds: i * 30)),
        ),
    ];
    final track = JourneyTrack(
      journeyId: 'track',
      points: points,
      updatedAt: points.last.at,
      gaps: [TrackGap(fromAt: points[2].at, toAt: points[3].at)],
    );
    final lines = summarySketch(trip(), track, null, fullRoute: true);
    expect(lines.map((l) => l.length), [3, 2]);
    expect(lines.first.first, Offset.zero);
    expect(lines.first[1].dy, lessThan(0));
    expect(lines.first.last.dy, 0);
    expect(lines.last.last.dx, greaterThan(lines.first.last.dx));
    expect(
      summarySketch(
        trip(
          const CommuteJourney(routeId: 'abc', mode: CommuteRecordingMode.full),
        ),
        track,
        null,
        fullRoute: true,
      ),
      isEmpty,
    );
    expect(
      summarySketch(
        trip(),
        JourneyTrack(journeyId: 'other', points: points, updatedAt: now),
        null,
        fullRoute: true,
      ),
      isEmpty,
    );
  });
  test('birthday wins over holiday and moving dates expire', () {
    expect(occasionFor(DateTime(2026, 11, 10)), Occasion.tihar);
    expect(occasionFor(DateTime(2028, 11, 10)), isNull);
    expect(
      occasionFor(DateTime(2026, 12, 25), events: ['Maya birthday']),
      Occasion.birthday,
    );
  });
  testWidgets(
    'receipt sound stays muted after reload and enabling it does not print',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      const channel = MethodChannel('companion/receipt');
      final messenger = tester.binding.defaultBinaryMessenger;
      var calls = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'feed');
        calls++;
        return null;
      });
      final original = PrinterAudio.enabled;
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        PrinterAudio.enabled = original;
      });
      final settings = SettingsProvider();
      await settings.load();
      await settings.setPrinterSound(false);
      PrinterAudio.enabled = true;
      final restored = SettingsProvider();
      await restored.load();
      expect(restored.printerSoundEnabled, isFalse);
      await PrinterAudio.play();
      expect(calls, 0);
      await restored.setPrinterSound(true);
      await restored.setPrinterSound(true);
      expect(calls, 0);
      await PrinterAudio.play();
      expect(calls, 1);
      settings.dispose();
      restored.dispose();
    },
  );

  testWidgets('only fresh saves feed paper and pulse the motor three times', (
    t,
  ) async {
    final recorded = ValueNotifier<int>(0);
    addTearDown(recorded.dispose);
    Future<void> open({
      bool active = true,
      bool quiet = false,
      int month = 6,
      Color? housing,
    }) async {
      await t.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: quiet),
            child: ReceiptPrinter(
              active: active,
              housing: housing,
              recorded: recorded,
              child: SizedBox(height: 130, width: 300, child: Text('$month')),
            ),
          ),
        ),
      );
      await t.pump();
    }

    Offset paper() => t
        .widget<SlideTransition>(
          find.descendant(
            of: find.byType(ReceiptPrinter),
            matching: find.byType(SlideTransition),
          ),
        )
        .position
        .value;
    Color motor() =>
        (t
                    .widget<Container>(
                      find.byKey(const ValueKey('printer-motor')),
                    )
                    .decoration!
                as BoxDecoration)
            .color!;
    await open();
    final off = motor();
    expect(paper(), Offset.zero);
    for (final housing in [Colors.brown, Colors.indigo, Colors.teal]) {
      await open(housing: housing);
      expect(paper(), Offset.zero);
      expect(motor(), Color.lerp(housing, Colors.black, .53));
    }
    await open(month: 7);
    expect(paper(), Offset.zero);
    await open(active: false);
    recorded.value++;
    await open();
    expect(paper(), Offset.zero);
    recorded.value++;
    await t.pump();
    for (var pulse = 0; pulse < 3; pulse++) {
      expect(paper().dy, lessThan(0));
      expect(motor(), const Color(0xff64f397));
      await t.pump(const Duration(milliseconds: 250));
      expect(motor(), off);
      await t.pump(const Duration(milliseconds: 86));
    }
    await t.pumpAndSettle();
    expect(paper(), Offset.zero);
    recorded.value++;
    await t.pump();
    expect(motor(), isNot(off));
    await open(active: false);
    await open();
    expect(paper(), Offset.zero);
    await open(quiet: true);
    recorded.value++;
    await t.pump();
    expect(motor(), off);
    expect(paper(), Offset.zero);
  });
}
