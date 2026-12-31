import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/commute.dart';
import '../models/index.dart';
import '../providers/journey_provider.dart';
import '../providers/journey_track_provider.dart';
import '../providers/location_provider.dart';
import '../tutorial/practice_mode.dart';
import 'commute_analysis.dart';
import 'notification_service.dart';
import 'planning_reminders.dart';

class CommuteProvider extends ChangeNotifier with WidgetsBindingObserver {
  CommuteProvider({
    required this.journeys,
    required this.locations,
    required this.tracks,
  });

  static const _channel = MethodChannel('com.tbrnsb.daily_companion/commutes');
  static const preferenceKey = 'commutes_v1';

  final JourneyProvider journeys;
  final LocationProvider locations;
  final JourneyTrackProvider tracks;

  final _routes = <CommuteRoute>[];
  final _selectedPlaces = <String>{};
  final _dismissed = <String, int>{};
  List<CommuteVisit> _visits = const [];
  // Retain the old Home only as an extra area to mask on shared tracks.
  String? _homeId;
  String? _widgetRouteId;
  String? _nativeConfiguration;
  bool _detect = false;
  bool _hideEndpoints = true;
  bool _ready = false;
  bool _disposed = false;
  bool _starting = false;
  bool _savingSuggestion = false;
  bool _switching = false;
  Future<void>? _backgroundWork;
  bool _forceRegistration = false;
  bool _nativeSuspended = false;
  bool _resync = false;
  Future<void>? _initializing;
  StreamSubscription<Position>? _positions;
  String? _activeId;
  String _backgroundStatus = 'off';

  DateTime? _offRouteAt;
  DateTime? _nearDestinationAt;
  Position? _stillAt;
  DateTime? _lastFixAt;
  bool _deviation = false;
  bool _deviationOffered = false;
  bool _arrived = false;
  bool _highAccuracy = false;
  Duration _sampledDwell = Duration.zero;

  List<CommuteRoute> get routes => List.unmodifiable(_routes);
  bool get ready => _ready;
  bool get detectForgotten => _detect;
  bool get hideSharedEndpoints => _hideEndpoints;
  Set<String> get selectedPlaces => Set.unmodifiable(_selectedPlaces);
  String get backgroundStatus => _backgroundStatus;
  bool get hasRunningJourney => journeys.activeJourney?.isRunning == true;

  Location? place(String id) =>
      locations.locations.where((p) => p.id == id).firstOrNull;
  CommuteRoute? routeById(String id) =>
      _routes.where((r) => r.id == id).firstOrNull;
  bool usable(CommuteRoute route) =>
      place(route.originId) != null && place(route.destinationId) != null;

  CommuteRoute? get widgetRoute {
    final selected = routeById(_widgetRouteId ?? '');
    if (selected != null && usable(selected)) return selected;
    return _routes.where(usable).firstOrNull;
  }

  List<ForgottenCommute> get forgotten => !_detect
      ? const []
      : findForgottenCommutes(
          visits: _visits.where(
            (visit) =>
                _selectedPlaces.contains(visit.placeId) &&
                place(visit.placeId) != null,
          ),
          routes: _routes.where(usable),
          places: {
            for (final place in locations.locations)
              if (_selectedPlaces.contains(place.id)) place.id: place,
          },
          journeys: journeys.journeys,
          now: clock.now(),
          dismissed: _dismissed.keys.toSet(),
        );

  List<PlanningReminder> get departureReminders => [
    for (final route in _routes)
      if (usable(route) &&
          route.departureAt != null &&
          (route.arrivalAt?.isAfter(clock.now()) ?? false))
        PlanningReminder(
          'commute-departure-${route.id}',
          route.departureAt!,
          'Suggested departure',
          'Arrive by ${DateFormat.jm().format(route.arrivalAt!)}',
          'dailycompanion://commutes/route/${Uri.encodeComponent(route.id)}',
          journey: true,
        ),
  ];

