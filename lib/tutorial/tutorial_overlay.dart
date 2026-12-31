import '../services/app_haptics.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/tutorial/tutorial_controller.dart';
import 'package:daily_companion/tutorial/tutorial_steps.dart';
import 'package:daily_companion/tutorial/tutorial_target.dart';
import 'package:daily_companion/widgets/app_button.dart';

/// The scrim, bubble, fallbacks and complete card over the live Navigator.
///
/// Everything is positioned from the target's GLOBAL bounds, re-resolved every
/// step and after every size or keyboard change. A page target is scrolled into
/// view once; a target that never appears falls back to its tab or its hint.
class TutorialOverlay extends StatefulWidget {
  const TutorialOverlay({super.key, required this.controller});

  final TutorialController controller;

  @override
  State<TutorialOverlay> createState() => _TutorialOverlayState();
}

class _TutorialOverlayState extends State<TutorialOverlay>
    with WidgetsBindingObserver {
  /// Twenty frames is about a third of a second: enough for a sheet to finish
  /// closing or a route to settle, short enough that a missing target does not
  /// leave the screen blank.
  static const int _maxAttempts = 20;

  /// Frames a new step keeps re-resolving. A modal slides in over ~250ms and
  /// its target's global rect moves every frame; the overlay is a sibling of
  /// the Navigator, so nothing rebuilds it during that route animation. This
  /// short window tracks the target until it settles.
  static const int _settleFramesPerStep = 60;

  /// Frames a route change gets to produce its target before the fallback is
  /// shown. A push or pop settles the new route's layout in one or two frames;
  /// waiting the full retry window would leave the old hole on screen, which is
  /// the bug this signal exists to fix.
  static const int _routeGraceFrames = 3;

  late TutorialController _controller;
  int _attempts = 0;
  int _settleFrames = 0;
  int _pointerId = 9000;
  bool _settleScheduled = false;
  bool _retryScheduled = false;
  bool _rewindScheduled = false;
  bool _forwarding = false;
  Timer? _fallbackTimer;
  String? _ensuredStepId;
  String? _lastStepId;
  int _lastTick = 0;

  @override
  void initState() {
    super.initState();
    _controller = widget.controller;
    _controller.addListener(_onControllerChanged);
    WidgetsBinding.instance.addObserver(this);
    _lastStepId = _controller.currentStep?.id;
    _lastTick = _controller.resolveTick;
  }

  @override
  void didUpdateWidget(TutorialOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      _controller.removeListener(_onControllerChanged);
      _controller = widget.controller;
      _controller.addListener(_onControllerChanged);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _fallbackTimer?.cancel();
    _controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  /// A rotation or a window resize re-lays every target in one frame, but the
  /// overlay's rect was read in BUILD, before that layout. Re-resolve after the
  /// frame, or the hole keeps the old orientation's coordinates: the device run
  /// left the "Open Trips" hole about 22 px left of the tab until something
  /// unrelated rebuilt it.
  @override
  void didChangeMetrics() {
    _ensuredStepId = null;
    _settleFrames = 0;
    _attempts = 0;
    if (!mounted) return;
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Re-arm once the new layout is in: `ensureVisible` runs again for the
      // current target and the settle window tracks any animation the resize
      // started.
      _ensuredStepId = null;
      _attempts = 0;
      _settleFrames = _settleFramesPerStep;
      setState(() {});
    });
  }

  void _onControllerChanged() {
    final routeChanged = _controller.takeRouteChanged();
    final stepId = _controller.currentStep?.id;
    final tick = _controller.resolveTick;
    if (routeChanged) {
      _lastStepId = stepId;
      _lastTick = tick;
      _ensuredStepId = null;
      _settleFrames = _settleFramesPerStep;
      // Give the route its grace frames, no more. The retry loop counts up from
      // here, so a covered or disposed target falls back almost immediately.
      _attempts = _maxAttempts - _routeGraceFrames;
    } else if (stepId != _lastStepId || tick != _lastTick) {
      _lastStepId = stepId;
      _lastTick = tick;
      _attempts = 0;
      _ensuredStepId = null;
      _settleFrames = _settleFramesPerStep;
    }
    if (mounted) setState(() {});
  }

  /// Keeps the hole on a target that is still moving.
  void _scheduleSettle() {
    if (_settleFrames <= 0 || _settleScheduled) return;
    _settleScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _settleScheduled = false;
      if (!mounted) return;
      if (_settleFrames <= 0) return;
      _settleFrames--;
      setState(() {});
    });
  }

  void _scheduleRetry(String stepId) {
    if (_retryScheduled) return;
    _retryScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _retryScheduled = false;
      if (!mounted) return;
      if (_controller.currentStep?.id != stepId) return;
      final target = _controller.currentStep?.target;
      final resolved =
          target != null && TutorialRegistry.rectOfCurrent(target) != null;
      setState(() {
        _attempts = resolved ? 0 : _attempts + 1;
      });
    });
  }

  /// Rewinds a step whose control closed with its route, after the fallback
  /// grace and outside build: the controller notifies its listeners, and doing
  /// that mid-build would mark the overlay dirty while it is building.
  bool _scheduleRewind(TutorialStep step, String reopenStepId) {
    if (_rewindScheduled) return true;
    _rewindScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _rewindScheduled = false;
      if (!mounted) return;
      if (_controller.currentStep?.id != step.id) return;
      _controller.rewindToStep(reopenStepId);
    });
    return true;
  }

  void _ensureVisibleOnce(TutorialStep step, BuildContext context) {
    if (_ensuredStepId == step.id) return;
    _ensuredStepId = step.id;
    final duration = AppMotion.enabled(context)
        ? AppMotion.fast
        : Duration.zero;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      if (_controller.currentStep?.id != step.id) return;
      await TutorialRegistry.ensureVisible(step.target, duration: duration);
      if (!mounted) return;
      if (_controller.currentStep?.id != step.id) return;
      // The scroll moved the target. Without a rebuild the hole and bubble keep
      // the pre-scroll rect and the spotlight lands where the control used to be.
      setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final media = MediaQuery.of(context);
      // The Navigator can be narrower than the display (split view, rotation).
      // Use its actual bounds for the spotlight and tap targets in the same frame.
      if (!box.biggest.isFinite || media.size == box.biggest) {
        return _buildLayer(context);
      }
      return MediaQuery(
        data: media.copyWith(size: box.biggest),
        child: Builder(builder: _buildLayer),
      );
    },
  );

  Widget _buildLayer(BuildContext context) {
    final controller = _controller;
    final phase = controller.phase;
    if (phase != TutorialPhase.mission && phase != TutorialPhase.complete) {
      return const SizedBox.shrink();
    }

    final media = MediaQuery.of(context);
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    // Dark dims enough to lift the bubble without hiding the page: .55 keeps
    // the spotlit control legible around it. Light stays at .42; a heavier
    // light scrim greyed the page out and read as disabled.
    final scrimColor = scheme.scrim.withValues(alpha: dark ? 0.55 : 0.42);
    final usable = _usableArea(media);

    if (phase == TutorialPhase.complete) {
      final mission = controller.mission;
      if (mission == null) return const SizedBox.shrink();
      return _layer(
        context,
        scrim: _Scrim(color: scrimColor),
        card: _completeCard(context, mission),
        usable: usable,
        target: null,
        proxy: null,
      );
    }

    final mission = controller.mission;
    final step = controller.currentStep;
    if (mission == null || step == null) return const SizedBox.shrink();

    final target = TutorialRegistry.rectOfCurrent(step.target);
    if (target == null) {
      if (_attempts < _maxAttempts) {
        _scheduleRetry(step.id);
        return const SizedBox.shrink();
      }
      final reopenStepId = step.reopenStepId;
      if (reopenStepId != null && _scheduleRewind(step, reopenStepId)) {
        return const SizedBox.shrink();
      }
      return _layer(
        context,
        scrim: _Scrim(color: scrimColor),
        card: _fallbackCard(context, step),
        usable: usable,
        target: null,
        proxy: null,
      );
    }

    _ensureVisibleOnce(step, context);
    _scheduleSettle();
    final safeBounds = (Offset.zero & media.size).deflate(3);
    final dock =
        media.size.width < 720 &&
        step.target.startsWith('nav.') &&
        target.height >= 48 &&
        target.width >= 48;
    // Navigation destinations are already full-size tiles. Keep the light
    // within one cell even at the first and last edges of the screen.
    final padded = dock ? target.deflate(4) : target.inflate(6);
    final holeRect = safeBounds.overlaps(padded)
        ? padded.intersect(safeBounds)
        : padded;
    final radius = math.min(
      tokens.controlRadius + 4,
      holeRect.shortestSide / 2,
    );
    final hole = RRect.fromRectAndRadius(holeRect, Radius.circular(radius));
    // Only a real pushed page shows an app-bar back arrow. Root Home and popup
    // routes get no hole here, so the scrim covers the app-bar title area.
    final backButton = controller.hasBackButton
        ? Rect.fromLTWH(0, media.padding.top, 56, 56)
        : null;

    return _layer(
      context,
      scrim: dock
          ? TweenAnimationBuilder<Rect?>(
              tween: RectTween(begin: holeRect, end: holeRect),
              duration: AppMotion.enabled(context)
                  ? AppMotion.medium
                  : Duration.zero,
              curve: Curves.easeOutCubic,
              builder: (_, frame, _) => _Scrim(
                color: scrimColor,
                hole: RRect.fromRectAndRadius(
                  frame!,
                  const Radius.circular(15),
                ),
                touchRect: target,
                backButton: backButton,
              ),
            )
          : _Scrim(
              color: scrimColor,
              hole: hole,
              backButton: backButton,
              ringColor: tokens.primary,
            ),
      card: _bubble(context, mission, step, usable),
      usable: usable,
      target: target,
      proxy: _proxy(step, target),
    );
  }

  Widget _layer(
    BuildContext context, {
    required Widget scrim,
    required Widget card,
    required Rect usable,
    required Rect? target,
    required Widget? proxy,
  }) {
    final media = MediaQuery.of(context);
    final width = math.max(
      0.0,
      math.min(440.0, media.size.width - AppSpacing.sm * 2),
    );
    final limit = math.max(0.0, usable.height - AppSpacing.md * 2);
    // A highlighted bottom tab leaves most of the screen free above it.
    // Give large text room there without covering mid-page controls.
    final roomy =
        usable.height < 520 ||
        (media.textScaler.scale(14) > 17 &&
            (_controller.currentStep?.target.startsWith('nav.') ?? false));
    final cap = math.max(240.0, usable.height * (roomy ? .86 : .42));
    final maxHeight = target == null
        ? limit
        : math.min(
            math.min(limit, cap),
            math.max(
              160.0,
              math.max(target.top - usable.top, usable.bottom - target.bottom) -
                  AppSpacing.md * 2,
            ),
          );
    final layer = Stack(
      key: const ValueKey('tutorial-layer'),
      fit: StackFit.expand,
      children: [
        scrim,
        ?proxy,
        CustomSingleChildLayout(
          delegate: _CardLayoutDelegate(
            target: target,
            usable: usable,
            width: width,
            maxHeight: maxHeight,
            gap: AppSpacing.sm,
            inset: AppSpacing.sm,
          ),
          child: maxHeight < 192 || media.textScaler.scale(1) > 1.6
              ? SingleChildScrollView(child: card)
              : card,
        ),
      ],
    );

    // The overlay is a sibling of the Navigator, so it has no Material above it
    // and would otherwise inherit WidgetsApp's red/yellow "no Material" fallback
    // style. That style's doubled underline survives every explicit text style
    // here, and a tour is not the place to show a developer warning. Merge only
    // the decoration away, so the inherited metrics (and this layout) do not
    // move.
    // A focus island: the tour's own stops are a scope, so Tab moves between
    // them rather than starting from the app root each press. The autofocus
    // puts the first stop (the proxy, or a card button) in hand as soon as the
    // overlay appears.
    return FocusScope(
      autofocus: true,
      child: DefaultTextStyle.merge(
        style: const TextStyle(decoration: TextDecoration.none),
        child: layer,
      ),
    );
  }

  /// A keyboard and screen-reader stand-in for the spotlit control.
  ///
  /// It sits exactly over the hole. A tap is consumed here and forwarded to the
  /// control through the binding: relying on the scrim's hole to pass touches
  /// through fails inside scrolling views, where the list's own gesture arena
  /// wins the pointer before the control sees it. The proxy is touch-inert only
  /// for the frame that forwards, so the synthetic pointer cannot come back to
  /// it.
  Widget _proxy(TutorialStep step, Rect target) {
    void activate() => _activateAt(step);
    return Positioned.fromRect(
      rect: target,
      child: IgnorePointer(
        ignoring: _forwarding,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (details) => _activateAt(step, at: details.globalPosition),
          child: Focus(
            focusNode: _controller.proxyFocusNode,
            // A next-only step's action is the bubble's Next button; focusing
            // the proxy too would race it for the keyboard's first stop.
            autofocus: !step.acceptsText && !step.nextOnly,
            onKeyEvent: (node, event) {
              if (event is! KeyDownEvent) return KeyEventResult.ignored;
              final key = event.logicalKey;
              if (key == LogicalKeyboardKey.enter ||
                  key == LogicalKeyboardKey.numpadEnter ||
                  key == LogicalKeyboardKey.space) {
                activate();
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: Semantics(
              key: const ValueKey('tutorial-proxy'),
              container: true,
              button: true,
              label: step.text,
              onTap: activate,
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
  }

  /// Sends a tap through the binding, so the control the hole exposes receives
  /// exactly what a finger would have sent.
  ///
  /// A physical tap forwards at the point the finger touched; a target that is
  /// a row (a field plus its add button) has its action off-centre, and sending
  /// the centre there would hit the field instead. Some controls also report a
  /// box offset from where they are drawn (the Money FAB accepts near its top,
  /// the chart tab only its centre). So after the physical send, if the step
  /// has not advanced and no route has changed, one centre tap is sent as a
  /// fallback. A control that worked the first time advanced the step, so it is
  /// never activated twice.
  ///
  /// Keyboard and screen-reader activation have no point, so they send only the
  /// centre. Each send makes the proxy touch-inert for its frame; otherwise its
  /// gesture detector would swallow the synthetic pointer.
  Future<void> _activateAt(TutorialStep step, {Offset? at}) async {
    if (_forwarding) return;
    final rect = TutorialRegistry.rectOfCurrent(step.target);
    if (rect == null || rect.isEmpty) return;
    final tick = _controller.resolveTick;
    if (!await _forward(at ?? rect.center)) return;
    if (at == null) return;

    _fallbackTimer?.cancel();
    _fallbackTimer = Timer(const Duration(milliseconds: 250), () {
      _fallbackTimer = null;
      if (!mounted) return;
      if (_controller.currentStep?.id != step.id) return;
      if (_controller.resolveTick != tick) return;
      final latest = TutorialRegistry.rectOfCurrent(step.target);
      if (latest == null || latest.isEmpty) return;
      _forward(latest.center);
    });
  }

  /// Dispatches one pointer down/up at [position], with the proxy inert for the
  /// frame so the synthetic pointer cannot land back on it.
  Future<bool> _forward(Offset position) async {
    if (_forwarding) return false;
    final pointer = _pointerId++;
    setState(() => _forwarding = true);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return false;
    try {
      GestureBinding.instance
        ..handlePointerEvent(
          PointerDownEvent(pointer: pointer, position: position),
        )
        ..handlePointerEvent(
          PointerUpEvent(pointer: pointer, position: position),
        );
    } finally {
      if (mounted) setState(() => _forwarding = false);
    }
    return true;
  }

  Widget _bubble(
    BuildContext context,
    TutorialMission mission,
    TutorialStep step,
    Rect usable,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final media = MediaQuery.of(context);
    final width = math.max(
      0.0,
      math.min(440.0, media.size.width - AppSpacing.sm * 2),
    );
    final number = _controller.stepIndex + 1;
    final total = mission.steps.length;

    return Semantics(
      key: const ValueKey('tutorial-bubble'),
      container: true,
      liveRegion: true,
      label: 'Step $number of $total: ${step.text}. ${step.body}',
      child: Container(
        width: width,
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          boxShadow: [
            BoxShadow(
              color: scheme.shadow.withValues(alpha: .15),
              blurRadius: 16,
              offset: const Offset(0, 5),
            ),
          ],
          color: dark ? tokens.field : tokens.card,
          border: Border.all(color: tokens.cardBorder),
          borderRadius: BorderRadius.circular(AppRadii.surface),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: SingleChildScrollView(
                key: ValueKey(step.id),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        _practiceBadge(context),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: Text(
                              MediaQuery.textScalerOf(context).scale(14) > 19
                                  ? '$number of $total'
                                  : '${mission.label} · $number of $total',
                              style: AppType.meta(scheme),
                              textAlign: TextAlign.end,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ExcludeSemantics(
                      child: Row(
                        children: [
                          for (var i = 0; i < total; i++)
                            Expanded(
                              child: AnimatedContainer(
                                duration: AppMotion.enabled(context)
                                    ? AppMotion.fast
                                    : Duration.zero,
                                height: 4,
                                margin: EdgeInsets.only(
                                  right: i == total - 1 ? 0 : 4,
                                ),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(2),
                                  color: i < number
                                      ? scheme.primary
                                      : scheme.outlineVariant,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      step.text,
                      style: AppType.rowTitle(scheme).copyWith(
                        fontSize: 21,
                        height: 1.12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(step.body, style: AppType.body(scheme)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              runSpacing: 0,
              children: [
                ..._skipActions(),
                if (step.nextOnly)
                  SizedBox(
                    width:
                        MediaQuery.textScalerOf(context).scale(14) > 17 ||
                            MediaQuery.sizeOf(context).width < 345
                        ? double.infinity
                        : null,
                    child: FilledButton(
                      autofocus: true,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(72, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      onPressed: () {
                        AppHaptics.tap();
                        _controller.next();
                      },
                      child: const Text('Next'),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _fallbackCard(BuildContext context, TutorialStep step) {
    final scheme = Theme.of(context).colorScheme;
    final tab = step.recoveryTab;
    // A modal step with neither a tab nor a hint has no honest instruction to
    // give: the scrim blocks the page, so a sentence naming the control would
    // be a suggestion the user cannot follow. It gets Skip and nothing else.
    final message = tab == null
        ? step.recoveryHint
        : 'This step is on ${_tabLabel(tab)}.';

    return _cardShell(
      context,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [_practiceBadge(context), const Spacer()]),
          if (message != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(message, style: AppType.body(scheme)),
          ],
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              if (tab != null)
                AppButton.primary(
                  label: 'Show me',
                  onPressed: () => _showMe(tab),
                ),
              ..._skipActions(),
            ],
          ),
        ],
      ),
    );
  }

  Widget _completeCard(BuildContext context, TutorialMission mission) {
    final scheme = Theme.of(context).colorScheme;
    // A single Help section runs exactly one mission: its complete card has
    // nothing to chain to, so a Next button would be a dead control. The
    // prompt's chain and the full Help replay both continue, so they show Next.
    final next = _controller.chainsMissions ? mission.nextMission : null;

    return Semantics(
      key: const ValueKey('tutorial-complete'),
      container: true,
      liveRegion: true,
      label: mission.completeTitle,
      child: _cardShell(
        context,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.check_circle_rounded,
                  color: scheme.primary,
                  size: 28,
                ),
                const SizedBox(width: 8),
                Text('Practice', style: AppType.label(scheme)),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(mission.completeTitle, style: AppType.screenTitleOf(context)),
            const SizedBox(height: AppSpacing.xs),
            Text(mission.completeBody, style: AppType.body(scheme)),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                if (next != null)
                  AppButton.primary(
                    label: 'Next: ${_missionLabel(next.id)}',
                    autofocus: true,
                    onPressed: () => _controller.next(),
                  )
                else
                  AppButton.primary(
                    label: 'Done',
                    autofocus: true,
                    onPressed: () => _controller.done(),
                  ),
                if (next != null && _controller.source != TutorialSource.prompt)
                  AppButton.secondary(
                    label: 'Done',
                    onPressed: () => _controller.done(),
                  ),
                if (next != null || _controller.source != TutorialSource.prompt)
                  ..._skipActions(),
              ],
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _skipActions() {
    final style = TextButton.styleFrom(
      minimumSize: const Size(48, 48),
      padding: const EdgeInsets.symmetric(horizontal: 4),
    );
    return [
      TextButton(
        style: style,
        onPressed: () {
          AppHaptics.tap();
          _controller.skip();
        },
        child: Text(
          _controller.source == TutorialSource.prompt
              ? 'Skip tutorial'
              : 'Skip',
        ),
      ),
      if (_controller.canSkipSection)
        TextButton(
          style: style,
          onPressed: () {
            AppHaptics.tap();
            _controller.skipSection();
          },
          child: const Text('Skip section'),
        ),
    ];
  }

  Widget _cardShell(BuildContext context, {required Widget child}) {
    final tokens = AppTokens.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final media = MediaQuery.of(context);
    final width = math.max(
      0.0,
      math.min(440.0, media.size.width - AppSpacing.sm * 2),
    );
    return Container(
      width: width,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: dark ? tokens.field : tokens.card,
        border: Border.all(color: tokens.cardBorder),
        borderRadius: BorderRadius.circular(AppRadii.surface),
      ),
      child: SingleChildScrollView(child: child),
    );
  }

  Widget _practiceBadge(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.explore_outlined, color: scheme.primary, size: 18),
        const SizedBox(width: 5),
        Text(
          'Practice',
          style: AppType.label(scheme)
              .copyWith(color: scheme.primary, fontWeight: FontWeight.w700),
        ),
      ],
    );
  }

  void _showMe(int tab) {
    _controller.navigatorKey.currentState?.popUntil((route) => route.isFirst);
    _controller.requestTab(tab);
    _controller.rearm();
  }

  static String _tabLabel(int index) => switch (index) {
    0 => 'Transactions',
    1 => 'Trips',
    2 => 'Overview',
    3 => 'Pack',
    4 => 'Places',
    _ => 'Home',
  };

  static String _missionLabel(String id) =>
      id.isEmpty ? id : '${id[0].toUpperCase()}${id.substring(1)}';

  static Rect _usableArea(MediaQueryData media) {
    final bottom =
        media.size.height - media.padding.bottom - media.viewInsets.bottom;
    return Rect.fromLTRB(
      0,
      media.padding.top,
      media.size.width,
      math.max(media.padding.top, bottom),
    );
  }
}

/// Lays the card out below the hole if it fits, else above it, else pins it to
/// the top of the usable area. With no target the card is centred.
class _CardLayoutDelegate extends SingleChildLayoutDelegate {
  const _CardLayoutDelegate({
    required this.target,
    required this.usable,
    required this.width,
    required this.maxHeight,
    required this.gap,
    required this.inset,
  });

  final Rect? target;
  final Rect usable;
  final double width;
  final double maxHeight;
  final double gap;
  final double inset;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(maxWidth: width, maxHeight: maxHeight);

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    double x = (usable.width - childSize.width) / 2;
    x = x
        .clamp(inset, math.max(inset, usable.width - inset - childSize.width))
        .toDouble();

    final target = this.target;
    double y;
    if (target == null) {
      y = usable.top + (usable.height - childSize.height) / 2;
    } else {
      final below = target.bottom + gap;
      final above = target.top - gap - childSize.height;
      if (below + childSize.height <= usable.bottom) {
        y = below;
      } else if (above >= usable.top &&
          above + childSize.height <= usable.bottom) {
        y = above;
      } else {
        y = usable.top + gap;
      }
    }
    y = y
        .clamp(
          usable.top + inset,
          math.max(
            usable.top + inset,
            usable.bottom - inset - childSize.height,
          ),
        )
        .toDouble();
    return Offset(x, y);
  }

  @override
  bool shouldRelayout(_CardLayoutDelegate oldDelegate) =>
      target != oldDelegate.target ||
      usable != oldDelegate.usable ||
      width != oldDelegate.width ||
      maxHeight != oldDelegate.maxHeight ||
      gap != oldDelegate.gap ||
      inset != oldDelegate.inset;
}

/// Dims the page around a rounded hole and blocks every tap except the hole and,
/// when the page has one, the top-left app-bar back button.
class _Scrim extends LeafRenderObjectWidget {
  const _Scrim({
    required this.color,
    this.hole,
    this.touchRect,
    this.backButton,
    this.ringColor,
  });

  final Color color;
  final RRect? hole;
  final Rect? touchRect;
  final Rect? backButton;
  final Color? ringColor;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderScrim(
    color: color,
    hole: hole,
    touchRect: touchRect,
    backButton: backButton,
    ringColor: ringColor,
  );

  @override
  void updateRenderObject(BuildContext context, _RenderScrim renderObject) {
    renderObject
      ..color = color
      ..hole = hole
      ..touchRect = touchRect
      ..backButton = backButton
      ..ringColor = ringColor
      ..markNeedsPaint();
  }
}

class _RenderScrim extends RenderBox {
  _RenderScrim({
    required this.color,
    this.hole,
    this.touchRect,
    this.backButton,
    this.ringColor,
  });

  Color color;
  RRect? hole;
  Rect? touchRect;
  Rect? backButton;
  Color? ringColor;

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void performResize() {
    size = constraints.biggest;
  }

  @override
  void performLayout() {}

  @override
  void paint(PaintingContext context, Offset offset) {
    final path = Path()..fillType = PathFillType.evenOdd;
    path.addRect(Offset.zero & size);
    final hole = this.hole;
    if (hole != null) path.addRRect(hole);
    final back = backButton;
    if (back != null) path.addRect(back);
    final canvas = context.canvas;
    canvas.save();
    canvas.translate(offset.dx, offset.dy);
    canvas.drawPath(path, Paint()..color = color);

    final ring = ringColor;
    if (hole != null && ring != null) {
      canvas.drawRRect(
        hole,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = ring,
      );
    }
    canvas.restore();
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (touchRect?.contains(position) ?? hole?.contains(position) ?? false) {
      return false;
    }
    if (backButton?.contains(position) ?? false) return false;
    result.add(BoxHitTestEntry(this, position));
    return true;
  }
}

/// Hides the app behind the tour from keyboard focus and assistive technology.
///
/// The scrim is a touch layer only: without this, Tab reaches the gear behind
/// the overlay and a screen reader reads controls the user cannot see. The
/// overlay itself stays outside this widget, so its bubble, proxy and card
/// remain the only reachable nodes.
class TutorialContainment extends StatelessWidget {
  const TutorialContainment({
    super.key,
    required this.active,
    required this.excludeFocus,
    required this.proxyFocus,
    required this.child,
  });

  /// Hides the subtree's semantics while a mission is on screen.
  final bool active;

  /// Stops Tab and pointer focus from reaching the subtree's controls.
  ///
  /// False for a step whose own control is a text field: excluding focus would
  /// make the field the step points at impossible to type into.
  final bool excludeFocus;

  /// The tour's proxy stop, used as the landing place for Tab from a field.
  final FocusNode proxyFocus;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    var result = child;
    // A typable step cannot exclude focus, so the field stays reachable. It
    // still must not let Tab walk into the app behind the scrim: catch both
    // directions and send focus to the tour's own stop instead.
    if (active && !excludeFocus) {
      result = Shortcuts(
        shortcuts: const <ShortcutActivator, Intent>{
          SingleActivator(LogicalKeyboardKey.tab): _TutorialNextStopIntent(),
          SingleActivator(LogicalKeyboardKey.tab, shift: true):
              _TutorialNextStopIntent(),
        },
        child: Actions(
          actions: <Type, Action<Intent>>{
            _TutorialNextStopIntent: CallbackAction<_TutorialNextStopIntent>(
              onInvoke: (_) {
                proxyFocus.requestFocus();
                return null;
              },
            ),
          },
          child: result,
        ),
      );
    }
    if (active) {
      result = ExcludeSemantics(excluding: true, child: result);
    }
    if (excludeFocus) {
      result = ExcludeFocus(excluding: true, child: result);
    }
    return result;
  }
}

/// Tab or Shift+Tab pressed inside a typable step.
class _TutorialNextStopIntent extends Intent {
  const _TutorialNextStopIntent();
}
