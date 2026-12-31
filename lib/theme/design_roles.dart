import 'package:flutter/material.dart';

import 'app_palettes.dart';

/// The design-final role set: the flat colour vocabulary the reworked screens
/// are drawn from.
///
/// These are deliberately NOT the Material roles. A mock states ten colours and
/// names what each one is for; mapping them onto `surfaceContainerHigh` and
/// friends would make a screen depend on the ladder rather than on the drawing.
/// A widget reads this extension and never hard-codes a hex, so a palette edit
/// or a new family moves every screen at once.
@immutable
class DesignRoles extends ThemeExtension<DesignRoles> {
  const DesignRoles({
    required this.bg,
    required this.surface,
    required this.surface2,
    required this.line,
    required this.text,
    required this.sub,
    required this.primary,
    required this.onPrimary,
    required this.accent,
    required this.green,
    required this.data,
    required this.isDot,
  });

  /// The page ground.
  final Color bg;

  /// A card's fill.
  final Color surface;

  /// A raised or inset fill: the second surface step.
  final Color surface2;

  /// A hairline: card edges, dividers, control outlines.
  final Color line;

  /// Primary ink.
  final Color text;

  /// Secondary ink: labels, captions, quiet icons.
  final Color sub;

  /// The selection / action fill.
  final Color primary;

  /// The ink on [primary].
  final Color onPrimary;

  /// The route accent: the destination end, the warm marker.
  final Color accent;

  /// The positive signal.
  final Color green;

  /// The chart blue: the "out" series, the running-balance line and the
  /// spending-heat ramp. Dot keeps charts monochrome by mapping this to its
  /// text ink; every other family states the mock's own blue.
  final Color data;

  /// The five spending levels, L0..L4.
  ///
  /// L0 is the recessed surface (no spend). L1..L4 blend [data] over [surface]
  /// at 22/45/72/100%, as the design states. They are derived rather than
  /// stored so every palette — including a future one — gets a coherent ramp
  /// from the same two roles, and the level colours can never drift from the
  /// chart blue they are made of.
  Color get heat0 => surface2;
  Color get heat1 => Color.lerp(surface, data, 0.22)!;
  Color get heat2 => Color.lerp(surface, data, 0.45)!;
  Color get heat3 => Color.lerp(surface, data, 0.72)!;
  Color get heat4 => data;

  /// The two extremes a level's own inks cannot always reach.
  ///
  /// A spending cell's fill is a blend of the accent over the surface, so one
  /// palette (Catppuccin light at full accent) is brighter than either of its
  /// inks and darker than its page. The number ink then falls back to one of
  /// these extremes; the LEVEL colour is never changed.
  static const Color pureBlack = Color(0xFF000000);
  static const Color pureWhite = Color(0xFFFFFFFF);

  /// Whether this family is Dot, whose controls are pills rather than rounded
  /// rectangles.
  final bool isDot;

