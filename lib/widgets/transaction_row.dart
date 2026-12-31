import 'package:flutter/material.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/services/app_haptics.dart';
import 'package:daily_companion/theme/app_chart_colors.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/theme/design_roles.dart';
import 'package:daily_companion/widgets/amount_text.dart';
import 'package:daily_companion/widgets/press_scale.dart';

/// The app's one transaction row.
///
/// A 34dp category tile, the title and its meta on two quiet lines, and the
/// signed amount at the right edge. There is no dotted leader and no baseline
/// pairing here: a list of records reads as a list, and the dots belong to the
/// money slip alone.
///
/// Transactions, Overview's Recent list, search results and Trash all render
/// THIS widget, so the width, the tile, the type and the amount cannot drift
/// between four surfaces that show the same record.
class TransactionRow extends StatelessWidget {
  const TransactionRow({
    super.key,
    required this.transaction,
    required this.currencySymbol,
    required this.title,
    required this.meta,
    this.onTap,
    this.amountTone,
    this.surfaceTier,
    this.surface,
    this.actions,
    this.trailing,
    this.endAction,
    this.horizontalPadding = AppSpacing.md,
  });

  final Transaction transaction;
  final String currencySymbol;

  /// The row's reading line: a real description, or the category when the
  /// description is empty.
  final String title;

  /// The second line: category, time, place or date. Written by the caller
  /// because each surface shows the facts it is responsible for, and none of
  /// them puts a middle dot between them.
  final String meta;

  final VoidCallback? onTap;

  /// The amount's tone. Null follows the record's direction: income is
  /// positive, an expense is negative, a zero is neutral.
  final AmountTone? amountTone;

  /// The surface the category tint is resolved against. Defaults to the
  /// scaffold's page.
  final AppSurfaceTier? surfaceTier;
  final Color? surface;

  /// Extra controls under the row, a second line of its own.
  ///
  /// Trash used to put Restore / Delete forever here. A control that acts on
  /// the row belongs on the row's own line, so it now passes [trailing]; this
  /// slot stays for anything that genuinely needs the line below.
  final Widget? actions;

  /// Controls in the row's trailing corner, under the amount.
  ///
  /// Used by Trash for its Restore and overflow menu, which are the row's
  /// actions and should not read as a separate block under it. They share the
  /// amount's column rather than sitting beside it: a phone row cannot hold a
  /// title, a real amount and two controls side by side without truncating
  /// one of them.
  final Widget? trailing;

  /// A control at the row's FAR right, after the amount column.
  ///
  /// [trailing] shares the amount's column and sits under it. This slot is for
  /// the one control that must not compete with money for the same edge — Trash
  /// puts its overflow here — so the amount and its verb stay right-aligned
  /// while the overflow keeps the outside edge.
  final Widget? endAction;

  /// The row's own horizontal inset, 16dp by default.
  ///
  /// A lifted row (a dialog, a card, a page list that is already padded) has
  /// its content edge decided by an ancestor, and the default inset would then
  /// stand the category tile 16dp inside the line every other block starts on.
  /// Callers in that position pass 0; nothing else changes.
  final double horizontalPadding;

