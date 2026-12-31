import 'package:daily_companion/widgets/tab_add_button.dart';
import 'package:daily_companion/services/app_haptics.dart';
import 'package:daily_companion/utils/civil_calendar.dart';
import 'package:animations/animations.dart';
import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:daily_companion/providers/journey_track_provider.dart';

import 'journey_summary_sheet.dart';

import 'package:daily_companion/models/commute.dart';
import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/commutes/commutes_screen.dart';
import 'package:daily_companion/screens/journeys/add_journey_screen.dart';
import 'package:daily_companion/screens/journeys/journey_detail_screen.dart';
import 'package:daily_companion/screens/journeys/journey_detail_sheets.dart';
import 'package:daily_companion/screens/journeys/heading_home_sheet.dart';
import 'package:daily_companion/screens/locations/add_location_screen.dart';
import 'package:daily_companion/services/commute_provider.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/theme/design_roles.dart';
import 'package:daily_companion/tutorial/tutorial_controller.dart';
import 'package:daily_companion/tutorial/tutorial_target.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/widgets/photo_thumbnail.dart';
import 'package:daily_companion/widgets/widgets.dart';

class JourneysScreen extends StatefulWidget {
  const JourneysScreen({super.key});

  @override
  State<JourneysScreen> createState() => _JourneysScreenState();
}

class _JourneysScreenState extends State<JourneysScreen> {
  /// The month the shared log describes. Not editable here any more — the
  /// calendar in the app bar owns month navigation now — so it is just "now",
  /// stated once instead of at every use.
  final DateTime _timelineMonth = clock.now();
  final _history = TextEditingController();

  @override
  void dispose() {
    _history.dispose();
    super.dispose();
  }

  /// The saved-place hint's dismissal, mirrored from [SettingsProvider] into
  /// state so it hides on the very tap that dismisses it, before the async
  /// write lands. The provider holds the persisted fact — the one that must
  /// survive a relaunch — and this local field holds the same fact as of this
  /// State's lifetime. The hint is hidden when EITHER says dismissed: the
  /// mirror alone reset on a fresh State and resurrected the hint on every
  /// relaunch, because the persisted flag was never read.
  bool _savedPlaceNoticeDismissed = false;

  /// The persisted dismissal, read so the screen rebuilds when it changes.
  ///
  /// Optional: a screen rendered without [SettingsProvider] (a bare test
  /// harness) still works, and simply behaves as if never dismissed.
  bool _persistedNoticeDismissed(BuildContext context) {
    try {
      return context.select<SettingsProvider, bool>(
        (settings) => settings.savedPlaceNoticeDismissed,
      );
    } on ProviderNotFoundException {
      return false;
    }
  }

