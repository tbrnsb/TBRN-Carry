import '../../widgets/tab_add_button.dart';
import '../map/offline_road_layer.dart';
import '../../services/nepal_roads.dart';

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:provider/provider.dart';
import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/journey_track_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/services/place_ledger.dart';
import 'package:daily_companion/widgets/widgets.dart';
import 'package:daily_companion/screens/locations/location_detail_screen.dart';
import 'package:daily_companion/screens/locations/add_location_screen.dart';
import 'package:daily_companion/screens/map/map_screen.dart';
import 'package:daily_companion/screens/map/map_tile_tone.dart';
import 'package:daily_companion/services/place_launcher.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/design_roles.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/utils/location_settings.dart';

class LocationsScreen extends StatefulWidget {
  const LocationsScreen({
    super.key,
    this.active = true,
    this.useJourneyFeed = false,
    this.showMap = false,
    this.mapTileProvider,
  });

  /// Whether the app has the optional map enabled. [HomeScreen] passes the
  /// setting in so Places can be pumped on its own in tests without a settings
  /// provider above it.
  final bool showMap;
  final bool active;
  final bool useJourneyFeed;

  /// The tile source for the map strip above the list. Production uses the
  /// network tiles; a test injects a quiet provider so it never opens a
  /// socket — see [MapScreen] for the same shape.
  final TileProvider? mapTileProvider;

  @override
  State<LocationsScreen> createState() => _LocationsScreenState();

  // Both stay HERE rather than on the State: they are route openers, they hold
  // no state, and _LocationTile reaches them as `LocationsScreen.…`.

  static void _showLocationDialog(BuildContext context, Location? location) {
    AddLocationScreen.show(context, location: location);
  }

  static void _confirmDelete(
    BuildContext context,
    LocationProvider provider,
    Location location,
  ) {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete location?'),
        content: Text('Remove "${location.name}" from your saved places?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              provider.deleteLocation(location.id);
              Navigator.pop(dialogContext);
            },
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }
}

enum _PlaceOrder {
  saved('Saved order'),
  name('Name A–Z'),
  activity('Recent activity');

  const _PlaceOrder(this.label);

  final String label;
}

