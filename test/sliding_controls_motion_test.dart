// The header underline and the filter pill are 240ms animations, not jumps.
// At 120ms each must be strictly between its old and new geometry; at 240ms it
// must have arrived.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/slide_segmented.dart';
import 'package:daily_companion/widgets/sliding_underline_tabs.dart';

Widget _host(Widget child) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: AppTheme.dark(),
  home: Scaffold(
    body: Center(child: SizedBox(width: 412, child: child)),
  ),
);

Finder _underline() => find.byKey(const ValueKey('sliding-underline'));
Finder _pill() => find.byKey(const ValueKey('motion-indicator'));

void main() {
  testWidgets(
    'RTL indicators follow their labels and segments accept keyboard input',
    (tester) async {
      var selection = 0;
      await tester.pumpWidget(
        _host(
          Directionality(
            textDirection: TextDirection.rtl,
            child: StatefulBuilder(
              builder: (context, update) {
                void select(int index) => update(() => selection = index);
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SlideSegmented(
                      labels: const ['Spending', 'Savings'],
                      selectedIndex: selection,
                      onChanged: select,
                      indicatorKey: const ValueKey('motion-indicator'),
                    ),
                    SlidingUnderlineTabs(
                      labels: const ['Where', 'When'],
                      selectedIndex: selection,
                      onChanged: select,
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      );
      expect(
        tester.getCenter(_pill()).dx,
        closeTo(tester.getCenter(find.text('Spending')).dx, 1),
      );
      expect(
        tester.getCenter(_underline()).dx,
        closeTo(tester.getCenter(find.text('Where')).dx, 1),
      );
      final ink = find.ancestor(
        of: find.text('Savings'),
        matching: find.byType(InkWell),
      );
      Focus.of(tester.element(find.text('Savings'))).requestFocus();
      await tester.pump();
      expect(ink, findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(selection, 1);
      expect(
        tester.getCenter(_pill()).dx,
        closeTo(tester.getCenter(find.text('Savings')).dx, 1),
      );
      expect(
        tester.getCenter(_underline()).dx,
        closeTo(tester.getCenter(find.text('When')).dx, 1),
      );
    },
  );

  testWidgets('the underline slides from Where to When over 240ms', (
    tester,
  ) async {
    var selected = 0;
    late StateSetter setState;
    await tester.pumpWidget(
      _host(
        StatefulBuilder(
          builder: (context, setter) {
            setState = setter;
            return SlidingUnderlineTabs(
              labels: const ['Where it went', 'When it changed'],
              selectedIndex: selected,
              tabKeys: const [
                ValueKey('motion-tab-0'),
                ValueKey('motion-tab-1'),
              ],
              onChanged: (index) => setState(() => selected = index),
            );
          },
        ),
      ),
    );

    final start = tester.getRect(_underline());
    final origin = tester.getRect(find.byType(SlidingUnderlineTabs));
    final half = origin.width / 2;
    // Where's underline is centred under the left half.
    expect(start.center.dx - origin.left, closeTo(half / 2, 1.0));

    await tester.tap(find.byKey(const ValueKey('motion-tab-1')));
    await tester.pump();
    // The first frame of the animation is still the old geometry: no jump.
    expect(
      tester.getRect(_underline()).center.dx,
      closeTo(start.center.dx, 0.5),
    );

    await tester.pump(const Duration(milliseconds: 120));
    final middle = tester.getRect(_underline());
    final targetCenter = origin.left + half * 1.5;
    expect(
      middle.center.dx,
      greaterThan(start.center.dx + 0.5),
      reason: 'at 120ms the underline has started moving',
    );
    expect(
      middle.center.dx,
      lessThan(targetCenter - 0.5),
      reason: 'at 120ms the underline has not jumped to its destination',
    );

    await tester.pump(const Duration(milliseconds: 120));
    final end = tester.getRect(_underline());
    expect(end.center.dx, closeTo(targetCenter, 1.0));
  });

  testWidgets('the filter pill slides from All to Income over 240ms', (
    tester,
  ) async {
    var selected = 0;
    late StateSetter setState;
    await tester.pumpWidget(
      _host(
        StatefulBuilder(
          builder: (context, setter) {
            setState = setter;
            return SlideSegmented(
              labels: const ['All', 'Expenses', 'Income'],
              selectedIndex: selected,
              height: 48,
              labelSize: 14,
              outerRadius: 16,
              indicatorRadius: 12,
              indicatorKey: const ValueKey('motion-indicator'),
              segmentKeys: const [
                ValueKey('motion-seg-0'),
                ValueKey('motion-seg-1'),
                ValueKey('motion-seg-2'),
              ],
              onChanged: (index) => setState(() => selected = index),
            );
          },
        ),
      ),
    );

    final start = tester.getRect(_pill());
    final origin = tester.getRect(find.byType(SlideSegmented));
    final segmentWidth = (origin.width - 8) / 3;
    expect(start.left - origin.left, closeTo(4, 0.5));

    await tester.tap(find.byKey(const ValueKey('motion-seg-2')));
    await tester.pump();
    expect(tester.getRect(_pill()).left, closeTo(start.left, 0.5));

    await tester.pump(const Duration(milliseconds: 120));
    final middle = tester.getRect(_pill());
    final targetLeft = origin.left + 4 + segmentWidth * 2;
    expect(middle.left, greaterThan(start.left + 0.5));
    expect(
      middle.left,
      lessThan(targetLeft - 0.5),
      reason: 'at 120ms the pill has not jumped to its destination',
    );

    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.getRect(_pill()).left, closeTo(targetLeft, 1.0));
  });
}
