import 'package:daily_companion/services/commute_analysis.dart';
import 'package:daily_companion/models/commute.dart';
import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/models/money_plan.dart';
import 'package:daily_companion/models/planning_widget.dart';
import 'package:daily_companion/models/schedule.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/planning_widget_preview.dart';
import 'package:daily_companion/widgets/widget_preview.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('launcher uses the money plan, honours pin and omits private data', () {
    final now = DateTime(2026, 11, 12);
    final p = MoneyPlan(Currency.rs);
    p.groups['needs'] = 'Needs';
    for (final id in ['food', 'travel']) {
      p.assign(id, 'needs', DateTime(2026, 11));
    }
    p.apply(DateTime(2026, 11), {'food': 30000, 'travel': 20000});
    final balance = MoneySnapshot(p, [
      Income(
        amount: 1000,
        description: 'Salary',
        category: 'salary',
        date: now,
      ),
      Expense(
        amount: 50,
        category: ExpenseCategory.food,
        description: 'Lunch',
        date: now,
      ),
    ], now);
    Map<String, Object> read(bool hidden) => planningWidget(
      money: balance,
      schedules: [
        Schedule(
          name: 'Private bill',
          first: now,
          minor: 15000,
          currency: Currency.rs,
        ),
      ],
      now: now,
      hidden: hidden,
      pinned: 'travel',
    );
    final w = read(false);
    expect(w['everyday'], 950);
    expect(w['bills'], 150);
    expect(w['used'], 10);
    expect((w['categories'] as List).first['left'], 200);
    expect(w.toString(), isNot(contains('Private bill')));
    expect(read(true), isEmpty);
  });

  testWidgets('planning previews fit all sizes and keep private values out', (
    tester,
  ) async {
    final route = CommuteRoute(
      originId: 'home',
      destinationId: 'college',
      originName: 'Home',
      destinationName: 'College',
      method: CommuteMethod.bicycle,
    );
    final now = DateTime(2026, 12, 21);
    final complete = <String, Object>{
      'everyday': -846562182.5,
      'unit': 'NPR',
      'until': '2027-01-01',
      'bills': 2450,
      'savings': 9234537.3,
      'used': 67,
      'categories': [
        {'name': 'Food', 'left': 4500},
        {'name': 'Travel', 'left': -75.5},
        {'name': 'Shopping', 'left': 0},
        {'name': 'Family', 'left': 200},
      ],
    };
    for (final size in WidgetMiniatureSize.values) {
      for (final scale in [1.0, 1.6]) {
        for (final state in WidgetPreviewState.values) {
          final hidden = state == WidgetPreviewState.private;
          final empty = state == WidgetPreviewState.empty;
          final budget = PlanningWidgetPreview.budget(
            plan: empty ? const {} : complete,
            hidden: hidden,
            size: size,
            now: now,
            cell: 72,
          );
          final commute = PlanningWidgetPreview.commute(
            prediction: const CommutePrediction(
              typical: Duration(minutes: 24),
              fastest: Duration(minutes: 16),
              previous: Duration(minutes: 22),
              usualDwell: Duration.zero,
              count: 4,
            ),
            route: empty ? null : route,
            hidden: hidden,
            size: size,
            cell: 72,
          );
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.dark(),
              home: Scaffold(
                body: MediaQuery(
                  data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                  child: Row(children: [budget, commute]),
                ),
              ),
            ),
          );
          expect(
            tester.takeException(),
            isNull,
            reason: '${size.label} at $scale with $state',
          );
          for (final tile in [budget, commute]) {
            expect(
              tester.getSize(find.byWidget(tile)),
              Size(size.columns * 72, size.rows * 72),
            );
          }
          if (size == WidgetMiniatureSize.fourByFour && scale == 1) {
            if (hidden) {
              expect(find.text('Amounts hidden'), findsOneWidget);
              expect(find.text('Route hidden'), findsOneWidget);
              expect(find.text('Food'), findsNothing);
              expect(find.text('Home'), findsNothing);
              expect(find.text('24 min'), findsNothing);
            } else if (empty) {
              expect(find.text('Choose route'), findsOneWidget);
              expect(find.text('Open money plan'), findsOneWidget);
            } else {
              expect(find.text('11 days left'), findsOneWidget);
              expect(find.text('Bills'), findsOneWidget);
              expect(find.text('Savings'), findsOneWidget);
              expect(find.text('Home'), findsOneWidget);
              expect(find.text('College'), findsOneWidget);
              expect(find.text('Bicycle'), findsOneWidget);
              expect(find.text('24 min'), findsOneWidget);
              expect(find.text('22 min'), findsOneWidget);
              expect(find.text('Start journey'), findsOneWidget);
            }
          }
        }
      }
    }
  });
}
