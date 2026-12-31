import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/widgets/settings_controls.dart';

class JourneyStopThresholdRow extends StatelessWidget {
  const JourneyStopThresholdRow({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    return SettingsNavRow(
      label: 'Suggest a stop after',
      value: '${settings.stopDetectionMinutes} min',
      onTap: () async {
        final choice = await showDialog<int>(
          context: context,
          builder: (context) => SimpleDialog(
            title: const Text('Suggest a stop after'),
            children: [
              for (final minutes in SettingsProvider.stopDetectionChoices)
                ListTile(
                  title: Text('$minutes minutes'),
                  selected: settings.stopDetectionMinutes == minutes,
                  trailing: settings.stopDetectionMinutes == minutes
                      ? const Icon(Icons.check)
                      : null,
                  onTap: () => Navigator.pop(context, minutes),
                ),
            ],
          ),
        );
        if (choice != null && context.mounted) {
          await settings.setStopDetectionMinutes(choice);
        }
      },
    );
  }
}
