import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/models/commute.dart';
import 'package:daily_companion/services/journey_location_feed.dart';
import 'package:daily_companion/services/storage_service.dart';

/// What the recorder is doing right now.
enum TrackStatus {
  idle,
  tracking,
  paused,
  permissionDenied,
  serviceDisabled,
  error,
}

/// Where a position fix comes from. Production is [Geolocator]; tests inject a
/// controller so the pause/resume rules run without the platform plugin.
typedef PositionStreamFactory = Stream<Position> Function(
  LocationSettings settings,
);

/// A test seam for the two plugin checks the stream start needs.
typedef ServiceEnabledCheck = Future<bool> Function();
typedef PermissionCheck = Future<LocationPermission> Function();

/// Records the path actually travelled while a journey is active.
///
/// The map used to draw a straight line between stop coordinates, which is a
/// diagram of the plan, not the trip. This provider listens to the position
/// stream for the running journey and appends points to a [JourneyTrack] in
/// `journey_tracks`.
///
/// STARTED BY [JourneyTrackSync], not by a screen: the path must be recorded
/// while the user is out walking, not only while the map happens to be open.
/// On Android the app keeps one location foreground service while the journey
/// is recording or checking for arrival and departure.
class JourneyTrackProvider extends ChangeNotifier {
  JourneyTrackProvider({
    StorageService? storage,
    PositionStreamFactory? positionStreamFactory,
    ServiceEnabledCheck? serviceEnabledCheck,
    PermissionCheck? permissionCheck,
  }) : _storage = storage ?? StorageService(),
       _nativeAndroid = Platform.isAndroid && positionStreamFactory == null,
       _positionStreamFactory =
           positionStreamFactory ??
           ((settings) =>
               Geolocator.getPositionStream(locationSettings: settings)),
       _serviceEnabledCheck =
           serviceEnabledCheck ?? (() => Geolocator.isLocationServiceEnabled()),
       _permissionCheck =
           permissionCheck ?? (() => Geolocator.checkPermission());

  final StorageService _storage;
  final bool _nativeAndroid;
  final PositionStreamFactory _positionStreamFactory;
  final ServiceEnabledCheck _serviceEnabledCheck;
  final PermissionCheck _permissionCheck;

  final Map<String, JourneyTrack> _tracks = {};
  final StreamController<Position> _positions =
      StreamController<Position>.broadcast();
  StreamSubscription<Position>? _subscription;
  Future<void>? _cancelingStream;
  Future<void>? _startingStream;
  int? _startingGeneration;
  String? _journeyId;
  bool _recording = false;
  TrackStatus _status = TrackStatus.idle;
  String? _error;
  bool _loaded = false;
  bool _disposed = false;

  /// What the settings asked for, kept through a pause so a resume restarts
  /// the same stream instead of guessing from the UI state at resume time.
  bool _enabled = false;
  bool _watchArrivals = false;

  /// Manual pauses acquire no coordinates. Automatically detected stops can
  /// keep a reduced-power feed for departure while the route stays paused.
  String? _pausedStopId;
  DateTime? _pausedSince;
  bool _watchDeparture = false;
  bool _usualRoute = false;
  bool _commuteHighAccuracy = false;
  JourneyLocationCadence? _cadence;
  TrackPoint? _lastFix;
  TrackPoint? _suspectFix;
  TrackPoint? _stationaryAnchor;
  bool _stationary = false;
  Timer? _fixTimeout;
  DateTime? _signalDeadline;
  Timer? _retryTimer;
  int _retryAttempt = 0;
  Timer? _departureProbe;
  bool _preciseDeparture = false;

  int _generation = 0;
  DateTime? _startedAt;
  DateTime? _resumedAt;
  Future<void>? _writes;
  Future<void>? _loading;
  bool _suspended = false;

  Future<void> flush() async {
    await _writes;
  }

  Future<void> _enqueue(Future<void> Function() write) {
    final previous = _writes;
    return _writes = previous == null ? write() : previous.then((_) => write());
  }

  void replaceSavedTrack(String id, JourneyTrack? track) {
    if (track == null) {
      _tracks.remove(id);
    } else {
      _tracks[id] = track;
    }
    _notify();
  }

