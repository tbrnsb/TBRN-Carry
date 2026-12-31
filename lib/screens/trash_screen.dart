import 'package:daily_companion/utils/civil_calendar.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/widgets/widgets.dart';

/// The choices an overflow menu can carry on this screen.
enum _TrashAction { emptyTrash, deleteForever }

/// The trash: what was deleted, and a way to get it back.
///
/// Reached from Settings, and the settings entry is hidden while the trash is
/// empty — an entry that leads to an empty screen teaches people the screen is
/// not worth opening, which is exactly when it starts being worth opening.
///
/// Restore is the primary action on every row and is one tap. "Delete forever" is
/// there, and it is permanent, but it is a separate button rather than a swipe:
/// an accidental swipe that cannot be undone is the one interaction a personal
/// finance ledger must not offer.
class TrashScreen extends StatefulWidget {
  const TrashScreen({super.key});

  @override
  State<TrashScreen> createState() => _TrashScreenState();
}

class _TrashScreenState extends State<TrashScreen> {
  /// The trash on screen. Held here rather than in a [FutureBuilder] because
  /// the app bar's overflow has to know whether there is anything to empty,
  /// and the app bar is built outside the body.
  List<Transaction> _trashed = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final trashed = await context
        .read<TransactionProvider>()
        .loadTrashedTransactions();
    if (!mounted) return;
    setState(() {
      _trashed = trashed;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Trash'),
        actions: [
          const AppGearButton(),
          // "Empty trash" is the screen's destructive action, not a destination
          // button: it lives one level down, behind the overflow, with its
          // confirmation intact.
          if (!_loading && _trashed.isNotEmpty)
            PopupMenuButton<_TrashAction>(
              key: const ValueKey('trash-overflow'),
              tooltip: 'More',
              onSelected: (action) => switch (action) {
                _TrashAction.emptyTrash => _confirmEmptyTrash(_trashed.length),
                _TrashAction.deleteForever => null,
              },
              itemBuilder: (context) => [
                const PopupMenuItem<_TrashAction>(
                  key: ValueKey('trash-empty-all'),
                  value: _TrashAction.emptyTrash,
                  child: Text('Empty trash'),
                ),
              ],
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _trashed.isEmpty
          ? // No action here. The route back to the ledger is the app bar, and
            // an "empty trash" entry in an already-empty trash is a control
            // for something that cannot happen.
            const EmptyState(
              icon: Icons.delete_outline_rounded,
              title: 'Trash is empty',
            )
          : ListView(
              padding: AppSpacing.screenPadding,
              children: [
                Text(
                  '${_trashed.length} deleted',
                  style: AppType.label(theme.colorScheme),
                ),
                const SizedBox(height: AppSpacing.md),
                for (final transaction in _trashed)
                  _TrashRow(
                    transaction: transaction,
                    onRestore: () async {
                      await context
                          .read<TransactionProvider>()
                          .restoreFromTrash(transaction.id);
                      if (!mounted) return;
                      _reload();
                    },
                    onDeleteForever: () => _confirmForever(transaction),
                  ),
              ],
            ),
    );
  }

  Future<void> _confirmForever(Transaction transaction) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete forever?'),
        content: Text(
          '"${transaction.description}" will be gone for good. This cannot be '
          'undone — restoring it is only possible while it is in the trash.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('trash-confirm-forever'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete forever'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await context.read<TransactionProvider>().deleteForever(transaction.id);
    if (!mounted) return;
    _reload();
  }

  Future<void> _confirmEmptyTrash(int count) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Delete all $count?'),
        content: const Text(
          'Every deleted record will be gone for good. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('trash-confirm-empty-all'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Empty trash'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await context.read<TransactionProvider>().emptyTrash();
    if (!mounted) return;
    _reload();
  }
}

class _TrashRow extends StatelessWidget {
  const _TrashRow({
    required this.transaction,
    required this.onRestore,
    required this.onDeleteForever,
  });

  final Transaction transaction;
  final VoidCallback onRestore;
  final VoidCallback onDeleteForever;

  @override
  Widget build(BuildContext context) {
    final currency = context.select<SettingsProvider, String>(
      (s) => s.currency.symbol,
    );
    final meta = transaction.categoryMeta;
    final deletedAt = transaction.deletedAt;
    final description = transaction.description.trim();

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: TransactionRow(
        key: ValueKey('trash-row-${transaction.id}'),
        transaction: transaction,
        currencySymbol: currency,
        title: description.isEmpty ? meta.name : description,
        meta: [
          // ONLY the deletion stamp. The category was a second fact squeezed
          // into a line that already had a date, and at a phone width it was
          // the reason the meta ran into an ellipsis. "Deleted 3 Oct" when it
          // happened, derived from the flag — never a hardcoded month name,
          // and never the transaction's own date, which is a different date
          // entirely. The record's date is the fallback for a row with no
          // stamp, which no live row should ever have.
          'Deleted ${CivilCalendar.display.format(deletedAt ?? transaction.date)}',
        ].join(', '),
        surfaceTier: AppSurfaceTier.flat,
        // Amount on top, Restore directly under it in the same right-aligned
        // column: the two facts the row is for.
        trailing: TextButton(
          key: ValueKey('trash-restore-${transaction.id}'),
          style: TextButton.styleFrom(
            foregroundColor: AppTokens.of(context).tertiary,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            minimumSize: const Size(0, 48),
          ),
          onPressed: onRestore,
          child: const Text('Restore'),
        ),
        // Permanent, therefore quiet and one level down, at the FAR right so
        // it never takes the money's column. The trigger keeps the 48dp floor;
        // the confirmation is what actually guards it.
        endAction: PopupMenuButton<_TrashAction>(
          key: ValueKey('trash-forever-${transaction.id}'),
          tooltip: 'Delete forever',
          padding: EdgeInsets.zero,
          icon: Icon(
            Icons.more_vert_rounded,
            size: 20,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          onSelected: (action) => switch (action) {
            _TrashAction.deleteForever => onDeleteForever(),
            _TrashAction.emptyTrash => null,
          },
          itemBuilder: (context) => [
            PopupMenuItem<_TrashAction>(
              key: ValueKey('trash-delete-forever-${transaction.id}'),
              value: _TrashAction.deleteForever,
              child: Text(
                'Delete forever',
                style: AppType.body(Theme.of(context).colorScheme)
                    .copyWith(color: Theme.of(context).colorScheme.error),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
