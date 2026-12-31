import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:geolocator/geolocator.dart';

/// Why a position is or is not available.
///
/// The provider used to keep a single `_error` string, and the UI rendered one
/// generic "Location unavailable on this device" for all of it. That hides the
/// only thing the user can act on: a denied permission needs a different action
/// from a phone whose GPS is switched off.
enum LocationStatus {
  /// Never asked, or not asked again this session.
  unknown,

  /// A read is in flight.
  locating,

  /// A fix is held.
  ready,

  /// The OS-level location toggle is off. Only Settings can fix this.
  serviceDisabled,

  /// The user said no. Asking again in-app is allowed once.
  permissionDenied,

  /// The user said no, and chose "don't ask again". Only Settings can fix it.
  permissionDeniedForever,

  /// Permission is fine and GPS is on, but no fix arrived (indoors, cold GPS).
  noFix,
}

class LocationProvider extends ChangeNotifier {
  final StorageService _storageService = StorageService();

  List<Location> _locations = [];
  Position? _currentPosition;
  bool _isLoading = false;
  String? _error;
  LocationStatus _status = LocationStatus.unknown;
  String? _currentLocationId; // ID of location user is currently in

  /// Whether the up-front explanation has been shown on this screen's action.
  ///
  /// One provider lives for one app session, so a plain field is the session
  /// scope the primer is meant to have: "Not now" is remembered until the app
  /// restarts, and a fresh launch explains itself again.
  bool _locationPrimerShown = false;

  bool get locationPrimerShown => _locationPrimerShown;

  /// Marks the primer shown BEFORE the dialog opens, so a second tap while it
  /// is up cannot stack a second copy.
  void markLocationPrimerShown() => _locationPrimerShown = true;

  /// The live follow started by [startWatchingPosition], and the one thing
  /// that decides whether a second start is a bug or a no-op.
  StreamSubscription<Position>? _positionSub;

  /// Whether the caller still wants a running watch.
  ///
  /// `startWatchingPosition` yields on the way to subscribing (the permission
  /// read in production), and `_positionSub` stays null the whole time — so
  /// `stopWatchingPosition` during that window used to find nothing to cancel,
  /// and then the pending start went ahead and subscribed with no owner: a
  /// GPS listening for the rest of the session while the UI claims refreshes
  /// only run while the screen is open. The intent flag is checked after the
  /// yield, so a stop that happened during it ends the start, not just the
  /// subscription that does not exist yet.
  bool _wantWatch = false;

  /// How far the user has to move before a streamed fix is accepted.
  ///
  /// THE SAME NUMBER as the OS-side `distanceFilter`, checked here as well and
  /// on purpose: that filter is a hint the platform may honour or drop, while
  /// the rule the screen actually makes — distances do not re-measure until
  /// you have moved 50 m — is this code's to keep. It is what stops a bus
  /// journey from redrawing every row twice a second.
  static const double moveMetersToUpdate = 50;

  /// A fix older than this is no longer presented as current.
  ///
  /// Five minutes, not "any age": a fix from a minute ago is still the right
  /// answer to "where am I", and calling it stale would make the label noise.
  /// Past this, the honest thing is to say the number is old and offer the
  /// refresh, because the distance under it may be measuring a position the
  /// user has left.
  static const Duration staleFixAge = Duration(minutes: 5);

  /// Below this accuracy a distance is written as approximate.
  ///
  /// A hundred metres is the point where "49.3 km" starts implying a precision
  /// the fix cannot support: on a 150 m fix the tenth of a kilometre is
  /// rounding noise dressed up as information.
  static const double poorAccuracyMeters = 100;

  /// Replaces the GPS with a stream the test supplies.
  ///
  /// The seam the movement tests need: a unit test cannot stand on a street
  /// corner, and mocking the geolocator platform channel would prove nothing
  /// about the filter this provider is meant to apply. Set it and
  /// [startWatchingPosition] follows that stream instead of the device's —
  /// including skipping the permission read, which no test machine can answer.
  /// Never set by the app.
  @visibleForTesting
  Stream<Position> Function()? debugPositionStreamOverride;