class _LocationsScreenState extends State<LocationsScreen>
    with WidgetsBindingObserver {
  /// Read once, here, rather than looked up in [dispose]: by then the context
  /// is on its way out, and the one thing this State must still be able to do
  /// is let go of the position stream.
  late final LocationProvider _locations;
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  bool _searchOpen = false;

  _PlaceOrder _order = _PlaceOrder.saved;

  void _openSearch() {
    if (!_searchOpen) {
      if (_scrollController.hasClients) _scrollController.jumpTo(0);
      setState(() => _searchOpen = true);
    }
    _searchFocus.requestFocus();
  }

  void _closeSearch() {
    _searchController.clear();
    _searchFocus.unfocus();
    setState(() => _searchOpen = false);
  }

  void _openMap(BuildContext context, {Location? place}) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MapScreen(
          tileProvider: widget.mapTileProvider,
          focus: place == null ? null : LatLng(place.latitude, place.longitude),
          focusName: place?.name,
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _locations = context.read<LocationProvider>();
    WidgetsBinding.instance.addObserver(this);
    // AFTER the first frame, like the home screen's own startup: the screen
    // has to be able to draw before any of it waits on a phone that may not
    // answer.
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshOnOpen());
  }

  // Home keeps visited tabs mounted. Release the plugin stream when hidden
  // so it cannot keep a journey foreground service alive after End.
  @override
  void didUpdateWidget(LocationsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active == oldWidget.active &&
        widget.useJourneyFeed == oldWidget.useJourneyFeed) {
      return;
    }
    unawaited(_locations.stopWatchingPosition());
    if (widget.active) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _refreshOnOpen());
    }
  }

  /// What the screen does the moment it exists, and what it does again every
  /// time the app comes back to the foreground.
  ///
  /// Two reads, deliberately NOT sequenced on each other: [fastRefresh] waits
  /// on the phone for a permission answer, and the subscription must not be
  /// hostage to that — a phone that is slow or silent would otherwise leave
  /// the screen following nothing. Both are self-guarding and neither prompts;
  /// see [LocationProvider.fastRefresh].
  void _refreshOnOpen() {
    if (!mounted || !widget.active) return;
    _locations.fastRefresh();
    final tracks = context.read<JourneyTrackProvider?>();
    if (widget.useJourneyFeed && tracks != null) {
      _locations.followJourney(tracks.positions);
    } else {
      _locations.startWatchingPosition();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !mounted || !widget.active) {
      return;
    }
    // Back from the lock screen. The fix on screen is at best as old as the
    // time the phone was away, and the distances under it were measured from
    // wherever the user was before they put it in their pocket.
    _locations.fastRefresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // The screen is the lifetime of the subscription. Nothing else cancels it,
    // so leaving this screen — another tab, a back press — stops the GPS
    // rather than leaving a stream running for a view nobody can see.
    _locations.stopWatchingPosition();
    _searchController.dispose();
    _searchFocus.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  /// Archives [location] and offers the one tap back.
  Future<void> _archiveLocation(
    BuildContext context,
    LocationProvider provider,
    Location location,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final archived = await provider.archiveLocation(location.id);
    if (!context.mounted || !archived) return;

    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('"${location.name}" archived.'),
          behavior: SnackBarBehavior.floating,
          duration: AppSnackBar.duration,
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => provider.unarchiveLocation(location.id),
          ),
        ),
      );
  }

  /// Deletes [location] and offers to put the exact record back.
  Future<void> _deleteLocation(
    BuildContext context,
    LocationProvider provider,
    Location location,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    await provider.deleteLocation(location.id);
    if (!context.mounted) return;

    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('"${location.name}" deleted.'),
          behavior: SnackBarBehavior.floating,
          duration: AppSnackBar.duration,
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => provider.addLocation(location),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    // ONE fold over the whole live ledger, shared by every row. The detail
    // screen answers the same question with the same set
    // (`TransactionProvider.transactionsAtLocation`); doing it here once keeps
    // eighteen rows from asking eighteen times.
    final ledger = buildPlaceLedger(
      context.watch<TransactionProvider>().allLiveTransactions(),
    );
    final currency = context.select<SettingsProvider, String>(
      (s) => s.currency.symbol,
    );

    final showAdd = context.select<LocationProvider, bool>(
      (p) => !p.isLoading && p.locations.isNotEmpty,
    );
    return Scaffold(
      floatingActionButton: showAdd
          ? TabAddButton(
              key: const ValueKey('places-add'),
              icon: Icons.place_outlined,
              onPressed: () =>
                  LocationsScreen._showLocationDialog(context, null),
              label: 'Add place',
            )
          : null,
      appBar: AppBar(
        toolbarHeight: 72,
        title: AppType.tabTitle(context, 'Places'),
        actions: [
          if (widget.showMap)
            IconButton(
              tooltip: 'Open map',
              icon: const Icon(Icons.map_outlined),
              onPressed: () => _openMap(context),
            ),
          const AppGearButton(),
        ],
      ),
      body: Consumer<LocationProvider>(
        builder: (context, provider, _) {
          if (provider.isLoading) {
            return const Center(child: CircularProgressIndicator());
          }

          if (provider.locations.isEmpty) {
            return ListView(
              padding: AppSpacing.screenPadding,
              children: [
                AppEmptyState(
                  title: 'No saved places yet',
                  body:
                      'Save a place to see its spending and use it on a trip.',
                  actionLabel: 'Add place',
                  onAction: () =>
                      LocationsScreen._showLocationDialog(context, null),
                  illustration: widget.showMap
                      ? _MapStrip(
                          key: const ValueKey('places-empty-map'),
                          provider: provider,
                          tileProvider: widget.mapTileProvider,
                          dimmed: true,
                        )
                      : null,
                ),
              ],
            );
          }

          final query = _searchController.text.trim().toLowerCase();
          final terms = query.split(RegExp(r'\s+'));
          final savedPlaces = _searchOpen && query.isNotEmpty
              ? provider.locations.where((place) {
                  final name = place.name.toLowerCase();
                  return terms.every(name.contains);
                }).toList()
              : provider.locations.toList();

          if (_order == _PlaceOrder.name) {
            savedPlaces.sort(
              (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
            );
          } else if (_order == _PlaceOrder.activity) {
            savedPlaces.sort((a, b) {
              final aDate = ledger[a.id]?.lastDate;
              final bDate = ledger[b.id]?.lastDate;
              final activity = (bDate?.millisecondsSinceEpoch ?? -1).compareTo(
                aDate?.millisecondsSinceEpoch ?? -1,
              );
              return activity != 0
                  ? activity
                  : a.name.toLowerCase().compareTo(b.name.toLowerCase());
            });
          }

          if (savedPlaces.any((p) => p.pinned)) {
            final ordered = [
              ...savedPlaces.where((p) => p.pinned),
              ...savedPlaces.where((p) => !p.pinned),
            ];
            savedPlaces.setAll(0, ordered);
          }
          return RefreshIndicator(
            // BOTH, and this used to be the first half only. Reloading the
            // saved places leaves every distance on the screen exactly where
            // it was — which is the bug: a user who pulls to refresh is
            // asking "is this still right", and the answer stayed stale.
            onRefresh: () async => Future.wait<void>([
              provider.initialize(),
              provider.updateCurrentPosition(),
            ]),
            child: ListView(
              controller: _scrollController,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: AppSpacing.screenPaddingWithFab,
              children: [
                if (widget.showMap && !_searchOpen) ...[
                  _MapStrip(
                    key: const ValueKey('places-map-strip'),
                    provider: provider,
                    tileProvider: widget.mapTileProvider,
                  ),
                ],
                if (widget.showMap && !_searchOpen) const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          _searchOpen ? 'Search results' : 'Saved places',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Text(
                      '${savedPlaces.length}',
                      style: AppType.meta(Theme.of(context).colorScheme),
                      semanticsLabel: savedPlaces.length == 1
                          ? '1 saved place'
                          : '${savedPlaces.length} saved places',
                    ),
                    if (provider.locations.length > 1)
                      PopupMenuButton<_PlaceOrder>(
                        key: const ValueKey('places-sort'),
                        tooltip: 'Sort places',
                        icon: const Icon(Icons.sort_rounded),
                        initialValue: _order,
                        onSelected: (order) => setState(() => _order = order),
                        itemBuilder: (context) => [
                          for (final order in _PlaceOrder.values)
                            PopupMenuItem(
                              value: order,
                              child: Text(order.label),
                            ),
                        ],
                      )
                    else
                      const SizedBox(width: AppSpacing.xs),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                TextField(
                  key: const ValueKey('places-search'),
                  controller: _searchController,
                  focusNode: _searchFocus,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: 'Search saved places',
                    prefixIcon: IconButton(
                      tooltip: 'Search places',
                      icon: const Icon(Icons.search_rounded),
                      onPressed: _openSearch,
                    ),
                    suffixIcon: _searchOpen
                        ? IconButton(
                            tooltip: 'Close place search',
                            icon: const Icon(Icons.close_rounded),
                            onPressed: _closeSearch,
                          )
                        : null,
                  ),
                  onTap: _openSearch,
                  onChanged: (_) => setState(() => _searchOpen = true),
                ),

                const SizedBox(height: 8),
                if (savedPlaces.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.lg,
                    ),
                    child: Semantics(
                      liveRegion: true,
                      child: const Text('No saved places match your search.'),
                    ),
                  ),
                for (final location in savedPlaces) ...[
                  const Divider(height: 1),
                  SwipeActionRow(
                    key: ValueKey<String>('place-swipe-${location.id}'),
                    id: 'place-${location.id}',
                    title: location.name,
                    onDetail: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            LocationDetailScreen(location: location),
                      ),
                    ),
                    onArchive: () =>
                        _archiveLocation(context, provider, location),
                    onDelete: () =>
                        _deleteLocation(context, provider, location),
                    onMenuDelete: () => LocationsScreen._confirmDelete(
                      context,
                      provider,
                      location,
                    ),
                    extraActions: [
                      (
                        label: 'Open in maps',
                        onSelected: () => PlaceLauncher.openOrExplain(
                          context,
                          PlaceLink(
                            latitude: location.latitude,
                            longitude: location.longitude,
                            name: location.name,
                          ),
                        ),
                      ),
                      (
                        label: 'Edit',
                        onSelected: () => LocationsScreen._showLocationDialog(
                          context,
                          location,
                        ),
                      ),
                    ],
                    trailing: IconButton(
                      key: ValueKey<String>('place-open-map-${location.id}'),
                      tooltip: 'Open in map',
                      icon: const Icon(Icons.near_me_outlined, size: 21),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints.tightFor(
                        width: 48,
                        height: 48,
                      ),
                      onPressed: () => _openMap(context, place: location),
                    ),
                    child: _LocationRow(
                      key: ValueKey<String>('place-row-${location.id}'),
                      location: location,
                      stat: ledger[location.id],
                      currency: currency,
                    ),
                  ),
                ],
                if (!_searchOpen) ...[
                  const SizedBox(height: 12),
                  const SectionHeader('Device location'),
                  _LocationStatusPanel(provider: provider),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

/// A strip of the real map with every saved place marked on it.
///
/// It opens the full map on tap — the strip is a preview, and a preview that
/// cannot be opened is decoration. The tiles come from the same source the
/// map screen uses, and a test injects a quiet provider so nothing opens a
/// socket.
class _MapStrip extends StatelessWidget {
  const _MapStrip({
    super.key,
    required this.provider,
    required this.tileProvider,
    this.dimmed = false,
  });

  final LocationProvider provider;
  final TileProvider? tileProvider;

  /// True for the EMPTY state's preview: a map with nothing on it is a shape
  /// to be filled, not a working map, so it is dimmed and deliberately not
  /// the only thing on the screen.
  final bool dimmed;

  /// Where an empty preview looks: Kathmandu, the app's own starting point,
  /// rather than an arbitrary 0,0 in the Atlantic.
  static const _fallbackCenter = LatLng(27.7172, 85.324);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = DesignRoles.of(context);
    final places = provider.locations;
    final center = places.isEmpty
        ? _fallbackCenter
        : LatLng(places.first.latitude, places.first.longitude);

    final tileWrapper = MapTileTone.tileWrapperFor(scheme.brightness);
    const radius = 20.0;
    final borderRadius = BorderRadius.circular(radius);

    final strip = Container(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        border: Border.all(color: roles.line),
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: borderRadius,
        border: Border.all(color: roles.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: ClipRRect(
        borderRadius: borderRadius,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: borderRadius,
            onTap: () {
              // Open on the directory's own area: the first saved place is the
              // corner the strip is already looking at. An empty preview passes
              // no focus and keeps the map's default view.
              final first = places.isEmpty ? null : places.first;
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => MapScreen(
                    tileProvider: tileProvider,
                    focus: first == null
                        ? null
                        : LatLng(first.latitude, first.longitude),
                    focusName: first?.name,
                  ),
                ),
              );
            },
            child: SizedBox(
              height: 164,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  IgnorePointer(
                    child: FlutterMap(
                      options: MapOptions(
                        initialCenter: center,
                        initialZoom: 11,
                        // The strip is a PREVIEW — no gestures: a drag inside a
                        // vertically scrolling list fights the list, and opening
                        // the full map is the way to look around.
                        interactionOptions: const InteractionOptions(
                          flags: InteractiveFlag.none,
                        ),
                        backgroundColor: roles.surface,
                      ),
                      children: [
                        if (tileProvider == null && NepalRoads.covers(center))
                          OfflineRoadLayer(
                            compact: true,
                            key: tileWrapper == null
                                ? null
                                : const ValueKey('places-map-tile-filter'),
                          )
                        else
                          TileLayer(
                            // Marked only when the dark tile tone is active: a test
                            // (and a reviewer) can tell a filtered strip from a raw
                            // one.
                            key: tileWrapper == null
                                ? null
                                : const ValueKey('places-map-tile-filter'),
                            // The SAME treatment the full Map screen uses. The strip
                            // is still the OSM tile source; only the per-tile colour
                            // changes, so a dark page does not get a cream road map.
                            tileBuilder: tileWrapper == null
                                ? null
                                : (context, tile, image) => tileWrapper(tile),
                            urlTemplate: tileProvider == null
                                ? 'https://tile.openstreetmap.org/{z}/{x}/{y}.png'
                                : null,
                            tileProvider: tileProvider,
                            userAgentPackageName: 'com.tbrnsb.daily_companion',
                          ),
                        MarkerLayer(
                          markers: [
                            for (final place in places)
                              Marker(
                                point: LatLng(place.latitude, place.longitude),
                                width: 32,
                                height: 32,
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: roles.primary,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: roles.bg,
                                      width: 2,
                                    ),
                                  ),
                                  child: Icon(
                                    PlaceIcons.resolve(place.icon),
                                    size: 16,
                                    color: roles.onPrimary,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const Positioned(bottom: 6, left: 6, child: RoadCredit()),
                  if (!dimmed)
                    Positioned(
                      bottom: 10,
                      right: 10,
                      child: IgnorePointer(
                        child: CircleAvatar(
                          radius: 17,
                          backgroundColor: roles.surface,
                          child: Icon(
                            Icons.open_in_full_rounded,
                            size: 17,
                            color: roles.text,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (!dimmed) return strip;
    return Opacity(
      key: const ValueKey('places-map-dimmed'),
      opacity: 0.45,
      child: strip,
    );
  }
}

class _LocationStatusPanel extends StatelessWidget {
  const _LocationStatusPanel({required this.provider});

  final LocationProvider provider;

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);
    final scheme = Theme.of(context).colorScheme;
    final hasFix = provider.currentPosition != null;

    return Container(
      key: const ValueKey('places-summary'),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: roles.line),
          bottom: BorderSide(color: roles.line),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
      child: hasFix
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    provider.currentLocationId == null
                        ? 'Outside saved zones'
                        : 'Within a saved zone',
                    style: AppType.rowTitle(scheme),
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  _FixLine(provider: provider),
                ],
              ),
            )
          : _LocationOffRow(provider: provider),
    );
  }
}

/// The no-fix state as one quiet row and one action.
///
/// It says only what is true and leaves the naming of the cause to the action:
/// `Location off` while the phone has not answered, `Locating…` while a read is
/// in flight. The route behind `Enable` fits the problem — the system's toggle
/// for a phone with location switched off, the app's own page for a permission
/// the app cannot re-ask for.
class _LocationOffRow extends StatelessWidget {
  const _LocationOffRow({required this.provider});

  final LocationProvider provider;

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);
    final locating = provider.status == LocationStatus.locating;

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Row(
        children: [
          Icon(Icons.my_location_rounded, size: 20, color: roles.sub),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              locating ? 'Locating…' : 'Location off',
              key: const ValueKey('location-off'),
              style: AppType.rowTitle(Theme.of(context).colorScheme),
            ),
          ),
          if (!locating) _EnableAction(provider: provider),
        ],
      ),
    );
  }
}

/// The Places "Enable" action, explained before the phone is asked.
///
/// The first tap in a session says what location is for and what it costs,
/// because the system prompt on the next tap cannot: it asks "allow?" without
/// ever saying "only on this phone, nothing uploaded". Continue runs the same
/// action as before; Not now runs nothing and is remembered for the session.
class _EnableAction extends StatelessWidget {
  const _EnableAction({required this.provider});

  final LocationProvider provider;

  Future<void> _enable(BuildContext context) async {
    if (!provider.locationPrimerShown) {
      provider.markLocationPrimerShown();
      final proceed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          key: const ValueKey('location-primer'),
          title: const Text('Use your location?'),
          content: const Text(
            'TBRN uses your location on this phone to show distances and '
            'check the destination of an active journey. The online map '
            'requests visible map tiles from OpenStreetMap.',
          ),
          actions: [
            TextButton(
              key: const ValueKey('location-primer-not-now'),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Not now'),
            ),
            TextButton(
              key: const ValueKey('location-primer-continue'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Continue'),
            ),
          ],
        ),
      );
      if (proceed != true || !context.mounted) return;
    }
    _run(context);
  }

  void _run(BuildContext context) {
    if (provider.needsSystemSettings) {
      if (provider.status == LocationStatus.serviceDisabled) {
        openLocationSettingsForLocation(context);
      } else {
        openAppSettingsForLocation(context);
      }
      return;
    }
    provider.updateCurrentPosition();
  }

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);

    return TextButton(
      key: const ValueKey('location-enable'),
      onPressed: () => _enable(context),
      style: TextButton.styleFrom(
        foregroundColor: roles.data,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: TextStyle(
          fontFamily: 'Bricolage',
          fontSize: 14,
          fontWeight: FontWeight.w600,
          fontVariations: const [FontVariation('wght', 600)],
          color: roles.data,
        ),
      ),
      child: const Text('Enable'),
    );
  }
}

/// How good and how old the fix every distance on this screen came from.
///
/// WHY IT IS ON THE PAGE AT ALL: one fix backs every number below it, and a
/// distance with no stated age is a distance the reader cannot judge. A fix
/// past [LocationProvider.staleFixAge] says so and offers the refresh instead
/// of presenting itself as current.
class _FixLine extends StatefulWidget {
  const _FixLine({required this.provider});

  final LocationProvider provider;

  @override
  State<_FixLine> createState() => _FixLineState();
}

class _FixLineState extends State<_FixLine> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    // THE ONLY WATCH OF THE CLOCK ON THIS SCREEN. Nothing else rebuilds:
    // the provider notifies after 50 m of movement, and a user standing
    // still never reaches it — so without this ticker a fix frozen at
    // "Updated just now" hours ago is exactly the dishonesty the line
    // exists to prevent.
    _ticker = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textStyle = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: colorScheme.onSurfaceVariant);

    return _value(textStyle);
  }

  Widget _value(TextStyle? textStyle) {
    // A caller only builds this row WITH a fix; a missing one is the
    // _LocationOffRow above, which owns the honest answer for that state.
    final position = widget.provider.currentPosition;
    if (position == null) return const SizedBox.shrink();

    // The accuracy rides along with the age on purpose: a fix from a minute
    // ago that is 300 m out is a worse answer than a five-minute-old fix that
    // is 10 m out, and neither fact means anything without the other.
    final accuracy = '±${position.accuracy.round()} m';

    if (widget.provider.isFixStale) {
      return Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: AppSpacing.xs,
        children: [
          // 48dp of hit area behind a compact label: the smallest tappable
          // thing on this screen is still as tall as the contract wants.
          SizedBox(
            height: 48,
            child: TextButton(
              key: const ValueKey('fix-line'),
              // A user action, so this is the one that may ask the phone —
              // never the screen's own opening.
              onPressed: () => widget.provider.updateCurrentPosition(),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
              ),
              child: const Text('Stale — refresh'),
            ),
          ),
          Text(accuracy, style: textStyle),
        ],
      );
    }

    return Text(
      '${_fixAge(position.timestamp)}. $accuracy',
      key: const ValueKey('fix-line'),
      style: textStyle,
    );
  }
}