  /// A provider the screen can work without.
  ///
  /// Trips states the spent amount when the ledger provider is in the tree, and
  /// shows zero when a harness does not provide one. A list that refused to
  /// render without the money provider would be worse than a list stating the
  /// amount it knows.
  T? _optional<T>(BuildContext context) {
    try {
      return context.watch<T>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  Future<void> _dismissSavedPlaceNotice() async {
    setState(() => _savedPlaceNoticeDismissed = true);
    await context.read<SettingsProvider>().dismissSavedPlaceNotice();
  }

  void _openDetail(BuildContext context, Journey journey) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => JourneyDetailScreen(journey: journey)),
    );
  }

  /// Whether [hero]'s destination has no saved place to arrive at.
  ///
  /// The same name match `LocationProvider.getGeofenceAlertForJourney` uses
  /// for the arrival reminder (an equal name, or a destination that contains
  /// the place's name), read here only to decide whether the one-line hint is
  /// worth showing. No write, no provider change: the hint is a sentence with
  /// a route into Add place.
  bool _destinationHasNoPlace(LocationProvider locations, Journey? hero) {
    if (hero == null) return false;
    final target = hero.destination.trim();
    if (target.isEmpty) return false;
    return !locations.locations.any(
      (place) =>
          place.name.toLowerCase() == target.toLowerCase() ||
          target.toLowerCase().contains(place.name.toLowerCase()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final journeyProvider = context.watch<JourneyProvider>();
    final locationProvider = context.watch<LocationProvider>();
    final transactions = _optional<TransactionProvider>(context);
    final checklists = _optional<ChecklistProvider>(context);
    final settings = _optional<SettingsProvider>(context);
    final commutes = _optional<CommuteProvider>(context);
    final favouriteRoutes = commutes?.routes ?? const <CommuteRoute>[];
    final forgotten = commutes?.forgotten.length ?? 0;
    final currency = settings?.currency.symbol ?? AppFormat.rupeeSymbol;

    // The hero is the RUNNING trip and nothing else. `activeJourney` falls
    // back to the next upcoming trip when nothing is running, and dressing
    // a future trip as the live one is how "Active" stopped meaning active.
    final heroCandidate = journeyProvider.activeJourney;
    final hero = heroCandidate?.status == JourneyStatus.active
        ? heroCandidate
        : null;

    // ONLY a draft with nothing typed may be hidden. A draft with content is
    // the user's work: it is listed, and the only ways out of it are Continue
    // and the overflow's Discard.
    final drafts = journeyProvider.drafts
        .where(
          (draft) =>
              !draft.isEmptyDraft ||
              (checklists?.getChecklistsForJourney(draft.id).isNotEmpty ??
                  false),
        )
        .toList();
    // PLANS FOR LATER are their own group at the top: a trip that has not
    // started yet is not a month's history, and a month group that mixed it
    // with trips that already happened read as if it had been taken.
    final upcoming =
        journeyProvider.journeys
            .where(
              (journey) =>
                  journey.id != hero?.id &&
                  journey.status == JourneyStatus.upcoming,
            )
            .toList()
          ..sort((a, b) => a.startTime.compareTo(b.startTime));
    final upcomingIds = upcoming.map((journey) => journey.id).toSet();
    final past = journeyProvider.journeys
        .where(
          (journey) =>
              journey.id != hero?.id && !upcomingIds.contains(journey.id),
        )
        .toList();
    final query = _history.text.trim().toLowerCase();
    final terms = query.split(RegExp(r'\s+'));
    final matches = query.isEmpty
        ? past
        : past.where((trip) {
            final route = [
              trip.customTitle,
              trip.origin,
              trip.destination,
              for (final stop in trip.stops) stop.name,
            ].join(' ').toLowerCase();
            return terms.every(route.contains);
          }).toList();
    final commuteHistory = matches
        .where((journey) => journey.commute != null)
        .toList();
    final groups = _monthGroups(
      matches.where((journey) => journey.commute == null).toList(),
    );

    final showSavedPlaceHint =
        _destinationHasNoPlace(locationProvider, hero) &&
        !(_savedPlaceNoticeDismissed || _persistedNoticeDismissed(context));

    double spentOf(Journey journey) =>
        transactions?.tripSpendForJourney(journey.id) ?? 0;

    // The SAME answer the widget and the trip screen read, with items in the
    // list as the condition: an empty pack has nothing to report.
    PackProgress? packProgressOf(Journey journey) {
      final progress = checklists?.packProgressFor(journey.id);
      if (progress == null || progress.total == 0) return null;
      return progress;
    }

    String? packLabelOf(Journey journey) {
      final progress = packProgressOf(journey);
      if (progress == null) return null;
      return 'Pack ${progress.packed}/${progress.total}';
    }

    // The empty state's hint chips: places the user already saved, freshest
    // first. Three at most — a suggestion row, not a second place list.
    final recentPlaces = ([
      ...locationProvider.locations,
    ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt))).take(3).toList();

    final add = FloatingActionButton(
      key: const ValueKey('journeys-add'),
      tooltip: 'New journey',
      shape: const CircleBorder(),
      onPressed: () => _openEditor(context),
      child: const AddMark(Icons.route_outlined),
    );
    final draftsFirst =
        drafts.isNotEmpty &&
        hero == null &&
        favouriteRoutes.isEmpty &&
        forgotten == 0;
    final completed = past.where((journey) => journey.completed).length;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 72,
        title: AppType.tabTitle(context, 'Trips'),
        actions: [
          IconButton(
            tooltip: 'Share journey log',
            onPressed: () async {
              final trips = [?hero, ...matches];
              final choice = await showModalBottomSheet<int>(
                context: context,
                showDragHandle: true,
                useSafeArea: true,
                builder: (ctx) => ListView.builder(
                  shrinkWrap: true,
                  itemCount: trips.length + 2,
                  itemBuilder: (_, i) {
                    if (i == 0) {
                      return ListTile(
                        title: Text(
                          'Share',
                          style: Theme.of(ctx).textTheme.headlineSmall,
                        ),
                      );
                    }
                    if (i == 1) {
                      return ListTile(
                        leading: const Icon(Icons.notes_rounded),
                        title: const Text('Share journey log'),
                        subtitle: const Text('Text summary'),
                        onTap: () => Navigator.pop(ctx, -1),
                      );
                    }
                    final trip = trips[i - 2];
                    return ListTile(
                      leading: const Icon(Icons.collections_outlined),
                      title: Text(
                        trip.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '${CivilCalendar.display.format(trip.startTime)} · Create a journey card',
                      ),
                      onTap: () => Navigator.pop(ctx, i - 2),
                    );
                  },
                ),
              );
              if (choice == null || !context.mounted) return;
              if (choice < 0) {
                await _shareJourneys(journeyProvider, commutes);
                return;
              }
              final trip = trips[choice];
              await showJourneySummarySheet(
                context,
                journey: trip,
                track: context.read<JourneyTrackProvider?>()?.trackFor(trip.id),
                pack: packProgressOf(trip),
              );
            },
            icon: const Icon(Icons.ios_share_rounded),
          ),
          // Stats is a fact about the WHOLE list, so it belongs above it and
          // not as a link printed under the last row.
          PopupMenuButton<String>(
            key: const ValueKey('journeys-overflow'),
            tooltip: 'More options',
            onSelected: (value) {
              if (value == 'stats') {
                AppHaptics.tap();
                JourneyStatSheet.show(context, JourneyStat.trips);
              } else if (value == 'favourites') {
                openCommutes(context);
              }
            },
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: 'stats',
                child: Text('Stats', key: ValueKey('journeys-stats')),
              ),
              if (commutes != null)
                const PopupMenuItem(
                  value: 'favourites',
                  child: Text('Favourite routes'),
                ),
            ],
          ),
          const AppGearButton(),
        ],
      ),
      floatingActionButton: add,
      body: RefreshIndicator(
        onRefresh: journeyProvider.loadJourneys,
        child: ListView(
          padding: draftsFirst
              ? AppSpacing.screenPaddingWithFab.copyWith(top: 0)
              : AppSpacing.screenPaddingWithFab,
          children: [
            // READING ORDER: the running trip first, then the plans, then the
            // months. Searching history always leaves the live trip in reach.
            if (hero != null)
              ActiveJourneyCard(
                key: const ValueKey('active-journey-hero'),
                journey: hero,
                spent: spentOf(hero),
                currencySymbol: currency,
                packLabel: packLabelOf(hero),
                onOpen: () => _openDetail(context, hero),
                onHeadingHome: () => HeadingHomeSheet.show(context, hero),
                onComplete: () =>
                    context.read<JourneyProvider>().completeJourney(hero.id),
              ),

            // ONE line of advice under the card it belongs to, with the one
            // action that fixes it. The same dismissal the alert card had:
            // advice the user cannot move past is a nag.
            if (showSavedPlaceHint && hero != null) ...[
              const SizedBox(height: AppSpacing.xxs),
              _SavedPlaceHint(
                journey: hero,
                onDismiss: _dismissSavedPlaceNotice,
              ),
            ],

            if (favouriteRoutes.isNotEmpty || forgotten > 0) ...[
              if (hero != null && !showSavedPlaceHint)
                const SizedBox(height: AppSpacing.sm),
              AppSection(
                title: 'Favourite routes',
                trailing: TextButton(
                  onPressed: () => openCommutes(context),
                  child: const Text('See all'),
                ),
                children: [
                  for (final route in favouriteRoutes.take(3))
                    CommuteRouteRow(key: ValueKey(route.id), route: route),
                  if (forgotten > 0)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        forgotten == 1
                            ? 'Review 1 suggested journey'
                            : 'Review $forgotten suggested journeys',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => openCommutes(context),
                    ),
                ],
              ),
            ],

            if (drafts.isNotEmpty) ...[
              if (!draftsFirst) const SizedBox(height: AppSpacing.xs),
              _DraftsSection(
                drafts: drafts,
                onOpen: (draft) => _openEditor(context, draft: draft),
              ),
            ],

            // Plans first, then the months. The group is keyed so a test (and
            // a future screen) can find the one place upcoming trips live.
            if (upcoming.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.lg),
              AppSection(
                key: const ValueKey('journey-upcoming'),
                title: 'Upcoming',
                children: [
                  for (var i = 0; i < upcoming.length; i++) ...[
                    if (i > 0) const SizedBox(height: AppSpacing.xs),
                    // The tour teaches the FIRST upcoming trip only; later
                    // cards are ordinary.
                    if (i == 0)
                      TutorialTarget(
                        name: 'journeys.upcomingCard',
                        child: _UpcomingTripCard(
                          key: ValueKey<String>(upcoming[i].id),
                          journey: upcoming[i],
                          packProgress: packProgressOf(upcoming[i]),
                          isNext: true,
                          onOpened: () =>
                              TutorialController.maybeOf(context)
                                  ?.signal('journey.opened'),
                        ),
                      )
                    else
                      _UpcomingTripCard(
                        key: ValueKey<String>(upcoming[i].id),
                        journey: upcoming[i],
                        packProgress: packProgressOf(upcoming[i]),
                      ),
                  ],
                ],
              ),
            ],

            if (past.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.lg),
              TextField(
                key: const ValueKey('search-trip-history'),
                controller: _history,
                onChanged: (_) => setState(() {}),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Search past trips by place or title',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _history.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear trip search',
                          onPressed: () => setState(_history.clear),
                          icon: const Icon(Icons.close_rounded),
                        ),
                ),
              ),
              if (matches.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Text('No past trips match your search.'),
                ),
            ],
            if (completed > 0)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey('journeys-history-summary'),
                  onPressed: () =>
                      JourneyStatSheet.show(context, JourneyStat.trips),
                  icon: const Icon(Icons.bar_chart_rounded, size: 20),
                  label: Text(
                    completed == 1
                        ? '1 completed trip'
                        : '$completed completed trips',
                  ),
                ),
              ),
            if (commuteHistory.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.xs),
              AppSection(
                title: 'Commute history',
                children: [
                  for (final journey in commuteHistory) ...[
                    _JourneyCard(
                      key: ValueKey<String>(journey.id),
                      journey: journey,
                      spent: spentOf(journey),
                      currency: currency,
                      packProgress: packProgressOf(journey),
                    ),
                    if (journey != commuteHistory.last)
                      const Divider(height: 1),
                  ],
                ],
              ),
            ],

            for (final group in groups) ...[
              const SizedBox(height: AppSpacing.lg),
              AppSection(
                key: ValueKey(
                  'journey-month-${group.month.year}-${group.month.month}',
                ),
                title: CivilCalendar.display.range(group.month),
                trailing: _MonthSummary(
                  key: ValueKey(
                    'journey-month-summary-${group.month.year}-'
                    '${group.month.month}',
                  ),
                  trips: group.journeys.length,
                  total: group.journeys.fold<double>(
                    0,
                    (sum, journey) => sum + spentOf(journey),
                  ),
                  currency: currency,
                ),
                children: [
                  for (var i = 0; i < group.journeys.length; i++) ...[
                    if (i > 0) const Divider(height: 1),
                    _JourneyCard(
                      key: ValueKey<String>(group.journeys[i].id),
                      journey: group.journeys[i],
                      spent: spentOf(group.journeys[i]),
                      currency: currency,
                      packProgress: packProgressOf(group.journeys[i]),
                    ),
                  ],
                ],
              ),
            ],

            // A list holding only plans still says that no journey has
            // happened. The card is the way in, not a description of the
            // empty slot.
            if (journeyProvider.journeys.isEmpty && drafts.isEmpty) ...[
              const SizedBox(height: AppSpacing.xl),
              _EmptyTripsCard(
                places: recentPlaces,
                onPlan: () => _openEditor(context),
                onPlace: (place) =>
                    _openEditor(context, destinationPlace: place),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// The list's months, newest first, with each month's trips newest first.
  ///
  /// A month is the one group a trip always has without asking a question:
  /// nothing here has to be labelled "past" or "upcoming".
  List<({DateTime month, List<Journey> journeys})> _monthGroups(
    List<Journey> journeys,
  ) {
    final byMonth = <DateTime, List<Journey>>{};
    for (final journey in journeys) {
      final month = CivilCalendar.display.window(journey.startTime).start;
      byMonth.putIfAbsent(month, () => []).add(journey);
    }
    final months = byMonth.keys.toList()..sort((a, b) => b.compareTo(a));
    return [
      for (final month in months)
        (
          month: month,
          journeys: byMonth[month]!
            ..sort((a, b) => b.startTime.compareTo(a.startTime)),
        ),
    ];
  }

  /// True while a draft is being created and the editor pushed.
  ///
  /// A double tap on the add button used to be harmless when the form was
  /// inline. Now it would create two records and push two editors.
  bool _openingEditor = false;

  /// Opens the editor for a new plan or an existing draft.
  ///
  /// A NEW draft is created HERE, before the route is pushed, rather than in
  /// the editor's `initState`. That keeps the write on the tap that asked for
  /// it: the editor then always receives a real record, and a screen that is
  /// opened without one (a direct construction, a restored route) still has
  /// its own fallback.
  Future<void> _openEditor(
    BuildContext context, {
    Journey? draft,
    Location? destinationPlace,
  }) async {
    if (_openingEditor) return;
    _openingEditor = true;
    final journeys = context.read<JourneyProvider>();
    try {
      final locations = context.read<LocationProvider?>();
      final currentId = locations?.currentLocationId;
      final currentPlace = currentId == null
          ? null
          : locations?.getLocationById(currentId);
      final record =
          draft ??
          await journeys.createDraft(
            originPlace: currentPlace,
            destinationPlace: destinationPlace,
          );
      if (!context.mounted) return;
      await _editDraft(context, record);
    } finally {
      _openingEditor = false;
    }
  }

  Future<void> _editDraft(BuildContext context, Journey draft) async {
    final saved = await Navigator.of(context).push<Journey>(
      MaterialPageRoute(builder: (_) => AddJourneyScreen(draft: draft)),
    );
    if (saved == null ||
        !context.mounted ||
        saved.status != JourneyStatus.active) {
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => JourneyDetailScreen(journey: saved)),
    );
  }

  Future<void> _shareJourneys(
    JourneyProvider provider,
    CommuteProvider? commutes,
  ) async {
    bool hideRoute(Journey journey) =>
        journey.commute != null && (commutes?.hideSharedEndpoints ?? true);
    final trips =
        provider.journeys.where((j) => j.completed || j.isRunning).toList()
          ..sort((a, b) => b.startTime.compareTo(a.startTime));
    if (trips.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Start a journey to share a log.')),
      );
      return;
    }
    final selected = {
      for (final t in trips)
        if (CivilCalendar.display.sameMonth(t.startTime, _timelineMonth)) t.id,
    };
    var notes = false;
    final approved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, redraw) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(ctx).height * .73,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Share journey log',
                    style: Theme.of(ctx).textTheme.headlineSmall,
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${selected.length} of ${trips.length} trips',
                        ),
                      ),
                      TextButton(
                        onPressed: () => redraw(() {
                          if (selected.length == trips.length) {
                            selected.clear();
                          } else {
                            selected.addAll(trips.map((t) => t.id));
                          }
                        }),
                        child: Text(
                          selected.length == trips.length
                              ? 'Clear all'
                              : 'Select all',
                        ),
                      ),
                    ],
                  ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: trips.length,
                      itemBuilder: (_, i) {
                        final trip = trips[i];
                        return CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          value: selected.contains(trip.id),
                          onChanged: (v) => redraw(() {
                            if (v == true) {
                              selected.add(trip.id);
                            } else {
                              selected.remove(trip.id);
                            }
                          }),
                          title: Text(
                            hideRoute(trip)
                                ? 'Commute'
                                : journeyRouteTitle(trip),
                          ),
                          subtitle: Text(
                            '${AppFormat.shortDate(trip.startTime)} · ${trip.durationText}',
                          ),
                        );
                      },
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Include trip notes'),
                    value: notes,
                    onChanged: (v) => redraw(() => notes = v),
                  ),
                  FilledButton.icon(
                    onPressed: selected.isEmpty
                        ? null
                        : () => Navigator.pop(ctx, true),
                    icon: const Icon(Icons.ios_share_rounded),
                    label: const Text('Share selected trips'),
                  ),
                  const SizedBox(height: 12),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (approved != true || !mounted) return;
    final chosen = trips.where((t) => selected.contains(t.id)).toList();
    final lines = <String>[
      'JOURNEY LOG   /   ${chosen.length} ${chosen.length == 1 ? "TRIP" : "TRIPS"}',
      for (final (i, trip) in chosen.indexed) ...[
        '',
        '${(i + 1).toString().padLeft(2, "0")}   ${hideRoute(trip) ? "Commute" : journeyRouteTitle(trip)}',
        displayDay(trip.startTime, DateFormat.yMMMd().add_jm(), time: 'h:mm a'),
        [
          trip.completed ? trip.durationText : 'In progress',
          if (trip.commute?.mode == CommuteRecordingMode.estimated) 'Estimated',
          if (!hideRoute(trip)) '${trip.sortedStops.length} stops',
        ].join('  ·  '),
        if (notes && !hideRoute(trip) && trip.notes.trim().isNotEmpty)
          trip.notes.trim(),
      ],
    ];
    final box = context.findRenderObject() as RenderBox?;
    await SharePlus.instance.share(
      ShareParams(
        text: lines.join('\n'),
        sharePositionOrigin: box == null
            ? null
            : box.localToGlobal(Offset.zero) & box.size,
      ),
    );
  }
}

