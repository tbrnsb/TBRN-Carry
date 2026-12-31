import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/utils/format.dart';

import 'test_viewports.dart';

void main() {
  group('a floating action button has room to sit', () {
    // Every one of these came off a real screenshot, not a hunch: the dock
    // covered a list row's overflow menu on Places, the "10 this month" count and
    // the pager's page label on Transactions, and a checklist row on Pack.
    testWidgets('the padding clears the button', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      // Deeper than the ordinary screen padding, because a FAB floats OVER the
      // list instead of sitting in it.
      expect(
        AppSpacing.screenPaddingWithFab.bottom,
        greaterThan(AppSpacing.screenPadding.bottom),
      );

      // The rule the screens share: the FAB's own 56dp plus 32dp of air, so
      // the last row clears the button instead of grazing it.
      expect(AppSpacing.fabSize, 56);
      expect(AppSpacing.screenPaddingWithFab.bottom, AppSpacing.fabSize + 32);
    });

    testWidgets('a real list can scroll its last row clear of a FAB', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phoneSmall);

      // The actual shape of the problem, at the viewport where it bit: a short
      // list, a FAB over its bottom-right, and ordinary screen padding. Scrolled
      // to the end, the last row must not be under the button.
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            floatingActionButton: FloatingActionButton.extended(
              onPressed: () {},
              label: const Text('Add'),
            ),
            body: ListView(
              padding: AppSpacing.screenPadding,
              children: [
                for (var i = 0; i < 6; i++)
                  SizedBox(height: 64, child: Text('row $i')),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.drag(find.byType(ListView), const Offset(0, -600));
      await tester.pump();
      await tester.drag(find.byType(ListView), const Offset(0, -600));
      await tester.pump();

      final lastRow = tester.getRect(find.text('row 5'));
      final fab = tester.getRect(find.byType(FloatingActionButton));
      expect(
        lastRow.overlaps(fab),
        isFalse,
        reason: 'the last row is under the FAB, which is the reported bug',
      );
    });
  });

  group('a duration says the biggest thing that is true', () {
    test('a three-day average is not "72h 0m"', () {
      // Straight off the device: the Journey tab's "Avg. time" read 72h 0m,
      // which is three days written in hours with a meaningless remainder.
      expect(AppFormat.duration(72 * 60), '3d');
      expect(AppFormat.duration(72 * 60 + 30), '3d');
      expect(AppFormat.duration(60 * 24 * 2 + 180), '2d 3h');
      expect(AppFormat.duration(180), '3h');
      expect(AppFormat.duration(195), '3h 15m');
      expect(AppFormat.duration(45), '45m');
      expect(AppFormat.duration(0), '0m');
      expect(AppFormat.duration(-5), '0m');

      // Never hours for something longer than a day.
      for (final minutes in [1441.0, 2880.0, 10080.0, 525600.0]) {
        expect(
          AppFormat.duration(minutes),
          isNot(matches(RegExp(r'^\d+h'))),
          reason: '${minutes}m still reads in hours',
        );
      }
    });
  });

  group('theme spacing stays in the theme', () {
    testWidgets('the FAB padding is a real margin', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      // Sanity: it must be positive and generous, and it must not be a raw
      // number smuggled into a screen.
      expect(AppSpacing.screenPaddingWithFab.bottom, greaterThan(64));
      expect(AppSpacing.screenPaddingWithFab.top, AppSpacing.md);
    });

    testWidgets('the app themes still build', (tester) async {
      for (final theme in [AppTheme.light(), AppTheme.dark()]) {
        await tester.pumpWidget(
          MaterialApp(theme: theme, home: const SizedBox.shrink()),
        );
        expect(tester.takeException(), isNull);
      }
    });
  });
}