/// `just now` under a minute, minutes under an hour, hours after that.
///
/// The shape the screen promises ("Updated just now", "Updated 2 min ago"),
/// with the smallest unit that still carries information: nobody needs
/// "Updated 0 min ago", and nobody can act on "Updated 7200 seconds ago".
String _fixAge(DateTime fixAt) {
  // The app clock (see LocationProvider.isFixStale): the same clock the
  // staleness answer reads, so the words and the button cannot disagree.
  final elapsed = clock.now().difference(fixAt);
  if (elapsed < const Duration(minutes: 1)) return 'Updated just now';
  final minutes = elapsed.inMinutes;
  if (minutes < 60) return 'Updated $minutes min ago';
  final hours = elapsed.inHours;
  if (hours < 24) return 'Updated $hours h ago';
  return 'Updated ${elapsed.inDays} d ago';
}

/// The one short fact under a place's name: what happened there.
///
/// Never ellipsized and never wrapped: the amount and the count are the point
/// of the line, and "9,495.0…" or a second line would hide the number the row
/// exists to state. The line scales down to fit instead. It says "earned" when
/// income is the larger side, so money arriving at the place is not reported as
/// money spent there. The last date sits under it, inside the same column, for
/// every text scale so the spend line keeps the full width of the row.
class _PlaceLedgerSubtext extends StatelessWidget {
  const _PlaceLedgerSubtext({
    required this.placeId,
    required this.stat,
    required this.currency,
  });

