import 'package:flutter/material.dart';

import 'package:daily_companion/services/app_haptics.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/services/appearance_setup_store.dart';
import 'package:daily_companion/screens/theme_preview_screen.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/app_icon_controls.dart';
import 'package:daily_companion/widgets/app_motion.dart';
import 'package:daily_companion/widgets/theme_landscape.dart';

/// The once-per-install appearance page, shown before the first-run tour.
///
/// Palette and icon choices are staged. The valley and icon preview
/// update immediately, but [SettingsProvider] is not touched and the page
/// chrome does not re-theme. Save writes all four values and the seen marker.
/// The second exit — "Skip for now", or "Discard changes" once something is
/// staged — writes only the seen marker and leaves the user's existing
/// preferences alone. The system back button writes nothing.
class AppearanceSetupScreen extends StatefulWidget {
  const AppearanceSetupScreen({
    super.key,
    required this.settings,
    this.onPracticeChanged,
    this.store = const AppearanceSetupStore(),
  });

  final SettingsProvider settings;
  final ValueChanged<bool>? onPracticeChanged;
  final AppearanceSetupStore store;

  @override
  State<AppearanceSetupScreen> createState() => _AppearanceSetupScreenState();
}

class _AppearanceSetupScreenState extends State<AppearanceSetupScreen> {
  final GlobalKey _appIconSection = GlobalKey();
  late AppPalette _palette;
  late bool _follow;
  late AppPalette _fixed;
  late bool _mono;

