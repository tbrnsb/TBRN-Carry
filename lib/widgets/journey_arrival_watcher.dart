import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/screens/journeys/edit_journey_end.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/journey_track_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/services/journey_stop_detection.dart';
import 'package:daily_companion/services/notification_service.dart';
import 'package:daily_companion/tutorial/practice_mode.dart';
import 'package:daily_companion/utils/format.dart';

/// An explicit link wins. A custom pin must never inherit the radius or
/// notification setting of a different saved place that happens to be nearby.
Location? arrivalPlace(JourneyStop stop, List<Location> places) {
  if (stop.locationId != null) {
    return places.where((p) => p.id == stop.locationId).firstOrNull;
  }
  if (!stop.matchSavedPlace) return null;
  final matches = places.where(
    (p) =>
        p.name.trim().toLowerCase() == stop.name.trim().toLowerCase() &&
        (stop.latitude == null || stop.latitude == p.latitude) &&
        (stop.longitude == null || stop.longitude == p.longitude),
  );
  return matches.length == 1 ? matches.single : null;
}

/// Turns the live position feed into stops and end-of-trip prompts.
///
/// Runs above the whole app, not on a screen: a stop must be saved while the
/// phone is in a pocket, which is exactly when no journey screen is mounted.
/// Positions are shared with [JourneyTrackProvider]; this never opens a second
/// location stream.
class JourneyArrivalWatcher extends StatefulWidget {
  const JourneyArrivalWatcher({
    super.key,
    required this.child,
    this.navigatorKey,
  });

  final GlobalKey<NavigatorState>? navigatorKey;

  final Widget child;

  /// A pushed detail page is a safe prompt surface only while that exact
  /// journey is visible. A sheet or form above it makes the route non-current.
  static VoidCallback? registerDetail(BuildContext context, String journeyId) {
    final owner = context
        .findAncestorStateOfType<_JourneyArrivalWatcherState>();
    final route = ModalRoute.of(context);
    if (owner == null || route == null) return null;
    owner._details[route] = journeyId;
    return () => owner._details.remove(route);
  }

  @override
  State<JourneyArrivalWatcher> createState() => _JourneyArrivalWatcherState();
}

