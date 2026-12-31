import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/index.dart';
import '../../providers/checklist_provider.dart';
import '../../providers/journey_provider.dart';
import '../../theme/app_theme.dart';

/// Both the editor and trip detail use the same link picker. A pack has a
/// single journey field, so replacing a link requires an explicit move.
Future<void> showJourneyPacks(BuildContext context, Journey trip) async {
  final packs = context.read<ChecklistProvider>();
  final trips = context.read<JourneyProvider>();
  final messenger = ScaffoldMessenger.of(context);
  String? working;
  String? failed;
  final result = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheet) => StatefulBuilder(
      builder: (context, refresh) {
        final scheme = Theme.of(context).colorScheme;
        final available = packs.regularChecklists;
        final linked = available.where((p) => p.journeyId == trip.id);
        final others = available.where((p) => p.journeyId != trip.id);
        Future<void> change(Checklist pack) async {
          if (working != null) return;
          final unlink = pack.journeyId == trip.id;
          if (!unlink && pack.journeyId != null) {
            final previous = trips.getJourneyById(pack.journeyId!);
            final move = await showDialog<bool>(
              context: context,
              builder: (dialog) => AlertDialog(
                title: const Text('Move this pack?'),
                content: Text(
                  '“${pack.name}” will leave ${previous?.title ?? 'its other journey'} and join ${trip.title}.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialog, false),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(dialog, true),
                    child: const Text('Move pack'),
                  ),
                ],
              ),
            );
            if (!context.mounted || move != true) return;
          }
          refresh(() {
            working = pack.id;
            failed = null;
          });
          final ok = await packs.updateChecklist(
            pack.copyWith(journeyId: trip.id, clearJourney: unlink),
          );
          if (!context.mounted) return;
          if (ok) {
            if (ModalRoute.isCurrentOf(context) == true) {
              Navigator.pop(
                context,
                unlink ? '${pack.name} unlinked' : '${pack.name} linked',
              );
            }
          } else {
            refresh(() {
              working = null;
              failed = pack.id;
            });
          }
        }

        Widget row(Checklist pack) {
          final isHere = pack.journeyId == trip.id;
          final count = pack.progressItems.length;
          final previous = pack.journeyId == null
              ? null
              : trips.getJourneyById(pack.journeyId!);
          final label = working == pack.id
              ? 'Saving…'
              : failed == pack.id
              ? 'Couldn’t update this pack. Tap to retry.'
              : isHere
              ? 'Linked to this journey'
              : pack.journeyId != null
              ? 'Linked to ${previous?.title ?? 'another journey'}'
              : '$count ${count == 1 ? 'item' : 'items'}';
          return ListTile(
            key: ValueKey('link-pack-${pack.id}'),
            contentPadding: EdgeInsets.zero,
            enabled: working == null,
            leading: Icon(
              isHere ? Icons.link_rounded : Icons.checklist_rounded,
            ),
            title: Text(pack.name),
            subtitle: Semantics(
              liveRegion: failed == pack.id,
              child: Text(
                label,
                style: failed == pack.id
                    ? TextStyle(color: scheme.error)
                    : null,
              ),
            ),
            trailing: isHere
                ? Text('Unlink', style: TextStyle(color: scheme.primary))
                : Icon(
                    pack.journeyId == null
                        ? Icons.add_rounded
                        : Icons.swap_horiz_rounded,
                    semanticLabel: pack.journeyId == null ? 'Link' : 'Move',
                  ),
            onTap: () => change(pack),
          );
        }

        return SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * .7,
            ),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              children: [
                Text('Link a pack', style: AppType.screenTitleOf(context)),
                const SizedBox(height: 8),
                ...linked.map(row),
                if (linked.isNotEmpty && others.isNotEmpty) const Divider(),
                if (others.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      'No other packs yet',
                      key: const ValueKey('no-other-packs'),
                      style: AppType.meta(scheme),
                    ),
                  ),
                ...others.map(row),
              ],
            ),
          ),
        );
      },
    ),
  );
  if (context.mounted && messenger.mounted && result != null) {
    messenger.showSnackBar(SnackBar(content: Text(result)));
  }
}
