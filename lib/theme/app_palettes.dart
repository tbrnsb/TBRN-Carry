import 'package:flutter/material.dart';

import 'app_theme.dart';

/// A major COLOUR SCHEME: the first thing a user picks.
///
/// Ten families. A family is not a brightness — Catppuccin's dark is Mocha and
/// its light is Latte, and both are "Catppuccin". Choosing a family and then a
/// [ThemeVariant] is how the Settings screen is organised, because that is how
/// people think about a colour scheme: "I want the warm one" and then "in the
/// dark".
///
/// ORDER IS NOT LOAD-BEARING. The palette is persisted BY NAME. An earlier
/// build persisted an enum INDEX, and deleting a value silently re-themed saved
/// users: Solitude at index 2 read back as Gruvbox. Do not reintroduce an index.
/// Append values; never reorder or remove one without a migration.
enum AppPalette {
  solitude,
  catppuccin,
  gruvbox,
  dot,
  generic,
  nord,
  tokyonight,
  everforest,
  rosepine,
  fieldbook,
}

/// A brightness within a family.
///
/// [system] is a VARIANT, not a separate global mode. That sounds like a
/// distinction without one, and it matters: it is what lets a family be one row
/// in the picker with its variants under it, instead of a palette group and an
/// unrelated mode group the user has to reconcile.
enum ThemeVariant { system, light, dark }

extension AppPaletteX on AppPalette {
  String get label => switch (this) {
    AppPalette.catppuccin => 'Catppuccin',
    AppPalette.solitude => 'Solitude',
    AppPalette.gruvbox => 'Gruvbox',
    AppPalette.dot => 'Dot',
    AppPalette.fieldbook => 'Fieldbook',
    AppPalette.generic => 'Generic',
    AppPalette.nord => 'Nord',
    AppPalette.tokyonight => 'Tokyo Night',
    AppPalette.everforest => 'Everforest',
    AppPalette.rosepine => 'Rosé Pine',
  };

  /// The one line under the family name. Reused from the palette's own identity,
  /// not invented per screen, so the two cannot disagree.
  String get description => switch (this) {
    AppPalette.catppuccin => 'Pastel, blue and mint',
    AppPalette.solitude => 'Cold grey, steel and ink',
    AppPalette.gruvbox => 'Earth, amber and teal',
    AppPalette.dot => 'Black, white and one red',
    AppPalette.fieldbook => 'Deep teal, ice and lake blue',
    AppPalette.generic => 'Plain warm grey, paper and ink',
    AppPalette.nord => 'Arctic blue-grey, frost and aurora',
    AppPalette.tokyonight => 'Deep indigo, neon ink',
    AppPalette.everforest => 'Forest green, moss and earth',
    AppPalette.rosepine => 'Pine, rose, gold and iris',
  };

  /// Whether this family ships launcher artwork and an Android alias.
  ///
  /// Fieldbook and Generic ship neither. Every caller that builds an
  /// `assets/icons/<name>_*` path or flips an `<activity-alias>` must ask this
  /// first rather than inventing a `generic_colour.png` that does not exist.
  bool get hasLauncherIcon => switch (this) {
    AppPalette.solitude ||
    AppPalette.catppuccin ||
    AppPalette.gruvbox ||
    AppPalette.dot ||
    AppPalette.nord ||
    AppPalette.tokyonight ||
    AppPalette.everforest ||
    AppPalette.rosepine => true,
    AppPalette.fieldbook || AppPalette.generic => false,
  };

  /// The variants this family actually offers, in the order they are shown.
  ///
  /// Light is OMITTED for a dark-only family rather than rendered disabled.
  /// A disabled "Light" is a promise the app cannot keep, and tapping it and
  /// being snapped back to dark is worse than never offering it.
  List<ThemeVariant> get variants => switch (this) {
    AppPalette.catppuccin ||
    AppPalette.solitude ||
    AppPalette.dot ||
    AppPalette.fieldbook ||
    AppPalette.generic ||
    AppPalette.nord ||
    AppPalette.tokyonight ||
    AppPalette.everforest ||
    AppPalette.rosepine => const [
      ThemeVariant.system,
      ThemeVariant.light,
      ThemeVariant.dark,
    ],
    AppPalette.gruvbox => const [ThemeVariant.system, ThemeVariant.dark],
  };

  bool get supportsLight => variants.contains(ThemeVariant.light);

