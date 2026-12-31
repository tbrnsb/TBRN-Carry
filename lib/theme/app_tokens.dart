import 'package:flutter/material.dart';

import 'app_palettes.dart';

/// The component vocabulary every theme carries as a [ThemeExtension].
///
/// The tokens are SEMANTIC, not a palette's private nouns: a money surface is a
/// **slip** (a contrasting paper with its own ink), the primary accent is
/// `primary`, money OUT is `expense` and money IN is `income`, and links/info
/// are `tertiary`. No palette states a fixed value here — each token is derived
/// from the active [ColorScheme] and [AppPaletteSpec], so every family gets a
/// coherent component set and none of them can drift into another's identity.
///
/// The one derived pair is [slipNegative] / [slipPositive]: they start from the
/// palette's expense/income pigments and move in lightness toward [slipInk]
/// until they clear 4.5:1 on [slip]. A pigment tuned for the page is not
/// necessarily readable on inverted paper, and the slip is the one surface that
/// inverts between light and dark.
@immutable
class AppTokens extends ThemeExtension<AppTokens> {
  /// The ground under a dark map.
  ///
  /// Map tiles are drawn on top of this, and the map is not a themed widget
  /// surface: a colour derived from the page washes out the tile edges. The
  /// value is deliberately neutral so every dark palette reads the same
  /// geography.
  static const Color mapGround = Color(0xFF15181B);

  const AppTokens({
    required this.slip,
    required this.slipInk,
    required this.slipNegative,
    required this.slipPositive,
    required this.primary,
    required this.tertiary,
    required this.expense,
    required this.income,
    required this.warning,
    required this.outline,
    required this.perforationPitch,
    required this.leaderPitch,
    required this.card,
    required this.field,
    required this.cardBorder,
    required this.disabledFill,
    required this.textPrimary,
    required this.textSecondary,
    required this.slipRadius,
    required this.cardRadius,
    required this.controlRadius,
    required this.sheetRadius,
    required this.displayFamily,
    required this.outlineWidth,
  });

  /// The money surface: `inverseSurface`, so it contrasts with the page in
  /// both brightnesses.
  final Color slip;

  /// The ink on [slip].
  final Color slipInk;

  /// Money OUT printed on the [slip], darkened or lightened until AA.
  final Color slipNegative;

  /// Money IN printed on the [slip], darkened or lightened until AA.
  final Color slipPositive;

  /// The primary accent: actions, the active journey, the route line.
  final Color primary;

  /// Links and informational colour.
  final Color tertiary;

  /// Money out.
  final Color expense;

  /// Money in.
  final Color income;

  /// The "last fifth" signal: a budget near its limit, never a passed one.
  ///
  /// From the palette's own `warning`, so a family keeps its warm tone instead
  /// of every theme borrowing the default one.
  final Color warning;

  /// The hairline a card edge draws.
  final Color outline;

  /// The object-card fill. `AppCard` reads THIS, never the Material raised
  /// tier, so the card cannot drift when the ladder moves.
  final Color card;

  /// Input and chip fill.
  final Color field;

  /// The 1px border an object card draws.
  final Color cardBorder;

  /// Disabled control fill.
  final Color disabledFill;

  /// The two text tones, named once: primary ink and secondary tone.
  final Color textPrimary;
  final Color textSecondary;

  /// The gap between perforation dots on a slip's bottom edge, in logical px.
  final double perforationPitch;

  /// The pitch of the 1px dots on a [LeaderRow]'s leader line.
  ///
  /// 4 logical px: one pixel of dot and three of gap. It is a separate token
  /// from [perforationPitch] because the slip's cut edge is a coarser rhythm
  /// (8) than the reading line between a label and its price.
  final double leaderPitch;

  final double slipRadius;
  final double cardRadius;
  final double controlRadius;
  final double sheetRadius;

  /// The family used for screen titles and large figures.
  ///
  /// Dot is the one family that swaps this to Doto; every other family keeps
  /// Bricolage. Body copy, labels and rows never read this field.
  final String displayFamily;

  /// The hairline width for outlined controls.
  final double outlineWidth;

  /// Whether this is the Dot family.
  ///
  /// Used where Dot's printed shapes and display face need a family-specific
  /// rule: the slip and card hairlines, the ledger's selected pill, the heavier
  /// display weight, and the route label that keeps red on the node.
  bool get isDot => displayFamily == 'Doto';

