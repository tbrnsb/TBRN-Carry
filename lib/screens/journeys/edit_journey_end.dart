import 'package:daily_companion/utils/civil_calendar.dart';
import 'package:daily_companion/widgets/civil_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import 'package:daily_companion/models/journey.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';

Future<void> editJourneyEnd(BuildContext context, Journey journey) async {
  final now = DateTime.now();
  final stored = journey.endTime;
  final initial =
      stored == null ||
          stored.isBefore(journey.startTime) ||
          stored.isAfter(now)
      ? now
      : stored;
  final day = await pickCivilDate(
    context: context,
    helpText: 'Journey end date',
    initialDate: initial,
    firstDate: journey.startTime,
    lastDate: now,
  );
  if (day == null || !context.mounted) return;
  final time = await showTimePicker(
    context: context,
    helpText: 'Journey end time',
    initialTime: TimeOfDay.fromDateTime(initial),
  );
  if (time == null || !context.mounted) return;
  final end = DateTime(day.year, day.month, day.day, time.hour, time.minute);
  await confirmJourneyEnd(context, journey, end);
}

Future<void> confirmJourneyEnd(
  BuildContext context,
  Journey journey,
  DateTime end,
) async {
  final provider = context.read<JourneyProvider>();
  final transactions = context.read<TransactionProvider>();
  final messenger = ScaffoldMessenger.of(context);
  if (end.isBefore(journey.startTime) || end.isAfter(DateTime.now())) {
    messenger.showSnackBar(
      const SnackBar(content: Text('Choose an end between departure and now.')),
    );
    return;
  }
  try {
    final preview = await provider.previewEnd(journey.id, end);
    if (!context.mounted) return;
    final retained = preview.retained;
    final count = retained?.points.length ?? 0;
    final removed = (preview.track?.points.length ?? 0) - count;
    final actions = preview.actions;
    final format = DateFormat('MMM d, y · h:mm:ss a');
    final remove = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Review journey end'),
        scrollable: true,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              displayDay(end.toLocal(), format, time: 'h:mm:ss a'),
              style: Theme.of(dialog).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              '${preview.completed(removeLater: false).durationText} · $count ${count == 1 ? 'point' : 'points'} kept'
              '${count > 1 ? " · ${retained!.distanceText}" : ""}',
            ),
            if (removed > 0)
              Text(
                'Saving permanently trims $removed later GPS ${removed == 1 ? 'point' : 'points'}.',
              ),
            if (actions.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(
                'Remove ${actions.length} later ${actions.length == 1 ? 'action' : 'actions'} from the journey log?',
                style: Theme.of(dialog).textTheme.titleSmall,
              ),
              for (final action in actions) ...[
                const SizedBox(height: 8),
                Text(action.label),
                Text(
                  format.format(action.time.toLocal()),
                  style: Theme.of(dialog).textTheme.bodySmall,
                ),
              ],
              const SizedBox(height: 12),
              const Text(
                'Removing actions clears later notes and stop times. Stops, photos and personal expenses stay. Linked expenses leave trip totals.',
              ),
              if (journey.settledTransfers.isNotEmpty &&
                  preview.expenses.isNotEmpty)
                const Text('Removing expenses also resets repayment checks.'),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          if (actions.isNotEmpty)
            TextButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Save and remove actions'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(
              actions.isEmpty ? 'Save end time' : 'Save and keep actions',
            ),
          ),
        ],
      ),
    );
    if (remove == null || !context.mounted) return;
    await provider.completeJourney(
      journey.id,
      endedAt: end,
      removeLater: remove,
    );
    if (provider.getJourneyById(journey.id)?.endTime != end ||
        provider.error != null) {
      throw StateError('End time could not be saved.');
    }
    if (remove) await transactions.refreshTransactions();
  } catch (_) {
    if (messenger.mounted) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Could not update this journey. Check the trip and try again.',
          ),
        ),
      );
    }
  }
}
