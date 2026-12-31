// Opt-in design proofs. Run with flutter test --no-pub test/receipt_choices.dart.
// Uses the live paper cutter, month controls, ledger formatting, and fonts.
// This file has no effect on saved preferences or shipped theme choices.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:daily_companion/screens/transactions/receipt_layout.dart';
import 'package:daily_companion/screens/transactions/receipt_printer.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/widgets/amount_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _Proof extends StatelessWidget {
  const _Proof(this.family, this.sample);
  final AppPalette family;
  final int sample;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    Color mix(Color from, Color to, double amount) =>
        Color.lerp(from, to, amount)!;
    final stock = ReceiptColours.resolve(
      scheme,
      palette: family,
      lightGruvbox: !dark,
    );
    final paper = stock.paper;
    final ink = stock.ink;
    final accent = mix(scheme.primary, ink, .12);
    final emphasis = mix(ink, accent, .62);
    final soft = mix(ink, paper, .18);
    for (final colour in [ink, soft, emphasis]) {
      final ratio =
          (colour.computeLuminance() + .05) / (paper.computeLuminance() + .05);
      expect(
        dark ? ratio : 1 / ratio,
        greaterThanOrEqualTo(4.5),
        reason: '$family $dark',
      );
    }
    final stress = sample >= 2 && sample <= 3;
    final savings = sample == 1;
    final income = stress ? 1234567890.0 : 75000.0;
    final spent = stress
        ? 1234568390.25
        : savings
        ? 67150.50
        : 21010.0;
    final saved = stress
        ? -100.0
        : savings
        ? 10000.0
        : 0.0;
    final total = income - spent - saved;
    final r = ReceiptLayout(
      palette: family,
      paper: paper,
      ink: ink,
      monthSwitcher: Row(
        children: [
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                'December 2026',
                style: AppType.screenTitleOf(context)
                    .copyWith(fontSize: 18, color: ink),
              ),
            ),
          ),
          const SizedBox(width: 8),
          for (final prev in [true, false])
            IconButton(
              onPressed: prev ? () {} : null,
              style: IconButton.styleFrom(
                minimumSize: const Size(48, 48),
                foregroundColor: ink,
                disabledForegroundColor: ink.withValues(alpha: .4),
              ),
              icon: Icon(
                prev ? Icons.chevron_left_rounded : Icons.chevron_right_rounded,
              ),
            ),
        ],
      ),
      netLabel: saved == 0 ? 'This month’s net' : 'After savings',
      net: total,
      symbol: AppFormat.rupeeSymbol,
      entries: stress
          ? '12345 entries'
          : savings
          ? '24 entries'
          : '11 entries',
      through: 'Through 26 Dec',
      rows: [
        ('Income', AppFormat.money(income)),
        ('Spent', '− ${AppFormat.money(spent)}'),
        if (saved != 0)
          (
            stress ? 'From savings' : 'Saved',
            '${saved < 0 ? "+" : "−"} ${AppFormat.money(saved.abs())}',
          ),
      ],
    );
    return Material(color: paper, child: r);
  }
}

ThemeData _theme(AppPalette family, bool dark) {
  if (!dark && family == AppPalette.gruvbox) {
    // Reproduce the light proof canvas. The app can load this roll on a dark screen.
    final base = AppTheme.lightFor(AppPalette.generic);
    return base.copyWith(
      scaffoldBackgroundColor: const Color(0xfff3e8cc),
      colorScheme: base.colorScheme.copyWith(
        primary: const Color(0xff995317),
        surface: const Color(0xffffedbf),
      ),
    );
  }
  return dark ? AppTheme.darkFor(family) : AppTheme.lightFor(family);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final output = Directory(
    Platform.environment['COMPANION_PROOFS'] ?? 'build/receipt_choices',
  );
  setUpAll(() async {
    await output.create(recursive: true);
    for (final f in [
      ('Bricolage', 'assets/fonts/BricolageGrotesque.ttf'),
      ('Doto', 'assets/fonts/Doto.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(f.$1)..addFont(rootBundle.load(f.$2))).load();
    }
    final mono = Platform.environment['COMPANION_MONO'];
    if (mono != null) {
      await (FontLoader('monospace')..addFont(
            File(mono).readAsBytes().then((b) => ByteData.sublistView(b)),
          ))
          .load();
    }
  });
  for (final family in AppPalette.values) {
    for (final dark in [false, true]) {
      final mode = dark ? 'dark' : 'light';
      testWidgets(
        '${family.name} $mode, selected receipt at standard and large type',
        (t) async {
          final oldShadows = debugDisableShadows;
          try {
            debugDisableShadows = false;
            final theme = _theme(family, dark);
            final signal = ValueNotifier(0);
            final key = GlobalKey();
            addTearDown(signal.dispose);
            addTearDown(t.view.resetPhysicalSize);
            addTearDown(t.view.resetDevicePixelRatio);
            t.view.devicePixelRatio = 1;
            final choice = switch (family) {
              AppPalette.fieldbook => 'B',
              AppPalette.tokyonight ||
              AppPalette.rosepine ||
              AppPalette.gruvbox ||
              AppPalette.solitude => 'C',
              _ => 'A',
            };
            for (final sample in [0, 1, 2, 3, 4]) {
              final narrow = sample >= 2;
              t.view.physicalSize = Size(narrow ? 320 : 390, 1000);
              await t.pumpWidget(
                MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: theme,
                  home: Scaffold(
                    body: MediaQuery(
                      data: MediaQueryData(
                        textScaler: TextScaler.linear(
                          sample == 2
                              ? 1.8
                              : sample == 4
                              ? 1.2
                              : 1,
                        ),
                        disableAnimations: true,
                      ),
                      child: RepaintBoundary(
                        key: key,
                        child: ColoredBox(
                          color: theme.scaffoldBackgroundColor,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                            child: ReceiptPrinter(
                              recorded: signal,
                              active: true,
                              child: _Proof(family, sample),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
              await t.pumpAndSettle();
              expect(t.takeException(), isNull);
              final rect = t.getRect(find.byType(_Proof));
              for (final e
                  in find
                      .descendant(
                        of: find.byType(_Proof),
                        matching: find.byType(Text),
                      )
                      .evaluate()) {
                final box = e.renderObject! as RenderBox;
                final start = box.localToGlobal(Offset.zero);
                final end = box.localToGlobal(
                  box.size.bottomRight(Offset.zero),
                );
                expect(start.dx, greaterThanOrEqualTo(rect.left - 1));
                expect(end.dx, lessThanOrEqualTo(rect.right + 1));
                expect(end.dy, lessThanOrEqualTo(rect.bottom - 7));
              }
              expect(
                t.widget<AmountText>(find.byType(AmountText)).value,
                [53990, -2150.50, -400.25, -400.25, 53990][sample],
              );
              if (narrow) continue;
              await t.runAsync(() async {
                final boundary =
                    key.currentContext!.findRenderObject()!
                        as RenderRepaintBoundary;
                final frame = await boundary.toImage(pixelRatio: 2);
                try {
                  final bytes = await frame.toByteData(
                    format: ui.ImageByteFormat.png,
                  );
                  await File(
                    '${output.path}/${family.name}-$mode-$choice-$sample.png',
                  ).writeAsBytes(Uint8List.sublistView(bytes!));
                } finally {
                  frame.dispose();
                }
              });
            }
          } finally {
            debugDisableShadows = oldShadows;
          }
        },
      );
    }
  }
}
