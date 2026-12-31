import 'package:flutter/material.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';

/// Cash or online, as two equal halves of one segmented control.
///
/// Shared by the expense and the income form, because the ONLY reason the two
/// sheets ever drifted apart is that each owned its own copy of a control the
/// other needed. Not a dropdown: there are only two answers, and a two-item
/// menu costs a tap to open and a tap to choose, where this is one tap. Not a
/// switch either, because "Online" is not the negation of "Cash" and a switch
/// invites reading it as on/off.
///
/// v3 draws a mode switch as a segmented row: selected = primary underline +
/// textPrimary, idle = hairline + textSecondary. The pills it used to paint
/// were a second kind of selected state competing with the category chips.
///
/// [label] differs per form — "How did you pay?" for money out, "How did you
/// receive it?" for money in — and nothing else about the control does.
class PaymentMethodPicker extends StatelessWidget {
  const PaymentMethodPicker({
    super.key,
    required this.value,
    required this.onChanged,
    this.label = 'How did you pay?',
  });

  final String label;

  final PaymentMethod value;
  final ValueChanged<PaymentMethod> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppType.label(scheme)),
        const SizedBox(height: AppSpacing.xs),
        Row(
          children: [
            for (final method in PaymentMethod.values) ...[
              if (method != PaymentMethod.values.first)
                const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Semantics(
                  // A stable identity, so the selected state can be read back
                  // rather than inferred from pixel colours.
                  key: ValueKey('pay-${method.name}'),
                  button: true,
                  selected: method == value,
                  inMutuallyExclusiveGroup: true,
                  label: 'Pay ${method.label}',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(tokens.controlRadius),
                    onTap: () => onChanged(method),
                    child: Container(
                      // 48dp floor: a segmented option is a tap target, and at
                      // 1.3x the underline must not squeeze the label.
                      constraints: const BoxConstraints(minHeight: 48),
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                        vertical: AppSpacing.xs,
                      ),
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            color: method == value
                                ? tokens.primary
                                : tokens.cardBorder,
                            width: method == value ? 2 : 1,
                          ),
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            method == PaymentMethod.cash
                                ? Icons.payments_rounded
                                : Icons.smartphone_rounded,
                            size: 18,
                            color: method == value
                                ? tokens.textPrimary
                                : tokens.textSecondary,
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          // Flexible rather than a fixed gap: "Online" plus its
                          // icon has to survive a 360dp phone and a large text
                          // scale, and a Row will overflow rather than shrink.
                          Flexible(
                            child: Text(
                              method.label,
                              overflow: TextOverflow.ellipsis,
                              style: AppType.body(scheme).copyWith(
                                color: method == value
                                    ? tokens.textPrimary
                                    : tokens.textSecondary,
                                fontWeight: method == value
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}