class _SavedPlaceHint extends StatelessWidget {
  const _SavedPlaceHint({required this.journey, required this.onDismiss});

  final Journey journey;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final stop = journey.sortedStops
        .where((s) => s.role == JourneyStopRole.destination)
        .firstOrNull;
    final destination = journey.destination;
    return Row(
      children: [
        Expanded(
          child: TextButton.icon(
            key: const ValueKey('add-destination-place'),
            style: TextButton.styleFrom(
              alignment: Alignment.centerLeft,
              padding: EdgeInsets.zero,
              minimumSize: const Size(48, 48),
            ),
            icon: const Icon(Icons.add_location_alt_outlined, size: 18),
            label: Text('Save $destination for arrival alerts'),
            onPressed: () => AddLocationScreen.show(
              context,
              initialName: destination,
              initialLatitude: stop?.latitude,
              initialLongitude: stop?.longitude,
            ),
          ),
        ),
        IconButton(
          tooltip: 'Dismiss',
          style: IconButton.styleFrom(minimumSize: const Size.square(48)),
          iconSize: 18,
          onPressed: onDismiss,
          icon: const Icon(Icons.close_rounded),
        ),
      ],
    );
  }
}

/// One plan the user has not started yet, as a flat row.
///
/// It is not a trip: no status colour, no packing progress, no trip actions.
/// It offers the two things that matter about an abandoned plan — a way back
/// into it, and a way to throw it away one tap deeper — plus when it was
/// created and last touched, so a list of several plans has an order.
class _DraftRow extends StatelessWidget {
  const _DraftRow({super.key, required this.draft, required this.onOpen});

