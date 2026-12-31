import 'package:flutter/material.dart';

import 'package:daily_companion/theme/app_theme.dart';

/// An explanation, on its own sheet: title and body, nothing else.
///
/// The v3 rule: say it once, plainly, and keep it OUT of the cards — a helper
/// line or an info sheet, never an explainer inside a box. Flat sheet, no
/// card, sentence case.
class ExplainerSheet extends StatelessWidget {
  const ExplainerSheet({super.key, required this.title, required this.body});

  final String title;
  final String body;

  /// Opens the sheet. Dismiss by tap-outside, drag, or back — nothing else to
  /// do with an explanation.
  static Future<void> show(
    BuildContext context, {
    required String title,
    required String body,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ExplainerSheet(title: title, body: body),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.xs,
          AppSpacing.lg,
          AppSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: AppType.screenTitleOf(context)),
            const SizedBox(height: AppSpacing.sm),
            Text(body, style: AppType.body(scheme)),
          ],
        ),
      ),
    );
  }
}
