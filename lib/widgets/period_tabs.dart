import 'package:flutter/material.dart';

import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';

/// A text-tab row: the selected tab carries a primary underline and primary
/// ink; the rest sit in the secondary tone.
///
/// The v3 replacement for segmented controls. The labels are FULL words — the
/// caller owns the order (Day/Week/Month/Year is the brief's period order, but
/// this widget takes whatever list it is given in the caller's order) — and
/// the row stays on one line at 360 by giving every tab an equal share.
///
/// ONE control per screen: two period rows on one screen is two questions the
/// user has to reconcile.
class PeriodTabs<T> extends StatelessWidget {
  const PeriodTabs({
    super.key,
    required this.values,
    required this.selected,
    required this.onChanged,
    required this.labelOf,
    this.labelKeyOf,
  });

  /// The values, in the caller's own order.
  final List<T> values;

  final T selected;
  final ValueChanged<T> onChanged;
  final String Function(T) labelOf;

  /// An optional key on one tab's label, for callers that kept a key from the
  /// segmented control this replaced. The tab is still one tap target.
  final Key? Function(T)? labelKeyOf;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final scheme = Theme.of(context).colorScheme;

    return Row(
      children: [
        for (final value in values)
          Expanded(
            child: InkWell(
              borderRadius: AppRadii.controlRadius,
              onTap: value == selected ? null : () => onChanged(value),
              child: Container(
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: value == selected
                          ? tokens.primary
                          : Colors.transparent,
                      width: 2,
                    ),
                  ),
                ),
                height: 48,
                alignment: Alignment.center,
                child: Text(
                  labelOf(value),
                  key: labelKeyOf?.call(value),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.rowTitle(scheme).copyWith(
                    color: value == selected
                        ? tokens.textPrimary
                        : tokens.textSecondary,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
