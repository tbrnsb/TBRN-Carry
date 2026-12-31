import 'package:flutter/material.dart';

import 'package:daily_companion/theme/app_theme.dart';

/// A flat section: sentence-case header, optional trailing action, children.
///
/// The v3 replacement for tracked-caps eyebrows and cards-as-structure. No
/// card, no eyebrow, no uppercase — a small sentence-case header that reads as
/// structure, and the children below it. Section gap 24 lives on the caller's
/// list; the section itself only stacks the header and children with the
/// scale's own breathing room.
class AppSection extends StatelessWidget {
  const AppSection({
    super.key,
    required this.title,
    this.trailing,
    required this.children,
    this.padding,
  });

  final String title;

  /// An action for the whole section, right of the header (e.g. "See all").
  final Widget? trailing;

  final List<Widget> children;

  /// Extra outer padding for the header row, when the section sits inside a
  /// wider block.
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final header = Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              title,
              style: AppType.rowTitle(scheme).copyWith(fontSize: 18),
            ),
          ),
        ),
        ?trailing,
      ],
    );

    return Padding(
      padding: padding ?? EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          header,
          const SizedBox(height: AppSpacing.xs),
          ...children,
        ],
      ),
    );
  }
}
