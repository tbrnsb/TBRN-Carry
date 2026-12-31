import 'package:flutter/material.dart';

import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/tutorial/tutorial_target.dart';
import 'package:daily_companion/widgets/app_button.dart';
import 'package:daily_companion/widgets/leader_row.dart';

/// An empty state, told like a receipt left blank: a dimmed example of what
/// WILL be here, one sentence of why it is empty, and the action that fills it.
///
/// Left-aligned, no centered icon in a circle. The action renders ONLY when
/// the caller provides one — some empty states genuinely have nothing to add
/// here (an empty archive, a cleared search) and a disabled button lying about
/// it is worse than none.
class AppEmptyState extends StatelessWidget {
  const AppEmptyState({
    super.key,
    required this.title,
    this.body,
    this.actionLabel,
    this.onAction,
    this.actionTarget,
    this.illustration,
    this.ghostRows = const <Widget>[],
  });

  /// The one sentence naming what is missing.
  final String title;

  /// Optional supporting sentence. Screens no longer carry one — Help is the
  /// place for explanation — but the slot stays for a caller that genuinely
  /// needs a second line.
  final String? body;

  /// The action's label. Absent means there is nothing to do here.
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Gives the action a stable tutorial registry name. Only the caller that is
  /// teaching a step passes one; every other empty state leaves it null.
  final String? actionTarget;

  /// An optional bespoke illustration for the screen (P1B/P2 variants).
  final Widget? illustration;

  /// Dimmed example rows — what a filled screen looks like. Rendered at a
  /// fixed low opacity so they read as a shape to be filled, never as data.
  final List<Widget> ghostRows;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (illustration != null) ...[
          illustration!,
          const SizedBox(height: AppSpacing.sm),
        ],
        Text(title, style: AppType.screenTitleOf(context)),
        if (body != null) ...[
          const SizedBox(height: AppSpacing.xxs),
          Text(body!, style: AppType.meta(scheme)),
        ],
        if (ghostRows.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          // DIMMED, not styled as real: a ghost row is a promise about what
          // will be here, and full-strength text would impersonate a record.
          Opacity(
            opacity: 0.4,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final row in ghostRows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.xxs),
                    child: row,
                  ),
              ],
            ),
          ),
        ],
        if (actionLabel != null && onAction != null) ...[
          const SizedBox(height: AppSpacing.sm),
          // FULL WIDTH, not intrinsic. The empty state is the one place the
          // action IS the screen: a label-width button left the state looking
          // like a sentence with a link in it, and gave the same action two
          // sizes depending on how long its label happened to be. It stays a
          // Primary because there is nothing else to press here.
          SizedBox(
            width: double.infinity,
            child: actionTarget == null
                ? AppButton.primary(label: actionLabel!, onPressed: onAction)
                : TutorialTarget(
                    name: actionTarget!,
                    child: AppButton.primary(
                      label: actionLabel!,
                      onPressed: onAction,
                    ),
                  ),
          ),
        ],
      ],
    );
  }
}

/// One ghost row as the v3 components draw a row: a [LeaderRow] with the
/// example label and its meta. A convenience for the common "it looks like
/// this" case; callers may hand any widget instead.
LeaderRow ghostLeaderRow(String label, String meta) =>
    LeaderRow(label: label, labelMeta: meta, dense: true);
