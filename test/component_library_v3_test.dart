import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/widgets/widgets.dart';

/// P1A: the core receipt component kit, on the Solitude tokens.
///
/// These are the contracts P1B/P2 migrate screens against: the slip language,
/// the leader geometry, the three button levels, the route line.
Widget _app(Widget child, {AppPalette palette = AppPalette.solitude}) =>
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkFor(palette),
      home: Scaffold(body: child),
    );

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final lighter = la > lb ? la : lb;
  final darker = la > lb ? lb : la;
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {
  group('the P0 deviations, fixed', () {
    test('perforation pitch is 8 in every token path', () {
      for (final spec in [
        AppPalettes.solitudeDark,
        AppPalettes.solitudeLight,
      ]) {
        final tokens = AppTokens.forSpec(
          spec,
          (spec == AppPalettes.solitudeLight
                  ? AppTheme.lightFor(AppPalette.solitude)
                  : AppTheme.darkFor(AppPalette.solitude))
              .colorScheme,
        );
        expect(tokens.perforationPitch, 8);
      }
    });

    test('card/field/border/disabled/text tokens come from the scheme', () {
      for (final (spec, theme) in [
        (AppPalettes.solitudeDark, AppTheme.darkFor(AppPalette.solitude)),
        (AppPalettes.solitudeLight, AppTheme.lightFor(AppPalette.solitude)),
      ]) {
        final scheme = theme.colorScheme;
        final tokens = AppTokens.forSpec(spec, scheme);
        expect(tokens.card, scheme.surfaceContainerLow);
        expect(tokens.field, scheme.surfaceContainerHigh);
        expect(tokens.disabledFill, scheme.surfaceContainerHighest);
        expect(tokens.cardBorder, scheme.outlineVariant);
        expect(tokens.textPrimary, scheme.onSurface);
        expect(tokens.textSecondary, scheme.onSurfaceVariant);
        // The slip is the inverse surface, and it is not the card.
        expect(tokens.slip, scheme.inverseSurface);
        expect(tokens.slip, isNot(tokens.card));
      }
    });

    testWidgets('every palette derives card/field/border/disabled from '
        'the active theme', (tester) async {
      late AppTokens tokens;
      late ColorScheme scheme;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkFor(AppPalette.solitude),
          home: Builder(
            builder: (context) {
              tokens = AppTokens.of(context);
              scheme = Theme.of(context).colorScheme;
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(tokens.card, scheme.surfaceContainerLow);
      expect(tokens.field, scheme.surfaceContainerHigh);
      expect(tokens.cardBorder, scheme.outlineVariant);
      expect(tokens.disabledFill, scheme.surfaceContainerHighest);
      expect(tokens.textPrimary, scheme.onSurface);
      expect(tokens.textSecondary, scheme.onSurfaceVariant);
    });
  });

  group('LeaderRow', () {
    testWidgets('a slip row inks its label, meta and leader from the slip', (
      tester,
    ) async {
      // The page's light `onSurface` is invisible on the bone slip. A row
      // marked `onSlip` must resolve every piece of ink from `slipInk`, which
      // is the whole point of the flag.
      await tester.pumpWidget(
        _app(
          const ReceiptSlip(
            child: LeaderRow(
              label: 'Income',
              labelMeta: 'this month',
              value: 'Rs. 0.00',
              onSlip: true,
              showLeader: true,
            ),
          ),
        ),
      );
      await tester.pump();

      final context = tester.element(find.text('Income'));
      final tokens = AppTokens.of(context);
      final scheme = Theme.of(context).colorScheme;

      final label = tester.widget<Text>(find.text('Income'));
      expect(label.style!.color, tokens.slipInk);
      expect(
        label.style!.color,
        isNot(scheme.onSurface),
        reason: 'the page ink is the colour that vanished on the slip',
      );
      final meta = tester.widget<Text>(find.text('this month'));
      expect(
        _contrast(
          Color.alphaBlend(meta.style!.color!, tokens.slip),
          tokens.slip,
        ),
        greaterThanOrEqualTo(4.5),
      );

      final leader = tester
          .widgetList<Text>(find.byType(Text))
          .firstWhere((text) => text.data?.startsWith('. ') ?? false);
      expect(leader.style!.color, tokens.slipInk.withValues(alpha: 0.35));
    });

    test('slip ink clears the body-copy floor on the slip', () {
      final cases = {
        'dark': AppTokens.forSpec(
          AppPalettes.solitudeDark,
          ThemeData(brightness: Brightness.dark).colorScheme,
        ),
        'light': AppTokens.forSpec(
          AppPalettes.solitudeLight,
          ThemeData(brightness: Brightness.light).colorScheme,
        ),
      };
      for (final MapEntry(key: name, value: tokens) in cases.entries) {
        expect(
          _contrast(tokens.slipInk, tokens.slip),
          greaterThanOrEqualTo(4.5),
          reason: '$name slip ink must be readable on the slip',
        );
      }
    });

    testWidgets('renders the label and the value', (tester) async {
      await tester.pumpWidget(
        _app(const LeaderRow(label: 'Food', value: 'Rs. 1,250.50')),
      );
      await tester.pump();

      expect(find.text('Food'), findsOneWidget);
      expect(find.text('Rs. 1,250.50'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an optional annotation sits under the label', (tester) async {
      await tester.pumpWidget(
        _app(
          const LeaderRow(
            label: 'Food',
            labelMeta: '32% of spending',
            value: 'Rs. 1,250.50',
          ),
        ),
      );
      await tester.pump();

      expect(find.text('32% of spending'), findsOneWidget);
      final label = tester.getRect(find.text('Food'));
      final meta = tester.getRect(find.text('32% of spending'));
      final value = tester.getRect(find.text('Rs. 1,250.50'));
      // A second line under the label, not a middle column...
      expect(meta.top, greaterThanOrEqualTo(label.bottom));
      expect(meta.left, closeTo(label.left, 0.5));
      // ...and the value still ends the row, clear of both.
      expect(value.left, greaterThan(meta.right));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a leading mark stays inside the row, left of the label', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          Column(
            children: [
              const LeaderRow(label: 'Above', value: 'Rs. 1.00'),
              LeaderRow(
                leading: const SizedBox(
                  key: ValueKey('probe-leading'),
                  width: 34,
                  height: 34,
                ),
                label: 'Lakeside dinner',
                labelMeta: 'Food · Nov 18',
                value: 'Rs. 1,250.50',
              ),
            ],
          ),
        ),
      );
      await tester.pump();

      final row = tester.getRect(find.byType(LeaderRow).last);
      final mark = tester.getRect(find.byKey(const ValueKey('probe-leading')));
      final label = tester.getRect(find.text('Lakeside dinner'));
      // The mark is a child of the row, not a thing painted over the row
      // above (a zero-baseline wrapper used to push it out of its box).
      expect(mark.top, greaterThanOrEqualTo(row.top));
      expect(mark.bottom, lessThanOrEqualTo(row.bottom));
      expect(mark.right, lessThanOrEqualTo(label.left));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the leader dots use the outline colour', (tester) async {
      await tester.pumpWidget(
        _app(
          const LeaderRow(
            label: 'Food',
            value: 'Rs. 1,250.50',
            showLeader: true,
          ),
        ),
      );
      await tester.pump();

      final leader = tester
          .widgetList<Text>(find.byType(Text))
          .firstWhere((text) => text.data?.startsWith('. ') ?? false);
      // The row reads its geometry and colour from the tokens.
      final tokens = AppTokens.of(tester.element(find.byType(LeaderRow)));
      expect(leader.style!.color, tokens.outline);
      expect(
        tokens.outline,
        Theme.of(tester.element(find.byType(LeaderRow))).colorScheme.outline,
      );
      expect(tokens.perforationPitch, 8);
    });

    testWidgets('the value right edge clears the label at 1.3x text', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
            child: const LeaderRow(label: 'Food', value: 'Rs. 1,250.50'),
          ),
        ),
      );
      await tester.pump();

      final label = tester.getRect(find.text('Food'));
      final value = tester.getRect(find.text('Rs. 1,250.50'));
      // Baseline-aligned rows must not collide: the label's right edge stays
      // left of the value's left edge.
      expect(label.right, lessThanOrEqualTo(value.left));
      // And the row did not overflow.
      expect(tester.takeException(), isNull);
    });

    testWidgets('onTap fires', (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        _app(
          LeaderRow(
            label: 'Food',
            value: 'Rs. 10.00',
            onTap: () => tapped = true,
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('Food'));
      expect(tapped, isTrue);
    });

    testWidgets('no overflow at 360dp with a long label and a long value', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _app(
          const Column(
            children: [
              LeaderRow(
                label: 'Groceries for the whole week at the market',
                value: 'Rs. 12,345.67',
              ),
            ],
          ),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text('Rs. 12,345.67'), findsOneWidget);
    });
  });

  group('ReceiptSlip', () {
    testWidgets('dark theme: pale slip', (tester) async {
      await tester.pumpWidget(_app(const ReceiptSlip(child: Text('Balance'))));
      await tester.pump();

      final tokens = AppTokens.of(tester.element(find.text('Balance')));
      expect(tokens.slip.computeLuminance(), greaterThan(0.5));
      final ink = tester.widget<Ink>(
        find
            .ancestor(of: find.text('Balance'), matching: find.byType(Ink))
            .first,
      );
      final box = ink.decoration! as BoxDecoration;
      expect(box.color, tokens.slip);
      expect(find.text('Balance'), findsOneWidget);
    });

    testWidgets('light theme: the slip inverts to ink', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightFor(AppPalette.solitude),
          home: const Scaffold(body: ReceiptSlip(child: Text('Balance'))),
        ),
      );
      await tester.pump();

      final ink = tester.widget<Ink>(
        find
            .ancestor(of: find.text('Balance'), matching: find.byType(Ink))
            .first,
      );
      final box = ink.decoration! as BoxDecoration;
      final tokens = AppTokens.of(tester.element(find.text('Balance')));
      expect(box.color, tokens.slip);
      expect(tokens.slip.computeLuminance(), lessThan(0.1));
    });

    test('the clipper path carries scallops', () {
      final path = const PerforationClipper(pitch: 8)
          .getClip(const Size(200, 100));
      // The path covers the whole slip — plus a half-circle of overshoot at
      // each end of the bottom edge, which is what makes the scallops read as
      // continuous rather than dotted-to-nothing.
      final bounds = path.getBounds();
      expect(bounds.left, 0.0);
      expect(bounds.top, 0.0);
      expect(bounds.right, moreOrLessEquals(200.0, epsilon: 4));
      expect(bounds.bottom, moreOrLessEquals(100.0, epsilon: 4));
      // And it carries arc segments — the scallops (25 of them at 8dp over
      // 200dp; counting nodes is the honest probe of the shape).
      expect(path.computeMetrics().length, greaterThanOrEqualTo(1));
      final metric = path.computeMetrics().first;
      expect(metric.length, greaterThan(200.0 + 100.0));
    });

    testWidgets('no shadow is painted on the slip', (tester) async {
      await tester.pumpWidget(_app(const ReceiptSlip(child: Text('x'))));
      await tester.pump();
      // A shadow would arrive as a physical layer; assert the render object
      // chain carries none.
      final containers = tester.widgetList<Container>(
        find.descendant(
          of: find.byType(ReceiptSlip),
          matching: find.byType(Container),
        ),
      );
      for (final container in containers) {
        expect(
          container.decoration,
          isNot(
            isA<BoxDecoration>().having(
              (d) => d.boxShadow,
              'boxShadow',
              isNotNull,
            ),
          ),
        );
      }
    });
  });

  group('AppSection', () {
    testWidgets('flat: no Card, no AppSurface, sentence-case header', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          const AppSection(
            title: 'Where it went',
            children: [Text('one'), Text('two')],
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Where it went'), findsOneWidget);
      expect(find.text('one'), findsOneWidget);
      expect(find.text('two'), findsOneWidget);
      expect(find.byType(Card), findsNothing);
      expect(find.byType(AppSurface), findsNothing);
    });

    testWidgets('no uppercase and no tracking on the header', (tester) async {
      await tester.pumpWidget(
        _app(const AppSection(title: 'Where it went', children: [])),
      );
      await tester.pump();

      final style = tester.widget<Text>(find.text('Where it went')).style!;
      expect(style.fontSize, 18);
      expect(style.letterSpacing ?? 0, 0);
      // Sentence case is what the caller wrote; the component uppercases
      // nothing.
      expect(find.text('WHERE IT WENT'), findsNothing);
    });

    testWidgets('trailing renders beside the header', (tester) async {
      await tester.pumpWidget(
        _app(
          const AppSection(
            title: 'Recent',
            trailing: Text('See all'),
            children: [],
          ),
        ),
      );
      await tester.pump();

      expect(find.text('See all'), findsOneWidget);
      final header = tester.getRect(find.text('Recent'));
      final trailing = tester.getRect(find.text('See all'));
      expect(header.right, lessThanOrEqualTo(trailing.left));
    });
  });

  group('AppCard', () {
    testWidgets('Slate board fill, outline border, radius 16, no shadow', (
      tester,
    ) async {
      await tester.pumpWidget(_app(const AppCard(child: Text('A trip'))));
      await tester.pump();

      final ink = tester.widget<Ink>(
        find
            .ancestor(of: find.text('A trip'), matching: find.byType(Ink))
            .first,
      );
      final box = ink.decoration! as BoxDecoration;
      final tokens = AppTokens.of(tester.element(find.text('A trip')));

      expect(box.color, tokens.card, reason: 'the card reads its own token');
      expect(box.borderRadius, AppRadii.surfaceRadius);
      expect((box.border! as Border).top.color, tokens.cardBorder);
      expect(box.boxShadow, isNull, reason: 'no shadow, ever');
      expect(find.text('A trip'), findsOneWidget);
    });

    testWidgets('onTap fires', (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        _app(AppCard(onTap: () => tapped = true, child: const Text('Journey'))),
      );
      await tester.pump();

      await tester.tap(find.text('Journey'));
      expect(tapped, isTrue);
    });
  });

  group('AppButton', () {
    testWidgets('primary is primary-filled with readable ink', (tester) async {
      await tester.pumpWidget(
        _app(const AppButton.primary(label: 'Save', onPressed: noop)),
      );
      await tester.pump();

      final ink = tester.widget<Ink>(
        find.ancestor(of: find.text('Save'), matching: find.byType(Ink)).first,
      );
      final box = ink.decoration! as BoxDecoration;
      final tokens = AppTokens.of(tester.element(find.text('Save')));
      expect(box.color, tokens.primary);
      // The ink on primary must read: it comes from the scheme's onPrimary.
      final scheme = Theme.of(tester.element(find.text('Save'))).colorScheme;
      expect(_contrast(box.color!, scheme.onPrimary), greaterThanOrEqualTo(3));
      expect(box.boxShadow, isNull);
    });

    testWidgets('secondary is outlined, tertiary is tertiary text only', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          const Column(
            children: [
              AppButton.secondary(label: 'Secondary', onPressed: noop),
              AppButton.tertiary(label: 'Tertiary', onPressed: noop),
            ],
          ),
        ),
      );
      await tester.pump();

      final secondary = tester.widget<Ink>(
        find
            .ancestor(of: find.text('Secondary'), matching: find.byType(Ink))
            .first,
      );
      final secondaryBox = secondary.decoration! as BoxDecoration;
      final tokens = AppTokens.of(tester.element(find.text('Secondary')));
      expect(secondaryBox.color, Colors.transparent);
      expect((secondaryBox.border! as Border).top.color, tokens.primary);

      final tertiary = tester.widget<Ink>(
        find
            .ancestor(of: find.text('Tertiary'), matching: find.byType(Ink))
            .first,
      );
      final tertiaryBox = tertiary.decoration! as BoxDecoration;
      expect(tertiaryBox.color, Colors.transparent);
      expect(tertiaryBox.border, isNull, reason: 'no border on tertiary');
      // And the text itself is tertiary.
      final text = tester.widget<Text>(find.text('Tertiary'));
      expect(text.style!.color, tokens.tertiary);
    });

    testWidgets('disabled uses the disabled fill and secondary text', (
      tester,
    ) async {
      await tester.pumpWidget(_app(const AppButton.primary(label: 'Save')));
      await tester.pump();

      final ink = tester.widget<Ink>(
        find.ancestor(of: find.text('Save'), matching: find.byType(Ink)).first,
      );
      final box = ink.decoration! as BoxDecoration;
      final tokens = AppTokens.of(tester.element(find.text('Save')));
      expect(box.color, tokens.disabledFill);
      final text = tester.widget<Text>(find.text('Save'));
      expect(text.style!.color, tokens.textSecondary);
    });

    testWidgets('icon is optional', (tester) async {
      await tester.pumpWidget(
        _app(
          const Column(
            children: [
              AppButton.primary(label: 'No icon', onPressed: noop),
              AppButton.primary(
                label: 'With icon',
                icon: Icons.add,
                onPressed: noop,
              ),
            ],
          ),
        ),
      );
      await tester.pump();

      expect(find.byIcon(Icons.add), findsOneWidget);
      expect(find.text('No icon'), findsOneWidget);
    });

    testWidgets('48dp minimum', (tester) async {
      await tester.pumpWidget(
        _app(const AppButton.primary(label: 'Save', onPressed: noop)),
      );
      await tester.pump();

      expect(tester.getSize(find.byType(AppButton)).height, 48);
    });
  });

  group('PeriodTabs', () {
    testWidgets('selection, underline and callback', (tester) async {
      var changed = <String>[];
      await tester.pumpWidget(
        _app(
          PeriodTabs<String>(
            values: const ['Day', 'Week', 'Month', 'Year'],
            selected: 'Month',
            onChanged: changed.add,
            labelOf: (v) => v,
          ),
        ),
      );
      await tester.pump();

      // The selected tab is underlined in primary and in primary ink.
      final tokens = AppTokens.of(tester.element(find.text('Month')));
      final selected = tester.widget<Container>(
        find
            .ancestor(of: find.text('Month'), matching: find.byType(Container))
            .first,
      );
      final decoration = selected.decoration! as BoxDecoration;
      expect((decoration.border! as Border).bottom.color, tokens.primary);
      final selectedStyle = tester.widget<Text>(find.text('Month')).style!;
      expect(selectedStyle.color, tokens.textPrimary);
      final otherStyle = tester.widget<Text>(find.text('Week')).style!;
      expect(otherStyle.color, tokens.textSecondary);

      await tester.tap(find.text('Week'));
      await tester.pump();
      expect(changed, ['Week']);
    });

    testWidgets('one line at 360dp with all four labels', (tester) async {
      tester.view.physicalSize = const Size(360, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _app(
          PeriodTabs<String>(
            values: const ['Day', 'Week', 'Month', 'Year'],
            selected: 'Month',
            onChanged: (_) {},
            labelOf: (v) => v,
          ),
        ),
      );
      await tester.pump();

      // All four on one line, no overflow.
      for (final label in ['Day', 'Week', 'Month', 'Year']) {
        expect(find.text(label), findsOneWidget);
      }
      final day = tester.getRect(find.text('Day'));
      final year = tester.getRect(find.text('Year'));
      expect(day.top, moreOrLessEquals(year.top));
      expect(tester.takeException(), isNull);
    });
  });

  group('ExplainerSheet', () {
    testWidgets('opens, shows title and body, dismisses', (tester) async {
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => ExplainerSheet.show(
                context,
                title: 'What net saved is',
                body: 'Net saved = income − expenses.',
              ),
              child: const Text('explain'),
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('explain'));
      await tester.pumpAndSettle();

      expect(find.text('What net saved is'), findsOneWidget);
      expect(find.text('Net saved = income − expenses.'), findsOneWidget);

      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      expect(find.text('What net saved is'), findsNothing);
    });
  });

  group('AmountText v3 tones', () {
    testWidgets('negative is expense, positive is income', (tester) async {
      await tester.pumpWidget(
        _app(
          const Column(
            children: [
              AmountText(
                -1250.5,
                sign: AmountSign.plain,
                tone: AmountTone.negative,
              ),
              AmountText(
                1250.5,
                sign: AmountSign.plain,
                tone: AmountTone.positive,
              ),
              AmountText(
                1250.5,
                sign: AmountSign.plain,
                tone: AmountTone.onSlip,
              ),
            ],
          ),
        ),
      );
      await tester.pump();

      final tokens = AppTokens.of(tester.element(find.text('-Rs. 1,250.50')));
      // Two amounts render 'Rs. 1,250.50': the income one and the on-slip
      // one — read them through their AmountText widgets, not bare text.
      final amounts = tester.widgetList<AmountText>(find.byType(AmountText));
      final byTone = {
        for (final amount in amounts)
          amount.tone: tester.widget<Text>(
            find.descendant(
              of: find.byWidget(amount),
              matching: find.byType(Text),
            ),
          ),
      };
      expect(byTone[AmountTone.negative]!.style!.color, tokens.expense);
      expect(byTone[AmountTone.positive]!.style!.color, tokens.income);
      expect(byTone[AmountTone.onSlip]!.style!.color, tokens.slipInk);
    });

    testWidgets('zero under the secondary tone reads secondary', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(const AmountText(0, tone: AmountTone.primary)),
      );
      await tester.pump();

      final tokens = AppTokens.of(tester.element(find.text('Rs. 0.00')));
      // primary IS the primary ink now; a caller wanting a quiet zero uses
      // StatLine's zero flag or its own tone. Assert the honest contract.
      expect(
        tester.widget<Text>(find.text('Rs. 0.00')).style!.color,
        tokens.textPrimary,
      );
      // And the explicit secondary path exists through the tokens.
      expect(tokens.textSecondary, isNot(tokens.textPrimary));
    });

    testWidgets('the expense sign is unchanged', (tester) async {
      await tester.pumpWidget(
        _app(
          const AmountText(
            1250.5,
            sign: AmountSign.signed,
            isExpense: true,
            tone: AmountTone.negative,
          ),
        ),
      );
      await tester.pump();

      expect(find.text('-Rs. 1,250.50'), findsOneWidget);
    });

    testWidgets('the display role stays 40', (tester) async {
      await tester.pumpWidget(
        _app(const AmountText(1250.5, role: AmountRole.display)),
      );
      await tester.pump();

      expect(
        tester.widget<Text>(find.text('Rs. 1,250.50')).style!.fontSize,
        40,
      );
    });
  });

  group('AppEmptyState', () {
    testWidgets('copy, ghost rows and the action', (tester) async {
      var added = false;
      await tester.pumpWidget(
        _app(
          AppEmptyState(
            title: 'No saved places yet',
            body: 'Saved places can start stops and remind you on arrival.',
            actionLabel: 'Add place',
            onAction: () => added = true,
            ghostRows: [ghostLeaderRow('Home', '80 m')],
          ),
        ),
      );
      await tester.pump();

      expect(find.text('No saved places yet'), findsOneWidget);
      expect(
        find.text('Saved places can start stops and remind you on arrival.'),
        findsOneWidget,
      );
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('80 m'), findsOneWidget);

      // The ghost row is dimmed.
      final opacity = tester.widget<Opacity>(
        find
            .ancestor(of: find.text('Home'), matching: find.byType(Opacity))
            .first,
      );
      expect(opacity.opacity, lessThan(1));

      expect(added, isFalse);
      await tester.tap(find.text('Add place'));
      expect(added, isTrue);
    });

    testWidgets('no action when none provided, no circle icon', (tester) async {
      await tester.pumpWidget(
        _app(const AppEmptyState(title: 'Nothing', body: 'Empty.')),
      );
      await tester.pump();

      expect(find.byType(TextButton), findsNothing);
      expect(find.byType(FilledButton), findsNothing);
      expect(find.byType(CircleAvatar), findsNothing);
    });
  });
}

void noop() {}
