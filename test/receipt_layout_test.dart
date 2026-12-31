import 'package:daily_companion/screens/transactions/receipt_layout.dart';
import 'package:daily_companion/screens/transactions/receipt_printer.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/amount_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final palette in <AppPalette?>[null, ...AppPalette.values]) {
    final name = palette?.name ?? 'classic';
    for (final dark in [false, true]) {
      testWidgets('$name dark=$dark fits large type and keeps signed values', (
        t,
      ) async {
        t.view.physicalSize = const Size(320, 1200);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        final type = palette ?? AppPalette.generic;
        final printed = ValueNotifier(0);
        addTearDown(printed.dispose);
        for (final large in [true, false]) {
          await t.pumpWidget(
            MaterialApp(
              theme: dark ? AppTheme.darkFor(type) : AppTheme.lightFor(type),
              home: Scaffold(
                body: MediaQuery(
                  data: MediaQueryData(
                    textScaler: TextScaler.linear(large ? 1.8 : 1),
                  ),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: ReceiptPrinter(
                      recorded: printed,
                      active: true,
                      child: ReceiptLayout(
                        palette: palette,
                        ink: Colors.black,
                        paper: Colors.white,
                        monthSwitcher: const Text('December 2026'),
                        netLabel: large ? 'After savings' : 'This month’s net',
                        entries: '12345 entries',
                        through: 'Through 30 Dec',
                        net: large ? -400.25 : 0,
                        symbol: 'Rs.',
                        rows: [
                          (
                            'Income',
                            large ? 'Rs. 1,234,567,890.00' : 'Rs. 0.00',
                          ),
                          (
                            'Spent',
                            large ? '− Rs. 1,234,568,390.25' : 'Rs. 0.00',
                          ),
                          if (large) ('From savings', '+ Rs. 100.00'),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await t.pumpAndSettle();
          expect(t.takeException(), isNull);
          expect(find.byKey(ValueKey('receipt-$name')), findsOneWidget);
          expect(
            find.text('From savings'),
            large ? findsOneWidget : findsNothing,
          );
          expect(
            t.widget<AmountText>(find.byType(AmountText)).value,
            large ? -400.25 : 0,
          );
          final paper = find
              .descendant(
                of: find.byType(ReceiptPrinter),
                matching: find.byType(PhysicalShape),
              )
              .first;
          final size = t.getSize(paper);
          final cut = t.widget<PhysicalShape>(paper).clipper.getClip(size);
          final teeth = (size.width / 13).round();
          final pitch = size.width / teeth;
          for (int n = 0; n < teeth; n++) {
            final x = pitch * (n + .5);
            // Each tooth tapers to a point and has a deep valley beside it.
            expect(cut.contains(Offset(x, size.height - .5)), isTrue);
            expect(
              cut.contains(Offset(x + pitch * .3, size.height - 2)),
              isFalse,
            );
            expect(
              cut.contains(Offset(x + pitch * .3, size.height - 5)),
              isTrue,
            );
          }
          final rect = t.getRect(find.byType(ReceiptLayout));
          for (final element
              in find
                  .descendant(
                    of: find.byType(ReceiptLayout),
                    matching: find.byType(Text),
                  )
                  .evaluate()) {
            final box = element.renderObject! as RenderBox;
            final text = Rect.fromPoints(
              box.localToGlobal(Offset.zero),
              box.localToGlobal(box.size.bottomRight(Offset.zero)),
            );
            expect(text.left, greaterThanOrEqualTo(rect.left - 1));
            expect(text.right, lessThanOrEqualTo(rect.right + 1));
          }
        }
      });
    }
  }
}
