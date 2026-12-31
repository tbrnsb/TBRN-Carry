// The bar/donut pill shows WHICH view is on: one 40x32 segment is filled in
// roles.primary, the other is bare ink. Both segments keep a 48dp target.

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/design_roles.dart';
import 'package:daily_companion/widgets/breakdown_pager.dart';
import 'package:daily_companion/widgets/category_bar.dart';

import 'test_viewports.dart';

Future<void> settleUi(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

List<CategoryBarSegment> _expenseSegments(int n) {
  final all = CategoryRegistry.expenseCategories();
  return [
    for (var i = 0; i < n && i < all.length; i++)
      CategoryBarSegment(meta: all[i], amount: 1000.0 - i * 100),
  ];
}

Widget _host() {
  return MaterialApp(
    theme: AppTheme.light(),
    home: Scaffold(
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          BreakdownPager(
            expenseSegments: _expenseSegments(3),
            incomeSegments: _expenseSegments(2),
            currencySymbol: 'Rs. ',
          ),
        ],
      ),
    ),
  );
}

Finder _toggle(String view) => find.byKey(ValueKey('breakdown-view-$view'));

Finder _fill(String view) => find.byKey(ValueKey('breakdown-view-$view-fill'));

void main() {
  testWidgets('the selected view is a filled 40x32 pill segment', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    await tester.pumpWidget(_host());
    await settleUi(tester);

    final roles = DesignRoles.of(
      tester.element(find.byKey(const ValueKey('breakdown-pager'))),
    );

    // Bar is the first view, so its segment is filled at first render.
    final barFill = _fill('bar');
    expect(barFill, findsOneWidget);
    expect(tester.getSize(barFill), const Size(40, 32));
    final decoration =
        tester.widget<AnimatedContainer>(barFill).decoration! as BoxDecoration;
    expect(decoration.color, roles.primary);
    expect(decoration.borderRadius, BorderRadius.circular(10));

    // The unselected view paints no fill at all.
    expect(_fill('donut'), findsNothing);

    // Both segments keep the owner's 48dp floor.
    for (final view in ['bar', 'donut']) {
      final size = tester.getSize(_toggle(view));
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
    }
  });

  testWidgets('tapping the donut moves the fill and the picture', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    await tester.pumpWidget(_host());
    await settleUi(tester);

    // Expenses opens as the ranked list.
    expect(
      find.byKey(const ValueKey('breakdown-ranked-row-0')),
      findsOneWidget,
    );
    await tester.tap(_toggle('donut'));
    await settleUi(tester);

    expect(find.byType(PieChart), findsOneWidget);
    expect(find.byKey(const ValueKey('breakdown-ranked-row-0')), findsNothing);
    expect(_fill('donut'), findsOneWidget);
    expect(_fill('bar'), findsNothing);

    // The segment is still 40x32 after the switch.
    expect(tester.getSize(_fill('donut')), const Size(40, 32));

    // A tap at the edge of the 48dp target still switches back: the fill is
    // painted inside the target, not the target itself.
    final rect = tester.getRect(_toggle('bar'));
    await tester.tapAt(rect.topLeft + const Offset(2, 2));
    await settleUi(tester);
    expect(
      find.byKey(const ValueKey('breakdown-ranked-row-0')),
      findsOneWidget,
    );
    expect(find.byType(PieChart), findsNothing);
    expect(_fill('bar'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('each toggle keeps exactly one tooltip', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    await tester.pumpWidget(_host());
    await settleUi(tester);

    expect(
      find.ancestor(of: _toggle('bar'), matching: find.byType(Tooltip)),
      findsOneWidget,
    );
    expect(
      find.ancestor(of: _toggle('donut'), matching: find.byType(Tooltip)),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
