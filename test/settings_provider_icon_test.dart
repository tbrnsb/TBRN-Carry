import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';

/// The in-app half of the app-icon preference: what is stored, what is exposed,
/// and the one rule that is not a plain round-trip — turning "follow the palette"
/// off freezes what the user is looking at right now.
void main() {
  Future<SettingsProvider> loadedWith(Map<String, Object> stored) async {
    SharedPreferences.setMockInitialValues(stored);
    final provider = SettingsProvider();
    await provider.load();
    return provider;
  }

  group('defaults', () {
    test('follows the theme and uses the colour icon', () async {
      final provider = await loadedWith({});
      expect(provider.iconFollowsTheme, isTrue);
      expect(provider.iconMono, isFalse);
    });

    test('a fresh install is Generic with Gruvbox as the icon pack', () async {
      final provider = await loadedWith({});
      expect(provider.palette, AppPalette.generic);
      expect(provider.palette, AppTheme.defaultPalette);
      // Generic ships no artwork, so the effective fixed icon and the last
      // applied pack are the Gruvbox alias the manifest enables.
      expect(provider.iconFixedPalette, AppPalette.gruvbox);
      expect(provider.iconLastAppliedPalette, AppPalette.gruvbox);
    });

    test(
      'the fixed palette follows a stored palette that has an icon',
      () async {
        final catppuccin = await loadedWith({
          'theme_palette_name': 'catppuccin',
        });
        expect(catppuccin.iconFixedPalette, AppPalette.catppuccin);

        // A stored Generic theme still resolves to the last applied Gruvbox.
        final generic = await loadedWith({'theme_palette_name': 'generic'});
        expect(generic.iconFixedPalette, AppPalette.gruvbox);
      },
    );
  });

  group('persistence', () {
    test('iconMono persists under app_icon_mono', () async {
      SharedPreferences.setMockInitialValues({});
      final provider = SettingsProvider();
      await provider.load();

      await provider.setIconMono(true);

      expect(provider.iconMono, isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('app_icon_mono'), isTrue);

      final reloaded = SettingsProvider();
      await reloaded.load();
      expect(reloaded.iconMono, isTrue);
    });

    test('iconFollowsTheme persists under app_icon_follows_theme', () async {
      SharedPreferences.setMockInitialValues({});
      final provider = SettingsProvider();
      await provider.load();

      await provider.setIconFollowsTheme(false);

      expect(provider.iconFollowsTheme, isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('app_icon_follows_theme'), isFalse);

      final reloaded = SettingsProvider();
      await reloaded.load();
      expect(reloaded.iconFollowsTheme, isFalse);
    });

    test('iconFixedPalette persists under app_icon_fixed_palette', () async {
      SharedPreferences.setMockInitialValues({});
      final provider = SettingsProvider();
      await provider.load();

      await provider.setIconFixedPalette(AppPalette.gruvbox);

      expect(provider.iconFixedPalette, AppPalette.gruvbox);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('app_icon_fixed_palette'), 'gruvbox');

      final reloaded = SettingsProvider();
      await reloaded.load();
      expect(reloaded.iconFixedPalette, AppPalette.gruvbox);
    });

    test(
      'an unknown saved fixed palette falls back to the current palette',
      () async {
        final provider = await loadedWith({
          'theme_palette_name': 'dot',
          'app_icon_fixed_palette': 'terracotta',
        });
        expect(provider.iconFixedPalette, AppPalette.dot);
      },
    );
  });

  group('turning follow off freezes the current palette', () {
    test('saves the current palette when none was saved before', () async {
      SharedPreferences.setMockInitialValues({});
      final provider = SettingsProvider();
      await provider.load();
      await provider.setPalette(AppPalette.gruvbox);

      await provider.setIconFollowsTheme(false);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('app_icon_fixed_palette'), 'gruvbox');
      expect(provider.iconFixedPalette, AppPalette.gruvbox);
    });

    test('does not overwrite an already saved fixed palette', () async {
      SharedPreferences.setMockInitialValues({
        'theme_palette_name': 'gruvbox',
        'app_icon_fixed_palette': 'catppuccin',
      });
      final provider = SettingsProvider();
      await provider.load();

      await provider.setIconFollowsTheme(false);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('app_icon_fixed_palette'), 'catppuccin');
      expect(provider.iconFixedPalette, AppPalette.catppuccin);
    });
  });

  group('setters notify', () {
    test('each icon setter notifies its listeners once', () async {
      SharedPreferences.setMockInitialValues({});
      final provider = SettingsProvider();
      await provider.load();

      var notifications = 0;
      provider.addListener(() => notifications++);

      await provider.setIconMono(true);
      await provider.setIconFollowsTheme(false);
      await provider.setIconFixedPalette(AppPalette.dot);

      expect(notifications, 3);
    });
  });
}
