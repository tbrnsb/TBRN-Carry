import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';
import 'package:flutter/material.dart';

import '../../providers/settings_provider.dart';
import '../../providers/location_provider.dart';
import '../../theme/app_theme.dart';
import '../../theme/design_roles.dart';

export '../../services/commute_analysis.dart' show commuteDuration;

class CommuteFact extends StatelessWidget {
  const CommuteFact({super.key, required this.label, required this.value});
  final String label, value;

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(label, style: TextStyle(color: roles.sub)),
          ),
          const SizedBox(width: AppSpacing.md),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: const TextStyle(
                fontFeatures: AppType.tabularFigures,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Future<bool> requestCommuteLocation(BuildContext context) async {
  final locations = context.read<LocationProvider>();
  try {
    if (!await Geolocator.isLocationServiceEnabled()) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Turn on location to record this route.'),
          ),
        );
      }
      return false;
    }
    if (!context.mounted) return false;
    if (await locations.requestPermission()) return context.mounted;
    final permission = await Geolocator.checkPermission();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Allow location access to record this route.'),
          action: permission == LocationPermission.deniedForever
              ? SnackBarAction(
                  label: 'Settings',
                  onPressed: Geolocator.openAppSettings,
                )
              : null,
        ),
      );
    }
  } on PlatformException {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Location is unavailable on this device.'),
        ),
      );
    }
  } on MissingPluginException {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Location is unavailable on this device.'),
        ),
      );
    }
  }
  return false;
}

Future<bool> enableFullCommuteRecording(BuildContext context) async {
  final settings = context.read<SettingsProvider?>();
  final enableSetting = settings?.recordTripPath == false;
  if (enableSetting) {
    final allowed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Turn on trip path recording?'),
        content: const Text(
          'This turns on Record trip path for this commute and future journeys. You can change it in Settings.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Turn on recording'),
          ),
        ],
      ),
    );
    if (!context.mounted || allowed != true) return false;
  }
  if (!await requestCommuteLocation(context)) return false;
  if (enableSetting) await settings?.setRecordTripPath(true);
  return context.mounted;
}
