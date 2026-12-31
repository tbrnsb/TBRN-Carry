import 'package:daily_companion/screens/settings/help_screen.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_viewports.dart';

void main() {
  testWidgets('practice keeps rent covered once without accessing real data', (
    t,
  ) async {
    usePhoneLayout(t, TestViewports.phoneSmall);
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: const HelpScreen(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: true,
            textScaler: const TextScaler.linear(1.6),
          ),
          child: child!,
        ),
      ),
    );
    final search = find.byKey(const ValueKey('help-search'));
    await t.tap(find.byTooltip('Find a task'));
    await t.pumpAndSettle();
    await t.ensureVisible(search);
    await t.enterText(search, 'afford');
    await t.pumpAndSettle();
    Future<void> tap(Finder f) async {
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }

    await tap(find.text('Can I afford this?'));
    await tap(find.text('Try an example').first);
    expect(find.textContaining('short after rent'), findsOneWidget);
    await tap(find.byType(ChoiceChip).last);
    final result = find.textContaining('left after rent');
    expect(t.widget<Text>(result).data, contains('300'));
    await tap(find.text('Pay rent in this example'));
    expect(t.widget<Text>(result).data, contains('300'));
    await tap(find.text('Done'));
    expect(find.text('Can you cover rent?'), findsNothing);
    expect(t.takeException(), isNull);
  });
}