  /// The label for one variant of this family.
  ///
  /// Catppuccin's two are named Mocha and Latte because "Catppuccin dark" is not
  /// something anybody recognises — those are the names the palette has. Every
  /// other family uses the plain brightness names.
  String labelForVariant(ThemeVariant variant) => switch (this) {
    AppPalette.catppuccin => switch (variant) {
      ThemeVariant.system => 'System',
      ThemeVariant.light => 'Latte',
      ThemeVariant.dark => 'Mocha',
    },
    AppPalette.tokyonight => switch (variant) {
      ThemeVariant.system => 'System',
      ThemeVariant.light => 'Day',
      ThemeVariant.dark => 'Night',
    },
    AppPalette.rosepine => switch (variant) {
      ThemeVariant.system => 'System',
      ThemeVariant.light => 'Dawn',
      ThemeVariant.dark => 'Dark',
    },
    _ => switch (variant) {
      ThemeVariant.system => 'System',
      ThemeVariant.light => 'Light',
      ThemeVariant.dark => 'Dark',
    },
  };

  /// Whether [variant] is one this family offers.
  bool hasVariant(ThemeVariant variant) => variants.contains(variant);
}

/// The tokens a theme needs beyond the ladder.
///
/// A palette is not a hue swap. Material's container roles are what `Card`,
/// `ListTile`, menus, dialogs, sheets, filled text fields, chips and snack bars
/// paint themselves with, so leaving them unset collapses every one of them onto
/// the page colour and there is no elevation anywhere — which is the bug
/// `90a480a` fixed and which every new palette would otherwise inherit.
/// So each palette states all six levels, its own outline, and its own mapping
/// for the three [AppSurfaceTier]s.
@immutable
class AppPaletteSpec {
  const AppPaletteSpec({
    required this.palette,
    required this.background,
    required this.container,
    required this.outline,
    required this.primary,
    required this.secondary,
    required this.onSurface,
    required this.surfaceLowest,
    required this.surfaceLow,
    required this.surfaceMid,
    required this.surfaceHigh,
    required this.surfaceHighest,
    required this.surfaceRecessed,
    required this.outlineSoft,
    required this.error,
    required this.success,
    required this.warning,
    this.tertiary,
    this.expense,
    this.income,
    this.accentWarm,
    this.accentCool,
  });

  final AppPalette palette;

  /// The scaffold, one step above the page in the ladder's terms.
  final Color background;

  /// `primaryContainer` — the one accent surface per screen.
  final Color container;

  /// A visible edge for a raised card.
  final Color outline;

  final Color primary;
  final Color secondary;

  /// The ink on [background].
  final Color onSurface;

  /// The six-level ladder, lightest first.
  ///
  /// Ordered, and every level is a DIFFERENT colour: a ladder where two levels
  /// coincide is the original bug in a new palette, and it is invisible until a
  /// user sees a card that has no edge.
  ///
  /// No level may equal [background] either, which is a distinct failure with a
  /// distinct symptom. A tier that shares the page colour is not a faint card,
  /// it paints nothing at all — and `surfaceMid` is not only the light `flat`
  /// tier, it is `surfaceContainer`, which is what menus, dialogs, sheets,
  /// filled fields, chips and snack bars draw themselves with. Four palettes
  /// shipped with `surfaceMid == background`; in Catppuccin Latte that also
  /// made the `flat` tier invisible, because `specFor` reads `flat` from
  /// `surfaceContainer` in light mode. `test/palettes_test.dart` asserts every
  /// level clears both its neighbours and the page.
  final Color surfaceLowest;
  final Color surfaceLow;
  final Color surfaceMid;
  final Color surfaceHigh;
  final Color surfaceHighest;
  final Color surfaceRecessed;

  /// A softer border than [outline].
  final Color outlineSoft;

  final Color error;
  final Color success;
  final Color warning;

  /// The informational / link tone, when a family states one explicitly.
  ///
  /// Optional: a family that has not chosen one derives its tertiary from the
  /// scheme, which is its own secondary today.
  final Color? tertiary;

  /// Money OUT and money IN, when a family states them explicitly.
  ///
  /// Distinct from [error] and [success] because a family may want a warmer
  /// expense red or a softer income green than its status colours. Null means
  /// "use the error and success roles", which is what every existing palette
  /// already painted with.
  final Color? expense;
  final Color? income;

  /// A palette's SECOND accent, warm. Null when the family has only one.
  ///
  /// A single accent is why a whole screen can end up with no hierarchy: on
  /// Gruvbox the Active Journey card had its heading, its chips, its reminders
  /// and its call to action all in the same amber, and nothing could be read as
  /// more important than anything else. A second hue gives those elements
  /// something to be different FROM.
  ///
  /// Deliberately OPTIONAL rather than derived. These are hand-picked additions
  /// to a specific family, and inventing a second hue for a family that has not
  /// asked for one is how a palette quietly stops being itself.
  final Color? accentWarm;