  /// The roles for [palette] at [brightness].
  ///
  /// Every value below is the mock's own number. The switch is exhaustive on
  /// the palette enum, so a new family has to state a role set rather than
  /// silently inheriting one.
  static DesignRoles forPalette(AppPalette palette, Brightness brightness) {
    return switch ((palette, brightness)) {
      (AppPalette.solitude, Brightness.dark) => const DesignRoles(
        bg: Color(0xFF0F1418),
        surface: Color(0xFF161C21),
        surface2: Color(0xFF1E252B),
        line: Color(0xFF2A323A),
        text: Color(0xFFE6E9EB),
        sub: Color(0xFF9AA2A9),
        primary: Color(0xFFB5BBC0),
        onPrimary: Color(0xFF14191D),
        accent: Color(0xFFE0705A),
        green: Color(0xFF5FCB8E),
        data: Color(0xFF8EA9C9),
        isDot: false,
      ),
      (AppPalette.solitude, Brightness.light) => const DesignRoles(
        bg: Color(0xFFF4F4F4),
        surface: Color(0xFFFFFFFF),
        surface2: Color(0xFFE9EBEC),
        line: Color(0xFFD5D9DC),
        text: Color(0xFF101418),
        sub: Color(0xFF575F66),
        primary: Color(0xFF2B3238),
        onPrimary: Color(0xFFFFFFFF),
        accent: Color(0xFFB8452F),
        green: Color(0xFF1B6B43),
        data: Color(0xFF4A6FA0),
        isDot: false,
      ),
      (AppPalette.dot, Brightness.dark) => const DesignRoles(
        bg: Color(0xFF000000),
        surface: Color(0xFF0D0D0D),
        surface2: Color(0xFF1A1A1A),
        line: Color(0xFF333333),
        text: Color(0xFFFFFFFF),
        sub: Color(0xFF9A9A9A),
        primary: Color(0xFFFFFFFF),
        onPrimary: Color(0xFF000000),
        accent: Color(0xFFD32F2F),
        green: Color(0xFF4CAF50),
        data: Color(0xFFFFFFFF),
        isDot: true,
      ),
      (AppPalette.dot, Brightness.light) => const DesignRoles(
        bg: Color(0xFFFFFFFF),
        surface: Color(0xFFF5F5F5),
        surface2: Color(0xFFEBEBEB),
        line: Color(0xFFD0D0D0),
        text: Color(0xFF000000),
        sub: Color(0xFF5E5E5E),
        primary: Color(0xFF000000),
        onPrimary: Color(0xFFFFFFFF),
        accent: Color(0xFFD32F2F),
        green: Color(0xFF2E7D32),
        data: Color(0xFF000000),
        isDot: true,
      ),
      (AppPalette.catppuccin, Brightness.dark) => const DesignRoles(
        bg: Color(0xFF181825),
        surface: Color(0xFF1E1E2E),
        surface2: Color(0xFF313244),
        line: Color(0xFF45475A),
        text: Color(0xFFCDD6F4),
        sub: Color(0xFFA6ADC8),
        primary: Color(0xFFB4BEFE),
        onPrimary: Color(0xFF1E1E2E),
        accent: Color(0xFFFAB387),
        green: Color(0xFFA6E3A1),
        data: Color(0xFF89B4FA),
        isDot: false,
      ),
      (AppPalette.catppuccin, Brightness.light) => const DesignRoles(
        bg: Color(0xFFE6E9EF),
        surface: Color(0xFFEFF1F5),
        surface2: Color(0xFFCCD0DA),
        line: Color(0xFFBCC0CC),
        text: Color(0xFF4C4F69),
        sub: Color(0xFF6C6F85),
        primary: Color(0xFF1E66F5),
        onPrimary: Color(0xFFFFFFFF),
        accent: Color(0xFFFE640B),
        green: Color(0xFF40A02B),
        data: Color(0xFF1E66F5),
        isDot: false,
      ),
      (AppPalette.gruvbox, Brightness.dark) => const DesignRoles(
        bg: Color(0xFF282828),
        surface: Color(0xFF32302F),
        surface2: Color(0xFF3C3836),
        line: Color(0xFF504945),
        text: Color(0xFFEBDBB2),
        sub: Color(0xFFA89984),
        primary: Color(0xFFD5C4A1),
        onPrimary: Color(0xFF282828),
        accent: Color(0xFFFE8019),
        green: Color(0xFFB8BB26),
        data: Color(0xFF83A598),
        isDot: false,
      ),
      (AppPalette.gruvbox, Brightness.light) => const DesignRoles(
        bg: Color(0xFFF2E5BC),
        surface: Color(0xFFFBF1C7),
        surface2: Color(0xFFEBDBB2),
        line: Color(0xFFD5C4A1),
        text: Color(0xFF3C3836),
        sub: Color(0xFF665C54),
        primary: Color(0xFF504945),
        onPrimary: Color(0xFFFBF1C7),
        accent: Color(0xFFAF3A03),
        green: Color(0xFF79740E),
        data: Color(0xFF076678),
        isDot: false,
      ),
      (AppPalette.fieldbook, Brightness.dark) => const DesignRoles(
        bg: Color(0xFF0C1B22),
        surface: Color(0xFF122730),
        surface2: Color(0xFF203E47),
        line: Color(0xFF2B4951),
        text: Color(0xFFE2F3F1),
        sub: Color(0xFFA5BEC1),
        primary: Color(0xFF85E0CE),
        onPrimary: Color(0xFF0C1B22),
        accent: Color(0xFFFFAE91),
        green: Color(0xFF83DCB9),
        data: Color(0xFF9BCEF3),
        isDot: false,
      ),
      (AppPalette.generic, Brightness.dark) => const DesignRoles(
        bg: Color(0xFF141311),
        surface: Color(0xFF1C1B19),
        surface2: Color(0xFF262320),
        line: Color(0xFF3A3631),
        text: Color(0xFFEEEBE5),
        sub: Color(0xFFA9A49B),
        primary: Color(0xFFE8E4DC),
        onPrimary: Color(0xFF1C1B19),
        accent: Color(0xFFDB9276),
        green: Color(0xFF8ACAA3),
        data: Color(0xFFC4BEB4),
        isDot: false,
      ),
      (AppPalette.fieldbook, Brightness.light) => const DesignRoles(
        bg: Color(0xFFF4F8F8),
        surface: Color(0xFFFFFFFF),
        surface2: Color(0xFFE2EEEE),
        line: Color(0xFFCDDCDD),
        text: Color(0xFF102E37),
        sub: Color(0xFF475F66),
        primary: Color(0xFF006860),
        onPrimary: Color(0xFFFFFFFF),
        accent: Color(0xFFA53B22),
        green: Color(0xFF086749),
        data: Color(0xFF17587A),
        isDot: false,
      ),
      (AppPalette.generic, Brightness.light) => const DesignRoles(
        bg: Color(0xFFF0EDE7),
        surface: Color(0xFFFAF8F4),
        surface2: Color(0xFFE9E5DE),
        line: Color(0xFFD5D0C6),
        text: Color(0xFF1B1916),
        sub: Color(0xFF5B564F),
        primary: Color(0xFF2B2925),
        onPrimary: Color(0xFFFFFFFF),
        accent: Color(0xFF984830),
        green: Color(0xFF2A6F47),
        data: Color(0xFF43403A),
        isDot: false,
      ),
      (AppPalette.nord, Brightness.dark) => const DesignRoles(
        bg: Color(0xFF2E3440),
        surface: Color(0xFF343B48),
        surface2: Color(0xFF3B4252),
        line: Color(0xFF4C566A),
        text: Color(0xFFECEFF4),
        sub: Color(0xFFB4BCCA),
        primary: Color(0xFF88C0D0),
        onPrimary: Color(0xFF2E3440),
        accent: Color(0xFFD08770),
        green: Color(0xFFA3BE8C),
        data: Color(0xFF81A1C1),
        isDot: false,
      ),
      (AppPalette.nord, Brightness.light) => const DesignRoles(
        bg: Color(0xFFECEFF4),
        surface: Color(0xFFFFFFFF),
        surface2: Color(0xFFDCE3EC),
        line: Color(0xFFC6D0DE),
        text: Color(0xFF2E3440),
        sub: Color(0xFF4C566A),
        primary: Color(0xFF3D6187),
        onPrimary: Color(0xFFFFFFFF),
        accent: Color(0xFFA0523F),
        green: Color(0xFF3F6B4F),
        data: Color(0xFF4A6C93),
        isDot: false,
      ),
      (AppPalette.tokyonight, Brightness.dark) => const DesignRoles(
        bg: Color(0xFF1A1B26),
        surface: Color(0xFF1E2030),
        surface2: Color(0xFF24283B),
        line: Color(0xFF2F3349),
        text: Color(0xFFC0CAF5),
        sub: Color(0xFF8C97C3),
        primary: Color(0xFF7AA2F7),
        onPrimary: Color(0xFF1A1B26),
        accent: Color(0xFFFF9E64),
        green: Color(0xFF9ECE6A),
        data: Color(0xFF7DCFFF),
        isDot: false,
      ),
      (AppPalette.tokyonight, Brightness.light) => const DesignRoles(
        bg: Color(0xFFE1E2E7),
        surface: Color(0xFFFFFFFF),
        surface2: Color(0xFFD8DAE4),
        line: Color(0xFFC9CEDA),
        text: Color(0xFF1F2A52),
        sub: Color(0xFF4A557A),
        primary: Color(0xFF2B57B8),
        onPrimary: Color(0xFFFFFFFF),
        accent: Color(0xFFB15C00),
        green: Color(0xFF3A6529),
        data: Color(0xFF2B57B8),
        isDot: false,
      ),
      (AppPalette.everforest, Brightness.dark) => const DesignRoles(
        bg: Color(0xFF2D353B),
        surface: Color(0xFF333C42),
        surface2: Color(0xFF3D484D),
        line: Color(0xFF475258),
        text: Color(0xFFD3C6AA),
        sub: Color(0xFFB6B59E),
        primary: Color(0xFFA7C080),
        onPrimary: Color(0xFF2D353B),
        accent: Color(0xFFE69875),
        green: Color(0xFFA7C080),
        data: Color(0xFF7FBBB3),
        isDot: false,
      ),
      (AppPalette.everforest, Brightness.light) => const DesignRoles(
        bg: Color(0xFFFDF6E3),
        surface: Color(0xFFFFFFFF),
        surface2: Color(0xFFF0EAD6),
        line: Color(0xFFD9D3BC),
        text: Color(0xFF43524B),
        sub: Color(0xFF55604A),
        primary: Color(0xFF48601C),
        onPrimary: Color(0xFFFFFFFF),
        accent: Color(0xFFA0522A),
        green: Color(0xFF49682C),
        data: Color(0xFF3A6F63),
        isDot: false,
      ),
      (AppPalette.rosepine, Brightness.dark) => const DesignRoles(
        bg: Color(0xFF191724),
        surface: Color(0xFF1D1B2B),
        surface2: Color(0xFF26233A),
        line: Color(0xFF34314A),
        text: Color(0xFFE0DEF4),
        sub: Color(0xFFABA8C3),
        primary: Color(0xFFC4A7E7),
        onPrimary: Color(0xFF191724),
        accent: Color(0xFFF6C177),
        green: Color(0xFF9CCFD8),
        data: Color(0xFF56949F),
        isDot: false,
      ),
      (AppPalette.rosepine, Brightness.light) => const DesignRoles(
        bg: Color(0xFFFAF4ED),
        surface: Color(0xFFFFFAF3),
        surface2: Color(0xFFF0E8E0),
        line: Color(0xFFDFD8D2),
        text: Color(0xFF575279),
        sub: Color(0xFF5B5776),
        primary: Color(0xFF66507A),
        onPrimary: Color(0xFFFFFFFF),
        accent: Color(0xFFA0522D),
        green: Color(0xFF246078),
        data: Color(0xFF286983),
        isDot: false,
      ),
    };
  }

