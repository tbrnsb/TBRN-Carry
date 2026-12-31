import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../services/commute_provider.dart';
import '../../theme/app_theme.dart';
import '../../widgets/widgets.dart';
import '../locations/add_location_screen.dart';

class CommutePrivacyScreen extends StatelessWidget {
  const CommutePrivacyScreen({super.key});

  Future<void> _clear(BuildContext context, CommuteProvider provider) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Clear place visits?'),
        content: const Text(
          'This removes visit events and unconfirmed journeys.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Clear visits'),
          ),
        ],
      ),
    );
    if (confirmed == true) await provider.clearVisits();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<CommuteProvider>();
    final places = provider.locations.locations;
    final colors = Theme.of(context).colorScheme;
    final status = switch (provider.backgroundStatus) {
      'active' => 'Background detection active',
      'permission' =>
        'Allow precise location all the time in Android settings.',
      'unsupported' => 'Background detection is available on Android.',
      'unavailable' => 'Background detection is unavailable on this device.',
      'limit' => 'Select at most 100 places for background detection.',
      _ => null,
    };
    final detection = SwitchListTile(
      key: const ValueKey('commute-detection'),
      contentPadding: EdgeInsets.zero,
      title: const Text('Suggest forgotten journeys'),
      subtitle: const Text('Use approximate visits at selected places.'),
      value: provider.detectForgotten,
      onChanged: provider.ready ? provider.setDetectForgotten : null,
    );
    final placesToMonitor = <Widget>[
      if (provider.detectForgotten) ...[
        const SectionHeader('Places to monitor'),
        if (places.isEmpty)
          AppButton.secondary(
            label: 'Add a saved place',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const AddLocationScreen()),
            ),
          ),
        for (final place in places)
          CheckboxListTile(
            key: ValueKey('commute-visit-place-${place.id}'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(place.name),
            value: provider.selectedPlaces.contains(place.id),
            onChanged: (value) =>
                provider.setPlaceDetection(place.id, value == true),
          ),
        if (status != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(status),
          ),
        if (provider.backgroundStatus == 'permission')
          AppButton.secondary(
            label: 'Allow background location',
            onPressed: provider.enableBackgroundPermission,
          ),
      ],
    ];
    final sharing = SwitchListTile(
      activeThumbColor: colors.onPrimaryContainer,
      activeTrackColor: colors.primaryContainer,
      inactiveThumbColor: colors.onPrimary,
      inactiveTrackColor: colors.primary,
      contentPadding: EdgeInsets.zero,
      title: Text(
        'Hide route endpoints',
        style: TextStyle(color: colors.onPrimary),
      ),
      subtitle: Text(
        'Remove home and destination areas from shared commute tracks.',
        style: TextStyle(color: colors.onPrimary),
      ),
      value: provider.hideSharedEndpoints,
      onChanged: provider.ready ? provider.setHideSharedEndpoints : null,
    );
    final clear = OutlinedButton.icon(
      label: const Text('Clear visit history'),
      icon: const Icon(Icons.delete_outline_rounded),
      onPressed: provider.ready ? () => _clear(context, provider) : null,
    );
    const visitNote = Text(
      'Place events stay on this phone for up to seven days.',
    );
    const alertNote = Text(
      'During a journey, arrival alerts follow your destination. Mute them in Places.',
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Commute privacy')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: AppSpacing.screenPadding,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: colors.primary,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.shield_outlined, color: colors.onPrimary),
                    const SizedBox(height: 12),
                    Text(
                      'Trips you share',
                      style: Theme.of(context).textTheme.headlineMedium
                          ?.copyWith(color: colors.onPrimary),
                    ),
                    const SizedBox(height: 10),
                    ExcludeSemantics(
                      child: Row(
                        children: [
                          Icon(
                            provider.hideSharedEndpoints
                                ? Icons.lock_outline
                                : Icons.trip_origin_rounded,
                            size: 20,
                            color: colors.onPrimary,
                          ),
                          Expanded(
                            child: Divider(
                              color: colors.onPrimary,
                              indent: 8,
                              endIndent: 8,
                            ),
                          ),
                          Icon(
                            provider.hideSharedEndpoints
                                ? Icons.lock_outline
                                : Icons.location_on_outlined,
                            size: 20,
                            color: colors.onPrimary,
                          ),
                        ],
                      ),
                    ),
                    Theme(
                      data: Theme.of(context).copyWith(
                        colorScheme: colors.copyWith(
                          onSurface: colors.onPrimary,
                          onSurfaceVariant: colors.onPrimary,
                        ),
                      ),
                      child: Material(
                        type: MaterialType.transparency,
                        child: sharing,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
            const SectionHeader('Background detection'),
            detection,
            ...placesToMonitor,
            const SizedBox(height: 12),
            alertNote,
            const SizedBox(height: 24),
            DecoratedBox(
              decoration: BoxDecoration(
                color: colors.primaryContainer,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Visit history',
                      style: Theme.of(context).textTheme.titleLarge
                          ?.copyWith(color: colors.onPrimaryContainer),
                    ),
                    DefaultTextStyle.merge(
                      style: TextStyle(color: colors.onPrimaryContainer),
                      child: visitNote,
                    ),
                    const SizedBox(height: 10),
                    clear,
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
