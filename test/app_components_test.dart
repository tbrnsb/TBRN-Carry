import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/transactions/add_expense_sheet.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/widgets/amount_text.dart';
import 'package:daily_companion/widgets/app_section.dart';
import 'package:daily_companion/widgets/leader_row.dart';
import 'package:daily_companion/widgets/receipt_slip.dart';

import 'transactions_hidden_save_test.dart' show settleUi, useTallPhone;
import 'visual_smoke_test.dart' show initTestStorage;

/// The component contract on the Solitude tokens: slip, leaders, contrast and
/// the theme's component values.
///
/// Every assertion is against a MEASURED value or a rendered widget, not a
/// doc comment: the slip's edge is probed with `Path.contains`, the money
/// colours are measured, and the theme's component values are resolved the way
/// a `Switch` or a `TextField` resolves them.

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final lighter = la > lb ? la : lb;
  final darker = la > lb ? lb : la;
  return (lighter + 0.05) / (darker + 0.05);
}

Widget _app(Widget child, {Brightness brightness = Brightness.dark}) =>
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: brightness == Brightness.dark
          ? AppTheme.darkFor(AppPalette.solitude)
          : AppTheme.lightFor(AppPalette.solitude),
      home: Scaffold(body: child),
    );

AppTokens _tokens(AppPaletteSpec spec, Brightness brightness) {
  final theme = brightness == Brightness.dark
      ? AppTheme.darkFor(spec.palette)
      : AppTheme.lightFor(spec.palette);
  return AppTokens.forSpec(spec, theme.colorScheme);
}

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  group('the slip edge is actually cut', () {
    test('the clipper bites scallops up into the paper', () {
      const size = Size(200, 100);
      final path = const PerforationClipper(pitch: 8, radius: 6).getClip(size);

      // The path covers the paper: a point in the middle, near the top, is in.
      expect(path.contains(const Offset(100, 10)), isTrue);
      expect(path.contains(const Offset(100, 50)), isTrue);
      // The scallop centre of the last complete bite sits at x=196, reaching
      // 4dp up from the bottom edge. Points inside that semicircle are NOT in
      // the clip — that is the cut. A straight bottom edge would contain
      // them, which is exactly what the plain rounded rectangle did before.
      expect(path.contains(const Offset(196, 97)), isFalse);
      expect(path.contains(const Offset(196, 99)), isFalse);
      // ...and the paper between two scallops (x=192 is the seam at 8dp
      // pitch), 3dp above the edge, is still paper.
      expect(path.contains(const Offset(192, 97)), isTrue);

      // The bounds still reach the box's bottom edge (the scallops cut INTO
      // it rather than hanging below it).
      final bounds = path.getBounds();
      expect(bounds.left, 0);
      expect(bounds.top, 0);
      expect(bounds.right, moreOrLessEquals(200, epsilon: 0.01));
      expect(bounds.bottom, moreOrLessEquals(100, epsilon: 0.01));
    });

    test('the clipper rounds the top corners it clips to', () {
      final path = const PerforationClipper(
        pitch: 8,
        radius: 6,
      ).getClip(const Size(200, 100));
      // A square corner would contain (0,0); a 6dp round corner does not.
      expect(path.contains(const Offset(0.2, 0.2)), isFalse);
      expect(path.contains(const Offset(3, 3)), isTrue);
    });

    for (final brightness in Brightness.values) {
      testWidgets('${brightness.name}: ClipPath, radius 6, padding 20', (
        tester,
      ) async {
        await tester.pumpWidget(
          _app(
            const ReceiptSlip(child: Text('Balance')),
            brightness: brightness,
          ),
        );
        await tester.pump();

        // The slip is CLIPPED — the perforation is a clip, not a decoration
        // the framework may ignore — and the clip is ABOVE the Ink's own
        // Material, so the fill is painted inside it (an Ink under a page
        // Material paints in the page's layer and escapes the clip).
        final perforation = find.byWidgetPredicate(
          (widget) =>
              widget is ClipPath && widget.clipper is PerforationClipper,
        );
        expect(perforation, findsOneWidget);
        expect(
          find.ancestor(of: find.byType(Ink), matching: perforation),
          findsOneWidget,
        );
        expect(
          find.descendant(of: perforation, matching: find.byType(Material)),
          findsOneWidget,
          reason: 'the Ink must paint on a Material inside the clip',
        );
        final clipper =
            tester.widget<ClipPath>(perforation).clipper as PerforationClipper;
        expect(clipper.pitch, 8);
        expect(clipper.radius, 6);

        final ink = tester.widget<Ink>(find.byType(Ink));
        final decoration = ink.decoration! as BoxDecoration;
        expect(
          decoration.borderRadius,
          BorderRadius.circular(6),
          reason: 'slip radius is 6 in both brightnesses',
        );
        expect(decoration.boxShadow, isNull);

        // One content padding, 20 all round: the balance and every leader
        // share the same left edge.
        expect(ReceiptSlip.contentPadding, 20);
        final pads = tester
            .widgetList<Padding>(
              find.descendant(
                of: find.byType(ReceiptSlip),
                matching: find.byType(Padding),
              ),
            )
            .map((pad) => pad.padding);
        expect(pads, contains(const EdgeInsets.all(20)));
      });
    }

    testWidgets('an on-slip leader starts at the slip edge', (tester) async {
      await tester.pumpWidget(
        _app(
          const ReceiptSlip(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Balance', key: ValueKey('slip-balance-label')),
                LeaderRow(label: 'Spent', value: 'Rs. 10.00', onSlip: true),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      final balance = tester.getRect(
        find.byKey(const ValueKey('slip-balance-label')),
      );
      final label = tester.getRect(find.text('Spent'));
      expect(label.left, closeTo(balance.left, 0.01));
    });
  });

  group('slip money is AA on the paper', () {
    for (final (name, spec, brightness) in [
      ('dark', AppPalettes.solitudeDark, Brightness.dark),
      ('light', AppPalettes.solitudeLight, Brightness.light),
    ]) {
      test('$name: both pigments clear 4.5:1 on the slip', () {
        final tokens = _tokens(spec, brightness);
        expect(
          _contrast(tokens.slipNegative, tokens.slip),
          greaterThanOrEqualTo(4.5),
          reason: '$name slipNegative is money-out text on the paper',
        );
        expect(
          _contrast(tokens.slipPositive, tokens.slip),
          greaterThanOrEqualTo(4.5),
          reason: '$name slipPositive is money-in text on the paper',
        );
      });
    }

    test('the slip pigments are re-graded, not the page pigments', () {
      final tokens = _tokens(AppPalettes.solitudeDark, Brightness.dark);
      // The page expense/income are tuned for the dark board and cannot be
      // printed on a pale slip, so the slip twin is a different colour that
      // clears AA.
      expect(_contrast(tokens.expense, tokens.slip), lessThan(4.5));
      expect(tokens.slipNegative, isNot(tokens.expense));
      expect(tokens.slipPositive, isNot(tokens.income));
      expect(
        _contrast(tokens.slipNegative, tokens.slip),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrast(tokens.slipPositive, tokens.slip),
        greaterThanOrEqualTo(4.5),
      );
    });

    testWidgets('the tones resolve to the slip tokens', (tester) async {
      late AppTokens tokens;
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) {
              tokens = AppTokens.of(context);
              return const Column(
                children: [
                  AmountText(
                    10,
                    key: ValueKey('slip-out'),
                    tone: AmountTone.onSlipNegative,
                  ),
                  AmountText(
                    10,
                    key: ValueKey('slip-in'),
                    tone: AmountTone.onSlipPositive,
                  ),
                ],
              );
            },
          ),
        ),
      );
      await tester.pump();

      final out = tester.widget<Text>(
        find.descendant(
          of: find.byKey(const ValueKey('slip-out')),
          matching: find.byType(Text),
        ),
      );
      final incoming = tester.widget<Text>(
        find.descendant(
          of: find.byKey(const ValueKey('slip-in')),
          matching: find.byType(Text),
        ),
      );
      expect(out.style!.color, tokens.slipNegative);
      expect(incoming.style!.color, tokens.slipPositive);
    });
  });

  group('the off switch is visible', () {
    final theme = AppTheme.darkFor(AppPalette.solitude);
    final tokens = AppTokens.forSpec(
      AppPalettes.solitudeDark,
      theme.colorScheme,
    );
    final switchTheme = theme.switchTheme;

    test('off: transparent track, 1.5px textSecondary outline, thumb', () {
      expect(switchTheme.trackColor!.resolve({}), Colors.transparent);
      expect(switchTheme.trackOutlineColor!.resolve({}), tokens.textSecondary);
      expect(switchTheme.trackOutlineWidth!.resolve({}), 1.5);
      expect(switchTheme.thumbColor!.resolve({}), tokens.textSecondary);
      // And the off outline is not the invisible border token: measured
      // against the card, it clears the 3:1 non-text floor.
      expect(
        _contrast(tokens.textSecondary, tokens.card),
        greaterThanOrEqualTo(3.0),
      );
    });

    test('on: primary track with the fill\'s own ink on the thumb', () {
      expect(
        switchTheme.trackColor!.resolve({WidgetState.selected}),
        tokens.primary,
      );
      expect(
        switchTheme.thumbColor!.resolve({WidgetState.selected}),
        theme.colorScheme.onPrimary,
      );
      expect(
        _contrast(theme.colorScheme.onPrimary, tokens.primary),
        greaterThanOrEqualTo(3.0),
      );
    });

    testWidgets('a plain Switch inherits the theme values', (tester) async {
      final handle = GlobalKey();
      await tester.pumpWidget(
        _app(
          Center(
            child: Switch(key: handle, value: false, onChanged: (_) {}),
          ),
        ),
      );
      await tester.pump();

      final context = tester.element(find.byKey(handle));
      final resolved = Theme.of(context).switchTheme;
      expect(resolved.thumbColor!.resolve({}), tokens.textSecondary);
      expect(resolved.trackOutlineColor!.resolve({}), tokens.textSecondary);
    });
  });

  group('the type scale is readable', () {
    final scheme = AppTheme.darkFor(AppPalette.solitude).colorScheme;

    test('label is 13/w600 and meta is 13/w500', () {
      final label = AppType.label(scheme);
      expect(label.fontSize, 13);
      expect(label.fontWeight, FontWeight.w600);
      final meta = AppType.meta(scheme);
      expect(meta.fontSize, 13);
      expect(meta.fontWeight, FontWeight.w500);
    });

    testWidgets('a section header is at least 13', (tester) async {
      await tester.pumpWidget(
        _app(const AppSection(title: 'Where it went', children: [])),
      );
      await tester.pump();
      final style = tester.widget<Text>(find.text('Where it went')).style!;
      expect(style.fontSize, greaterThanOrEqualTo(13));
    });

    test('the metadata tone is the scheme role and clears 4.5 everywhere', () {
      final tokens = _tokens(AppPalettes.solitudeDark, Brightness.dark);
      expect(tokens.textSecondary, scheme.onSurfaceVariant);
      for (final surface in [
        AppPalettes.solitudeDark.background,
        AppPalettes.solitudeDark.surfaceLow,
        AppPalettes.solitudeDark.surfaceMid,
        AppPalettes.solitudeDark.surfaceHigh,
        AppPalettes.solitudeDark.surfaceHighest,
        AppPalettes.solitudeDark.container,
      ]) {
        expect(
          _contrast(scheme.onSurfaceVariant, surface),
          greaterThanOrEqualTo(4.5),
          reason: 'metadata on $surface',
        );
      }
    });

    testWidgets('rendered meta text reads the secondary tone at AA', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(const LeaderRow(label: 'Lunch', labelMeta: 'Food · Nov 18')),
      );
      await tester.pump();

      final meta = tester.widget<Text>(find.text('Food · Nov 18'));
      final tokens = AppTokens.of(tester.element(find.text('Lunch')));
      expect(meta.style!.color, tokens.textSecondary);
      expect(
        _contrast(meta.style!.color!, tokens.card),
        greaterThanOrEqualTo(4.5),
      );
    });

    testWidgets('a leader label is the primary ink', (tester) async {
      await tester.pumpWidget(
        _app(const LeaderRow(label: 'Yesterday', value: 'Rs. 10.00')),
      );
      await tester.pump();

      final tokens = AppTokens.of(tester.element(find.text('Yesterday')));
      final label = tester.widget<Text>(find.text('Yesterday'));
      expect(label.style!.color, tokens.textPrimary);
      expect(
        _contrast(tokens.textPrimary, tokens.card),
        greaterThanOrEqualTo(4.5),
      );
    });
  });

  group('the field is a field', () {
    final theme = AppTheme.darkFor(AppPalette.solitude);
    final tokens = AppTokens.forSpec(
      AppPalettes.solitudeDark,
      theme.colorScheme,
    );
    final input = theme.inputDecorationTheme;

    test('fill, 1px outline, primary focus and radius 12 come from tokens', () {
      expect(tokens.field, theme.colorScheme.surfaceContainerHigh);
      expect(input.fillColor, tokens.field);
      final enabled = input.enabledBorder! as OutlineInputBorder;
      expect(enabled.borderSide.color, tokens.cardBorder);
      expect(enabled.borderSide.width, 1);
      expect(enabled.borderRadius, BorderRadius.circular(12));
      final focused = input.focusedBorder! as OutlineInputBorder;
      expect(focused.borderSide.color, tokens.primary);
      expect(focused.borderRadius, BorderRadius.circular(12));
      // The hint is the secondary tone, not a 50%-dimmed duplicate.
      expect(input.hintStyle!.color, tokens.textSecondary);
    });

    testWidgets('a TextField resolves that decoration', (tester) async {
      await tester.pumpWidget(
        _app(const TextField(decoration: InputDecoration(hintText: 'Name'))),
      );
      await tester.pump();
      final context = tester.element(find.byType(TextField));
      final resolved = Theme.of(context).inputDecorationTheme;
      expect(resolved.fillColor, tokens.field);
      expect(
        (resolved.enabledBorder! as OutlineInputBorder).borderSide.color,
        tokens.cardBorder,
      );
    });
  });

  group('the add-expense amount field', () {
    testWidgets('hint in secondary, typed amount in primary at display size', (
      tester,
    ) async {
      useTallPhone(tester);
      final transactions = TransactionProvider();
      await transactions.initialize();
      final settings = (await tester.runAsync(() async {
        final s = SettingsProvider();
        await s.load();
        return s;
      }))!;

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<TransactionProvider>.value(
              value: transactions,
            ),
            ChangeNotifierProvider(create: (_) => LocationProvider()),
            ChangeNotifierProvider(create: (_) => JourneyProvider()),
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.darkFor(AppPalette.solitude),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () => AddExpenseSheet.show(context),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await settleUi(tester);
      await tester.tap(find.text('open'));
      await settleUi(tester);

      final tokens = AppTokens.of(tester.element(find.text('Add expense')));
      final amountField = find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.hintText == '0.00',
      );
      expect(amountField, findsOneWidget);

      final field = tester.widget<TextField>(amountField);
      expect(field.style!.fontSize, 32, reason: 'display size');
      expect(field.style!.color, tokens.textPrimary);
      expect(field.decoration!.hintStyle!.color, tokens.textSecondary);
      expect(field.decoration!.hintStyle!.fontSize, 32);

      // Empty: the rendered editable text is the hint, painted secondary.
      expect(
        tester
            .widget<EditableText>(
              find.descendant(
                of: amountField,
                matching: find.byType(EditableText),
              ),
            )
            .style
            .color,
        tokens.textPrimary,
      );

      await tester.enterText(amountField, '1250.50');
      await settleUi(tester);
      final editable = tester.widget<EditableText>(
        find.descendant(of: amountField, matching: find.byType(EditableText)),
      );
      expect(editable.style.color, tokens.textPrimary);
      expect(editable.style.fontSize, 32);
      expect(tester.takeException(), isNull);
    });
  });

  group('tertiary actions are tertiary', () {
    final theme = AppTheme.darkFor(AppPalette.solitude);
    final tokens = AppTokens.forSpec(
      AppPalettes.solitudeDark,
      theme.colorScheme,
    );

    test('the global TextButton is tertiary, not primary', () {
      final foreground = theme.textButtonTheme.style!.foregroundColor!.resolve(
        {},
      );
      expect(foreground, tokens.tertiary);
      expect(foreground, isNot(tokens.primary));
    });

    testWidgets('a bare TextButton paints tertiary', (tester) async {
      await tester.pumpWidget(
        _app(TextButton(onPressed: () {}, child: const Text('See all'))),
      );
      await tester.pump();
      final button = tester.widget<Text>(find.text('See all'));
      expect(button.style?.color, isNull); // inherited from the theme...
      final rendered = DefaultTextStyle.of(
        tester.element(find.text('See all')),
      );
      expect(rendered.style.color, tokens.tertiary);
    });
  });

  group('the floating action is a primary fill', () {
    test('primary fill with onPrimary ink', () {
      final theme = AppTheme.darkFor(AppPalette.solitude);
      final tokens = AppTokens.forSpec(
        AppPalettes.solitudeDark,
        theme.colorScheme,
      );
      expect(theme.floatingActionButtonTheme.backgroundColor, tokens.primary);
      expect(
        theme.floatingActionButtonTheme.foregroundColor,
        theme.colorScheme.onPrimary,
      );
    });

    testWidgets('an extended FAB is painted primary', (tester) async {
      final theme = AppTheme.darkFor(AppPalette.solitude);
      final tokens = AppTokens.forSpec(
        AppPalettes.solitudeDark,
        theme.colorScheme,
      );
      await tester.pumpWidget(
        _app(
          Center(
            child: FloatingActionButton.extended(
              onPressed: () {},
              icon: const Icon(Icons.add_rounded),
              label: const Text('New pack'),
            ),
          ),
        ),
      );
      await tester.pump();

      final material = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(FloatingActionButton),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(material.color, tokens.primary);
    });
  });
}