  final Journey draft;
  final VoidCallback onOpen;

  Future<void> _discard(BuildContext context) async {
    final journeys = context.read<JourneyProvider>();
    ChecklistProvider? checklists;
    try {
      checklists = context.read<ChecklistProvider>();
    } on ProviderNotFoundException {
      checklists = null;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Discard draft?'),
        content: Text(
          (checklists?.getChecklistsForJourney(draft.id).isNotEmpty ?? false)
              ? 'Remove "${draft.title}"? Your linked packs will stay in Pack.'
              : '"${draft.title}" will be removed. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Keep'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      final removed = await journeys.discardDraft(
        draft.id,
        checklists: checklists,
      );
      if (context.mounted && !removed) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Couldn’t discard the draft. Try again.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final scheme = Theme.of(context).colorScheme;
    final created = displayDay(
      draft.createdAt,
      DateFormat('MMM d'),
      year: false,
    );
    final edited = displayDay(
      draft.updatedAt,
      DateFormat('MMM d'),
      year: false,
    );

    // FLAT: a draft is a plan, and a box around it would give it the weight of
    // a running trip. One action on the row (Continue); Discard stays in the
    // overflow because it destroys the work.
    return InkWell(
      onTap: onOpen,
      borderRadius: AppRadii.controlRadius,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    draft.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.rowTitle(scheme),
                  ),
                  // ONE ellipsised line. At 360 the two dates wrapped to
                  // three lines and turned the row into a tall block beside
                  // its own action; a date that does not fit is trimmed.
                  Text(
                    'Created $created. Last edited $edited.',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.meta(scheme),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            AppButton.tertiary(
              key: ValueKey('draft-continue-${draft.id}'),
              label: 'Continue',
              onPressed: onOpen,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            ),
            PopupMenuButton<String>(
              key: ValueKey('draft-overflow-${draft.id}'),
              tooltip: 'More options',
              color: tokens.card,
              iconColor: tokens.textSecondary,
              onSelected: (value) {
                if (value == 'discard') _discard(context);
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'discard',
                  child: Text(
                    'Discard',
                    key: ValueKey('draft-discard-${draft.id}'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The plans, collapsed by default: one header that says how many, and the
/// rows inside it.
class _DraftsSection extends StatefulWidget {
  const _DraftsSection({required this.drafts, required this.onOpen});

  final List<Journey> drafts;
  final ValueChanged<Journey> onOpen;

  @override
  State<_DraftsSection> createState() => _DraftsSectionState();
}

class _DraftsSectionState extends State<_DraftsSection> {
  /// Collapsed to start. Plans are parked work; the live trip and the way
  /// into a new one come first.
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final scheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          key: const ValueKey('drafts-toggle'),
          borderRadius: AppRadii.controlRadius,
          onTap: () => setState(() => _expanded = !_expanded),
          child: SizedBox(
            height: 48,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Drafts (${widget.drafts.length})',
                    style: AppType.label(scheme),
                  ),
                ),
                Icon(
                  _expanded
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                  size: 20,
                  color: tokens.textSecondary,
                ),
              ],
            ),
          ),
        ),
        // AnimatedSize, not a fade: the rows are already laid out, and the
        // section opens in place. Nothing moves on its own, and reduced motion
        // opens it on the tap.
        AppMotion.resize(
          context,
          child: _expanded
              ? Column(
                  children: [
                    for (final draft in widget.drafts)
                      _DraftRow(
                        key: ValueKey('draft-${draft.id}'),
                        draft: draft,
                        onOpen: () => widget.onOpen(draft),
                      ),
                  ],
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}

/// The month header's right-hand reading: how many trips and what they cost.
///
/// One line, secondary ink, tabular figures. The count and the sum describe
/// the SAME group the header titles, so the figure can never disagree with the
/// cards beneath it.
class _MonthSummary extends StatelessWidget {
  const _MonthSummary({
    super.key,
    required this.trips,
    required this.total,
    required this.currency,
  });

  final int trips;
  final double total;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);
    final count = trips == 1 ? '1 trip' : '$trips trips';

    // Scaled, not wrapped: at 1.6x the count and amount together are wider
    // than the header's trailing slot, and a second line would compete with
    // the month title.
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 168),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerRight,
        child: Text(
          '$count · ${AppFormat.money(total, symbol: currency)}',
          maxLines: 1,
          softWrap: false,
          style: TextStyle(
            fontFamily: 'Bricolage',
            fontSize: 12,
            fontWeight: FontWeight.w500,
            fontVariations: const [FontVariation('wght', 500)],
            color: roles.sub,
            fontFeatures: AppType.tabularFigures,
          ),
        ),
      ),
    );
  }
}

/// A history entry with its route, dates and recorded spend.
class _JourneyCard extends StatelessWidget {
  const _JourneyCard({
    super.key,
    required this.journey,
    required this.spent,
    required this.currency,
    this.packProgress,
  });

