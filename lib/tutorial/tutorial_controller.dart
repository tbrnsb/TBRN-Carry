import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/tutorial/tutorial_session.dart';
import 'package:daily_companion/tutorial/tutorial_steps.dart';
import 'package:daily_companion/tutorial/tutorial_store.dart';
import 'package:daily_companion/widgets/transaction_chart_area.dart';

/// Which part of the tour is on screen.
///
/// [complete] keeps the practice scope alive until the user presses Done or
/// Next, so the complete card itself is still drawn over practice data.
enum TutorialPhase { idle, mission, complete }

/// Where a mission was started from.
///
/// [prompt] is the first-run tour and chains through every mission.
/// [help] is one section replayed from the guide: it
/// runs exactly one mission and then returns to Help. [helpTour] is the full
/// tour replayed from the guide: it chains like the prompt, never answers the
/// invitation, and returns to Help when it ends.
enum TutorialSource { prompt, help, helpTour }

/// The tour's state machine: phases, steps, signals and the practice epoch.
///
/// It owns the navigator key so it can close practice routes when a section
/// ends.
class TutorialController extends ChangeNotifier {
  TutorialController();

  /// The key `MaterialApp.navigatorKey` receives.
  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  /// The overlay proxy's focus node.
  ///
  /// The containment wrapper routes Tab here from a typable step, so the field
  /// keeps focus for typing but the keyboard cannot walk into the app behind
  /// the scrim.
  final FocusNode proxyFocusNode = FocusNode(debugLabel: 'tutorial-proxy');

  /// Called once when a PROMPT tour genuinely ends: its initial prompt was
  /// skipped, its final mission was Done, or the user skipped mid-tour.
  ///
  /// Help missions and the `next()` hand-off between chained missions are not
  /// endings — the host would otherwise open the appearance setup in the middle
  /// of the tour, or for a single mission the user opened from Help.
  VoidCallback? onFinished;

  TutorialPhase _phase = TutorialPhase.idle;
  TutorialMission? _mission;
  TutorialSource _source = TutorialSource.prompt;
  int _index = 0;
  int _epoch = 0;
  int _resolveTick = 0;
  int? _requestedTab;
  bool _routeChanged = false;
  bool _hasBackButton = false;
  bool _homeReset = false;
  bool _busy = false;
  bool _ending = false;
  bool _advancing = false;
  bool _chaining = false;
  bool _disposed = false;

  /// The guide's return route, set only for a Help-started mission.
  ///
  /// It is invoked from [done] and [skip] AFTER [end] has closed the practice
  /// session and popped its routes. It is deliberately not invoked by [end]
  /// itself or by [next]'s chain, so a full tour is not interrupted mid-way.
  VoidCallback? _onHelpFinished;

  /// Set once [onFinished] has fired for the current prompt tour, so a Done
  /// followed by an idle Skip (or a second Skip) cannot open the setup twice.
  bool _finishedNotified = false;

  TutorialPhase get phase => _phase;
  TutorialMission? get mission => _mission;
  TutorialSource get source => _source;
  int get stepIndex => _index;
  int get epoch => _epoch;

  /// Whether this start continues into the next mission.
  ///
  /// The first-run tour and the full Help replay chain; a single Help
  /// section does not. The complete card reads this to decide whether Next is a
  /// real control.
  bool get chainsMissions =>
      _source == TutorialSource.prompt || _source == TutorialSource.helpTour;

  bool get canSkipSection =>
      _phase == TutorialPhase.mission &&
      _source == TutorialSource.prompt &&
      _mission?.nextMission != null;

  /// Whether a finished Help start should return to the guide.
  bool get _returnsToHelp =>
      _source == TutorialSource.help || _source == TutorialSource.helpTour;

  /// Bumped whenever the overlay should re-resolve its target.
  int get resolveTick => _resolveTick;

  /// A Home destination selected on the tutorial's behalf, consumed by Home.
  int? get requestedTab => _requestedTab;

  /// Whether the last notify was caused by a route change the overlay still has
  /// to consume. Read through [takeRouteChanged] so one change resolves once.
  bool get routeChangePending => _routeChanged;

  /// Whether the route on top is a real page with something below it, so the
  /// app bar shows a back button the tour must leave tappable.
  ///
  /// Root Home and popup routes (sheets, dialogs) have no back arrow, so the
  /// scrim keeps their top-left corner blocked like any other pixel.
  bool get hasBackButton => _hasBackButton;

