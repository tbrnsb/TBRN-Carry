import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/location.dart';
import '../providers/location_provider.dart';
import '../tutorial/practice_mode.dart';

/// A foreground observation, not a claim about time spent away from the app.
/// No coordinates or names are copied into history.
class PlaceVisit {
  const PlaceVisit({
    required this.placeId,
    required this.arrivedAt,
    required this.lastSeenAt,
    this.departedAt,
  });

  final String placeId;
  final DateTime arrivedAt;
  final DateTime lastSeenAt;
  final DateTime? departedAt;

  PlaceVisit _close() => PlaceVisit(
    placeId: placeId,
    arrivedAt: arrivedAt,
    lastSeenAt: lastSeenAt,
    departedAt: lastSeenAt,
  );

  String _encode() => jsonEncode([
    placeId,
    arrivedAt.millisecondsSinceEpoch,
    lastSeenAt.millisecondsSinceEpoch,
  ]);

  static PlaceVisit? _read(String raw) {
    try {
      if (jsonDecode(raw) case [
        final String id,
        final int start,
        final int end,
      ]) {
        if (id.isEmpty || start > end) return null;
        final last = DateTime.fromMillisecondsSinceEpoch(end);
        // A terminated process cannot vouch for time between launches.
        return PlaceVisit(
          placeId: id,
          arrivedAt: DateTime.fromMillisecondsSinceEpoch(start),
          lastSeenAt: last,
          departedAt: last,
        );
      }
    } on FormatException {
      return null;
    } on RangeError {
      return null;
    }
    return null;
  }
}

/// The opt-in timeline samples saved places only while the app is on screen.
/// Short one-shot reads avoid sharing Android's single stream with the trip
/// recorder or accidentally keeping a background service alive.
class PlaceTimeline extends ChangeNotifier with WidgetsBindingObserver {
  PlaceTimeline(this._places);

  static const enabledKey = 'place_timeline_enabled_v1';
  static const historyKey = 'place_timeline_history_v1';
  static const maxVisits = 200;
  static const _interval = Duration(minutes: 1);

  final LocationProvider _places;
  final _visits = <PlaceVisit>[];
  late final SharedPreferences _prefs;
  Future<void>? _initializing;
  Timer? _timer;
  int _generation = 0;
  bool _sampling = false;
  bool _disposed = false;
  bool _suspended = false;
  bool _foreground = true;
  bool _enabled = false;
  bool _available = false;

  bool get enabled => _enabled;
  bool get available => _available;
  List<PlaceVisit> get visits => List.unmodifiable(_visits);
  bool get _allowed =>
      _enabled &&
      _foreground &&
      !_disposed &&
      !_suspended &&
      !PracticeMode.active;

  Future<void> initialize() => _initializing ??= _initialize();

  Future<void> _initialize() async {
    _prefs = await SharedPreferences.getInstance();
    if (_disposed) return;
    final binding = WidgetsBinding.instance;
    binding.addObserver(this);
    _foreground =
        binding.lifecycleState == null ||
        binding.lifecycleState == AppLifecycleState.resumed;
    _places.addListener(_placesChanged);
    _load();
    if (_allowed) unawaited(refresh());
  }

  void _load() {
    _enabled = _prefs.get(enabledKey) == true;
    final history = _prefs.get(historyKey);
    _visits.clear();
    if (history is List) {
      _visits.addAll(
        history
            .whereType<String>()
            .take(maxVisits)
            .map(PlaceVisit._read)
            .whereType<PlaceVisit>(),
      );
    }
    notifyListeners();
  }

  Future<void> setEnabled(bool value) async {
    await initialize();
    if (_disposed || _suspended || PracticeMode.active) return;
    if (value == _enabled) {
      if (value) await refresh();
      return;
    }
    _enabled = value;
    _pause();
    notifyListeners();
    await _prefs.setBool(enabledKey, value);
    if (_allowed) await refresh();
  }

  void _pause() {
    _generation++;
    _timer?.cancel();
    _timer = null;
    _sampling = false;
    _available = false;
    _closeVisit();
  }