  /// A palette's second accent, cool. See [accentWarm].
  final Color? accentCool;

  /// The full ladder as a list, in Material's own order.
  List<Color> get ladder => [
    surfaceLowest,
    surfaceLow,
    surfaceMid,
    surfaceHigh,
    surfaceHighest,
    surfaceRecessed,
  ];
}

/// Every palette's tokens, in one table.
///
/// One class per palette rather than one class with a colour argument, because
/// the ladder is the thing that has to be right and a parameterised builder is
/// how six levels quietly get derived from one hue again.
class AppPalettes {
  AppPalettes._();

  /// Dot, the monochrome matrix family.
  ///
  /// One red fill for actions and selection, black or off-white paper, and
  /// near-black or white surfaces. Expense is the ordinary ink so a minus sign
  /// reads as money out without borrowing the action colour; income keeps its
  /// own green.
  static const AppPaletteSpec dotLight = AppPaletteSpec(
    palette: AppPalette.dot,
    background: Color(0xFFF4F4F4),
    container: Color(0xFFE4E4E4),
    outline: Color(0xFF8A8A8A),
    primary: Color(0xFFD32F2F),
    secondary: Color(0xFF5A5A5A),
    onSurface: Color(0xFF000000),
    surfaceLowest: Color(0xFFFFFFFF),
    surfaceLow: Color(0xFFFCFCFC),
    surfaceMid: Color(0xFFF0F0F0),
    surfaceHigh: Color(0xFFE8E8E8),
    surfaceHighest: Color(0xFFE0E0E0),
    surfaceRecessed: Color(0xFFEDEDED),
    outlineSoft: Color(0xFFCFCFCF),
    error: Color(0xFFC1121F),
    success: Color(0xFF1F7A3E),
    warning: Color(0xFF8A5A00),
    tertiary: Color(0xFF3A3A3A),
    expense: Color(0xFF000000),
    income: Color(0xFF1F7A3E),
  );

  static const AppPaletteSpec dotDark = AppPaletteSpec(
    palette: AppPalette.dot,
    background: Color(0xFF000000),
    container: Color(0xFF141414),
    outline: Color(0xFF6A6A6A),
    primary: Color(0xFFD32F2F),
    secondary: Color(0xFFB3B3B3),
    onSurface: Color(0xFFFFFFFF),
    surfaceLowest: Color(0xFF050505),
    surfaceLow: Color(0xFF0A0A0A),
    surfaceMid: Color(0xFF101010),
    surfaceHigh: Color(0xFF161616),
    surfaceHighest: Color(0xFF1E1E1E),
    surfaceRecessed: Color(0xFF030303),
    outlineSoft: Color(0xFF262626),
    error: Color(0xFFFF6B7A),
    success: Color(0xFF5FD38A),
    warning: Color(0xFFE0A44A),
    tertiary: Color(0xFFB3B3B3),
    expense: Color(0xFFFFFFFF),
    income: Color(0xFF5FD38A),
  );

  static const AppPaletteSpec solitudeDark = AppPaletteSpec(
    palette: AppPalette.solitude,
    background: Color(0xFF101315),
    container: Color(0xFF28323B),
    outline: Color(0xFF4B4E55),
    primary: Color(0xFFA8ADB0),
    secondary: Color(0xFF798186),
    onSurface: Color(0xFFCACCCC),
    surfaceLowest: Color(0xFF080A0B),
    surfaceLow: Color(0xFF0C0E10),
    // Was #101315, which is `background` — see the ladder doc on the class.
    surfaceMid: Color(0xFF131618),
    surfaceHigh: Color(0xFF16191C),
    surfaceHighest: Color(0xFF1E242A),

    surfaceRecessed: Color(0xFF0A0C0D),
    outlineSoft: Color(0xFF2A2F34),
    error: Color(0xFFC8553D),
    success: Color(0xFF7CA08C),
    warning: Color(0xFFC0A16B),
    // Steel and the two money pigments. Measured on the scaffold: tertiary
    // 7.64:1, expense 6.88:1 and income 8.38:1, so all three clear the 4.5
    // body-copy floor as well as the 3:1 mark floor.
    tertiary: Color(0xFF8DA9C4),
    expense: Color(0xFFE8806F),
    income: Color(0xFF5FBF9F),
  );

