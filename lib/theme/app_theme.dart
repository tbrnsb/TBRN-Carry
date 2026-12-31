import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

import 'app_accents.dart';
import 'app_motion_transitions.dart';
import 'app_palettes.dart';
import 'app_tokens.dart';
import 'design_roles.dart';

/// V2 visual identity for TBRN Carry.
///
/// Palette:
/// - Cream      #F0E1CA  (warm light surfaces)
/// - Khaki      #A8907D  (muted accents, secondary)
/// - Jet Black  #2B2722  (primary text / dark ink)
/// - Carafe     #4B392F  (primary brand, deep brown)
class AppColors {
  AppColors._();

  static const Color cream = Color(0xFFF0E1CA);
  static const Color khaki = Color(0xFFA8907D);
  static const Color jet = Color(0xFF2B2722);
  static const Color carafe = Color(0xFF4B392F);

  // Derived tones (harmonized with the palette)
  static const Color creamLight = Color(0xFFF8F1E5); // scaffold
  static const Color parchment = Color(0xFFE7D6BC); // container
  static const Color sand = Color(0xFFDDD0B8); // outline-ish
  static const Color mocha = Color(0xFF6B5646); // secondary dark
  static const Color latte = Color(0xFFEFE7DA); // subtle fill

  // Light-mode surface ladder.
  //
  // These exist because Material's container roles are what `Card`, `ListTile`,
  // menus, dialogs, bottom sheets, filled text fields, chips and snack bars all
  // paint themselves with. Leaving them unset made every one of them resolve to
  // the same cream as the page — surfaceContainerLow through surfaceContainerHigh
  // were all #f8f1e5 — so there was no elevation anywhere in light mode and every
  // card vanished into the background. A warm ladder, lightest at the top, gives
  // each component the right tone without any of them being hand-painted.
  static const Color surfaceLowest = Color(0xFFFDF9F2); // raised cards
  static const Color surfaceLow = Color(0xFFF8F1E5); // the page
  static const Color surfaceMid = Color(0xFFF3EADB);
  static const Color surfaceHigh = Color(0xFFEDE2CE);
  static const Color surfaceHighest = Color(0xFFE6DAC3);
  static const Color surfaceRecessed = Color(0xFFEADFCB);
  static const Color outlineSoft = Color(0xFFD8C7A8);

  // Dark-mode tones (near-black warm foundation, solid opaque surfaces)
  static const Color darkBackground = Color(0xFF100D0A); // app background
  static const Color darkSurface = Color(0xFF171310); // content surfaces
  static const Color darkSurfaceHigh = Color(0xFF221C16); // secondary surfaces
  static const Color darkBorder = Color(0xFF2E2720); // subtle opaque borders
  static const Color darkCream = Color(0xFFE8D9C2); // muted primary text
  // Dark ladder, same reason as the light one. These extend the two tones that
  // already existed rather than replacing them, so the surfaces the app already
  // painted keep their colour and Material's own components gain steps.
  static const Color darkSurfaceHigher = Color(0xFF2A231C);
  static const Color darkSurfaceMid = Color(0xFF1C1712);

  // Semantic (kept warm/desaturated to fit palette)
  static const Color success = Color(0xFF5C7A52);
  static const Color warning = Color(0xFFB07A2E);
  static const Color error = Color(0xFF9E4A38);
  static const Color info = Color(0xFF6E7F80);
}

/// Spacing scale used across the app.
class AppSpacing {
  AppSpacing._();

  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;

  static const EdgeInsets screenPadding = EdgeInsets.all(md);

  /// [screenPadding] with room at the BOTTOM for a floating action button.
  ///
  /// A FAB floats OVER the list, so with ordinary screen padding the last thing
  /// in a list sits underneath it: on the device the dock covered the "10 this
  /// month" count, the pager's page label, and a row's overflow menu. The
  /// content has to be able to scroll clear of the button, which means the
  /// padding has to be taller than the button.
  ///
  /// [fabSize] + [fabClearance]: the button's own 56dp plus 32dp of air, so the
  /// last row clears it by a comfortable margin rather than grazing its edge.
  static const double fabSize = 56;
  static const double fabClearance = fabSize + 32;

  static const EdgeInsets screenPaddingWithFab = EdgeInsets.only(
    left: md,
    top: md,
    right: md,
    bottom: fabClearance,
  );

  /// [screenPaddingWithFab] plus one [lg] of extra bottom room.
  ///
  /// FOR SCREENS THAT DRAW A SUBTITLE UNDER THE LAST ROW: the ordinary FAB
  /// clearance lets the last row reach the button's edge, which is not the same
  /// as clearing it once the row carries two more lines of text. Places and
  /// Transactions use this; every other FAB screen keeps [screenPaddingWithFab].
  static const double fabExtraClearance = fabClearance + lg;

  static const EdgeInsets screenPaddingWithFabExtra = EdgeInsets.only(
    left: md,
    top: md,
    right: md,
    bottom: fabExtraClearance,
  );
}

/// Motion durations. Nothing here exceeds 250ms: an app that takes half a
/// second to acknowledge a tap feels slow rather than smooth.
class AppMotion {
  AppMotion._();

  /// Progress bars, check/uncheck, and other small state changes.
  static const Duration fast = Duration(milliseconds: 180);

  /// Sheets and larger reveals.
  static const Duration medium = Duration(milliseconds: 220);

  /// The chip's selection dip: 0.96 back to 1.
  static const Duration chip = Duration(milliseconds: 150);

  /// The print-in slide and the balance count-up.
  static const Duration printIn = Duration(milliseconds: 220);

  /// Whether motion may run at all.
  ///
  /// ONE read of the platform's reduced-motion setting, so every component
  /// asks the same question and none of them can forget it. `disableAnimations`
  /// is what Android's "Remove animations" and iOS's Reduce Motion both set;
  /// a caller that needs a duration uses `enabled ? X : Duration.zero`, and a
  /// caller that would loop uses [enabled] to decide whether to loop at all.
  static bool enabled(BuildContext context) =>
      !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);

  /// A zero-duration AnimatedSize can invalidate its own layout. Skip its
  /// render object entirely when the user has turned off motion.
  static Widget resize(
    BuildContext context, {
    required Widget child,
    Duration duration = fast,
    Curve curve = Curves.linear,
  }) {
    if (!enabled(context)) return child;
    return AnimatedSize(
      duration: duration,
      curve: curve,
      alignment: Alignment.topCenter,
      child: child,
    );
  }
}