  /// Builds the tokens FOR a palette/spec — never from a fixed family table.
  factory AppTokens.forSpec(AppPaletteSpec spec, ColorScheme scheme) {
    final expense = spec.expense ?? scheme.error;
    final income = spec.income ?? spec.success;
    final dot = spec.palette == AppPalette.dot;
    // Dot keeps its paper in the same family as the page: a near-black slip on
    // black, a white slip on off-white. The default inverse slip would turn a
    // dark screen into a white card, which is the one surface this palette does
    // not have.
    final slip = dot
        ? (scheme.brightness == Brightness.dark
              ? const Color(0xFF0A0A0A)
              : const Color(0xFFFFFFFF))
        : scheme.inverseSurface;
    final slipInk = dot ? scheme.onSurface : scheme.onInverseSurface;

    return AppTokens(
      slip: slip,
      slipInk: slipInk,
      slipNegative: _readableOn(expense, slip, slipInk),
      slipPositive: _readableOn(income, slip, slipInk),
      primary: scheme.primary,
      tertiary: spec.tertiary ?? scheme.tertiary,
      expense: expense,
      income: income,
      warning: spec.warning,
      outline: scheme.outline,
      card: scheme.surfaceContainerLow,
      field: scheme.surfaceContainerHigh,
      cardBorder: scheme.outlineVariant,
      disabledFill: scheme.surfaceContainerHighest,
      textPrimary: scheme.onSurface,
      textSecondary: scheme.onSurfaceVariant,
      perforationPitch: 8,
      leaderPitch: 4,
      slipRadius: 6,
      cardRadius: 16,
      controlRadius: spec.palette == AppPalette.dot ? 999 : 12,
      sheetRadius: 28,
      displayFamily: spec.palette == AppPalette.dot ? 'Doto' : 'Bricolage',
      outlineWidth: spec.palette == AppPalette.dot ? 1 : 1.5,
    );
  }

  /// Darkens (or lightens) [colour] until it clears the body-copy floor on
  /// [surface], keeping the pigment's hue and saturation.
  ///
  /// Mixing toward [ink] reached 4.5 but paid for it in chroma: on the dark
  /// theme's pale slip the red income/expense pigment mixed toward near-black
  /// and arrived as a muted maroon (#784841) rather than as money out. Moving
  /// lightness alone lands on a saturated dark red (#9B2B19) that clears AA
  /// and still reads as the expense colour. The direction follows the paper:
  /// a pale slip darkens the pigment, an ink slip lightens it.
  static Color _readableOn(Color colour, Color surface, Color ink) {
    if (_contrast(colour, surface) >= 4.5) return colour;
    final hsl = HSLColor.fromColor(colour);
    final towardDark = surface.computeLuminance() >= 0.5;
    var lightness = hsl.lightness;
    for (var i = 0; i < 50; i++) {
      lightness = (lightness + (towardDark ? -0.02 : 0.02)).clamp(0.0, 1.0);
      final candidate = hsl.withLightness(lightness).toColor();
      if (_contrast(candidate, surface) >= 4.5) return candidate;
    }
    // The extremes at the same hue are as far as this can go; the slip's own
    // ink is the guaranteed-readable fallback.
    return ink;
  }

  static double _contrast(Color a, Color b) {
    final la = a.computeLuminance();
    final lb = b.computeLuminance();
    final lighter = la > lb ? la : lb;
    final darker = la > lb ? lb : la;
    return (lighter + 0.05) / (darker + 0.05);
  }

  @override
  AppTokens copyWith({
    Color? slip,
    Color? slipInk,
    Color? slipNegative,
    Color? slipPositive,
    Color? primary,
    Color? tertiary,
    Color? expense,
    Color? income,
    Color? warning,
    Color? outline,
    Color? card,
    Color? field,
    Color? cardBorder,
    Color? disabledFill,
    Color? textPrimary,
    Color? textSecondary,
    double? perforationPitch,
    double? leaderPitch,
    double? slipRadius,
    double? cardRadius,
    double? controlRadius,
    double? sheetRadius,
    String? displayFamily,
    double? outlineWidth,
  }) => AppTokens(
    slip: slip ?? this.slip,
    slipInk: slipInk ?? this.slipInk,
    slipNegative: slipNegative ?? this.slipNegative,
    slipPositive: slipPositive ?? this.slipPositive,
    primary: primary ?? this.primary,
    tertiary: tertiary ?? this.tertiary,
    expense: expense ?? this.expense,
    income: income ?? this.income,
    warning: warning ?? this.warning,
    outline: outline ?? this.outline,
    card: card ?? this.card,
    field: field ?? this.field,
    cardBorder: cardBorder ?? this.cardBorder,
    disabledFill: disabledFill ?? this.disabledFill,
    textPrimary: textPrimary ?? this.textPrimary,
    textSecondary: textSecondary ?? this.textSecondary,
    perforationPitch: perforationPitch ?? this.perforationPitch,
    leaderPitch: leaderPitch ?? this.leaderPitch,
    slipRadius: slipRadius ?? this.slipRadius,
    cardRadius: cardRadius ?? this.cardRadius,
    controlRadius: controlRadius ?? this.controlRadius,
    sheetRadius: sheetRadius ?? this.sheetRadius,
    displayFamily: displayFamily ?? this.displayFamily,
    outlineWidth: outlineWidth ?? this.outlineWidth,
  );