  final Journey journey;
  final double spent;
  final String currency;

  /// The linked pack, or null when the trip has none with items in it.
  final PackProgress? packProgress;

  /// ONE line: the date range, then the trip's shape as comma-separated
  /// facts. "N stops" counts WAYPOINTS — the destination is the route's end,
  /// not somewhere the trip stopped on the way — and appears only from two.
  ///
  /// A middle dot between two facts is the meta-string pattern the design
  /// system bans, and a third line made a two-fact row read as a block.
  String get _meta {
    final parts = <String>[
      if (journey.commute?.mode == CommuteRecordingMode.estimated) 'Estimated',
      journeyRangeLabel(journey),
    ];
    final days = journey.calendarDaySpan();
    if (days == 2) {
      // One night away. The word is more useful than "2 days", which reads as
      // a two-day outing even when the second day is only the drive home.
      parts.add('Overnight');
    } else if (days > 2) {
      // Two or more nights: state the trip's length. "Overnight" over a
      // five-day tour is the bug this replaced.
      parts.add('$days days');
    }
    final stops = journey.stops
        .where((stop) => stop.role == JourneyStopRole.waypoint)
        .length;
    if (stops >= 2) parts.add('$stops stops');
    // A shared trip is a fact about the trip, not about one person's share.
    // The card states the trip total; "your share" belongs to the summary.
    if (journey.isShared) parts.add('shared');
    return parts.join(', ');
  }

