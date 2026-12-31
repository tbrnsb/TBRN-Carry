import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/savings_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/widgets/app_button.dart';
import 'package:daily_companion/widgets/app_motion.dart';
import 'package:daily_companion/widgets/app_section.dart';
import 'package:daily_companion/widgets/explainer_sheet.dart';
import 'package:daily_companion/widgets/leader_row.dart';

/// Savings targets, kept ABOVE the spending caps and deliberately unlike them.
///
/// A budget is a ceiling on money going out; a savings target is a floor on
/// money staying in. Drawing the same card for both would invite the reader to
/// compare two numbers that answer opposite questions, so this section has its
/// own tab row, its own card shape and the words "Net saved" on the figure.
class SavingsSection extends StatefulWidget {
  const SavingsSection({
    super.key,
    required this.period,
    this.anchor,
    this.onOpenPots,
  });

  /// The ONE period control lives at the top of the screen and governs savings
  /// and spend together; this section follows it.
  ///
  /// Savings has no week of its own, so a Week pick shows the MONTH target —
  /// and the row says "This month", so the reading never claims to be a week.
  final SavingsPeriod period;
  final DateTime? anchor;
  final VoidCallback? onOpenPots;

  @override
  State<SavingsSection> createState() => _SavingsSectionState();
}

class _SavingsSectionState extends State<SavingsSection> {
  Future<void> _openGoalSheet({SavingsGoal? goal, SavingsPeriod? period}) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => SavingsGoalSheet(
        goal: goal,
        initialPeriod: period ?? widget.period,
        currencySymbol: context.read<SettingsProvider>().currency.symbol,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final savings = context.watch<SavingsProvider>();
    final transactions = context.watch<TransactionProvider>();
    final symbol = context.select<SettingsProvider, String>(
      (s) => s.currency.symbol,
    );
    final scheme = Theme.of(context).colorScheme;

    final now = DateTime.now();
    final window = widget.period.window(widget.anchor ?? now);
    final historical = window != widget.period.window(now);
    final saved = transactions.netForWindow(window.start, window.end);
    final goal = historical ? null : savings.activeGoalFor(widget.period);
    final progress = goal == null
        ? null
        : SavingsProgress.forGoal(goal, saved: saved, now: now);

    return AppSection(
      title: 'Savings',
      // THE ASSUMPTION IS ONE ICON, BESIDE THE TITLE. "How net saved works"
      // was a full text action under the header, which read as a second
      // heading and, on the empty state, gave the section two competing
      // actions. The words still exist — in the tooltip, the semantics, and
      // the sheet the icon opens.
      trailing: IconButton(
        key: const ValueKey('savings-explainer'),
        tooltip: 'How net saved works',
        onPressed: () => ExplainerSheet.show(
          context,
          title: 'Net saved',
          body:
              'Net saved = income − expenses for the period. '
              'A negative figure means you spent more than you earned. '
              'A target tracks progress. To keep money out of everyday spending, open Savings pots and add money.',
        ),
        iconSize: 20,
        color: AppTokens.of(context).tertiary,
        visualDensity: VisualDensity.compact,
        icon: const Icon(Icons.info_outline_rounded),
      ),
      children: [
        // A target per period can coexist, so adding one while another is
        // shown is a normal move. The row's own action edits the target on
        // screen; this one starts a new one.
        if (progress != null)
          // LEFT, like the row labels below it. A centred tertiary link
          // floated between two readings with no column of its own; an action
          // that adds another target belongs on the section's leading edge.
          //
          // A Row rather than an Align: an Align hands the button a full-width
          // box, and the button centres its own label inside that box, so the
          // link still painted mid-line. A non-flex Row child is laid out with
          // an unbounded main axis, so the button takes the label's width and
          // starts on the content edge — the same shape as "Edit target".
          Row(
            children: [
              AppButton.tertiary(
                key: const ValueKey('savings-add-another'),
                label: 'New target',
                padding: EdgeInsets.zero,
                onPressed: () => _openGoalSheet(),
              ),
              const Spacer(),
            ],
          ),
        const SizedBox(height: AppSpacing.xxs),
        if (historical || (progress == null && saved != 0))
          LeaderRow(
            label: 'Net saved',
            horizontalPadding: 0,
            valueWidget: Text(
              AppFormat.money(saved, symbol: symbol),
              style: AppType.rowTitle(scheme)
                  .copyWith(fontFeatures: AppType.tabularFigures),
            ),
          ),
        if (!historical && progress == null)
          _SavingsEmpty(period: widget.period, onAdd: () => _openGoalSheet())
        else if (progress != null)
          _SavingsCard(
            progress: progress,
            symbol: symbol,
            onEdit: () => _openGoalSheet(goal: progress.goal),
            scheme: scheme,
          ),
        if (!historical && widget.onOpenPots != null)
          LeaderRow(
            label: 'Savings pots',
            horizontalPadding: 0,
            valueWidget: const Icon(Icons.chevron_right_rounded, size: 20),
            onTap: widget.onOpenPots,
          ),
      ],
    );
  }
}

