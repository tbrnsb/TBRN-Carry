import 'package:clock/clock.dart';
import 'package:daily_companion/models/daily_check_in.dart';
import 'package:daily_companion/screens/overview/daily_check_in_screen.dart';
import 'package:daily_companion/services/daily_check_in_store.dart';
import 'package:daily_companion/tutorial/practice_mode.dart';
import 'package:daily_companion/utils/civil_calendar.dart';
import 'package:daily_companion/widgets/edition.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final today = DateTime(2026, 12, 22);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PracticeMode.active = false;
  });
  tearDown(() => PracticeMode.active = false);

  test('uses unique civil days, allows today to finish, and retains best', () {
    final newYear = DateTime(2027);
    final days = [
      for (final offset in [-3, -2, -1, -1, 2])
        DailyCheckIn.dayNumber(shiftDay(newYear, offset)),
    ];
    final onNewYear = DailyCheckIn(days, newYear);
    expect(onNewYear.checkedInToday, isFalse);
    expect(onNewYear.currentStreak, 3);
    expect(onNewYear.totalDays, 3);
    expect(onNewYear.earnedMilestone, 3);
    expect(onNewYear.nextMilestone, 7);

    final afterGap = DailyCheckIn(days, shiftDay(newYear, 2));
    expect(afterGap.currentStreak, 1);
    expect(afterGap.bestStreak, 3);
    expect(afterGap.shareSummary, (totalDays: 4, bestStreak: 3, milestone: 3));
  });

  test(
    'check-in is idempotent and practice leaves real history alone',
    () async {
      final prefs = await SharedPreferences.getInstance();
      final first = DailyCheckInStore(prefs);
      final second = DailyCheckInStore(prefs);
      expect(await Future.wait([first.checkIn(today), second.checkIn(today)]), [
        true,
        false,
      ]);
      expect(second.read(today).checkedInToday, isTrue);
      expect(prefs.getStringList(DailyCheckInStore.preferenceKey), [
        '${DailyCheckIn.dayNumber(today)}',
      ]);

      final tomorrow = shiftDay(today, 1);
      PracticeMode.active = true;
      expect(await second.checkIn(tomorrow), isFalse);
      expect(second.read(tomorrow).totalDays, 0);
      PracticeMode.active = false;
      expect(second.read(tomorrow).totalDays, 1);

      await prefs.remove(DailyCheckInStore.preferenceKey);
      expect(second.read(today).totalDays, 0);
    },
  );

  test('future and malformed stored days do not inflate progress', () async {
    final prefs = await SharedPreferences.getInstance();
    final current = DailyCheckIn.dayNumber(today);
    await prefs.setStringList(DailyCheckInStore.preferenceKey, [
      '$current',
      '${current + 1}',
      'not a day',
      '9000000000000000',
    ]);
    final progress = DailyCheckInStore(prefs).read(today);
    expect(progress.totalDays, 1);
    expect(progress.currentStreak, 1);
    expect(progress.earnedMilestone, isNull);
  });

  testWidgets('a new check-in offers day one without awarding it early', (
    tester,
  ) async {
    final now = ValueNotifier(today);
    addTearDown(now.dispose);
    final store = DailyCheckInStore(await SharedPreferences.getInstance());
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 720);
    addTearDown(tester.view.reset);
    await withClock(Clock.fixed(today), () async {
      await tester.pumpWidget(
        MaterialApp(
          home: DailyCheckInScreen(store: store, day: now),
        ),
      );
      expect(find.text('Start your streak'), findsOneWidget);
      expect(store.read(today).currentStreak, 0);
      expect(find.text('0'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('check-in-today')));
      await tester.pumpAndSettle();
      expect(store.read(today).currentStreak, 1);
      expect(find.text('Checked in today'), findsOneWidget);
      expect(find.text('Start your streak'), findsNothing);
    });
  });

  for (final reducedMotion in [false, true]) {
    testWidgets('earns a real milestone and previews aggregates '
        '(reduced motion: $reducedMotion)', (tester) async {
      final now = ValueNotifier(today);
      addTearDown(now.dispose);
      final prefs = await SharedPreferences.getInstance();
      final store = DailyCheckInStore(prefs);
      await store.checkIn(shiftDay(today, -2));
      await store.checkIn(shiftDay(today, -1));

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      await withClock(Clock.fixed(today), () async {
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                disableAnimations: reducedMotion,
                textScaler: const TextScaler.linear(1.6),
              ),
              child: child!,
            ),
            home: DailyCheckInScreen(store: store, day: now),
          ),
        );
        expect(
          isDaypass ? find.text('2') : find.textContaining('Current streak 2'),
          findsOneWidget,
        );
        final checkIn = find.byKey(const ValueKey('check-in-today'));
        await tester.ensureVisible(checkIn);
        await tester.tap(checkIn);
        await tester.pump();
        await tester.pump();
        expect(find.text('Checked in today'), findsOneWidget);
        final milestone = find.text('3 days in a row · Milestone reached');
        await tester.scrollUntilVisible(
          milestone,
          100,
          scrollable: find.byType(Scrollable),
        );
        expect(milestone, findsOneWidget);
        expect(
          find.byKey(const ValueKey('check-in-milestone-motion')),
          reducedMotion ? findsNothing : findsOneWidget,
        );
        await tester.pumpAndSettle();

        final preview = find.byKey(const ValueKey('check-in-share-preview'));
        if (preview.evaluate().isNotEmpty) {
          await tester.ensureVisible(preview);
        } else {
          await tester.scrollUntilVisible(
            preview,
            isDaypass ? 100 : -100,
            scrollable: find.byType(Scrollable),
          );
        }
        await tester.tap(preview);
        await tester.pumpAndSettle();
        final image = find.byKey(const ValueKey('check-in-share-image'));
        expect(
          find.descendant(of: image, matching: find.text('3 check-ins')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: image, matching: find.text('3 days')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: image,
            matching: find.text('Milestone · 3 days in a row'),
          ),
          findsOneWidget,
        );
        expect(
          find.text('The image contains only the totals shown here.'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      });
    });
  }
}