  void _open(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => JourneyDetailScreen(journey: journey)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);
    final scheme = Theme.of(context).colorScheme;

    Widget buildCard(VoidCallback onTap) {
      final cover = journey.coverPhoto;
      final customTitle = journey.customTitle.trim();
      return AppCard(
        color: Colors.transparent,
        borderColor: Colors.transparent,
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (cover != null) ...[
                  PhotoThumbnail(
                    key: ValueKey('journey-cover-thumb-${journey.id}'),
                    photo: cover,
                    photos: context.read<JourneyProvider>().photos,
                    width: 56,
                    height: 56,
                    borderRadius: BorderRadius.circular(AppSpacing.xs),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (customTitle.isNotEmpty) ...[
                        Text(
                          customTitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppType.rowTitle(scheme),
                        ),
                        const SizedBox(height: AppSpacing.xxs),
                      ],
                      RouteStrip(
                        origin: journey.origin,
                        destination: journey.destination,
                        placeFirst: true,
                        color: roles.primary,
                        dotDiameter: 8,
                        lineWidth: 2,
                        hollowDestination: true,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Icon(Icons.chevron_right_rounded, size: 20, color: roles.sub),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 3,
                  child: Text(
                    _meta,
                    style: AppType.meta(scheme).copyWith(color: roles.sub),
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Flexible(
                  flex: 2,
                  child: FittedBox(
                    alignment: Alignment.topRight,
                    fit: BoxFit.scaleDown,
                    child: AmountText(
                      spent,
                      key: ValueKey('journey-spent-${journey.id}'),
                      role: AmountRole.inline,
                      symbol: currency,
                      color: roles.text,
                    ),
                  ),
                ),
              ],
            ),
            if (packProgress != null) ...[
              const SizedBox(height: AppSpacing.xs),
              _PackProgressLine(
                key: ValueKey('journey-pack-${journey.id}'),
                progress: packProgress!,
                label: 'Pack ${packProgress!.packed}/${packProgress!.total}',
              ),
            ],
          ],
        ),
      );
    }

