import 'package:flutter/material.dart';

/// The app's one snackbar policy.
///
/// A snackbar is a sentence about the thing that just happened, so it must
/// leave on its own and it must not follow the user somewhere else. Both rules
/// live here rather than in 78 call sites: every action message uses
/// [duration], and [AppSnackBarObserver] clears the current message when a
/// route is pushed.
class AppSnackBar {
  AppSnackBar._();

  /// Four seconds for every message the user has to act on. Long enough to
  /// read an Undo, short enough that a stale "moved to trash" cannot survive
  /// a trip to another tab.
  static const Duration duration = Duration(seconds: 4);

  /// Shows [message] for the one snackbar duration, replacing any message the
  /// previous screen left behind. Does nothing when [context] has no messenger.
  static void show(BuildContext context, String message) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Semantics(
            container: true,
            liveRegion: true,
            child: Text(message),
          ),
          duration: duration,
        ),
      );
  }

  /// Hides the current snackbar if there is a messenger above [context].
  ///
  /// Safe on a screen whose messenger has already gone: the tab that posted the
  /// message may not be the tab that is being built now.
  static void hideCurrent(BuildContext context) {
    ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
  }
}

/// Clears a snackbar when a new route is pushed.
///
/// The message belonged to the screen the user just left. Without this, an
/// "Undo" for a delete stayed visible over Budgets, Calendar and Trash, where
/// it had no subject and its Undo applied to a record the user could no longer
/// see.
class AppSnackBarObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    final context = navigator?.context;
    if (context != null) AppSnackBar.hideCurrent(context);
    super.didPush(route, previousRoute);
  }
}