  /// Test gate standing in for the await between starting a watch and
  /// subscribing (in production, the permission read), so that window —
  /// where a stop must still prevent the start — can be reached from a
  /// test. The stream seam cannot reproduce it: an overridden stream skips
  /// the yield entirely. Never set by the app.
  @visibleForTesting
  Future<void>? debugWatchStartBarrier;

  /// Stands in for the phone's answer about its location state, so the
  /// screens that branch their copy and their Settings route on
  /// [status] can be driven through answers no test machine can produce
  /// (a device-side service toggle, a permission denied forever).
  /// Never set by the app.
  @visibleForTesting
  void debugSetStatus(LocationStatus status) {
    _status = status;
    notifyListeners();
  }

  /// Only the live places. Archived rows stay in [_locations] so a transaction
  /// at one can still resolve its name, but they are hidden from every list,
  /// map, arrival check and place picker.
  List<Location> get locations =>
      _locations.where((location) => !location.isArchived).toList();

  /// The archived places, newest archive first.
  List<Location> get archivedLocations {
    final archived = _locations
        .where((location) => location.isArchived)
        .toList();
    archived.sort((a, b) {
      final aAt = a.archivedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bAt = b.archivedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bAt.compareTo(aAt);
    });
    return archived;
  }

  // Get places linked to a journey
  List<Location> getLocationsForJourney(String journeyId) {
    return locations.where((l) => l.journeyId == journeyId).toList();
  }

  /// Find saved checkpoints whose radius contains the given coordinates.
  List<Location> checkpointsAt(double latitude, double longitude) {
    return locations
        .where((l) => l.isWithinGeofence(latitude, longitude))
        .toList();
  }

  /// Find a place by id, ARCHIVED INCLUDED.
  ///
  /// Deliberately searches every row: an old transaction at a place the user
  /// later archived must still name it. The list getter is what hides archived
  /// places; resolution by id is not.
  Location? getLocationById(String id) {
    for (final l in _locations) {
      if (l.id == id) return l;
    }
    return null;
  }

  Position? get currentPosition => _currentPosition;
  bool get isLoading => _isLoading;
  String? get error => _error;
  String? get currentLocationId => _currentLocationId;

  /// Why a position is or is not available. The UI keys its message and its
  /// recovery action off this rather than off [error].
  LocationStatus get status => _status;

  /// When the fix on screen was taken, or null when there is no fix.
  ///
  /// The fix's own timestamp, so a cached fix from an hour ago reads as an
  /// hour old rather than as the moment the app happened to pick it up. Every
  /// age and staleness label on screen is computed from this.
  DateTime? get fixAt => _currentPosition?.timestamp;

  /// Whether [fixAt] is too old to present as current. See [staleFixAge].
  ///
  /// Reads the app clock, not the wall clock directly: in production the
  /// answer is the same, and under a test the fake async zone moves the app
  /// clock with `tester.pump`, so a standing user's fix can age to stale in
  /// the same way real minutes do.
  bool get isFixStale {
    final at = fixAt;
    if (at == null) return false;
    return clock.now().difference(at) > staleFixAge;
  }

  /// Whether [startWatchingPosition] currently holds a subscription.
  bool get isWatchingPosition => _positionSub != null;

  /// True when the only fix is in system Settings, so the app must not offer a
  /// retry that cannot work.
  bool get needsSystemSettings =>
      _status == LocationStatus.permissionDeniedForever ||
      _status == LocationStatus.serviceDisabled;