  /// Block lifecycle callbacks while replacing boxes or committing an end.
  Future<T> suspended<T>(Future<T> Function() change) async {
    if (_suspended) throw StateError('Journey change already in progress');
    _suspended = true;
    try {
      await stop();
      return await change();
    } finally {
      _suspended = false;
    }
  }

  JourneyTrack? trackFor(String journeyId) => _tracks[journeyId];

  /// The live position feed, shared by the recorder and the arrival engine.
  ///
  /// One stream, one foreground service: arrival detection must not open a
  /// second location subscription and double the battery cost.
  Stream<Position> get positions => _positions.stream;
  TrackStatus get status => _status;
  String? get trackingJourneyId => _journeyId;
  bool get isTracking => _subscription != null;

  /// True while the user is at a stop and coordinate capture is off.
  bool get isPaused => _pausedStopId != null;
  String? get pausedStopId => _pausedStopId;
  DateTime? get pausedSince => _pausedSince;

  /// Whether fixes are being appended to a track. False while the stream is
  /// alive only for arrival detection.
  bool get isRecordingPath => _recording;
  bool get isUsualRoute => _usualRoute;
  String? get error => _error;
  bool get isLoaded => _loaded;

  double distanceFor(String journeyId) =>
      trackFor(journeyId)?.distanceMeters ?? 0;

  Future<void> load() =>
      _loading ??= _readTracks().whenComplete(() => _loading = null);

  Future<void> _readTracks() async {
    await flush();
    try {
      final tracks = await _storage.getAllJourneyTracks();
      _loaded = true;
      _tracks
        ..clear()
        ..addEntries(tracks.map((track) => MapEntry(track.journeyId, track)));
    } catch (e) {
      _loaded = false;
      _error = 'Failed to load journey paths: $e';
    } finally {
      _notify();
    }
  }

  /// Starts, switches or stops recording to match [activeJourney].
  ///
  /// A live subscription is reused. On foreground [resumed] checks whether
  /// that stream went quiet while the app was suspended.
  Future<void> sync({
    required Journey? activeJourney,
    required bool enabled,
    bool watchArrivals = false,
    bool resumed = false,
  }) async {
    if (_disposed || _suspended) return;
    final journey = activeJourney;
    if (journey == null || journey.status != JourneyStatus.active) {
      await stop();
      return;
    }
    final mode = journey.commute?.mode;
    final usual = mode == CommuteRecordingMode.usual;
    final capture = enabled && !usual;
    final parked = journey.currentWaypoint;
    if (!capture && !watchArrivals && !usual) {
      final wasRecording = _journeyId == journey.id && _enabled && !isPaused;
      _recording = false;
      if (wasRecording) {
        unawaited(_openInterruption(journey.id, 'recording off'));
      }
      await stop();
      return;
    }
    _startedAt = journey.startTime;
    final sameJourney = _journeyId == journey.id;
    if (!sameJourney) _commuteHighAccuracy = false;
    _usualRoute = usual;
    _watchArrivals = watchArrivals;
    if (sameJourney) {
      final recordingEnded = _enabled && !capture && !isPaused;
      _enabled = capture;
      _recording = capture && isTracking && !isPaused;
      if (recordingEnded) {
        await _openInterruption(journey.id, 'recording off');
      }
      if (_journeyId != journey.id || (isPaused && !_watchDeparture)) return;
      if (isTracking) {
        if (resumed && _signalIsOverdue) {
          await _handleSignalTimeout(journey.id, _generation);
        } else {
          await _updateCadence();
        }
      } else {
        await _runStartStream(journey.id, _generation);
      }
      return;
    }
    _enabled = capture;
    final generation = ++_generation;
    await _disconnect();
    if (_disposed || generation != _generation) return;
    if (!_loaded) await load();
    if (_disposed || generation != _generation || !_loaded) return;

    final gap = _tracks[journey.id]?.gaps
        .where((gap) => gap.isOpen && gap.stopId != null)
        .lastOrNull;
    final gapStop = journey.stops
        .where((stop) => stop.id == gap?.stopId)
        .firstOrNull;
    final destinationArrival = journey.arrivedDestination?.arrivedAt;
    final keepLegacyGap =
        parked == null &&
        gapStop == null &&
        gap != null &&
        (destinationArrival == null || gap.fromAt.isAfter(destinationArrival));
    if (gap != null && gap.stopId != parked?.id && !keepLegacyGap) {
      final resumedAt =
          gapStop?.departedAt ??
          parked?.arrivedAt ??
          (destinationArrival?.isBefore(gap.fromAt) == false
              ? destinationArrival
              : null) ??
          DateTime.now();
      final current = _tracks[journey.id];
      if (current != null) {
        await _saveTrack(current.closeOpenGap(resumedAt));
      }
      if (_disposed || generation != _generation) return;
    }
    final stopId = parked?.id ?? (keepLegacyGap ? gap.stopId : null);
    if (stopId != null) {
      final arrival = parked?.arrivedAt;
      final current = _tracks[journey.id];
      if (arrival != null && current != null && gap?.stopId != stopId) {
        await _saveTrack(
          current
              .closeOpenGap(arrival)
              .withGap(
                TrackGap(fromAt: arrival, stopId: stopId, reason: 'stop'),
              ),
        );
        if (_disposed || generation != _generation) return;
      }
      _pausedStopId = stopId;
      _pausedSince = parked?.arrivedAt ?? gap?.fromAt;
      _watchDeparture = parked?.detectDeparture == true;
      if (!_watchDeparture) {
        _journeyId = journey.id;
        _status = TrackStatus.paused;
        _notify();
        return;
      }
    }
    _journeyId = journey.id;
    await _runStartStream(journey.id, generation);
  }