    if (!AppMotion.enabled(context)) {
      return buildCard(() => _open(context));
    }

    // animations 2.2.0 has no `tag` and no reverse duration on OpenContainer;
    // both arrived in 3.x, which this app cannot take because it would force
    // material_ui's intl 0.20 upgrade. The card still opens the detail route
    // over the shared axis, and closing reverses the same 220ms transition.
    return OpenContainer(
      transitionDuration: AppMotion.medium,
      // The closed card is already rounded and drawn by AppCard; clipping it
      // again would trim its own edge and shift a golden by a few pixels.
      clipBehavior: Clip.none,
      // The card owns the tap; OpenContainer's own gesture would be a second
      // opener on the same tap.
      tappable: false,
      closedColor: Colors.transparent,
      openColor: scheme.surface,
      middleColor: roles.surface,
      closedElevation: 0,
      openElevation: 0,
      closedShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      closedBuilder: (context, open) => buildCard(open),
      openBuilder: (context, _) => JourneyDetailScreen(journey: journey),
    );
  }
}

/// The next trip, richer than a history card: when it starts, and how packed
/// it is — the two questions a plan answers before it becomes a place.
class _UpcomingTripCard extends StatelessWidget {
  const _UpcomingTripCard({
    super.key,
    required this.journey,
    this.packProgress,
    this.isNext = false,
    this.onOpened,
  });

  final Journey journey;
  final PackProgress? packProgress;

  /// Whether this is the soonest upcoming trip. Only the first card says
  /// "Next trip"; the rest are still upcoming plans.
  final bool isNext;

  /// Called as the card opens, before the detail route pushes. The tour uses
  /// it to advance its step; later cards leave it null.
  final VoidCallback? onOpened;

  void _open(BuildContext context) {
    onOpened?.call();
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => JourneyDetailScreen(journey: journey)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);
    final scheme = Theme.of(context).colorScheme;