  String? getGeofenceAlertForJourney(Journey? activeJourney) {
    if (activeJourney == null || !activeJourney.isRunning) return null;
    final targetName = activeJourney.destination.trim();
    if (targetName.isEmpty) return null;

    final targetLocation = locations.firstWhere(
      (location) =>
          location.name.trim().toLowerCase() == targetName.toLowerCase(),
      orElse: () =>
          Location(name: '', latitude: 0, longitude: 0, description: ''),
    );

    if (targetLocation.name.isEmpty) {
      // No jargon: the reader does not know the word "geofence", and the
      // sentence should ask for the one thing that fixes it.
      return 'Add a place named ${activeJourney.destination} to get an '
          'arrival reminder.';
    }

    if (_currentPosition == null) {
      return '${targetLocation.name} is set to remind you on arrival, but '
          'location is off right now.';
    }

    final distance = targetLocation.calculateDistance(
      _currentPosition!.latitude,
      _currentPosition!.longitude,
    );

    if (distance <= targetLocation.radiusMeters) {
      return 'You are at ${targetLocation.name}. Final travel checklist '
          'check is due.';
    }

    if (distance <= targetLocation.radiusMeters * 2.5) {
      return 'Approaching ${targetLocation.name}. Check your route and '
          'essentials before arrival.';
    }

    return null;
  }

  // Initialize - load all locations
  ///
  /// LOADS ONLY. It does not ask for location permission, and that is the whole
  /// point of this method existing separately from [updateCurrentPosition].
  ///
  /// It used to call that too, which meant the app asked for the device's
  /// location within a second of opening, before the user had done anything at
  /// all. A permission prompt before the first tap reads as the app wanting
  /// something from you rather than serving you, and for an app that stores
  /// everything locally it is the first thing that makes someone suspicious.
  ///
  /// The saved places are what this screen needs to render, and they are in
  /// storage. Position is a separate question, asked only when the user does
  /// something that needs it: adding a place from where they are standing, or
  /// asking for the geofence check.
  Future<void> initialize() async {
    await loadLocations();
  }