  /// The row's fixed height at normal text sizes. Two single-line texts and
  /// the 34dp tile all fit inside 54 with room to centre. The 54dp row keeps
  /// the 48dp minimum tap target.
  static const double rowHeight = 54;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);
    final categoryMeta = transaction.categoryMeta;
    // HOW IT WAS PAID, on the row that was paid that way. Central on purpose:
    // every surface that renders this row gets the tag, and none of them can
    // forget it or print it twice. Cash is the ordinary case and says nothing.
    final metaLine = transaction.paymentMethod == PaymentMethod.online
        ? (meta.trim().isEmpty ? 'Online' : '$meta, Online')
        : meta;
    final tint = AppCategorySurfaces.on(
      categoryMeta,
      scheme,
      tier: surfaceTier,
      page: surface ?? Theme.of(context).scaffoldBackgroundColor,
    );

    final titleBlock = Expanded(
      // 12dp of air between the reading line and the money. The gap
      // is INSIDE the flexible child, so the title (not the amount)
      // is the thing that ellipsizes.
      child: Padding(
        padding: const EdgeInsets.only(right: AppSpacing.sm),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'Bricolage',
                fontSize: 15,
                fontWeight: FontWeight.w600,
                fontVariations: [FontVariation('wght', 600)],
                leadingDistribution: TextLeadingDistribution.even,
              ).copyWith(color: scheme.onSurface),
            ),
            const SizedBox(height: 2),
            Text(
              metaLine,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppType.meta(scheme).copyWith(color: tokens.textSecondary),
            ),
          ],
        ),
      ),
    );

    Widget amountColumn(double amountWidth) => ConstrainedBox(
      constraints: BoxConstraints(maxWidth: amountWidth),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerRight,
        child: _amount(context),
      ),
    );

    final body = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: rowHeight),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: tint.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(AppRadii.control),
              ),
              child: Icon(categoryMeta.icon, size: 18, color: tint),
            ),
            const SizedBox(width: AppSpacing.sm),
            if (endAction != null && trailing == null)
              // Measure after the tile and menu get their real widths. Next
              // to Add, the remaining space can be less than the 160dp cap.
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    // Leave a third for the title and its gap on narrow rows.
                    final cap = (constraints.maxWidth * 2 / 3).clamp(
                      0.0,
                      160.0,
                    );
                    return Row(children: [titleBlock, amountColumn(cap)]);
                  },
                ),
              )
            else ...[
              titleBlock,
              if (trailing == null)
                amountColumn(160)
              else
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [_amount(context), trailing!],
                ),
            ],
            // After the amount column, so the overflow owns the row's outside
            // edge and the money keeps its own right-aligned column.
            ?endAction,
          ],
        ),
      ),
    );

    final tap = onTap;
    final row = tap == null
        ? body
        : PressScale(
            child: InkWell(
              borderRadius: BorderRadius.circular(AppRadii.control),
              onTap: () {
                AppHaptics.tap();
                tap();
              },
              child: body,
            ),
          );

    if (actions == null) return row;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row,
        Padding(
          padding: const EdgeInsets.only(
            left: AppSpacing.md,
            right: AppSpacing.xxs,
            bottom: AppSpacing.xxs,
          ),
          child: Align(alignment: Alignment.centerRight, child: actions),
        ),
      ],
    );
  }

  Widget _amount(BuildContext context) {
    // A row carries the currency it was written in. Aggregates (a day total, a
    // summary line) keep the current mark, because those describe rows from
    // more than one currency era. Falling back to displaySymbol alone missed
    // rows that store a currency CODE without a legacy mark, and printed the
    // wrong symbol on the ledger.
    return AmountText(
      transaction.amount,
      sign: AmountSign.signed,
      role: AmountRole.ledger,
      tone: amountTone ?? _defaultTone(),
      color: amountTone == null && transaction.amount != 0
          ? _signedInk(context, transaction.isIncome)
          : null,
      symbol: transaction.currencySymbolOr(currencySymbol),
      isExpense: transaction.isExpense,
    );
  }

  AmountTone _defaultTone() {
    if (transaction.isIncome) return AmountTone.positive;
    if (transaction.amount == 0) return AmountTone.primary;
    return AmountTone.negative;
  }
}

/// The day header above a group of transaction rows.
///
/// The date on the left in 13/500 and the day's signed NET on the right in
/// 16/700 — expenses negative, income positive, so the figure agrees with the
/// rows under it. A full-width hairline under the row closes the day as a
/// group. A zero day carries no sign and ordinary ink. No leader: the header
/// states two facts, it does not price a label.
class TransactionDayHeader extends StatelessWidget {
  const TransactionDayHeader({
    super.key,
    required this.label,
    required this.total,
    required this.currencySymbol,
    this.additionalTotals = const [],
    this.horizontalPadding = AppSpacing.md,
  });

  final String label;

  /// Signed net of the visible rows for this day: expense negative, income
  /// positive. Exactly zero prints without a sign.
  final double total;
  final String currencySymbol;
  final List<({double amount, String symbol})> additionalTotals;
  final double horizontalPadding;

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);

    return Container(
      key: const ValueKey('day-header-rule'),
      constraints: const BoxConstraints(minHeight: 38),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: roles.line)),
      ),
      padding: EdgeInsets.symmetric(
        horizontal: horizontalPadding,
        vertical: AppSpacing.xs,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Bricolage',
                fontSize: 13,
                fontWeight: FontWeight.w500,
                fontVariations: const [FontVariation('wght', 500)],
                color: roles.sub,
                leadingDistribution: TextLeadingDistribution.even,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          // The money gets a bounded slot and scales down rather than
          // pushing the row past its edge at a large system font. The date
          // keeps its ellipsis; a header that overflowed printed a stripe
          // across the ledger instead of the day's net.
          Flexible(
            fit: FlexFit.tight,
            child: Align(
              alignment: Alignment.centerRight,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  _netAmount(context, total, currencySymbol),
                  for (final entry in additionalTotals)
                    _netAmount(context, entry.amount, entry.symbol),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _netAmount(BuildContext context, double amount, String symbol) =>
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerRight,
        child: AmountText(
          amount,
          sign: amount == 0 ? AmountSign.plain : AmountSign.signed,
          isExpense: amount < 0,
          role: AmountRole.dayTotal,
          color: amount == 0 ? null : _signedInk(context, amount > 0),
          tone: amount == 0
              ? AmountTone.primary
              : amount < 0
              ? AmountTone.negative
              : AmountTone.positive,
          symbol: symbol,
        ),
      );
}

Color _signedInk(BuildContext context, bool income) {
  final tokens = AppTokens.of(context);
  final tone = income ? tokens.income : tokens.expense;
  final hue = HSLColor.fromColor(tone).hue;
  if (income && hue >= 90 && hue <= 169 ||
      !income && (hue < 20 || hue >= 345)) {
    return tone;
  }
  final dark = Theme.of(context).brightness == Brightness.dark;
  if (income) return dark ? const Color(0xff82dfad) : const Color(0xff107042);
  return dark ? const Color(0xffff9d92) : const Color(0xffb32d26);
}