  /// The active roles, or the Solitude dark set when a widget is pumped without
  /// the app theme (a bare widget test, a preview).
  static DesignRoles of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<DesignRoles>() ??
        DesignRoles.forPalette(AppPalette.solitude, Brightness.dark);
  }

  @override
  DesignRoles copyWith({
    Color? bg,
    Color? surface,
    Color? surface2,
    Color? line,
    Color? text,
    Color? sub,
    Color? primary,
    Color? onPrimary,
    Color? accent,
    Color? green,
    Color? data,
    bool? isDot,
  }) {
    return DesignRoles(
      bg: bg ?? this.bg,
      surface: surface ?? this.surface,
      surface2: surface2 ?? this.surface2,
      line: line ?? this.line,
      text: text ?? this.text,
      sub: sub ?? this.sub,
      primary: primary ?? this.primary,
      onPrimary: onPrimary ?? this.onPrimary,
      accent: accent ?? this.accent,
      green: green ?? this.green,
      data: data ?? this.data,
      isDot: isDot ?? this.isDot,
    );
  }

  @override
  DesignRoles lerp(DesignRoles? other, double t) {
    if (other == null) return this;
    return DesignRoles(
      bg: Color.lerp(bg, other.bg, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surface2: Color.lerp(surface2, other.surface2, t)!,
      line: Color.lerp(line, other.line, t)!,
      text: Color.lerp(text, other.text, t)!,
      sub: Color.lerp(sub, other.sub, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      onPrimary: Color.lerp(onPrimary, other.onPrimary, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      green: Color.lerp(green, other.green, t)!,
      data: Color.lerp(data, other.data, t)!,
      isDot: t < 0.5 ? isDot : other.isDot,
    );
  }
}