  Future<void> setCommuteHighAccuracy(bool value) async {
    if (_commuteHighAccuracy == value) return;
    _commuteHighAccuracy = value;
    if (isTracking) await _updateCadence();
  }

  /// Pauses path capture without holding a location subscription for explicit
  /// manual stops. Automatic stops may continue with departure checks.
  ///
  /// A gap is opened at [at] (the arrival instant). When the caller does not
  /// supply one, the last recorded point's time is used, falling back to now:
  /// that is where the path actually stops. A repeated pause for the same stop
  /// is idempotent — one arrival cannot open two gaps.
  Future<void> pauseForStop({
    required String journeyId,
    required String stopId,
    DateTime? at,
    bool watchDeparture = false,
  }) async {
    if (_journeyId != null && _journeyId != journeyId) return;
    if (_pausedStopId == stopId) return;
    if (_disposed || _suspended) return;
    final generation = watchDeparture ? _generation : ++_generation;
    final pauseAt =
        (at ??
                _lastFix?.at ??
                _tracks[journeyId]?.points.lastOrNull?.at ??
                DateTime.now())
            .toLocal();
    _pausedStopId = stopId;
    _pausedSince = pauseAt;
    _watchDeparture = watchDeparture;
    _resetDepartureProbe();
    _recording = false;
    _retryTimer?.cancel();
    if (!watchDeparture) _cancelSignalWatch();
    final canceling = watchDeparture ? null : _cancelStream();
    _journeyId = journeyId;
    _status = TrackStatus.paused;

    final saving = _enqueue(() async {
      // A pause with no samples still changes the recorder state. It doesn't
      // create an empty recorded path.
      final current = _tracks[journeyId];
      if (current == null) return;
      final closed = current.closeOpenGap(pauseAt);
      await _persist(
        closed.withGap(
          TrackGap(fromAt: pauseAt, stopId: stopId, reason: 'stop'),
        ),
      );
    });
    _notify();
    await canceling;
    await saving;
    if (_disposed ||
        generation != _generation ||
        _pausedStopId != stopId ||
        !watchDeparture) {
      return;
    }
    if (isTracking) {
      _watchForLostSignal(journeyId, generation);
      _scheduleDepartureProbe();
      await _updateCadence();
    } else {
      await _runStartStream(journeyId, generation);
    }
  }