  /// The fix the Places screen takes when it opens, and the one it takes on
  /// pull-to-refresh and on returning to the foreground.
  ///
  /// IT NEVER PROMPTS, and that is the whole reason it exists separately from
  /// [updateCurrentPosition]. Opening a screen is not a question, so a
  /// permission dialog arriving because somebody navigated to Places is the
  /// app asking for something before it has said anything. The sequence is
  /// instead:
  ///
  /// 1. read the permission that is already there — checking never asks;
  /// 2. take [Geolocator.getLastKnownPosition] for an immediate fix, so the
  ///    distances have a number to show instead of a spinner;
  /// 3. only then, because the permission is GRANTED, ask for a live fix.
  ///
  /// A phone that has said no is left alone: the status is set, the screen
  /// shows "Enable location", and the prompt — if there can still be one —
  /// happens on that tap.
  Future<void> fastRefresh() async {
    if (kIsWeb) {
      _currentPosition = null;
      _currentLocationId = null;
      _status = LocationStatus.serviceDisabled;
      notifyListeners();
      return;
    }

    try {
      final permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        _setPermissionStatus(permission);
        return;
      }

      final cached = await Geolocator.getLastKnownPosition();
      if (cached != null) {
        _applyFix(cached);
        notifyListeners();
      }

      // The permission is granted, so this cannot ask for it.
      await updateCurrentPosition();
    } catch (e) {
      // A phone that will not answer — no GPS hardware, a broken plugin, a
      // machine with nothing to ask — must leave the screen drawing what it
      // has rather than throwing on the way in. The status stays as it is and
      // the screen's own message and action carry it from there.
    }
  }

  // Load all locations from database
  Future<void> loadLocations() async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      _locations = await _storageService.getAllLocations();
    } catch (e) {
      _error = 'Failed to load locations: $e';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // Get current GPS position
  ///
  /// The one place in the app that ASKS for location permission, and that is
  /// deliberate: both callers are a person tapping something that means "where
  /// am I" — "Use current location" while adding a place, or the locate button on
  /// the Places tab. A prompt that answers the question you just asked is
  /// reasonable. A prompt that arrives because the app opened is not.
  Future<void> updateCurrentPosition() async {
    if (kIsWeb) {
      _currentPosition = null;
      _currentLocationId = null;
      _status = LocationStatus.serviceDisabled;
      notifyListeners();
      return;
    }

    _status = LocationStatus.locating;
    _error = null;
    notifyListeners();

    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        _error = 'Location services are turned off on this phone.';
        _status = LocationStatus.serviceDisabled;
        notifyListeners();
        return;
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.deniedForever ||
          permission == LocationPermission.denied) {
        _setPermissionStatus(permission);
        return;
      }

      // A high-accuracy read can take a while on a cold GPS indoors, so give
      // it a bounded wait and report a distinct "no fix" rather than an opaque
      // failure. `high` accuracy is wanted for geofence arrival checks.
      _applyFix(
        await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.high,
          timeLimit: const Duration(seconds: 20),
        ),
      );
      notifyListeners();
    } on TimeoutException {
      // No fix in time. This is a real, common case and deserves its own
      // message: moving near a window usually resolves it.
      _error = 'Could not get a GPS fix in time. Try again somewhere clearer.';
      _status = LocationStatus.noFix;
      notifyListeners();
    } catch (e) {
      _error = 'Failed to get location: $e';
      _status = LocationStatus.noFix;
      notifyListeners();
    }
  }

  /// Asks for location permission from a user action.
  ///
  /// The ONE prompt in the app, kept here so `location_permission_test` can
  /// still assert there is exactly one. Callers that need a fix for a feature
  /// (recording a journey's path) call this first and only start when it
  /// returns true.
  Future<bool> requestPermission() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return false;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      return permission == LocationPermission.whileInUse ||
          permission == LocationPermission.always;
    } catch (_) {
      return false;
    }
  }

  /// Records a permission answer without asking anything.
  ///
  /// Shared by [fastRefresh], which must never prompt, and
  /// [updateCurrentPosition], which reports after it has. Both write the same
  /// two strings so the screen says one thing about a denial whichever route
  /// found it.
  void _setPermissionStatus(LocationPermission permission) {
    if (permission == LocationPermission.deniedForever) {
      _error =
          'Location permission was permanently denied. Enable it in '
          'Settings, then Apps, then TBRN Carry, then Permissions.';
      _status = LocationStatus.permissionDeniedForever;
    } else {
      _error = 'Location permission was denied.';
      _status = LocationStatus.permissionDenied;
    }
    notifyListeners();
  }

  /// Puts a fix in and everything that follows from having one: the status
  /// and which saved place the user is standing inside.
  ///
  /// One place, because those used to be written out together in a single
  /// method and now have three call sites — a live fix, a cached one, and a
  /// streamed one — and a fix that updates the position but leaves the state
  /// around it behind is a screen that says one thing about another fix.
  void _applyFix(Position position) {
    _currentPosition = position;
    _status = LocationStatus.ready;
    _error = null;
    _updateCurrentLocation();
  }

  // Check if user is within any geofenced area
  void _updateCurrentLocation() {
    if (_currentPosition == null) return;

    _currentLocationId = null;
    for (var location in locations) {
      if (location.isWithinGeofence(
        _currentPosition!.latitude,
        _currentPosition!.longitude,
      )) {
        _currentLocationId = location.id;
        break;
      }
    }
  }

  /// Applies a saved place’s radius and mute setting to an active destination.
  /// Reading a GPS fix in Places never publishes an arrival.
  static ArrivalDecision shouldAnnounceArrival({
    required Location location,
    required double latitude,
    required double longitude,
    required bool alreadyAnnounced,
  }) {
    if (!location.notificationsEnabled) {
      return const ArrivalDecision(inside: false, announce: false);
    }

    // The place's own notify distance, NOT a fixed city-block radius. The
    // field the user edits sat unused while alerts fired at 1 km, which is why
    // changing it appeared to do nothing.
    final inside = location.isWithinGeofence(latitude, longitude);

    // Re-arm only on leaving, so approaching again announces again. Clearing on
    // arrival alone would silence every place the user visits twice.
    return ArrivalDecision(
      inside: inside,
      announce: inside && !alreadyAnnounced,
    );
  }

  /// Silences the arrival notification for one place.
  Future<void> setNotificationsEnabled(
    String locationId, {
    required bool enabled,
  }) async {
    final location = _locations.firstWhere(
      (l) => l.id == locationId,
      orElse: () =>
          Location(name: '', latitude: 0, longitude: 0, description: ''),
    );
    if (location.name.isEmpty || location.notificationsEnabled == enabled) {
      return;
    }
    await updateLocation(location.copyWith(notificationsEnabled: enabled));
  }

  /// Puts a fix in by hand.
  ///
  /// For tests that need "the user is standing here" without mocking the whole
  /// geolocator platform channel: distance formatting and refresh behaviour are
  /// what is under test, not the GPS.
  @visibleForTesting
  void debugSetCurrentPosition(Position? position) {
    // The age and staleness labels read `fixAt`, which is the position's OWN
    // timestamp — so a fixture dated two days back reads as two days old here,
    // and the staleness rule is testable rather than always "just now".
    _currentPosition = position;
    notifyListeners();
  }

  /// Report this write independently of any concurrent GPS errors.
  Future<bool> addLocation(Location location) async {
    try {
      await _storageService.addLocation(location);
      _locations.add(location);
      notifyListeners();
      return true;
    } catch (e) {
      _error = 'Failed to add location: $e';
      notifyListeners();
      return false;
    }
  }

  // Update location bookmark
  Future<bool> updateLocation(Location location) async {
    try {
      await _storageService.updateLocation(location);
      final index = _locations.indexWhere((l) => l.id == location.id);
      if (index != -1) {
        _locations[index] = location;
        notifyListeners();
      }
      return true;
    } catch (e) {
      _error = 'Failed to update location: $e';
      notifyListeners();
      return false;
    }
  }

  // Delete location bookmark
  Future<void> deleteLocation(String id) async {
    try {
      await _storageService.deleteLocation(id);
      _locations.removeWhere((l) => l.id == id);
      notifyListeners();
    } catch (e) {
      _error = 'Failed to delete location: $e';
      notifyListeners();
    }
  }

  /// Hides [id] from every live place surface without deleting it.
  ///
  /// Not a delete: the row stays on disk and on the Archived screen, where it
  /// can be restored in one tap. Removed from [_locations] only by the getter,
  /// so [getLocationById] can still name it for an old transaction.
  Future<bool> archiveLocation(String id) async {
    final index = _locations.indexWhere((l) => l.id == id);
    if (index == -1 || _locations[index].isArchived) return false;

    try {
      final archived = _locations[index].copyWith(archivedAt: DateTime.now());
      await _storageService.updateLocation(archived);
      _locations[index] = archived;
      notifyListeners();
      return true;
    } catch (e) {
      _error = 'Failed to archive place: $e';
      notifyListeners();
      return false;
    }
  }

  /// Puts [id] back into the live Places list.
  Future<bool> unarchiveLocation(String id) async {
    final index = _locations.indexWhere((l) => l.id == id);
    if (index == -1 || !_locations[index].isArchived) return false;

    try {
      final live = _locations[index].copyWith(clearArchivedAt: true);
      await _storageService.updateLocation(live);
      _locations[index] = live;
      notifyListeners();
      return true;
    } catch (e) {
      _error = 'Failed to restore place: $e';
      notifyListeners();
      return false;
    }
  }

  // Log arrival at a location
  Future<void> logArrival(String locationId) async {
    try {
      // Check if already logged at this location
      final activeLog = await _storageService.getActiveLocationLog(locationId);
      if (activeLog != null) return; // Already logged

      final log = LocationLog(
        locationId: locationId,
        arrivalTime: DateTime.now(),
      );
      await _storageService.addLocationLog(log);
      _currentLocationId = locationId;
      notifyListeners();
    } catch (e) {
      _error = 'Failed to log arrival: $e';
      notifyListeners();
    }
  }

  // Log departure from a location
  Future<void> logDeparture(String locationId) async {
    try {
      final activeLog = await _storageService.getActiveLocationLog(locationId);
      if (activeLog != null) {
        final updatedLog = activeLog.copyWith(departureTime: DateTime.now());
        await _storageService.updateLocationLog(updatedLog);
      }
      _currentLocationId = null;
      notifyListeners();
    } catch (e) {
      _error = 'Failed to log departure: $e';
      notifyListeners();
    }
  }

  // Get location logs for a specific location
  Future<List<LocationLog>> getLocationLogs(String locationId) async {
    try {
      return await _storageService.getLocationLogs(locationId);
    } catch (e) {
      _error = 'Failed to get location logs: $e';
      notifyListeners();
      return [];
    }
  }

  // Get location logs for a date range
  Future<List<LocationLog>> getLocationLogsInRange(
    String locationId,
    DateTime startDate,
    DateTime endDate,
  ) async {
    try {
      return await _storageService.getLocationLogsInDateRange(
        locationId,
        startDate,
        endDate,
      );
    } catch (e) {
      _error = 'Failed to get location logs: $e';
      notifyListeners();
      return [];
    }
  }

  // Get distance to a location
  double getDistanceToLocation(String locationId) {
    if (_currentPosition == null) return 0;

    final location = _locations.firstWhere(
      (l) => l.id == locationId,
      orElse: () =>
          Location(name: '', latitude: 0, longitude: 0, description: ''),
    );

    return location.calculateDistance(
      _currentPosition!.latitude,
      _currentPosition!.longitude,
    );
  }

  // WATCHING LOCATION, owned by the one screen that asked for it.
  //
  // GONE as a bare `watchPosition()`: it returned a stream nobody listened to,
  // at a 10 m filter, and "exists but is never used" is exactly how a distance
  // goes stale. What replaced it is `startWatchingPosition` /
  // `stopWatchingPosition`, which own the subscription so it can be cancelled
  // when the screen goes.

  /// Follows movement for as long as the caller keeps it — the Places screen,
  /// and nothing else.
  ///
  /// NOT BACKGROUND TRACKING, and the UI says so: this is a visible-lifetime
  /// subscription with `distanceFilter: 50`, which means the OS may send an
  /// update every 50 m while the screen is up. With the screen gone the
  /// subscription is cancelled in `dispose`. Firing arrival alerts with the app
  /// killed would need a foreground service and its own permission, which is a
  /// much larger thing to put in someone's pocket without asking.
  ///
  /// It NEVER prompts. Following is only for a phone that has already said yes,
  /// so a denial sets the status — and the screen's "Enable location" action
  /// that goes with it — rather than opening a dialog. A second call while one
  /// is running is a no-op: two subscriptions would each apply every update
  /// once, and cancelling one would leak the other for the rest of the session.
  Future<void> startWatchingPosition() async {
    _wantWatch = true;
    if (_positionSub != null) return;

    var source = debugPositionStreamOverride;
    if (source == null) {
      if (kIsWeb) return;
      try {
        final permission = await Geolocator.checkPermission();
        if (permission == LocationPermission.denied ||
            permission == LocationPermission.deniedForever) {
          _setPermissionStatus(permission);
          return;
        }
      } catch (e) {
        // The phone would not say. There is nothing to subscribe to, and
        // finding that out is not worth an error on a screen that is already
        // drawing.
        return;
      }
      source = _devicePositionStream;
    }

    // The stand-in yield, for tests: the permission await above is the very
    // window a dispose can land in.
    final barrier = debugWatchStartBarrier;
    if (barrier != null) await barrier;

    // A stop that ran inside the window above must not only have cancelled
    // nothing — it must also stop THIS start. Subscribing now would install
    // a stream with no owner for the rest of the session, behind a UI that
    // promises otherwise.
    if (!_wantWatch || _positionSub != null) return;

    try {
      late final StreamSubscription<Position> sub;
      sub = source().listen(
        _onStreamPosition,
        onError: _onStreamError,
        // The platform closing the stream must not leave `isWatchingPosition`
        // claiming a subscription that is already gone, which would block the
        // next start for the rest of the session.
        onDone: () {
          if (identical(_positionSub, sub)) _positionSub = null;
        },
      );
      _positionSub = sub;
    } catch (e) {
      // Same rule as opening the screen: a stream that will not open leaves
      // the state as it is.
    }
  }

  /// Android caches one stream for all Geolocator callers. Use the trip's
  /// Dart feed so this tab never holds the foreground service open.
  void followJourney(Stream<Position> positions) {
    _wantWatch = false;
    _positionSub ??= positions.listen(
      _onStreamPosition,
      onError: _onStreamError,
    );
  }

  /// Stops following. Safe to call when nothing is running, and it is what the
  /// screen's `dispose` calls so a closed screen never holds a GPS. A start
  /// still waiting to subscribe hears the stop here and gives up instead.
  Future<void> stopWatchingPosition() async {
    _wantWatch = false;
    final sub = _positionSub;
    _positionSub = null;
    await sub?.cancel();
  }

  /// A notifier disposed while watching must not leave the GPS alive behind
  /// it. No current caller does this — the screen stops first — but the
  /// notifier owns the subscription, so its end owns the socket too.
  @override
  void dispose() {
    _positionSub?.cancel();
    super.dispose();
  }

  /// The device's own stream, at the settings the screen promises.
  Stream<Position> _devicePositionStream() {
    return Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 50, // metres, matching [moveMetersToUpdate]
      ),
    );
  }

  /// Accepts [position] only when the user has actually moved.
  ///
  /// The first fix is always accepted — there is nothing to be far from — and
  /// every one after it has to clear [moveMetersToUpdate] from the fix already
  /// on screen. Under that, the update is dropped: the distances would recompute
  /// to the same value, and the row of numbers the user is reading would jitter
  /// for no answer it did not already have.
  void _onStreamPosition(Position position) {
    final previous = _currentPosition;
    if (previous != null) {
      final moved = Geolocator.distanceBetween(
        previous.latitude,
        previous.longitude,
        position.latitude,
        position.longitude,
      );
      if (moved < moveMetersToUpdate) return;
    }

    _applyFix(position);
    notifyListeners();
  }

  /// A refusal from the stream, reported as a state rather than thrown.
  ///
  /// Two cases are worth telling the user about, because each has an action:
  /// a permission that was withdrawn needs "Enable location", and a phone with
  /// its location toggle off needs Settings. Everything else — a channel that
  /// closed, a timeout on a cold GPS — is left alone: this stream is
  /// supplementary, and an error in it must not erase a fix the user already
  /// has.
  void _onStreamError(Object error) {
    if (error is PermissionDeniedException) {
      _setPermissionStatus(LocationPermission.denied);
      return;
    }
    if (error is LocationServiceDisabledException) {
      _error = 'Location services are turned off on this phone.';
      _status = LocationStatus.serviceDisabled;
      notifyListeners();
    }
  }
}

/// Whether the user is inside a place, and whether to announce it.
///
/// Two questions rather than one boolean, because they answer different needs:
/// [inside] drives re-arming the alert for next time, and [announce] drives
/// showing one now. Collapsing them means either re-announcing on every reading
/// or never re-announcing a place visited twice.
class ArrivalDecision {
  const ArrivalDecision({required this.inside, required this.announce});

  final bool inside;
  final bool announce;
}
