import 'package:daily_companion/utils/civil_calendar.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/theme/design_roles.dart';
import 'package:daily_companion/widgets/widgets.dart';

/// The archive: records hidden from the live app, with a way back.
///
/// Reached from Settings, where the entry is always present even while both
/// totals are empty, so the way back to a restored record is discoverable. The
/// entry states None; the screen states what archiving does.
///
/// Two kinds share the screen because the promise is the same. Transactions and
/// places are both archived rather than deleted: still on disk, restorable in
/// one tap, and absent from every live list, total, search, map and arrival
/// check while they are here.
class ArchivedTransactionsScreen extends StatefulWidget {
  const ArchivedTransactionsScreen({super.key});

  @override
  State<ArchivedTransactionsScreen> createState() =>
      _ArchivedTransactionsScreenState();
}

class _ArchivedTransactionsScreenState
    extends State<ArchivedTransactionsScreen> {
  List<Transaction> _archived = const [];
  List<Location> _places = const [];
  bool _loading = true;

  /// 0 is Transactions, 1 is Places.
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final transactionProvider = context.read<TransactionProvider>();
    // The provider is preferred because it owns the in-memory list the rest of
    // the app reads. A screen pumped without one still lists the archive
    // straight from storage rather than claiming there is nothing there.
    final placesProvider = context.read<LocationProvider?>();
    final archived = await transactionProvider.loadArchivedTransactions();
    if (!mounted) return;

    if (placesProvider != null) {
      await placesProvider.loadLocations();
      if (!mounted) return;
    }
    final places =
        placesProvider?.archivedLocations ??
        await StorageService().getArchivedPlaces();
    if (!mounted) return;

    setState(() {
      _archived = archived;
      _places = places;
      _loading = false;
    });
  }

  Future<void> _restore(Transaction transaction) async {
    await context.read<TransactionProvider>().unarchiveTransaction(
      transaction.id,
    );
    if (!mounted) return;
    _reload();
  }

  Future<void> _delete(Transaction transaction) async {
    final provider = context.read<TransactionProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final moved = await provider.moveToTrash(transaction.id);
    if (!mounted || !moved) return;
    _reload();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('"${_title(transaction)}" moved to trash.'),
          behavior: SnackBarBehavior.floating,
          duration: AppSnackBar.duration,
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => provider.restoreFromTrash(transaction.id),
          ),
        ),
      );
  }

  Future<void> _restorePlace(Location place) async {
    final provider = context.read<LocationProvider?>();
    if (provider != null) {
      await provider.unarchiveLocation(place.id);
    } else {
      await StorageService().updateLocation(
        place.copyWith(clearArchivedAt: true),
      );
    }
    if (!mounted) return;
    _reload();
  }

  Future<void> _deletePlace(Location place) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete place?'),
        content: Text(
          'Permanently remove "${place.name}" from your saved places? '
          'This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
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

    final provider = context.read<LocationProvider?>();
    final messenger = ScaffoldMessenger.of(context);
    if (provider != null) {
      await provider.deleteLocation(place.id);
    } else {
      await StorageService().deleteLocation(place.id);
    }
    if (!mounted) return;
    _reload();

    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('"${place.name}" deleted.'),
          behavior: SnackBarBehavior.floating,
          duration: AppSnackBar.duration,
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () {
              if (provider != null) {
                provider.addLocation(place);
              } else {
                StorageService().addLocation(place);
              }
            },
          ),
        ),
      );
  }

  String _title(Transaction transaction) {
    final description = transaction.description.trim();
    return description.isEmpty
        ? transaction.effectiveCategoryName
        : description;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final total = _archived.length + _places.length;

    return Scaffold(
      appBar: AppBar(title: const Text('Archived')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : total == 0
          ? const EmptyState(
              icon: Icons.archive_outlined,
              title: 'Nothing archived',
              message: 'Hold an entry in Transactions and choose Archive. You can restore it here.',
            )
          : ListView(
              padding: AppSpacing.screenPadding,
              children: [
                Text(
                  total == 1 ? '1 archived item' : '$total archived items',
                  style: theme.textTheme.headlineSmall,
                ),
                const SizedBox(height: AppSpacing.xs),
                // Said plainly, because the whole point of archiving is that the
                // numbers change and the record does not disappear.
                Text(
                  'Archived items are hidden from the ledger, totals, charts '
                  'and search, and from the Places list and map. Restore one '
                  'to count it again.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                SlideSegmented(
                  key: const ValueKey('archive-kind-switch'),
                  labels: const ['Transactions', 'Places'],
                  selectedIndex: _tab,
                  onChanged: (index) => setState(() => _tab = index),
                  height: 48,
                  labelSize: 14,
                  outerRadius: 16,
                  indicatorRadius: 12,
                  segmentKeys: const [
                    ValueKey('archive-tab-transactions'),
                    ValueKey('archive-tab-places'),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                if (_tab == 0)
                  if (_archived.isEmpty)
                    Text(
                      'No archived transactions.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    )
                  else
                    for (final transaction in _archived)
                      _ArchivedRow(
                        transaction: transaction,
                        title: _title(transaction),
                        onRestore: () => _restore(transaction),
                        onDelete: () => _delete(transaction),
                      )
                else if (_places.isEmpty)
                  Text(
                    'No archived places.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  )
                else
                  for (final place in _places)
                    _ArchivedPlaceRow(
                      place: place,
                      onRestore: () => _restorePlace(place),
                      onDelete: () => _deletePlace(place),
                    ),
              ],
            ),
    );
  }
}

class _ArchivedRow extends StatelessWidget {
  const _ArchivedRow({
    required this.transaction,
    required this.title,
    required this.onRestore,
    required this.onDelete,
  });

  final Transaction transaction;
  final String title;
  final VoidCallback onRestore;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final currency = context.select<SettingsProvider, String>(
      (s) => s.currency.symbol,
    );
    final archivedAt = transaction.archivedAt;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: TransactionRow(
        key: ValueKey('archived-row-${transaction.id}'),
        transaction: transaction,
        currencySymbol: currency,
        title: title,
        meta:
            'Archived '
            '${CivilCalendar.display.format(archivedAt ?? transaction.date)}',
        surfaceTier: AppSurfaceTier.flat,
        trailing: TextButton(
          key: ValueKey('archived-restore-${transaction.id}'),
          style: TextButton.styleFrom(
            foregroundColor: AppTokens.of(context).tertiary,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            minimumSize: const Size(0, 48),
          ),
          onPressed: onRestore,
          child: const Text('Restore'),
        ),
        endAction: IconButton(
          key: ValueKey('archived-delete-${transaction.id}'),
          tooltip: 'Move to trash',
          padding: EdgeInsets.zero,
          icon: Icon(
            Icons.delete_outline_rounded,
            size: 20,
            color: Theme.of(context).colorScheme.error,
          ),
          onPressed: onDelete,
        ),
      ),
    );
  }
}

/// One archived place: its icon, its name, when it was archived, and the two
/// things that can be done to it.
class _ArchivedPlaceRow extends StatelessWidget {
  const _ArchivedPlaceRow({
    required this.place,
    required this.onRestore,
    required this.onDelete,
  });

  final Location place;
  final VoidCallback onRestore;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);
    final archivedAt = place.archivedAt;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Row(
        key: ValueKey('archived-place-row-${place.id}'),
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: roles.surface2,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              PlaceIcons.resolve(place.icon),
              size: 20,
              color: roles.text,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  place.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Bricolage',
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    fontVariations: const [FontVariation('wght', 600)],
                    color: roles.text,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Archived '
                  '${CivilCalendar.display.format(archivedAt ?? place.updatedAt)}',
                  maxLines: 1,
                  style: TextStyle(
                    fontFamily: 'Bricolage',
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    fontVariations: const [FontVariation('wght', 500)],
                    color: roles.sub,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            key: ValueKey('archived-place-restore-${place.id}'),
            style: TextButton.styleFrom(
              foregroundColor: AppTokens.of(context).tertiary,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
              minimumSize: const Size(0, 48),
            ),
            onPressed: onRestore,
            child: const Text('Restore'),
          ),
          IconButton(
            key: ValueKey('archived-place-delete-${place.id}'),
            tooltip: 'Delete permanently',
            padding: EdgeInsets.zero,
            icon: Icon(
              Icons.delete_outline_rounded,
              size: 20,
              color: Theme.of(context).colorScheme.error,
            ),
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}
