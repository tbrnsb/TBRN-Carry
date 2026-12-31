import 'package:flutter/material.dart';

import 'design_roles.dart';

/// Design-role colours with the contrast adjustments used on widget cards.
class WidgetColours {
  WidgetColours(this.roles, ColorScheme scheme)
    : sub = _safe(roles.sub, roles.surface, roles.text),
      data = _safe(roles.data, roles.surface, roles.text),
      green = _safe(roles.green, roles.surface, roles.text),
      error = _safe(scheme.error, roles.surface, roles.text),
      onPrimary = _safe(roles.onPrimary, roles.primary, _ink(roles.primary));

  final DesignRoles roles;
  final Color sub;
  final Color data;
  final Color green;
  final Color error;
  final Color onPrimary;

  static double _contrast(Color a, Color b) {
    final light = a.computeLuminance() + .05;
    final dark = b.computeLuminance() + .05;
    return light > dark ? light / dark : dark / light;
  }

  static Color _ink(Color background) =>
      _contrast(Colors.white, background) > _contrast(Colors.black, background)
      ? Colors.white
      : Colors.black;

  static Color _safe(Color foreground, Color background, Color toward) {
    if (_contrast(foreground, background) >= 4.5) return foreground;
    for (var step = 1; step <= 100; step++) {
      final candidate = Color.lerp(foreground, toward, step / 100)!;
      if (_contrast(candidate, background) >= 4.5) return candidate;
    }
    return _ink(background);
  }
}
