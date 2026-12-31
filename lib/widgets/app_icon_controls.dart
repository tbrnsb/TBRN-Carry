import 'package:flutter/material.dart';

import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/app_icon_preview.dart';

/// The four controls the app icon appears in, shared by the one-time setup and
/// the Settings editor.
///
/// The setup page OWNS its state and passes values plus callbacks; Settings
/// writes each change straight through to [SettingsProvider]. Nothing here
/// persists or navigates, so the two surfaces cannot drift apart on copy,
/// artwork or selection behaviour.

/// The order the fixed-icon picker uses: Solitude first, then the rest.
///
/// The Grid is separate because it leads with Generic; only a family with
/// launcher artwork appears here.
const List<AppPalette> appIconPaletteOrder = [
  AppPalette.solitude,
  AppPalette.catppuccin,
  AppPalette.gruvbox,
  AppPalette.dot,
  AppPalette.nord,
  AppPalette.tokyonight,
  AppPalette.everforest,
  AppPalette.rosepine,
];

/// The order the theme lists use: Generic first, then the other families.
///
/// Separate from [appIconPaletteOrder] because Fieldbook and Generic have no launcher artwork.
const List<AppPalette> themeGridOrder = [
  AppPalette.generic,
  AppPalette.fieldbook,
  AppPalette.solitude,
  AppPalette.catppuccin,
  AppPalette.gruvbox,
  AppPalette.dot,
  AppPalette.nord,
  AppPalette.tokyonight,
  AppPalette.everforest,
  AppPalette.rosepine,
];

/// "Yes, change it with my theme" / "No, keep one icon".
class AppIconFollowRadios extends StatelessWidget {
  const AppIconFollowRadios({
    super.key,
    required this.value,
    required this.onChanged,
  });

  /// True while the icon follows the app palette.
  final bool value;

  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _RadioRow(
          key: const ValueKey('icon-follow-yes'),
          label: 'Yes, change it with my theme',
          selected: value,
          onTap: () => onChanged(true),
        ),
        _RadioRow(
          key: const ValueKey('icon-follow-no'),
          label: 'No, keep one icon',
          selected: !value,
          onTap: () => onChanged(false),
        ),
      ],
    );
  }
}

/// The 64dp icon preview, its "Icon preview" label and its palette · style line.
///
/// "Preview", not "current": the setup page stages its choices, so calling the
/// icon current would claim a state the launcher does not have until Save.
class AppIconCurrentRow extends StatelessWidget {
  const AppIconCurrentRow({
    super.key,
    required this.palette,
    required this.mono,
  });

  final AppPalette palette;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = mono ? 'Monochrome' : 'Colour';

    return Semantics(
      container: true,
      excludeSemantics: true,
      label: 'Icon preview, ${palette.label}, $style',
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 72),
        child: Row(
          children: [
            AppIconPreview(palette: palette, mono: mono),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text('Icon preview', style: AppType.label(scheme)),
                  const SizedBox(height: 2),
                  Text(
                    '${palette.label} · $style',
                    style: AppType.rowTitle(scheme),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Four squircle chips: four columns at 300dp or wider, otherwise two.
class AppIconFixedPicker extends StatelessWidget {
  const AppIconFixedPicker({
    super.key,
    required this.selected,
    required this.mono,
    required this.onSelected,
  });

  final AppPalette selected;
  final bool mono;
  final ValueChanged<AppPalette> onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = mono ? 'Monochrome' : 'Colour';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Fixed icon', style: AppType.label(scheme)),
        const SizedBox(height: AppSpacing.xs),
        LayoutBuilder(
          builder: (context, constraints) {
            // Four columns only when there is both the width AND the text
            // scale for the longest name ("Catppuccin"). At 1.5x on a 360dp
            // phone a four-column chip is ~76dp, which ellipsized it.
            final textScale = MediaQuery.textScalerOf(context).scale(1);
            final four = constraints.maxWidth >= 300 && textScale < 1.3;
            final columns = four ? 4 : 2;
            final width =
                (constraints.maxWidth - AppSpacing.xs * (columns - 1)) /
                columns;
            return Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                for (final palette in appIconPaletteOrder)
                  SizedBox(
                    width: width,
                    child: _FixedIconChip(
                      palette: palette,
                      mono: mono,
                      style: style,
                      selected: palette == selected,
                      onTap: () => onSelected(palette),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

/// The "Monochrome icon" switch and its Android-tint support line.
///
/// ONE control, not a label beside a switch: the whole block is the tap target
/// and announces its toggled state once. The [Switch] stays as the visual, but
/// it is pointer-transparent and excluded from semantics so a label tap and a
/// switch tap cannot both fire and cancel each other out.
class AppIconMonoSwitch extends StatelessWidget {
  const AppIconMonoSwitch({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // The header and the question above own the section; this block is a
        // quieter, separate decision under a hairline.
        const SizedBox(height: AppSpacing.md),
        Divider(height: 1, thickness: 1, color: scheme.outlineVariant),
        const SizedBox(height: AppSpacing.md),
        Semantics(
          key: const ValueKey('icon-mono-block'),
          container: true,
          toggled: value,
          label: 'Monochrome icon',
          child: InkWell(
            onTap: () => onChanged(!value),
            borderRadius: BorderRadius.circular(AppRadii.control),
            child: ExcludeSemantics(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 52),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Monochrome icon',
                            // Body weight, not the loud row title: "App icon"
                            // and its question are the section's headings.
                            style: AppType.body(scheme),
                          ),
                          const SizedBox(height: AppSpacing.xxs),
                          Text(
                            'One colour, with the pocket cut out. Supported '
                            'Android launchers can tint it.',
                            style: AppType.meta(scheme),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    IgnorePointer(
                      child: Switch(
                        key: const ValueKey('icon-mono-switch'),
                        value: value,
                        onChanged: onChanged,
                      ),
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

class _RadioRow extends StatelessWidget {
  const _RadioRow({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      checked: selected,
      inMutuallyExclusiveGroup: true,
      excludeSemantics: true,
      label: label,
      onTap: onTap,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadii.control),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Row(
              children: [
                SizedBox(
                  width: 20,
                  height: 20,
                  child: Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: selected ? scheme.primary : scheme.outline,
                        width: 2,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: selected
                        ? Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              color: scheme.primary,
                              shape: BoxShape.circle,
                            ),
                          )
                        : null,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(child: Text(label, style: AppType.body(scheme))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FixedIconChip extends StatelessWidget {
  const _FixedIconChip({
    required this.palette,
    required this.mono,
    required this.style,
    required this.selected,
    required this.onTap,
  });

  final AppPalette palette;
  final bool mono;
  final String style;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(AppRadii.control);

    return Semantics(
      key: ValueKey('fixed-icon-${palette.name}'),
      container: true,
      button: true,
      selected: selected,
      excludeSemantics: true,
      label: '${palette.label} app icon, $style',
      hint: 'Double tap to use this fixed icon',
      onTap: onTap,
      child: Material(
        type: MaterialType.transparency,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 92),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: Column(
                children: [
                  AppIconPreview(
                    palette: palette,
                    mono: mono,
                    selected: selected,
                    // Every cell keeps the ring's footprint, so the selected
                    // chip does not grow and its label does not step down.
                    reserveRing: true,
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  // Scale the whole name down rather than clipping it: an
                  // ellipsized "Catppuccin" cannot be told from a shorter
                  // palette, and at 1.5x even two columns are tight.
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      palette.label,
                      maxLines: 1,
                      softWrap: false,
                      style: AppType.meta(scheme),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