    final surface = isNext ? scheme.surfaceContainerLow : Colors.transparent;
    return AppCard(
      color: surface,
      borderColor: surface,
      padding: isNext
          ? const EdgeInsets.all(AppSpacing.md)
          : const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      onTap: () => _open(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (journey.customTitle.trim().isNotEmpty) ...[
            Text(
              journey.customTitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppType.rowTitle(scheme),
            ),
            const SizedBox(height: AppSpacing.xxs),
          ],
          Row(
            children: [
              Expanded(
                child: RouteStrip(
                  origin: journey.origin,
                  destination: journey.destination,
                  placeFirst: true,
                  color: roles.primary,
                  dotDiameter: 8,
                  lineWidth: 2,
                  hollowDestination: true,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Icon(Icons.chevron_right_rounded, size: 20, color: roles.sub),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xxs,
            children: [
              if (isNext)
                Text(
                  'Next trip',
                  style: AppType.label(scheme).copyWith(color: roles.primary),
                ),
              Text(_countdownLabel(journey), style: AppType.meta(scheme)),
            ],
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(journeyRangeLabel(journey), style: AppType.meta(scheme)),
          if (packProgress != null) ...[
            const SizedBox(height: AppSpacing.xs),
            _PackProgressLine(
              key: ValueKey('journey-pack-${journey.id}'),
              progress: packProgress!,
              label: 'Pack ${packProgress!.packed}/${packProgress!.total}',
            ),
          ],
        ],
      ),
    );
  }
}

/// "In 6 days" while the wait is short, the calendar date once it is not.
///
/// A countdown past a couple of months is a number nobody converts; the date
/// is the more useful statement by then.
String _countdownLabel(Journey journey) {
  final start = journey.startTime;
  final now = clock.now();
  // Calendar days, not elapsed hours: a countdown is about which DAY the trip
  // starts, and a 23-hour DST day would otherwise turn "Tomorrow" into
  // "Today". Building UTC dates from local components keeps the arithmetic
  // free of DST length changes.
  final localStart = start.toLocal();
  final localNow = now.toLocal();
  final days = DateTime.utc(localStart.year, localStart.month, localStart.day)
      .difference(DateTime.utc(localNow.year, localNow.month, localNow.day))
      .inDays;
  if (days <= 0) return 'Today';
  if (days == 1) return 'Tomorrow';
  if (days <= 45) return 'In $days days';
  return displayDay(start, DateFormat('MMM d'), year: false);
}

/// "Pack 3/7" over a 3dp bar, shared by a history card and a plan.
class _PackProgressLine extends StatelessWidget {
  const _PackProgressLine({
    super.key,
    required this.progress,
    required this.label,
  });

  final PackProgress progress;
  final String label;

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);
    final scheme = Theme.of(context).colorScheme;

    return Row(
      children: [
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppType.meta(scheme).copyWith(color: roles.sub),
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: progress.fraction.clamp(0.0, 1.0),
              minHeight: 3,
              backgroundColor: roles.line,
              color: roles.primary,
            ),
          ),
        ),
      ],
    );
  }
}

/// No journeys and no plans: the screen offers the first trip instead of a
/// sentence about the empty slot.
class _EmptyTripsCard extends StatelessWidget {
  const _EmptyTripsCard({
    required this.places,
    required this.onPlan,
    required this.onPlace,
  });

  /// Saved places to suggest, freshest first.
  final List<Location> places;
  final VoidCallback onPlan;
  final ValueChanged<Location> onPlace;

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);
    final scheme = Theme.of(context).colorScheme;

    return AppCard(
      key: const ValueKey('journey-empty'),
      color: roles.surface,
      borderColor: roles.line,
      radius: 20,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RouteStrip(
            origin: 'Home',
            destination: 'Anywhere',
            color: roles.primary,
            lineColor: roles.line,
            dotDiameter: 8,
            lineWidth: 2,
            hollowDestination: true,
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'No journeys yet',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppType.rowTitle(scheme).copyWith(color: roles.text),
          ),
          const SizedBox(height: AppSpacing.sm),
          AppButton.primary(
            key: const ValueKey('plan-trip'),
            label: 'Plan a trip',
            icon: Icons.route_rounded,
            fillColor: roles.primary,
            inkColor: roles.onPrimary,
            onPressed: onPlan,
          ),
          if (places.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                for (final place in places)
                  _RecentPlaceChip(
                    key: ValueKey('trip-empty-place-${place.id}'),
                    place: place,
                    onTap: () => onPlace(place),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// One saved place, offered as a starting point for the first trip.
class _RecentPlaceChip extends StatelessWidget {
  const _RecentPlaceChip({super.key, required this.place, required this.onTap});

  final Location place;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);

    return Material(
      color: roles.surface2,
      borderRadius: BorderRadius.circular(999),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  PlaceIcons.resolve(place.icon),
                  size: 16,
                  color: roles.sub,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    place.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Bricolage',
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      fontVariations: const [FontVariation('wght', 500)],
                      color: roles.text,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