  Future<void> initialize() => _initializing ??= _load();

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    _readPreferences(prefs.getString(preferenceKey));
    if (_disposed) return;
    await journeys.initializeIfNeeded();
    if (locations.locations.isEmpty && !locations.isLoading) {
      await locations.initialize();
    }
    if (_disposed) return;
    _ready = true;
    WidgetsBinding.instance.addObserver(this);
    journeys.addListener(_sourcesChanged);
    locations.addListener(_sourcesChanged);
    _positions = tracks.positions.listen(_position);
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'eventsChanged') await refreshBackground();
    });
    _sourcesChanged();
  }

  void _readPreferences(String? raw) {
    _routes.clear();
    _visits = const [];
    _selectedPlaces.clear();
    _dismissed.clear();
    _homeId = null;
    _widgetRouteId = null;
    _detect = false;
    _hideEndpoints = true;
    if (raw != null) {
      try {
        final data = jsonDecode(raw);
        if (data is Map) {
          for (final route in data['routes'] as List? ?? const []) {
            final candidate = CommuteRoute.fromJson(route);
            if (candidate != null) _routes.add(candidate);
          }
          _selectedPlaces.addAll(
            (data['places'] as List? ?? const []).whereType<String>(),
          );
          final dismissed = data['dismissed'];
          if (dismissed is Map) {
            for (final entry in dismissed.entries) {
              final key = entry.key;
              final at = entry.value;
              if (key is String && at is int) _dismissed[key] = at;
            }
          }
          _homeId = data['homeId'] as String?;
          _widgetRouteId = data['widgetRouteId'] as String?;
          _detect = data['detect'] == true;
          _hideEndpoints = data['hideEndpoints'] != false;
        }
      } on FormatException {
        // An unreadable preference is never a reason to opt into location.
      } on TypeError {
        // Keep defaults for an invalid preference payload.
      }
    }
  }

  static String backupPreference(String raw) {
    try {
      final data = jsonDecode(raw);
      if (data is Map) {
        return jsonEncode(
          data
            ..remove('detect')
            ..remove('homeAlert')
            ..remove('places')
            ..remove('homeId')
            ..remove('dismissed'),
        );
      }
    } on FormatException {
      // A backup cannot opt in using malformed setting data.
    }
    return '{}';
  }

  Future<void> suspendForDataReplacement() async {
    await initialize();
    _nativeSuspended = true;
    await refreshBackground();
  }

  Future<void> reloadAfterDataChange({
    bool cleared = false,
    bool resetDetection = true,
  }) async {
    await initialize();
    final prefs = await SharedPreferences.getInstance();
    final raw = cleared ? null : prefs.getString(preferenceKey);
    _readPreferences(
      raw == null || !resetDetection ? raw : backupPreference(raw),
    );
    if (resetDetection) await clearVisits();
    if (cleared) await prefs.remove(preferenceKey);
    _nativeSuspended = false;
    await refreshBackground(retryRegistration: true);
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    if (_ready) {
      _channel.setMethodCallHandler(null);
      WidgetsBinding.instance.removeObserver(this);
      journeys.removeListener(_sourcesChanged);
      locations.removeListener(_sourcesChanged);
    }
    unawaited(_positions?.cancel());
    super.dispose();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _sourcesChanged() {
    final active = journeys.activeJourney;
    final id = active?.isRunning == true ? active?.id : null;
    if (id != _activeId ||
        active?.commute?.mode != CommuteRecordingMode.usual) {
      _activeId = id;
      _offRouteAt = null;
      _nearDestinationAt = null;
      _stillAt = null;
      _lastFixAt = null;
      _deviation = false;
      _deviationOffered = false;
      _arrived = false;
      _sampledDwell = Duration.zero;
      _setPrecision(false);
    }
    if (!locations.isLoading && !journeys.isLoading) {
      unawaited(refreshBackground());
    }
    _notify();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(refreshBackground(retryRegistration: true));
    }
  }

  Future<void> _store() async {
    final prefs = await SharedPreferences.getInstance();
    final cutoff = clock
        .now()
        .subtract(commuteVisitRetention)
        .millisecondsSinceEpoch;
    _dismissed.removeWhere((_, at) => at < cutoff);
    await prefs.setString(
      preferenceKey,
      jsonEncode({
        'routes': _routes.map((route) => route.toJson()).toList(),
        'places': _selectedPlaces.toList(),
        'dismissed': _dismissed,
        'homeId': _homeId,
        'widgetRouteId': _widgetRouteId,
        'detect': _detect,
        'hideEndpoints': _hideEndpoints,
      }),
    );
    _notify();
  }

  Future<CommuteRoute> addRoute({
    required Location origin,
    required Location destination,
    required CommuteMethod method,
    String variant = '',
  }) async {
    if (origin.id == destination.id ||
        place(origin.id) == null ||
        place(destination.id) == null) {
      throw StateError('Choose two different saved places.');
    }
    final cleanVariant = variant.trim();
    final existing = _routes
        .where(
          (route) =>
              route.originId == origin.id &&
              route.destinationId == destination.id &&
              route.method == method &&
              route.variant.toLowerCase() == cleanVariant.toLowerCase(),
        )
        .firstOrNull;
    if (existing != null) return existing;
    final route = CommuteRoute(
      originId: origin.id,
      destinationId: destination.id,
      originName: origin.name,
      destinationName: destination.name,
      method: method,
      variant: cleanVariant,
    );
    _routes.add(route);
    await _store();
    await refreshBackground();
    return route;
  }

  Future<void> removeRoute(String id) async {
    _routes.removeWhere((route) => route.id == id);
    if (_widgetRouteId == id) _widgetRouteId = null;
    await _store();
    await refreshBackground();
  }

  Future<void> setWidgetRoute(String id) async {
    if (routeById(id) == null) return;
    _widgetRouteId = id;
    await _store();
  }

  Future<void> setHideSharedEndpoints(bool value) async {
    _hideEndpoints = value;
    await _store();
  }

  Future<void> setDetectForgotten(bool value) async {
    _detect = value;
    if (!value) _visits = const [];
    await refreshBackground();
    await _store();
  }

  Future<void> setPlaceDetection(String id, bool enabled) async {
    if (enabled && place(id) != null) {
      _selectedPlaces.add(id);
    } else {
      _selectedPlaces.remove(id);
      _visits = _visits.where((visit) => visit.placeId != id).toList();
    }
    await refreshBackground();
    await _store();
  }

  Future<void> clearVisits() async {
    try {
      await _channel.invokeMethod<void>('clearVisits');
    } on MissingPluginException {
      // No native store on other platforms.
    } on PlatformException {
      _nativeConfiguration = null;
    }
    _visits = const [];
    _dismissed.clear();
    await _store();
  }

  Future<void> enableBackgroundPermission() async {
    try {
      // Only reached from Allow background location. Foreground consent
      // remains centralised, then Android settings handles the all-time grant.
      await locations.requestPermission();
      await refreshBackground(retryRegistration: true);
      if (_backgroundStatus == 'permission') await Geolocator.openAppSettings();
    } on PlatformException {
      // The preference stays enabled for a future grant.
    } on MissingPluginException {
      // Background detection is Android-only.
    }
  }

  Future<void> refreshBackground({bool retryRegistration = false}) {
    if (!_ready ||
        _disposed ||
        PracticeMode.active ||
        locations.isLoading ||
        journeys.isLoading) {
      return Future.value();
    }
    _forceRegistration |= retryRegistration;
    _resync = true;
    return _backgroundWork ??= _syncBackground().whenComplete(() {
      _backgroundWork = null;
    });
  }

  Future<void> _syncBackground() async {
    try {
      while (_resync && !_disposed) {
        _resync = false;
        final force = _forceRegistration;
        _forceRegistration = false;
        final recordedPlaces = _detect && !_nativeSuspended
            ? _selectedPlaces
            : const <String>{};
        final places = [
          for (final saved in locations.locations)
            if (recordedPlaces.contains(saved.id))
              {
                'id': saved.id,
                'lat': saved.latitude,
                'lng': saved.longitude,
                'radius': math.max(120.0, saved.radiusMeters),
                'events': true,
              },
        ];
        final settings = jsonEncode({
          'places': places,
          'active': hasRunningJourney,
        });
        var changed = false;
        if (force || settings != _nativeConfiguration) {
          final status =
              await _channel.invokeMethod<String>('configure', settings) ??
              'off';
          changed = status != _backgroundStatus;
          _backgroundStatus = status;
          _nativeConfiguration = settings;
        }
        if (_detect && !_nativeSuspended) {
          final raw = await _channel.invokeMethod<String>('visits');
          final events = jsonDecode(raw ?? '[]');
          if (events is List) {
            final parsed = events
                .map(CommuteVisit.fromJson)
                .whereType<CommuteVisit>()
                .toList();
            changed = changed || !_sameVisits(parsed, _visits);
            _visits = parsed;
          }
        }
        if (changed) _notify();
      }
    } on MissingPluginException {
      _backgroundStatus = 'unsupported';
      _notify();
    } on PlatformException {
      _backgroundStatus = 'unavailable';
      _notify();
    } on FormatException {
      _visits = const [];
    }
  }

  bool _sameVisits(List<CommuteVisit> a, List<CommuteVisit> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].placeId != b[i].placeId ||
          a[i].at != b[i].at ||
          a[i].entered != b[i].entered) {
        return false;
      }
    }
    return true;
  }

  List<Journey> historyFor(String id) =>
      journeys.journeys
          .where(
            (journey) => journey.completed && journey.commute?.routeId == id,
          )
          .toList()
        ..sort((a, b) => b.startTime.compareTo(a.startTime));

  JourneyTrack? referenceFor(String id) {
    for (final entry in measuredCommuteHistory(journeys.journeys, id)) {
      if (entry.commute?.mode != CommuteRecordingMode.full) continue;
      final track = tracks.trackFor(entry.id);
      if (track != null && !track.isEmpty) return track;
    }
    return null;
  }

  CommutePrediction? predictionFor(
    String routeId,
    DateTime departure, {
    String? excluding,
  }) => predictCommute(
    journeys.journeys,
    routeId,
    departure,
    excluding: excluding,
  );

  Future<bool> setDesiredArrival(String routeId, DateTime? arrival) async {
    final index = _routes.indexWhere((route) => route.id == routeId);
    if (index < 0) return false;
    DateTime? departure;
    if (arrival != null) {
      departure = suggestCommuteDeparture(journeys.journeys, routeId, arrival);
      if (departure == null || !departure.isAfter(clock.now())) return false;
    }
    _routes[index] = _routes[index].withReminder(arrival, departure);
    await _store();
    return true;
  }

  Future<Journey?> start(
    String routeId, {
    CommuteRecordingMode mode = CommuteRecordingMode.full,
  }) async {
    if (_starting ||
        PracticeMode.active ||
        (mode != CommuteRecordingMode.full &&
            mode != CommuteRecordingMode.usual)) {
      return null;
    }
    _starting = true;
    try {
      await initialize();
      final route = routeById(routeId);
      if (hasRunningJourney ||
          route == null ||
          !usable(route) ||
          journeys.isLoading) {
        return null;
      }
      final reference = mode == CommuteRecordingMode.usual
          ? referenceFor(routeId)
          : null;
      if (mode == CommuteRecordingMode.usual && reference == null) return null;
      final record = _journeyFor(
        route,
        start: clock.now(),
        commute: CommuteJourney(
          routeId: routeId,
          mode: mode,
          referenceJourneyId: reference?.journeyId,
        ),
      );
      await journeys.addJourney(record);
      final saved = journeys.getJourneyById(record.id);
      if (saved != null && route.arrivalAt != null) {
        await setDesiredArrival(routeId, null);
      }
      return saved;
    } finally {
      _starting = false;
    }
  }

  Journey _journeyFor(
    CommuteRoute route, {
    required DateTime start,
    required CommuteJourney commute,
    DateTime? end,
    String? id,
  }) {
    final origin = place(route.originId);
    final destination = place(route.destinationId);
    final record = Journey(
      id: id,
      origin: origin?.name ?? route.originName,
      destination: destination?.name ?? route.destinationName,
      startTime: start,
      endTime: end,
      completed: end != null,
      commute: commute,
    );
    return record.copyWith(
      stops: [
        for (final stop in record.stops)
          if (stop.role == JourneyStopRole.origin)
            stop.copyWith(
              latitude: origin?.latitude,
              longitude: origin?.longitude,
            )
          else
            stop.copyWith(
              latitude: destination?.latitude,
              longitude: destination?.longitude,
            ),
      ],
    );
  }

  Future<Journey?> saveForgotten(
    ForgottenCommute suggestion, {
    String? routeId,
    DateTime? leftAt,
    DateTime? arrivedAt,
  }) async {
    if (_savingSuggestion ||
        !forgotten.any((row) => row.key == suggestion.key)) {
      return null;
    }
    final from = leftAt ?? suggestion.leftAt;
    final to = arrivedAt ?? suggestion.arrivedAt;
    final route = suggestion.routes
        .where((row) => row.id == (routeId ?? suggestion.routes.first.id))
        .firstOrNull;
    if (route == null ||
        !usable(route) ||
        !to.isAfter(from) ||
        to.isAfter(clock.now())) {
      return null;
    }
    _savingSuggestion = true;
    try {
      final record = _journeyFor(
        route,
        id: suggestion.journeyId,
        start: from,
        end: to,
        commute: CommuteJourney(
          routeId: route.id,
          mode: CommuteRecordingMode.estimated,
        ),
      );
      await journeys.addJourney(record);
      final saved = journeys.getJourneyById(record.id);
      if (saved != null) await dismissForgotten(suggestion);
      return saved;
    } finally {
      _savingSuggestion = false;
    }
  }

  Future<void> dismissForgotten(ForgottenCommute suggestion) async {
    _dismissed[suggestion.key] = suggestion.arrivedAt.millisecondsSinceEpoch;
    await _store();
    try {
      await _channel.invokeMethod<void>('ackSuggestion');
    } on MissingPluginException {
      // No system notification outside Android.
    } on PlatformException {
      // The saved dismissal remains authoritative on the next refresh.
    }
  }

  JourneyTrack? referenceTrack(Journey journey) {
    final id = journey.commute?.referenceJourneyId;
    return id == null ? null : tracks.trackFor(id);
  }

  bool hasDeviation(Journey journey) => _activeId == journey.id && _deviation;
  bool arrived(Journey journey) => _activeId == journey.id && _arrived;
  Duration sampledDwell(Journey journey) =>
      _activeId == journey.id ? _sampledDwell : Duration.zero;

  Future<void> switchToFull(Journey journey) async {
    if (_switching) return;
    final running = journeys.getJourneyById(journey.id);
    final commute = running?.commute;
    if (running == null ||
        !running.isRunning ||
        commute?.mode != CommuteRecordingMode.usual) {
      return;
    }
    _switching = true;
    try {
      await journeys.updateJourney(
        running.copyWith(
          commute: CommuteJourney(
            routeId: commute!.routeId,
            mode: CommuteRecordingMode.switched,
            referenceJourneyId: commute.referenceJourneyId,
          ),
        ),
      );
    } finally {
      _switching = false;
    }
  }

  void _setPrecision(bool high) {
    if (_highAccuracy == high) return;
    _highAccuracy = high;
    unawaited(tracks.setCommuteHighAccuracy(high));
  }

  void _position(Position fix) {
    final journey = journeys.activeJourney;
    if (journey == null ||
        !journey.isRunning ||
        journey.commute?.mode != CommuteRecordingMode.usual ||
        tracks.trackingJourneyId != journey.id ||
        !fix.accuracy.isFinite ||
        fix.accuracy <= 0 ||
        fix.accuracy > 120 ||
        (_lastFixAt != null && !fix.timestamp.isAfter(_lastFixAt!))) {
      return;
    }
    final wasDeviating = _deviation;
    final wasArrived = _arrived;
    final previousDwell = _sampledDwell.inMinutes;
    final lastFix = _lastFixAt;
    if (lastFix != null &&
        fix.timestamp.difference(lastFix) > const Duration(minutes: 5)) {
      _offRouteAt = null;
      _nearDestinationAt = null;
      _stillAt = null;
    }
    _lastFixAt = fix.timestamp;
    final route = routeById(journey.commute!.routeId);
    final destination = route == null ? null : place(route.destinationId);
    final distance = destination?.calculateDistance(
      fix.latitude,
      fix.longitude,
    );
    final near = distance != null && distance <= 600 + fix.accuracy;
    if (distance != null &&
        destination != null &&
        distance + fix.accuracy <= math.max(100, destination.radiusMeters)) {
      _nearDestinationAt ??= fix.timestamp;
      if (fix.timestamp.difference(_nearDestinationAt!) >=
          const Duration(seconds: 15)) {
        _arrived = true;
      }
    } else {
      _nearDestinationAt = null;
    }

    final reference = referenceTrack(journey);
    if (reference != null) {
      final offRoute =
          distanceFromCommutePath(
            fix.latitude,
            fix.longitude,
            reference.simplifiedSegments(limit: 500),
          ) >
          150 + fix.accuracy;
      if (offRoute && !_arrived) {
        _offRouteAt ??= fix.timestamp;
        _deviation =
            fix.timestamp.difference(_offRouteAt!) >=
            const Duration(seconds: 20);
      } else {
        _offRouteAt = null;
        _deviation = false;
      }
    }
    _setPrecision(near || _offRouteAt != null);

    if (!near && fix.speed >= 0 && fix.speed <= 1.1) {
      final last = _stillAt;
      if (last == null ||
          Geolocator.distanceBetween(
                last.latitude,
                last.longitude,
                fix.latitude,
                fix.longitude,
              ) >
              math.max(60, last.accuracy + fix.accuracy)) {
        _stillAt = fix;
        _sampledDwell = Duration.zero;
      } else {
        final dwell = fix.timestamp.difference(last.timestamp);
        _sampledDwell = dwell >= const Duration(minutes: 4)
            ? dwell
            : Duration.zero;
      }
    } else {
      _stillAt = null;
      _sampledDwell = Duration.zero;
    }
    if (_deviation && !_deviationOffered) {
      _deviationOffered = true;
      unawaited(
        NotificationService.showTripReminder(
          title: 'You may be off your usual route',
          body: 'Open the journey to switch to full recording.',
          payload: 'dailycompanion://journey/${journey.id}',
        ),
      );
    }
    if (_deviation != wasDeviating ||
        _arrived != wasArrived ||
        _sampledDwell.inMinutes != previousDwell) {
      _notify();
    }
  }

  List<List<TrackPoint>> sharingSegments(Journey journey, JourneyTrack track) {
    if (!_hideEndpoints) return track.segments();
    final places = [
      for (final stop in journey.stops)
        if (stop.role != JourneyStopRole.waypoint &&
            stop.latitude != null &&
            stop.longitude != null)
          Location(
            name: stop.name,
            latitude: stop.latitude!,
            longitude: stop.longitude!,
            description: '',
          ),
    ];
    final home = _homeId == null ? null : place(_homeId!);
    if (home != null) places.add(home);
    // An edited or deleted endpoint must not make a private export disclose
    // the first or last recorded location.
    for (final point in [track.points.firstOrNull, track.points.lastOrNull]) {
      if (point != null) {
        places.add(
          Location(
            name: '',
            latitude: point.latitude,
            longitude: point.longitude,
            description: '',
          ),
        );
      }
    }
    return hideCommuteEndpoints(track.segments(), places);
  }
}
