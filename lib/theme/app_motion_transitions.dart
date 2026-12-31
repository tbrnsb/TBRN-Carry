import 'package:animations/animations.dart';
import 'package:flutter/material.dart';

import 'package:daily_companion/theme/app_theme.dart';

/// The app's one pushed-route transition.
///
/// A shared axis on the horizontal line is the same gesture as the tab
/// switcher below: content that sits beside the current screen arrives from
/// the side, at [AppMotion.medium], rather than the platform default. iOS
/// keeps its own swipe-back route builder; this one serves the Material
/// platforms.
///
/// Reduced motion returns the child directly instead of running the
/// transition at zero duration, so the destination is simply on screen.
class AppSharedAxisPageTransitionsBuilder
    extends SharedAxisPageTransitionsBuilder {
  const AppSharedAxisPageTransitionsBuilder()
    : super(transitionType: SharedAxisTransitionType.horizontal);

  @override
  Duration get transitionDuration => AppMotion.medium;

  @override
  Duration get reverseTransitionDuration => AppMotion.medium;

  @override
  Widget buildTransitions<T>(
    PageRoute<T>? route,
    BuildContext? context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (context != null &&
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
      return child;
    }
    return super.buildTransitions(
      route,
      context,
      animation,
      secondaryAnimation,
      child,
    );
  }
}
