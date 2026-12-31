import 'package:flutter/material.dart';

import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/widgets/figure_text.dart';

/// How much of a direction an amount states by itself.
enum AmountSign {
  /// As recorded: a negative value carries its minus, a positive one does not.
  plain,

  /// Always says the direction: `+Rs. 500.00` or `-Rs. 500.00`.
  signed,
}

/// Where on the screen the amount sits, which decides its size.
enum AmountRole {
  /// The one big figure on a screen: a hero, a headline balance. 40px.
  display,

  /// A card's headline figure: the month's net. 36px.
  card,

  /// A ledger row's trailing value. 16px, medium weight.
  row,

  /// An amount inside a sentence or a summary line. 14px, medium weight.
  inline,

  /// A ledger row's trailing value in the standard transaction row: 15px,
  /// bold, on the row's reading line. Overview's plain columns and the journey
  /// ledger share it.
  transaction,

  /// The Transactions ledger's row amount: 14px, medium weight.
  ledger,

  /// A day header's total in the ledger: 16px, bold.
  dayTotal,

  /// A month card's direction figure: 17px, semibold. The Overview card's
  /// Spent and Income columns read one step above a row and below the
  /// headline.
  metric,
}

/// What the colour says about the amount.
enum AmountTone {
  /// Ordinary money: the surface's own foreground.
  primary,

  /// Money kept: income, savings ahead of a goal. income on the slip — money
  /// IN is one of the three semantic pigments, never decoration.
  positive,

  /// Money over a line: an overspent budget, a breached limit.
  overLimit,

  /// Money on the accent fill: the hero's ink, not the page's. The only tone
  /// that reads a different role than the surface it sits on.
  onAccent,

  /// Money OUT: expense on the slip. Only for amounts that ARE outflows — the
  /// caller states it, the tone does not guess.
  negative,

  /// Money printed on the slip: slip-ink, whatever brightness the slip is.
  onSlip,

  /// Money OUT printed on the slip. The dark-surface vermilion is a light
  /// pigment (2.51:1 on bone); this resolves [AppTokens.slipNegative],
  /// which clears 4.5 on the paper in both brightnesses.
  onSlipNegative,

  /// Money IN printed on the slip: [AppTokens.slipPositive], the slip-side
  /// twin of income.
  onSlipPositive,
}

/// An amount, written by the ONE formatting path and styled by tokens.
///
/// Every amount the app shows goes through [AppFormat.money] or
/// [AppFormat.signedMoney]; a component that formats by hand makes a second
/// source of truth about how money reads, and the two drift. The role picks
/// the size, the tone picks the colour, and every one of them carries tabular
/// figures — an amount must not change width as it counts.
class AmountText extends StatelessWidget {
  const AmountText(
    this.value, {
    super.key,
    this.sign = AmountSign.plain,
    this.role = AmountRole.row,
    this.tone = AmountTone.primary,
    this.color,
    this.symbol = AppFormat.rupeeSymbol,
    this.isExpense,
    this.maxLines = 1,
  });

  final double value;
  final AmountSign sign;
  final AmountRole role;
  final AmountTone tone;

  /// An explicit ink that wins over [tone].
  ///
  /// The board assigns some figures a role colour that is not a semantic
  /// expense/income token (Overview's Spent is [DesignRoles.accent], Income is
  /// [DesignRoles.green]). Applied after the tone switch so the tone still owns
  /// the default, and every type/size/tabular decision is unchanged.
  final Color? color;
  final String symbol;

  /// An amount is one line by default: money wrapped as `-Rs.` / `1,250.50`
  /// reads as two numbers. A caller can raise it for a deliberate multi-line
  /// figure; the default ellipsizes rather than wraps.
  final int maxLines;

  /// Which way the money went, for the signed form. Null falls back to the
  /// value's own sign — right for a balance, wrong for a positive EXPENSE:
  /// the ledger records an outflow the amount does not carry a sign for, so
  /// the caller states the direction and the widget does not guess.
  final bool? isExpense;

  /// The words on screen, decided once.
  String get _formatted => sign == AmountSign.signed
      ? AppFormat.signedMoney(
          value.abs(),
          isExpense: isExpense ?? value < 0,
          symbol: symbol,
        )
      : AppFormat.money(value, symbol: symbol);

  TextStyle _style(ColorScheme scheme, BuildContext context) {
    final tokens = AppTokens.of(context);
    final base = switch (role) {
      AmountRole.display => AppType.displayFigure(
        scheme,
        family: tokens.displayFamily,
      ),
      AmountRole.card => AppType.cardFigure(
        scheme,
        family: tokens.displayFamily,
      ),
      AmountRole.row => AppType.rowTitle(scheme),
      AmountRole.inline => AppType.body(scheme),
      AmountRole.transaction => AppType.body(
        scheme,
      ).copyWith(fontWeight: FontWeight.w700),
      AmountRole.ledger => AppType.body(
        scheme,
      ).copyWith(fontSize: 14, fontWeight: FontWeight.w500),
      AmountRole.dayTotal => AppType.body(
        scheme,
      ).copyWith(fontSize: 16, fontWeight: FontWeight.w700),
      AmountRole.metric => AppType.body(
        scheme,
      ).copyWith(fontSize: 17, fontWeight: FontWeight.w600),
    };
    return base
        .copyWith(fontFeatures: AppType.tabularFigures)
        .copyWith(
          fontWeight: role == AmountRole.display || role == AmountRole.card
              ? (tokens.isDot ? FontWeight.w900 : FontWeight.w700)
              : null,
          color:
              color ??
              switch (tone) {
                AmountTone.primary => tokens.textPrimary,
                AmountTone.positive => tokens.income,
                AmountTone.overLimit => scheme.error,
                AmountTone.onAccent => scheme.onPrimaryContainer,
                AmountTone.negative => tokens.expense,
                AmountTone.onSlip => tokens.slipInk,
                AmountTone.onSlipNegative => tokens.slipNegative,
                AmountTone.onSlipPositive => tokens.slipPositive,
              },
        );
  }

  @override
  Widget build(BuildContext context) {
    // ONE semantic node with the currency string as its label. Without this a
    // screen reader can descend into the Text and read the symbol and the
    // grouping punctuation separately; money should be announced as one
    // amount, the same words sighted users see.
    final tokens = AppTokens.of(context);
    final style = _style(Theme.of(context).colorScheme, context);
    // Dot's display face draws "." as a four-dot cross; the figure hands its
    // punctuation to Bricolage. Other families keep the plain Text path.
    final text = tokens.isDot
        ? FigureText(
            _formatted,
            style: style,
            maxLines: maxLines,
            overflow: TextOverflow.ellipsis,
          )
        : Text(
            _formatted,
            style: style,
            maxLines: maxLines,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
          );
    final isLarge = role == AmountRole.display || role == AmountRole.card;
    // Doto is a wide dot matrix. At 1.6x a hero figure is wider than the card,
    // so scale that one figure down instead of cutting the number off. Every
    // other face keeps its existing layout.
    final child = isLarge && tokens.displayFamily == 'Doto'
        ? FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: text,
          )
        : text;

    return Semantics(label: _formatted, excludeSemantics: true, child: child);
  }
}
