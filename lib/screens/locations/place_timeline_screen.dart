import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/location_provider.dart';
import '../../services/place_timeline.dart';
import '../../utils/format.dart';
import '../../tutorial/practice_mode.dart';
import 'location_detail_screen.dart';

class PlaceTimelineScreen extends StatelessWidget {
  const PlaceTimelineScreen({super.key});

  Future<void> _clear(BuildContext context, PlaceTimeline timeline) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Clear visit history?'),
        content: const Text(
          'This removes recorded visits. Saved places, journeys and transactions stay as they are.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Clear visits'),
          ),
        ],
      ),
    );
    if (yes == true) await timeline.clear();
  }

  @override
  Widget build(BuildContext context) {
    final timeline = context.watch<PlaceTimeline>();
    final places = context.watch<LocationProvider>();
    final visits = timeline.visits;
    final type = Theme.of(context).textTheme;
    Future<void> enable(bool value) async {
      if (!value) return timeline.setEnabled(false);
      if (await places.requestPermission()) {
        if (context.mounted) await timeline.setEnabled(true);
      } else if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Allow location while using TBRN Carry to record visits.',
            ),
          ),
        );
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Place timeline'),
        actions: [
          if (visits.isNotEmpty)
            IconButton(
              tooltip: 'Clear visits',
              onPressed: PracticeMode.active
                  ? null
                  : () => _clear(context, timeline),
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
      body: SafeArea(
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 32),
          itemCount: 1 + visits.length,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: timeline.enabled,
                    onChanged: PracticeMode.active ? null : enable,
                    title: const Text('Record visits'),
                    subtitle: const Text(
                      'Check for nearby saved places once a minute while this app is open.',
                    ),
                  ),
                  Text(
                    'Only the last 200 visits stay on this phone. Times are approximate. Backups exclude this history.',
                    style: type.bodyMedium,
                  ),
                  if (timeline.enabled &&
                      !timeline.available &&
                      places.locations.isNotEmpty)
                    TextButton(
                      onPressed: () => enable(true),
                      child: const Text('Check location access'),
                    ),
                  const Divider(height: 32),
                  if (visits.isEmpty)
                    Text(
                      places.locations.isEmpty
                          ? 'Save a place first to see visits here.'
                          : 'Visits will appear here when you arrive at a saved place.',
                      style: type.bodyLarge,
                    ),
                ],
              );
            }
            final v = visits[index - 1];
            final place = places.getLocationById(v.placeId);
            final first =
                index == 1 ||
                !DateUtils.isSameDay(v.arrivedAt, visits[index - 2].arrivedAt);
            final until = v.departedAt;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (first)
                  Padding(
                    padding: const EdgeInsets.only(top: 12, bottom: 6),
                    child: Text(
                      AppFormat.shortDate(v.arrivedAt),
                      style: type.titleMedium,
                    ),
                  ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    until == null ? Icons.my_location : Icons.place_outlined,
                  ),
                  title: Text(place?.name ?? 'Former place'),
                  subtitle: Text(
                    '${AppFormat.timeOfChip(v.arrivedAt)} – ${until == null
                        ? 'Here now'
                        : DateUtils.isSameDay(until, v.arrivedAt)
                        ? AppFormat.timeOfChip(until)
                        : "${AppFormat.shortDate(until)} ${AppFormat.timeOfChip(until)}"}',
                  ),
                  trailing: until == null
                      ? null
                      : until == v.arrivedAt
                      ? const Text('Seen once')
                      : Text('${until.difference(v.arrivedAt).inMinutes} min'),
                  onTap: place == null || place.archivedAt != null
                      ? null
                      : () => Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                LocationDetailScreen(location: place),
                          ),
                        ),
                ),
                const Divider(height: 1),
              ],
            );
          },
        ),
      ),
    );
  }
}
