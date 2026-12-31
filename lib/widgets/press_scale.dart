import 'package:flutter/material.dart';

import 'package:daily_companion/theme/app_theme.dart';

/// A press-state scale for tappable controls.
///
/// The ripple says the tap landed; this makes the control itself give slightly
/// under the finger. It is deliberately small (3% by default) and fast on the
/// way down so it reads as response rather than as animation.
///
/// The [Listener] NEVER enters the gesture arena: scrolling, swiping, sliders
/// and map drags keep their own gestures. A pointer that travels more than
/// [cancelDistance] from where it went down is treated as that larger gesture
/// and the scale releases.
///
/// In interactive mode the tree is always
/// [Listener] -> [Transform] -> child, with the [Transform] at identity while
/// the press value is zero. Keeping that wrapper stable (rather than swapping
/// the child between bare and [Transform.scale] mid-press) preserves the
/// child's element and state, so a gesture owner inside the child — an
/// [InkWell] or [GestureDetector] — is not disposed while the finger is held
/// down. At rest the identity transform adds no visual scaling, no layer and
/// no running ticker, so layout, hit testing and every rest pixel remain the
/// child's own. Reduced motion returns the child untouched, and [enabled] lets
/// a caller opt a disabled control out.
class PressScale extends StatefulWidget {
  const PressScale({
    super.key,
    required this.child,
    this.enabled = true,
    this.scale = 0.97,
  });

  final Widget child;

  /// Whether this control can be pressed. A disabled control must not react.
  final bool enabled;

  /// The scale at full press. The rest value is always 1.
  final double scale;

  /// How long the control takes to press in.
  static const Duration down = Duration(milliseconds: 90);

  /// How far a pointer may move before it is treated as a scroll or swipe and
  /// the press is cancelled.
  static const double cancelDistance = 12;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this);
  int? _pointer;
  Offset? _origin;

  bool get _interactive => widget.enabled && AppMotion.enabled(context);

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onTick);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_interactive) _reset();
  }

  @override
  void didUpdateWidget(covariant PressScale oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_interactive) _reset();
  }

  @override
  void dispose() {
    _controller.removeListener(_onTick);
    _controller.dispose();
    super.dispose();
  }

  void _onTick() {
    if (mounted) setState(() {});
  }

  void _reset() {
    _pointer = null;
    _origin = null;
    if (_controller.value != 0) _controller.value = 0;
  }

  void _handleDown(PointerDownEvent event) {
    if (!_interactive) return;
    _pointer = event.pointer;
    _origin = event.position;
    _controller.animateTo(
      1,
      duration: PressScale.down,
      curve: Curves.easeOutCubic,
    );
  }

  void _handleMove(PointerMoveEvent event) {
    if (event.pointer != _pointer) return;
    final origin = _origin;
    if (origin == null) return;
    if ((event.position - origin).distance > PressScale.cancelDistance) {
      _cancel();
    }
  }

  void _handleUp(PointerUpEvent event) {
    if (event.pointer != _pointer) return;
    _release();
  }

  void _handleCancel(PointerCancelEvent event) {
    if (event.pointer != _pointer) return;
    _release();
  }

  void _cancel() {
    _pointer = null;
    _origin = null;
    _releaseAnimation();
  }

  void _release() {
    _pointer = null;
    _origin = null;
    _releaseAnimation();
  }

  void _releaseAnimation() {
    if (!AppMotion.enabled(context)) {
      _controller.value = 0;
      return;
    }
    _controller.animateBack(
      0,
      duration: AppMotion.fast,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final child = widget.child;
    if (!_interactive) return child;
    final value = _controller.value;
    // The Transform stays in the tree at value 0 so the child's element slot
    // never changes type during a press; at identity it paints the child
    // directly and runs no ticker.
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _handleDown,
      onPointerMove: _handleMove,
      onPointerUp: _handleUp,
      onPointerCancel: _handleCancel,
      child: Transform.scale(
        scale: 1 - (1 - widget.scale) * value,
        alignment: Alignment.center,
        child: child,
      ),
    );
  }
}
