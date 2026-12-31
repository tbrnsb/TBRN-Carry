import 'package:daily_companion/models/place_card.dart';
import 'package:daily_companion/screens/settings/practice_controls.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_viewports.dart';

void main() {
  testWidgets(
    'five samples fit large type and leave no preferences or records behind',
    (t) async {
      useViewport(t, const Size(320, 640));
      t.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => PracticeControls.open(context),
                child: const Text('Try'),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(Finder target) async {
        await t.ensureVisible(target);
        await t.pumpAndSettle();
        await t.tap(target);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      }

      final next = find.byKey(const ValueKey('controls-next'));
      await tap(find.text('Try'));
      await tap(find.text('Add sample coffee'));
      expect(find.text('Rs. 250'), findsOneWidget);
      await tap(next);
      await tap(find.text('Mark sample paid'));
      expect(find.text('Paid Asha'), findsOneWidget);
      await tap(next);
      await tap(find.byTooltip('Wallet'));
      expect(find.text('Payday · Wallet'), findsOneWidget);
      await tap(next);
      await tap(find.text('Dot skyline'));
      // Bundled artwork is loaded by the engine on the real event loop.
      await t.ensureVisible(next);
      await t.pumpAndSettle();
      await t.tap(next);
      await t.pump();
      await t.runAsync(() async {
        await PlaceCardDesign.bundled;
        await Future<void>.delayed(Duration.zero);
      });
      await t.pumpAndSettle();
      await tap(find.text('Ginkgo'));
      await tap(next);
      expect(find.byType(PracticeControls), findsNothing);
      expect(prefs.getKeys(), isEmpty);
      await tap(find.text('Try'));
      expect(find.text('Rs. 0'), findsOneWidget);
      await tap(find.byTooltip('Close practice'));
    },
  );
}