  /// Solitude's light sibling: cold grey paper, steel accents, dark ink.
  ///
  /// The same family, not a tinted copy of the dark one. The page and the
  /// ladder are cool grey, the primary is the ink the text is read in, and the
  /// steel tertiary plus the money pigments are darkened until they clear AA on
  /// the light page. `_secondaryTextFor` still measures the metadata tone and
  /// mixes it toward the ink if a future edit takes it under the floor.
  static const AppPaletteSpec solitudeLight = AppPaletteSpec(
    palette: AppPalette.solitude,
    background: Color(0xFFEEF1F3),
    container: Color(0xFFDCE3E8),
    outline: Color(0xFF6E7A82),
    primary: Color(0xFF22313A),
    secondary: Color(0xFF4C5A63),
    onSurface: Color(0xFF14191D),
    surfaceLowest: Color(0xFFFFFFFF),
    surfaceLow: Color(0xFFF5F7F8),
    surfaceMid: Color(0xFFE9EDF0),
    surfaceHigh: Color(0xFFE2E7EA),
    surfaceHighest: Color(0xFFD8DFE3),
    surfaceRecessed: Color(0xFFE6EAED),
    outlineSoft: Color(0xFFCBD3D8),
    error: Color(0xFFB23A2A),
    success: Color(0xFF1F7A5E),
    warning: Color(0xFF8A5A00),
    // 5.09:1 on the page, 4.46 on the accent card; expense 5.24/4.59 and
    // income 4.62/4.05. Marks clear 3:1 on every surface, and the two money
    // tones clear 4.5 on the page and the raised card.
    tertiary: Color(0xFF3E6A8A),
    expense: Color(0xFFB23A2A),
    income: Color(0xFF1F7A5E),
  );

  /// Gruvbox, the dark original.
  ///
  /// Taken from the palette as Gruvbox publishes it -- the values the Omarchy
  /// Gruvbox theme ships -- rather than eyeballed, so `background`, `container`,
  /// `outline`, `primary` and the ladder are the real names of real colours:
  /// `background`, `selection`, `muted`, `yellow`, `dark_background`,
  /// `darker_background` and `lighter_background`.
  ///
  /// [accentWarm] and [accentCool] are additions rather than palette values.
  /// Gruvbox's own second accent is its blue (`#7DAEA3`), which is what
  /// [secondary] already carries as cyan-family; these two are warmer and
  /// quieter siblings of the amber so a card can have hierarchy without
  /// introducing a hue that fights the family.
  static const AppPaletteSpec gruvboxDark = AppPaletteSpec(
    palette: AppPalette.gruvbox,
    background: Color(0xFF282828), // background
    container: Color(0xFF504945), // selection
    outline: Color(0xFF665C54), // muted
    primary: Color(0xFFD8A657), // yellow
    secondary: Color(0xFF89B482), // cyan
    onSurface: Color(0xFFD4BE98), // foreground
    surfaceLowest: Color(0xFF1E1E1E), // dark_background
    surfaceLow: Color(0xFF232323),
    // Was #282828, which is `background` — see the ladder doc on the class.
    surfaceMid: Color(0xFF2B2B2B),
    surfaceHigh: Color(0xFF3C3836), // lighter_background
    surfaceHighest: Color(0xFF5E564F),
    surfaceRecessed: Color(0xFF161616), // darker_background
    outlineSoft: Color(0xFF4A4A4A),
    error: Color(0xFFEA6962), // red -- was the 256-colour #CC241D
    success: Color(
      0xFF98971A,
    ), // green is #A9B665, but this is the "neutral ok"
    warning: Color(0xFFD79921),
    accentWarm: Color(0xFFDE741D),
    accentCool: Color(0xFF779488),
  );

  /// The colours Gruvbox publishes, by name.
  ///
  /// Not theme tokens -- the spec above is what the app paints with. This is the
  /// palette's own vocabulary, kept so a chart or an illustration that needs a
  /// hue the spec does not carry can take it from the family rather than
  /// inventing one, and so the exact hexes are written down somewhere instead of
  /// being recalled from memory.
  static const Map<String, Color> gruvboxNamed = {
    'accent': Color(0xFF7DAEA3),
    'selection': Color(0xFF504945),
    'muted': Color(0xFF665C54),
    'background': Color(0xFF282828),
    'dark_background': Color(0xFF1E1E1E),
    'darker_background': Color(0xFF161616),
    'lighter_background': Color(0xFF3C3836),
    'foreground': Color(0xFFD4BE98),
    'dark_foreground': Color(0xFF7C6F64),
    'light_foreground': Color(0xFFBDAE93),
    'bright_foreground': Color(0xFFD4BE98),
    'red': Color(0xFFEA6962),
    'yellow': Color(0xFFD8A657),
    'orange': Color(0xFFE1875C),
    'green': Color(0xFFA9B665),
    'cyan': Color(0xFF89B482),
    'blue': Color(0xFF7DAEA3),
    'magenta': Color(0xFFD3869B),
    'brown': Color(0xFF70432E),
  };