  final String placeId;
  final PlaceLedgerStat? stat;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);
    final style = TextStyle(
      fontFamily: 'Bricolage',
      fontSize: 12,
      fontWeight: FontWeight.w500,
      fontVariations: const [FontVariation('wght', 500)],
      fontFeatures: AppType.tabularFigures,
      color: roles.sub,
    );
    final current = stat;

    if (current == null || current.count == 0) {
      return FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(
          'No transactions yet',
          key: ValueKey<String>('place-ledger-none-$placeId'),
          maxLines: 1,
          softWrap: false,
          style: style,
        ),
      );
    }

    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text(
        _ledgerCountLine(current, currency),
        key: ValueKey<String>('place-ledger-count-$placeId'),
        maxLines: 1,
        softWrap: false,
        style: style,
      ),
    );
  }
}

String _ledgerCountLine(PlaceLedgerStat stat, String currency) {
  final noun = stat.count == 1 ? 'transaction' : 'transactions';
  final earned = stat.income > stat.spent;
  final amount = earned ? stat.income : stat.spent;
  final verb = earned ? 'earned' : 'spent';
  return '${stat.count} $noun, '
      '${AppFormat.money(amount, symbol: currency)} $verb';
}

String _ledgerLastLine(DateTime date) {
  final now = clock.now();
  final local = date.toLocal();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(local.year, local.month, local.day);
  final daysAgo = today.difference(day).inDays;

  if (daysAgo == 0) return 'Last entry today';
  if (daysAgo == 1) return 'Last entry yesterday';

  final label = AppFormat.dayMonth(local);
  return local.year == now.year
      ? 'Last entry · $label'
      : 'Last entry · $label, ${local.year}';
}