/// No target for this period: an invitation as one flat row, with the action
/// that fills it.
class _SavingsEmpty extends StatelessWidget {
  const _SavingsEmpty({required this.period, required this.onAdd});

  final SavingsPeriod period;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    // A LEADER, like every other priced line on this screen. The missing
    // target is the label; the action that fills it is the value at the right
    // edge, where "Set target" already sat in the row.
    return LeaderRow(
      key: const ValueKey('savings-empty'),
      label: 'No target set',
      horizontalPadding: 0,
      valueWidget: AppButton.tertiary(
        key: const ValueKey('savings-add'),
        label: 'Set target',
        padding: EdgeInsets.zero,
        onPressed: onAdd,
      ),
    );
  }
}

/// The active target, as one leader row with its progress bar beneath it.
class _SavingsCard extends StatelessWidget {
  const _SavingsCard({
    required this.progress,
    required this.symbol,
    required this.onEdit,
    required this.scheme,
  });

  final SavingsProgress progress;
  final String symbol;
  final VoidCallback onEdit;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);

    // Green when there is something to keep and nothing is wrong. A negative
    // net is not a failure of the target, it is a fact about the period, so it
    // is stated in the error colour and in words rather than hidden.
    final accent = progress.isNegative || progress.onTrack == false
        ? scheme.error
        : tokens.income;

    return Column(
      key: const ValueKey('savings-card'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LeaderRow(
          label: progress.goal.name,
          // Flush with the page edge: the disclosure rows above and the
          // category lines below end their chevrons and amounts at 16dp, and
          // a default 16dp row inset put this amount 32dp in.
          horizontalPadding: 0,
          labelKey: const ValueKey('savings-name-label'),
          labelMeta:
              'Net saved for ${progress.goal.period.label.toLowerCase()}',
          valueWidget: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: AppFormat.money(progress.saved, symbol: symbol),
                  style: AppType.rowTitle(scheme).copyWith(
                    color: progress.isNegative ? scheme.error : accent,
                    fontFeatures: AppType.tabularFigures,
                  ),
                ),
                TextSpan(
                  text:
                      ' / ${AppFormat.money(progress.target, symbol: symbol)}',
                  style: AppType.meta(scheme)
                      .copyWith(fontFeatures: AppType.tabularFigures),
                ),
              ],
            ),
            key: const ValueKey('savings-amount'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        AppProgressBar(
          key: const ValueKey('savings-bar'),
          value: progress.ratio,
          minHeight: AppSpacing.xs,
          color: accent,
        ),
        const SizedBox(height: AppSpacing.xxs),
        Row(
          children: [
            if (progress.onTrack != null) ...[
              Icon(
                progress.onTrack!
                    ? Icons.check_circle_rounded
                    : Icons.schedule_rounded,
                size: 16,
                color: accent,
              ),
              const SizedBox(width: AppSpacing.xxs),
              Text(
                progress.onTrack! ? 'On track' : 'Behind',
                key: const ValueKey('savings-pace'),
                style: AppType.label(scheme).copyWith(color: accent),
              ),
              const SizedBox(width: AppSpacing.sm),
            ],
            Expanded(
              child: Text(
                progress.isReached
                    ? 'Target reached'
                    : '${AppFormat.money(progress.remaining, symbol: symbol)} to go',
                key: const ValueKey('savings-remaining'),
                textAlign: progress.onTrack == null
                    ? TextAlign.start
                    : TextAlign.end,
                style: AppType.meta(scheme),
              ),
            ),
          ],
        ),
        // Edit target leads the line, on the same 16dp edge as the target's
        // name; the percentage closes it at the right, where a figure belongs.
        // A Wrap with spaceBetween put the link in the far corner of whatever
        // width the card had, which is why it read as a floating control.
        Row(
          children: [
            AppButton.tertiary(
              key: const ValueKey('savings-edit'),
              label: 'Edit target',
              padding: EdgeInsets.zero,
              onPressed: onEdit,
            ),
            const Spacer(),
            Text(
              '${progress.displayedPercent}%',
              key: const ValueKey('savings-percent'),
              style: AppType.rowTitle(
                scheme,
              ).copyWith(color: accent, fontFeatures: AppType.tabularFigures),
            ),
          ],
        ),
      ],
    );
  }
}