  /// Whether the last notify was caused by a mission ending, so Home has to
  /// return to Overview. Read through [takeHomeReset].
  bool get homeResetPending => _homeReset;

  /// Whether the practice providers should be mounted.
  bool get isPracticing =>
      _phase == TutorialPhase.mission || _phase == TutorialPhase.complete;

  /// Whether a mission is on screen, including its complete card.
  bool get isMissionRunning => isPracticing;

  /// Whether the current step's control takes typed text, so its focus must
  /// stay reachable even while the rest of the screen is focused out.
  bool get currentStepAcceptsText => currentStep?.acceptsText ?? false;

  /// The practice boxes, ready for [PracticeScope] to hand to the three writers.
  StorageService get practiceStorage => StorageService.practice();

  TutorialStep? get currentStep {
    final mission = _mission;
    if (mission == null) return null;
    if (_index < 0 || _index >= mission.steps.length) return null;
    return mission.steps[_index];
  }

  /// The controller above the current build, if a host mounted one.
  static TutorialController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TutorialScope>()?.notifier;

  static TutorialController of(BuildContext context) {
    final controller = maybeOf(context);
    assert(controller != null, 'No TutorialScope above this context');
    return controller!;
  }

  /// Starts one mission and opens a practice session.
  ///
  /// Idempotent while a start is in flight. Switching missions ends the old
  /// session first, so its practice rows never bleed into the next mission.
  ///
  /// [answerFirstRun] records that the first-run tour has started. Help replays
  /// and hand-offs between sections leave that marker alone.
  ///
  /// [onHelpFinished] is the guide's return route for a Help-started mission.
  /// It runs once from [done] or [skip], after [end] has closed the session. It
  /// is not called by [end] or by [next]'s chaining.
  Future<void> startMission(
    String missionId, {
    TutorialSource source = TutorialSource.prompt,
    bool answerFirstRun = true,
    VoidCallback? onHelpFinished,
  }) async {
    if (_busy) return;
    final mission = TutorialMissions.byId(missionId);
    if (mission == null) return;

    _busy = true;
    try {
      if (_phase == TutorialPhase.mission || _phase == TutorialPhase.complete) {
        await end();
      }
      if (answerFirstRun) {
        await TutorialStore.markStarted(mission.id);
      }
      await TutorialSession.start();
      // The new practice Home mounts a fresh chart area; open it on Where so a
      // mission that teaches both tabs always starts on the first one.
      TransactionChartArea.resetForSession();
      _mission = mission;
      _index = 0;
      _source = source;
      _onHelpFinished = onHelpFinished;
      _phase = TutorialPhase.mission;
      _requestedTab = null;
      _advancing = false;
      _routeChanged = false;
      _homeReset = false;
      _epoch++;
      _finishedNotified = false;
      notifyListeners();
    } finally {
      _busy = false;
    }
  }

  /// Advances only when [name] is the CURRENT step's signal.
  ///
  /// [_advancing] holds until the next frame so one tap that happens to emit
  /// the next step's signal — a sheet closing, a route settling — cannot skip a
  /// step. The re-entrancy is the whole point: the guard is not a debounce.
  void signal(String name) {
    final mission = _mission;
    if (_phase != TutorialPhase.mission || mission == null) return;
    if (_index < 0 || _index >= mission.steps.length) return;
    if (name != mission.steps[_index].signal) return;
    if (_advancing) return;

    _advancing = true;
    _index++;
    if (_index == mission.steps.length) {
      _phase = TutorialPhase.complete;
    }
    notifyListeners();
    WidgetsBinding.instance.addPostFrameCallback((_) => _advancing = false);
    WidgetsBinding.instance.scheduleFrame();
  }

  /// Advances a next-only step, or moves from the complete card to the next
  /// chained mission.
  ///
  /// An action step advances through its own signal; Next on one of those is a
  /// control the screen should not offer, so it is ignored here too. When the
  /// last next-only step of an [TutorialMission.autoNext] mission is pressed on
  /// a chaining start, the mission ends and the next one begins in the same
  /// gesture: the warm-up has no complete card.
  Future<void> next() async {
    if (_phase == TutorialPhase.complete) {
      final nextMission = _mission?.nextMission;
      if (chainsMissions && nextMission != null) {
        await _continueTo(nextMission);
      }
      return;
    }

    if (_phase != TutorialPhase.mission) return;
    final mission = _mission;
    if (mission == null) return;
    final step = currentStep;
    if (step == null || !step.nextOnly) return;
    if (_advancing || _chaining) return;

    if (_index + 1 < mission.steps.length) {
      _advancing = true;
      _index++;
      notifyListeners();
      WidgetsBinding.instance.addPostFrameCallback((_) => _advancing = false);
      WidgetsBinding.instance.scheduleFrame();
      return;
    }

    final nextMission = mission.nextMission;
    if (!mission.autoNext || !chainsMissions || nextMission == null) {
      _phase = TutorialPhase.complete;
      notifyListeners();
      return;
    }

    await _continueTo(nextMission);
  }