  @override
  AppTokens lerp(AppTokens? other, double t) {
    if (other == null) return this;
    return AppTokens(
      slip: Color.lerp(slip, other.slip, t)!,
      slipInk: Color.lerp(slipInk, other.slipInk, t)!,
      slipNegative: Color.lerp(slipNegative, other.slipNegative, t)!,
      slipPositive: Color.lerp(slipPositive, other.slipPositive, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      tertiary: Color.lerp(tertiary, other.tertiary, t)!,
      expense: Color.lerp(expense, other.expense, t)!,
      income: Color.lerp(income, other.income, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      outline: Color.lerp(outline, other.outline, t)!,
      card: Color.lerp(card, other.card, t)!,
      field: Color.lerp(field, other.field, t)!,
      cardBorder: Color.lerp(cardBorder, other.cardBorder, t)!,
      disabledFill: Color.lerp(disabledFill, other.disabledFill, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      perforationPitch: perfPitchLerp(
        perforationPitch,
        other.perforationPitch,
        t,
      ),
      leaderPitch: perfPitchLerp(leaderPitch, other.leaderPitch, t),
      slipRadius: perfPitchLerp(slipRadius, other.slipRadius, t),
      cardRadius: perfPitchLerp(cardRadius, other.cardRadius, t),
      controlRadius: perfPitchLerp(controlRadius, other.controlRadius, t),
      sheetRadius: perfPitchLerp(sheetRadius, other.sheetRadius, t),
      displayFamily: t < 0.5 ? displayFamily : other.displayFamily,
      outlineWidth: perfPitchLerp(outlineWidth, other.outlineWidth, t),
    );
  }

  /// Doubles lerp with a plain mix — named so the intent reads at the call
  /// site rather than as magic `a + (b - a) * t` inline.
  static double perfPitchLerp(double a, double b, double t) => a + (b - a) * t;

  /// The tokens in force, read off the theme.
  static AppTokens of(BuildContext context) =>
      Theme.of(context).extension<AppTokens>() ??
      AppTokens.forSpec(
        // The fallback palette, not the user's — `of` is only reached when a
        // component reads tokens outside a themed tree, and the fallback
        // avoids an import cycle back into app_theme.dart.
        AppPalettes.specFor(AppPalette.solitude, ThemeVariant.system),
        Theme.of(context).colorScheme,
      );

  @override
  bool operator ==(Object other) =>
      other is AppTokens &&
      slip == other.slip &&
      slipInk == other.slipInk &&
      slipNegative == other.slipNegative &&
      slipPositive == other.slipPositive &&
      primary == other.primary &&
      tertiary == other.tertiary &&
      expense == other.expense &&
      income == other.income &&
      warning == other.warning &&
      outline == other.outline &&
      card == other.card &&
      field == other.field &&
      cardBorder == other.cardBorder &&
      disabledFill == other.disabledFill &&
      textPrimary == other.textPrimary &&
      textSecondary == other.textSecondary &&
      perforationPitch == other.perforationPitch &&
      leaderPitch == other.leaderPitch &&
      slipRadius == other.slipRadius &&
      cardRadius == other.cardRadius &&
      controlRadius == other.controlRadius &&
      sheetRadius == other.sheetRadius &&
      displayFamily == other.displayFamily &&
      outlineWidth == other.outlineWidth;

  @override
  int get hashCode => Object.hashAll([
    slip,
    slipInk,
    slipNegative,
    slipPositive,
    primary,
    tertiary,
    expense,
    income,
    warning,
    outline,
    card,
    field,
    cardBorder,
    disabledFill,
    textPrimary,
    textSecondary,
    perforationPitch,
    leaderPitch,
    slipRadius,
    cardRadius,
    controlRadius,
    sheetRadius,
    displayFamily,
    outlineWidth,
  ]);
}
