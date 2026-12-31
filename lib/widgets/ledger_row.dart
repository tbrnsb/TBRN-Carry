import 'package:flutter/material.dart';

import 'package:daily_companion/theme/app_theme.dart';

/// One flat row of a ledger: what it is, when and where, and how much.
///
/// The list row is the app's most repeated shape, and it was rebuilt per
/// screen with drifting paddings, heights and chevron rules. This is the one
/// row: a minimum height of 56 with 16/12 padding so a whole list breathes the
/// same, a hairline divider the caller opts INTO, and a chevron that appears
/// only when the row actually navigates — a tappable row that stays put is not
/// a door, and painting a chevron on it lies.
class LedgerRow extends StatelessWidget {
  const LedgerRow({
    super.key,
    required this.title,
    this.meta,
    this.leading,
    this.trailing,
    this.onTap,
    this.navigate = false,
    this.divider = false,
    this.metaMaxLines,
  });

  /// What the row is about: a description, a name, a day.
  final String title;

  /// The one supporting line beneath the title: category, date, state.
  final String? meta;

  /// An optional mark before the title: an icon, an avatar.
  final Widget? leading;

  /// The value at the end of the row: an [AmountText], a count, a state.
  final Widget? trailing;

  /// The row's tap, if it is tappable at all.
  final VoidCallback? onTap;

  /// True only when [onTap] opens another screen.
  final bool navigate;

  /// Draws the hairline under the row. Opt-in, so the last row of a group can
  /// go without one.
  final bool divider;

  /// Caps [meta] to this many lines, ellipsised, when it is set.
  ///
  /// Null (the default) leaves the meta free to wrap, which is what every
  /// existing row does. Rows whose meta is a timestamp — "Draft · Last edited
  /// Today, 4:12 AM" — pass 1: a wrapped timestamp is three lines of noise on a
  /// small phone, and the trailing action still has to fit beside it.
  final int? metaMaxLines;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        child: Row(
          children: [
            if (leading != null) ...[
              leading!,
              const SizedBox(width: AppSpacing.md),
            ],
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppType.rowTitle(scheme)),
                  if (meta != null)
                    Text(
                      meta!,
                      style: AppType.meta(scheme),
                      maxLines: metaMaxLines,
                      overflow: metaMaxLines == null
                          ? null
                          : TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: AppSpacing.sm),
              trailing!,
            ],
            if (navigate) ...[
              const SizedBox(width: AppSpacing.xs),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ],
        ),
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (onTap != null) InkWell(onTap: onTap, child: row) else row,
        if (divider)
          const Divider(height: 1, thickness: 1, indent: AppSpacing.md),
      ],
    );
  }
}
