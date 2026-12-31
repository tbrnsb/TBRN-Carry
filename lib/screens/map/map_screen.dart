import '../locations/place_card_surface.dart';
import '../../models/place_card.dart';

import 'package:shared_preferences/shared_preferences.dart';

import '../../models/commute.dart';
import '../../services/commute_provider.dart';
import '../../services/live_road_match.dart';
import '../../services/local_roads.dart';
import '../../tutorial/practice_mode.dart';
import 'route_controls.dart';
import '../../widgets/place_autocomplete_field.dart' show exactSavedPlaceMatch;
import 'offline_road_layer.dart';
import '../journeys/road_comparison_screen.dart';
import '../../services/nepal_roads.dart';
import '../../services/route_display.dart';

import 'package:daily_companion/utils/civil_calendar.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/journey_track_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/locations/location_detail_screen.dart';
import 'package:daily_companion/screens/map/map_marker_layout.dart';
import 'package:daily_companion/screens/map/map_tile_status.dart';
import 'package:daily_companion/screens/map/map_tile_tone.dart';
import 'package:daily_companion/screens/transactions/expense_detail_screen.dart';
import 'package:daily_companion/services/map_aggregation.dart';
import 'package:daily_companion/services/photo_store.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/theme/design_roles.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/widgets/photo_thumbnail.dart';
import 'package:daily_companion/widgets/photo_viewer.dart';
import 'package:daily_companion/widgets/transaction_row.dart';

/// The optional map: journey path, spending markers and photo pins.
///
/// Behind the `enableMap` setting, on by default. The map is the one feature that
/// can fail because a tile server is down, and a release must not depend on a
/// third party being reachable. The pure parts — grid clustering, the
/// transaction filters and the marker spacing — live outside the screen and are
/// tested without a network.
///
/// The screen itself is one slim bar, one scrolling filter row and the map. The
/// records that used to float over the tiles as a count pill live in a
/// draggable sheet now, so the map reads as a map and the list reads as a list.
class MapScreen extends StatefulWidget {
  const MapScreen({
    super.key,
    this.tileProvider,
    this.journeyId,
    this.focus,
    this.focusName,
  });

  /// Injected by the smoke test so it never touches the network.
  final TileProvider? tileProvider;

  /// Open the given journey. The general map starts with the trip layer off.
  final String? journeyId;

  /// A place to open ON, rather than fitting every record on the map.
  ///
  /// When set the camera starts on this point at [initialZoom] = 15, the
  /// automatic camera fit is skipped, and a marker is drawn there; when null
  /// the screen behaves exactly as it did before.
  final LatLng? focus;

  /// The name shown in the app bar while [focus] is set. Empty falls back to
  /// the generic "Map" title.
  final String? focusName;

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  late bool _routeOnly = widget.journeyId != null && widget.focus == null;
  bool _manualCamera = false;
  bool _following = false;
  LatLng? _followed;
  JourneyTrack? _input;
  Journey? _trip;
  RouteDisplay? _display;
  RoadMode? _method;
  bool _methodReady = false;
  String? _methodTrip;
  EdgeInsets get _fitPadding {
    if (!_routeOnly || _display == null) {
      return const EdgeInsets.all(_cameraPadding);
    }
    final large = MediaQuery.textScalerOf(context).scale(14) > 18;
    return EdgeInsets.fromLTRB(38, 38, 38, large ? 92 : 72);
  }

  int _choice = 0;
  late final _roads = LiveRoadMatch(() {
    if (mounted) setState(() {});
  });

