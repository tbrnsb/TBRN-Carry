import 'package:flutter/material.dart';

import '../../services/storage_service.dart';

/// The label is part of the folder tab, so it grows with large type. The
/// decorative paper and corner fold never set the height of the contents.
class BackupFolder extends StatelessWidget {
  const BackupFolder({
    super.key,
    required this.counts,
    required this.export,
    required this.restore,
  });
  final StorageCounts? counts;
  final VoidCallback? export;
  final VoidCallback? restore;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = theme.colorScheme;
    final data = counts;
    final rows = <(String, int, IconData)>[
      if (data != null) ...[
        ('Transactions', data.transactions, Icons.receipt_long_outlined),
        ('Trips', data.journeys, Icons.route_outlined),
        ('Places', data.locations, Icons.place_outlined),
        ('Packs', data.checklists, Icons.checklist_rounded),
        if (data.plans + data.savingsGoals + data.schedules > 0)
          (
            'Plans, pots and bills',
            data.plans + data.savingsGoals + data.schedules,
            Icons.account_balance_wallet_outlined,
          ),
        if (data.checklistItems +
                data.locationLogs +
                data.customCategories +
                data.journeyTracks >
            0)
          (
            'Items, logs, categories and routes',
            data.checklistItems +
                data.locationLogs +
                data.customCategories +
                data.journeyTracks,
            Icons.inventory_2_outlined,
          ),
      ],
    ];
    final tab = Color.alphaBlend(
      c.primary.withValues(alpha: 0.17),
      c.surfaceContainer,
    );
    final face = Color.alphaBlend(
      c.primary.withValues(alpha: 0.065),
      c.surfaceContainer,
    );
    final restoreButton = OutlinedButton.icon(
      key: const ValueKey('settings-restore-backup'),
      icon: const Icon(Icons.restore_rounded),
      onPressed: restore,
      label: const Text('Restore from backup', textAlign: TextAlign.center),
    );
    final shareButton = FilledButton.icon(
      key: const ValueKey('settings-backup-all'),
      icon: const Icon(Icons.ios_share_outlined),
      onPressed: export,
      label: const Text('Back up all data', textAlign: TextAlign.center),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Flexible(
              flex: 3,
              child: Container(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 10, 18, 6),
                decoration: BoxDecoration(
                  color: tab,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(16),
                  ),
                ),
                child: Text(
                  'On this device',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: c.onSurface,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            Expanded(
              flex: 2,
              child: Padding(
                padding: const EdgeInsetsDirectional.only(end: 12),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: c.surfaceContainerHighest,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(10),
                    ),
                    border: Border(top: BorderSide(color: c.outlineVariant)),
                  ),
                  child: const SizedBox(height: 13),
                ),
              ),
            ),
          ],
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: tab,
            borderRadius: const BorderRadiusDirectional.only(
              topEnd: Radius.circular(16),
              bottomStart: Radius.circular(20),
              bottomEnd: Radius.circular(20),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.only(top: 5),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: face,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      data == null
                          ? 'Checking records…'
                          : '${data.total} ${data.total == 1 ? 'record' : 'records'}',
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 10),
                    LayoutBuilder(
                      builder: (context, box) {
                        final single =
                            box.maxWidth < 300 ||
                            MediaQuery.textScalerOf(context).scale(14) > 16;
                        return Wrap(
                          spacing: 16,
                          runSpacing: 7,
                          children: [
                            for (final row in rows.indexed)
                              SizedBox(
                                width: single || row.$1 >= 4
                                    ? box.maxWidth
                                    : (box.maxWidth - 16) / 2,
                                child: Row(
                                  children: [
                                    Icon(
                                      row.$2.$3,
                                      size: 17,
                                      color: c.onSurfaceVariant,
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        row.$2.$1,
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                              color: c.onSurfaceVariant,
                                            ),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      '${row.$2.$2}',
                                      style: theme.textTheme.labelLarge,
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                    const Divider(height: 25),
                    Text(
                      'One JSON file includes your records, settings and photos.',
                      style: theme.textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 12),
                    LayoutBuilder(
                      builder: (context, box) {
                        if (box.maxWidth >= 395 &&
                            MediaQuery.textScalerOf(context).scale(14) <= 15) {
                          return Row(
                            children: [
                              Expanded(child: shareButton),
                              const SizedBox(width: 8),
                              Expanded(child: restoreButton),
                            ],
                          );
                        }
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            shareButton,
                            const SizedBox(height: 4),
                            restoreButton,
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