class _LocationRow extends StatelessWidget {
  const _LocationRow({
    super.key,
    required this.location,
    required this.stat,
    required this.currency,
  });

  final Location location;

  /// This place's slice of the one ledger built in the screen's build. Null
  /// when the place has no live transactions.
  final PlaceLedgerStat? stat;

  /// The currency prefix every amount on the screen uses.
  final String currency;

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);

    final lastDate = stat?.lastDate;

    final metaStyle = TextStyle(
      fontFamily: 'Bricolage',
      fontSize: 13,
      fontWeight: FontWeight.w500,
      fontVariations: const [FontVariation('wght', 500)],
      fontFeatures: AppType.tabularFigures,
      color: roles.sub,
    );

    // THE DATE SITS UNDER THE LEDGER LINE, ALWAYS. The right-hand column used
    // to take 104dp from the one line that carries the money; the amount now
    // gets the full width at every text scale, and the date reads as the
    // caption under it.
    final lastLine = lastDate == null
        ? null
        : Text(
            _ledgerLastLine(lastDate),
            key: ValueKey<String>('place-ledger-last-${location.id}'),
            maxLines: 1,
            softWrap: false,
            style: TextStyle(
              fontFamily: 'Bricolage',
              fontSize: 12,
              fontWeight: FontWeight.w500,
              fontVariations: const [FontVariation('wght', 500)],
              fontFeatures: AppType.tabularFigures,
              color: roles.sub,
            ),
          );

    return Material(
      // A flat row on the page, not a card: a place is an object, but a list
      // of places is a directory — boxing each one would make every entry a
      // destination of its own.
      type: MaterialType.transparency,
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => LocationDetailScreen(location: location),
          ),
        ),
        borderRadius: AppRadii.controlRadius,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 76),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // THE ICON ON ITS QUIET TILE: a 40dp surface2 square with the
              // place's own glyph in the page ink, as the board draws it.
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: roles.surface2,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  PlaceIcons.resolve(location.icon),
                  size: 20,
                  color: roles.text,
                ),
              ),
              if (location.pinned)
                const Icon(Icons.push_pin, size: 16, semanticLabel: 'Pinned'),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      location.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Bricolage',
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        fontVariations: const [FontVariation('wght', 600)],
                        color: roles.text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    _PlaceLedgerSubtext(
                      placeId: location.id,
                      stat: stat,
                      currency: currency,
                    ),
                    if (lastLine != null) ...[
                      const SizedBox(height: 2),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: lastLine,
                      ),
                    ],
                    if (location.radiusMeters !=
                        Location.defaultRadiusMeters) ...[
                      const SizedBox(height: 2),
                      Semantics(
                        container: true,
                        excludeSemantics: true,
                        label:
                            'Reminds within '
                            '${location.radiusMeters.round()} metres',
                        child: Text(
                          '${AppFormat.distance(location.radiusMeters)} radius',
                          key: ValueKey<String>('place-radius-${location.id}'),
                          style: metaStyle,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
            ],
          ),
        ),
      ),
    );
  }
}
