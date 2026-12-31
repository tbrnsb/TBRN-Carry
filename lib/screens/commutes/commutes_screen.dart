import 'package:daily_companion/widgets/edition.dart';
import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../models/commute.dart';
import '../../models/index.dart';
import '../../providers/journey_track_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/transaction_provider.dart';
import '../../services/commute_analysis.dart';
import '../../services/commute_provider.dart';
import '../../services/notification_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/design_roles.dart';
import '../../utils/format.dart';
import '../../widgets/widgets.dart';
import '../journeys/journey_detail_screen.dart';
import '../locations/add_location_screen.dart';
import 'commute_privacy_screen.dart';
import 'commute_widgets.dart';

void _message(BuildContext context, String message) =>
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));

void _openJourney(BuildContext context, Journey journey) =>
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => JourneyDetailScreen(journey: journey)),
    );

Future<void> showCommuteStart(BuildContext context, String routeId) async {
  final provider = context.read<CommuteProvider>();
  await provider.initialize();
  if (!context.mounted) return;
  final route = provider.routeById(routeId);
  if (route == null || !provider.usable(route)) {
    _message(context, 'Choose a route with two available saved places.');
    return;
  }
  if (provider.hasRunningJourney) {
    _message(context, 'Finish your current journey first.');
    return;
  }
  if (!provider.tracks.isLoaded) await provider.tracks.load();
  if (!context.mounted) return;
  var mode = CommuteRecordingMode.full;
  if (provider.referenceFor(routeId) != null) {
    final selected = await showModalBottomSheet<CommuteRecordingMode>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _RecordingChoice(),
    );
    if (selected == null || !context.mounted) return;
    mode = selected;
  }
  final locationAllowed = mode == CommuteRecordingMode.full
      ? await enableFullCommuteRecording(context)
      : await requestCommuteLocation(context);
  if (!locationAllowed || !context.mounted) return;
  final record = await provider.start(routeId, mode: mode);
  if (!context.mounted) return;
  if (record == null) {
    _message(context, 'Could not start this journey.');
  } else {
    _openJourney(context, record);
  }
}

class _RecordingChoice extends StatelessWidget {
  const _RecordingChoice();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: AppSpacing.screenPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Same route as last time?', style: theme.textTheme.titleLarge),
            const SizedBox(height: AppSpacing.md),
            const Text('Occasional location checks · reuse the reference map'),
            const SizedBox(height: AppSpacing.xs),
            AppButton.primary(
              label: 'Use usual route',
              icon: Icons.route_rounded,
              onPressed: () =>
                  Navigator.pop(context, CommuteRecordingMode.usual),
            ),
            const SizedBox(height: AppSpacing.md),
            const Text('Detailed GPS path · full stop detection'),
            const SizedBox(height: AppSpacing.xs),
            AppButton.secondary(
              label: 'Full recording',
              icon: Icons.gps_fixed_rounded,
              onPressed: () =>
                  Navigator.pop(context, CommuteRecordingMode.full),
            ),
          ],
        ),
      ),
    );
  }
}

void openCommutes(BuildContext context, {String? routeId}) =>
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => CommutesScreen(focusRouteId: routeId)),
    );

class CommutesScreen extends StatelessWidget {
  const CommutesScreen({super.key, this.focusRouteId});

  final String? focusRouteId;

