import 'package:shared_preferences/shared_preferences.dart';

/// The one-time appearance setup's gate.
///
/// The setup is for a genuinely fresh install that has never chosen a palette.
/// A saved palette — by name, or the legacy index an older build wrote — is
/// proof that this user already lives with an appearance, so the page must not
/// reappear for them. The seen marker closes the gate even when the second exit
/// was pressed and no palette was saved.
class AppearanceSetupStore {
  const AppearanceSetupStore();

  /// Present once the user has answered the page either way.
  static const String seenKey = 'appearance_setup_seen';

  /// The current palette key, written by every Save.
  static const String paletteNameKey = 'theme_palette_name';

  /// The pre-name palette key. Read-only here: its mere presence means the
  /// install predates the setup, so the page does not belong in front of it.
  static const String legacyPaletteKey = 'theme_palette';

  /// Whether the setup may be shown.
  ///
  /// Deliberately checks for the KEYS and not their values: a corrupt or
  /// unrecognised stored palette still means the user has one, and showing a
  /// "choose a default" page over it would be wrong.
  Future<bool> shouldShow() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(seenKey) == true) return false;
    if (prefs.containsKey(paletteNameKey)) return false;
    if (prefs.containsKey(legacyPaletteKey)) return false;
    return true;
  }

  /// Records that the page was answered, so it never appears again.
  Future<void> markSeen() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(seenKey, true);
  }
}
