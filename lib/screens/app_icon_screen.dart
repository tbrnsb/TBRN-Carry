import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/app_icon_controls.dart';

/// The Settings editor for the launcher icon.
///
/// The setup page stages its choices behind Save; this page does not. Each tap
/// is written straight to [SettingsProvider], which then rebuilds this screen
/// (and the Settings row underneath it), so there is no Save button, no footer
/// and no seen marker. Back is the only exit.
class AppIconScreen extends StatelessWidget {
  const AppIconScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final scheme = Theme.of(context).colorScheme;
    final follows = settings.iconFollowsTheme;
    final genericFollowing = follows && !settings.palette.hasLauncherIcon;
    final effective = follows
        ? (settings.palette.hasLauncherIcon
              ? settings.palette
              : settings.iconLastAppliedPalette)
        : settings.iconFixedPalette;

    return Scaffold(
      appBar: AppBar(title: const Text('App icon')),
      body: ListView(
        padding: AppSpacing.screenPadding,
        children: [
          Text(
            'Should the icon change with your theme?',
            style: AppType.body(scheme),
          ),
          const SizedBox(height: AppSpacing.sm),
          AppIconFollowRadios(
            value: follows,
            onChanged: settings.setIconFollowsTheme,
          ),
          const SizedBox(height: AppSpacing.xs),
          if (genericFollowing)
            Text(
              '${settings.palette.label} has no launcher icon, so your icon stays as it is.',
              style: AppType.meta(scheme),
            )
          else
            Text(
              follows
                  ? 'The colour follows your theme. The icon style stays put.'
                  : 'This fixed icon will not change when your theme changes.',
              style: AppType.meta(scheme),
            ),
          const SizedBox(height: AppSpacing.sm),
          if (follows)
            AppIconCurrentRow(palette: effective, mono: settings.iconMono)
          else
            AppIconFixedPicker(
              selected: settings.iconFixedPalette,
              mono: settings.iconMono,
              onSelected: settings.setIconFixedPalette,
            ),
          const SizedBox(height: AppSpacing.sm),
          if (genericFollowing)
            Text(
              'Monochrome is kept for themes that have an icon.',
              style: AppType.meta(scheme),
            )
          else
            AppIconMonoSwitch(
              value: settings.iconMono,
              onChanged: settings.setIconMono,
            ),
        ],
      ),
    );
  }
}