/// The three surface tiers the app is allowed to use.
///
/// Every screen previously used `Card(` with the same elevation, radius and
/// border, so a page of grouped content read as a page of identical flat boxes
/// with no hierarchy at all. Three tiers, used deliberately, give each screen
/// a reading order:
///
/// - [flat]   no border, tonal fill — list rows and list sections
/// - [raised] subtle border, tonal fill — grouped content
/// - [accent] primaryContainer fill — the single most important element on the
///   screen
///
/// [accent] is meant to be rare. If most things on a screen are accent, the
/// accent means nothing, which is the flat-everything problem wearing a
/// different hat.
enum AppSurfaceTier { flat, raised, accent }

/// Builds a surface from a tier, resolved against the current [ColorScheme].
///
/// Lives in the theme rather than in each screen so the tiers cannot drift.
class AppSurfaces {
  AppSurfaces._();

  /// Fill and border for a tier.
  ///
  /// Every fill comes out of the ACTIVE scheme's container roles rather than out
  /// of a named constant, which is what lets one tier work in every
  /// palette. Naming `AppColors.darkSurface` here is why the raised card stayed
  /// one palette's brown on Gruvbox's ink: the tier was pinned to one palette's step.
  ///
  /// The mapping, stated once, and it is BRIGHTNESS-AWARE:
  ///
  /// - light: [raised] is `surfaceContainerLowest` (a step LIGHTER than the
  ///   page), [flat] is `surfaceContainer` (between the page and a card)
  /// - dark:  [raised] is `surfaceContainerHigh` (a step LIGHTER than the page,
  ///   because on a dark page "raised" means further from the background toward
  ///   the reader, not darker), [flat] is `surfaceContainerHighest`
  ///
  /// Getting this wrong is invisible until a card looks like a hole: a dark
  /// palette whose raised tier is the DEEPEST step reads as a well punched
  /// through the page rather than as something sitting on it.
  static ({Color color, BorderSide border}) specFor(
    AppSurfaceTier tier,
    ColorScheme scheme,
  ) {
    final isDark = scheme.brightness == Brightness.dark;

    return switch (tier) {
      AppSurfaceTier.flat => (
        color: isDark
            ? scheme.surfaceContainerHighest
            : scheme.surfaceContainer,
        border: BorderSide.none,
      ),
      AppSurfaceTier.raised => (
        // One step above the page, with an edge, so a card has a visible
        // boundary.
        color: isDark
            ? scheme.surfaceContainerHigh
            : scheme.surfaceContainerLowest,
        border: BorderSide(color: scheme.outlineVariant),
      ),
      AppSurfaceTier.accent => (
        color: scheme.primaryContainer,
        border: BorderSide.none,
      ),
    };
  }
}