  static const AppPaletteSpec catppuccinMocha = AppPaletteSpec(
    palette: AppPalette.catppuccin,
    background: Color(0xFF1E1E2E),
    container: Color(0xFF3B3D52),
    outline: Color(0xFF585B70),
    primary: Color(0xFF89B4FA),
    secondary: Color(0xFF94E2D5),
    onSurface: Color(0xFFCDD6F4),
    surfaceLowest: Color(0xFF161622),
    surfaceLow: Color(0xFF181825),
    // Was #1E1E2E, which is `background` — see the ladder doc on the class.
    surfaceMid: Color(0xFF212131),
    surfaceHigh: Color(0xFF313244),
    surfaceHighest: Color(0xFF49495E),
    surfaceRecessed: Color(0xFF13131F),
    outlineSoft: Color(0xFF45475A),
    error: Color(0xFFF38BA8),
    success: Color(0xFFA6E3A1),
    warning: Color(0xFFF9E2AF),
  );

  static const AppPaletteSpec catppuccinLatte = AppPaletteSpec(
    palette: AppPalette.catppuccin,
    background: Color(0xFFEFF1F5),
    container: Color(0xFFDCE0E8),
    outline: Color(0xFFACB0BE),
    primary: Color(0xFF1E66F5),
    secondary: Color(0xFF179299),
    onSurface: Color(0xFF4C4F69),
    surfaceLowest: Color(0xFFFFFFFF),
    surfaceLow: Color(0xFFF5F6FA),
    // Was #EFF1F5, which is `background`. `specFor` reads the light `flat` tier
    // from `surfaceContainer`, which is this slot, so a flat surface was
    // painting the page colour exactly and had no border to fall back on.
    surfaceMid: Color(0xFFE9ECF2),
    surfaceHigh: Color(0xFFE6E9EF),
    surfaceHighest: Color(0xFFDCE0E8),
    surfaceRecessed: Color(0xFFE9EBF1),
    outlineSoft: Color(0xFFCCD0DA),
    error: Color(0xFFD20F39),
    success: Color(0xFF40A02B),
    warning: Color(0xFFDF8E1D),
  );

  /// Generic, the deliberately plain family.
  ///
  /// Zero-chroma warm greys (R>G>B by one to four) and a paper-white accent,
  /// against Solitude's cool steel cast. Dark first; the light form is paper and
  /// ink rather than a tinted copy. Generic ships no launcher artwork.
  static const AppPaletteSpec genericDark = AppPaletteSpec(
    palette: AppPalette.generic,
    background: Color(0xFF1C1B19),
    container: Color(0xFF2A2724),
    outline: Color(0xFF7C776F),
    primary: Color(0xFFE8E4DC),
    secondary: Color(0xFFA9A49B),
    onSurface: Color(0xFFEEEBE5),
    surfaceLowest: Color(0xFF0E0D0C),
    surfaceLow: Color(0xFF131210),
    surfaceMid: Color(0xFF171513),
    surfaceHigh: Color(0xFF262320),
    surfaceHighest: Color(0xFF2F2C28),
    surfaceRecessed: Color(0xFF0A0908),
    outlineSoft: Color(0xFF3A3631),
    error: Color(0xFFEA7A72),
    success: Color(0xFF8ACAA3),
    warning: Color(0xFFDCB05A),
    tertiary: Color(0xFFC4BEB4),
    expense: Color(0xFFDB9276),
    income: Color(0xFF8ACAA3),
  );

  static const AppPaletteSpec genericLight = AppPaletteSpec(
    palette: AppPalette.generic,
    background: Color(0xFFF5F3EF),
    container: Color(0xFFE6E2DA),
    outline: Color(0xFF6F6A62),
    primary: Color(0xFF2B2925),
    secondary: Color(0xFF5B564F),
    onSurface: Color(0xFF1B1916),
    surfaceLowest: Color(0xFFFFFFFF),
    surfaceLow: Color(0xFFFAF8F4),
    surfaceMid: Color(0xFFF0EDE7),
    surfaceHigh: Color(0xFFE9E5DE),
    surfaceHighest: Color(0xFFE0DBD2),
    surfaceRecessed: Color(0xFFEDEAE4),
    outlineSoft: Color(0xFFD5D0C6),
    error: Color(0xFF9E2F2B),
    success: Color(0xFF2A6F47),
    warning: Color(0xFF7E5400),
    tertiary: Color(0xFF43403A),
    expense: Color(0xFF984830),
    income: Color(0xFF1E6B4C),
  );