class _JourneyArrivalWatcherState extends State<JourneyArrivalWatcher>
    with WidgetsBindingObserver {
  /// Do not fire on the place the trip started from in the first two minutes;
  /// leaving the house is not an arrival.
  static const Duration _startGrace = Duration(minutes: 2);

  /// Keep the quicker arrival rule for stops already on the route.
  static const Duration _dwell = Duration(seconds: 25);

  /// How long after reaching the destination before the app asks whether the
  /// journey was forgotten.
  static const Duration _forgetAfter = Duration(minutes: 30);
  static const _pendingStopPreference = 'active_journey_stop_suggestions';
  static const _deviceSuggestionKey = 'journey_stop_suggestion';

  final _details = <ModalRoute<dynamic>, String>{};
  bool _blocked(NavigatorState navigator, String journeyId) =>
      navigator.canPop() &&
      !_details.entries.any(
        (e) =>
            e.value == journeyId &&
            e.key.isCurrent &&
            e.key.navigator == navigator,
      );

  Timer? _deferredPrompt;
  StreamSubscription<Position>? _positions;
  String? _journeyId;
  String? _nearNamedStop;
  DateTime? _namedSince;
  DateTime? _lastNamedFix;
  final Set<String> _handled = {};
  JourneyStopDetection _detector = JourneyStopDetection();
  final List<StationaryVisit> _pending = [];
  final Set<StationaryVisit> _notified = {};
  final Map<StationaryVisit, String> _departuresToSave = {};
  Timer? _suggestionTimer;
  bool _showingSuggestion = false;
  bool _restoringSuggestions = false;
  Future<void> _suggestionWrites = Future.value();
  Future<void> _notificationWork = Future.value();
  String? _parkingStopId;
  DepartureEvidence? _departure;
  bool _resuming = false;
  final Set<(String, DateTime)> _prompted = {};
  ModalRoute<dynamic>? _forgottenEndRoute;
  (String, DateTime)? _visibleForgottenEnd;
  Future<void> _endNotificationWork = Future.value();
  Object? _destinationTarget;
  (String, DateTime?)? _endReminder;

  Object _targetFor(JourneyStop stop, List<Location> places) {
    final place = arrivalPlace(stop, places);
    final latitude = stop.latitude ?? place?.latitude;
    final longitude = stop.longitude ?? place?.longitude;
    return (
      stop.id,
      stop.locationId ?? place?.id,
      latitude,
      longitude,
      latitude == null || longitude == null
          ? stop.name.trim().toLowerCase()
          : null,
    );
  }

  void _syncDestination(Journey journey, List<Location> places) {
    final destination = journey.sortedStops.last;
    final target = _targetFor(destination, places);
    if (_destinationTarget == target) return;
    _destinationTarget = target;
    _handled.remove(destination.id);
    if (_nearNamedStop == destination.id) {
      _nearNamedStop = null;
      _namedSince = null;
      _lastNamedFix = null;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    _deferredPrompt?.cancel();
    _suggestionTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_positions?.cancel());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _sync();
      unawaited(_showNextSuggestion());
      _maybePromptForgottenEnd();
    } else if (state == AppLifecycleState.paused) {
      _deferredPrompt?.cancel();
      _maybePromptForgottenEnd();
    }
  }

  void _sync() {
    if (!mounted) return;
    final journey = context.read<JourneyProvider>().activeJourney;
    final enabled = context.read<SettingsProvider>().autoSaveStops;
    // Listening here never starts GPS. The recorder owns permission, the
    // active journey and the feed, including low-power usual-route checks.
    if (journey == null || !journey.isRunning || PracticeMode.active) {
      final previous = _journeyId;
      unawaited(_positions?.cancel());
      _positions = null;
      _journeyId = null;
      _resetDetection();
      if (previous != null) {
        _clearPersistedSuggestions(previous);
        unawaited(_withdrawSuggestionNotification());
      }
      return;
    }
    if (_journeyId == journey.id && _positions != null) {
      _syncDestination(
        journey,
        context.read<LocationProvider?>()?.locations ?? [],
      );
      if (!enabled && _pending.isNotEmpty) {
        _pending.clear();
        _notified.clear();
        _detector = JourneyStopDetection();
        _suggestionTimer?.cancel();
        _clearPersistedSuggestions(journey.id);
        unawaited(_withdrawSuggestionNotification());
      }
      return;
    }

    final previous = _journeyId;
    if (previous != null) {
      _clearPersistedSuggestions(previous);
      unawaited(_withdrawSuggestionNotification());
    }
    unawaited(_positions?.cancel());
    _journeyId = journey.id;
    _resetDetection();
    _syncDestination(
      journey,
      context.read<LocationProvider?>()?.locations ?? [],
    );
    _positions = context.read<JourneyTrackProvider>().positions.listen(
      _onPosition,
    );
    _restoringSuggestions = true;
    unawaited(_restoreSuggestions(journey.id));
  }

  Future<void> _restoreSuggestions(String journeyId) async {
    try {
      await _suggestionWrites;
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || _journeyId != journeyId || PracticeMode.active) return;
      final stored = prefs.getString(_pendingStopPreference);
      if (stored == null) return;
      final saved = jsonDecode(stored);
      if (saved is! Map || saved['journey'] != journeyId) return;
      final visits = saved['visits'];
      if (visits is! List) return;
      for (final raw in visits.whereType<Map>()) {
        final visit = StationaryVisit.fromJson(raw);
        if (visit.handled && visit.departedAt != null) continue;
        _pending.add(visit);
        if (saved['activeVisit'] ==
            visit.anchor.timestamp.millisecondsSinceEpoch) {
          _detector.current = visit;
        }
      }
    } on Object catch (error) {
      debugPrint('Could not restore stop suggestions: $error');
    } finally {
      if (mounted && _journeyId == journeyId) {
        _restoringSuggestions = false;
        unawaited(_showNextSuggestion());
      }
    }
  }

  void _persistSuggestions() {
    final journeyId = _journeyId;
    if (journeyId == null || PracticeMode.active) return;
    if (_pending.isEmpty) {
      _clearPersistedSuggestions(journeyId);
      return;
    }
    final data = jsonEncode({
      'journey': journeyId,
      'activeVisit': _detector.current?.anchor.timestamp.millisecondsSinceEpoch,
      'visits': [for (final visit in _pending) visit.toJson()],
    });
    _writeSuggestions((prefs) async {
      await prefs.setString(_pendingStopPreference, data);
    });
  }

  void _clearPersistedSuggestions(String journeyId) {
    if (PracticeMode.active) return;
    _writeSuggestions((prefs) async {
      final raw = prefs.getString(_pendingStopPreference);
      if (raw == null) return;
      final saved = jsonDecode(raw);
      if (saved is Map && saved['journey'] == journeyId) {
        await prefs.remove(_pendingStopPreference);
      }
    });
  }

  void _writeSuggestions(Future<void> Function(SharedPreferences) write) {
    _suggestionWrites = _suggestionWrites.then((_) async {
      try {
        await write(await SharedPreferences.getInstance());
      } on Object catch (error) {
        debugPrint('Could not save stop suggestions: $error');
      }
    });
  }

  void _resetDetection() {
    _nearNamedStop = null;
    _destinationTarget = null;
    _namedSince = null;
    _lastNamedFix = null;
    _handled.clear();
    _detector = JourneyStopDetection();
    _pending.clear();
    _notified.clear();
    _departuresToSave.clear();
    _suggestionTimer?.cancel();
    _restoringSuggestions = false;
    _parkingStopId = null;
    _departure = null;
  }

  @override
  Widget build(BuildContext context) {
    final journey = context.watch<JourneyProvider>().activeJourney;
    final journeyId = journey?.isRunning == true ? journey!.id : null;
    final enabled = context.watch<SettingsProvider>().autoSaveStops;
    final reminder = journeyId == null
        ? null
        : (journeyId, journey?.forgottenEndDestination?.arrivedAt);

    if (journeyId != _journeyId || !enabled || reminder != _endReminder) {
      _endReminder = reminder;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _sync();
        _maybePromptForgottenEnd();
      });
    }
    return widget.child;
  }

  void _onPosition(Position position) {
    if (!mounted || _restoringSuggestions || PracticeMode.active) return;
    final journeys = context.read<JourneyProvider>();
    final journey = journeys.activeJourney;
    final tracks = context.read<JourneyTrackProvider>();
    if (journey == null ||
        journey.id != _journeyId ||
        journey.id != tracks.trackingJourneyId ||
        journey.status != JourneyStatus.active) {
      return;
    }
    final arrival = position.timestamp.toLocal();
    if (arrival.difference(journey.startTime) < _startGrace) return;
    final places = context.read<LocationProvider>().locations;
    _syncDestination(journey, places);
    final settings = context.read<SettingsProvider>();

    final previous = _detector.current;
    final visit = settings.autoSaveStops && !tracks.isUsualRoute
        ? _detector.observe(
            position,
            Duration(minutes: settings.stopDetectionMinutes),
          )
        : null;
    final departure = previous?.departedAt;
    if (previous != null && departure != null) {
      final savedId = _departuresToSave.remove(previous);
      if (savedId != null) {
        unawaited(journeys.markDeparted(journey.id, savedId, at: departure));
      }
      if (_pending.contains(previous)) {
        if (previous.handled) _pending.remove(previous);
        _persistSuggestions();
      }
    }
    final parking = journeys.currentStopFor(journey.id);
    if (parking != null) {
      if (parking.detectDeparture && !_resuming) {
        _checkDeparture(journey, parking, position, places);
      }
      return;
    }
    _parkingStopId = null;
    _departure = null;
    if (tracks.isPaused) return;
    if (!JourneyStopDetection.reliable(position)) return;
    if (_checkNamedArrival(
      journey,
      position,
      places,
      destinationOnly: tracks.isUsualRoute || !settings.autoSaveStops,
      save: settings.autoSaveStops,
    )) {
      if (visit != null) visit.handled = true;
      return;
    }
    if (visit != null && !_pending.contains(visit)) {
      _pending.add(visit);
      _persistSuggestions();
    }
    unawaited(_showNextSuggestion());
  }

  bool _checkNamedArrival(
    Journey journey,
    Position position,
    List<Location> places, {
    required bool destinationOnly,
    required bool save,
  }) {
    JourneyStop? closest;
    var metres = double.infinity;
    for (final stop in journey.sortedStops) {
      if (destinationOnly && stop.role != JourneyStopRole.destination) continue;
      final place = arrivalPlace(stop, places);
      final lat = stop.latitude ?? place?.latitude;
      final lng = stop.longitude ?? place?.longitude;
      if (lat == null || lng == null) continue;
      final distance = _distance(position, lat, lng);
      if (distance <= (place?.radiusMeters ?? 40) && distance < metres) {
        closest = stop;
        metres = distance;
      }
    }
    if (closest == null) {
      _nearNamedStop = null;
      return false;
    }

    if (closest.role == JourneyStopRole.origin ||
        closest.arrivedAt != null ||
        (closest.role == JourneyStopRole.destination &&
            journey.arrivedDestination != null)) {
      _nearNamedStop = null;
      return metres <= 55;
    }
    // A saved place can have a large alert radius. A waypoint pauses GPS only
    // after the phone actually settles near it.
    if (closest.role == JourneyStopRole.waypoint &&
        (metres > 55 || position.speed >= 1.3)) {
      _nearNamedStop = null;
      return false;
    }

    final arrivedAt = position.timestamp.toLocal();
    final last = _lastNamedFix;
    if (_nearNamedStop != closest.id ||
        last == null ||
        arrivedAt.difference(last) > const Duration(seconds: 75)) {
      _nearNamedStop = closest.id;
      _namedSince = arrivedAt;
    }
    _lastNamedFix = arrivedAt;
    final since = _namedSince ?? arrivedAt;
    if (!_handled.contains(closest.id) &&
        arrivedAt.difference(since) >= _dwell) {
      _handled.add(closest.id);
      if (save) {
        unawaited(_saveNamedArrival(journey, closest, since, position, places));
      } else if (arrivalPlace(closest, places)?.notificationsEnabled != false) {
        unawaited(_notifyDestination(journey, closest));
      }
    }
    return true;
  }

  Future<void> _saveNamedArrival(
    Journey journey,
    JourneyStop stop,
    DateTime arrival,
    Position position,
    List<Location> places,
  ) async {
    final journeys = context.read<JourneyProvider>();
    final tracks = context.read<JourneyTrackProvider>();
    final place = arrivalPlace(stop, places);
    final latitude = stop.latitude ?? place?.latitude;
    final longitude = stop.longitude ?? place?.longitude;
    final destinationArrival = journey.arrivedDestination?.arrivedAt;
    final parked =
        stop.role == JourneyStopRole.waypoint &&
        (destinationArrival == null || arrival.isAfter(destinationArrival));
    final canCheckDeparture =
        parked &&
        latitude != null &&
        longitude != null &&
        _distance(position, latitude, longitude) <= 35;

    await journeys.markArrived(
      journey.id,
      stop.id,
      arrival: arrival,
      atStop: parked,
      detectDeparture: canCheckDeparture,
    );
    if (!mounted || journeys.activeJourney?.id != journey.id) return;
    final saved = journeys
        .getJourneyById(journey.id)
        ?.stops
        .where((row) => row.id == stop.id)
        .firstOrNull;
    if (saved == null || saved.arrivedAt == null) {
      _handled.remove(stop.id);
      return;
    }
    if (_targetFor(saved, places) != _targetFor(stop, places)) return;

    if (parked) {
      if (canCheckDeparture) {
        _parkingStopId = stop.id;
        _departure = DepartureEvidence(position.latitude, position.longitude);
      }
      await tracks.pauseForStop(
        journeyId: journey.id,
        stopId: stop.id,
        at: canCheckDeparture ? null : arrival,
        watchDeparture: canCheckDeparture,
      );
    }
    if (place?.notificationsEnabled != false &&
        journeys.activeJourney?.id == journey.id &&
        journeys.activeJourney?.isRunning == true) {
      if (parked) {
        await NotificationService.showTripReminder(
          title: 'Stop reached: ${stop.name}',
          body: 'Saved at ${AppFormat.time(arrival)}.',
          icon: NotificationService.journeyIcon,
          payload: 'dailycompanion://journey/${journey.id}',
        );
      } else if (stop.role == JourneyStopRole.destination) {
        await _notifyDestination(journey, stop);
      }
    }
    if (stop.role == JourneyStopRole.destination) {
      await _maybePromptForgottenEnd();
    }
  }

  Future<void> _notifyDestination(Journey journey, JourneyStop stop) =>
      NotificationService.showTripReminder(
        title: 'You’ve reached ${stop.name}',
        body: 'Open the journey to check your stops and finish the trip.',
        icon: NotificationService.journeyIcon,
        payload: 'dailycompanion://journey/${journey.id}',
      );

  void _checkDeparture(
    Journey journey,
    JourneyStop stop,
    Position position,
    List<Location> places,
  ) {
    if (_parkingStopId != stop.id) {
      final place = arrivalPlace(stop, places);
      final latitude = stop.latitude ?? place?.latitude;
      final longitude = stop.longitude ?? place?.longitude;
      if (latitude == null || longitude == null) return;
      _parkingStopId = stop.id;
      _departure = DepartureEvidence(latitude, longitude);
    }
    final leftAt = _departure?.observe(position);
    if (leftAt == null) return;
    unawaited(_saveDeparture(journey.id, stop.id, leftAt));
  }

  Future<void> _saveDeparture(
    String journeyId,
    String stopId,
    DateTime leftAt,
  ) async {
    _resuming = true;
    try {
      final journeys = context.read<JourneyProvider>();
      final tracks = context.read<JourneyTrackProvider>();
      await journeys.markDeparted(journeyId, stopId, at: leftAt);
      if (!mounted || journeys.activeJourney?.id != journeyId) return;
      final saved = journeys
          .getJourneyById(journeyId)
          ?.stops
          .where((stop) => stop.id == stopId)
          .firstOrNull;
      if (saved?.departedAt != null && tracks.pausedStopId == stopId) {
        await tracks.resumeFromStop(at: saved?.departedAt);
        if (mounted &&
            journeys.activeJourney?.id == journeyId &&
            context.read<SettingsProvider>().packReminders &&
            arrivalPlace(
                  saved!,
                  context.read<LocationProvider>().locations,
                )?.notificationsEnabled !=
                false) {
          final remaining =
              context
                  .read<ChecklistProvider?>()
                  ?.getChecklistsForJourney(journeyId)
                  .expand((list) => list.progressItems)
                  .where((item) => !item.isChecked)
                  .length ??
              0;
          if (remaining > 0) {
            unawaited(
              NotificationService.showTripReminder(
                title: 'Check your pack',
                body: remaining == 1
                    ? 'One item is still unchecked.'
                    : '$remaining items are still unchecked.',
                payload: 'dailycompanion://journey/$journeyId',
              ),
            );
          }
        }
      }
      if (mounted) unawaited(_showNextSuggestion());
    } finally {
      _resuming = false;
    }
  }

  Future<void> _showNextSuggestion() async {
    if (!mounted ||
        _showingSuggestion ||
        _restoringSuggestions ||
        PracticeMode.active ||
        !context.read<SettingsProvider>().autoSaveStops) {
      return;
    }
    final journeys = context.read<JourneyProvider>();
    final journey = journeys.activeJourney;
    if (journey == null || journey.id != _journeyId || !journey.isRunning) {
      return;
    }
    final now = DateTime.now();
    final visit = _pending
        .where(
          (item) => !item.handled && !(item.remindAt?.isAfter(now) ?? false),
        )
        .firstOrNull;
    if (visit == null) {
      final reminders =
          _pending
              .where((item) => !item.handled)
              .map((item) => item.remindAt)
              .whereType<DateTime>()
              .toList()
            ..sort();
      if (reminders.isNotEmpty) {
        _suggestionTimer?.cancel();
        _suggestionTimer = Timer(
          reminders.first.difference(now),
          _showNextSuggestion,
        );
      }
      return;
    }
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) {
      if (_notified.add(visit)) {
        await _queueSuggestionNotification(
          () => NotificationService.showTripReminder(
            title: 'Add a stop?',
            body: 'You stopped at ${AppFormat.time(visit.arrivedAt)}.',
            payload: 'dailycompanion://overview',
            deviceNotificationKey: _deviceSuggestionKey,
          ),
        );
      }
      return;
    }
    final dialogContext =
        widget.navigatorKey?.currentState?.overlay?.context ?? context;
    final navigator =
        widget.navigatorKey?.currentState ?? Navigator.maybeOf(dialogContext);
    if (navigator == null) return;
    if (_blocked(navigator, journey.id)) {
      _retryWhenUnobstructed();
      return;
    }
    if (_existingVisit(journey, visit)) {
      _pending.remove(visit);
      visit.handled = true;
      _persistSuggestions();
      await _withdrawSuggestionNotification();
      return;
    }

    _showingSuggestion = true;
    try {
      await _withdrawSuggestionNotification();
      if (!mounted ||
          !dialogContext.mounted ||
          _journeyId != journey.id ||
          _blocked(navigator, journey.id)) {
        return;
      }
      final departed = visit.departedAt;
      final arrival = AppFormat.time(visit.arrivedAt);
      final answer = await showDialog<_DetectedStopAction>(
        context: dialogContext,
        builder: (context) => AlertDialog(
          title: Text(
            departed == null
                ? "You've been here since $arrival."
                : 'You stopped at $arrival.',
          ),
          content: const Text('Add this as a stop?'),
          actions: [
            TextButton(
              onPressed: () =>
                  Navigator.pop(context, _DetectedStopAction.ignore),
              child: const Text('Ignore'),
            ),
            TextButton(
              onPressed: () =>
                  Navigator.pop(context, _DetectedStopAction.later),
              child: const Text('Ask later'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, _DetectedStopAction.add),
              child: const Text('Add stop'),
            ),
          ],
        ),
      );
      if (!mounted || journey.id != _journeyId || !dialogContext.mounted) {
        return;
      }
      switch (answer) {
        case _DetectedStopAction.ignore:
          visit.handled = true;
          if (visit.departedAt != null) _pending.remove(visit);
        case _DetectedStopAction.add:
          final saved = await _confirmDetectedStop(
            dialogContext,
            journey,
            visit,
          );
          if (saved) {
            visit.handled = true;
            _pending.remove(visit);
          } else {
            _snooze(visit);
          }
        case _DetectedStopAction.later:
        case null:
          _snooze(visit);
      }
      _persistSuggestions();
    } finally {
      _showingSuggestion = false;
      if (mounted) {
        _suggestionTimer?.cancel();
        _suggestionTimer = Timer(
          const Duration(seconds: 1),
          _showNextSuggestion,
        );
      }
    }
  }

  void _snooze(StationaryVisit visit) {
    _notified.remove(visit);
    visit.remindAt = DateTime.now().add(const Duration(minutes: 10));
  }

  void _retryWhenUnobstructed() {
    if (_suggestionTimer?.isActive == true) return;
    _suggestionTimer = Timer(const Duration(seconds: 3), _showNextSuggestion);
  }

  Future<void> _queueSuggestionNotification(Future<void> Function() action) =>
      _notificationWork = _notificationWork.then((_) => action());

  Future<void> _withdrawSuggestionNotification() =>
      _queueSuggestionNotification(
        () => NotificationService.cancelScheduled(_deviceSuggestionKey),
      );

  bool _existingVisit(Journey journey, StationaryVisit visit) {
    for (final stop in journey.stops) {
      final latitude = stop.latitude;
      final longitude = stop.longitude;
      final arrivedAt = stop.arrivedAt;
      if (latitude == null || longitude == null || arrivedAt == null) continue;
      if (_distance(visit.anchor, latitude, longitude) > 40) continue;
      if (stop.isAtStop ||
          arrivedAt.difference(visit.arrivedAt).abs() <
              const Duration(minutes: 7)) {
        return true;
      }
    }
    return false;
  }

  Future<bool> _confirmDetectedStop(
    BuildContext dialogContext,
    Journey journey,
    StationaryVisit visit,
  ) async {
    final journeys = context.read<JourneyProvider>();
    final tracks = context.read<JourneyTrackProvider>();
    final places = context.read<LocationProvider>().locations;
    Location? suggested;
    var closest = double.infinity;
    for (final place in places) {
      final distance = _distance(visit.anchor, place.latitude, place.longitude);
      if (distance <= 55 && distance < closest) {
        closest = distance;
        suggested = place;
      }
    }
    final choice = await showDialog<({String name, String? placeId})>(
      context: dialogContext,
      builder: (_) => _NameDetectedStop(savedPlace: suggested),
    );
    if (!mounted || choice == null) return false;
    final current = journeys.activeJourney;
    if (current == null || current.id != journey.id || !current.isRunning) {
      return false;
    }
    if (_existingVisit(current, visit)) return true;
    final departedAt = visit.departedAt;
    final destinationArrival = current.arrivedDestination?.arrivedAt;
    final stillHere =
        departedAt == null &&
        (destinationArrival == null ||
            visit.arrivedAt.isAfter(destinationArrival)) &&
        identical(_detector.current, visit) &&
        !visit.departure.hasOutsideEvidence &&
        DateTime.now().difference(visit.lastInsideAt) <
            const Duration(seconds: 65) &&
        journeys.currentStopFor(current.id) == null &&
        !tracks.isPaused;
    String? afterStopId;
    final route = current.sortedStops;
    for (var index = 1; index < route.length - 1; index++) {
      final laterArrival = route[index].arrivedAt;
      if (laterArrival != null && laterArrival.isAfter(visit.arrivedAt)) {
        afterStopId = route[index - 1].id;
        break;
      }
    }
    final stop = await journeys.addStop(
      current.id,
      choice.name,
      afterStopId: afterStopId,
      latitude: visit.anchor.latitude,
      longitude: visit.anchor.longitude,
      locationId: choice.placeId,
      arrivedAt: visit.arrivedAt,
      departedAt: departedAt,
      atStop: stillHere,
      detectDeparture: true,
    );
    if (stop == null) return false;
    if (!mounted || journeys.activeJourney?.id != current.id) return true;
    final departureWhileSaving = visit.departedAt;
    if (departedAt == null && departureWhileSaving != null) {
      await journeys.markDeparted(
        current.id,
        stop.id,
        at: departureWhileSaving,
      );
    } else if (stillHere) {
      _parkingStopId = stop.id;
      _departure = DepartureEvidence(
        visit.anchor.latitude,
        visit.anchor.longitude,
      );
      await tracks.pauseForStop(
        journeyId: current.id,
        stopId: stop.id,
        watchDeparture: true,
      );
    } else if (departedAt == null && identical(_detector.current, visit)) {
      _departuresToSave[visit] = stop.id;
    }
    return true;
  }

  double _distance(Position fix, double lat, double lng) =>
      Geolocator.distanceBetween(fix.latitude, fix.longitude, lat, lng);

  Future<void> _maybePromptForgottenEnd() async {
    if (!mounted || PracticeMode.active) return;
    final journeys = context.read<JourneyProvider>();
    final journey = journeys.activeJourney;
    if (journey == null || journey.status != JourneyStatus.active) return;
    final key = 'journey_end_${journey.id}';
    final destination = journey.forgottenEndDestination;
    final arrived = destination?.arrivedAt;
    _deferredPrompt?.cancel();
    final visibleRoute = _forgottenEndRoute;
    if (visibleRoute != null &&
        visibleRoute.isActive &&
        _visibleForgottenEnd != (journey.id, arrived)) {
      visibleRoute.navigator?.removeRoute(visibleRoute);
    }
    if (destination == null || arrived == null) {
      await _queueEndNotification(
        () => NotificationService.cancelScheduled(key),
      );
      return;
    }
    final prompt = (journey.id, arrived);
    if (_prompted.contains(prompt)) return;
    if (_showingSuggestion) {
      _deferredPrompt?.cancel();
      _deferredPrompt = Timer(
        const Duration(seconds: 3),
        _maybePromptForgottenEnd,
      );
      return;
    }

    final due = arrived.add(_forgetAfter);
    final remaining = due.difference(DateTime.now());
    bool stillEligible() {
      final current = journeys.activeJourney;
      return current?.id == journey.id &&
          current?.forgottenEndDestination?.arrivedAt == arrived;
    }

    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused) {
      if (remaining > Duration.zero) {
        await _queueEndNotification(() async {
          if (!stillEligible()) return;
          await NotificationService.schedulePlan(
            key,
            due,
            'Did you forget to end your journey?',
            'You reached ${destination.name} at ${AppFormat.time(arrived)}. Tap to finish the journey.',
            'dailycompanion://journey/${journey.id}',
            journey: true,
          );
          if (!stillEligible()) await NotificationService.cancelScheduled(key);
        });
      }
      return;
    }
    // Keep the existing end / rename / not yet actions. No system
    // permission prompt is ever opened from a location callback.
    unawaited(
      _queueEndNotification(() => NotificationService.cancelScheduled(key)),
    );
    if (remaining > Duration.zero) {
      _deferredPrompt = Timer(remaining, _maybePromptForgottenEnd);
      return;
    }
    final navigator =
        widget.navigatorKey?.currentState ?? Navigator.maybeOf(context);
    if (navigator != null && _blocked(navigator, journey.id)) {
      _deferredPrompt?.cancel();
      _deferredPrompt = Timer(
        const Duration(seconds: 3),
        _maybePromptForgottenEnd,
      );
      return;
    }
    final dialogContext =
        widget.navigatorKey?.currentState?.overlay?.context ?? context;
    if (Navigator.maybeOf(dialogContext) == null) return;
    _prompted.add(prompt);
    _visibleForgottenEnd = prompt;

    final endAt = arrived;
    final action = await showDialog<_ForgottenEndAction>(
      context: dialogContext,
      builder: (dialogContext) {
        _forgottenEndRoute = ModalRoute.of(dialogContext);
        return AlertDialog(
          title: const Text('Did you forget to end this journey?'),
          content: Text(
            'You reached ${destination.name} at ${AppFormat.time(endAt)}. '
            'The journey is still running.',
          ),
          actions: [
            TextButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, _ForgottenEndAction.notYet),
              child: const Text('Not yet'),
            ),
            TextButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, _ForgottenEndAction.rename),
              child: const Text('Name my last stop'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, _ForgottenEndAction.end),
              child: const Text('End it'),
            ),
          ],
        );
      },
    );
    if (_visibleForgottenEnd == prompt) {
      _visibleForgottenEnd = null;
      _forgottenEndRoute = null;
    }
    if (action == null ||
        !mounted ||
        !dialogContext.mounted ||
        !stillEligible()) {
      return;
    }

    if (action == _ForgottenEndAction.notYet) return;
    if (action == _ForgottenEndAction.end) {
      await confirmJourneyEnd(dialogContext, journey, endAt);
      return;
    }

    final name = await _askForStopName(dialogContext, destination.name);
    if (name == null || !mounted || !stillEligible()) return;
    await journeys.updateStop(journey.id, destination.id, name: name);
    if (dialogContext.mounted) {
      await confirmJourneyEnd(dialogContext, journey, endAt);
    }
  }

  Future<void> _queueEndNotification(Future<void> Function() action) {
    return _endNotificationWork = _endNotificationWork.then((_) => action());
  }

  Future<String?> _askForStopName(
    BuildContext dialogContext,
    String fallback,
  ) async {
    final controller = TextEditingController(text: fallback);
    final result = await showDialog<String>(
      context: dialogContext,
      builder: (dialogContext) => AlertDialog(
        title: const Text('What was your last stop?'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Stop name'),
          onSubmitted: (value) => Navigator.pop(dialogContext, value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (result == null || result.isEmpty) return null;
    return result;
  }
}

enum _ForgottenEndAction { notYet, end, rename }

enum _DetectedStopAction { add, ignore, later }

class _NameDetectedStop extends StatefulWidget {
  const _NameDetectedStop({this.savedPlace});

  final Location? savedPlace;

  @override
  State<_NameDetectedStop> createState() => _NameDetectedStopState();
}

class _NameDetectedStopState extends State<_NameDetectedStop> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _saveName() {
    final value = _name.text.trim();
    Navigator.pop<({String name, String? placeId})>(context, (
      name: value.isEmpty ? 'Temporary stop' : value,
      placeId: null,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final place = widget.savedPlace;
    return AlertDialog(
      title: const Text('Save stop'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (place != null)
            OutlinedButton.icon(
              onPressed: () => Navigator.pop<({String name, String? placeId})>(
                context,
                (name: place.name, placeId: place.id),
              ),
              icon: const Icon(Icons.place_outlined),
              label: Text(place.name),
            ),
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Stop name'),
            onSubmitted: (_) => _saveName(),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Back'),
        ),
        FilledButton(
          onPressed: _saveName,
          child: Text(
            _name.text.trim().isEmpty
                ? 'Save temporary stop'
                : 'Save named stop',
          ),
        ),
      ],
    );
  }
}
