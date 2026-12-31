import 'package:flutter/material.dart';

import 'package:daily_companion/theme/app_theme.dart';

/// One flat notice: a sentence, optionally with one action and a way to close.
///
/// The app's explanatory lines — why a chart is hidden, why a row is missing —
/// used to arrive as cards or banners, which turned a sentence into a shape
/// and made a screen read as a page of boxes. This is the notice with the box
/// removed: no card, no border, no elevation. Just the words, an optional
/// action, and an optional close.
class InlineNotice extends StatelessWidget {
  const InlineNotice({
    super.key,
    required this.message,
    this.icon,
    this.actionLabel,
    this.onAction,
    this.onDismiss,
  });

  /// The one or two sentences the notice says.
  final String message;

  /// An optional leading mark. An icon is a cue, not decoration — omit it when
  /// the words carry the meaning.
  final IconData? icon;

  /// The action's label. Absent means there is nothing to do but read.
  final String? actionLabel;
  final VoidCallback? onAction;

  /// A close affordance, for notices the user should be able to move past.
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Row(
      children: [
        if (icon != null) ...[
          Icon(icon, size: 18, color: scheme.onSurfaceVariant),
          const SizedBox(width: AppSpacing.sm),
        ],
        Expanded(child: Text(message, style: AppType.body(scheme))),
        if (actionLabel != null) ...[
          const SizedBox(width: AppSpacing.sm),
          TextButton(
            onPressed: onAction,
            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
            child: Text(actionLabel!),
          ),
        ],
        if (onDismiss != null) ...[
          const SizedBox(width: AppSpacing.xxs),
          IconButton(
            tooltip: 'Dismiss',
            icon: const Icon(Icons.close_rounded, size: 18),
            color: scheme.onSurfaceVariant,
            visualDensity: VisualDensity.compact,
            onPressed: onDismiss,
          ),
        ],
      ],
    );
  }
}