  static const AppPaletteSpec fieldbookLight = AppPaletteSpec(
    palette: AppPalette.fieldbook,
    background: Color(0xFFF4F8F8),
    container: Color(0xFFD1EEE9),
    outline: Color(0xFF627B80),
    primary: Color(0xFF006860),
    secondary: Color(0xFF475F66),
    onSurface: Color(0xFF102E37),
    surfaceLowest: Color(0xFFFFFFFF),
    surfaceLow: Color(0xFFF4F8F8),
    surfaceMid: Color(0xFFECF3F3),
    surfaceHigh: Color(0xFFE2EEEE),
    surfaceHighest: Color(0xFFD8E6E7),
    surfaceRecessed: Color(0xFFD7E5E6),
    outlineSoft: Color(0xFFCDDCDD),
    error: Color(0xFFAF3426),
    success: Color(0xFF136848),
    warning: Color(0xFF835000),
    tertiary: Color(0xFF17587A),
    expense: Color(0xFFA53B22),
    income: Color(0xFF086749),
  );

  static const AppPaletteSpec fieldbookDark = AppPaletteSpec(
    palette: AppPalette.fieldbook,
    background: Color(0xFF0C1B22),
    container: Color(0xFF18463F),
    outline: Color(0xFF8CA7AA),
    primary: Color(0xFF85E0CE),
    secondary: Color(0xFFA5BEC1),
    onSurface: Color(0xFFE2F3F1),
    surfaceLowest: Color(0xFF0D1E26),
    surfaceLow: Color(0xFF122730),
    surfaceMid: Color(0xFF19333C),
    surfaceHigh: Color(0xFF203E47),
    surfaceHighest: Color(0xFF294951),
    surfaceRecessed: Color(0xFF09181D),
    outlineSoft: Color(0xFF2B4951),
    error: Color(0xFFFF9F95),
    success: Color(0xFF81D9B2),
    warning: Color(0xFFFFC686),
    tertiary: Color(0xFF9BCEF3),
    expense: Color(0xFFFFAE91),
    income: Color(0xFF83DCB9),
  );

  /// Nord: Polar Night ground, Snow Storm paper, Frost action and Aurora
  /// status.
  ///
  /// Every optional role is stated, so a Nord card never silently borrows
  /// Catppuccin's mint or the plain error red. The dark primary is the
  /// pale-mixed value the app actually paints; the light primary is the raw
  /// token.
  static const AppPaletteSpec nordDark = AppPaletteSpec(
    palette: AppPalette.nord,
    background: Color(0xFF2E3440),
    container: Color(0xFF3B4252),
    outline: Color(0xFF8C99AC),
    primary: Color(0xFF88C0D0),
    secondary: Color(0xFF81A1C1),
    onSurface: Color(0xFFECEFF4),
    surfaceLowest: Color(0xFF20252E),
    surfaceLow: Color(0xFF252B35),
    surfaceMid: Color(0xFF29303A),
    surfaceHigh: Color(0xFF383F4E),
    surfaceHighest: Color(0xFF434C5E),
    surfaceRecessed: Color(0xFF1A1E25),
    outlineSoft: Color(0xFF4E5868),
    error: Color(0xFFEDB0B5),
    success: Color(0xFFB4CD9C),
    warning: Color(0xFFEBCB8B),
    tertiary: Color(0xFF8FBCBB),
    expense: Color(0xFFEDB0B5),
    income: Color(0xFFB4CD9C),
    accentWarm: Color(0xFFD08770),
    accentCool: Color(0xFF8FBCBB),
  );

  static const AppPaletteSpec nordLight = AppPaletteSpec(
    palette: AppPalette.nord,
    background: Color(0xFFECEFF4),
    container: Color(0xFFD8DEE9),
    outline: Color(0xFF5C6B80),
    primary: Color(0xFF3D6187),
    secondary: Color(0xFF4C566A),
    onSurface: Color(0xFF2E3440),
    surfaceLowest: Color(0xFFFFFFFF),
    surfaceLow: Color(0xFFF5F7FA),
    surfaceMid: Color(0xFFE3E8EF),
    surfaceHigh: Color(0xFFDCE3EC),
    surfaceHighest: Color(0xFFD3DBE8),
    surfaceRecessed: Color(0xFFE9EDF3),
    outlineSoft: Color(0xFFC6D0DE),
    error: Color(0xFF9E3440),
    success: Color(0xFF3F6B4F),
    warning: Color(0xFF7C5A14),
    tertiary: Color(0xFF2F6B6B),
    expense: Color(0xFF9E3440),
    income: Color(0xFF3F6B4F),
    accentWarm: Color(0xFFA0523F),
    accentCool: Color(0xFF3F7C7C),
  );

