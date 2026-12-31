import 'package:flutter/material.dart';

import 'package:daily_companion/theme/app_theme.dart';

/// Consistent section header used across all tabs, e.g. "Where it went".
///
/// A 12px label in the secondary tone: sentence case with no tracking. The
/// capitals-and-tracking version read as shouting, and a header is structure —
/// it should be quieter than the row titles under it. The trailing action and
/// the whole public API are unchanged.
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      title,
      style: AppType.label(Theme.of(context).colorScheme),
    );
    if (trailing == null) return text;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(child: text),
        trailing!,
      ],
    );
  }
}
