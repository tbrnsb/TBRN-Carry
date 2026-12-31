import 'package:flutter/material.dart';

/// A zero-layout passthrough that gives a control a stable registry name.
///
/// The State owns the private [GlobalKey], so a screen never has to pass one
/// around and two mounts of the same name cannot collide. Duplicate names are
/// legal: a page target and a modal target share a name only when the modal is
/// the thing the step means while it is open.
class TutorialTarget extends StatefulWidget {
  const TutorialTarget({super.key, required this.name, required this.child});

  /// The name steps use in their `target` field.
  final String name;

  final Widget child;

  @override
  State<TutorialTarget> createState() => TutorialTargetState();
}

class TutorialTargetState extends State<TutorialTarget> {
  final GlobalKey _childKey = GlobalKey();

  BuildContext? get childContext => _childKey.currentContext;

  /// The target's bounds in global coordinates, or null when it has no render
  /// object yet (a route that has not laid out, or a disposed target).
  Rect? get rect {
    final context = _childKey.currentContext;
    if (context == null) return null;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  @override
  void initState() {
    super.initState();
    TutorialRegistry.register(widget.name, this);
  }

  @override
  void didUpdateWidget(TutorialTarget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.name != widget.name) {
      TutorialRegistry.unregister(oldWidget.name, this);
      TutorialRegistry.register(widget.name, this);
    }
  }

  // A closing route can remain mounted until the end of the frame, but
  // querying its ancestors during layout is already invalid. Remove it now
  // and register it again if Flutter moves the target to a new parent.
  @override
  void deactivate() {
    TutorialRegistry.unregister(widget.name, this);
    super.deactivate();
  }

  @override
  void activate() {
    super.activate();
    TutorialRegistry.register(widget.name, this);
  }

  @override
  Widget build(BuildContext context) =>
      KeyedSubtree(key: _childKey, child: widget.child);
}

/// The live map of names to mounted targets.
///
/// Resolution is route-aware. When two targets share a name, the one whose
/// [ModalRoute] is current wins; otherwise the most recently registered mounted
/// one wins. That is what lets a step name a control that lives in both a page
/// and a modal without knowing which is in front.
class TutorialRegistry {
  TutorialRegistry._();

  static final Map<String, List<TutorialTargetState>> _targets = {};

  static void register(String name, TutorialTargetState state) {
    _targets.putIfAbsent(name, () => []).add(state);
  }

  static void unregister(String name, TutorialTargetState state) {
    final list = _targets[name];
    if (list == null) return;
    list.remove(state);
    if (list.isEmpty) _targets.remove(name);
  }

  /// The target the tour should spotlight, or null when none is mounted.
  static TutorialTargetState? resolve(String name) {
    final candidates = _targets[name];
    if (candidates == null) return null;

    TutorialTargetState? onTop;
    for (final candidate in candidates) {
      final context = candidate.childContext;
      if (!candidate.mounted || context == null) continue;
      final route = ModalRoute.of(context);
      if (route?.isCurrent ?? false) onTop = candidate;
    }
    if (onTop != null) return onTop;

    for (final candidate in candidates.reversed) {
      if (candidate.mounted && candidate.childContext != null) return candidate;
    }
    return null;
  }

  /// The target on the CURRENT route only, or null when the named control is
  /// on a route underneath the one on screen.
  ///
  /// [resolve] deliberately falls back to a covered route so a widget can be
  /// found while a modal animates. The tour must not: a hole over a control
  /// the user cannot see or tap is exactly the stale bubble this fixes.
  static TutorialTargetState? resolveCurrent(String name) {
    final candidates = _targets[name];
    if (candidates == null) return null;

    TutorialTargetState? onTop;
    for (final candidate in candidates) {
      final context = candidate.childContext;
      if (!candidate.mounted || context == null) continue;
      final route = ModalRoute.of(context);
      if (route?.isCurrent ?? false) onTop = candidate;
    }
    return onTop;
  }

  /// Global bounds of the resolved target, or null.
  static Rect? rectOf(String name) => resolve(name)?.rect;

  /// Global bounds of the target on the current route only, or null.
  static Rect? rectOfCurrent(String name) => resolveCurrent(name)?.rect;

  /// Scrolls the resolved target into view.
  ///
  /// The overlay calls this once per step. A missing target is a normal state
  /// (a route is still animating), not an error; the caller's retry loop or its
  /// fallback handles it.
  static Future<void> ensureVisible(
    String name, {
    Duration duration = Duration.zero,
    double alignment = 0.5,
  }) async {
    final context = resolve(name)?.childContext;
    if (context == null) return;
    await Scrollable.ensureVisible(
      context,
      alignment: alignment,
      duration: duration,
      curve: Curves.easeOutCubic,
    );
  }

  /// Drops every registration. Tests use it between harnesses; production never
  /// needs it because targets unregister on deactivation.
  @visibleForTesting
  static void reset() => _targets.clear();
}
