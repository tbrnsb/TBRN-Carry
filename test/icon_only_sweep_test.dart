import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/savings_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/home_screen.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'test_viewports.dart';

Widget _testApp() => MultiProvider(
  providers: [
    ChangeNotifierProvider(create: (_) => ChecklistProvider()),
    ChangeNotifierProvider(create: (_) => JourneyProvider()),
    ChangeNotifierProvider(create: (_) => LocationProvider()),
    ChangeNotifierProvider(create: (_) => TransactionProvider()),
    ChangeNotifierProvider(create: (_) => SavingsProvider()),
    ChangeNotifierProvider<SettingsProvider>(create: (_) => SettingsProvider()),
  ],
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.light(),
    darkTheme: AppTheme.dark(),
    themeMode: ThemeMode.dark,
    home: const HomeScreen(),
  ),
);

/// True when an ancestor wraps the button in a labelled `Semantics` node.
///
/// Some icon-only buttons deliberately have no tooltip because a visible
/// bubble would add noise on touch; they carry the same accessible name on a
/// `Semantics` wrapper instead (the transaction search filter is one).
bool _hasSemanticsLabel(Element element) {
  var found = false;
  element.visitAncestorElements((ancestor) {
    final widget = ancestor.widget;
    if (widget is Semantics && (widget.properties.label?.isNotEmpty ?? false)) {
      found = true;
      return false;
    }
    return true;
  });
  return found;
}

void _expectEveryIconButtonLabelled(WidgetTester tester, String where) {
  for (final element in find.byType(IconButton).evaluate()) {
    final button = element.widget as IconButton;
    if (button.tooltip != null) continue;
    expect(
      _hasSemanticsLabel(element),
      isTrue,
      reason:
          'an icon-only button on $where has neither a tooltip nor a '
          'Semantics label',
    );
  }
}

void main() {
  testWidgets('every icon-only button on the five tabs is labelled', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    await tester.pumpWidget(_testApp());
    await tester.pumpAndSettle();

    Finder tab(String label) => find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text(label),
    );

    for (final label in [
      'Transactions',
      'Trips',
      'Overview',
      'Pack',
      'Places',
    ]) {
      await tester.tap(tab(label));
      await tester.pumpAndSettle();
      _expectEveryIconButtonLabelled(tester, label);
    }
  });
}
