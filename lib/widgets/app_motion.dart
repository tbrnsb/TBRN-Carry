import 'package:flutter/material.dart';

import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';

/// A progress bar that eases to its new value instead of jumping.
///
/// [LinearProgressIndicator] paints whatever value it is given on the frame it
/// is rebuilt, so checking an item made the bar snap from 0% to 40%. Easing it
/// over [AppMotion.fast] is the difference between a bar that reads as
/// responding and one that reads as glitching.
///
/// Reduced motion keeps the VALUE and drops the easing: the bar still moves to
/// the new fill, it just arrives on this frame.
class AppProgressBar extends StatelessWidget {
  const AppProgressBar({
    super.key,
    required this.value,
    this.minHeight = 6,
    this.color,
    this.trackColor,
  });

  /// 0.0 to 1.0. Values outside that range are clamped, because a negative
  /// tween target is not something the bar can draw.
  final double value;
  final double minHeight;

  /// The filled colour. Defaults to the theme's primary; a budget passes
  /// primary/expense/amber so its state is legible in the bar itself.
  final Color? color;

  /// The unfilled track. Defaults to the Material surface step; the
  /// design-final pack cards pass their own second surface role.
  final Color? trackColor;

  @override
  Widget build(BuildContext context) {
    final target = value.isNaN ? 0.0 : value.clamp(0.0, 1.0);
    final colorScheme = Theme.of(context).colorScheme;
    final fill = color ?? colorScheme.primary;

    return ClipRRect(
      borderRadius: BorderRadius.circular(minHeight),
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: target),
        duration: AppMotion.enabled(context) ? AppMotion.fast : Duration.zero,
        curve: Curves.easeOutCubic,
        builder: (context, animated, _) => LinearProgressIndicator(
          value: animated,
          minHeight: minHeight,
          backgroundColor: trackColor ?? colorScheme.surfaceContainerHighest,
          valueColor: AlwaysStoppedAnimation<Color>(fill),
        ),
      ),
    );
  }
}

/// A checklist item's label, which fades and strikes through when checked.
///
/// Wrapping the label rather than swapping it keeps the row from jumping, and
/// the fade is what makes checking read as a transition instead of a redraw.
class AppCheckableLabel extends StatelessWidget {
  const AppCheckableLabel({
    super.key,
    required this.text,
    required this.checked,
  });

  final String text;
  final bool checked;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final duration = AppMotion.enabled(context)
        ? AppMotion.fast
        : Duration.zero;

    return AnimatedDefaultTextStyle(
      duration: duration,
      curve: Curves.easeOut,
      style: theme.textTheme.bodyLarge!.copyWith(
        color: checked ? muted : theme.colorScheme.onSurface,
        decoration: checked ? TextDecoration.lineThrough : TextDecoration.none,
        decorationColor: muted,
      ),
      child: AnimatedOpacity(
        duration: duration,
        curve: Curves.easeOut,
        opacity: checked ? 0.7 : 1.0,
        child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis),
      ),
    );
  }
}

/// The ONE unprompted motion in the app: a slow breathing dot on the trip that
/// is actually running.
///
/// It is deliberately small and unhurried (a 2.4s cycle) so it reads as
/// "live", not as a notification. Nothing else on the app animates while idle.
///
/// With reduced motion the dot is drawn at full strength and does not pulse:
/// the state is still legible from the dot's presence, which is what carries
/// the meaning.
class PulsingDot extends StatefulWidget {
  const PulsingDot({super.key, this.size = 8, this.color});

  /// Diameter in logical pixels. The live mark is 8 — the route strip's end
  /// dot size, so the card's two dots are the same dot.
  final double size;

  /// Defaults to [AppTokens.primary].
  final Color? color;

  @override
  State<PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<PulsingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );
  late final Animation<double> _breathe = Tween<double>(
    begin: 0.45,
    end: 1.0,
  ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));

  /// Whether the controller was left running, so [didChangeDependencies] only
  /// starts it once and a rebuild cannot restart the cycle mid-breath.
  bool _running = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = AppMotion.enabled(context);
    if (enabled && !_running) {
      _running = true;
      _controller.repeat(reverse: true);
    } else if (!enabled && _running) {
      _running = false;
      _controller.stop();
      _controller.value = 1;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final dot = Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        color: widget.color ?? tokens.primary,
        shape: BoxShape.circle,
      ),
    );

    if (!_running) return ExcludeSemantics(child: dot);

    return ExcludeSemantics(
      child: FadeTransition(opacity: _breathe, child: dot),
    );
  }
}

/// The 0.96 → 1 dip a chip plays when it becomes selected.
///
/// The scale answers the tap (the brief's "chip selection scale"), so it is
/// short (150ms) and only runs on the transition INTO selection. At rest the
/// child is at its natural size, which is why the controller starts complete:
/// a chip that was already selected must not be drawn 4% small forever.
///
/// Reduced motion removes the transform entirely rather than running it at zero
/// duration, so no hint of a jump is left behind.
class AnimatedSelectionScale extends StatefulWidget {
  const AnimatedSelectionScale({
    super.key,
    required this.selected,
    required this.child,
  });

  final bool selected;
  final Widget child;

  @override
  State<AnimatedSelectionScale> createState() => _AnimatedSelectionScaleState();
}

