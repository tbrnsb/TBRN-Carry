import 'package:flutter/material.dart';

import 'package:daily_companion/theme/app_theme.dart';

/// Says a just-saved transaction is hidden by the current view, and offers the
/// one tap that reveals it.
///
/// THE EXPLANATION HALF of "a backdated expense disappears while the balance
/// drops". A row saved behind the Income chip, under a selected day, or in
/// another month used to vanish with nothing on screen to say why — while the
/// headline balance, which describes the period rather than the list, moved by
/// its amount. The row IS saved; this banner is what makes that visible, and
/// [onAction] is how to get the row back.
///
/// PERSISTENT, unlike the one-shot SnackBar that accompanies it: a nudge can
/// be missed (or hidden behind the sheet that was just open), so the
/// explanation stays above the list for as long as the row stays invisible.
class HiddenByFilterBanner extends StatelessWidget {
  const HiddenByFilterBanner({
    super.key,
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  /// What is hiding the row, and that it exists:
  /// `1 transaction hidden by the Income filter`.
  final String message;

  /// What the tap does: `Show all`, `Show Oct 21`, or `Open September`.
  final String actionLabel;

  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final action = TextButton(
      key: const ValueKey('hidden-by-filter-action'),
      onPressed: onAction,
      child: Text(actionLabel),
    );
    return AppSurface(
      tier: AppSurfaceTier.raised,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xxs,
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final compact =
              box.maxWidth < MediaQuery.textScalerOf(context).scale(320);
          final description = Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.visibility_off_rounded,
                size: 20,
                color: scheme.primary,
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(child: Text(message, style: theme.textTheme.bodyMedium)),
            ],
          );
          if (compact) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [description, action],
            );
          }
          return Row(
            children: [
              Expanded(child: description),
              action,
            ],
          );
        },
      ),
    );
  }
}
