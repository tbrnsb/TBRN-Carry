// Every heatmap cell is one spoken fact: date, spend, selected state.
//
// The fill is a colour ramp, so the semantics tree has to carry what the eye
// reads from shade. Neighbouring-month days are decoration and stay out of it,
// and the visible day number is not announced a second time.
//
// Tristate is declared in dart:ui, not in the flutter package.
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/heatmap_card.dart';
import 'package:daily_companion/widgets/spend_trend_cards.dart' show DayTotal;

List<DayTotal> _november2026() => [
  for (var day = 1; day <= 30; day++)
    DayTotal(
      date: DateTime(2026, 11, day),
      income: 0,
      expenses: switch (day) {
        18 => 2200,
        21 => 128,
        _ => 0,
      },
    ),
];

Widget _app({DateTime? selectedDay}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: AppTheme.dark(),
  home: Scaffold(
    body: Center(
      child: SizedBox(
        width: 412,
        child: HeatmapCard(
          days: _november2026(),
          selectedDay: selectedDay,
          onSelectDay: (_) {},
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('a spent day, a zero day and the selected state are spoken', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(_app(selectedDay: DateTime(2026, 11, 18)));
      await tester.pump(const Duration(seconds: 1));

      final spent = tester.getSemantics(
        find.byKey(const ValueKey('heatmap-day-18')),
      );
      expect(spent.label, 'November 18, Rs. 2,200.00 spent');
      expect(spent.flagsCollection.isSelected, Tristate.isTrue);

      final zero = tester.getSemantics(
        find.byKey(const ValueKey('heatmap-day-19')),
      );
      expect(zero.label, 'November 19, no spend');
      expect(zero.flagsCollection.isSelected, isNot(Tristate.isTrue));

      // One node per day: the visible "18" is not appended as a second
      // announcement.
      expect(find.bySemanticsLabel(RegExp(r'^18$')), findsNothing);
      expect(find.bySemanticsLabel(RegExp(r'^19$')), findsNothing);

      // The colour ramp states its meaning in words too.
      expect(
        find.bySemanticsLabel(
          'Spending intensity: five shades, from less to more',
        ),
        findsOneWidget,
      );
    } finally {
      handle.dispose();
    }
  });

  testWidgets('neighbouring-month days are not in the semantics tree', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(_app());
      await tester.pump(const Duration(seconds: 1));

      // November 2026 starts on Sunday, so the first six slots are October.
      expect(find.bySemanticsLabel('October 31, no spend'), findsNothing);
      expect(
        find.byKey(const ValueKey('heatmap-neighbour-0-0')),
        findsOneWidget,
      );
    } finally {
      handle.dispose();
    }
  });
}