  /// Whether [_fixed] has become a real frozen choice.
  ///
  /// False until the first "No, keep one icon", which freezes the currently
  /// staged theme. Once true, theme edits and Yes/No round-trips never move it.
  bool _fixedTouched = false;
  bool _practice = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _palette = widget.settings.palette;
    _follow = widget.settings.iconFollowsTheme;
    _fixed = widget.settings.iconFixedPalette;
    _mono = widget.settings.iconMono;
  }

  /// What the launcher icon currently shows — the staged theme while following,
  /// the frozen palette otherwise.
  ///
  /// A theme without a launcher icon keeps the last applied pack.
  AppPalette get _effectiveIconPalette => _follow
      ? (_palette.hasLauncherIcon
            ? _palette
            : widget.settings.iconLastAppliedPalette)
      : _fixed;

  bool get _followingWithoutArtwork => _follow && !_palette.hasLauncherIcon;

  /// Whether Save would change anything the provider already holds.
  ///
  /// Compares what Save actually WRITES: the theme, the follow choice and mono
  /// always; the fixed palette only while not following. A No-then-Yes round
  /// trip therefore does not count as a change, because it would not persist
  /// one.
  bool get _hasStagedChanges {
    final settings = widget.settings;
    if (_palette != settings.palette) return true;
    if (_follow != settings.iconFollowsTheme) return true;
    if (_mono != settings.iconMono) return true;
    if (!_follow && _fixed != settings.iconFixedPalette) return true;
    return false;
  }

  void _selectTheme(AppPalette palette) {
    if (palette == _palette) return;
    AppHaptics.select();
    setState(() => _palette = palette);
  }

  /// Previews a family without staging it.
  ///
  /// `Use this theme` returns the previewed family, which is staged exactly as
  /// a card tap would stage it; `Back` returns null and changes nothing.
  Future<void> _previewTheme(AppPalette palette) async {
    final chosen = await Navigator.of(context).push<AppPalette>(
      MaterialPageRoute<AppPalette>(
        builder: (_) => ThemePreviewScreen(
          settings: widget.settings,
          palette: palette,
          source: ThemePreviewSource.setup,
        ),
      ),
    );
    if (chosen != null && mounted) {
      setState(() => _palette = chosen);
    }
  }

  void _setFollow(bool follow) {
    setState(() {
      if (!follow && !_fixedTouched) {
        // Freeze the icon shown before the user switches to a fixed choice.
        _fixed = _palette.hasLauncherIcon
            ? _palette
            : widget.settings.iconLastAppliedPalette;
        _fixedTouched = true;
      }
      _follow = follow;
    });
  }

  void _selectFixed(AppPalette palette) {
    setState(() {
      _fixed = palette;
      _fixedTouched = true;
    });
  }

  Future<void> _finish({required bool save}) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      if (save) {
        final settings = widget.settings;
        final saveIcon =
            Theme.of(context).platform == TargetPlatform.android &&
            !_followingWithoutArtwork;
        await settings.setPalette(_palette);
        if (saveIcon) {
          await settings.setIconFollowsTheme(_follow);
          if (!_follow) await settings.setIconFixedPalette(_fixed);
          await settings.setIconMono(_mono);
        }
      }
      await widget.store.markSeen();
      if (mounted && ModalRoute.isCurrentOf(context) == true) {
        Navigator.of(context).pop();
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Couldn’t save your choices. Please try again.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final showLauncher = Theme.of(context).platform == TargetPlatform.android;
    final pinned =
        MediaQuery.sizeOf(context).height > 600 &&
        MediaQuery.textScalerOf(context).scale(1) < 1.5;
    final sample = AppTheme.forVariant(
      _palette,
      Theme.of(context).brightness == Brightness.light
          ? ThemeVariant.light
          : ThemeVariant.dark,
    );
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  'Choose a theme',
                  style: Theme.of(context).textTheme.headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
            ),
            if (showLauncher)
              TextButton.icon(
                onPressed: () {
                  final section = _appIconSection.currentContext;
                  if (section != null) {
                    Scrollable.ensureVisible(
                      section,
                      duration: AppMotion.enabled(context)
                          ? AppMotion.medium
                          : Duration.zero,
                      curve: Curves.easeOutCubic,
                    );
                  }
                },
                icon: const Icon(Icons.apps_rounded, size: 18),
                label: const Text('App icon'),
              ),
          ],
        ),
        const SizedBox(height: 10),
        ThemeLandscape(
          name: _palette.label,
          scheme: sample.colorScheme,
          onPreview: () => _previewTheme(_palette),
        ),
        const SizedBox(height: 12),
      ],
    );
    final motion = AppMotion.enabled(context);
    final iconPreview = AppIconCurrentRow(
      key: ValueKey('icon-preview-${_effectiveIconPalette.name}'),
      palette: _effectiveIconPalette,
      mono: _mono,
    );

    return Scaffold(
      body: AbsorbPointer(
        absorbing: _saving,
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              if (pinned)
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 592),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      child: header,
                    ),
                  ),
                ),
              Expanded(
                child: SingleChildScrollView(
                  key: const ValueKey('appearance-setup-scroll'),
                  padding: EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    pinned ? 0 : 12,
                    AppSpacing.md,
                    AppSpacing.lg,
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: StaggeredReveal(
                        duration: AppMotion.medium,
                        spacing: AppSpacing.lg,
                        debugLabel: 'appearance-setup-reveal',
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (!pinned) header,
                              for (final p in themeGridOrder)
                                ThemeChoice(
                                  key: ValueKey('theme-card-${p.name}'),
                                  title: p.label,
                                  subtitle: p.description,
                                  swatch: ThemeInks(p),
                                  badge: p == AppTheme.defaultPalette
                                      ? 'Default'
                                      : null,
                                  selected: p == _palette,
                                  choose: () => _selectTheme(p),
                                  preview: () => _previewTheme(p),
                                  previewKey: ValueKey(
                                    'theme-preview-action-${p.name}',
                                  ),
                                ),
                              const SizedBox(height: 12),
                              Text(
                                showLauncher
                                    ? 'You can change the theme and launcher icon later in Settings.'
                                    : 'Change your theme anytime in Settings.',
                                style: AppType.meta(scheme),
                              ),
                            ],
                          ),
                          if (showLauncher)
                            Column(
                              key: _appIconSection,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Semantics(
                                  header: true,
                                  child: Text(
                                    'App icon',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium,
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.xs),
                                Text(
                                  'Should the icon change with your theme?',
                                  style: AppType.body(scheme),
                                ),
                                const SizedBox(height: AppSpacing.sm),
                                AppIconFollowRadios(
                                  value: _follow,
                                  onChanged: _setFollow,
                                ),
                                const SizedBox(height: AppSpacing.sm),
                                if (_follow) ...[
                                  motion
                                      ? AnimatedSwitcher(
                                          duration: AppMotion.medium,
                                          switchInCurve: Curves.easeOutCubic,
                                          switchOutCurve: Curves.easeInCubic,
                                          child: iconPreview,
                                        )
                                      : iconPreview,
                                  if (_followingWithoutArtwork) ...[
                                    const SizedBox(height: AppSpacing.xs),
                                    Text(
                                      '${_palette.label} has no launcher icon, so '
                                      'your icon stays as it is.',
                                      style: AppType.meta(scheme),
                                    ),
                                  ],
                                ] else
                                  AppIconFixedPicker(
                                    selected: _fixed,
                                    mono: _mono,
                                    onSelected: _selectFixed,
                                  ),
                                const SizedBox(height: AppSpacing.sm),
                                if (_followingWithoutArtwork)
                                  Text(
                                    'Monochrome is kept for themes that have an '
                                    'icon.',
                                    style: AppType.meta(scheme),
                                  )
                                else
                                  AppIconMonoSwitch(
                                    value: _mono,
                                    onChanged: (value) =>
                                        setState(() => _mono = value),
                                  ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (widget.onPracticeChanged != null) const Divider(height: 1),
              if (widget.onPracticeChanged != null)
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: CheckboxListTile(
                      key: const ValueKey('setup-practice'),
                      controlAffinity: ListTileControlAffinity.leading,
                      dense: true,
                      visualDensity: VisualDensity.compact,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                      ),
                      value: _practice,
                      title: Text(
                        'Start with a practice tour',
                        style: AppType.body(scheme),
                      ),
                      onChanged: (v) {
                        if (v == null) return;
                        setState(() => _practice = v);
                        widget.onPracticeChanged!(v);
                      },
                    ),
                  ),
                ),
              _Footer(
                onSave: () => _finish(save: true),
                onKeepDefaults: () => _finish(save: false),
                hasChanges: _hasStagedChanges,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({
    required this.onSave,
    required this.onKeepDefaults,
    required this.hasChanges,
  });

  final VoidCallback onSave;
  final VoidCallback onKeepDefaults;

  /// Whether a staged value differs from the provider's current one.
  final bool hasChanges;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.sm,
                AppSpacing.md,
                AppSpacing.sm,
              ),
              child: OverflowBar(
                spacing: 8,
                alignment: MainAxisAlignment.spaceBetween,
                overflowAlignment: OverflowBarAlignment.end,
                children: [
                  TextButton(
                    key: const ValueKey('appearance-setup-keep-defaults'),
                    onPressed: onKeepDefaults,
                    child: Text(
                      hasChanges ? 'Discard changes' : 'Skip for now',
                    ),
                  ),
                  FilledButton.icon(
                    key: const ValueKey('appearance-setup-save'),
                    onPressed: onSave,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(132, 50),
                    ),
                    label: const Text('Save'),
                    icon: const Icon(Icons.arrow_forward_rounded),
                    iconAlignment: IconAlignment.end,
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