  /// Restarts the normal stream after a stop, with the same permission,
  /// service and foreground-notification rules as [sync].
  ///
  /// The open gap is closed at [at] (now when the caller does not supply one)
  /// BEFORE the stream restarts: the first moving fix is then appended to a
  /// track whose gap already says when recording resumed. No parked point is
  /// written by this call.
  ///
  /// The pause is cleared even when the restart fails, because the user has
  /// said they are moving and the status must say why path recording is not
  /// running.
  Future<void> resumeFromStop({DateTime? at}) async {
    final pausedStop = _pausedStopId;
    if (pausedStop == null) return;
    final journeyId = _journeyId;
    final resumedAt = (at ?? DateTime.now()).toLocal();
    if (journeyId != null) {
      await _enqueue(() async {
        final track = _tracks[journeyId];
        if (track != null &&
            track.gaps.lastOrNull?.stopId == pausedStop &&
            track.gaps.lastOrNull?.isOpen == true) {
          await _persist(track.closeOpenGap(resumedAt));
        }
      });
      if (_disposed ||
          _suspended ||
          _journeyId != journeyId ||
          _pausedStopId != pausedStop) {
        return;
      }
    }
    _pausedStopId = null;
    _pausedSince = null;
    _resumedAt = resumedAt;
    _watchDeparture = false;
    _resetDepartureProbe();
    _stationary = false;
    _stationaryAnchor = null;
    if (journeyId == null) {
      _recording = false;
      _status = TrackStatus.idle;
      _notify();
      return;
    }
    final generation = _generation;
    if (isTracking) {
      _recording = _enabled;
      _watchForLostSignal(journeyId, generation);
      _status = TrackStatus.tracking;
      _notify();
      await _updateCadence();
    } else {
      await _runStartStream(journeyId, generation);
    }
  }

  Future<void> _saveTrack(JourneyTrack track) {
    return _enqueue(() => _persist(track));
  }

  Future<void> _persist(JourneyTrack track) async {
    try {
      await _storage.saveJourneyTrack(track);
      _tracks[track.journeyId] = track;
    } catch (e) {
      _error = 'Failed to save the recorded path: $e';
    }
    _notify();
  }

  bool get _wantsPositionFeed =>
      _enabled || _watchArrivals || _usualRoute || _watchDeparture;

  Future<void> _runStartStream(String journeyId, int generation) {
    if (_startAborted(generation)) return Future<void>.value();
    final starting = _startingStream;
    if (_startingGeneration == generation && starting != null) return starting;
    _retryTimer?.cancel();
    _startingGeneration = generation;
    return _startingStream = _startStream(journeyId, generation).whenComplete(
      () {
        if (_startingGeneration == generation) {
          _startingStream = null;
          _startingGeneration = null;
        }
      },
    );
  }