  bool _closeVisit() {
    if (_visits.isEmpty || _visits.first.departedAt != null) return false;
    _visits[0] = _visits.first._close();
    return true;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      if (_allowed) unawaited(refresh());
    } else {
      _pause();
      if (_enabled && !_disposed) notifyListeners();
    }
  }

  void _placesChanged() {
    if (_disposed ||
        _suspended ||
        _places.isLoading ||
        PracticeMode.active ||
        (!_enabled && _visits.isEmpty)) {
      return;
    }
    // A deleted place shouldn't leave an orphaned visit. Archived records
    // retain their original names and old visits, but cannot start new ones.
    final before = _visits.length;
    final places = _places.locations;
    final known = {
      for (final p in [...places, ..._places.archivedLocations]) p.id,
    };
    _visits.removeWhere((v) => !known.contains(v.placeId));
    if (before != _visits.length) unawaited(_store());
    final closed =
        _visits.isNotEmpty &&
        !places.any((p) => p.id == _visits.first.placeId) &&
        _closeVisit();
    if (closed || before != _visits.length) notifyListeners();
    if (_allowed && !_sampling && _timer == null && places.isNotEmpty) {
      unawaited(refresh());
    }
  }

  Future<void> refresh() async {
    await initialize();
    if (!_allowed) {
      if (PracticeMode.active &&
          _enabled &&
          _foreground &&
          !_disposed &&
          !_suspended) {
        _timer?.cancel();
        _timer = Timer(_interval, refresh);
      }
      return;
    }
    if (_sampling) return;
    _sampling = true;
    final generation = ++_generation;
    _timer?.cancel();
    _timer = null;
    bool current() => generation == _generation && _allowed;
    try {
      final permission = await Geolocator.checkPermission();
      if (!current()) return;
      final available =
          (permission == LocationPermission.whileInUse ||
              permission == LocationPermission.always) &&
          await Geolocator.isLocationServiceEnabled();
      if (!current()) return;
      final changed = _available != available;
      _available = available;
      if (!_available || _places.locations.isEmpty) {
        if (_closeVisit() || changed) notifyListeners();
        return;
      }
      if (changed) notifyListeners();
      final fix = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: const Duration(seconds: 6),
      );
      if (!current()) return;
      if (_record(fix)) {
        notifyListeners();
        await _store();
      }
    } catch (_) {
      // A lost signal is a gap in observations. Never infer a long stay.
      if (current() && _closeVisit()) notifyListeners();
    } finally {
      if (generation == _generation) _sampling = false;
      if (generation == _generation &&
          !_disposed &&
          _enabled &&
          _foreground &&
          !_suspended &&
          _available &&
          _places.locations.isNotEmpty) {
        _timer = Timer(_interval, refresh);
      }
    }
  }

  bool _record(Position fix) {
    final time = fix.timestamp.toLocal();
    final current = _visits.firstOrNull;
    if (!fix.latitude.isFinite ||
        fix.latitude.abs() > 90 ||
        !fix.longitude.isFinite ||
        fix.longitude.abs() > 180 ||
        !fix.accuracy.isFinite ||
        fix.accuracy <= 0 ||
        fix.accuracy > 100 ||
        clock.now().difference(time).abs() > const Duration(seconds: 30) ||
        (current != null && !time.isAfter(current.lastSeenAt))) {
      return current != null &&
          clock.now().difference(current.lastSeenAt) > _interval * 3 &&
          _closeVisit();
    }
    Location? nearest;
    var distance = double.infinity;
    for (final place in _places.locations) {
      if (fix.accuracy > place.radiusMeters) continue;
      final metres = place.calculateDistance(fix.latitude, fix.longitude);
      if (metres <= place.radiusMeters && metres < distance) {
        nearest = place;
        distance = metres;
      }
    }
    if (nearest == null) return _closeVisit();
    if (current != null &&
        current.departedAt == null &&
        current.placeId == nearest.id &&
        time.difference(current.lastSeenAt) <= _interval * 3) {
      _visits[0] = PlaceVisit(
        placeId: current.placeId,
        arrivedAt: current.arrivedAt,
        lastSeenAt: time,
      );
    } else {
      _closeVisit();
      _visits.insert(
        0,
        PlaceVisit(placeId: nearest.id, arrivedAt: time, lastSeenAt: time),
      );
      if (_visits.length > maxVisits) _visits.removeLast();
    }
    return true;
  }

  Future<void> _store() async {
    await _prefs.setStringList(historyKey, [
      for (final v in _visits) v._encode(),
    ]);
  }

  Future<void> clear() async {
    await initialize();
    if (_disposed || _suspended || PracticeMode.active) return;
    // An earlier GPS request must not repopulate the list after clearing it.
    final generation = ++_generation;
    _sampling = false;
    _timer?.cancel();
    _timer = null;
    _visits.clear();
    notifyListeners();
    await _prefs.remove(historyKey);
    if (generation == _generation && _allowed) {
      _timer = Timer(_interval, refresh);
    }
  }

  Future<void> suspendForDataReplacement() async {
    await initialize();
    _suspended = true;
    _pause();
  }

  Future<void> reloadAfterDataChange() async {
    if (_disposed) return;
    _suspended = false;
    _load();
    if (_allowed) unawaited(refresh());
  }

  @override
  void dispose() {
    _disposed = true;
    _pause();
    WidgetsBinding.instance.removeObserver(this);
    _places.removeListener(_placesChanged);
    super.dispose();
  }
}