class _AnimatedSelectionScaleState extends State<AnimatedSelectionScale>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: AppMotion.chip,
    value: 1,
  );
  late final Animation<double> _scale = Tween<double>(
    begin: 0.96,
    end: 1,
  ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));

  @override
  void didUpdateWidget(AnimatedSelectionScale oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected && !oldWidget.selected) {
      if (AppMotion.enabled(context)) {
        _controller.forward(from: 0);
      } else {
        _controller.value = 1;
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!AppMotion.enabled(context)) return widget.child;
    return ScaleTransition(scale: _scale, child: widget.child);
  }
}

/// The print-in: a newly saved ledger row drops from the slip's edge.
///
/// 220ms, easeOutCubic, a short 12dp slide and a fade — enough to say "this
/// row is the one you just wrote" without becoming a second loader. It runs
/// ONCE per widget mount and reports completion through [onFinished] so the
/// caller can drop the id it was keyed on (otherwise scrolling the row away
/// and back would replay it).
///
/// With reduced motion the row is simply there, and [onFinished] fires on the
/// next frame so the caller's bookkeeping cannot get stuck.
class PrintInRow extends StatefulWidget {
  const PrintInRow({super.key, required this.child, this.onFinished});

  final Widget child;
  final VoidCallback? onFinished;

  @override
  State<PrintInRow> createState() => _PrintInRowState();
}

class _PrintInRowState extends State<PrintInRow> {
  bool _notified = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // `MediaQuery` cannot be read in initState; this is the first frame it is
    // legal. Reduced motion means the row is simply present, so finish now.
    if (!_notified && !AppMotion.enabled(context)) {
      _notified = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onFinished?.call();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!AppMotion.enabled(context)) return widget.child;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: AppMotion.printIn,
      curve: Curves.easeOutCubic,
      onEnd: widget.onFinished,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          // FROM the slip's perforated edge: the row starts a little above its
          // resting place and settles down into it.
          offset: Offset(0, -12 * (1 - t)),
          child: child,
        ),
      ),
      child: widget.child,
    );
  }
}

/// A one-shot staggered entrance: each child fades in and rises into place.
///
/// ONE controller drives every child. Child [index] starts [stagger] after the
/// one before it and runs for [duration], so the whole entrance is [duration]
/// plus [stagger] for every child after the first. It forwards once on mount and
/// never repeats.
///
/// With reduced motion the controller is set to its end value before the first
/// build, so every child is drawn at rest immediately.
class StaggeredReveal extends StatefulWidget {
  const StaggeredReveal({
    super.key,
    required this.children,
    this.duration = AppMotion.fast,
    this.stagger = const Duration(milliseconds: 40),
    this.offset = 8,
    this.spacing = 0,
    this.debugLabel,
  });

  final List<Widget> children;

  /// How long one child's fade-and-rise takes.
  final Duration duration;

  /// The delay between one child starting and the next.
  final Duration stagger;

  /// How far below its resting place a child starts, in logical pixels.
  final double offset;

  /// The gap inserted between children. It is layout, not animation.
  final double spacing;

  /// Prefixes a [ValueKey] on each child so tests can inspect one reveal.
  final String? debugLabel;

  @override
  State<StaggeredReveal> createState() => _StaggeredRevealState();
}

class _StaggeredRevealState extends State<StaggeredReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration:
        widget.duration +
        widget.stagger *
            (widget.children.isEmpty ? 0 : widget.children.length - 1),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (AppMotion.enabled(context)) {
      _controller.forward();
    } else {
      _controller.value = 1;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    for (var i = 0; i < widget.children.length; i++) {
      if (i > 0 && widget.spacing > 0) {
        children.add(SizedBox(height: widget.spacing));
      }
      children.add(_reveal(i));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }

  Widget _reveal(int index) {
    final total = _controller.duration!.inMilliseconds.toDouble();
    final begin = widget.stagger.inMilliseconds * index / total;
    final end =
        (widget.stagger.inMilliseconds * index +
            widget.duration.inMilliseconds) /
        total;
    final span = end - begin;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final linear = span <= 0
            ? 1.0
            : ((_controller.value - begin) / span).clamp(0.0, 1.0);
        final eased = Curves.easeOutCubic.transform(linear);
        return Opacity(
          key: widget.debugLabel == null
              ? null
              : ValueKey('${widget.debugLabel}-$index'),
          opacity: eased,
          child: Transform.translate(
            offset: Offset(0, widget.offset * (1 - eased)),
            child: child,
          ),
        );
      },
      child: widget.children[index],
    );
  }
}

/// A number that counts to its new value when it changes.
///
/// Used for the slip's balance after a save: the money is already committed,
/// this is only the reading of it, so an interruption can never corrupt data.
/// A change with no previous value (first build) is drawn at its end value.
///
/// The widget owns no controller: [TweenAnimationBuilder] re-targets from
/// whatever is on screen to the new end, which is exactly the "count up from
/// where it was" the brief asks for. Reduced motion keeps the new value and
/// drops the ramp.
class AppCountUp extends StatelessWidget {
  const AppCountUp({super.key, required this.value, required this.builder});

  final double value;

  /// Builds the text for the value currently on screen.
  final Widget Function(double value) builder;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: value),
      duration: AppMotion.enabled(context) ? AppMotion.printIn : Duration.zero,
      curve: Curves.easeOutCubic,
      builder: (context, animated, _) => builder(animated),
    );
  }
}