  /// Leaves the current section unfinished and moves on to the next one.
  Future<void> skipSection() async {
    final nextMission = _mission?.nextMission;
    if (canSkipSection && nextMission != null) await _continueTo(nextMission);
  }

  Future<void> _continueTo(TutorialMission nextMission) async {
    if (_chaining || _ending) return;
    _chaining = true;
    try {
      final source = _source;
      final onHelpFinished = _onHelpFinished;
      await end();
      await startMission(
        nextMission.id,
        source: source,
        answerFirstRun: false,
        onHelpFinished: onHelpFinished,
      );
    } finally {
      _chaining = false;
    }
  }

  /// The complete card's Done action, and the end of a single Help mission.
  Future<void> done() async {
    if (_phase != TutorialPhase.complete || _chaining || _ending) return;
    final source = _source;
    final onHelpFinished = _onHelpFinished;
    final returnsToHelp = _returnsToHelp;
    await end();
    if (source == TutorialSource.prompt) _notifyFinished();
    if (returnsToHelp) onHelpFinished?.call();
  }

  /// Skip from any phase. Idempotent through [end].
  Future<void> skip() async {
    if (_ending || _chaining) return;
    final wasRunning =
        _phase == TutorialPhase.mission || _phase == TutorialPhase.complete;
    final source = _source;
    final onHelpFinished = _onHelpFinished;
    final returnsToHelp = _returnsToHelp;
    await end();
    if (wasRunning && source == TutorialSource.prompt) _notifyFinished();
    if (wasRunning && returnsToHelp) onHelpFinished?.call();
  }

  /// Tells the host once that the prompt tour is over.
  ///
  /// Done and Skip can both be reached in the same teardown.
  void _notifyFinished() {
    if (_finishedNotified) return;
    _finishedNotified = true;
    onFinished?.call();
  }

  /// Ends a practice session and returns to idle.
  ///
  /// A completion record is written on the way out of [TutorialPhase.complete]
  /// only for a first-run prompt tour. Done, Next and Skip within that tour all
  /// leave the same history. A Help replay — one section or the full tour — is
  /// not first-run progress, so it writes neither `completed` nor
  /// `lastMission`. The epoch bump makes the keyed subtree retire the practice
  /// Navigator and Home.
  Future<void> end() async {
    if (_ending) return;
    if (_phase == TutorialPhase.idle && !TutorialSession.isActive) {
      return;
    }

    _ending = true;
    try {
      final mission = _mission;
      if (_phase == TutorialPhase.complete &&
          mission != null &&
          _source == TutorialSource.prompt) {
        await TutorialStore.markCompleted(mission.id);
      }
      await TutorialSession.end();
      // A practice route is not owned by the epoch-keyed subtree: it lives in
      // the Navigator, above it. Popping to the first route is what makes the
      // real Home visible again instead of a finished practice trip.
      navigatorKey.currentState?.popUntil((route) => route.isFirst);
      // The pops above emit routeChanged; that pending re-resolution belongs to
      // the session that is ending, not the one after it.
      _routeChanged = false;
      // Overview is the Home tab. A one-shot flag rather than a persisted tab:
      // only the end of a mission moves the user, never a normal resume.
      _homeReset = true;
      _phase = TutorialPhase.idle;
      _mission = null;
      _index = 0;
      _requestedTab = null;
      _advancing = false;
      // The end itself never returns to Help: done/skip captured the callback
      // first and calls it after this method. A chain that called end() did the
      // same, so the guide is not reopened between two missions.
      _onHelpFinished = null;
      _epoch++;
      notifyListeners();
    } finally {
      _ending = false;
    }
  }

