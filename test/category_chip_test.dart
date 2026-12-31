import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/screens/transactions/category_grid.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'salary has one clear icon and readable selected text across themes',
    (tester) async {
      final salary = IncomeCategory.salary.meta;
      for (final palette in AppPalette.values) {
        for (final theme in [
          AppTheme.lightFor(palette),
          AppTheme.darkFor(palette),
        ]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              themeAnimationDuration: Duration.zero,
              home: Scaffold(
                body: CategoryGrid(
                  recent: const [],
                  all: [salary],
                  selectedId: salary.id,
                  onPick: (_) {},
                  onMore: () {},
                  income: true,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final chip = tester.widget<ChoiceChip>(
            find.widgetWithText(ChoiceChip, salary.name),
          );
          expect(chip.showCheckmark, isFalse);
          expect((chip.avatar as Icon).icon, salary.icon);
          final background = Color.alphaBlend(
            chip.selectedColor!,
            theme.colorScheme.surface,
          );
          final fg = chip.labelStyle!.color!.computeLuminance() + .05;
          final bg = background.computeLuminance() + .05;
          expect(
            fg > bg ? fg / bg : bg / fg,
            greaterThanOrEqualTo(4.5),
            reason: '$palette ${theme.brightness}',
          );
        }
      }
    },
  );
}