  /// Tokyo Night: an indigo page with neon ink. Night is the default, Day is
  /// the daylight sibling (labelled Day, not Light).
  static const AppPaletteSpec tokyoNightDark = AppPaletteSpec(
    palette: AppPalette.tokyonight,
    background: Color(0xFF1A1B26),
    container: Color(0xFF24283B),
    outline: Color(0xFF7883B0),
    primary: Color(0xFF7AA2F7),
    secondary: Color(0xFF7DCFFF),
    onSurface: Color(0xFFC0CAF5),
    surfaceLowest: Color(0xFF13141D),
    surfaceLow: Color(0xFF161720),
    surfaceMid: Color(0xFF1E2030),
    surfaceHigh: Color(0xFF212536),
    surfaceHighest: Color(0xFF2B3049),
    surfaceRecessed: Color(0xFF0E0F16),
    outlineSoft: Color(0xFF2F3349),
    error: Color(0xFFF7768E),
    success: Color(0xFF9ECE6A),
    warning: Color(0xFFE0AF68),
    tertiary: Color(0xFFBB9AF7),
    expense: Color(0xFFF7768E),
    income: Color(0xFF9ECE6A),
    accentWarm: Color(0xFFFF9E64),
    accentCool: Color(0xFF7DCFFF),
  );

  static const AppPaletteSpec tokyoNightLight = AppPaletteSpec(
    palette: AppPalette.tokyonight,
    background: Color(0xFFE1E2E7),
    container: Color(0xFFD5D9E5),
    outline: Color(0xFF6C7599),
    primary: Color(0xFF2B57B8),
    secondary: Color(0xFF4E597D),
    onSurface: Color(0xFF1F2A52),
    surfaceLowest: Color(0xFFFFFFFF),
    surfaceLow: Color(0xFFF8F8FB),
    surfaceMid: Color(0xFFD8DAE4),
    surfaceHigh: Color(0xFFCFD3DF),
    surfaceHighest: Color(0xFFC7CCDA),
    surfaceRecessed: Color(0xFFE8E9EE),
    outlineSoft: Color(0xFFC9CEDA),
    error: Color(0xFFB01848),
    success: Color(0xFF3A6529),
    warning: Color(0xFF755616),
    tertiary: Color(0xFF7B3FA0),
    expense: Color(0xFFB01848),
    income: Color(0xFF3A6529),
    accentWarm: Color(0xFFB15C00),
    accentCool: Color(0xFF0E7C6B),
  );

  /// Everforest: forest ground, moss accent and earth ink, in a dark original
  /// and a warm-paper light form.
  static const AppPaletteSpec everforestDark = AppPaletteSpec(
    palette: AppPalette.everforest,
    background: Color(0xFF2D353B),
    container: Color(0xFF343F44),
    outline: Color(0xFF92A08F),
    primary: Color(0xFFA7C080),
    secondary: Color(0xFF83C092),
    onSurface: Color(0xFFD3C6AA),
    surfaceLowest: Color(0xFF20272B),
    surfaceLow: Color(0xFF252C31),
    surfaceMid: Color(0xFF293136),
    surfaceHigh: Color(0xFF313B41),
    surfaceHighest: Color(0xFF3D484D),
    surfaceRecessed: Color(0xFF1C2226),
    outlineSoft: Color(0xFF3D484D),
    error: Color(0xFFECA0A0),
    success: Color(0xFFA7C080),
    warning: Color(0xFFDBBC7F),
    tertiary: Color(0xFF7FBBB3),
    expense: Color(0xFFECA0A0),
    income: Color(0xFFA7C080),
    accentWarm: Color(0xFFE69875),
    accentCool: Color(0xFF83C092),
  );

  static const AppPaletteSpec everforestLight = AppPaletteSpec(
    palette: AppPalette.everforest,
    background: Color(0xFFFDF6E3),
    container: Color(0xFFE8E2CC),
    outline: Color(0xFF7A8478),
    primary: Color(0xFF48601C),
    secondary: Color(0xFF55604A),
    onSurface: Color(0xFF43524B),
    surfaceLowest: Color(0xFFFFFFFF),
    surfaceLow: Color(0xFFFBF5E6),
    surfaceMid: Color(0xFFF0EAD6),
    surfaceHigh: Color(0xFFE4DEC8),
    surfaceHighest: Color(0xFFDCD6C0),
    surfaceRecessed: Color(0xFFF4EEDC),
    outlineSoft: Color(0xFFD9D3BC),
    error: Color(0xFFA63A3C),
    success: Color(0xFF49682C),
    warning: Color(0xFF7E5A0C),
    tertiary: Color(0xFF2C6F62),
    expense: Color(0xFFA63A3C),
    income: Color(0xFF49682C),
    accentWarm: Color(0xFFA0522A),
    accentCool: Color(0xFF2C6F62),
  );

