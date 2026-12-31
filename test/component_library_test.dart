import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/widgets/widgets.dart';

/// The Phase 2A component library, pinned before any screen migrates to it.
///
/// These tests are the contract Phase 2B will build against: the token values,
/// the one formatting path for amounts, and the flat shapes of the six
/// components. They are deliberately structural — a screen that migrates in 2B
/// must be able to rely on every value asserted here.
void main() {
  Widget app(Widget child) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.dark(),
    home: Scaffold(body: child),
  );

  group('AppType tokens', () {
    test('displayFigure is 40 w600, tight leading, tabular figures', () {
      final scheme = AppTheme.dark().colorScheme;
      final style = AppType.displayFigure(scheme);
      expect(style.fontSize, 40);
      // The variable weight rides the axis; the static const nearest it is 700.
      final wght = style.fontVariations!.firstWhere((v) => v.axis == 'wght');
      expect(wght.value, 700);
      final wdth = style.fontVariations!.firstWhere((v) => v.axis == 'wdth');
      expect(wdth.value, 85);
      expect(style.height, 1.05);
      expect(style.letterSpacing, -0.5);
      expect(style.fontFeatures, contains(FontFeature.tabularFigures()));
    });

    test('the scale steps down without tracking', () {
      final scheme = AppTheme.dark().colorScheme;
      double wghtOf(TextStyle style) =>
          style.fontVariations!.firstWhere((v) => v.axis == 'wght').value;
      expect(AppType.screenTitle(scheme).fontSize, 22);
      expect(wghtOf(AppType.screenTitle(scheme)), 650);
      expect(AppType.rowTitle(scheme).fontSize, 16);
      expect(wghtOf(AppType.rowTitle(scheme)), 650);
      expect(AppType.body(scheme).fontSize, 15);
      expect(AppType.meta(scheme).fontSize, 13);
      // The secondary tone is the POINT of meta.
      expect(AppType.meta(scheme).color, scheme.onSurfaceVariant);
      expect(AppType.label(scheme).fontSize, 13);
      expect(wghtOf(AppType.label(scheme)), 600);
      expect(AppType.label(scheme).letterSpacing ?? 0, 0);
    });
  });

  group('AppRadii tokens', () {
    test('the v3 role radii: slip 6, control 12, surface 16, sheet 28', () {
      expect(AppRadii.slip, 6);
      expect(AppRadii.control, 12);
      expect(AppRadii.surface, 16);
      expect(AppRadii.sheet, 28);
    });
  });

  group('AmountText', () {
    testWidgets('renders through AppFormat, never ad-hoc', (tester) async {
      await tester.pumpWidget(
        app(
          const Column(
            children: [
              AmountText(1250.5, role: AmountRole.display),
              AmountText(-1250.5),
              AmountText(1250.5, sign: AmountSign.signed),
              AmountText(-1250.5, sign: AmountSign.signed),
            ],
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Rs. 1,250.50'), findsOneWidget);
      // A negative carries its sign before the currency, plain or signed:
      // the plain negative and the signed negative read identically.
      expect(find.text('-Rs. 1,250.50'), findsNWidgets(2));
      expect(find.text('+Rs. 1,250.50'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the signed form follows the caller, not the amount', (
      tester,
    ) async {
      await tester.pumpWidget(
        app(
          const Column(
            children: [
              // A positive EXPENSE: the ledger records an outflow, so the sign
              // comes from the caller — the amount alone would call it income.
              AmountText(1250.5, sign: AmountSign.signed, isExpense: true),
              // Income says its direction too.
              AmountText(1250.5, sign: AmountSign.signed, isExpense: false),
              // No caller direction: the value's own sign decides.
              AmountText(-1250.5, sign: AmountSign.signed),
            ],
          ),
        ),
      );
      await tester.pump();

      // The expense and the value-signed negative read the same words.
      expect(find.text('-Rs. 1,250.50'), findsNWidgets(2));
      expect(find.text('+Rs. 1,250.50'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the display role is the only 40px style', (tester) async {
      await tester.pumpWidget(
        app(
          const Column(
            children: [
              AmountText(1250.5, role: AmountRole.display),
              AmountText(1250.5, role: AmountRole.row),
              AmountText(1250.5, role: AmountRole.inline),
            ],
          ),
        ),
      );
      await tester.pump();

      final sizes = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.style!.fontSize)
          .toList();
      expect(sizes[0], 40);
      expect(sizes[1], 16);
      expect(sizes[2], 15);
    });

    testWidgets('every role carries tabular figures', (tester) async {
      await tester.pumpWidget(
        app(
          const Column(
            children: [
              AmountText(1250.5, role: AmountRole.display),
              AmountText(1250.5, role: AmountRole.row),
              AmountText(1250.5, role: AmountRole.inline),
            ],
          ),
        ),
      );
      await tester.pump();

      for (final text in tester.widgetList<Text>(find.byType(Text))) {
        expect(
          text.style!.fontFeatures,
          contains(FontFeature.tabularFigures()),
          reason: 'an amount must not change width as it counts',
        );
      }
    });

    testWidgets('tones resolve against the scheme', (tester) async {
      final scheme = AppTheme.dark().colorScheme;
      await tester.pumpWidget(
        app(
          const Column(
            children: [
              AmountText(1250.5, tone: AmountTone.primary),
              AmountText(1250.5, tone: AmountTone.positive),
              AmountText(1250.5, tone: AmountTone.overLimit),
            ],
          ),
        ),
      );
      await tester.pump();

      final tokens = AppTokens.of(
        tester.element(find.byType(AmountText).first),
      );
      final colours = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.style!.color)
          .toList();
      expect(colours[0], tokens.textPrimary);
      expect(colours[1], tokens.income);
      expect(colours[2], scheme.error);
    });
  });

  group('LedgerRow', () {
    testWidgets('is at least 56 tall with flat 16/12 padding', (tester) async {
      await tester.pumpWidget(app(const LedgerRow(title: 'Groceries')));
      await tester.pump();

      final box = tester.getRect(find.byType(LedgerRow));
      expect(box.height, greaterThanOrEqualTo(56));
      // The padding the row promises: 16 horizontal, 12 vertical.
      final padding = tester.widget<Padding>(
        find
            .descendant(
              of: find.byType(LedgerRow),
              matching: find.byType(Padding),
            )
            .first,
      );
      expect(
        padding.padding,
        const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
      );
    });

    testWidgets('shows meta, leading mark and trailing value', (tester) async {
      await tester.pumpWidget(
        app(
          const LedgerRow(
            title: 'Groceries',
            meta: 'Food · Oct 4',
            leading: Icon(Icons.lunch_dining_rounded),
            trailing: Text('-Rs. 500.00'),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Groceries'), findsOneWidget);
      expect(find.text('Food · Oct 4'), findsOneWidget);
      expect(find.text('-Rs. 500.00'), findsOneWidget);
      expect(find.byIcon(Icons.lunch_dining_rounded), findsOneWidget);
      // No chevron without a navigation.
      expect(find.byIcon(Icons.chevron_right_rounded), findsNothing);
    });

    testWidgets('a chevron only when the row navigates', (tester) async {
      await tester.pumpWidget(
        app(const LedgerRow(title: 'Pokhara', navigate: true)),
      );
      await tester.pump();

      expect(find.byIcon(Icons.chevron_right_rounded), findsOneWidget);
    });
  });

  group('InlineNotice', () {
    testWidgets('shows the message flat, with an optional action', (
      tester,
    ) async {
      var tapped = false;
      await tester.pumpWidget(
        app(
          InlineNotice(
            message: 'Charts are hidden while a filter is on.',
            actionLabel: 'Show all',
            onAction: () => tapped = true,
          ),
        ),
      );
      await tester.pump();

      expect(
        find.text('Charts are hidden while a filter is on.'),
        findsOneWidget,
      );
      expect(find.byType(Card), findsNothing);
      expect(tapped, isFalse);
      await tester.tap(find.text('Show all'));
      expect(tapped, isTrue);
    });

    testWidgets('dismiss is optional and calls back', (tester) async {
      var dismissed = false;
      await tester.pumpWidget(
        app(
          InlineNotice(
            message: 'One row is hidden by the Income filter.',
            onDismiss: () => dismissed = true,
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Show all'), findsNothing);
      await tester.tap(find.byIcon(Icons.close_rounded));
      expect(dismissed, isTrue);
    });
  });

  group('SectionHeader', () {
    testWidgets('a 13px sentence-case label with no tracking', (tester) async {
      await tester.pumpWidget(app(const SectionHeader('Where it went')));
      await tester.pump();

      final style = tester.widget<Text>(find.text('Where it went')).style!;
      expect(style.fontSize, 13);
      expect(style.fontWeight, FontWeight.w600);
      expect(style.letterSpacing ?? 0, 0);
    });

    testWidgets('the trailing action survives the restyle', (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        app(
          SectionHeader(
            'Recent transactions',
            trailing: TextButton(
              onPressed: () => tapped = true,
              child: const Text('Show all'),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Show all'), findsOneWidget);
      expect(tapped, isFalse);
      await tester.tap(find.text('Show all'));
      expect(tapped, isTrue);
    });
  });
}