  Future<void> _startStream(String journeyId, int generation) async {
    try {
      await _cancelingStream;
      if (_startAborted(generation) || isTracking) return;
      final serviceEnabled = await _serviceEnabledCheck();
      // A pause or stop may have landed while the service check was awaiting.
      if (_startAborted(generation)) return;
      if (!serviceEnabled) {
        _status = TrackStatus.serviceDisabled;
        _recording = false;
        _scheduleRetry(journeyId, generation);
        _notify();
        return;
      }
      final permission = await _permissionCheck();
      if (_startAborted(generation)) return;
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        // Never prompt from here. This runs from a provider change on launch;
        // a system dialog the user did not ask for is the one thing the app's
        // location policy forbids. The Settings switch prompts on purpose.
        _status = TrackStatus.permissionDenied;
        _recording = false;
        _notify();
        return;
      }
      if (!_wantsPositionFeed) {
        _status = TrackStatus.idle;
        _notify();
        return;
      }

      _recording = _enabled && !isPaused;
      final cadence = _desiredCadence();
      _cadence = cadence;
      final accuracy =
          cadence == JourneyLocationCadence.usual ||
              cadence == JourneyLocationCadence.parked
          ? LocationAccuracy.medium
          : LocationAccuracy.high;
      // Keep only the active journey feed running under the lock screen.
      // The nearby-places screen still uses foreground-only settings.
      final settings = defaultTargetPlatform == TargetPlatform.iOS
          ? AppleSettings(
              accuracy: accuracy,
              allowBackgroundLocationUpdates: true,
              showBackgroundLocationIndicator: true,
            )
          : LocationSettings(accuracy: accuracy, distanceFilter: 0);

      final stream = _nativeAndroid
          ? JourneyLocationFeed.positions(cadence)
          : _positionStreamFactory(settings);
      _subscription = stream.listen(
        (fix) {
          if (!_startAborted(generation)) _onPosition(fix);
        },
        onError: (Object error) => _streamFailed(journeyId, generation, error),
        onDone: () =>
            _streamFailed(journeyId, generation, 'Location stream closed'),
        cancelOnError: true,
      );
      _watchForLostSignal(journeyId, generation);
      if (_watchDeparture) _scheduleDepartureProbe();
      _status = isPaused ? TrackStatus.paused : TrackStatus.tracking;
      _error = null;
      _notify();
    } catch (e) {
      _streamFailed(journeyId, generation, e);
    }
  }

  void _streamFailed(
    String journeyId,
    int generation,
    Object error, {
    String reason = 'interrupted',
  }) {
    if (_startAborted(generation)) return;
    _generation++;
    unawaited(_cancelStream());
    if (_recording) {
      unawaited(_openInterruption(journeyId, reason));
    }
    _recording = false;
    _suspectFix = null;
    _cancelSignalWatch();
    _resetDepartureProbe();
    _error = 'Journey location unavailable: $error';
    _status = TrackStatus.error;
    _scheduleRetry(journeyId, _generation);
    _notify();
  }

  void _scheduleRetry(String journeyId, int generation) {
    if (!_wantsPositionFeed) return;
    _retryTimer?.cancel();
    final delaySeconds = math.min(60, 5 << math.min(_retryAttempt, 4));
    _retryAttempt++;
    _retryTimer = Timer(Duration(seconds: delaySeconds), () {
      if (!_startAborted(generation) &&
          _journeyId == journeyId &&
          !isTracking) {
        unawaited(_runStartStream(journeyId, generation));
      }
    });
  }

  bool _startAborted(int generation) =>
      _disposed ||
      _suspended ||
      generation != _generation ||
      (isPaused && !_watchDeparture);

  JourneyLocationCadence _desiredCadence() {
    if (isPaused) {
      return _preciseDeparture
          ? JourneyLocationCadence.nearby
          : JourneyLocationCadence.parked;
    }
    if (_usualRoute) {
      return _commuteHighAccuracy
          ? JourneyLocationCadence.nearby
          : JourneyLocationCadence.usual;
    }
    return _stationary
        ? JourneyLocationCadence.stationary
        : JourneyLocationCadence.moving;
  }

  void _scheduleDepartureProbe() {
    if (!_nativeAndroid || !_watchDeparture || !isTracking) return;
    _departureProbe?.cancel();
    // A parked network fix may be too coarse to confirm departure, especially
    // outside cities. Request a short high-accuracy window only when the
    // low-power checks fail to yield a usable position.
    _departureProbe = Timer(Duration(seconds: _preciseDeparture ? 25 : 50), () {
      if (!_watchDeparture || !isTracking) return;
      _preciseDeparture = !_preciseDeparture;
      _scheduleDepartureProbe();
      unawaited(_updateCadence());
    });
  }

  void _resetDepartureProbe() {
    _departureProbe?.cancel();
    _preciseDeparture = false;
  }

  Future<void> _updateCadence() async {
    final cadence = _desiredCadence();
    if (_cadence == cadence) return;
    final wasUsual = _cadence == JourneyLocationCadence.usual;
    _cadence = cadence;
    final journeyId = _journeyId;
    if (journeyId != null &&
        isTracking &&
        wasUsual != (cadence == JourneyLocationCadence.usual)) {
      _watchForLostSignal(journeyId, _generation);
    }
    if (!_nativeAndroid) return;
    final generation = _generation;
    try {
      await JourneyLocationFeed.changeCadence(cadence);
    } catch (error) {
      if (_startAborted(generation)) return;
      _cadence = null;
      _error = 'Could not adjust location sampling: $error';
      _notify();
    }
  }

  Future<void> stop() {
    _generation++;
    _enabled = false;
    _watchArrivals = false;
    _usualRoute = false;
    return _disconnect();
  }

  Future<void> _disconnect() async {
    final wasTracking = _subscription != null || _journeyId != null;
    final canceling = _cancelStream();
    _journeyId = null;
    _recording = false;
    _pausedStopId = null;
    _pausedSince = null;
    _watchDeparture = false;
    _resetDepartureProbe();
    _lastFix = null;
    _suspectFix = null;
    _stationaryAnchor = null;
    _stationary = false;
    _resumedAt = null;
    _cadence = null;
    _status = TrackStatus.idle;
    _cancelSignalWatch();
    _retryTimer?.cancel();
    _retryAttempt = 0;
    if (wasTracking) _notify();
    await canceling;
    await flush();
  }

  Future<void> _cancelStream() {
    final subscription = _subscription;
    _subscription = null;
    if (subscription == null) return _cancelingStream ?? Future<void>.value();
    // A broadcast cancel can return a shared future from a different zone.
    final canceling = Future<void>.sync(
      () => Future<void>.value(subscription.cancel()),
    ).catchError((Object _) {});
    _cancelingStream = canceling;
    return canceling.whenComplete(() {
      if (identical(_cancelingStream, canceling)) _cancelingStream = null;
    });
  }

  Future<void> deleteTrack(String journeyId) async {
    try {
      await _storage.deleteJourneyTrack(journeyId);
      _tracks.remove(journeyId);
      _notify();
    } catch (e) {
      _error = 'Failed to delete the recorded path: $e';
      _notify();
    }
  }

  void _onPosition(Position position) {
    final journeyId = _journeyId;
    if (journeyId == null || (isPaused && !_watchDeparture)) return;
    final maxAccuracy = _usualRoute || isPaused ? 130 : 60;
    if (!position.latitude.isFinite ||
        !position.longitude.isFinite ||
        position.latitude.abs() > 90 ||
        position.longitude.abs() > 180 ||
        !position.accuracy.isFinite ||
        position.accuracy <= 0 ||
        position.accuracy > maxAccuracy ||
        (_startedAt?.isAfter(position.timestamp) ?? false) ||
        (!isPaused && (_resumedAt?.isAfter(position.timestamp) ?? false))) {
      return;
    }

    final point = TrackPoint(
      latitude: position.latitude,
      longitude: position.longitude,
      at: position.timestamp,
      accuracy: position.accuracy,
      speed: position.speed.isFinite && position.speed >= 0
          ? position.speed
          : null,
    );
    final track = _tracks[journeyId];
    if (!isPaused &&
        (track?.gaps.any(
              (gap) =>
                  !point.at.isBefore(gap.fromAt) &&
                  (gap.toAt?.isAfter(point.at) ?? (gap.stopId != null)),
            ) ??
            false)) {
      return;
    }
    final latest = track?.points.lastOrNull;
    final previous = _lastFix ?? latest;
    if (previous != null && !point.at.isAfter(previous.at)) return;

    var recoveredJump = false;
    if (previous != null && _implausible(previous, point)) {
      final suspect = _suspectFix;
      _suspectFix = point;
      // A single outlier is discarded. Sustained, nearby fixes allow the
      // recorder to recover at a new position with a visible break.
      if (suspect == null ||
          !point.at.isAfter(suspect.at) ||
          point.at.difference(suspect.at) > const Duration(seconds: 60) ||
          JourneyTrack.metresBetween(point, suspect) > 90) {
        return;
      }
      recoveredJump = true;
    }
    _suspectFix = null;
    _lastFix = point;
    _retryAttempt = 0;
    _watchForLostSignal(journeyId, _generation);
    if (_watchDeparture && position.accuracy <= 45 && _nativeAndroid) {
      if (_preciseDeparture) {
        _preciseDeparture = false;
        unawaited(_updateCadence());
      }
      _scheduleDepartureProbe();
    }
    if (_recording) {
      unawaited(_enqueue(() => _record(journeyId, point, recoveredJump)));
    }
    _positions.add(position);
    if (!_usualRoute && !isPaused) _adjustForMovement(point);
  }

  bool _implausible(TrackPoint from, TrackPoint to) {
    final seconds = to.at.difference(from.at).inMilliseconds / 1000;
    final uncertainty = (from.accuracy ?? 0) + (to.accuracy ?? 0);
    final fromSpeed = from.speed;
    final toSpeed = to.speed;
    final limit = seconds <= 30 && fromSpeed != null && toSpeed != null
        ? math.max(16, math.max(fromSpeed, toSpeed) * 2 + 8)
        : 80;
    return JourneyTrack.metresBetween(from, to) > limit * seconds + uncertainty;
  }

  void _adjustForMovement(TrackPoint point) {
    final anchor = _stationaryAnchor;
    if (anchor == null) {
      _stationaryAnchor = point;
      return;
    }
    if ((point.speed ?? 0) > 0.9 ||
        JourneyTrack.metresBetween(anchor, point) > 18) {
      _stationaryAnchor = point;
      if (_stationary) {
        _stationary = false;
        unawaited(_updateCadence());
      }
    } else if (!_stationary &&
        point.at.difference(anchor.at) >= const Duration(seconds: 45)) {
      _stationary = true;
      unawaited(_updateCadence());
    }
  }

  static const _signalTimeout = Duration(seconds: 75);

  bool get _signalIsOverdue {
    final deadline = _signalDeadline;
    return deadline != null && !clock.now().isBefore(deadline);
  }

  void _watchForLostSignal(String journeyId, int generation) {
    _fixTimeout?.cancel();
    final timeout = _desiredCadence() == JourneyLocationCadence.usual
        ? const Duration(minutes: 3)
        : _signalTimeout;
    _signalDeadline = clock.now().add(timeout);
    _fixTimeout = Timer(timeout, () {
      unawaited(_handleSignalTimeout(journeyId, generation));
    });
  }

  void _cancelSignalWatch() {
    _fixTimeout?.cancel();
    _signalDeadline = null;
  }

  Future<void> _handleSignalTimeout(String journeyId, int generation) async {
    if (_startAborted(generation) || !isTracking || _journeyId != journeyId) {
      return;
    }
    if (!_nativeAndroid) {
      _streamFailed(
        journeyId,
        generation,
        'No reliable GPS update',
        reason: 'signal unavailable',
      );
      return;
    }
    if (_recording) {
      unawaited(_openInterruption(journeyId, 'signal unavailable'));
    }

    // Refresh Android's request in the existing foreground service. Replacing
    // the service here could require background location permission.
    _watchForLostSignal(journeyId, generation);
    try {
      await JourneyLocationFeed.changeCadence(_desiredCadence());
    } catch (error) {
      _streamFailed(journeyId, generation, error);
    }
  }

  Future<void> _openInterruption(String journeyId, String reason) =>
      _enqueue(() async {
        final current = _tracks[journeyId];
        final last = current?.points.lastOrNull;
        if (current == null ||
            last == null ||
            current.gaps.any((gap) => gap.isOpen)) {
          return;
        }
        final from = _unrecordedSince(current, last.at);
        await _persist(current.withGap(TrackGap(fromAt: from, reason: reason)));
      });

  DateTime _unrecordedSince(
    JourneyTrack track,
    DateTime lastFixAt, {
    DateTime? until,
  }) {
    var from = lastFixAt;
    for (final gap in track.gaps) {
      final end = gap.toAt;
      if (end != null &&
          end.isAfter(from) &&
          !(until?.isBefore(end) ?? false)) {
        from = end;
      }
    }
    return from;
  }

  Future<void> _record(
    String journeyId,
    TrackPoint point,
    bool recoveredJump,
  ) async {
    var current =
        _tracks[journeyId] ??
        JourneyTrack(
          journeyId: journeyId,
          points: const [],
          updatedAt: point.at,
        );
    final last = current.points.lastOrNull;
    if (last != null && !point.at.isAfter(last.at)) return;
    final open = current.gaps.where((gap) => gap.isOpen).lastOrNull;
    if (open != null) {
      if (open.stopId != null) return;
      current = current.closeOpenGap(point.at);
    } else if (last != null) {
      // Count only time outside any stop or already recorded interruption.
      final from = _unrecordedSince(current, last.at, until: point.at);
      final jumped = recoveredJump && from.isAtSameMomentAs(last.at);
      if (jumped || point.at.difference(from) > _signalTimeout) {
        current = current.withGap(
          TrackGap(
            fromAt: from,
            toAt: point.at,
            reason: jumped ? 'position uncertain' : 'signal unavailable',
          ),
        );
      }
    }
    await _persist(current.withPoint(point));
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelSignalWatch();
    _retryTimer?.cancel();
    _resetDepartureProbe();
    unawaited(_cancelStream());
    unawaited(_positions.close());
    super.dispose();
  }
}
