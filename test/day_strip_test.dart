import 'package:daily_companion/screens/overview/day_strip.dart';
import 'package:daily_companion/utils/civil_calendar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final calendar in CivilCalendar.values) {
    testWidgets('nearby days cross the ${calendar.name} year boundary', (
      tester,
    ) async {
      final previous = CivilCalendar.display;
      addTearDown(() => CivilCalendar.display = previous);
      CivilCalendar.display = calendar;
      final today = calendar.date(
        calendar == CivilCalendar.bs ? 2083 : 2026,
        1,
      );
      final yesterday = shiftDay(today, -1);
      DateTime? opened;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
              child: SizedBox(
                width: 288,
                child: DayStrip(
                  today: today,
                  entries: {yesterday},
                  open: (day) => opened = day,
                ),
              ),
            ),
          ),
        ),
      );
      final before = find.byKey(const ValueKey('overview-day--1'));
      expect(tester.getSize(before).width, greaterThanOrEqualTo(48));
      expect(
        find.bySemanticsLabel(
          RegExp(
            RegExp.escape('${calendar.format(yesterday)}, Ledger entries'),
          ),
        ),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel(RegExp('Today,')), findsOneWidget);
      expect(
        find.descendant(
          of: before,
          matching: find.text('${calendar.parts(yesterday).day}'),
        ),
        findsOneWidget,
      );
      await tester.tap(before);
      expect(opened, yesterday);
      expect(tester.takeException(), isNull);
    });
  }
}