  /// Rosé Pine: pine and ink ground with rose, gold and iris accents.
  ///
  /// Rosé Pine has NO green. Foam carries "in" and links, love carries "out"
  /// and error, and gold warns. Do not invent a green to satisfy the money
  /// pair; the family's own palette has none.
  static const AppPaletteSpec rosePineDark = AppPaletteSpec(
    palette: AppPalette.rosepine,
    background: Color(0xFF191724),
    container: Color(0xFF26233A),
    outline: Color(0xFF7E7A99),
    primary: Color(0xFFC4A7E7),
    secondary: Color(0xFFEBBCBA),
    onSurface: Color(0xFFE0DEF4),
    surfaceLowest: Color(0xFF100E18),
    surfaceLow: Color(0xFF14121E),
    surfaceMid: Color(0xFF1D1B2B),
    surfaceHigh: Color(0xFF232036),
    surfaceHighest: Color(0xFF403D52),
    surfaceRecessed: Color(0xFF0C0A13),
    outlineSoft: Color(0xFF34314A),
    error: Color(0xFFF493AC),
    success: Color(0xFF9CCFD8),
    warning: Color(0xFFF6C177),
    tertiary: Color(0xFF9CCFD8),
    expense: Color(0xFFF493AC),
    income: Color(0xFF9CCFD8),
    accentWarm: Color(0xFFF6C177),
    accentCool: Color(0xFF9CCFD8),
  );

  static const AppPaletteSpec rosePineLight = AppPaletteSpec(
    palette: AppPalette.rosepine,
    background: Color(0xFFFAF4ED),
    container: Color(0xFFE8DED6),
    outline: Color(0xFF7C7790),
    primary: Color(0xFF66507A),
    secondary: Color(0xFF5B5776),
    onSurface: Color(0xFF575279),
    surfaceLowest: Color(0xFFFFFAF3),
    surfaceLow: Color(0xFFFDF7F0),
    surfaceMid: Color(0xFFF0E8E0),
    surfaceHigh: Color(0xFFE8DED7),
    surfaceHighest: Color(0xFFDCD2CB),
    surfaceRecessed: Color(0xFFF5EDE6),
    outlineSoft: Color(0xFFDFD8D2),
    error: Color(0xFF96405A),
    success: Color(0xFF246078),
    warning: Color(0xFF845410),
    tertiary: Color(0xFF246078),
    expense: Color(0xFF96405A),
    income: Color(0xFF246078),
    accentWarm: Color(0xFFA0522D),
    accentCool: Color(0xFF246078),
  );

  /// The light spec for [palette], or null when it has none.
  static AppPaletteSpec? lightFor(AppPalette palette) => switch (palette) {
    AppPalette.catppuccin => catppuccinLatte,
    AppPalette.solitude => solitudeLight,
    AppPalette.gruvbox => null,
    AppPalette.dot => dotLight,
    AppPalette.fieldbook => fieldbookLight,
    AppPalette.generic => genericLight,
    AppPalette.nord => nordLight,
    AppPalette.tokyonight => tokyoNightLight,
    AppPalette.everforest => everforestLight,
    AppPalette.rosepine => rosePineLight,
  };

  /// The dark spec for [palette]. Every palette has one.
  static AppPaletteSpec darkFor(AppPalette palette) => switch (palette) {
    AppPalette.solitude => solitudeDark,
    AppPalette.gruvbox => gruvboxDark,
    AppPalette.catppuccin => catppuccinMocha,
    AppPalette.dot => dotDark,
    AppPalette.fieldbook => fieldbookDark,
    AppPalette.generic => genericDark,
    AppPalette.nord => nordDark,
    AppPalette.tokyonight => tokyoNightDark,
    AppPalette.everforest => everforestDark,
    AppPalette.rosepine => rosePineDark,
  };

  /// The spec a family + variant resolves to.
  ///
  /// [variant] is a VARIANT, so [ThemeVariant.light] on a dark-only family
  /// resolves to that family's dark spec rather than to something invented. The
  /// Settings screen does not offer the combination — `AppPaletteX.variants` is
  /// the single list of what exists — so reaching it means a stored preference
  /// the picker cannot produce, and a coherent dark screen is the better failure.
  static AppPaletteSpec specFor(AppPalette palette, ThemeVariant variant) {
    if (variant == ThemeVariant.light) {
      return lightFor(palette) ?? darkFor(palette);
    }
    return darkFor(palette);
  }
}