  Future<void> _loadMethod(Journey trip) async {
    _methodTrip = trip.id;
    final revision = ++_choice;
    final commute = trip.commute;
    final usual = commute == null
        ? null
        : context.read<CommuteProvider?>()?.routeById(commute.routeId)?.method;
    final fallback = switch (usual) {
      CommuteMethod.bicycle => RoadMode.cycling,
      CommuteMethod.car ||
      CommuteMethod.bus ||
      CommuteMethod.motorcycle => RoadMode.driving,
      CommuteMethod.train || CommuteMethod.other => null,
      _ => RoadMode.walking,
    };
    String? saved;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!PracticeMode.active) {
        saved = prefs.getString('road_method_${trip.id}');
      }
    } catch (_) {
      // A map works even if the preferences store is inaccessible.
    }
    if (!mounted || revision != _choice) return;
    setState(() {
      _method = saved == 'gps'
          ? null
          : RoadMode.values.where((m) => m.name == saved).firstOrNull ??
                fallback;
      _methodReady = true;
      _input = null;
    });
  }

  Future<void> _chooseMethod(String id, RoadMode? method) async {
    final revision = ++_choice;
    setState(() {
      _methodReady = true;
      _method = method;
      _input = null;
    });
    if (PracticeMode.active) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (revision == _choice && !PracticeMode.active) {
        await prefs.setString('road_method_$id', method?.name ?? 'gps');
      }
    } catch (_) {
      // Keep the choice for this visit.
    }
  }

  Future<void> _compare(Journey trip, JourneyTrack track) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => RoadComparisonScreen(track: track),
      ),
    );
    if (mounted && _trip?.id == trip.id) await _loadMethod(trip);
  }

  void _toggleView() => setState(() {
    _routeOnly = !_routeOnly;
    _manualCamera = false;
    _following = false;
    _fitSignature = null;
    _focusedCluster = null;
    if (_routeOnly) _showJourney = true;
    _input = null;
  });

  /// The collapsed summary sheet's height, in logical pixels.
  static const double _collapsedSheet = 72;

  /// The summary sheet's expanded height, in logical pixels.
  ///
  /// The board fixes it at 400: the record list gets a readable panel while
  /// the map above it stays visible, so the markers the sheet describes are
  /// never completely covered. The fraction handed to the sheet is derived
  /// from the map area at build time (400 / maxHeight), not a hard-coded 65%.
  static const double _expandedSheet = 400;

  /// The last expanded fraction computed from the map area's height.
  ///
  /// Read by the tap/drag paths, which have no `LayoutBuilder` constraints of
  /// their own. The build sets it before any sheet interaction can happen.
  double _expandedFraction = 0.65;

  /// The air between the fitted camera and the screen edge.
  ///
  /// 48dp, not 32: a 36dp marker centred on the last visible point still needs
  /// to clear the edge, and a marker touching the edge reads as cropped. The
  /// camera is refitted whenever the visible set changes, so no filter change
  /// can leave a pin half off-screen.
  static const double _cameraPadding = 48;

  /// The filter row's height. A 48dp chip plus 8 either side of it.
  static const double _filterRowHeight = 64;

  /// The sheet's move duration. The design's one move duration, eased out.
  static const Duration _sheetSlide = Duration(milliseconds: 240);

  late final TransactionProvider _transactions;
  int _loadGeneration = 0;
  late DateTime _month;
  ExpenseCategory? _category;
  bool? _offline;
  late bool _showJourney = widget.journeyId != null;
  bool _showSpending = true;
  bool _showPhotos = true;
  bool _showPlaces = true;
  bool _loading = true;
  double _zoom = 11;
  List<MapPoint> _points = const [];
  MapCluster? _focusedCluster;
  final MapController _mapController = MapController();
  final DraggableScrollableController _sheetController =
      DraggableScrollableController();

  /// The visible marker points from the last build, for the refit.
  List<LatLng> _visiblePoints = const [];

  /// Whether the map has been laid out once. `fitCamera` reads the camera,
  /// which does not exist before that.
  bool _mapReady = false;

  /// Whether any tile has decoded and whether any has failed. Drives the one
  /// line that explains a flat map instead of leaving it blank.
  final MapTileStatus _tileStatus = MapTileStatus();

  /// Wraps the injected (or the real) provider, reporting decoded tiles.
  late final TileProvider _tileProvider;

  /// Asks the tile layer to throw away its images and load again. Emitted only
  /// by the unavailable line's Retry, never on a timer.
  final StreamController<void> _tileReset = StreamController<void>.broadcast();

  /// The visible-point signature the camera was last fitted to. Stops a
  /// rebuild that changes nothing from yanking the camera back.
  String? _fitSignature;

  @override
  void initState() {
    super.initState();
    _transactions = context.read<TransactionProvider>()..addListener(_load);
    _month = _transactions.currentMonth ?? DateTime.now();
    _tileProvider = ReportingTileProvider(
      inner: widget.tileProvider ?? NetworkTileProvider(),
      onLoaded: _reportTileLoaded,
    );
    _load();
  }

  @override
  void dispose() {
    _roads.dispose();
    _transactions.removeListener(_load);
    _tileReset.close();
    _sheetController.dispose();
    _mapController.dispose();
    super.dispose();
  }

  /// Records the first tile that decoded and rebuilds once, off the frame.
  ///
  /// The image stream can report while the map is building, so the setState is
  /// always deferred; [MapTileStatus] returns false for repeats, so a viewport
  /// of tiles is still one rebuild.
  void _reportTileLoaded() {
    if (!_tileStatus.markLoaded()) return;
    _rebuildForTiles();
  }

  /// Records a tile that failed. flutter_map calls this through
  /// `TileLayer.errorTileCallback`, so no extra network probe is made.
  void _reportTileError() {
    if (!_tileStatus.markFailed()) return;
    _rebuildForTiles();
  }

  void _rebuildForTiles() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {});
    });
  }

  /// The unavailable line's one action: clear the verdict and reload the tiles.
  void _retryTiles() {
    setState(_tileStatus.reset);
    _tileReset.add(null);
  }

  Future<void> _load() async {
    final generation = ++_loadGeneration;
    _loading = true;
    final provider = context.read<TransactionProvider>();
    final specific = widget.journeyId;
    final rows = specific != null
        ? await provider.getLiveTransactionsForJourney(specific)
        : await provider.peekTransactionsForMonth(_month.year, _month.month);
    if (!mounted || generation != _loadGeneration) return;
    setState(() {
      _points = MapAggregation.transactionPoints(
        rows,
        month: specific != null ? null : _month,
        categories: _category == null ? null : {_category!},
      );
      _focusedCluster = null;
      _loading = false;
    });
  }

  void _shiftMonth(int delta) {
    setState(() => _month = DateTime(_month.year, _month.month + delta));
    _load();
  }

  /// Keeps the marker spacing in step with the zoom.
  ///
  /// Only a half-zoom move is a rebuild: panning does not change which markers
  /// are too close together, and rebuilding the map on every frame of a drag
  /// would cost more than the grouping saves. The setState is deferred to the
  /// next frame because the camera fit runs during the map's first build.
  void _onCameraChanged(MapCamera camera, bool hasGesture) {
    if (hasGesture && _routeOnly) {
      _manualCamera = true;
      if (_following) setState(() => _following = false);
    }
    if ((camera.zoom - _zoom).abs() < 0.5) return;
    final zoom = camera.zoom;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _zoom = zoom);
    });
  }

  /// Records the visible set and refits the camera when it actually changed.
  ///
  /// The map is created once, so `initialCameraFit` only ever runs for the
  /// first month. Changing month, category or a layer replaced the markers
  /// without moving the camera, which left the new pins off-screen until the
  /// user panned. The signature is the point set itself (rounded to ~11 m), so
  /// a pan or a zoom — which do not change the set — never fight the user's
  /// camera.
  void _scheduleFit(List<LatLng> points) {
    _visiblePoints = points;
    final signature = points
        .map(
          (point) =>
              '${point.latitude.toStringAsFixed(4)},'
              '${point.longitude.toStringAsFixed(4)}',
        )
        .join(';');
    if (signature == _fitSignature) return;
    _fitSignature = signature;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || (_routeOnly && (_manualCamera || _following))) return;
      if (!_fitCameraToVisible()) _fitSignature = null;
    });
  }

  /// Fits the camera to the visible markers, 48dp clear of every edge.
  ///
  /// Returns false when the map is not laid out yet, so the caller can retry
  /// on the next build. A single distinct point cannot form bounds
  /// (`CameraFit.bounds` asserts on zero area); it is centred instead, at the
  /// zoom already in use so a filter does not also change the scale.
  bool _fitCameraToVisible() {
    if (!_mapReady) return false;
    final points = _distinctPoints(_visiblePoints);
    if (points.isEmpty) return true;
    if (points.length == 1) {
      _mapController.move(points.single, _mapController.camera.zoom);
      return true;
    }
    _mapController.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(points),
        padding: _fitPadding,
        maxZoom: 17,
      ),
    );
    return true;
  }

  /// Expands the summary sheet to the record list.
  void _expandSheet() {
    _animateSheetTo(_expandedFraction);
  }

  /// Moves the sheet with the design's one move curve.
  ///
  /// The sheet itself follows the finger; this is the settle after a drag and
  /// the two tap-driven expansions. When the platform asks for reduced motion
  /// the end state is reached immediately.
  void _animateSheetTo(double target) {
    if (!_sheetController.isAttached) return;
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (reduceMotion) {
      _sheetController.jumpTo(target);
      return;
    }
    _sheetController.animateTo(
      target,
      duration: _sheetSlide,
      curve: Curves.easeOutCubic,
    );
  }

  /// Snaps the sheet to the nearer stop after the finger lifts.
  ///
  /// [DraggableScrollableSheet] follows the finger but its own snap simulation
  /// is linear. The sheet is left un-snapped there and this settles it on the
  /// design curve; a post-frame callback lets any drag-end ballistic run first
  /// so the animation does not fight it.
  void _snapSheetToNearest(double collapsedFraction, double expandedFraction) {
    if (!_sheetController.isAttached) return;
    final size = _sheetController.size;
    final toCollapsed = (size - collapsedFraction).abs();
    final toExpanded = (expandedFraction - size).abs();
    final target = toCollapsed <= toExpanded
        ? collapsedFraction
        : expandedFraction;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_sheetController.isAttached) return;
      _animateSheetTo(target);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = DesignRoles.of(context);
    final journeyProvider = context.watch<JourneyProvider>();
    final locationProvider = context.watch<LocationProvider>();
    final trackProvider = context.watch<JourneyTrackProvider>();
    final checklists = context.watch<ChecklistProvider>();
    final journeys = journeyProvider;

    final focusPoint = widget.focus;
    final focusName = widget.focusName;

    // A STOP LINKED TO A SAVED PLACE KNOWS WHERE IT IS.
    //
    // Stops created from the saved-place list carry that place's name (and, in
    // newer records, its id) but often no latitude/longitude of their own, so
    // reading only the stop's own fields drew an empty Journey layer on a phone
    // full of trips. Resolve the link before deciding a stop has nowhere to go.
    final places = locationProvider.locations;
    final savedById = {for (final place in places) place.id: place};
    LatLng? stopPoint(JourneyStop stop) {
      final lat = stop.latitude;
      final lng = stop.longitude;
      if (lat != null && lng != null) return LatLng(lat, lng);
      // An explicitly removed pin stays unlinked. Legacy journeys with just
      // a name can still resolve when exactly one saved place matches.
      final saved = stop.locationId != null
          ? savedById[stop.locationId]
          : stop.matchSavedPlace
          ? exactSavedPlaceMatch(places, stop.name)
          : null;
      if (saved == null) return null;
      return LatLng(saved.latitude, saved.longitude);
    }

    // The running trip, else the newest trip that ACTUALLY has a route.
    bool hasRoute(Journey journey) =>
        (trackProvider.trackFor(journey.id)?.points.isNotEmpty ?? false) ||
        journey.sortedStops.any((stop) => stopPoint(stop) != null);
    final active = journeyProvider.activeJourney;
    final requested = widget.journeyId == null
        ? null
        : journeyProvider.journeys
              .where((trip) => trip.id == widget.journeyId)
              .firstOrNull;
    final journey = !_showJourney && widget.journeyId == null
        ? null
        : widget.journeyId != null
        ? requested
        : (active != null && hasRoute(active) ? active : null) ??
              journeyProvider.journeys.where(hasRoute).firstOrNull ??
              journeyProvider.journeys.firstOrNull;

    final track = journey == null ? null : trackProvider.trackFor(journey.id);
    final canFocus =
        journey != null &&
        track != null &&
        track.points.isNotEmpty &&
        focusPoint == null;
    final routeOnly = _routeOnly && canFocus;
    final location = routeOnly ? null : locationProvider.currentPosition;
    if (_trip?.id != journey?.id) {
      ++_choice;
      _methodReady = false;
      _manualCamera = _following = false;
      _methodTrip = null;
    }
    if (routeOnly && _methodTrip != journey.id) {
      unawaited(_loadMethod(journey));
    }
    if (_input != track || _trip != journey) {
      _trip = journey;
      _input = track;
      _display = track == null || journey == null
          ? null
          : prepareRoute(track, journey.stops);
      if (_display != null) {
        _roads.update(
          _display!.track,
          routeOnly && _methodReady ? _method : null,
        );
      }
    }
    final stops =
        _showJourney &&
            journey != null &&
            (!routeOnly || widget.journeyId != null)
        ? [
            for (final stop in journey.sortedStops)
              if (stopPoint(stop) != null)
                (stop: stop, point: stopPoint(stop)!),
          ]
        : <({JourneyStop stop, LatLng point})>[];
    final journeyPoints = [for (final stop in stops) stop.point];
    final trackSegments = _showJourney && track != null
        ? _roads.segments
        : <List<LatLng>>[];
    final joins = _showJourney
        ? _display?.stopJoins ?? const <int>[]
        : const <int>[];
    final centre =
        focusPoint ??
        trackSegments.firstOrNull?.firstOrNull ??
        journeyPoints.firstOrNull ??
        (places.isEmpty || widget.journeyId != null
            ? const LatLng(27.7172, 85.324)
            : LatLng(places.first.latitude, places.first.longitude));
    final offline =
        _offline ?? (widget.tileProvider == null && NepalRoads.covers(centre));
    final hasRecordedPath = trackSegments.any((segment) => segment.length > 1);
    final interruptions = _showJourney ? track?.interruptions ?? 0 : 0;
    final trackPoints = [for (final segment in trackSegments) ...segment];
    final clusters = !routeOnly && _showSpending
        ? MapAggregation.cluster(_points)
        : <MapCluster>[];
    final photos = !routeOnly && _showPhotos
        ? _photoPins(journeys, checklists)
        : <_PhotoPin>[];
    final placesOnMap = !routeOnly && _showPlaces
        ? widget.journeyId == null
              ? places
              : places
                    .where(
                      (p) =>
                          p.journeyId == widget.journeyId ||
                          journey?.stops.any((s) => s.locationId == p.id) ==
                              true,
                    )
                    .toList()
        : <Location>[];

    // ONE GROUPING ACROSS EVERY RECORD TYPE.
    //
    // The grid above only keeps SPENDING apart. A saved place, a journey stop
    // and a photo can share a doorstep and used to draw three circles on top
    // of each other. All four layers are handed to one display-only grouping,
    // which merges whatever a thumb could not tell apart at this zoom. The
    // phone's own position is left out on purpose: it is "you", not a record,
    // and is never hidden inside a count marker.
    final records = <MapRecord>[
      for (var i = 0; i < clusters.length; i++)
        MapRecord(
          kind: MapRecordKind.spending,
          latitude: clusters[i].latitude,
          longitude: clusters[i].longitude,
          count: clusters[i].count,
          payload: clusters[i],
          keyIndex: i,
        ),
      for (var i = 0; i < placesOnMap.length; i++)
        MapRecord(
          kind: MapRecordKind.place,
          latitude: placesOnMap[i].latitude,
          longitude: placesOnMap[i].longitude,
          count: 1,
          payload: placesOnMap[i],
          keyIndex: i,
        ),
      for (var i = 0; i < stops.length; i++)
        MapRecord(
          kind: MapRecordKind.stop,
          latitude: stops[i].point.latitude,
          longitude: stops[i].point.longitude,
          count: 1,
          payload: stops[i].stop,
          keyIndex: i,
        ),
      for (var i = 0; i < photos.length; i++)
        MapRecord(
          kind: MapRecordKind.photo,
          latitude: photos[i].photo.latitude!,
          longitude: photos[i].photo.longitude!,
          count: 1,
          payload: photos[i],
          keyIndex: i,
        ),
    ];
    final recordGroups = MapMarkerLayout.groupRecords(records, _zoom);
    final currencySymbol = context.select<SettingsProvider, String>(
      (settings) => settings.currency.symbol,
    );

    final allPoints = <LatLng>[
      ?focusPoint,
      ...trackPoints,
      ...journeyPoints,
      for (final cluster in clusters)
        LatLng(cluster.latitude, cluster.longitude),
      for (final photo in photos)
        LatLng(photo.photo.latitude!, photo.photo.longitude!),
      for (final place in placesOnMap) LatLng(place.latitude, place.longitude),
      if (location != null) LatLng(location.latitude, location.longitude),
    ];
    // A focused map is a decision, not a viewport: never refit the camera away
    // from the place the caller asked for.
    if (routeOnly && (_manualCamera || _following)) {
      _visiblePoints = allPoints;
      final last = trackPoints.lastOrNull;
      if (_following && last != null && last != _followed) {
        _followed = last;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _mapReady && _following && _followed == last) {
            _mapController.move(last, _mapController.camera.zoom);
          }
        });
      }
    } else if (focusPoint == null) {
      _scheduleFit(allPoints);
    }

    final allExpenses = [
      for (final point in _points)
        if (point.expense != null) point.expense!,
    ]..sort((a, b) => b.date.compareTo(a.date));
    final focused = _focusedCluster;
    final sheetExpenses = focused == null
        ? allExpenses
        : ([
            for (final point in focused.points)
              if (point.expense != null) point.expense!,
          ]..sort((a, b) => b.date.compareTo(a.date)));
    final sheetVisible =
        !routeOnly && _showSpending && sheetExpenses.isNotEmpty;
    final sheetTotal = sheetExpenses.fold<double>(
      0,
      (sum, expense) => sum + expense.amount,
    );

    String? fixStatus;
    if (routeOnly && journey.isRunning) {
      final latest = DateFormat('HH:mm').format(track.points.last.at.toLocal());
      final gap = track.gaps.where((g) => g.isOpen).lastOrNull;
      final lastStatus = switch (gap?.reason) {
        'signal unavailable' => 'GPS lost · $latest',
        'recording off' => 'Recording off',
        'position uncertain' => 'Uncertain GPS · $latest',
        'interrupted' => 'Interrupted · $latest',
        'stop' => 'At a stop',
        _ => 'Last fix $latest',
      };
      fixStatus = trackProvider.trackingJourneyId != journey.id
          ? lastStatus
          : switch (trackProvider.status) {
              TrackStatus.permissionDenied => 'Location permission off',
              TrackStatus.serviceDisabled => 'Location off',
              TrackStatus.paused => 'At a stop',
              TrackStatus.error => 'Reconnecting to GPS',
              _ when gap != null => lastStatus,
              _ when !trackProvider.isRecordingPath => 'Recording off',
              _ => 'GPS $latest',
            };
    }
    final markers = <Marker>[
      // THE FOCUS PIN: a place opened from the directory is marked even when
      // its own saved-place layer is filtered off, so the point the camera is
      // sitting on is still readable.
      if (focusPoint != null)
        Marker(
          point: focusPoint,
          width: 44,
          height: 44,
          child: Semantics(
            label: (focusName != null && focusName.trim().isNotEmpty)
                ? focusName
                : 'Focused place',
            child: Center(
              child: Container(
                key: const ValueKey('map-focus-marker'),
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: scheme.surface,
                  shape: BoxShape.circle,
                  border: Border.all(color: scheme.primary, width: 2),
                ),
                child: Icon(
                  Icons.place_rounded,
                  size: 20,
                  color: scheme.primary,
                ),
              ),
            ),
          ),
        ),
      // A group of one keeps its own typed marker and tap. A group of more
      // becomes ONE count circle: no two records then draw on top of each
      // other, and a tap lists every entry instead of silently dropping them.
      for (var i = 0; i < recordGroups.length; i++)
        if (recordGroups[i].isSingle)
          _singleRecordMarker(
            context,
            recordGroups[i].single,
            scheme,
            roles,
            numberStops: !hasRecordedPath,
          )
        else
          _groupRecordMarker(
            context,
            recordGroups[i],
            i,
            roles,
            _groupIsFocused(recordGroups[i]),
            numberStops: !hasRecordedPath,
          ),
      for (final segment in trackSegments)
        if (segment.length == 1)
          Marker(
            point: segment.single,
            width: 12,
            height: 12,
            child: Semantics(
              label: 'Recorded GPS fix',
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.primary,
                  shape: BoxShape.circle,
                  border: Border.all(color: scheme.surface, width: 2),
                ),
              ),
            ),
          ),
      if (routeOnly && trackPoints.isNotEmpty) ...[
        if (trackPoints.first != trackPoints.last)
          _endpoint(
            trackPoints.first,
            scheme,
            Icons.play_arrow_rounded,
            'Start of recording',
            false,
          ),
        _endpoint(
          trackPoints.last,
          scheme,
          journey.isRunning ? Icons.my_location : Icons.flag_rounded,
          journey.isRunning ? 'Latest GPS fix' : 'End of recording',
          true,
        ),
      ],
      // The current-location dot is NOT grouped. It is "you", not a record;
      // merging it into a count marker would hide where the user is.
      if (location != null)
        Marker(
          point: LatLng(location.latitude, location.longitude),
          width: 24,
          height: 24,
          child: Semantics(
            label: 'Your current location',
            child: Container(
              decoration: BoxDecoration(
                color: scheme.primary,
                shape: BoxShape.circle,
                border: Border.all(color: scheme.onPrimary, width: 2),
              ),
            ),
          ),
        ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(
          routeOnly
              ? journey.title
              : (focusName != null && focusName.trim().isNotEmpty)
              ? focusName
              : 'Map',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (canFocus)
            IconButton(
              tooltip: routeOnly ? 'Show map records' : 'Focus on route',
              icon: Icon(
                routeOnly ? Icons.layers_outlined : Icons.route_outlined,
              ),
              onPressed: _toggleView,
            ),
          if (widget.tileProvider == null)
            IconButton.filledTonal(
              key: const ValueKey('map-source'),
              tooltip: offline ? 'Use online map' : 'Use offline Nepal map',
              icon: AnimatedSwitcher(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 190),
                child: Icon(
                  offline ? Icons.offline_pin_outlined : Icons.public,
                  key: ValueKey(offline),
                ),
              ),
              onPressed: () => setState(() => _offline = !offline),
            ),
          IconButton(
            tooltip: 'Fit all visible points',
            icon: const Icon(Icons.fit_screen_outlined),
            onPressed: () {
              setState(() {
                _manualCamera = false;
                _following = false;
              });
              _fitCameraToVisible();
            },
          ),
        ],
      ),
      body: Column(
        children: [
          if (!routeOnly)
            SizedBox(
              height: _filterRowHeight,
              child: ListView(
                key: const ValueKey('map-filter-row'),
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                children: [
                  _filterChip(
                    context,
                    key: const ValueKey('map-layers'),
                    icon: Icons.layers_outlined,
                    label: 'Layers',
                    onTap: _openLayers,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  if (track != null &&
                      hasRecordedPath &&
                      journey?.completed == true) ...[
                    _filterChip(
                      context,
                      key: const ValueKey('map-compare-roads'),
                      icon: Icons.route_outlined,
                      label: 'Compare paths',
                      onTap: () => _compare(journey!, _display!.track),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                  ],
                  if (widget.journeyId != null)
                    _journeyTitleChip(context, journey?.title ?? 'This journey')
                  else
                    _monthChip(context),
                  const SizedBox(width: AppSpacing.xs),
                  _categoryChip(context),
                  if (interruptions > 0) ...[
                    const SizedBox(width: AppSpacing.xs),
                    _filterChip(
                      context,
                      key: const ValueKey('map-gap-details'),
                      icon: Icons.gps_off_outlined,
                      label: interruptions == 1
                          ? '1 GPS gap'
                          : '$interruptions GPS gaps',
                      onTap: () => showTrackBreaks(context, track!),
                    ),
                  ],
                ],
              ),
            ),
          Expanded(
            // Do not build the map until the month's points are known. The
            // camera fit is applied when FlutterMap is first created; building
            // it during the async load meant the first (empty) frame fixed the
            // default Kathmandu camera and the later points never came into
            // view.
            child: _loading && !routeOnly
                ? const Center(child: CircularProgressIndicator())
                : LayoutBuilder(
                    builder: (context, constraints) {
                      final collapsedFraction =
                          (_collapsedSheet / constraints.maxHeight).clamp(
                            0.02,
                            0.3,
                          );
                      final expandedFraction =
                          (_expandedSheet / constraints.maxHeight).clamp(
                            collapsedFraction,
                            0.9,
                          );
                      _expandedFraction = expandedFraction;
                      final sheetOffset = sheetVisible
                          ? _collapsedSheet + AppSpacing.xs
                          : AppSpacing.xs;
                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          RepaintBoundary(
                            child: FlutterMap(
                              mapController: _mapController,
                              options: MapOptions(
                                initialCenter:
                                    focusPoint ??
                                    (allPoints.isNotEmpty
                                        ? allPoints.first
                                        : const LatLng(27.7172, 85.3240)),
                                initialZoom: focusPoint != null || routeOnly
                                    ? 15
                                    : 11,
                                onMapReady: () {
                                  _mapReady = true;
                                  if (focusPoint == null) _fitCameraToVisible();
                                },
                                onPositionChanged: _onCameraChanged,
                                // CameraFit.bounds asserts on a zero-area bound,
                                // and one point is exactly that. A single pin is
                                // already centred by initialCenter, so fit only
                                // when there are at least two distinct points —
                                // and never when the caller focused the map.
                                initialCameraFit:
                                    focusPoint == null &&
                                        _distinctPoints(allPoints).length > 1
                                    ? CameraFit.bounds(
                                        bounds: LatLngBounds.fromPoints(
                                          _distinctPoints(allPoints),
                                        ),
                                        padding: _fitPadding,
                                        maxZoom: 17,
                                      )
                                    : null,
                                backgroundColor:
                                    scheme.brightness == Brightness.dark
                                    ? AppTokens.mapGround
                                    : scheme.surfaceContainerLow,
                              ),
                              children: [
                                if (offline)
                                  const OfflineRoadLayer()
                                else
                                  _tileLayer(),
                                if (hasRecordedPath || joins.isNotEmpty)
                                  PolylineLayer(
                                    simplificationTolerance: 0,
                                    polylines: [
                                      for (final i in joins)
                                        Polyline(
                                          points: [
                                            trackSegments[i].last,
                                            trackSegments[i + 1].first,
                                          ],
                                          color: scheme.primary,
                                          pattern: StrokePattern.dashed(
                                            segments: const [5, 6],
                                          ),
                                          strokeWidth: 3,
                                        ),
                                      for (final segment in trackSegments)
                                        if (segment.length > 1)
                                          Polyline(
                                            points: segment,
                                            color: scheme.primary,
                                            borderColor: scheme.surface,
                                            borderStrokeWidth: routeOnly
                                                ? 2
                                                : 1.5,
                                            strokeWidth: routeOnly ? 5.5 : 4.5,
                                          ),
                                    ],
                                  ),
                                MarkerLayer(markers: markers),
                              ],
                            ),
                          ),
                          if (allPoints.isEmpty)
                            Positioned(
                              top: AppSpacing.md,
                              left: AppSpacing.md,
                              right: AppSpacing.md,
                              child: AppSurface(
                                tier: AppSurfaceTier.raised,
                                child: Text(
                                  'Nothing with coordinates yet. Record a '
                                  'transaction with a location, add a trip '
                                  'stop, save a place, or attach a photo.',
                                  style: AppType.body(scheme),
                                ),
                              ),
                            ),
                          if (!offline && !_loading && _tileStatus.unavailable)
                            Center(child: _tilesUnavailable(context)),
                          Positioned(
                            left: AppSpacing.md,
                            // Stop short of the locate button, so the required
                            // OSM credit wraps instead of disappearing under
                            // it at large text scales.
                            right:
                                location != null ||
                                    (routeOnly && journey.isRunning)
                                ? 48 + AppSpacing.md + AppSpacing.xs
                                : AppSpacing.md,
                            bottom: sheetOffset,
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: _attribution(context),
                            ),
                          ),
                          if (routeOnly &&
                              journey.isRunning &&
                              trackPoints.isNotEmpty)
                            Positioned(
                              right: AppSpacing.md,
                              bottom: sheetOffset + (location == null ? 0 : 56),
                              child: IconButton.filledTonal(
                                tooltip: _following
                                    ? 'Stop following'
                                    : 'Follow latest GPS fix',
                                isSelected: _following,
                                icon: Icon(
                                  _following
                                      ? Icons.gps_fixed
                                      : Icons.gps_not_fixed,
                                ),
                                onPressed: () {
                                  setState(() {
                                    _following = !_following;
                                    _manualCamera = true;
                                    _followed = trackPoints.last;
                                  });
                                  if (_following) {
                                    _mapController.move(trackPoints.last, 16);
                                  }
                                },
                              ),
                            ),
                          if (location != null)
                            Positioned(
                              right: AppSpacing.md,
                              bottom: sheetOffset,
                              child: SizedBox(
                                key: const ValueKey('map-locate'),
                                width: 48,
                                height: 48,
                                child: IconButton.filledTonal(
                                  tooltip: 'Centre on my location',
                                  padding: EdgeInsets.zero,
                                  onPressed: () => _mapController.move(
                                    LatLng(
                                      location.latitude,
                                      location.longitude,
                                    ),
                                    15,
                                  ),
                                  icon: const Icon(Icons.my_location_rounded),
                                ),
                              ),
                            ),
                          // Last in the stack: an open sheet covers the map's
                          // floating controls rather than letting them draw on
                          // top of the records.
                          if (sheetVisible)
                            _summarySheet(
                              context,
                              expenses: sheetExpenses,
                              total: sheetTotal,
                              currencySymbol: currencySymbol,
                              collapsedFraction: collapsedFraction,
                              expandedFraction: expandedFraction,
                            ),
                        ],
                      );
                    },
                  ),
          ),
          if (routeOnly)
            RouteControls(
              fixStatus: fixStatus,
              distance: track.isEmpty
                  ? (track.points.length == 1 ? 'First fix' : 'No distance')
                  : track.distanceText,
              duration: journey.durationText,
              joins: joins.length,
              status: _roads.busy
                  ? 'Checking roads…'
                  : _roads.failed
                  ? 'GPS · Retry roads'
                  : _method == null
                  ? 'Recorded GPS'
                  : _roads.adjusted == 0
                  ? '${travelLabel(_method)} · GPS'
                  : '${travelLabel(_method)} · Roads',
              gaps: interruptions,
              showGaps: () => showTrackBreaks(context, track),
              configure: () => chooseRoadMode(
                context,
                _method,
                _roads.adjusted,
                _roads.failed,
                (method) => _chooseMethod(journey.id, method),
              ),
              compare:
                  journey.status == JourneyStatus.completed && hasRecordedPath
                  ? () => _compare(journey, _display!.track)
                  : null,
            ),
        ],
      ),
    );
  }

  Marker _endpoint(
    LatLng point,
    ColorScheme scheme,
    IconData icon,
    String label,
    bool filled,
  ) => Marker(
    point: point,
    width: 30,
    height: 30,
    rotate: true,
    child: Semantics(
      label: label,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: filled ? scheme.primary : scheme.surface,
          border: Border.all(
            color: filled ? scheme.surface : scheme.primary,
            width: 2,
          ),
        ),
        child: Icon(
          icon,
          size: 17,
          color: filled ? scheme.onPrimary : scheme.primary,
        ),
      ),
    ),
  );

  /// The one typed marker for a group of exactly one record.
  ///
  /// The shapes, keys and taps are the ones the map drew before grouping, so a
  /// singleton behaves exactly as it used to.
  Marker _singleRecordMarker(
    BuildContext context,
    MapRecord record,
    ColorScheme scheme,
    DesignRoles roles, {
    required bool numberStops,
  }) {
    final point = LatLng(record.latitude, record.longitude);
    switch (record.kind) {
      case MapRecordKind.spending:
        final cluster = record.payload as MapCluster;
        final selected = _clusterIsFocused(cluster);
        final tint = selected ? roles.accent : roles.primary;
        return Marker(
          point: point,
          // A 48dp hit target around the 44dp numbered bubble.
          width: 48,
          height: 48,
          child: GestureDetector(
            key: ValueKey('map-spend-marker-${record.keyIndex}'),
            behavior: HitTestBehavior.opaque,
            onTap: () => _focusCluster(cluster),
            child: Center(
              child: SizedBox(
                width: 44,
                height: 44,
                child: Container(
                  decoration: BoxDecoration(
                    color: tint.withValues(alpha: 0.13),
                    shape: BoxShape.circle,
                    border: Border.all(color: tint, width: 2),
                  ),
                  alignment: Alignment.center,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '${cluster.count}',
                      style: TextStyle(
                        fontFamily: 'Bricolage',
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        fontVariations: const [FontVariation('wght', 600)],
                        color: roles.text,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      case MapRecordKind.place:
        final place = record.payload as Location;
        return Marker(
          point: point,
          width: 48,
          height: 48,
          child: GestureDetector(
            key: ValueKey('map-place-marker-${record.keyIndex}'),
            behavior: HitTestBehavior.opaque,
            onTap: () => _openPlace(place),
            child: Tooltip(
              message: place.name,
              child: Center(child: _PlacePin(place)),
            ),
          ),
        );
      case MapRecordKind.stop:
        final stop = record.payload as JourneyStop;
        return Marker(
          point: point,
          width: 48,
          height: 48,
          child: GestureDetector(
            key: ValueKey('map-stop-marker-${record.keyIndex}'),
            behavior: HitTestBehavior.opaque,
            onTap: () => _showStop(stop),
            child: Tooltip(
              message: numberStops
                  ? 'Stop ${stop.order + 1}. ${stop.name}'
                  : stop.name,
              child: Center(
                child: SizedBox(
                  width: 32,
                  height: 32,
                  child: Center(
                    child: Container(
                      width: numberStops ? 28 : 14,
                      height: numberStops ? 28 : 14,
                      decoration: BoxDecoration(
                        color: _isEndpoint(stop)
                            ? scheme.primary
                            : scheme.surface,
                        shape: BoxShape.circle,
                        border: Border.all(color: scheme.primary, width: 2),
                      ),
                      alignment: Alignment.center,
                      child: numberStops
                          ? FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                '${stop.order + 1}',
                                style: Theme.of(context).textTheme.labelMedium
                                    ?.copyWith(
                                      color: _isEndpoint(stop)
                                          ? scheme.onPrimary
                                          : scheme.onSurface,
                                    ),
                              ),
                            )
                          : null,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      case MapRecordKind.photo:
        final pin = record.payload as _PhotoPin;
        return Marker(
          point: point,
          width: 48,
          height: 48,
          child: GestureDetector(
            key: ValueKey('map-photo-marker-${record.keyIndex}'),
            behavior: HitTestBehavior.opaque,
            onTap: () => _openPhoto(pin),
            child: Tooltip(
              message: pin.label,
              child: Center(
                child: SizedBox(
                  width: 32,
                  height: 32,
                  child: Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      color: scheme.surface,
                      shape: BoxShape.circle,
                    ),
                    child: ClipOval(
                      child: PhotoThumbnail(
                        photo: pin.photo,
                        photos: pin.photos,
                        width: 28,
                        height: 28,
                        borderRadius: BorderRadius.zero,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
    }
  }

  /// ONE count marker for a group of records that would have overlapped.
  ///
  /// The count is the total records behind the marker, not the number of
  /// layers, so a cluster of three expenses next to a saved place reads 4.
  Marker _groupRecordMarker(
    BuildContext context,
    MapRecordGroup group,
    int index,
    DesignRoles roles,
    bool selected, {
    required bool numberStops,
  }) {
    final count = group.count;
    final stopRecord = numberStops
        ? group.entries
              .where((entry) => entry.kind == MapRecordKind.stop)
              .singleOrNull
        : null;
    final stop = stopRecord?.payload as JourneyStop?;
    final recordsLabel = '$count ${count == 1 ? 'record' : 'records'} here';
    final tint = selected ? roles.accent : roles.primary;
    return Marker(
      point: LatLng(group.latitude, group.longitude),
      // 48dp hit target around the 44dp numbered bubble.
      width: 48,
      height: 48,
      child: GestureDetector(
        key: ValueKey('map-group-marker-$index'),
        behavior: HitTestBehavior.opaque,
        onTap: () => _showRecordGroup(group, numberStops: numberStops),
        child: Tooltip(
          message: stop == null
              ? recordsLabel
              : 'Stop ${stop.order + 1}. ${stop.name}. $recordsLabel',
          child: Center(
            child: SizedBox(
              width: 44,
              height: 44,
              child: Container(
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: 0.13),
                  shape: BoxShape.circle,
                  border: Border.all(color: tint, width: 2),
                ),
                alignment: Alignment.center,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    stop == null ? '$count' : '${stop.order + 1}',
                    style: TextStyle(
                      fontFamily: 'Bricolage',
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      fontVariations: const [FontVariation('wght', 600)],
                      color: roles.text,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Whether a cluster is the one the sheet is currently focused on.
  bool _clusterIsFocused(MapCluster cluster) {
    final focused = _focusedCluster;
    if (focused == null) return false;
    return focused.points.length == cluster.points.length &&
        _samePoints(focused.points, cluster.points);
  }

  /// Whether a record group contains the focused cluster.
  bool _groupIsFocused(MapRecordGroup group) {
    for (final entry in group.entries) {
      if (entry.kind != MapRecordKind.spending) continue;
      final cluster = entry.payload;
      if (cluster is MapCluster && _clusterIsFocused(cluster)) return true;
    }
    return false;
  }

  void _openPlace(Location place) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LocationDetailScreen(location: place),
      ),
    );
  }

  /// The tile layer, with the dark treatment applied to each tile.
  ///
  /// The filter wraps a single tile rather than the layer: flutter_map paints
  /// tiles as `RawImage`s, and a `ColorFiltered` around the whole layer made
  /// every tile invisible on web/CanvasKit. The key stays on the layer (not on
  /// the per-tile filters, whose sibling keys would collide) so a test can still
  /// ask whether the dark treatment is on.
  Widget _tileLayer() {
    final brightness = Theme.of(context).colorScheme.brightness;
    final wrapTile = MapTileTone.tileWrapperFor(brightness);
    final filtered = MapTileTone.forBrightness(brightness) != null;
    return TileLayer(
      key: filtered ? const ValueKey('map-tile-filter') : null,
      urlTemplate: widget.tileProvider == null
          ? 'https://tile.openstreetmap.org/{z}/{x}/{y}.png'
          : null,
      tileProvider: _tileProvider,
      userAgentPackageName: 'com.tbrnsb.daily_companion',
      // No key on the per-tile wrapper: every tile is a sibling, and a shared
      // ValueKey would collide across the viewport.
      tileBuilder: wrapTile == null
          ? null
          : (context, tile, image) => wrapTile(tile),
      errorTileCallback: (tile, error, stackTrace) => _reportTileError(),
      reset: _tileReset.stream,
    );
  }

  /// The one line that explains a flat map: the tiles could not be reached.
  ///
  /// Markers, the route line, the credit and the sheet stay on screen; only the
  /// raster layer is missing. Retry is a single tap, not a poll.
  Widget _tilesUnavailable(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);
    final style = AppType.meta(scheme).copyWith(color: tokens.textSecondary);
    return Material(
      key: const ValueKey('map-tiles-unavailable'),
      color: scheme.surface.withValues(alpha: 0.92),
      shape: RoundedRectangleBorder(
        borderRadius: AppRadii.controlRadius,
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.only(
          left: AppSpacing.sm,
          right: AppSpacing.xs,
          top: AppSpacing.xxs,
          bottom: AppSpacing.xxs,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.cloud_off_rounded,
              size: 16,
              color: tokens.textSecondary,
            ),
            const SizedBox(width: AppSpacing.xxs),
            Flexible(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Map tiles unavailable', style: style),
                  Text(
                    'Saved pins and paths are still available.',
                    style: style,
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.xxs),
            TextButton(
              key: const ValueKey('map-tiles-retry'),
              onPressed: _retryTiles,
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 36),
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }

  static bool _isEndpoint(JourneyStop stop) =>
      stop.role == JourneyStopRole.origin ||
      stop.role == JourneyStopRole.destination;

  /// The points with duplicates removed.
  ///
  /// One place can be a stop, a marker and the phone's own fix at once. The
  /// bound of a repeated point has no area, and `CameraFit.bounds` asserts on
  /// that, so duplicates are dropped before any fit.
  static List<LatLng> _distinctPoints(List<LatLng> points) {
    final distinct = <LatLng>[];
    for (final point in points) {
      final seen = distinct.any(
        (other) =>
            other.latitude == point.latitude &&
            other.longitude == point.longitude,
      );
      if (!seen) distinct.add(point);
    }
    return distinct;
  }

  // --------------------------------------------------------------------
  // Filter row
  // --------------------------------------------------------------------

  Widget _filterChip(
    BuildContext context, {
    required Key key,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    final roles = DesignRoles.of(context);
    return SizedBox(
      height: 48,
      child: _ChipFrame(
        key: key,
        onTap: onTap,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: roles.sub),
            const SizedBox(width: AppSpacing.xs),
            Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                fontFamily: 'Bricolage',
                fontSize: 15,
                fontWeight: FontWeight.w500,
                fontVariations: const [FontVariation('wght', 500)],
                color: roles.text,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _journeyTitleChip(BuildContext context, String title) {
    final roles = DesignRoles.of(context);
    return SizedBox(
      height: 48,
      child: _ChipFrame(
        key: const ValueKey('map-journey-title'),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.route_rounded, size: 18, color: roles.data),
            const SizedBox(width: AppSpacing.xs),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 180),
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Bricolage',
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  fontVariations: const [FontVariation('wght', 500)],
                  color: roles.text,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _monthChip(BuildContext context) {
    final roles = DesignRoles.of(context);
    return SizedBox(
      height: 48,
      child: _ChipFrame(
        key: const ValueKey('map-month-chip'),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _chipArrow(
              context,
              key: const ValueKey('map-month-prev'),
              tooltip: 'Previous month',
              icon: Icons.chevron_left_rounded,
              onPressed: () => _shiftMonth(-1),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Text(
                DateFormat('MMM yyyy').format(_month),
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                  fontFamily: 'Bricolage',
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  fontVariations: const [FontVariation('wght', 600)],
                  color: roles.text,
                ),
              ),
            ),
            _chipArrow(
              context,
              key: const ValueKey('map-month-next'),
              tooltip: 'Next month',
              icon: Icons.chevron_right_rounded,
              onPressed: () => _shiftMonth(1),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chipArrow(
    BuildContext context, {
    required Key key,
    required String tooltip,
    required IconData icon,
    required VoidCallback onPressed,
  }) {
    final roles = DesignRoles.of(context);
    return IconButton(
      key: key,
      tooltip: tooltip,
      onPressed: onPressed,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      iconSize: 20,
      icon: Icon(icon, color: roles.sub),
    );
  }

  Widget _categoryChip(BuildContext context) {
    final roles = DesignRoles.of(context);
    // The chip states the FILTER, so the unselected state is the short "All";
    // the menu item keeps the full words that name the choice.
    final label = _category == null
        ? 'All'
        : CategoryRegistry.metaFor(_category!).name;
    return SizedBox(
      height: 48,
      child: PopupMenuButton<int>(
        key: const ValueKey('map-category'),
        tooltip: 'Category filter',
        padding: EdgeInsets.zero,
        position: PopupMenuPosition.under,
        onSelected: (value) {
          setState(
            () => _category = value < 0 ? null : ExpenseCategory.values[value],
          );
          _load();
        },
        itemBuilder: (context) => [
          const PopupMenuItem<int>(value: -1, child: Text('All categories')),
          for (var i = 0; i < ExpenseCategory.values.length; i++)
            PopupMenuItem<int>(
              value: i,
              child: Text(
                CategoryRegistry.metaFor(ExpenseCategory.values[i]).name,
              ),
            ),
        ],
        child: _ChipFrame(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 160),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Bricolage',
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    fontVariations: const [FontVariation('wght', 500)],
                    color: roles.text,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.xxs),
              Icon(Icons.expand_more_rounded, size: 18, color: roles.sub),
            ],
          ),
        ),
      ),
    );
  }

  // --------------------------------------------------------------------
  // Layers
  // --------------------------------------------------------------------

  Future<void> _openLayers() {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (builderContext, setSheetState) {
          final scheme = Theme.of(builderContext).colorScheme;
          Widget toggle({
            required Key key,
            required String label,
            required bool value,
            required ValueChanged<bool> onChanged,
          }) {
            return SwitchListTile(
              key: key,
              value: value,
              onChanged: onChanged,
              title: Text(label, style: AppType.body(scheme)),
            );
          }

          return SafeArea(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.md,
                      0,
                      AppSpacing.md,
                      AppSpacing.xs,
                    ),
                    child: Text(
                      'Layers',
                      style: AppType.screenTitleOf(context),
                    ),
                  ),
                  toggle(
                    key: const ValueKey('map-layer-journey'),
                    label: 'Journey',
                    value: _showJourney,
                    onChanged: (next) {
                      setState(() => _showJourney = next);
                      setSheetState(() {});
                    },
                  ),
                  toggle(
                    key: const ValueKey('map-layer-spending'),
                    label: 'Spending',
                    value: _showSpending,
                    onChanged: (next) {
                      setState(() {
                        _showSpending = next;
                        if (!next) _focusedCluster = null;
                      });
                      setSheetState(() {});
                    },
                  ),
                  toggle(
                    key: const ValueKey('map-layer-photos'),
                    label: 'Photos',
                    value: _showPhotos,
                    onChanged: (next) {
                      setState(() => _showPhotos = next);
                      setSheetState(() {});
                    },
                  ),
                  toggle(
                    key: const ValueKey('map-layer-places'),
                    label: 'Places',
                    value: _showPlaces,
                    onChanged: (next) {
                      setState(() => _showPlaces = next);
                      setSheetState(() {});
                    },
                  ),
                  const SizedBox(height: AppSpacing.xs),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // --------------------------------------------------------------------
  // Summary sheet
  // --------------------------------------------------------------------

  Widget _summarySheet(
    BuildContext context, {
    required List<Expense> expenses,
    required double total,
    required String currencySymbol,
    required double collapsedFraction,
    required double expandedFraction,
  }) {
    final roles = DesignRoles.of(context);
    final count = expenses.length;
    final countLabel = '$count ${count == 1 ? 'record' : 'records'}';

    return DraggableScrollableSheet(
      key: const ValueKey('map-sheet'),
      controller: _sheetController,
      initialChildSize: collapsedFraction,
      minChildSize: collapsedFraction,
      maxChildSize: expandedFraction,
      // Snap is settled by [_snapSheetToNearest] on the design curve; the
      // built-in simulation would move linearly instead.
      snap: false,
      builder: (sheetContext, scrollController) {
        return Listener(
          onPointerUp: (_) =>
              _snapSheetToNearest(collapsedFraction, expandedFraction),
          child: Material(
            key: const ValueKey('map-sheet-surface'),
            color: roles.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(
                top: Radius.circular(AppRadii.sheet),
              ),
              side: BorderSide(color: roles.line),
            ),
            clipBehavior: Clip.antiAlias,
            child: ListView.builder(
              controller: scrollController,
              padding: const EdgeInsets.only(bottom: AppSpacing.lg),
              itemCount: expenses.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return SizedBox(
                    key: const ValueKey('map-sheet-header'),
                    height: _collapsedSheet,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.md,
                        AppSpacing.xs,
                        AppSpacing.md,
                        0,
                      ),
                      child: Stack(
                        children: [
                          Column(
                            children: [
                              SizedBox(
                                height: 20,
                                width: 72,
                                child: Center(
                                  child: Container(
                                    width: 36,
                                    height: 4,
                                    decoration: BoxDecoration(
                                      color: roles.line,
                                      borderRadius: AppRadii.pillRadius,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: AppSpacing.xxs),
                              Expanded(
                                child: Row(
                                  key: const ValueKey('map-sheet-summary'),
                                  children: [
                                    Expanded(
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerLeft,
                                        child: Text(
                                          countLabel,
                                          maxLines: 1,
                                          softWrap: false,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: 'Bricolage',
                                            fontSize: 15,
                                            fontWeight: FontWeight.w500,
                                            fontVariations: const [
                                              FontVariation('wght', 500),
                                            ],
                                            color: roles.sub,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: AppSpacing.xs),
                                    Expanded(
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerRight,
                                        child: Text(
                                          AppFormat.money(
                                            total,
                                            symbol: currencySymbol,
                                          ),
                                          maxLines: 1,
                                          softWrap: false,
                                          style: TextStyle(
                                            fontFamily: 'Bricolage',
                                            fontSize: 20,
                                            fontWeight: FontWeight.w600,
                                            fontVariations: const [
                                              FontVariation('wght', 600),
                                            ],
                                            fontFeatures:
                                                AppType.tabularFigures,
                                            color: roles.text,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          // The handle visually stays 36x4, but its tap target
                          // is the 48dp strip above the summary.
                          Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            height: 48,
                            child: Semantics(
                              button: true,
                              label: 'Show records',
                              child: GestureDetector(
                                key: const ValueKey('map-sheet-handle'),
                                behavior: HitTestBehavior.opaque,
                                onTap: _expandSheet,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }
                final expense = expenses[index - 1];
                final category = expense.effectiveCategoryName.trim();
                final description = expense.description.trim();
                return TransactionRow(
                  key: ValueKey('map-record-${expense.id}'),
                  transaction: expense,
                  currencySymbol: currencySymbol,
                  title: description.isEmpty ? category : description,
                  meta:
                      '$category, '
                      '${displayDay(expense.date, DateFormat.MMMd(), year: false)}',
                  surface: roles.surface,
                  onTap: () => Navigator.of(sheetContext).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ExpenseDetailScreen(expense: expense),
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }

  /// Focuses the sheet on one marker's rows, or clears the focus when the same
  /// marker is tapped again.
  void _focusCluster(MapCluster cluster) {
    final focused = _focusedCluster;
    final same =
        focused != null &&
        focused.points.length == cluster.points.length &&
        _samePoints(focused.points, cluster.points);
    setState(() => _focusedCluster = same ? null : cluster);
    _animateSheetTo(_expandedFraction);
  }

  /// Whether two point lists hold the same objects, in the same order.
  ///
  /// The map's points are the same instances every build, so identity is the
  /// honest comparison: two different clusters can share a total and a count.
  static bool _samePoints(List<MapPoint> a, List<MapPoint> b) {
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) return false;
    }
    return true;
  }

  /// Lists the records behind a count marker.
  ///
  /// A multi-marker is not a dead end: every row performs exactly the action
  /// that record's own typed marker performs, so grouping never makes a record
  /// unreachable.
  void _showRecordGroup(MapRecordGroup group, {required bool numberStops}) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        final scheme = Theme.of(sheetContext).colorScheme;
        final tokens = AppTokens.of(sheetContext);
        final count = group.count;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.6,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    0,
                    AppSpacing.md,
                    AppSpacing.xs,
                  ),
                  child: Text(
                    '$count ${count == 1 ? 'record' : 'records'} here',
                    style: AppType.screenTitleOf(context),
                  ),
                ),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: group.entries.length,
                    itemBuilder: (context, index) {
                      final entry = group.entries[index];
                      final row = _recordRow(entry, numberStops: numberStops);
                      return ListTile(
                        key: ValueKey('map-group-entry-$index'),
                        leading: Icon(
                          _recordIcon(entry.kind),
                          color: tokens.textSecondary,
                        ),
                        title: Text(row.title, style: AppType.rowTitle(scheme)),
                        subtitle: Text(
                          row.type,
                          style: AppType.meta(scheme)
                              .copyWith(color: tokens.textSecondary),
                        ),
                        trailing: Icon(
                          Icons.chevron_right_rounded,
                          color: tokens.textSecondary,
                        ),
                        onTap: () {
                          Navigator.of(sheetContext).pop();
                          _openRecord(entry);
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// The title and type shown for one grouped entry.
  ({String title, String type}) _recordRow(
    MapRecord entry, {
    required bool numberStops,
  }) {
    switch (entry.kind) {
      case MapRecordKind.spending:
        final cluster = entry.payload as MapCluster;
        final label = cluster.points
            .map((point) => point.label?.trim() ?? '')
            .firstWhere((text) => text.isNotEmpty, orElse: () => '');
        return (
          title: label.isEmpty ? 'Spending' : label,
          type:
              'Spending, ${cluster.count} '
              '${cluster.count == 1 ? 'record' : 'records'}',
        );
      case MapRecordKind.place:
        return (title: (entry.payload as Location).name, type: 'Saved place');
      case MapRecordKind.stop:
        final stop = entry.payload as JourneyStop;
        return (
          title: stop.name,
          type: numberStops ? 'Journey stop ${stop.order + 1}' : 'Journey stop',
        );
      case MapRecordKind.photo:
        return (title: (entry.payload as _PhotoPin).label, type: 'Photo');
    }
  }

  static IconData _recordIcon(MapRecordKind kind) {
    switch (kind) {
      case MapRecordKind.spending:
        return Icons.payments_outlined;
      case MapRecordKind.place:
        return Icons.place_outlined;
      case MapRecordKind.stop:
        return Icons.route_outlined;
      case MapRecordKind.photo:
        return Icons.photo_outlined;
    }
  }

  /// Performs a grouped entry's own existing action.
  void _openRecord(MapRecord entry) {
    switch (entry.kind) {
      case MapRecordKind.spending:
        _focusCluster(entry.payload as MapCluster);
        return;
      case MapRecordKind.place:
        _openPlace(entry.payload as Location);
        return;
      case MapRecordKind.stop:
        _showStop(entry.payload as JourneyStop);
        return;
      case MapRecordKind.photo:
        final pin = entry.payload as _PhotoPin;
        _openPhoto(pin);
        return;
    }
  }

  Widget _attribution(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);
    return Material(
      color: scheme.surface.withValues(alpha: 0.92),
      shape: RoundedRectangleBorder(
        borderRadius: AppRadii.controlRadius,
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () =>
            launchUrl(Uri.parse('https://www.openstreetmap.org/copyright')),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xs,
            vertical: AppSpacing.xxs,
          ),
          child: Text(
            '© OpenStreetMap contributors',
            style: AppType.meta(scheme).copyWith(color: tokens.textSecondary),
          ),
        ),
      ),
    );
  }

  List<_PhotoPin> _photoPins(
    JourneyProvider journeys,
    ChecklistProvider checklists,
  ) {
    final pins = <_PhotoPin>[];
    for (final journey in journeys.journeys) {
      if (widget.journeyId != null && widget.journeyId != journey.id) continue;
      final photo = journey.coverPhoto;
      if (photo != null && photo.latitude != null && photo.longitude != null) {
        pins.add(
          _PhotoPin(
            photo: photo,
            photos: journeys.photos,
            onCrop: (before, after) =>
                journeys.setJourneyCover(journey.id, after, expected: before),
            label: journey.destination.isEmpty
                ? journey.title
                : journey.destination,
          ),
        );
      }
    }
    for (final checklist in checklists.checklists) {
      if (widget.journeyId != null && widget.journeyId != checklist.journeyId) {
        continue;
      }
      for (final item in checklist.items) {
        final photo = item.photo;
        if (photo != null &&
            photo.latitude != null &&
            photo.longitude != null) {
          pins.add(
            _PhotoPin(
              photo: photo,
              label: item.name,
              photos: checklists.photos,
              onCrop: (before, after) =>
                  checklists.setItemPhoto(item.id, after, expected: before),
            ),
          );
        }
      }
    }
    return pins;
  }

  Future<void> _openPhoto(_PhotoPin pin) async {
    await showPhotoViewer(
      context,
      photo: pin.photo,
      photos: pin.photos,
      onCrop: pin.onCrop,
      readOnly: true,
    );
  }

  void _showStop(JourneyStop stop) {
    final transactions = context
        .read<TransactionProvider>()
        .allLiveMyLedgerTransactions();
    final spend = transactions
        .whereType<Expense>()
        .where((expense) => expense.journeyStopId == stop.id)
        .fold<double>(0, (total, expense) => total + expense.amount);
    final symbol = context.read<SettingsProvider>().currency.symbol;

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => Padding(
        padding: AppSpacing.screenPadding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(stop.name, style: AppType.screenTitleOf(context)),
            if (stop.notes.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(stop.notes),
            ],
            if (stop.arrivedAt != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Arrived '
                '${displayDay(stop.arrivedAt!.toLocal(), DateFormat.yMMMd().add_jm(), time: 'h:mm a')}',
              ),
            ],
            const SizedBox(height: AppSpacing.xs),
            Text('Spent ${AppFormat.money(spend, symbol: symbol)}'),
          ],
        ),
      ),
    );
  }
}

/// The theme surface the filter row's chips are drawn on.
///
/// One component for all three chips, so the Layers chip, the month chip and
/// the category chip cannot drift apart in height, radius or fill.
class _ChipFrame extends StatelessWidget {
  const _ChipFrame({super.key, required this.child, this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);
    final tokens = AppTokens.of(context);
    return Material(
      color: onTap == null ? roles.surface : roles.surface2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(
          tokens.isDot ? tokens.controlRadius : 24,
        ),
        side: BorderSide(color: roles.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Center(widthFactor: 1, heightFactor: 1, child: child),
        ),
      ),
    );
  }
}

class _PhotoPin {
  const _PhotoPin({
    required this.photo,
    required this.label,
    required this.photos,
    required this.onCrop,
  });

  final LocalPhoto photo;
  final String label;
  final PhotoStore photos;
  final Future<bool> Function(LocalPhoto before, LocalPhoto after) onCrop;
}

class _PlacePin extends StatelessWidget {
  const _PlacePin(this.place);
  final Location place;

  @override
  Widget build(BuildContext context) {
    final custom = context.select<SettingsProvider, PlaceCardDesign?>(
      (s) => s.placeCard(place.artwork),
    );
    Widget pin(PlaceCardDesign? art) {
      final scheme = Theme.of(context).colorScheme;
      final (paper, ink) = placeCardColors(scheme, place.color, art);
      return Container(
        width: 34,
        height: 34,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: scheme.surface,
          shape: BoxShape.circle,
          boxShadow: const [
            BoxShadow(
              color: Color(0x40000000),
              offset: Offset(0, 1),
              blurRadius: 3,
            ),
          ],
        ),
        child: ClipOval(
          child: PlaceCardSurface(
            small: true,
            paper: paper,
            ink: ink,
            artwork: place.artwork,
            custom: art,
            mirror: place.mirrorArtwork,
            strength: place.artStrength,
            child: Center(
              child: Icon(PlaceIcons.resolve(place.icon), size: 18, color: ink),
            ),
          ),
        ),
      );
    }

    if (custom != null || !place.artwork.startsWith('card:')) {
      return pin(custom);
    }
    return FutureBuilder<List<PlaceCardDesign>>(
      future: PlaceCardDesign.bundled,
      builder: (_, snap) =>
          pin(snap.data?.where((d) => d.id == place.artwork).firstOrNull),
    );
  }
}