/// A surface at one of the three [AppSurfaceTier]s.
///
/// Built on [Material] rather than a decorated [Container] on purpose. A
/// Container paints a background but is not an ink surface, so a [ListTile] or
/// any other widget that paints its own background would hide the surface's
/// fill and Flutter asserts that its ink splashes are invisible. Material
/// carries the fill, the border and the ink in one place, which is what `Card`
/// was doing.
class AppSurface extends StatelessWidget {
  const AppSurface({
    super.key,
    required this.tier,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.md),
    this.margin,
    this.color,
    this.clipBehavior = Clip.none,
    this.borderRadius,
  });

  final AppSurfaceTier tier;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;

  /// Overrides the tier's fill.
  ///
  /// Only for a card that has to carry its own semantic colour, such as a
  /// context or warning card. Prefer choosing a tier: the point of the tiers is
  /// that a screen cannot quietly invent a fourth one.
  final Color? color;

  /// Clips the child to the surface's radius. Needed when the child paints
  /// past its own bounds, such as an [ExpansionTile]'s revealed content.
  final Clip clipBehavior;

  /// Overrides the surface radius. Defaults to the medium radius so every
  /// existing call site renders exactly as before; Phase 2B components pass
  /// [AppRadii.surfaceRadius] explicitly.
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final spec = AppSurfaces.specFor(tier, theme.colorScheme);
    final tokens = AppTokens.of(context);
    final side = tokens.isDot
        ? BorderSide(color: tokens.cardBorder, width: tokens.outlineWidth)
        : spec.border;

    // The outer Container carries the margin only. A Container with no colour
    // and no decoration is a pass-through, so the Material below is still the
    // nearest ink surface.
    return Container(
      margin: margin,
      child: Material(
        type: MaterialType.canvas,
        color: color ?? spec.color,
        shape: RoundedRectangleBorder(
          borderRadius: borderRadius ?? AppRadii.surfaceRadius,
          side: side,
        ),
        clipBehavior: clipBehavior,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// Corner radii used across the app.
///
/// TWO names, migrated fully in Phase 3C: `small`/`medium`/`large` are gone —
/// `small` became [control] (chips, buttons, small tiles), `medium` became
/// [surface] (cards, sheets, the hero), and `large` had no call sites left to
/// migrate.
/// Corner radii, named by ROLE.
///
/// The v3 scale replaces the uniform 10/16 mix: a slip has its own small
/// radius (its perforated edge needs a tighter corner than a card), cards and
/// controls have their own, and a sheet is the widest corner on the screen.
/// [AppTokens] carries the same numbers beside its colours so a component
/// reads both from one place.
class AppRadii {
  AppRadii._();

  /// Corners for the slip and other printed-paper surfaces.
  static const double slip = 6;

  /// Corners for interactive controls: chips, buttons, small tiles.
  static const double control = 12;

  /// Corners for content surfaces: cards, groups, the hero.
  static const double surface = 16;

  /// Corners for bottom sheets — the widest corner on the screen.
  static const double sheet = 28;

  /// Corners for a STATUS PILL: fully rounded, whatever its height.
  static const double pill = 999;

  static final BorderRadius slipRadius = BorderRadius.circular(slip);
  static final BorderRadius controlRadius = BorderRadius.circular(control);
  static final BorderRadius surfaceRadius = BorderRadius.circular(surface);
  static final BorderRadius sheetRadius = BorderRadius.circular(sheet);
  static final BorderRadius pillRadius = BorderRadius.circular(pill);
}

/// Ligatures and contextual alternates OFF, everywhere.
///
/// Bricolage's `calt`/`liga` substitutions were turning "How-tf" into a curly
/// "f" and joining "fruiti" across the f/i boundary: the glyph was correct
/// typography and wrong for a UI that has to render names, notes and typed
/// words exactly. These three features are attached to every style the app
/// paints, so no screen can accidentally opt back in.
const List<FontFeature> _noLigatures = [
  FontFeature.disable('liga'),
  FontFeature.disable('clig'),
  FontFeature.disable('calt'),
];

/// Tabular digits with ligatures off. Money keeps its fixed-width figures but
/// loses the joined glyphs, which otherwise reappeared on any amount.
const List<FontFeature> _tabularNoLigatures = [
  FontFeature.tabularFigures(),
  ..._noLigatures,
];

/// The type scale, named by ROLE rather than by size.
///
/// A screen that says `textTheme.titleMedium` is naming a MATERIAL slot and
/// inheriting whatever the slot happens to be; a screen that says
/// `AppType.screenTitle` is stating what the text IS. The values below are the
/// Phase 2A contract: named styles with fixed sizes, weights and tracking, so
/// the Phase 2B migration cannot quietly re-decide them per screen.
///
/// Styles are FUNCTIONS of the [ColorScheme] rather than constants, because
/// `meta` carries the secondary tone and a constant colour would be the
/// pinned-to-one-palette mistake [AppSurfaces.specFor] already had to undo.
class AppType {
  AppType._();

  static const String _family = 'Bricolage';

  /// The axes every style states. The display figure condenses to width 85 —
  /// the brief's "wide enough to read, narrow enough to fit a hero on a
  /// phone" — and everything else stays at the face's own width.
  static List<FontVariation> _variations({
    required double wght,
    double wdth = 100,
  }) => [FontVariation('wght', wght), FontVariation('wdth', wdth)];

  /// Display faces do not share axes. Doto has a weight axis but no width
  /// axis; asking it for width would be a silent no-op or a fallback.
  static List<FontVariation> _displayVariations(
    String family, {
    required double wght,
    double wdth = 100,
  }) => family == 'Doto'
      ? [FontVariation('wght', wght)]
      : _variations(wght: wght, wdth: wdth);

  /// The one big number on a screen: a balance, a hero figure.
  ///
  /// Tabular figures so the digits do not twitch as they count.
  static TextStyle displayFigure(
    ColorScheme scheme, {
    String family = _family,
  }) => TextStyle(
    fontFamily: family,
    fontSize: 40,
    fontWeight: family == 'Doto' ? FontWeight.w900 : FontWeight.w700,
    height: 1.05,
    letterSpacing: -0.5,
    color: scheme.onSurface,
    fontVariations: _displayVariations(
      family,
      wght: family == 'Doto' ? 900 : 700,
      wdth: 85,
    ),
    fontFeatures: _tabularNoLigatures,
  );

  /// The amount at the top of a form: Display, one step under the hero.
  ///
  /// 32 rather than the hero's 40, because the field still has to sit above
  /// its category picker and share the sheet with the keyboard at 1.3x. Same
  /// condensed figure and tabular digits as [displayFigure], so a number
  /// being typed reads as money rather than as an ordinary text field.
  static TextStyle displayAmount(
    ColorScheme scheme, {
    String family = _family,
  }) =>
      displayFigure(scheme, family: family).copyWith(fontSize: 32, height: 1.1);

  /// A card's headline figure: one step under the screen hero.
  ///
  /// The month card is a summary inside the Overview list, not the screen's
  /// subject, so its net reads at 36 rather than the hero's 40. It keeps the
  /// display figure's condensed width, weight and tabular digits, so money in
  /// a card is the same number as money everywhere else.
  static TextStyle cardFigure(ColorScheme scheme, {String family = _family}) =>
      displayFigure(scheme, family: family).copyWith(fontSize: 36, height: 1.1);

  /// The screen's own title, under the app bar.
  static TextStyle screenTitle(ColorScheme scheme, {String family = _family}) =>
      TextStyle(
        fontFamily: family,
        fontSize: 22,
        fontWeight: family == 'Doto' ? FontWeight.w900 : null,
        color: scheme.onSurface,
        fontVariations: _displayVariations(
          family,
          wght: family == 'Doto' ? 900 : 650,
        ),
        fontFeatures: _noLigatures,
      );

  /// The screen title with the active family's display face.
  static TextStyle screenTitleOf(BuildContext context) {
    final theme = Theme.of(context);
    final family = theme.extension<AppTokens>()?.displayFamily ?? _family;
    return screenTitle(theme.colorScheme, family: family);
  }

  /// Primary destinations share a display title. Allow the leading word to
  /// fit between the back button and the available actions on narrow phones.
  static Widget tabTitle(BuildContext context, String title) => FittedBox(
    alignment: AlignmentDirectional.centerStart,
    fit: BoxFit.scaleDown,
    child: Text(
      title,
      maxLines: 1,
      style: screenTitleOf(context)
          .copyWith(fontSize: 40, height: 1, letterSpacing: -1.3),
    ),
  );

  /// A list row's title.
  static TextStyle rowTitle(ColorScheme scheme) => TextStyle(
    fontFamily: _family,
    fontSize: 16,
    color: scheme.onSurface,
    fontVariations: _variations(wght: 650),
    fontFeatures: _tabularNoLigatures,
  );

  /// Ordinary reading text.
  static TextStyle body(ColorScheme scheme) => TextStyle(
    fontFamily: _family,
    fontSize: 15,
    fontWeight: FontWeight.w500,
    color: scheme.onSurface,
    fontVariations: _variations(wght: 500),
    fontFeatures: _noLigatures,
  );

  /// Supporting text in the secondary tone: dates, categories, captions.
  ///
  /// 13px, not 12.5: metadata is read, not skimmed past. 13/w500 against the
  /// secondary tone's measured AA floor is the smallest text the system
  /// allows, and section labels sit at the same 13 so a caption and a label
  /// cannot read as two different scales.
  static TextStyle meta(ColorScheme scheme) => TextStyle(
    fontFamily: _family,
    fontSize: 13,
    fontWeight: FontWeight.w500,
    color: scheme.onSurfaceVariant,
    fontVariations: _variations(wght: 500),
    fontFeatures: _tabularNoLigatures,
  );

  /// Small labels and section headers: 13px, semibold, NO letter tracking —
  // tracking was a device for capitals, and sentence case does not need it.
  static TextStyle label(ColorScheme scheme) => TextStyle(
    fontFamily: _family,
    fontSize: 13,
    fontWeight: FontWeight.w600,
    letterSpacing: 0,
    color: scheme.onSurfaceVariant,
    fontVariations: _variations(wght: 600),
    fontFeatures: _noLigatures,
  );

  /// Tabular digits with the ligature switches still attached, for callers
  /// that merge a money style and must not re-enable `liga`/`calt` by passing
  /// a bare `[FontFeature.tabularFigures()]`.
  static const List<FontFeature> tabularFigures = _tabularNoLigatures;
}

class AppTheme {
  AppTheme._();

  /// Solid backdrop for white text on the calendar, reports and progress cards.
  static Color banner(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    var color = scheme.primary;
    while (color.computeLuminance() > .18) {
      color = Color.alphaBlend(const Color(0x20000000), color);
    }
    return color;
  }

  /// The default palette, for a fresh install only.
  ///
  /// Saved theme names continue to take precedence on existing installs.
  static const AppPalette defaultPalette = AppPalette.generic;

  /// The default light theme.
  static ThemeData light() => _for(AppTheme.defaultPalette, Brightness.light);

  /// The default dark theme.
  static ThemeData dark() => _for(AppTheme.defaultPalette, Brightness.dark);

  /// The light theme for [palette].
  ///
  /// A dark-only palette has no light form, so this falls back to the dark one
  /// rather than inventing a light version. The Settings screen does not offer
  /// the combination in the first place — see [AppPaletteX.supportsLight] — so
  /// reaching this means a stored preference from a future palette, and a
  /// coherent dark screen is the better failure than a cream one in Gruvbox
  /// colours.
  static ThemeData lightFor(AppPalette palette) {
    if (AppPalettes.lightFor(palette) != null) {
      return _for(palette, Brightness.light);
    }
    return darkFor(palette);
  }

  /// The dark theme for [palette]. Every palette has one.
  static ThemeData darkFor(AppPalette palette) =>
      _for(palette, Brightness.dark);

  /// The theme for a FAMILY and a VARIANT.
  ///
  /// The shape the Settings picker speaks, and the one place the two-level
  /// choice is resolved. [ThemeVariant.system] is NOT handled here — it needs the
  /// platform brightness, which is `forSystem`'s job.
  static ThemeData forVariant(AppPalette palette, ThemeVariant variant) {
    final spec = AppPalettes.specFor(palette, variant);
    // Brightness comes from the RESOLVED SPEC, not from the requested variant.
    // A dark-only family asked for Light resolves to its dark spec, and building
    // that spec with Brightness.light would hand Material a dark ladder in a
    // light scheme — every card one step darker than the page, which is a hole
    // rather than a raised surface.
    final brightness = spec == AppPalettes.lightFor(palette)
        ? Brightness.light
        : Brightness.dark;
    return _base(
      _schemeFor(spec, brightness),
      scaffold: spec.background,
      spec: spec,
      designRoles: DesignRoles.forPalette(spec.palette, brightness),
    );
  }

  /// The theme for a FAMILY and a VARIANT — the shape the Settings picker uses.
  ///
  /// [ThemeVariant.system] resolves against the platform brightness, which is the
  /// one place `dart:ui`'s `PlatformDispatcher` is needed. Everything else is
  /// [forVariant] with a fixed brightness.
  static ThemeData forSystem(AppPalette palette) => forVariant(
    palette,
    WidgetsBinding.instance.platformDispatcher.platformBrightness ==
            Brightness.dark
        ? ThemeVariant.dark
        : ThemeVariant.light,
  );

  /// Builds the theme for a palette and a brightness.
  ///
  /// One builder for every combination, because the parts that differ between
  /// them are exactly the palette's own tokens and the brightness — and a
  /// per-palette `ThemeData` would have ten copies of the 120 lines of component
  /// themes below, which is ten places for them to drift.
  static ThemeData _for(AppPalette palette, Brightness brightness) {
    final spec = brightness == Brightness.dark
        ? AppPalettes.darkFor(palette)
        : (AppPalettes.lightFor(palette) ?? AppPalettes.darkFor(palette));
    final scheme = _schemeFor(spec, brightness);
    return _base(
      scheme,
      scaffold: spec.background,
      spec: spec,
      // The palette and brightness, not the resolved spec's own palette: a
      // dark-only family asked for light still gets the dark role set, because
      // `_for` already handed it the dark spec.
      designRoles: DesignRoles.forPalette(
        palette,
        AppPalettes.lightFor(palette) != null ? brightness : Brightness.dark,
      ),
    );
  }

  /// The [ColorScheme] for a palette's tokens.
  ///
  /// The container roles are the whole point of this method. Leaving them unset
  /// collapses `surfaceContainerLow` through `surfaceContainerHigh` onto the page
  /// colour, and those are the roles `Card`, `ListTile`, menus, dialogs, sheets,
  /// filled text fields, chips and snack bars paint themselves with — so with no
  /// ladder there is no elevation anywhere and every card vanishes. That is the
  /// bug `90a480a` fixed; filling these in per palette is what keeps
  /// every later palette from inheriting it.
  static ColorScheme _schemeFor(AppPaletteSpec spec, Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final dot = spec.palette == AppPalette.dot;

    // In light mode the primary is the palette's own strong colour and the
    // foreground on it is near-white. In dark mode that inverts: the primary is
    // the PALE tone and its foreground is the palette's darkest, or a saturated
    // mid-tone with pale text on it. Dot is the exception: its one red carries
    // white text in both variants, because that is the accent the family is
    // built around.
    final exact = spec.palette == AppPalette.fieldbook;
    final primary = dot || exact
        ? spec.primary
        : isDark
        ? spec.outline == spec.onSurface
              ? spec.primary
              : _paleFor(spec)
        : spec.primary;
    final onPrimary = dot || (exact && !isDark)
        ? const Color(0xFFFFFFFF)
        : isDark
        ? spec.background
        : const Color(0xFFFDF9F2);

    return ColorScheme(
      brightness: brightness,
      primary: primary,
      onPrimary: onPrimary,
      primaryContainer: spec.container,
      onPrimaryContainer:
          isDark && _contrastRatio(spec.primary, spec.container) >= 4.5
          ? spec.primary
          : spec.onSurface,
      secondary: spec.secondary,
      onSecondary: isDark ? spec.background : const Color(0xFFFDF9F2),
      secondaryContainer: spec.surfaceHighest,
      onSecondaryContainer: spec.onSurface,
      // A family may state its own tertiary (Solitude's steel); everything
      // else keeps the secondary it already shipped as its tertiary, which is
      // the colour it painted links with before this role existed.
      tertiary: spec.tertiary ?? spec.secondary,
      onTertiary: isDark ? spec.background : const Color(0xFFFDF9F2),
      tertiaryContainer: spec.surfaceHigh,
      onTertiaryContainer: spec.onSurface,
      error: spec.error,
      onError: isDark ? spec.background : const Color(0xFFFDF9F2),
      surface: spec.surfaceLow,
      onSurface: spec.onSurface,
      surfaceDim: spec.surfaceRecessed,
      surfaceBright: spec.surfaceLowest,
      surfaceContainerLowest: spec.surfaceLowest,
      surfaceContainerLow: spec.surfaceLow,
      surfaceContainer: spec.surfaceMid,
      surfaceContainerHigh: spec.surfaceHigh,
      surfaceContainerHighest: spec.surfaceHighest,
      onSurfaceVariant: _secondaryTextFor(spec, isDark),
      outline: spec.outline,
      outlineVariant: spec.outlineSoft,
      shadow: const Color(0xFF000000),
      inverseSurface: spec.onSurface,
      onInverseSurface: spec.background,
      inversePrimary: spec.primary,
    );
  }

  /// The dark-mode primary: the palette's own primary, lifted if it is too dark
  /// to read on a near-black page.
  ///
  /// Gruvbox's and Catppuccin's primaries are already pale and are used as they
  /// are. Gruvbox's amber and Solitude's grey both sit below 3:1 against their
  /// own backgrounds, so each is mixed toward its own text colour until it
  /// clears the threshold — computed rather than hand-picked so a palette edit
  /// cannot silently take the app back under 3:1.
  /// The sub-text colour, with a MEASURED floor.
  ///
  /// It used to be `isDark ? spec.outline : spec.secondary`, and both halves were
  /// wrong for body copy:
  ///
  /// - `spec.outline` is documented in `app_palettes.dart` as "a visible edge for
  ///   a raised card" — a BORDER token, chosen to be quiet. Measured, it put every
  ///   piece of sub-text in the app at **1.78 to 2.68:1** on a dark palette, which
  ///   is under even the 3:1 that non-text gets, let alone the 4.5 body copy
  ///   needs. That is why the chip labels, the "Search this month" hint, the
  ///   chart captions and every stat-tile sub-label looked nearly invisible —
  ///   across EVERY dark theme, because they all read this one token.
  /// - `spec.secondary` is a saturated accent being asked to do muted body text.
  ///   Catppuccin Latte measured 3.08–3.47:1 on it, so the light half failed too,
  ///   for a different reason: a chromatic accent at body-copy size is a
  ///   legibility problem a darker grey solves and a lighter grey does not.
  ///
  /// So it is COMPUTED, the same way [_paleFor] computes the primary: measure, and
  /// mix toward the palette's own ink until the ratio clears. A palette edit can
  /// then no longer silently put sub-text back under the floor, which is exactly
  /// how the outline token got here.
  ///
  /// **4.5:1, not 3:1.** This is body copy -- a caption, a hint, a label -- not an
  /// icon or a border. WCAG's 3:1 is the floor for non-text and for large text;
  /// anything under 18pt regular is body copy and gets 4.5. Choosing 3 here would
  /// have kept the bug and renamed it.
  ///
  /// Mixed toward [AppPaletteSpec.onSurface] in BOTH brightnesses, which is the
  /// light-mode answer too: an accent cannot become body text by being lightened,
  /// it has to move toward the ink the text is read against.
  static const double secondaryTextFloor = 4.5;

  static Color _secondaryTextFor(AppPaletteSpec spec, bool isDark) {
    final source = isDark ? spec.outline : spec.secondary;
    if (_clearsEverywhere(source, spec, isDark)) return source;

    final ink = spec.onSurface;
    var candidate = source;
    for (var i = 1; i <= 60; i++) {
      candidate = Color.lerp(candidate, ink, 0.04)!;
      if (_clearsEverywhere(candidate, spec, isDark)) return candidate;
    }
    // Unreachable in practice: `onSurface` is the ink the rest of the text is
    // painted with, so it clears by construction. Falling back to it rather than
    // returning something that still fails means a caller cannot tell "adjusted"
    // from "gave up" and would draw the original.
    return ink;
  }

  /// Whether [colour] clears the floor against every surface sub-text lands on.
  ///
  /// All of them, not just the page. Sub-text is drawn on a card, inside a list
  /// row and on a chip, and the WORST of those is what a user reads it against --
  /// Gruvbox's containerHigh measured 1.78 where its surface measured 2.41.
  static bool _clearsEverywhere(
    Color colour,
    AppPaletteSpec spec,
    bool isDark,
  ) {
    final surfaces = <Color>[
      spec.background,
      spec.surfaceLow,
      spec.surfaceLowest,
      spec.surfaceMid,
      spec.surfaceHigh,
      spec.surfaceHighest,
      // The accent card, which carries the balance figure's sub-label.
      spec.container,
    ];
    return surfaces.every(
      (surface) => _contrastRatio(colour, surface) >= secondaryTextFloor,
    );
  }

  static double _contrastRatio(Color a, Color b) {
    final la = _relativeLuminance(a);
    final lb = _relativeLuminance(b);
    final lighter = la > lb ? la : lb;
    final darker = la > lb ? lb : la;
    return (lighter + 0.05) / (darker + 0.05);
  }

  static Color _paleFor(AppPaletteSpec spec) {
    final background = spec.background;
    if (_relativeLuminance(spec.primary) / _relativeLuminance(background) >=
        3.0 / _contrastDenominator(background)) {
      return spec.primary;
    }
    var candidate = spec.primary;
    for (var i = 0; i < 12; i++) {
      candidate = Color.lerp(candidate, spec.onSurface, 0.12)!;
      final ratio =
          _relativeLuminance(candidate) / _contrastDenominator(background);
      if (ratio >= 3.0) return candidate;
    }
    return spec.onSurface;
  }

  static double _contrastDenominator(Color background) =>
      _relativeLuminance(background) > 0.0
      ? _relativeLuminance(background)
      : 1.0;

  static double _relativeLuminance(Color c) {
    double channel(double v) =>
        v <= 0.03928 ? v / 12.92 : _pow((v + 0.055) / 1.055, 2.4);
    return 0.2126 * channel(c.r) +
        0.7152 * channel(c.g) +
        0.0722 * channel(c.b);
  }

  static double _pow(double base, double exponent) {
    // ln then exp, so this needs no dart:math import in a theme file.
    if (base <= 0) return 0;
    return _exp(exponent * _ln(base));
  }

  static double _ln(double x) {
    // Natural log via a series around 1, then a few squarings. Only ever called
    // with values in (0, 2], where the series converges quickly.
    if (x <= 0) return double.negativeInfinity;
    var exponent = 0;
    var value = x;
    while (value > 2) {
      value /= 2;
      exponent++;
    }
    while (value < 1) {
      value *= 2;
      exponent--;
    }
    final z = (value - 1) / (value + 1);
    final z2 = z * z;
    var sum = 0.0;
    var term = z;
    for (var k = 1; k <= 21; k += 2) {
      sum += term / k;
      term *= z2;
    }
    return 2 * sum + exponent * 0.6931471805599453;
  }

  static double _exp(double x) {
    if (x > 3) return _exp(x / 2) * _exp(x / 2);
    var term = 1.0;
    var sum = 1.0;
    for (var i = 1; i <= 18; i++) {
      term *= x / i;
      sum += term;
    }
    return sum;
  }

  static ThemeData imported(
    Color seed,
    Brightness brightness, {
    Map<String, Color> roles = const {},
  }) {
    var s = ColorScheme.fromSeed(seedColor: seed, brightness: brightness);
    final dark = brightness == Brightness.dark;
    var success = dark ? const Color(0xff7cdeb1) : const Color(0xff046441);
    var data = s.primary;
    if (roles.isNotEmpty) {
      // Keep controls legible on both the page and its cards. Preserve an
      // authored colour exactly when it already meets the contrast target.
      Color paper(String key, Color fallback) {
        final color = roles[key];
        if (color == null) return fallback;
        final l = color.computeLuminance();
        return (dark ? l <= .11 : l >= .45) ? color : fallback;
      }

      final bg = paper('background', s.surface);
      final card = paper('surface', s.surfaceContainerLow);
      final end = dark ? Colors.white : Colors.black;
      Color lift(double t) => Color.lerp(card, end, t)!;
      final high = lift(.08);
      final base = [bg, card, high]
          .map((c) => c.computeLuminance())
          .reduce((a, b) => dark ? (a > b ? a : b) : (a < b ? a : b));
      Color legible(Color input) {
        for (var i = 0; i <= 20; i++) {
          final c = Color.lerp(input, end, i / 20)!;
          final l = c.computeLuminance();
          if ((dark ? (l + .05) / (base + .05) : (base + .05) / (l + .05)) >=
              4.5) {
            return c;
          }
        }
        return end;
      }

      Color on(Color c) =>
          c.computeLuminance() > .179 ? Colors.black : Colors.white;
      final text = legible(roles['text'] ?? s.onSurface);
      final primary = legible(seed);
      final accent = legible(roles['accent'] ?? s.tertiary);
      final error = legible(roles['error'] ?? s.error);
      success = legible(roles['success'] ?? success);
      data = legible(roles['data'] ?? primary);
      final container = roles['island'] ?? Color.lerp(card, primary, .13)!;
      final highlight = Color.lerp(card, accent, .13)!;
      s = s.copyWith(
        surface: bg,
        surfaceContainerLowest: bg,
        surfaceContainerLow: card,
        surfaceContainer: lift(.025),
        surfaceContainerHigh: lift(.05),
        surfaceContainerHighest: high,
        surfaceDim: dark ? bg : high,
        surfaceBright: dark ? high : card,
        primary: primary,
        onPrimary: on(primary),
        primaryContainer: container,
        onPrimaryContainer: on(container),
        secondary: accent,
        onSecondary: on(accent),
        secondaryContainer: highlight,
        onSecondaryContainer: on(highlight),
        tertiary: accent,
        onTertiary: on(accent),
        tertiaryContainer: highlight,
        onTertiaryContainer: on(highlight),
        onSurface: text,
        onSurfaceVariant: legible(Color.lerp(text, card, .24)!),
        outline: Color.lerp(text, card, .45),
        outlineVariant: Color.lerp(text, card, .8),
        surfaceTint: primary,
        error: error,
        onError: on(error),
      );
    }
    final spec = AppPaletteSpec(
      palette: AppPalette.fieldbook,
      background: s.surface,
      container: s.primaryContainer,
      outline: s.outline,
      primary: s.primary,
      secondary: s.secondary,
      tertiary: s.tertiary,
      onSurface: s.onSurface,
      surfaceLowest: s.surfaceContainerLowest,
      surfaceLow: s.surfaceContainerLow,
      surfaceMid: s.surfaceContainer,
      surfaceHigh: s.surfaceContainerHigh,
      surfaceHighest: s.surfaceContainerHighest,
      surfaceRecessed: s.surfaceDim,
      outlineSoft: s.outlineVariant,
      error: s.error,
      success: success,
      warning: dark ? const Color(0xffffc275) : const Color(0xff834600),
    );
    return _base(
      s,
      scaffold: s.surface,
      spec: spec,
      designRoles: DesignRoles(
        bg: s.surface,
        surface: s.surfaceContainerLow,
        surface2: s.surfaceContainerHigh,
        line: s.outlineVariant,
        text: s.onSurface,
        sub: s.onSurfaceVariant,
        primary: s.primary,
        onPrimary: s.onPrimary,
        accent: s.tertiary,
        green: spec.success,
        data: data,
        isDot: false,
      ),
    );
  }

  static ThemeData _base(
    ColorScheme scheme, {
    required Color scaffold,
    required AppPaletteSpec spec,
    required DesignRoles designRoles,
  }) {
    final isDark = scheme.brightness == Brightness.dark;
    final dot = spec.palette == AppPalette.dot;
    final textTheme = _typeScale(scheme);
    // The component vocabulary for THIS palette. The component themes below
    // read their ink, fill and outline from the same tokens the widgets do,
    // so a TextButton in a form and an AppButton beside it cannot disagree.
    final tokens = AppTokens.forSpec(spec, scheme);

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scaffold,
      textTheme: textTheme,
      // The palette's own second accents, where it declares any. A family with
      // one hue gets its primary and secondary back, so nothing that reads an
      // accent sees a colour the palette never had.
      extensions: <ThemeExtension<dynamic>>[
        AppAccents.from(scheme, spec),
        AppTokens.forSpec(spec, scheme),
        designRoles,
      ],
      // One settle motion for every pushed route. Android and the desktop
      // platforms use the app's shared-axis builder (the same horizontal
      // language as the tab switcher); iOS keeps its own horizontal push,
      // which is the idiom a swipe-back gesture is built around. Without this
      // every platform fell back to its default slide or zoom.
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: <TargetPlatform, PageTransitionsBuilder>{
          TargetPlatform.android: AppSharedAxisPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.linux: AppSharedAxisPageTransitionsBuilder(),
          TargetPlatform.macOS: AppSharedAxisPageTransitionsBuilder(),
          TargetPlatform.windows: AppSharedAxisPageTransitionsBuilder(),
          TargetPlatform.fuchsia: AppSharedAxisPageTransitionsBuilder(),
        },
      ),
      // Checkboxes are one of the app's main "something just changed" signals.
      focusColor: scheme.primary.withValues(alpha: .18),
      listTileTheme: ListTileThemeData(
        iconColor: scheme.onSurfaceVariant,
        titleTextStyle: AppType.rowTitle(scheme),
        subtitleTextStyle: AppType.meta(scheme),
        shape: RoundedRectangleBorder(borderRadius: AppRadii.controlRadius),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? scheme.primary
              : Colors.transparent,
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: scheme.surfaceContainerHighest,
        linearMinHeight: AppSpacing.xxs,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: scaffold,
        scrolledUnderElevation: 0,
        titleSpacing: AppSpacing.md,
        actionsPadding: const EdgeInsetsDirectional.only(end: 4),
        surfaceTintColor: Colors.transparent,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        centerTitle: false,
        titleTextStyle:
            AppType.screenTitle(scheme, family: tokens.displayFamily).copyWith(
              fontSize: 28,
              height: 1.05,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.85,
            ),
      ),
      // The one floating control on the app's busiest screen was the one
      // control this theme said nothing about, so it was Material's default:
      // M3's 16dp radius against the app's 10/14, and `primaryContainer` fill.
      // It floated over a donut, a card corner and a list row's lock icon.
      //
      // primary, like every other primary fill: a populates-list "new" action
      // is the screen's one primary, and it has to read as the same kind of
      // thing as the empty state's filled button rather than as a tinted
      // card. The empty states keep that filled AppButton; this is the
      // resting state once there is something to add to.
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: tokens.primary,
        foregroundColor: scheme.onPrimary,
        elevation: dot ? 0 : 1,
        focusElevation: dot ? 0 : 4,
        hoverElevation: dot ? 0 : 4,
        highlightElevation: dot ? 0 : 6,
        // The face travels with the style: a bare TextStyle here dropped
        // Bricolage and painted every extended FAB in the platform default.
        extendedTextStyle: textTheme.labelLarge!.copyWith(
          fontWeight: FontWeight.w600,
        ),
        shape: dot
            ? const StadiumBorder()
            : RoundedRectangleBorder(borderRadius: AppRadii.controlRadius),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadii.surfaceRadius,
          side: BorderSide(color: scheme.outlineVariant, width: 1),
        ),
        // One step above the page, from the scheme rather than a named
        // tone. A literal here is why a Card stayed cream on Gruvbox's ink.
        color: isDark
            ? scheme.surfaceContainerLow
            : scheme.surfaceContainerLowest,
        surfaceTintColor: Colors.transparent,
      ),
      // THE FIELD, stated once. Before this every form inherited a filled
      // box with no edge, so a shadeless rectangle on the page read as a
      // hole rather than a place to type. The field fill is its own token
      // (the scheme's high container), the resting edge is the 1px card
      // outline, focus is the primary fill, and the radius is the control
      // radius (12) like every other control.
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: tokens.field,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: AppRadii.controlRadius,
          borderSide: BorderSide(color: tokens.cardBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: AppRadii.controlRadius,
          borderSide: BorderSide(color: tokens.cardBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: AppRadii.controlRadius,
          borderSide: BorderSide(color: tokens.primary, width: 1.5),
        ),
        hintStyle: textTheme.bodyLarge?.copyWith(color: tokens.textSecondary),
        labelStyle: textTheme.bodyLarge?.copyWith(color: tokens.textSecondary),
        floatingLabelStyle: AppType.label(scheme)
            .copyWith(color: tokens.textSecondary),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: dot
            ? scheme.surfaceContainerHigh
            : scheme.secondaryContainer,
        labelStyle: textTheme.labelLarge!.copyWith(
          color: dot ? scheme.onSurface : scheme.onSecondaryContainer,
        ),
        secondaryLabelStyle: dot
            ? textTheme.labelLarge!.copyWith(color: scheme.onPrimary)
            : null,
        selectedColor: dot ? scheme.primary : null,
        side: dot
            ? BorderSide(
                color: scheme.outlineVariant,
                width: tokens.outlineWidth,
              )
            : BorderSide.none,
        shape: dot
            ? const StadiumBorder()
            : RoundedRectangleBorder(borderRadius: AppRadii.controlRadius),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          shape: dot
              ? const StadiumBorder()
              : RoundedRectangleBorder(borderRadius: AppRadii.controlRadius),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          textStyle: textTheme.labelLarge!.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: dot
              ? const StadiumBorder()
              : RoundedRectangleBorder(borderRadius: AppRadii.controlRadius),
          side: BorderSide(
            color: scheme.outline,
            width: dot ? tokens.outlineWidth : 1,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          // tertiary, globally. primary is the primary FILL (and the active
          // underline/route mark); a bare text action is information, so it
          // reads as a link. Every "See all", "Donut", "Heading home?" and
          // "Add stop" is one of these, not a second primary.
          foregroundColor: tokens.tertiary,
          textStyle: textTheme.labelLarge!.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      // THE OFF SWITCH. Material's default off track was a low-contrast
      // capsule that measured under 2:1 against the card — invisible. Off is
      // now a 1.5px textSecondary outline with a textSecondary thumb, so the
      // state reads at a glance without becoming the accent — primary is
      // reserved for "on", where the thumb gets the fill's own ink.
      switchTheme: SwitchThemeData(
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? tokens.primary
              : Colors.transparent,
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? Colors.transparent
              : tokens.textSecondary,
        ),
        trackOutlineWidth: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? 0.0 : 1.5,
        ),
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? scheme.onPrimary
              : tokens.textSecondary,
        ),
      ),
      menuTheme: dot
          ? const MenuThemeData(
              style: MenuStyle(elevation: WidgetStatePropertyAll(0)),
            )
          : null,
      popupMenuTheme: PopupMenuThemeData(
        elevation: dot ? 0 : 4,
        color: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        position: PopupMenuPosition.under,
        menuPadding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        shape: RoundedRectangleBorder(
          borderRadius: AppRadii.controlRadius,
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(borderRadius: AppRadii.surfaceRadius),
        backgroundColor: scheme.surface,
        elevation: dot ? 0 : null,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surface,
        elevation: dot ? 0 : null,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadii.sheet),
          ),
        ),
        showDragHandle: true,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: AppRadii.controlRadius),
        // A floating snackbar is positioned by the Scaffold above the 68dp
        // bottom navigation bar and above the 56dp FAB, so this inset is the
        // breathing gap around the message, not a second clearance: stacking
        // another 68+56 here would lift it well above both. What the inset
        // does guarantee is that the snackbar never sits flush against the
        // dock or the button even on a screen that has neither.
        insetPadding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.xs,
          AppSpacing.md,
          AppSpacing.xs,
        ),
        // M3's default action colour is `inversePrimary`, and this scheme's
        // inversePrimary is the palette's primary ink (dark in light mode) on
        // inverseSurface (also dark). Measured, the Undo label was about
        // 1.4:1 — present but unreadable. `onInverseSurface` is the role that
        // exists for ink on this surface, and it clears AA on every palette.
        actionTextColor: scheme.onInverseSurface,
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 68,
        backgroundColor: scheme.surfaceContainerLowest,
        surfaceTintColor: Colors.transparent,
        indicatorColor: dot ? scheme.primary : scheme.primaryContainer,
        indicatorShape: dot ? const StadiumBorder() : null,
        iconTheme: dot
            ? WidgetStateProperty.resolveWith(
                (states) => IconThemeData(
                  color: states.contains(WidgetState.selected)
                      ? scheme.onPrimary
                      : scheme.onSurfaceVariant,
                ),
              )
            : null,
        labelTextStyle: WidgetStatePropertyAll(
          AppType.label(scheme).copyWith(color: scheme.onSurface),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        thickness: 1,
        space: 1,
      ),
    );
  }

  /// The app's type scale.
  ///
  /// Before this the app referenced only titleSmall, titleMedium and bodySmall,
  /// so every screen read at the same weight and there was no entry point — the
  /// eye had nothing to land on. This keeps those three for supporting text and
  /// adds a real jump at the top, so each screen has exactly one number allowed
  /// to be large.
  ///
  /// The sizes are the Material 3 values, so nothing on screen shifts; what is
  /// new is that they are stated here rather than resolved at paint time. That
  /// matters: in this Flutter version every `fontSize` in the default text
  /// theme is null and the sizes only appear when a style is merged against the
  /// platform default, so a scale built on `ThemeData().textTheme` has no
  /// guaranteed size contrast at all — only the weights below.
  static TextTheme _typeScale(ColorScheme scheme) {
    TextStyle style(
      String role,
      double size, {
      FontWeight weight = FontWeight.w400,
      double? wght,
      Color? color,
    }) {
      // The MATERIAL slots carry Bricolage too, so every widget the framework
      // paints without an explicit style (app bars, dialogs, menus) reads in
      // the app's face. The variable weight rides FontVariation where the
      // scale names one the static consts do not have.
      return TextStyle(
        fontFamily: 'Bricolage',
        fontSize: size,
        fontWeight: weight,
        fontVariations: wght == null
            ? null
            : [FontVariation('wght', wght), const FontVariation('wdth', 100)],
        fontFeatures: _noLigatures,
        color: color ?? scheme.onSurface,
      );
    }

    return TextTheme(
      // The one number that matters on a screen.
      displayLarge: style(
        'displayLarge',
        57,
        weight: FontWeight.w700,
        wght: 700,
      ),
      displayMedium: style(
        'displayMedium',
        45,
        weight: FontWeight.w700,
        wght: 700,
      ),
      displaySmall: style('displaySmall', 36, wght: 700),
      // Section and screen titles: clearly above body, clearly below the
      // headline number.
      headlineLarge: style('headlineLarge', 32, wght: 700),
      headlineMedium: style('headlineMedium', 28, wght: 700),
      headlineSmall: style('headlineSmall', 24, wght: 650),
      titleLarge: style('titleLarge', 22, wght: 650),
      // Supporting titles. w600 rather than w700 so they do not compete with
      // the headline they sit under.
      titleMedium: style('titleMedium', 16, wght: 650),
      titleSmall: style('titleSmall', 14, wght: 650),
      bodyLarge: style('bodyLarge', 16, wght: 500),
      bodyMedium: style('bodyMedium', 15, wght: 500),
      // Supporting and secondary text sits back in the colour as well as down
      // in size, which is what keeps a screen from reading as one flat block.
      bodySmall: style(
        'bodySmall',
        12.5,
        wght: 500,
        color: scheme.onSurfaceVariant,
      ),
      labelLarge: style('labelLarge', 14, wght: 600),
      labelMedium: style(
        'labelMedium',
        12,
        wght: 600,
        color: scheme.onSurfaceVariant,
      ),
      labelSmall: style(
        'labelSmall',
        11,
        wght: 600,
        color: scheme.onSurfaceVariant,
      ),
    );
  }
}