  /// Survivors of a route change: the overlay re-resolves its hole and, when
  /// the step's target is on the route that just left, falls back quickly.
  ///
  /// A modal sliding in or out moves a target's global rect without rebuilding
  /// anything above the Navigator. The tick makes the overlay look again; the
  /// flag tells it this was a route event, not a step change, so a missing
  /// target gets three frames of grace rather than the full retry window.
  void routeChanged({bool? hasBackButton}) {
    if (hasBackButton != null) _hasBackButton = hasBackButton;
    _routeChanged = true;
    _resolveTick++;
    // The first route is pushed while the Navigator mounts, inside the build
    // phase of the widgets above it. Notifying there would mark an ancestor
    // dirty mid-build; the same signal is just as useful one frame later.
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks ||
        phase == SchedulerPhase.midFrameMicrotasks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_disposed) notifyListeners();
      });
    } else {
      notifyListeners();
    }
  }

  /// Consumes [routeChangePending] without a second notify.
  bool takeRouteChanged() {
    final changed = _routeChanged;
    _routeChanged = false;
    return changed;
  }

  /// Consumes [homeResetPending] without a second notify.
  bool takeHomeReset() {
    final reset = _homeReset;
    _homeReset = false;
    return reset;
  }

  @override
  void dispose() {
    _disposed = true;
    proxyFocusNode.dispose();
    super.dispose();
  }

  /// Asks Home to select [tab]. Home consumes it and does not echo it back.
  void requestTab(int tab) {
    _requestedTab = tab;
    notifyListeners();
  }

  /// Consumes the pending tab request without notifying, so Home can select the
  /// destination without a rebuild loop.
  int? takeRequestedTab() {
    final tab = _requestedTab;
    _requestedTab = null;
    return tab;
  }

  /// Re-arms target resolution after a fallback's Show me.
  void rearm() {
    _resolveTick++;
    notifyListeners();
  }

  /// Rewinds the mission to an earlier step, for a step whose route closed.
  ///
  /// Only ever moves backwards: a reopen id pointing at the current step or a
  /// later one is a data error and is ignored, so a rewind cannot loop. Returns
  /// whether the index changed.
  bool rewindToStep(String stepId) {
    final mission = _mission;
    if (_phase != TutorialPhase.mission || mission == null) return false;
    final index = mission.steps.indexWhere((step) => step.id == stepId);
    if (index < 0 || index >= _index) return false;
    _index = index;
    _advancing = false;
    _resolveTick++;
    notifyListeners();
    return true;
  }

  /// The practice expense form's data, and only for the step that saves it.
  ExpensePrefill? expensePrefillForStep(String stepId) =>
      stepId == 'money.save' ? const ExpensePrefill() : null;

  /// Puts the controller in a mission without touching storage.
  ///
  /// Overlay and controller tests drive arbitrary targets with this; the real
  /// missions always go through [startMission], which also opens the session.
  @visibleForTesting
  void debugBegin(
    TutorialMission mission, {
    TutorialSource source = TutorialSource.help,
  }) {
    _mission = mission;
    _index = 0;
    _source = source;
    _phase = TutorialPhase.mission;
    _requestedTab = null;
    _advancing = false;
    _routeChanged = false;
    _homeReset = false;
    notifyListeners();
  }
}

/// Makes the controller available to Home and any screen below it.
class TutorialScope extends InheritedNotifier<TutorialController> {
  const TutorialScope({
    super.key,
    required TutorialController controller,
    required super.child,
  }) : super(notifier: controller);
}

/// Tells [TutorialController] when the Navigator's stack changes.
///
/// The overlay is a sibling of the Navigator, so no route rebuild reaches it.
/// Without this signal a popped sheet left the bubble and hole on controls that
/// no longer existed until an unrelated resize forced a rebuild.
class TutorialRouteObserver extends NavigatorObserver {
  TutorialRouteObserver(this.controller);

  final TutorialController controller;

  /// Publishes the route signal and the back-button fact in one notify.
  ///
  /// Observer notifications flush after the history update, so `canPop()` names
  /// the new stack: a real [PageRoute] with a route below it shows a back
  /// button, while the first route and a [PopupRoute] do not.
  void _sync(Route<dynamic>? topRoute) {
    final navigator = controller.navigatorKey.currentState;
    controller.routeChanged(
      hasBackButton: topRoute is PageRoute && (navigator?.canPop() ?? false),
    );
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _sync(previousRoute);
    super.didPop(route, previousRoute);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _sync(route);
    super.didPush(route, previousRoute);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _sync(newRoute);
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _sync(previousRoute);
    super.didRemove(route, previousRoute);
  }
}
