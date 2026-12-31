import 'island.dart';

import 'package:flutter/material.dart';

import '../theme/app_palettes.dart';
import '../theme/app_theme.dart';
import '../theme/design_roles.dart';

enum LauncherCard {
  overview('At a glance', Icons.dashboard_rounded),
  money('Transactions', Icons.receipt_long_rounded),
  graph('Graphs', Icons.bar_chart_rounded),
  nudge('Nudge', Icons.notifications_rounded),
  journey('Journey', Icons.route_rounded),
  budget('Budget', Icons.savings_rounded),
  commute('Commute', Icons.directions_bus_rounded);

  const LauncherCard(this.label, this.icon);
  final String label;
  final IconData icon;
  String get component => name[0].toUpperCase() + name.substring(1);
  String get provider =>
      'com.tbrnsb.daily_companion.Tbrn${component}WidgetProvider';
}

enum WidgetCorners {
  square('Trim', 8),
  soft('Soft', 18),
  round('Round', 28);

  const WidgetCorners(this.label, this.radius);
  final String label;
  final double radius;
  double forSize(bool tiny) => tiny ? radius.clamp(6.0, 14.0) : radius;
}

@immutable
class WidgetStyle {
  const WidgetStyle({
    this.palette,
    this.imported,
    this.corners = WidgetCorners.soft,
    this.hidden = false,
    this.illustrated = false,
  });
  final AppPalette? palette;
  final DesignFile? imported;
  final WidgetCorners corners;
  final bool hidden, illustrated;

  factory WidgetStyle.read(
    List<String>? raw, [
    Map<String, DesignFile> themes = const {},
  ]) {
    if (raw == null || (raw.length != 3 && raw.length != 4)) {
      return const WidgetStyle();
    }
    return WidgetStyle(
      imported: raw.first.startsWith('custom:')
          ? themes[raw.first.substring(7)]
          : null,
      palette: AppPalette.values.where((p) => p.name == raw.first).firstOrNull,
      corners:
          WidgetCorners.values.where((c) => c.name == raw[1]).firstOrNull ??
          WidgetCorners.soft,
      hidden: raw[2] == 'hidden',
      illustrated: raw.length == 4 && raw[3] == 'art',
    );
  }
  List<String> get stored => [
    imported != null ? 'custom:${imported!.name}' : palette?.name ?? 'app',
    corners.name,
    hidden ? 'hidden' : 'visible',
    if (illustrated) 'art',
  ];

  /// Both the launcher snapshot and the three preview surfaces use this ink.
  ThemeData forCard(ThemeData app, LauncherCard card) {
    final base = theme(app);
    final roles =
        base.extension<DesignRoles>() ??
        DesignRoles.forPalette(
          palette ?? AppTheme.defaultPalette,
          base.brightness,
        );
    final tone = switch (card) {
      LauncherCard.overview => roles.primary,
      LauncherCard.money => roles.accent,
      LauncherCard.graph => roles.data,
      LauncherCard.nudge => base.colorScheme.error,
      LauncherCard.journey => roles.accent,
      LauncherCard.budget => roles.green,
      LauncherCard.commute => roles.primary,
    };
    final surface = Color.lerp(
      roles.surface,
      illustrated ? tone : roles.primary,
      illustrated ? .095 : .055,
    )!;
    final fields = roles.copyWith(
      surface: surface,
      line: Color.lerp(surface, roles.primary, .17),
    );
    return base.copyWith(
      extensions: [
        for (final e in base.extensions.values)
          if (e is! DesignRoles) e,
        fields,
      ],
    );
  }

  static final _themes = Expando<Map<Brightness, ThemeData>>();
  ThemeData theme(ThemeData app) {
    final file = imported;
    if (file != null) {
      final variants = _themes[file] ??= <Brightness, ThemeData>{};
      return variants.putIfAbsent(
        app.brightness,
        () => AppTheme.imported(
          app.brightness == Brightness.light ? file.light! : file.dark!,
          app.brightness,
          roles: file.roles(app.brightness),
        ),
      );
    }
    final p = palette;
    if (p == null) return app;
    return app.brightness == Brightness.light
        ? AppTheme.lightFor(p)
        : AppTheme.darkFor(p);
  }
}