  Future<void> _add(BuildContext context) async {
    final route = await Navigator.of(context).push<CommuteRoute>(
      MaterialPageRoute(builder: (_) => const _NewFavouriteRoute()),
    );
    if (route != null && context.mounted) {
      openCommutes(context, routeId: route.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<CommuteProvider>();
    final focus = provider.routeById(focusRouteId ?? '');
    if (focus != null) return _FavouriteRouteDetail(route: focus);
    final suggestions = provider.forgotten;
    void openPrivacy() => Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const CommutePrivacyScreen()));
    return Scaffold(
      appBar: AppBar(
        title: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: const Text('Favourite routes'),
        ),
        actions: [
          IconButton(
            tooltip: 'Commute privacy',
            onPressed: openPrivacy,
            icon: const Icon(Icons.shield_outlined),
          ),
          if (!isDaypass && provider.routes.isNotEmpty)
            IconButton(
              tooltip: 'Add favourite route',
              onPressed: () => _add(context),
              icon: const Icon(Icons.add_rounded),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: FilledButton.icon(
          onPressed: provider.ready ? () => _add(context) : null,
          icon: const Icon(Icons.add_rounded),
          label: const Text('Add a favourite route'),
        ),
      ),
      body: SafeArea(
        top: false,
        child: RefreshIndicator(
          onRefresh: provider.refreshBackground,
          child: ListView(
            padding: AppSpacing.screenPadding,
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              if (isDaypass) ...[
                Text(
                  'Ready to go?',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 12),
              ] else
                Text('Route index', style: AppType.screenTitleOf(context)),
              if (!provider.ready)
                const LinearProgressIndicator()
              else if (provider.routes.isEmpty) ...[
                const Text('Save a route between two places'),
                if (!isDaypass)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => _add(context),
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('Add a favourite route'),
                    ),
                  ),
              ] else ...[
                if (isDaypass) const SectionHeader('Saved routes'),
                for (final route in provider.routes)
                  CommuteRouteRow(route: route, showAsEntry: true),
              ],
              if (suggestions.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.lg),
                AppSection(
                  title: 'Suggested journeys',
                  children: [
                    for (final trip in suggestions)
                      _SuggestedJourney(suggestion: trip),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class CommuteRouteRow extends StatelessWidget {
  const CommuteRouteRow({
    super.key,
    required this.route,
    this.showAsEntry = false,
  });

  final CommuteRoute route;
  final bool showAsEntry;

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<CommuteProvider>();
    final usage = provider.predictionFor(route.id, clock.now());
    final usable = provider.usable(route);
    final roles = DesignRoles.of(context);
    final colors = Theme.of(context).colorScheme;
    if (showAsEntry) {
      final origin = provider.place(route.originId)?.name ?? route.originName;
      final destination =
          provider.place(route.destinationId)?.name ?? route.destinationName;
      final canStart = usable && !provider.hasRunningJourney;
      final meta = !usable
          ? 'Saved place unavailable'
          : usage == null
          ? route.methodAndVariant
          : '${route.methodAndVariant} · ${commuteDuration(usage.typical)} usual';
      void open() => openCommutes(context, routeId: route.id);
      if (isDaypass) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Material(
            color: colors.primaryContainer,
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ListTile(
                  onTap: open,
                  leading: Icon(
                    Icons.alt_route_rounded,
                    color: colors.onPrimaryContainer,
                  ),
                  title: Text(
                    destination,
                    style: Theme.of(context).textTheme.titleLarge
                        ?.copyWith(color: colors.onPrimaryContainer),
                  ),
                  subtitle: Text(
                    'From $origin',
                    style: TextStyle(color: colors.onPrimaryContainer),
                  ),
                  trailing: Icon(
                    Icons.chevron_right_rounded,
                    color: colors.onPrimaryContainer,
                  ),
                ),
                Divider(
                  height: 1,
                  color: colors.onPrimaryContainer.withValues(alpha: .2),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          meta,
                          style: TextStyle(color: colors.onPrimaryContainer),
                        ),
                      ),
                      FilledButton.icon(
                        key: ValueKey('commute-start-${route.id}'),
                        onPressed: canStart
                            ? () => showCommuteStart(context, route.id)
                            : null,
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: const Text('Start'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      }
      return Column(
        children: [
          ListTile(
            onTap: open,
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.route_outlined, color: colors.primary),
            title: Text('$origin → $destination'),
            subtitle: Text(meta),
            trailing: IconButton(
              key: ValueKey('commute-start-${route.id}'),
              tooltip: 'Start ${route.name}',
              onPressed: canStart
                  ? () => showCommuteStart(context, route.id)
                  : null,
              icon: const Icon(Icons.play_circle_outline_rounded),
            ),
          ),
          Divider(height: 1, color: roles.line),
        ],
      );
    }
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: () => openCommutes(context, routeId: route.id),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      RouteStrip(
                        origin:
                            provider.place(route.originId)?.name ??
                            route.originName,
                        destination:
                            provider.place(route.destinationId)?.name ??
                            route.destinationName,
                        color: roles.primary,
                        lineColor: roles.line,
                        hollowDestination: true,
                        dotDiameter: 7,
                        lineWidth: 2,
                      ),
                      const SizedBox(height: AppSpacing.xxs),
                      Text(
                        [
                          route.methodAndVariant,
                          if (!usable)
                            'Saved place unavailable'
                          else if (usage != null)
                            '${commuteDuration(usage.typical)} usual',
                        ].join(' · '),
                        style: AppType.meta(colors).copyWith(color: roles.sub),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            IconButton(
              key: ValueKey('commute-start-${route.id}'),
              tooltip: 'Start ${route.name}',
              onPressed: usable && !provider.hasRunningJourney
                  ? () => showCommuteStart(context, route.id)
                  : null,
              icon: const Icon(Icons.play_arrow_rounded),
            ),
          ],
        ),
        Divider(height: 1, color: roles.line),
      ],
    );
  }
}

class _NewFavouriteRoute extends StatefulWidget {
  const _NewFavouriteRoute();

  @override
  State<_NewFavouriteRoute> createState() => _NewFavouriteRouteState();
}

class _NewFavouriteRouteState extends State<_NewFavouriteRoute> {
  String? _origin;
  String? _destination;
  CommuteMethod _method = CommuteMethod.walk;
  final _variant = TextEditingController();
  var _saving = false;

  @override
  void dispose() {
    _variant.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final provider = context.read<CommuteProvider>();
    final origin = provider.place(_origin ?? '');
    final destination = provider.place(_destination ?? '');
    if (_saving ||
        origin == null ||
        destination == null ||
        origin.id == destination.id) {
      return;
    }
    setState(() => _saving = true);
    try {
      final route = await provider.addRoute(
        origin: origin,
        destination: destination,
        method: _method,
        variant: _variant.text,
      );
      if (mounted) Navigator.pop(context, route);
    } on StateError catch (error) {
      if (mounted) _message(context, error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<CommuteProvider>();
    final places = provider.locations.locations;
    final hasEnough = places.length >= 2;
    final origin = provider.place(_origin ?? '');
    final destination = provider.place(_destination ?? '');
    return Scaffold(
      appBar: AppBar(title: const Text('New favourite route')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: AppSpacing.screenPadding,
          children: [
            if (hasEnough) ...[
              _PlaceField(
                label: 'From',
                places: places,
                selected: origin?.id,
                onChanged: (id) => setState(() => _origin = id),
              ),
              const SizedBox(height: AppSpacing.sm),
              _PlaceField(
                label: 'To',
                places: places,
                selected: destination?.id,
                onChanged: (id) => setState(() => _destination = id),
              ),
              if (origin != null && origin.id == destination?.id)
                const Padding(
                  padding: EdgeInsets.only(top: AppSpacing.xs),
                  child: Text('Choose different places for From and To.'),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed:
                      origin == null ||
                          destination == null ||
                          origin.id == destination.id
                      ? null
                      : () => setState(() {
                          final previous = _origin;
                          _origin = _destination;
                          _destination = previous;
                        }),
                  label: const Text('Reverse direction'),
                  icon: const Icon(Icons.swap_vert_rounded),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              DropdownButtonFormField<CommuteMethod>(
                initialValue: _method,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Travel method'),
                items: [
                  for (final method in CommuteMethod.values)
                    DropdownMenuItem(value: method, child: Text(method.label)),
                ],
                onChanged: (method) {
                  if (method != null) setState(() => _method = method);
                },
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: _variant,
                maxLength: 40,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Route variant (optional)',
                  hintText: 'Via the park',
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              AppButton.primary(
                label: 'Save route',
                onPressed:
                    !_saving &&
                        origin != null &&
                        destination != null &&
                        origin.id != destination.id
                    ? _save
                    : null,
              ),
            ] else ...[
              const Text('Add two saved places to create a route.'),
              const SizedBox(height: AppSpacing.md),
            ],
            AppButton.tertiary(
              label: 'Add a saved place',
              icon: Icons.add_location_alt_outlined,
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const AddLocationScreen()),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlaceField extends StatelessWidget {
  const _PlaceField({
    required this.label,
    required this.places,
    required this.selected,
    required this.onChanged,
  });
  final String label;
  final List<Location> places;
  final String? selected;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
    key: ValueKey('$label-$selected'),
    initialValue: selected,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final place in places)
        DropdownMenuItem(
          value: place.id,
          child: Text(place.name, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: onChanged,
  );
}

class _FavouriteRouteDetail extends StatelessWidget {
  const _FavouriteRouteDetail({required this.route});
  final CommuteRoute route;

  Future<void> _setArrival(
    BuildContext context,
    CommuteProvider provider,
  ) async {
    final now = clock.now();
    final initial = route.arrivalAt?.isAfter(now) == true
        ? route.arrivalAt!
        : now;
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
    );
    if (date == null || !context.mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (time == null || !context.mounted) return;
    final arrival = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    final set = await provider.setDesiredArrival(route.id, arrival);
    if (!set || !context.mounted) {
      if (context.mounted) {
        _message(context, 'Choose an arrival with a departure still ahead.');
      }
      return;
    }
    final allowed = await NotificationService.ensurePermission();
    if (context.mounted && !allowed) {
      _message(context, 'Departure reminder saved in the app.');
    }
  }

  Future<void> _remove(BuildContext context, CommuteProvider provider) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Remove favourite route?'),
        content: const Text('Recorded journeys stay in the Trips log.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await provider.removeRoute(route.id);
      if (context.mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<CommuteProvider>();
    final now = clock.now();
    final prediction = provider.predictionFor(route.id, now);
    final departure = route.departureAt;
    final arrival = route.arrivalAt;
    final roles = DesignRoles.of(context);
    final colors = Theme.of(context).colorScheme;
    final history = provider.historyFor(route.id);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Favourite route'),
        actions: [
          PopupMenuButton<String>(
            onSelected: (action) {
              if (action == 'widget') provider.setWidgetRoute(route.id);
              if (action == 'remove') _remove(context, provider);
            },
            itemBuilder: (_) => [
              if (provider.usable(route))
                const PopupMenuItem(
                  value: 'widget',
                  child: Text('Show in commute widget'),
                ),
              const PopupMenuItem(
                value: 'remove',
                child: Text('Remove favourite'),
              ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: AppSpacing.screenPadding,
          children: [
            RouteStrip(
              origin: provider.place(route.originId)?.name ?? route.originName,
              destination:
                  provider.place(route.destinationId)?.name ??
                  route.destinationName,
              color: roles.primary,
              lineColor: roles.line,
              hollowDestination: true,
              dotDiameter: 9,
              lineWidth: 2,
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              route.methodAndVariant,
              style: AppType.meta(colors).copyWith(color: roles.sub),
            ),
            const SizedBox(height: AppSpacing.md),
            AppButton.primary(
              label: 'Start journey',
              icon: Icons.play_arrow_rounded,
              onPressed: provider.usable(route) && !provider.hasRunningJourney
                  ? () => showCommuteStart(context, route.id)
                  : null,
            ),
            if (!provider.usable(route))
              const Padding(
                padding: EdgeInsets.only(top: AppSpacing.xs),
                child: Text('A saved place is unavailable.'),
              ),
            const SizedBox(height: AppSpacing.lg),
            AppSection(
              title: 'Travel times',
              children: [
                if (prediction == null)
                  const Text(
                    'Typical times appear after three comparable journeys.',
                  )
                else ...[
                  CommuteFact(
                    label: 'Usual',
                    value: commuteDuration(prediction.typical),
                  ),
                  CommuteFact(
                    label: 'Fastest',
                    value: commuteDuration(prediction.fastest),
                  ),
                  CommuteFact(
                    label: 'Previous',
                    value: commuteDuration(prediction.previous),
                  ),
                ],
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            AppSection(
              title: 'Departure reminder',
              children: [
                if (departure != null && arrival != null) ...[
                  CommuteFact(
                    label: departure.isBefore(now) && arrival.isAfter(now)
                        ? 'Leave now'
                        : 'Suggested departure',
                    value: DateFormat('EEE, MMM d · h:mm a').format(departure),
                  ),
                  CommuteFact(
                    label: 'Arrive by',
                    value: DateFormat('EEE, MMM d · h:mm a').format(arrival),
                  ),
                ],
                Wrap(
                  spacing: AppSpacing.xs,
                  children: [
                    AppButton.secondary(
                      label: arrival == null
                          ? 'Set arrival time'
                          : 'Edit arrival time',
                      icon: Icons.schedule_rounded,
                      onPressed: prediction == null || !provider.usable(route)
                          ? null
                          : () => _setArrival(context, provider),
                    ),
                    if (arrival != null)
                      AppButton.tertiary(
                        label: 'Remove reminder',
                        onPressed: () =>
                            provider.setDesiredArrival(route.id, null),
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            AppSection(
              title: 'Journey history',
              children: [
                if (history.isEmpty)
                  const Text('No journeys for this route yet.'),
                for (final journey in history) _HistoryRow(journey: journey),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({required this.journey});
  final Journey journey;

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<CommuteProvider>();
    final ledger = context.watch<TransactionProvider?>();
    final settings = context.watch<SettingsProvider?>();
    final track = context.select<JourneyTrackProvider?, JourneyTrack?>(
      (tracks) => (tracks ?? provider.tracks).trackFor(journey.id),
    );
    final seconds =
        journey.endTime?.difference(journey.startTime) ?? Duration.zero;
    final stopped = commuteStoppedTime(journey);
    final spend = ledger?.tripSpendForJourney(journey.id) ?? 0;
    final mode = journey.commute?.mode;
    final roles = DesignRoles.of(context);
    return Column(
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(
            DateFormat('EEE, MMM d · h:mm a').format(journey.startTime),
          ),
          subtitle: Text(
            [
              if (mode == CommuteRecordingMode.estimated)
                'Estimated ${commuteDuration(seconds)}'
              else
                commuteDuration(seconds),
              if (stopped > Duration.zero)
                '${commuteDuration(stopped)} stopped',
              if (track != null && !track.isEmpty)
                '${track.distanceText}${mode == CommuteRecordingMode.switched ? ' recorded' : ''}',
              if (spend != 0)
                AppFormat.money(
                  spend,
                  symbol: settings?.currency.symbol ?? AppFormat.rupeeSymbol,
                ),
            ].join(' · '),
          ),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => _openJourney(context, journey),
        ),
        Divider(height: 1, color: roles.line),
      ],
    );
  }
}

class _SuggestedJourney extends StatelessWidget {
  const _SuggestedJourney({required this.suggestion});
  final ForgottenCommute suggestion;

  Future<void> _save(BuildContext context) async {
    final provider = context.read<CommuteProvider>();
    final saved = await provider.saveForgotten(suggestion);
    if (!context.mounted) return;
    if (saved == null) {
      _message(context, 'Could not save this suggestion.');
    } else {
      _openJourney(context, saved);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.read<CommuteProvider>();
    final route = suggestion.routes.first;
    final format = DateFormat('MMM d · h:mm a');
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Did you travel from ${route.originName} to ${route.destinationName}?',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          CommuteFact(
            label: 'Left around',
            value: format.format(suggestion.leftAt),
          ),
          CommuteFact(
            label: 'Arrived around',
            value: format.format(suggestion.arrivedAt),
          ),
          CommuteFact(
            label: 'Estimated duration',
            value: commuteDuration(
              suggestion.arrivedAt.difference(suggestion.leftAt),
            ),
          ),
          Wrap(
            spacing: AppSpacing.xs,
            children: [
              AppButton.primary(
                label: 'Save',
                onPressed: () {
                  if (suggestion.routes.length == 1) {
                    _save(context);
                  } else {
                    _edit(context);
                  }
                },
              ),
              AppButton.tertiary(
                label: 'Edit',
                onPressed: () => _edit(context),
              ),
              AppButton.tertiary(
                label: 'Dismiss',
                onPressed: () => provider.dismissForgotten(suggestion),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _edit(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => _EditSuggestedJourney(suggestion: suggestion),
    ),
  );
}

class _EditSuggestedJourney extends StatefulWidget {
  const _EditSuggestedJourney({required this.suggestion});
  final ForgottenCommute suggestion;

  @override
  State<_EditSuggestedJourney> createState() => _EditSuggestedJourneyState();
}

class _EditSuggestedJourneyState extends State<_EditSuggestedJourney> {
  late DateTime _left = widget.suggestion.leftAt;
  late DateTime _arrived = widget.suggestion.arrivedAt;
  late String _route = widget.suggestion.routes.first.id;
  var _saving = false;

  Future<void> _pick({required bool departure}) async {
    final current = departure ? _left : _arrived;
    final now = clock.now();
    final day = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: now.subtract(commuteVisitRetention),
      lastDate: now,
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
    );
    if (time == null || !mounted) return;
    final next = DateTime(day.year, day.month, day.day, time.hour, time.minute);
    setState(() {
      if (departure) {
        _left = next;
      } else {
        _arrived = next;
      }
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final provider = context.read<CommuteProvider>();
    final journey = await provider.saveForgotten(
      widget.suggestion,
      routeId: _route,
      leftAt: _left,
      arrivedAt: _arrived,
    );
    if (!mounted) return;
    if (journey == null) {
      setState(() => _saving = false);
      _message(context, 'Check the times and try again.');
    } else {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => JourneyDetailScreen(journey: journey),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final choices = widget.suggestion.routes;
    final format = DateFormat('EEE, MMM d · h:mm a');
    final valid = _arrived.isAfter(_left) && !_arrived.isAfter(clock.now());
    return Scaffold(
      appBar: AppBar(title: const Text('Estimated journey')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: AppSpacing.screenPadding,
          children: [
            Text(
              choices.first.name,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: AppSpacing.md),
            if (choices.length > 1)
              DropdownButtonFormField<String>(
                initialValue: _route,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Travel method and route',
                ),
                items: [
                  for (final choice in choices)
                    DropdownMenuItem(
                      value: choice.id,
                      child: Text(choice.methodAndVariant),
                    ),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _route = value);
                },
              ),
            const SizedBox(height: AppSpacing.md),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Left around'),
              subtitle: Text(format.format(_left)),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () => _pick(departure: true),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Arrived around'),
              subtitle: Text(format.format(_arrived)),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () => _pick(departure: false),
            ),
            if (!valid)
              const Text('Arrival must follow departure and be in the past.'),
            const SizedBox(height: AppSpacing.md),
            AppButton.primary(
              label: 'Save estimated journey',
              onPressed: valid && !_saving ? _save : null,
            ),
          ],
        ),
      ),
    );
  }
}