/// Adds or edits one savings target.
///
/// The period is editable here as well as on the tab row: a target typed as a
/// day and then recognised as a month should not have to be deleted and retyped.
class SavingsGoalSheet extends StatefulWidget {
  const SavingsGoalSheet({
    super.key,
    this.goal,
    this.initialPeriod = SavingsPeriod.month,
    this.currencySymbol = AppFormat.rupeeSymbol,
  });

  /// The target being edited, or null when adding.
  final SavingsGoal? goal;
  final SavingsPeriod initialPeriod;

  /// The prefix shown in the amount field. Passed in so the sheet cannot
  /// disagree with the currency the rest of the screen is using.
  final String currencySymbol;

  @override
  State<SavingsGoalSheet> createState() => _SavingsGoalSheetState();
}

class _SavingsGoalSheetState extends State<SavingsGoalSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController = TextEditingController(
    text: widget.goal?.name ?? '',
  );
  late final TextEditingController _targetController = TextEditingController(
    text: widget.goal == null ? '' : _plainAmount(widget.goal!.targetAmount),
  );
  late SavingsPeriod _period = widget.goal?.period ?? widget.initialPeriod;

  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    _targetController.dispose();
    super.dispose();
  }

  String _plainAmount(double amount) => amount == 0
      ? ''
      : amount == amount.roundToDouble()
      ? amount.toStringAsFixed(0)
      : amount.toStringAsFixed(2);

  Future<void> _save() async {
    if (_busy) return;
    if (!_formKey.currentState!.validate()) return;

    final provider = context.read<SavingsProvider>();
    final name = _nameController.text.trim();
    final target = double.parse(_targetController.text.trim());
    final editing = widget.goal;
    final existing = provider.activeGoalFor(_period);

    // One active target per period. Asking is the difference between replacing
    // a goal and losing one: the provider CAN enforce it silently, but the user
    // is the one who knows whether the old target is still wanted.
    if (existing != null && existing.id != editing?.id) {
      final replace = await _confirmReplace(existing);
      if (replace != true || !mounted) return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    final now = DateTime.now();
    final goal = SavingsGoal(
      id: editing?.id,
      name: name,
      period: _period,
      targetAmount: target,
      isActive: true,
      createdAt: editing?.createdAt ?? now,
      updatedAt: now,
    );

    final saved = await provider.saveGoal(goal);
    if (!mounted) return;
    if (saved) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _busy = false;
      _error = provider.error ?? 'Could not save this target.';
    });
  }

  Future<bool?> _confirmReplace(SavingsGoal existing) {
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const ValueKey('savings-replace-dialog'),
        title: Text('Replace the ${_period.shortLabel.toLowerCase()} target?'),
        content: Text(
          '"${existing.name}" is already the active target for '
          '${_period.label.toLowerCase()}. Only one target is tracked per '
          'period, so saving this one replaces it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Keep both'),
          ),
          TextButton(
            key: const ValueKey('savings-replace-confirm'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Replace'),
          ),
        ],
      ),
    );
  }

  Future<void> _delete() async {
    final goal = widget.goal;
    if (goal == null || _busy) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete this savings target?'),
        content: Text('"${goal.name}" will be removed. This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            key: const ValueKey('savings-delete-confirm'),
            onPressed: () => Navigator.pop(dialogContext, true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    final deleted = await context.read<SavingsProvider>().deleteGoal(goal.id);
    if (!mounted) return;
    if (deleted) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _busy = false;
      _error = 'Could not delete this target.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final editing = widget.goal != null;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: theme.colorScheme.primaryContainer,
                      child: Icon(
                        Icons.savings_outlined,
                        color: theme.colorScheme.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        editing
                            ? 'Edit savings target'
                            : 'Set a savings target',
                        style: theme.textTheme.headlineSmall,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  key: const ValueKey('savings-name'),
                  controller: _nameController,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Name',
                    hintText: 'Rainy day',
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Give this target a name';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: AppSpacing.sm),
                TextFormField(
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontFeatures: AppType.tabularFigures,
                  ),
                  key: const ValueKey('savings-target'),
                  controller: _targetController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(
                      RegExp(r'^\d*\.?\d{0,2}'),
                    ),
                  ],
                  decoration: InputDecoration(
                    labelText: 'Target amount',
                    hintText: '0.00',
                    prefixText: widget.currencySymbol,
                  ),
                  validator: (value) {
                    final amount = double.tryParse(value?.trim() ?? '');
                    if (amount == null || amount <= 0) {
                      return 'Enter an amount above zero';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'Period',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpacing.xxs),
                SegmentedButton<SavingsPeriod>(
                  key: const ValueKey('savings-sheet-period'),
                  showSelectedIcon: false,
                  segments: [
                    for (final period in SavingsPeriod.values)
                      ButtonSegment<SavingsPeriod>(
                        value: period,
                        label: Text(
                          period.shortLabel,
                          key: ValueKey('savings-sheet-period-${period.name}'),
                        ),
                      ),
                  ],
                  selected: {_period},
                  onSelectionChanged: (selection) {
                    setState(() => _period = selection.first);
                  },
                ),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _targetController,
                  builder: (context, value, child) {
                    final amount = double.tryParse(value.text);
                    if (amount == null || amount <= 0 || !amount.isFinite) {
                      return const SizedBox.shrink();
                    }
                    final label = _period.shortLabel.toLowerCase();
                    return Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        'Save ${AppFormat.money(amount, symbol: widget.currencySymbol)} each $label',
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    );
                  },
                ),
                if (_error != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    _error!,
                    key: const ValueKey('savings-sheet-error'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                Row(
                  children: [
                    if (editing)
                      Expanded(
                        child: TextButton(
                          key: const ValueKey('savings-delete'),
                          onPressed: _busy ? null : _delete,
                          style: TextButton.styleFrom(
                            foregroundColor: theme.colorScheme.error,
                          ),
                          child: const Text('Delete'),
                        ),
                      ),
                    if (editing) const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      flex: 2,
                      child: FilledButton(
                        key: const ValueKey('savings-save'),
                        onPressed: _busy ? null : _save,
                        child: _busy
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Text('Save'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
