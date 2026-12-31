import 'package:daily_companion/widgets/edition.dart';

import '../../services/route_display.dart';
import 'road_comparison_screen.dart';
import 'journey_replay_screen.dart';
import '../../widgets/journey_arrival_watcher.dart';
import '../commutes/commute_journey_panel.dart';

import 'package:daily_companion/utils/civil_calendar.dart';
import 'package:daily_companion/widgets/civil_picker.dart';

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/journey_track_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/checklists/checklist_detail_screen.dart';
import 'package:daily_companion/screens/journeys/trip_shared_section.dart';
import 'package:daily_companion/screens/journeys/edit_journey_details.dart';
import 'package:daily_companion/screens/journeys/edit_journey_end.dart';
import 'package:daily_companion/screens/map/map_screen.dart';
import 'package:daily_companion/screens/journeys/journey_spending.dart';
import 'package:daily_companion/screens/journeys/journey_comparison_sheet.dart';
import 'package:daily_companion/screens/journeys/journey_summary_sheet.dart';
import 'package:daily_companion/screens/transactions/add_transaction_sheet.dart';
import 'package:daily_companion/services/app_haptics.dart';
import 'package:daily_companion/services/photo_picker.dart';
import 'package:daily_companion/services/photo_store.dart';
import 'package:daily_companion/screens/journeys/journey_packs_sheet.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/tutorial/tutorial_controller.dart';
import 'package:daily_companion/tutorial/tutorial_target.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/widgets/photo_thumbnail.dart';
import 'package:daily_companion/widgets/photo_viewer.dart';
import 'package:daily_companion/widgets/widgets.dart';

/// Journey detail — the hub that connects packing, places, and spending
/// for one journey.
///
/// READING ORDER is the trip itself: where it went (header and route) and what
/// it cost (the Spent hero). Everything else — the pack, a planned end, notes,
/// photos, people, the full log — opens in the Details sheet, so the
/// page opens on the two facts the owner actually reads.
class JourneyDetailScreen extends StatefulWidget {
  const JourneyDetailScreen({
    super.key,
    required this.journey,
    this.photoPicker = const PlatformPhotoPicker(),
  });

  final Journey journey;

  /// Where the cover photo comes from. Injected by tests; production uses the
  /// platform picker.
  final PhotoPicker photoPicker;

  @override
  State<JourneyDetailScreen> createState() => _JourneyDetailScreenState();
}

class _JourneyDetailScreenState extends State<JourneyDetailScreen> {
  /// The one piece of screen state this page adds: the user chose "Share this
  /// trip" in Details. Deliberately NOT stored — the choice is a door, not a
  /// fact about the trip, so a plain trip opens hidden every time and a trip
  /// with people (or the solo flag) shows its section without it.
  bool _sharePrompted = false;
  VoidCallback? _unregisterDetail;
  void _registerDetail() {
    _unregisterDetail?.call();
    _unregisterDetail = JourneyArrivalWatcher.registerDetail(
      context,
      widget.journey.id,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _registerDetail();
  }

  @override
  void didUpdateWidget(covariant JourneyDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.journey.id != widget.journey.id) _registerDetail();
  }

  @override
  void dispose() {
    _unregisterDetail?.call();
    _ledger?.removeListener(_invalidateExpenses);
    super.dispose();
  }

  TransactionProvider? _ledger;
  Future<List<Transaction>>? _expenses;
  String? _expensesFor;
  void _invalidateExpenses() {
    _expenses = null;
  }

  Future<List<Transaction>> _loadExpenses(
    TransactionProvider provider,
    String id,
  ) {
    if (!identical(_ledger, provider)) {
      _ledger?.removeListener(_invalidateExpenses);
      _ledger = provider..addListener(_invalidateExpenses);
      _expenses = null;
    }
    if (_expensesFor != id) {
      _expensesFor = id;
      _expenses = null;
    }
    return _expenses ??= provider.getLiveTransactionsForJourney(id);
  }

  /// True when the Map screen is turned on in Settings.
  ///
  /// Optional: a harness without [SettingsProvider] simply gets no map icon,
  /// which is the same state as a user who never enabled the map.
  bool _mapEnabled(BuildContext context) {
    try {
      return context.select<SettingsProvider, bool>((s) => s.enableMap);
    } on ProviderNotFoundException {
      return false;
    }
  }

  /// Starts the planned trip without leaving this screen.
  ///
  /// The provider refuses while another trip runs; the message names the same
  /// condition the editor's A6 sheet does. The screen itself needs no new
  /// state — the provider replaces the record and the select rebuilds it as
  /// active, with the normal actions.
  Future<void> _startNow(BuildContext context, Journey journey) async {
    final tutorial = TutorialController.maybeOf(context);
    final started = await context.read<JourneyProvider>().startUpcomingJourney(
      journey.id,
    );
    if (started != null) {
      tutorial?.signal('journey.started');
    } else if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('You already have a journey in progress'),
          behavior: SnackBarBehavior.floating,
          margin: EdgeInsets.all(AppSpacing.md),
        ),
      );
    }
  }

  Future<void> _allowTripLocation(BuildContext context, Journey journey) async {
    final tracks = context.read<JourneyTrackProvider>();
    final settings = context.read<SettingsProvider>();
    final journeys = context.read<JourneyProvider>();
    final allowed = await context.read<LocationProvider>().requestPermission();
    if (!context.mounted) return;
    if (!allowed) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Allow location in phone settings to use trip location.',
          ),
        ),
      );
      return;
    }
    if (journeys.activeJourney?.id != journey.id) return;
    await tracks.sync(
      activeJourney: journeys.activeJourney,
      enabled: settings.recordTripPath,
      watchArrivals: settings.autoSaveStops,
    );
  }

  @override
  Widget build(BuildContext context) {
    // Selected rather than watched: this screen draws one trip, so a change to
    // any other trip used to rebuild it for nothing.
    //
    // INVARIANT, because this comparison is by IDENTITY: [Journey] has no
    // `operator ==`, so a provider that mutated a Journey in place would leave
    // this select reading the same instance and rebuilding nothing. Every
    // provider must therefore REPLACE the instance rather than edit it.
    final current =
        context.select<JourneyProvider, Journey?>(
          (p) => p.getJourneyById(widget.journey.id),
        ) ??
        widget.journey;
    final checklists = context
        .watch<ChecklistProvider>()
        .getChecklistsForJourney(current.id);
    final places = context.watch<LocationProvider>().getLocationsForJourney(
      current.id,
    );
    final transactions = context.watch<TransactionProvider>();
    final currencySymbol = context.select<SettingsProvider, String>(
      (s) => s.currency.symbol,
    );
    final finished = current.status == JourneyStatus.completed;
    final running = current.status == JourneyStatus.active;
    final activeCommute = running && current.commute != null;
    final tracks = context.watch<JourneyTrackProvider?>();
    final recorded = tracks?.trackFor(current.id);
    final canCompare =
        finished && recorded != null && recorded.points.length >= 2;
    final wantsLocation = context.select<SettingsProvider, bool>(
      (settings) => settings.recordTripPath || settings.autoSaveStops,
    );
    final nextStop = current.displayRouteStops
        .where(
          (stop) =>
              stop.role != JourneyStopRole.origin && stop.arrivedAt == null,
        )
        .firstOrNull;
    // The stop the user is standing at right now, if any. Null on a finished
    // or planned trip by construction (see [JourneyProvider.currentStopFor]).
    final atStop = current.status == JourneyStatus.active
        ? context.select<JourneyProvider, JourneyStop?>(
            (p) => p.currentStopFor(current.id),
          )
        : null;

    // An existing shared trip shows its section; a plain one shows the door in
    // Details until the user asks for it. Solo is a statement about the trip,
    // so it keeps its section and its one way back out of solo.
    final sharedVisible =
        _sharePrompted || current.isSolo || current.participants.isNotEmpty;
    // STICKY within this screen. Clearing "solo" empties the trip, which
    // would otherwise make the section — and the person the user is about to
    // add — vanish on the very tap that reopened sharing. The write is a plain
    // field used by LATER builds; this one already holds its answer.
    _sharePrompted = sharedVisible;

    void logExpense() =>
        AddTransactionSheet.show(context, initialJourneyId: current.id);

    void shareSummary() => showJourneySummarySheet(
      context,
      journey: current,
      track: tracks?.trackFor(current.id),
      pack: context.read<ChecklistProvider>().packProgressFor(current.id),
    );
    final routeTimeline = _RouteStopsSection(
      journey: current,
      showInlineArrival: !activeCommute,
    );
    final startNow = TutorialTarget(
      name: 'journey.startNow',
      child: AppButton.secondary(
        key: const ValueKey('journey-start-now'),
        label: 'Start now',
        onPressed: () => _startNow(context, current),
      ),
    );
    final arriveAction = nextStop == null
        ? null
        : OutlinedButton.icon(
            key: const ValueKey('journey-mark-next-arrived'),
            onPressed: () => markArrivedOnRoute(context, current, nextStop),
            icon: const Icon(Icons.flag_outlined),
            label: Text('Mark arrived at ${nextStop.name}'),
          );

    return Scaffold(
      appBar: AppBar(
        // "Journey", not the route. The route is the BODY's first line — the
        // header prints "Kathmandu to Pokhara" at full size — and repeating it
        // in the bar said the same words twice within 80 pixels.
        title: const Text('Journey'),
        actions: [
          // Ending a running trip: one tick, on the bar, and only while there
          // is a trip to end.
          if (current.status == JourneyStatus.active)
            IconButton(
              key: const ValueKey('journey-complete'),
              tooltip: 'Complete journey',
              onPressed: () async {
                await context.read<JourneyProvider>().completeJourney(
                  current.id,
                );
              },
              icon: const Icon(Icons.check_rounded),
            ),
          IconButton(
            key: const ValueKey('journey-rename'),
            tooltip: 'Edit journey',
            onPressed: () => editJourneyDetails(context, current),
            icon: const Icon(Icons.edit_outlined),
          ),
          // The map is a whole screen; its door is here only when the user has
          // turned the map on. It used to be a chip in a Quick actions block.
          if (_mapEnabled(context))
            IconButton(
              key: const ValueKey('journey-map'),
              tooltip: 'Map',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => MapScreen(journeyId: current.id),
                ),
              ),
              icon: const Icon(Icons.map_outlined),
            ),
          PopupMenuButton<String>(
            key: const ValueKey('journey-overflow'),
            tooltip: 'More options',
            onSelected: (value) {
              if (value == 'end') editJourneyEnd(context, current);
              if (value == 'share-summary') shareSummary();
              if (value == 'delete') _confirmDelete(context, current);
            },
            itemBuilder: (context) => [
              if (finished || running)
                PopupMenuItem(
                  value: 'end',
                  child: Text(
                    finished ? 'Edit end time' : 'End at an earlier time',
                  ),
                ),
              if (finished || running)
                const PopupMenuItem(
                  value: 'share-summary',
                  child: Text('Share summary'),
                ),
              PopupMenuItem(
                value: 'delete',
                child: Row(
                  children: [
                    Icon(
                      Icons.delete_outline,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    const SizedBox(width: 12),
                    const Text('Delete trip'),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      // Reserve a separate touch target even when the next stop is near the bottom.
      bottomNavigationBar: running
          ? SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm,
                ),
                child: AppButton.primary(
                  key: const ValueKey('journey-add-expense'),
                  icon: Icons.add_rounded,
                  label: 'Log expense',
                  onPressed: logExpense,
                ),
              ),
            )
          : null,
      body: ListView(
        padding: AppSpacing.screenPadding,
        children: [
          _JourneyHeader(
            journey: current,
            onDetails: () => showModalBottomSheet<void>(
              context: context,
              showDragHandle: true,
              isScrollControlled: true,
              useSafeArea: true,
              builder: (_) => SafeArea(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: _DetailsSection(
                    journey: current,
                    checklists: checklists,
                    places: places,
                    photoPicker: widget.photoPicker,
                    finished: finished,
                    sharedVisible: sharedVisible,
                    onShareTrip: () {
                      if (mounted) setState(() => _sharePrompted = true);
                    },
                  ),
                ),
              ),
            ),
          ),
          if (finished || (running && !activeCommute))
            _JourneyActions(
              onReplay: canCompare && !recorded.isEmpty
                  ? () {
                      AppHaptics.tap();
                      JourneyReplayScreen.open(context, current, recorded);
                    }
                  : null,
              onCompare: canCompare
                  ? () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => RoadComparisonScreen(
                          track: prepareRoute(recorded, current.stops).track,
                        ),
                      ),
                    )
                  : null,
              onShare: shareSummary,
            ),
          if (current.commute != null && !activeCommute)
            CommuteJourneyPanel(journey: current),
          if (recorded case final JourneyTrack track
              when !activeCommute && !track.isEmpty)
            Text(
              '${track.distanceText} recorded · ${track.points.length} points',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          if (!activeCommute && (recorded?.interruptions ?? 0) > 0)
            Text(
              recorded?.interruptions == 1
                  ? '1 GPS gap'
                  : '${recorded?.interruptions} GPS gaps',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          if (running && !activeCommute && tracks?.error != null)
            Text(
              tracks!.error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          const SizedBox(height: AppSpacing.md),
          if (atStop != null) ...[
            _AtStopBanner(journey: current, stop: atStop),
            const SizedBox(height: AppSpacing.md),
          ] else if (running &&
              tracks != null &&
              tracks.trackingJourneyId == current.id &&
              tracks.isPaused) ...[
            // Older recordings may have a pause without a corresponding
            // waypoint. Give that recording a way to resume after a restart.
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Location checks paused'),
              subtitle: TextButton.icon(
                key: const ValueKey('resume-legacy-stop'),
                onPressed: () => tracks.resumeFromStop(),
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('Start moving again'),
              ),
            ),
          ],
          if (running) ...[
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                if (checklists.isNotEmpty)
                  OutlinedButton.icon(
                    key: const ValueKey('journey-top-pack'),
                    onPressed: () {
                      Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (_) => ChecklistDetailScreen(
                            checklist: checklists.first,
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.inventory_2_outlined),
                    label: const Text('Open pack'),
                  ),
                if (activeCommute && arriveAction != null)
                  TutorialTarget(
                    name: 'journey.arriveNext',
                    child: arriveAction,
                  ),
              ],
            ),
            if (!activeCommute &&
                wantsLocation &&
                tracks?.status == TrackStatus.permissionDenied)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.location_on_outlined),
                title: const Text('Enable trip location'),
                subtitle: const Text(
                  'Use location for the trip path and automatic stops you turned on.',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _allowTripLocation(context, current),
              ),
            if (!activeCommute) const SizedBox(height: AppSpacing.md),
          ],
          if (activeCommute) ...[
            // Keep the next stop and ETA together above the expense action.
            CommuteJourneyPanel(
              journey: current,
              onEnableLocation: () => _allowTripLocation(context, current),
            ),
            _JourneyActions(
              onReplay: null,
              onCompare: null,
              onShare: shareSummary,
            ),
          ],

          if (current.coverPhoto case final cover?) ...[
            Semantics(
              label: 'Trip photos',
              button: true,
              child: PhotoThumbnail(
                key: const ValueKey('journey-cover-preview'),
                photo: cover,
                photos: context.read<JourneyProvider>().photos,
                width: double.infinity,
                height: 152,
                borderRadius: BorderRadius.circular(
                  AppTokens.of(context).cardRadius,
                ),
                onTap: () => _showPhotosSheet(
                  context,
                  journey: current,
                  picker: widget.photoPicker,
                  readOnly: finished,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
          ],

          // Cross-system context.
          //
          // The LIVE twin of the settlement's query. A trashed trip expense is
          // gone from the user's ledger, so it must not still be adding to the
          // trip's headline spend here — while settlement keeps counting it,
          // because the other people did spend it. Two reads of one box,
          // answering two different questions, on purpose.
          FutureBuilder<List<Transaction>>(
            future: _loadExpenses(transactions, current.id),
            builder: (context, snapshot) {
              final expenses = (snapshot.data ?? const <Transaction>[])
                  .whereType<Expense>()
                  .toList();
              // The SAME definition the card, the row and the widget use. The
              // list below is this page's reading order, not a second sum:
              // two folds is how the hero and the Trips row drifted apart.
              final spent = transactions.tripSpendForJourney(current.id);
              // Storage answers newest first; the list here reads oldest
              // first so the newest expense is last, under the run of its
              // history.
              final oldestFirst = expenses.reversed.toList();
              // Counted from progressItems: a group heading with children is
              // a label, not a row to pack, so a 3-item pack organised into
              // groups must still read "0/3", not "0/4".
              final packed = checklists.fold<int>(
                0,
                (s, c) => s + c.checkedCount,
              );
              final totalItems = checklists.fold<int>(
                0,
                (s, c) => s + c.progressItems.length,
              );

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  JourneySpentHero(
                    spent: spent,
                    currencySymbol: currencySymbol,
                  ),
                  if (running || finished)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        key: const ValueKey('journey-split-expenses'),
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(48, 48),
                          foregroundColor: AppTokens.of(context).textSecondary,
                        ),
                        icon: const Icon(Icons.group_outlined, size: 18),
                        label: Text(
                          current.isShared
                              ? 'Split expenses · ${current.participants.length} people'
                              : 'Split expenses',
                        ),
                        onPressed: () => _openSplit(context, current),
                      ),
                    ),
                  JourneyBudgetPace(journey: current),
                  const SizedBox(
                    height: isDaypass ? AppSpacing.xs : AppSpacing.lg,
                  ),

                  if (isDaypass) ...[
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .surfaceContainerLow,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            routeTimeline,
                            if (current.status == JourneyStatus.upcoming)
                              Align(
                                alignment: Alignment.centerLeft,
                                child: startNow,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],

                  if (!isDaypass) ...[
                    const SectionHeader('Itinerary'),
                    routeTimeline,
                    if (current.status == JourneyStatus.upcoming)
                      Align(alignment: Alignment.centerLeft, child: startNow),
                  ],

                  if (expenses.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.lg),
                    JourneySpendingSection(
                      journey: current,
                      expenses: oldestFirst,
                      total: spent,
                      currencySymbol: currencySymbol,
                    ),
                  ],

                  // A linked pack is a running fact, so it stays on the page;
                  // an empty one is an offer and lives in Details.
                  if (checklists.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.md),
                    _PackSummaryRow(
                      progress: '$packed/$totalItems',
                      onTap: () => _showPackSheet(context, current),
                    ),
                  ],

                  const SizedBox(height: AppSpacing.lg),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Future<void> _openSplit(BuildContext context, Journey trip) async {
    final journeys = context.read<JourneyProvider>();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => ChangeNotifierProvider.value(
        value: journeys,
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Split expenses', style: AppType.screenTitleOf(context)),
                const SizedBox(height: AppSpacing.sm),
                const Text(
                  'Add everyone, including yourself. Choose who paid when you log each expense. Open the trip summary to settle up.',
                ),
                TripSharedSection(journeyId: trip.id),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Removes the trip, and only after saying what that costs.
  ///
  /// [JourneyProvider.deleteJourney] existed for as long as journeys have and
  /// had no call site anywhere in the app, so a trip could be completed but
  /// never removed — while every other thing this app stores (a checklist, a
  /// place, a transaction, a category) can be. Completing is not a substitute:
  /// it ends the trip and leaves it in the history forever.
  ///
  /// The confirmation names what is NOT deleted, because that is the part a
  /// user cannot infer. Spending, packing lists and saved places are their own
  /// records and stay; only the trip goes. The screen leaves with it, since it
  /// re-resolves the trip by id and would otherwise fall back to the snapshot it
  /// was constructed with — a detail page for something that no longer exists.
  static Future<void> _confirmDelete(
    BuildContext context,
    Journey journey,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Delete "${journeyRouteTitle(journey)}"?'),
        content: const Text(
          "Its spending and packing lists stay. This can't be undone.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            // The write lives HERE rather than after `await showDialog`. A
            // future resumes in the zone that awaited it, so a delete driven
            // from the outer method would put a storage write back into the
            // fake-async zone whenever this screen is under test — where it
            // can never finish and holds the box lock. As a button handler it
            // runs in whatever zone the tap came from.
            onPressed: () async {
              final trips = context.read<JourneyProvider>();
              final expenses = context.read<TransactionProvider>();
              final packs = context.read<ChecklistProvider>();
              final places = context.read<LocationProvider>();
              await trips.deleteJourney(journey.id);
              if (trips.getJourneyById(journey.id) != null) {
                if (dialogContext.mounted) Navigator.pop(dialogContext, false);
                return;
              }
              await Future.wait([
                expenses.refreshTransactions(),
                packs.loadChecklists(),
                places.loadLocations(),
              ]);
              if (dialogContext.mounted) Navigator.pop(dialogContext, true);
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    // The trip is already gone by here. This only leaves the screen, which
    // re-resolves the trip by id and would otherwise fall back to the snapshot
    // it was constructed with — a detail page for something that no longer
    // exists.
    if (context.mounted) Navigator.of(context).pop();
  }
}

/// The one stop-note dialog: the at-stop banner, the stop menu's details sheet,
/// and any later surface all write a note through here.
///
/// The write lives in the Save button, not after the dialog future: a resumed
/// future runs in the zone that awaited it, where Hive's real IO cannot finish
/// under a widget test — and a note that silently fails to save is worse than
/// one button that waits.
Future<void> showStopNoteDialog(
  BuildContext context, {
  required Journey journey,
  required JourneyStop stop,
}) async {
  var text = stop.notes;
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text('Note for ${stop.name}'),
      content: TextFormField(
        key: const ValueKey('stop-note-field'),
        initialValue: stop.notes,
        autofocus: true,
        maxLines: 3,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(hintText: 'What happened here?'),
        onChanged: (value) => text = value,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () async {
            await dialogContext.read<JourneyProvider>().updateStop(
              journey.id,
              stop.id,
              notes: text.trim(),
            );
            if (dialogContext.mounted) Navigator.pop(dialogContext);
          },
          child: const Text('Save note'),
        ),
      ],
    ),
  );
}

/// The running trip's at-stop card: where you are, how long you have stayed,
/// a note for the stop, and the one action that resumes the path.
///
/// The dwell clock is live because a frozen "2 min" would make the user doubt
/// the timer is running at all. The ticker is owned here and disposed with the
/// banner; the stored record is still the arrival/departure pair, so nothing
/// about this clock is persisted.
class _AtStopBanner extends StatefulWidget {
  const _AtStopBanner({required this.journey, required this.stop});

  final Journey journey;
  final JourneyStop stop;

  @override
  State<_AtStopBanner> createState() => _AtStopBannerState();
}

class _AtStopBannerState extends State<_AtStopBanner> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  String get _dwellClock {
    final arrived = widget.stop.arrivedAt;
    if (arrived == null) return '';
    var dwell = clock.now().difference(arrived);
    if (dwell.isNegative) dwell = Duration.zero;
    final hours = dwell.inHours;
    final minutes = dwell.inMinutes % 60;
    final seconds = dwell.inSeconds % 60;
    final mm = minutes.toString().padLeft(2, '0');
    final ss = seconds.toString().padLeft(2, '0');
    return hours > 0 ? '${hours}h ${mm}m ${ss}s' : '${mm}m ${ss}s';
  }

  Future<void> _addNote() async {
    await showStopNoteDialog(
      context,
      journey: widget.journey,
      stop: widget.stop,
    );
  }

  Future<void> _startedMoving() async {
    final journeys = context.read<JourneyProvider>();
    final tracks = context.read<JourneyTrackProvider?>();
    final journeyId = widget.journey.id;
    final stopId = widget.stop.id;
    final lists = context.read<ChecklistProvider?>();
    final packs =
        lists?.getChecklistsForJourney(journeyId) ?? const <Checklist>[];
    final items = [
      for (final pack in packs)
        for (final item in pack.progressItems)
          if (!item.isChecked) item.name,
    ];
    if (items.isNotEmpty &&
        context.read<SettingsProvider?>()?.packReminders != false) {
      final leave = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: const Text('Before you leave'),
          content: Text(
            'Still unchecked in your pack\n\n${items.take(6).join(" · ")}${items.length > 6 ? " and ${items.length - 6} more" : ""}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Check pack'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Leave stop'),
            ),
          ],
        ),
      );
      if (!mounted || leave == null) return;
      if (!leave) {
        await Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => ChecklistDetailScreen(
              checklist: packs.firstWhere(
                (p) => p.progressItems.any((i) => !i.isChecked),
              ),
              initiallyUnpacked: true,
            ),
          ),
        );
        return;
      }
    }
    await journeys.markDeparted(journeyId, stopId, at: clock.now());
    final departure = journeys
        .getJourneyById(journeyId)
        ?.stops
        .where((stop) => stop.id == stopId)
        .firstOrNull
        ?.departedAt;
    if (departure != null && tracks?.pausedStopId == stopId) {
      await tracks?.resumeFromStop(at: departure);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);
    final arrived = widget.stop.arrivedAt!;

    return Container(
      key: const ValueKey('journey-at-stop-banner'),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: AppRadii.surfaceRadius,
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.pause_circle_outline, color: tokens.primary),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  widget.stop.name,
                  style: AppType.rowTitle(scheme),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            'Arrived ${AppFormat.time(arrived)}',
            style: AppType.meta(scheme),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            _dwellClock,
            key: const ValueKey('dwell-clock'),
            style: AppType.body(scheme)
                .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              AppButton.secondary(
                key: const ValueKey('stop-add-note'),
                label: 'Add note',
                onPressed: _addNote,
                height: 40,
              ),
              AppButton.primary(
                key: const ValueKey('stop-start-moving'),
                label: 'Started moving again',
                onPressed: _startedMoving,
                height: 40,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A linked pack, as one line: its name-less count and its door.
///
/// It stays on the page only while a pack IS linked. An empty trip's offer
/// lives in Details, so the page does not open with a control that belongs to
/// a section the user has not asked for.
class _PackSummaryRow extends StatelessWidget {
  const _PackSummaryRow({required this.progress, required this.onTap});

  final String progress;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);

    return InkWell(
      key: const ValueKey('journey-pack-row'),
      onTap: onTap,
      borderRadius: AppRadii.controlRadius,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: [
            Text('Pack', style: AppType.body(scheme)),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Text(
                progress,
                key: const ValueKey('journey-pack-progress'),
                textAlign: TextAlign.right,
                style: AppType.meta(scheme),
              ),
            ),
            const SizedBox(width: AppSpacing.xxs),
            Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: tokens.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}

/// Everything the trip holds that is not the route or the money.
///
/// One collapsed row with the count of the items that actually have something
/// in them, then one line per item. An empty item offers its ONE action in
/// tertiary ink; a filled one states its value. Every door that used to be a
/// block on this page is in here.
class _DetailsSection extends StatefulWidget {
  const _DetailsSection({
    required this.journey,
    required this.checklists,
    required this.places,
    required this.photoPicker,
    required this.finished,
    required this.sharedVisible,
    required this.onShareTrip,
  });

  final Journey journey;
  final List<Checklist> checklists;
  final List<Location> places;
  final PhotoPicker photoPicker;
  final bool finished;
  final bool sharedVisible;
  final VoidCallback onShareTrip;

  @override
  State<_DetailsSection> createState() => _DetailsSectionState();
}

class _DetailsSectionState extends State<_DetailsSection> {
  /// Collapsed to start. The page opens on the trip, not on its paperwork.
  bool _expanded = true;

  /// The Shared section, opened by its own row.
  ///
  /// One place on the page, not two: the row states who is on the trip and
  /// the roster expands underneath it. Collapsed until the row is tapped, so
  /// a shared trip does not open on a settlement it was not asked for.
  bool _sharedExpanded = false;
  bool _prompted = false;

  int _photoCountFor(Journey journey) {
    var count = journey.coverPhoto == null ? 0 : 1;
    for (final stop in journey.sortedStops) {
      if (stop.photo != null) count++;
    }
    return count;
  }

  bool _hasNotesFor(Journey journey) =>
      journey.notes.trim().isNotEmpty || journey.logNotes.isNotEmpty;

  /// The items that actually carry something. The log row is always a door, so
  /// counting it would make every trip read "1" with nothing filled in.
  int _filledCountFor(
    Journey journey, {
    required int photoCount,
    required bool hasNotes,
  }) {
    var count = 0;
    if (widget.checklists.isNotEmpty || journey.items.isNotEmpty) {
      count++;
    }
    // A completed trip never states Planned end; counting it would name a row
    // the reader cannot see.
    if (!widget.finished && journey.plannedEndTime != null) count++;
    if (hasNotes) count++;
    if (photoCount > 0) count++;
    if ((widget.sharedVisible || _prompted)) count++;
    if (widget.places.isNotEmpty) count++;
    return count;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);
    // Resolve the trip the SAME way [JourneyLogScreen] does. The journey this
    // section was constructed with is a snapshot; the Log screen reads the
    // provider by id, so a note that landed after the screen mounted appeared
    // there and not here. Selecting by id makes both read the same record.
    final journey =
        context.select<JourneyProvider, Journey?>(
          (p) => p.getJourneyById(widget.journey.id),
        ) ??
        widget.journey;
    final photoCount = _photoCountFor(journey);
    final hasNotes = _hasNotesFor(journey);
    final filledCount = _filledCountFor(
      journey,
      photoCount: photoCount,
      hasNotes: hasNotes,
    );
    final notesValue = journey.notes.trim().isNotEmpty
        ? journey.notes.trim()
        : journey.logNotes.isEmpty
        ? null
        : '${journey.logNotes.length} '
              '${journey.logNotes.length == 1 ? 'note' : 'notes'}';
    final photoValue = switch (photoCount) {
      0 => null,
      1 => '1 photo',
      _ => '$photoCount photos',
    };
    final sharedValue = journey.isShared
        ? '${journey.participants.length} people'
        : journey.isSolo
        ? 'Solo'
        : 'Solo so far';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          key: const ValueKey('journey-details-collapse'),
          borderRadius: AppRadii.controlRadius,
          onTap: () => setState(() => _expanded = !_expanded),
          child: SizedBox(
            height: 48,
            child: Row(
              children: [
                Expanded(child: Text('Details', style: AppType.label(scheme))),
                if (filledCount > 0)
                  Text(
                    '$filledCount added',
                    key: const ValueKey('journey-details-count'),
                    style: AppType.meta(scheme),
                  ),
                const SizedBox(width: AppSpacing.xxs),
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
        // AnimatedSize, not a fade: the rows are already laid out and the
        // section opens in place. Reduced motion opens it on the tap.
        AppMotion.resize(
          context,
          child: _expanded
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.checklists.isEmpty)
                      _DetailRow(
                        key: const ValueKey('journey-detail-pack'),
                        label: 'Pack',
                        // Legacy fallback: a trip written before items became
                        // a real checklist keeps its rows readable here. They
                        // have no ticks and no entry in the Pack tab, so this
                        // line is where they exist.
                        value: journey.items.isEmpty
                            ? null
                            : journey.items.join(', '),
                        action: AppButton.tertiary(
                          key: const ValueKey('journey-link-pack'),
                          label: 'Link a pack',
                          onPressed: () => _showPackSheet(context, journey),
                        ),
                      ),
                    if (!widget.finished)
                      _DetailRow(
                        key: const ValueKey('journey-detail-reminder'),
                        label: 'Planned end',
                        value: journey.plannedEndTime == null
                            ? null
                            : _moment(journey.plannedEndTime!),
                        onTap: () => pickJourneyPlannedEnd(context, journey),
                        action: journey.plannedEndTime != null
                            ? null
                            : AppButton.tertiary(
                                key: const ValueKey('journey-add-planned-end'),
                                label: 'Add end',
                                onPressed: () =>
                                    pickJourneyPlannedEnd(context, journey),
                              ),
                      ),
                    if (!widget.finished || notesValue != null)
                      _DetailRow(
                        key: const ValueKey('journey-detail-notes'),
                        label: 'Notes',
                        value: notesValue,
                        // A filled row states the note; tapping it reopens the
                        // same dialog so a later note is still reachable. The
                        // empty row's action is the ONLY thing on the right —
                        // value and "Add note" together read as "still empty".
                        onTap: widget.finished
                            ? null
                            : () => _addJourneyNote(context, journey),
                        action: widget.finished || notesValue != null
                            ? null
                            : AppButton.tertiary(
                                key: const ValueKey('journey-note-add'),
                                label: 'Add note',
                                onPressed: () =>
                                    _addJourneyNote(context, journey),
                              ),
                      ),
                    if (!widget.finished || photoValue != null)
                      _DetailRow(
                        key: const ValueKey('journey-detail-photos'),
                        label: 'Photos',
                        value: photoValue,
                        onTap: () => _showPhotosSheet(
                          context,
                          journey: journey,
                          picker: widget.photoPicker,
                          readOnly: widget.finished,
                        ),
                        action: widget.finished || photoCount > 0
                            ? null
                            : AppButton.tertiary(
                                key: const ValueKey('journey-photo-add'),
                                label: 'Add photo',
                                onPressed: () => _showPhotosSheet(
                                  context,
                                  journey: journey,
                                  picker: widget.photoPicker,
                                  readOnly: false,
                                ),
                              ),
                      ),
                    _DetailRow(
                      key: const ValueKey('journey-detail-shared'),
                      label: 'Shared',
                      // A row states its value OR carries its one action, never
                      // both: a finished trip with nobody on it is an empty
                      // row, and sharing it after the fact is still valid
                      // (the split is about the expenses, not the route). The
                      // action used to be hidden by `finished`, which left the
                      // Shared section with no way in on a completed trip.
                      value: (widget.sharedVisible || _prompted)
                          ? sharedValue
                          : null,
                      onTap: (widget.sharedVisible || _prompted)
                          ? () => setState(
                              () => _sharedExpanded = !_sharedExpanded,
                            )
                          : null,
                      action: (widget.sharedVisible || _prompted)
                          ? null
                          : AppButton.tertiary(
                              key: const ValueKey('journey-share-trip'),
                              label: 'Split expenses',
                              onPressed: () {
                                // Opening sharing is also opening its section,
                                // so the answer lands where the tap was.
                                setState(() {
                                  _sharedExpanded = true;
                                  _prompted = true;
                                });
                                widget.onShareTrip();
                              },
                            ),
                    ),
                    if (_sharedExpanded && (widget.sharedVisible || _prompted))
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                        child: TripSharedSection(
                          journeyId: journey.id,
                          showHeader: false,
                        ),
                      ),
                    // Saved places on this trip are read-only context; the
                    // row is only there when there is something to state.
                    if (widget.places.isNotEmpty)
                      _DetailRow(
                        key: const ValueKey('journey-detail-places'),
                        label: 'Places',
                        value: '${widget.places.length}',
                        onTap: () => _showPlacesSheet(context, widget.places),
                      ),
                    _DetailRow(
                      key: const ValueKey('journey-detail-log'),
                      label: 'Log',
                      action: AppButton.tertiary(
                        key: const ValueKey('journey-view-log'),
                        label: 'View log',
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => JourneyLogScreen(journey: journey),
                          ),
                        ),
                      ),
                    ),
                  ],
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}

/// Details share a trailing edge. Only reserve space for an actual value.
class _DetailRow extends StatelessWidget {
  const _DetailRow({
    super.key,
    required this.label,
    this.value,
    this.action,
    this.onTap,
  });

  final String label;
  final String? value;
  final Widget? action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        children: [
          Text(label, style: AppType.body(scheme)),
          const SizedBox(width: AppSpacing.xs),
          if (value != null)
            Expanded(
              child: Text(
                value!,
                textAlign: TextAlign.right,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppType.meta(scheme),
              ),
            ),
          if (action != null)
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: IntrinsicWidth(child: action!),
              ),
            ),
        ],
      ),
    );

    if (onTap == null) return row;
    return InkWell(
      onTap: onTap,
      borderRadius: AppRadii.controlRadius,
      child: row,
    );
  }
}

/// The trip's date and time, in the user's local zone.
String _moment(DateTime at) => displayDay(
  at.toLocal(),
  DateFormat('MMM d, h:mm a'),
  year: false,
  time: 'h:mm a',
);

/// Asks for a new planned end, then writes it.
///
/// The end is a plan, so it only has to be after the start; a time before it
/// would make every duration on the trip nonsense.
Future<void> pickJourneyPlannedEnd(
  BuildContext context,
  Journey journey,
) async {
  final provider = context.read<JourneyProvider>();
  final messenger = ScaffoldMessenger.of(context);
  final initial = journey.plannedEndTime ?? DateTime.now();

  final date = await pickCivilDate(
    context: context,
    initialDate: initial,
    firstDate: DateTime(2020),
    lastDate: DateTime.now().add(const Duration(days: 365)),
  );
  if (date == null || !context.mounted) return;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(initial),
  );
  if (time == null || !context.mounted) return;

  final picked = DateTime(
    date.year,
    date.month,
    date.day,
    time.hour,
    time.minute,
  );
  if (picked.isBefore(journey.startTime)) {
    messenger.showSnackBar(
      const SnackBar(content: Text('The end has to come after the start')),
    );
    return;
  }
  await provider.updateJourney(journey.copyWith(plannedEndTime: picked));
}

/// The log's one write: a note the user typed.
///
/// Lives here so the Details row and the log screen cannot grow two different
/// note dialogs.
Future<void> _addJourneyNote(BuildContext context, Journey journey) async {
  final controller = TextEditingController();
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Add a note'),
      content: TextField(
        key: const ValueKey('journey-note-text'),
        controller: controller,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(hintText: 'What happened'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            context.read<JourneyProvider>().addLogNote(
              journey.id,
              controller.text,
            );
            Navigator.pop(dialogContext);
          },
          child: const Text('Add note'),
        ),
      ],
    ),
  );
}

/// Every photo the trip has, in one sheet: the cover first, then one row per
/// stop.
///
/// Both the cover preview and Details open this collection.
Future<void> _showPhotosSheet(
  BuildContext context, {
  required Journey journey,
  required PhotoPicker picker,
  required bool readOnly,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _JourneyPhotosSheet(
      journeyId: journey.id,
      picker: picker,
      readOnly: readOnly,
    ),
  );
}

class _JourneyPhotosSheet extends StatelessWidget {
  const _JourneyPhotosSheet({
    required this.journeyId,
    required this.picker,
    required this.readOnly,
  });

  final String journeyId;
  final PhotoPicker picker;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<JourneyProvider>();
    final journey = provider.getJourneyById(journeyId);
    if (journey == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.xs,
            AppSpacing.md,
            AppSpacing.md,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Photos', style: AppType.rowTitle(scheme)),
              const SizedBox(height: AppSpacing.sm),
              _CoverPhoto(
                journey: journey,
                picker: picker,
                photos: provider.photos,
                readOnly: readOnly,
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                'Stops',
                style: AppType.label(scheme)
                    .copyWith(color: tokens.textSecondary),
              ),
              const SizedBox(height: AppSpacing.xs),
              for (final stop in journey.sortedStops)
                _StopPhotoRow(
                  journey: journey,
                  stop: stop,
                  picker: picker,
                  photos: provider.photos,
                  readOnly: readOnly,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One stop's photo: show it, replace it, remove it — or add one.
class _StopPhotoRow extends StatefulWidget {
  const _StopPhotoRow({
    required this.journey,
    required this.stop,
    required this.picker,
    required this.photos,
    required this.readOnly,
  });

  final Journey journey;
  final JourneyStop stop;
  final PhotoPicker picker;
  final PhotoStore photos;
  final bool readOnly;

  @override
  State<_StopPhotoRow> createState() => _StopPhotoRowState();
}

class _StopPhotoRowState extends State<_StopPhotoRow> {
  bool _busy = false;

  /// Coordinates only from a fix the app already holds — a photo never
  /// prompts for location.
  ({double? latitude, double? longitude}) _existingFix() {
    final position = context.read<LocationProvider>().currentPosition;
    return (latitude: position?.latitude, longitude: position?.longitude);
  }

  Future<void> _pick() async {
    final provider = context.read<JourneyProvider>();
    final journeyId = widget.journey.id;
    final stopId = widget.stop.id;
    setState(() => _busy = true);
    try {
      final photo = await capturePhoto(
        context,
        picker: widget.picker,
        store: widget.photos,
        location: _existingFix(),
      );
      if (photo == null) return;
      if (!mounted || !await provider.setStopPhoto(journeyId, stopId, photo)) {
        await provider.photos.delete(photo);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openViewer(LocalPhoto photo) async {
    final provider = context.read<JourneyProvider>();
    final journeyId = widget.journey.id;
    final stopId = widget.stop.id;
    final action = await showPhotoViewer(
      context,
      photo: photo,
      photos: widget.photos,
      onCrop: (before, after) =>
          provider.setStopPhoto(journeyId, stopId, after, expected: before),
    );
    if (!mounted) return;
    switch (action) {
      case PhotoViewerAction.replace:
        await _pick();
      case PhotoViewerAction.delete:
        await context.read<JourneyProvider>().setStopPhoto(
          widget.journey.id,
          widget.stop.id,
          null,
        );
      case null:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final photo = widget.stop.photo;

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        children: [
          Expanded(
            child: Text(
              widget.stop.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppType.body(scheme),
            ),
          ),
          if (_busy)
            const SizedBox(
              width: 40,
              height: 40,
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else if (photo != null)
            PhotoThumbnail(
              key: ValueKey('stop-photo-${widget.stop.id}'),
              photo: photo,
              photos: widget.photos,
              width: 40,
              height: 40,
              borderRadius: AppRadii.controlRadius,
              onTap: widget.readOnly ? null : () => _openViewer(photo),
            )
          else if (!widget.readOnly)
            AppButton.tertiary(
              key: ValueKey('stop-photo-add-${widget.stop.id}'),
              label: 'Add photo',
              onPressed: _pick,
            ),
        ],
      ),
    );
  }
}

/// The saved places filed against this trip, read-only.
Future<void> _showPlacesSheet(BuildContext context, List<Location> places) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) {
      final scheme = Theme.of(sheetContext).colorScheme;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.xs,
            AppSpacing.md,
            AppSpacing.md,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Places', style: AppType.rowTitle(scheme)),
              const SizedBox(height: AppSpacing.xs),
              for (final place in places)
                LedgerRow(
                  leading: const Icon(Icons.place_rounded, size: 20),
                  title: place.name,
                  meta: place.description.isEmpty ? null : place.description,
                ),
            ],
          ),
        ),
      );
    },
  );
}

/// Stamps an arrival, and asks about finishing the trip when that arrival is
/// the destination.
///
/// THE ONE BEHAVIOUR CHANGE: reaching the last stop is a strong hint that the
/// trip is over, so the app offers to end it. It never ends on its own — the
/// trip stays running unless the user says Complete — and a waypoint never
/// asks, because a stop along the way is not the end of anything.
Future<void> markArrivedOnRoute(
  BuildContext context,
  Journey journey,
  JourneyStop stop,
) async {
  final tutorial = TutorialController.maybeOf(context);
  final provider = context.read<JourneyProvider>();
  await provider.markArrived(journey.id, stop.id);
  // The tour's arrival step is the destination alone: a waypoint is a stop
  // along the way, not the end of the mission.
  if (stop.role == JourneyStopRole.destination) {
    tutorial?.signal('journey.goaArrived');
  }
  if (!context.mounted) return;

  // A manual "Mark arrived" on a waypoint means the user is THERE now, so
  // coordinate capture pauses exactly like the arrival watcher's path. The
  // destination is exempt: reaching it ends the trip rather than parking it.
  final marked = provider
      .getJourneyById(journey.id)
      ?.stops
      .where((s) => s.id == stop.id)
      .firstOrNull;
  if (marked?.isAtStop == true) {
    await context.read<JourneyTrackProvider?>()?.pauseForStop(
      journeyId: journey.id,
      stopId: stop.id,
      at: clock.now(),
    );
  }
  if (!context.mounted) return;
  if (stop.role != JourneyStopRole.destination) return;

  final current = provider.getJourneyById(journey.id);
  if (current == null || current.status != JourneyStatus.active) return;

  final complete = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Complete this journey?'),
      actions: [
        TextButton(
          key: const ValueKey('journey-confirm-not-yet'),
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Not yet'),
        ),
        TutorialTarget(
          name: 'journey.confirmComplete',
          child: FilledButton(
            key: const ValueKey('journey-confirm-complete'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Complete'),
          ),
        ),
      ],
    ),
  );
  if (complete == true) {
    await provider.completeJourney(journey.id);
    tutorial?.signal('journey.completed');
  }
}

/// The trip's full log, on its own screen.
///
/// It is DERIVED from the trip's data every build (see [buildJourneyLog]) and
/// stored nowhere, so the feed can never disagree with the record. Sorted by
/// time, oldest first.
class JourneyLogScreen extends StatelessWidget {
  const JourneyLogScreen({super.key, required this.journey});

  final Journey journey;

  @override
  Widget build(BuildContext context) {
    final current =
        context.select<JourneyProvider, Journey?>(
          (p) => p.getJourneyById(journey.id),
        ) ??
        journey;
    final transactions = context.watch<TransactionProvider>();
    final currencySymbol = context.select<SettingsProvider, String>(
      (s) => s.currency.symbol,
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Log')),
      body: FutureBuilder<List<Transaction>>(
        future: transactions.getLiveTransactionsForJourney(current.id),
        builder: (context, snapshot) {
          final entries = buildJourneyLog(
            current,
            snapshot.data ?? const <Transaction>[],
          );
          return ListView(
            key: const ValueKey('journey-log-screen'),
            padding: AppSpacing.screenPadding,
            children: [
              _JourneyLogFeed(
                journey: current,
                entries: entries,
                currencySymbol: currencySymbol,
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The log feed itself: day groups, one time-rail row per event.
class _JourneyLogFeed extends StatelessWidget {
  const _JourneyLogFeed({
    required this.journey,
    required this.entries,
    required this.currencySymbol,
  });

  final Journey journey;
  final List<JourneyLogEntry> entries;
  final String currencySymbol;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    final days = <DateTime, List<JourneyLogEntry>>{};
    for (final entry in entries) {
      days
          .putIfAbsent(
            DateTime(entry.at.year, entry.at.month, entry.at.day),
            () => [],
          )
          .add(entry);
    }

    return Column(
      key: const ValueKey('journey-log'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final day in days.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppFormat.shortDate(day.key),
                  style: AppType.label(colorScheme),
                ),
                const SizedBox(height: AppSpacing.xxs),
                for (var i = 0; i < day.value.length; i++)
                  _LogEntryRow(
                    entry: day.value[i],
                    isLast: i == day.value.length - 1,
                    currencySymbol: currencySymbol,
                    onDeleteNote: day.value[i].noteId == null
                        ? null
                        : () => context.read<JourneyProvider>().deleteLogNote(
                            journey.id,
                            day.value[i].noteId!,
                          ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Picks a new start time for a journey, date and time.
///
/// Separate from the header on purpose rather than inlined: the pickers are
/// modal and the header is a `StatelessWidget` that rebuilds on every provider
/// change, so a method opening dialogs from here would fire on unrelated
/// rebuilds.
Future<void> pickJourneyStartTime(BuildContext context, Journey journey) async {
  final journeys = context.read<JourneyProvider>();
  final messenger = ScaffoldMessenger.of(context);
  final now = clock.now();
  final latest =
      journey.endTime ??
      (journey.status == JourneyStatus.upcoming
          ? now.add(const Duration(days: 365))
          : now);

  final date = await pickCivilDate(
    context: context,
    helpText: 'Journey start date',
    initialDate: journey.startTime,
    firstDate: DateTime(2020),
    lastDate: latest,
  );
  if (date == null || !context.mounted) return;

  final time = await showTimePicker(
    context: context,
    helpText: 'Journey start time',
    initialTime: TimeOfDay.fromDateTime(journey.startTime),
  );
  if (time == null || !context.mounted) return;

  final picked = DateTime(
    date.year,
    date.month,
    date.day,
    time.hour,
    time.minute,
  );
  final earlierEnd = journey.endTime ?? journey.plannedEndTime;
  if (picked.isAfter(latest) ||
      (earlierEnd != null && picked.isAfter(earlierEnd))) {
    messenger.showSnackBar(
      const SnackBar(content: Text('Choose a start on or before the end.')),
    );
    return;
  }
  final original = journey.startTime.toLocal();
  if (picked ==
      DateTime(
        original.year,
        original.month,
        original.day,
        original.hour,
        original.minute,
      )) {
    return;
  }

  final firstStop = journeys.getJourneyById(journey.id)?.firstRecordedStop;
  final firstStopTime = firstStop?.arrivedAt ?? firstStop?.departedAt;
  if (firstStopTime != null && picked.isAfter(firstStopTime)) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          'Choose a start on or before ${firstStop!.name} at ${_moment(firstStopTime)}.',
        ),
      ),
    );
    return;
  }

  try {
    var trim = false;
    if (picked.isAfter(original)) {
      final [count, expenses] = await Future.wait([
        journeys.pointsBeforeStart(journey.id, picked),
        journeys.expensesBeforeStart(journey.id, picked),
      ]);
      if (!context.mounted) return;
      if (count > 0 || expenses > 0) {
        final expenseMessage =
            '$expenses linked ${expenses == 1 ? 'expense was' : 'expenses were'} '
            'filed before ${_moment(picked)}. ${expenses == 1 ? 'It will stay' : 'They will stay'} linked to this journey.';
        final choice = await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: Text(
              count > 0
                  ? 'Remove earlier GPS points?'
                  : 'Move the journey start?',
            ),
            scrollable: true,
            content: Text(
              [
                if (count > 0)
                  '$count ${count == 1 ? 'point was' : 'points were'} recorded '
                      'before ${_moment(picked)}. Removing them permanently trims '
                      'the start of the route.',
                if (expenses > 0) expenseMessage,
              ].join('\n\n'),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: Text(count > 0 ? 'Keep points' : 'Move start'),
              ),
              if (count > 0)
                FilledButton(
                  onPressed: () => Navigator.pop(dialog, true),
                  child: const Text('Remove points'),
                ),
            ],
          ),
        );
        if (choice == null || !context.mounted) return;
        trim = choice;
      }
    }
    final saved = await journeys.editJourneyStart(
      journey.id,
      picked,
      trimEarlier: trim,
    );
    if (!saved) throw StateError('Start could not be saved.');
  } catch (_) {
    if (messenger.mounted) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not update the journey start.')),
      );
    }
  }
}

/// The Pack row's one sheet: link a list the user already keeps, or make one
/// for this trip.
///
/// Both entry points on the row — the tap and the empty-state "Link a pack" —
/// land here, so the trip can never grow two different pack doors.
///
/// Each option runs from its own row's tap. A flow started after awaiting the
/// sheet would resume in the zone the sheet was opened from, which under a
/// widget test is the fake clock — where a storage write can never finish.
Future<void> _showPackSheet(BuildContext context, Journey journey) async {
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => _PackSheet(
      onLinkExisting: () {
        Navigator.pop(sheetContext);
        showJourneyPacks(context, journey);
      },
      onMakeForTrip: () {
        Navigator.pop(sheetContext);
        _packForTrip(context, journey);
      },
    ),
  );
}

/// The two options, titled so the sheet says what it is for.
class _PackSheet extends StatelessWidget {
  const _PackSheet({required this.onLinkExisting, required this.onMakeForTrip});

  final VoidCallback onLinkExisting;
  final VoidCallback onMakeForTrip;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.xs,
          AppSpacing.md,
          AppSpacing.md,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Pack', style: AppType.rowTitle(scheme)),
            const SizedBox(height: AppSpacing.xs),
            ListTile(
              key: const ValueKey('link-existing-pack'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.inventory_2_outlined),
              title: const Text('Link an existing pack'),
              onTap: onLinkExisting,
            ),
            ListTile(
              key: const ValueKey('pack-for-this-trip'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.playlist_add_check_rounded),
              title: const Text('Make a pack for this trip'),
              onTap: onMakeForTrip,
            ),
          ],
        ),
      ),
    );
  }
}

/// Creates the trip's pack through the provider and opens it.
///
/// The one flow behind the Pack sheet's "Make a pack for this trip": one
/// behaviour, so there is never a second list created in parallel.
Future<void> _packForTrip(BuildContext context, Journey journey) async {
  final provider = context.read<ChecklistProvider>();
  final messenger = ScaffoldMessenger.of(context);
  final created = await provider.packForJourney(journey);
  if (!context.mounted) return;
  if (created == null) {
    messenger.showSnackBar(
      const SnackBar(content: Text('Already packed for this trip')),
    );
    return;
  }
  await Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => ChecklistDetailScreen(checklist: created),
    ),
  );
}

class _JourneyActions extends StatelessWidget {
  const _JourneyActions({
    required this.onReplay,
    required this.onCompare,
    required this.onShare,
  });
  final VoidCallback? onReplay, onCompare;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    if (onCompare == null) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          icon: const Icon(Icons.ios_share_rounded, size: 18),
          label: const Text('Share journey'),
          onPressed: onShare,
        ),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth / (onReplay == null ? 2 : 3);
        final size = MediaQuery.textScalerOf(context).scale(12);
        final short = width < size * 9;
        final iconsOnly = width < size * 4.9;
        Widget action(IconData icon, String label, VoidCallback onPressed) {
          return Expanded(
            child: Tooltip(
              message: label,
              excludeFromSemantics: true,
              child: Semantics(
                button: true,
                label: label,
                excludeSemantics: true,
                onTap: onPressed,
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: onPressed,
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 52),
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(
                      vertical: 9,
                      horizontal: 2,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(icon, color: scheme.primary, size: 21),
                        if (!iconsOnly) ...[
                          const SizedBox(height: 4),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              short ? label.split(' ').first : label,
                              maxLines: 1,
                              style: AppType.label(
                                scheme,
                              ).copyWith(color: scheme.primary, fontSize: 12),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            key: const ValueKey('journey-actions'),
            children: [
              if (onReplay != null)
                action(
                  Icons.play_circle_outline_rounded,
                  'Replay journey',
                  onReplay!,
                ),
              action(Icons.route_outlined, 'Compare paths', onCompare!),
              action(Icons.ios_share_rounded, 'Share journey', onShare),
            ],
          ),
        );
      },
    );
  }
}

/// The trip's name, its state, and its clock.
///
/// "Home to Riverside" with the status chip beside it, then one meta line —
/// "Left Nov 23, 11:59 PM" — with the elapsed time on the right while the trip
/// is running. Every time is local: the formatter converts at the edge.
class _JourneyHeader extends StatelessWidget {
  const _JourneyHeader({required this.journey, required this.onDetails});
  final VoidCallback onDetails;

  final Journey journey;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);
    final status = journey.status;

    final statusColor = status == JourneyStatus.active
        ? tokens.primary
        : tokens.textSecondary;

    // A finished trip is a record: the header states the range it covered, in
    // the same words the Trips row uses. A running or planned trip keeps the
    // one instant it is about — when it left, or when it starts.
    final meta = switch (status) {
      JourneyStatus.completed => journeyRangeLabel(journey),
      JourneyStatus.upcoming => 'Starts ${_moment(journey.startTime)}',
      JourneyStatus.active => 'Left ${_moment(journey.startTime)}',
      JourneyStatus.draft => 'Left ${_moment(journey.startTime)}',
    };

    // The right-hand fact is how long it took for a finished trip, and how
    // long it has run for a live one. A zero-length trip has no duration to
    // state — it is the one case where a duration would print as zero.
    final showDuration =
        status == JourneyStatus.active ||
        (status == JourneyStatus.completed && journey.durationMinutes > 0);

    // A finished trip reads its duration in words under an hour: the spec
    // says `5 min`, not the compact `5m` the running card and widget use.
    // Longer trips keep the app's existing compact style (`1h 5m`).
    final durationLabel =
        status == JourneyStatus.completed && journey.durationMinutes < 60
        ? '${journey.durationMinutes} min'
        : journey.durationText;

    final ink = isDaypass ? colorScheme.onPrimary : colorScheme.onSurface;
    final title = Semantics(
      header: true,
      child: Text(
        journeyRouteTitle(journey),
        key: const ValueKey('journey-header-title'),
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
        style: AppType.screenTitleOf(context)
            .copyWith(color: ink, fontSize: isDaypass ? 30 : null),
      ),
    );
    final edit = IconButton(
      key: const ValueKey('journey-details-toggle'),
      tooltip: 'Journey details',
      color: ink,
      icon: const Icon(Icons.info_outline_rounded),
      onPressed: onDetails,
    );
    final statusMark = Row(
      key: const ValueKey('journey-status-chip'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          switch (status) {
            JourneyStatus.draft => Icons.edit_note_rounded,
            JourneyStatus.active => Icons.directions_rounded,
            JourneyStatus.upcoming => Icons.event_available_outlined,
            JourneyStatus.completed => Icons.flag_outlined,
          },
          size: 16,
          color: isDaypass ? ink : statusColor,
        ),
        const SizedBox(width: AppSpacing.xxs),
        Flexible(
          child: Text(
            status.label,
            style: AppType.label(colorScheme)
                .copyWith(color: isDaypass ? ink : statusColor),
          ),
        ),
      ],
    );
    final elapsed = Text(
      durationLabel,
      key: const ValueKey('journey-header-elapsed'),
      style: AppType.meta(colorScheme).copyWith(
        color: isDaypass ? colorScheme.onSurface : null,
        fontFeatures: AppType.tabularFigures,
      ),
    );
    final time = InkWell(
      key: const ValueKey('journey-start-edit'),
      onTap: () => pickJourneyStartTime(context, journey),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: [
            Flexible(
              child: Text(
                meta,
                key: const ValueKey('journey-header-meta'),
                style: AppType.meta(colorScheme)
                    .copyWith(color: isDaypass ? colorScheme.onSurface : null),
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Icon(
              Icons.calendar_today_outlined,
              size: 16,
              color: isDaypass ? colorScheme.onSurface : tokens.textSecondary,
            ),
          ],
        ),
      ),
    );
    if (isDaypass) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Material(
              color: colorScheme.primary,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 6, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    statusMark,
                    const SizedBox(height: 4),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: title),
                        edit,
                      ],
                    ),
                  ],
                ),
              ),
            ),
            Material(
              color: colorScheme.surfaceContainerHigh,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: LayoutBuilder(
                  builder: (ctx, box) {
                    final narrow =
                        box.maxWidth < 280 ||
                        MediaQuery.textScalerOf(ctx).scale(14) > 18;
                    if (narrow) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          time,
                          if (showDuration)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: elapsed,
                            ),
                        ],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(flex: 3, child: time),
                        if (showDuration) ...[
                          const SizedBox(width: 10),
                          Flexible(
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: elapsed,
                            ),
                          ),
                        ],
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: colorScheme.primary, width: 3)),
      ),
      child: Padding(
        padding: const EdgeInsets.only(left: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: title),
                edit,
              ],
            ),
            time,
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 4,
              children: [statusMark, if (showDuration) elapsed],
            ),
          ],
        ),
      ),
    );
  }
}

/// The trip's cover photo, or a placeholder that offers to add one.
///
/// The placeholder is not a broken state: a cover is optional, and most trips
/// will not have one. It still occupies the same height as a real cover, so
/// choosing a photo does not move everything below it.
class _CoverPhoto extends StatefulWidget {
  const _CoverPhoto({
    required this.journey,
    required this.picker,
    required this.photos,
    this.readOnly = false,
  });

  final Journey journey;
  final PhotoPicker picker;
  final PhotoStore photos;

  /// A finished trip is a record: its photos are read, not edited.
  final bool readOnly;

  @override
  State<_CoverPhoto> createState() => _CoverPhotoState();
}

class _CoverPhotoState extends State<_CoverPhoto> {
  /// A cover is 180 tall; the offer to add one is a 72 strip, because the
  /// empty state is an action, not a picture of an absence.
  static const double _height = 180;
  static const double _emptyHeight = 72;
  bool _busy = false;

  Future<void> _pick() async {
    final provider = context.read<JourneyProvider>();
    final journeyId = widget.journey.id;
    setState(() => _busy = true);
    try {
      final photo = await capturePhoto(
        context,
        picker: widget.picker,
        store: widget.photos,
        location: _existingFix(),
      );
      if (photo != null) {
        if (!mounted || !await provider.setJourneyCover(journeyId, photo)) {
          await provider.photos.delete(photo);
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Coordinates only from a fix the app already holds — see the checklist row
  /// for why a photo never prompts for location.
  ({double? latitude, double? longitude}) _existingFix() {
    final position = context.read<LocationProvider>().currentPosition;
    return (latitude: position?.latitude, longitude: position?.longitude);
  }

  Future<void> _openViewer(LocalPhoto photo) async {
    final provider = context.read<JourneyProvider>();
    final journeyId = widget.journey.id;
    final action = await showPhotoViewer(
      context,
      photo: photo,
      photos: widget.photos,
      onCrop: (before, after) =>
          provider.setJourneyCover(journeyId, after, expected: before),
    );
    if (!mounted) return;
    switch (action) {
      case PhotoViewerAction.replace:
        await _pick();
      case PhotoViewerAction.delete:
        await context.read<JourneyProvider>().setJourneyCover(
          widget.journey.id,
          null,
        );
      case null:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);
    final photo = widget.journey.coverPhoto;

    if (_busy) {
      return SizedBox(
        key: const ValueKey('journey-cover'),
        height: _height,
        child: Center(child: CircularProgressIndicator(color: tokens.primary)),
      );
    }

    if (photo == null) {
      if (widget.readOnly) {
        return Ink(
          key: const ValueKey('journey-cover-empty'),
          height: _emptyHeight,
          decoration: BoxDecoration(
            color: tokens.field,
            borderRadius: AppRadii.controlRadius,
          ),
          child: Center(
            child: Text('No cover photo', style: AppType.label(colorScheme)),
          ),
        );
      }
      // A FLAT STRIP, not a 132px gradient pretending to be a photo. A cover
      // is optional; the empty state is one action at a height that admits it.
      return InkWell(
        key: const ValueKey('journey-cover-add'),
        onTap: _pick,
        borderRadius: AppRadii.controlRadius,
        child: Ink(
          height: _emptyHeight,
          decoration: BoxDecoration(
            color: tokens.field,
            borderRadius: AppRadii.controlRadius,
          ),
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.add_a_photo_outlined,
                  size: 18,
                  color: tokens.textSecondary,
                ),
                const SizedBox(width: AppSpacing.xs),
                Text('Add photo', style: AppType.label(colorScheme)),
              ],
            ),
          ),
        ),
      );
    }

    return Stack(
      key: const ValueKey('journey-cover'),
      children: [
        PhotoThumbnail(
          photo: photo,
          photos: widget.photos,
          width: double.infinity,
          height: _height,
          borderRadius: AppRadii.controlRadius,
          onTap: widget.readOnly ? null : () => _openViewer(photo),
        ),
        if (!widget.readOnly)
          Positioned(
            right: AppSpacing.xs,
            bottom: AppSpacing.xs,
            child: IconButton.filledTonal(
              key: const ValueKey('journey-cover-change'),
              onPressed: () => _openViewer(photo),
              icon: const Icon(Icons.photo_camera_outlined, size: 18),
            ),
          ),
      ],
    );
  }
}

// ===== THE ROUTE, THE JOURNEY LOG AND THE TOTAL LOG =====
//
// Three sections of one trip record. They read the same Journey, write
// through JourneyProvider, and derive everything that CAN be derived — the
// log stores nothing, the buckets are computed, the stops are what the user
// edits.

/// The add-stop dialog, shared by the route timeline and the Journey tab's
/// quick action.
///
/// One dialog because the quick action writes exactly the same record the
/// timeline does: a stop planted after [afterStopId], or before the
/// destination when no anchor is given.
Future<void> showAddStopDialog(
  BuildContext context, {
  required Journey journey,
  required String? afterStopId,
}) async {
  final nameController = TextEditingController();
  final notesController = TextEditingController();
  DateTime? arrivedAt;
  // Only meaningful on a running trip: are you standing here now, or logging
  // a stop after the fact?
  bool? atStopNow;
  String? arrivalError;
  bool capturing = false;
  bool writing = false;
  final running = journey.status == JourneyStatus.active;
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setDialogState) {
        Future<void> pickArrival() async {
          final initial = arrivedAt ?? DateTime.now();
          final date = await pickCivilDate(
            context: context,
            initialDate: initial,
            firstDate: DateTime(2000),
            lastDate: DateTime.now(),
          );
          if (date == null || !context.mounted) return;
          final time = await showTimePicker(
            context: context,
            initialTime: TimeOfDay.fromDateTime(initial),
          );
          if (time == null || !context.mounted) return;
          setDialogState(() {
            arrivedAt = DateTime(
              date.year,
              date.month,
              date.day,
              time.hour,
              time.minute,
            );
            arrivalError = null;
          });
        }

        Future<void> saveStop({
          double? latitude,
          double? longitude,
          DateTime? arrival,
          DateTime? loggedAt,
          bool pauseTracking = false,
          bool atStop = false,
        }) async {
          final provider = context.read<JourneyProvider>();
          final current = provider.getJourneyById(journey.id);
          if (current == null ||
              (running && current.status != JourneyStatus.active)) {
            setDialogState(() {
              capturing = false;
              arrivalError = 'This journey has already ended.';
            });
            return;
          }
          final bounds = _arrivalBoundsForInsertion(
            current,
            afterStopId,
            live: atStop,
          );
          final error = _arrivalOrderError(
            arrival,
            earliest: bounds.earliest,
            latest: bounds.latest,
          );
          if (error != null) {
            setDialogState(() {
              capturing = false;
              arrivalError = error;
            });
            return;
          }
          if (writing || ModalRoute.isCurrentOf(context) != true) return;
          setDialogState(() => writing = true);
          final added = await provider.addStop(
            journey.id,
            nameController.text,
            notes: notesController.text,
            afterStopId: afterStopId,
            arrivedAt: arrival,
            loggedAt: loggedAt,
            latitude: latitude,
            longitude: longitude,
            atStop: atStop,
          );
          if (added == null) {
            if (!context.mounted) return;
            setDialogState(() {
              writing = false;
              capturing = false;
              arrivalError = 'Couldn’t save this stop. Try again.';
            });
            return;
          }
          if (pauseTracking) {
            if (!context.mounted) return;
            // The stop is the current one now: coordinate capture stops until
            // the user says they started moving again.
            await context.read<JourneyTrackProvider?>()?.pauseForStop(
              journeyId: journey.id,
              stopId: added.id,
              at: arrival ?? DateTime.now(),
            );
          }
          if (context.mounted && ModalRoute.isCurrentOf(context) == true) {
            Navigator.pop(dialogContext);
          }
        }

        Future<void> onSave() async {
          if (writing || capturing) return;
          if (nameController.text.trim().isEmpty) {
            setDialogState(() => arrivalError = 'Enter a stop name.');
            return;
          }
          FocusScope.of(context).unfocus();
          if (running && atStopNow == true) {
            final at = clock.now();
            setDialogState(() {
              capturing = true;
              arrivalError = null;
            });
            final locations = context.read<LocationProvider>();
            await locations.updateCurrentPosition();
            if (!context.mounted || ModalRoute.isCurrentOf(context) != true) {
              return;
            }
            final fix = locations.currentPosition;
            if (locations.status != LocationStatus.ready || fix == null) {
              // Never pretend a coordinate was captured. Say what failed and
              // let the user keep the stop without one.
              setDialogState(() => capturing = false);
              final saveAnyway = await showDialog<bool>(
                context: context,
                builder: (failedContext) => AlertDialog(
                  title: const Text('Could not get your location'),
                  content: Text(
                    locations.error ??
                        'No location fix was available. The stop can still be '
                            'saved without coordinates.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(failedContext, false),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(failedContext, true),
                      child: const Text('Save without location'),
                    ),
                  ],
                ),
              );
              if (saveAnyway != true || !context.mounted) return;
              // "I am here" without a fix is still a LIVE arrival: stamp now
              // and pause, just without coordinates. Leaving the arrival null
              // would make the banner and the pause disagree with the answer
              // the user just gave.
              await saveStop(
                arrival: at,
                loggedAt: at,
                pauseTracking: true,
                atStop: true,
              );
              return;
            }

            await saveStop(
              latitude: fix.latitude,
              longitude: fix.longitude,
              arrival: at,
              loggedAt: at,
              pauseTracking: true,
              atStop: true,
            );
            return;
          }

          await saveStop(arrival: arrivedAt);
        }

        return AlertDialog(
          title: const Text('Add stop'),
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 12,
          ),
          titlePadding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 8,
          ),
          content: AbsorbPointer(
            absorbing: capturing || writing,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    key: const ValueKey('add-stop-name'),
                    controller: nameController,
                    autofocus: true,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(hintText: 'Stop name'),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  if (running) ...[
                    Text(
                      'Are you here now?',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Wrap(
                      spacing: AppSpacing.xs,
                      children: [
                        ChoiceChip(
                          key: const ValueKey('add-stop-at-yes'),
                          label: const Text('Yes'),
                          selected: atStopNow == true,
                          onSelected: (_) => setDialogState(() {
                            atStopNow = true;
                            arrivalError = null;
                          }),
                        ),
                        ChoiceChip(
                          key: const ValueKey('add-stop-at-no'),
                          label: const Text('No'),
                          selected: atStopNow == false,
                          onSelected: (_) => setDialogState(() {
                            atStopNow = false;
                          }),
                        ),
                      ],
                    ),
                  ],
                  // A stop added after the fact is the common repair. Asking for
                  // its time here saves a second trip through the stop menu.
                  // While the user is standing there, "now" IS the arrival.
                  if (!running || atStopNow != true)
                    ListTile(
                      key: const ValueKey('add-stop-arrival'),
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.schedule_rounded),
                      title: Text(
                        arrivedAt == null
                            ? 'Not arrived yet'
                            : displayDay(
                                arrivedAt!.toLocal(),
                                DateFormat.yMMMd().add_Hm(),
                                time: 'HH:mm',
                              ),
                      ),
                      subtitle: const Text('Optional arrival time'),
                      trailing: arrivedAt == null
                          ? null
                          : IconButton(
                              tooltip: 'Clear arrival time',
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () => setDialogState(() {
                                arrivedAt = null;
                                arrivalError = null;
                              }),
                            ),
                      onTap: pickArrival,
                    ),
                  if (arrivalError != null)
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.xxs),
                      child: Text(
                        arrivalError!,
                        key: const ValueKey('add-stop-arrival-error'),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  const SizedBox(height: AppSpacing.xs),
                  TextField(
                    controller: notesController,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      hintText: 'Note (optional)',
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: writing ? null : () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: writing || capturing || (running && atStopNow == null)
                  ? null
                  : onSave,
              child: Text(
                writing
                    ? 'Saving…'
                    : capturing
                    ? 'Finding location…'
                    : 'Save stop',
              ),
            ),
          ],
        );
      },
    ),
  );
}

/// The line under a stop's name: when it was left or reached, how long the leg
/// into it was, and how long the user stayed.
///
/// The origin says when the trip left; every other stop says when it was
/// reached. Same-day times stay time-only — the reader is already inside the
/// trip's days, and a triplicate date was noise on every arrival row. A stop
/// from another day carries its date: a multi-day trip's second-day arrival
/// must not read as if it happened this morning.
///
/// A non-origin stop also names the leg into it (`· 70 min from Pokhara`) when
/// the previous DISPLAY stop has a timestamp. The previous stop's departure is
/// the honest start of the leg; without one its arrival is the best the record
/// has. The leg is derived here, never stored.
///
/// A folded `Reached X` waypoint hands its arrival to the real stop before
/// this runs (see [Journey.displayRouteStops]), so a destination that never
/// got its own stamp still reads when it was actually reached.
///
/// [AppFormat] converts to the user's zone at its edge: an arrival captured
/// from the position stream is a UTC instant, and printing it raw would put a
/// Nepal phone's clock hours out.
String? stopMetaLabel(
  Journey journey,
  JourneyStop stop, {
  JourneyStop? previous,
  DateTime? now,
}) {
  final current = (now ?? clock.now()).toLocal();

  String atStopLabel(String verb, DateTime at) {
    final local = at.toLocal();
    final sameDay =
        local.year == current.year &&
        local.month == current.month &&
        local.day == current.day;
    return sameDay
        ? '$verb ${AppFormat.time(local)}'
        : '$verb ${displayDay(local, DateFormat('d MMM, h:mm a'), year: false, time: 'h:mm a')}';
  }

  String? meta;
  DateTime? at;
  switch (stop.role) {
    case JourneyStopRole.origin:
      at = stop.arrivedAt ?? journey.startTime;
      // A planned trip has not left; it starts. "Left 7:00 AM" on a trip that
      // has not begun was the lie A10 names. Once Start now runs, the status
      // is active and this reads "Left ..." again.
      meta = atStopLabel(
        journey.status == JourneyStatus.upcoming ? 'Starts' : 'Left',
        at,
      );
      break;
    case JourneyStopRole.destination:
      at = stop.arrivedAt ?? journey.endTime;
      meta = at == null ? null : atStopLabel('Arrived', at);
      break;
    case JourneyStopRole.waypoint:
      at = stop.arrivedAt;
      meta = at == null ? null : atStopLabel('Arrived', at);
      break;
  }

  final parts = <String>[?meta];

  if (stop.role != JourneyStopRole.origin && at != null && previous != null) {
    // The leg starts when the previous stop was left. A stop that was only
    // reached and never departed (a historical record) still has an arrival,
    // and it is the only start time the record can offer.
    final from = previous.departedAt ?? previous.arrivedAt;
    if (from != null && !at.isBefore(from)) {
      parts.add('${at.difference(from).inMinutes} min from ${previous.name}');
    }
  }

  final dwell = stop.dwellMinutes;
  if (dwell != null) parts.add('$dwell min here');

  return parts.isEmpty ? null : parts.join(' · ');
}

/// Parses a coordinate pair pasted into one field: `27.7, 85.3`, `27.7 85.3`
/// or either wrapped in brackets.
///
/// Returns null unless the text holds EXACTLY two numbers. A single number is
/// a half-filled form, not a pair, and a caller that guessed the missing half
/// would put the stop on the wrong continent.
({double latitude, double longitude})? parseCoordinatePair(String text) {
  var value = text.trim();
  if (value.isEmpty) return null;
  // Tolerate the shape Maps copies: `(27.7172, 85.3240)`.
  while (value.startsWith('(') ||
      value.startsWith('[') ||
      value.startsWith('{')) {
    value = value.substring(1).trimLeft();
  }
  while (value.endsWith(')') || value.endsWith(']') || value.endsWith('}')) {
    value = value.substring(0, value.length - 1).trimRight();
  }
  final parts = value
      .split(RegExp(r'[,\s]+'))
      .where((part) => part.isNotEmpty)
      .toList();
  if (parts.length != 2) return null;
  final latitude = double.tryParse(parts[0]);
  final longitude = double.tryParse(parts[1]);
  if (latitude == null ||
      longitude == null ||
      !latitude.isFinite ||
      !longitude.isFinite) {
    return null;
  }
  return (latitude: latitude, longitude: longitude);
}

/// The inline refusal for a latitude/longitude pair, or null when both are
/// valid.
///
/// Both fields are required TOGETHER: a latitude alone does not name a point.
/// The ranges are the real ones, not a lenient guess — a swapped pair usually
/// reads as latitude 85, which this catches.
String? coordinatePairError(String latitudeText, String longitudeText) {
  final latitude = latitudeText.trim();
  final longitude = longitudeText.trim();
  if (latitude.isEmpty && longitude.isEmpty) {
    return 'Enter both latitude and longitude.';
  }
  if (latitude.isEmpty || longitude.isEmpty) {
    return 'Enter both latitude and longitude.';
  }
  final lat = double.tryParse(latitude);
  if (lat == null || !lat.isFinite || lat < -90 || lat > 90) {
    return 'Latitude must be a number between -90 and 90.';
  }
  final lng = double.tryParse(longitude);
  if (lng == null || !lng.isFinite || lng < -180 || lng > 180) {
    return 'Longitude must be a number between -180 and 180.';
  }
  return null;
}

/// Coordinates as the app writes them: five decimals, or the honest dash.
String formatCoordinates(double? latitude, double? longitude) {
  if (latitude == null ||
      longitude == null ||
      !latitude.isFinite ||
      !longitude.isFinite) {
    return 'Not recorded';
  }
  return '${latitude.toStringAsFixed(5)}, ${longitude.toStringAsFixed(5)}';
}

/// Adds or corrects a stop's point without touching its log.
///
/// The dialog is the same one the stop menu and the stop editor open, so the
/// three surfaces cannot grow three validators. Saving is one [updateStop]
/// with latitude/longitude only: loggedAt, arrivedAt, departedAt and atStop are
/// facts the location editor does not own.
Future<void> showStopLocationDialog(
  BuildContext context, {
  required Journey journey,
  required JourneyStop stop,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _StopLocationDialog(journey: journey, stop: stop),
  );
}

class _StopLocationDialog extends StatefulWidget {
  const _StopLocationDialog({required this.journey, required this.stop});

  final Journey journey;
  final JourneyStop stop;

  @override
  State<_StopLocationDialog> createState() => _StopLocationDialogState();
}

class _StopLocationDialogState extends State<_StopLocationDialog> {
  late final TextEditingController _latitude = TextEditingController(
    text: widget.stop.latitude?.toStringAsFixed(5) ?? '',
  );
  late final TextEditingController _longitude = TextEditingController(
    text: widget.stop.longitude?.toStringAsFixed(5) ?? '',
  );

  String? _error;
  bool _locating = false;
  bool _writing = false;
  bool _absorbing = false;

  @override
  void dispose() {
    _latitude.dispose();
    _longitude.dispose();
    super.dispose();
  }

  /// A pasted `lat, lng` fills BOTH fields, so a Maps copy-paste is one move
  /// rather than a copy into one field and a copy into the other.
  void _absorbPair(String text) {
    if (_absorbing) return;
    final pair = parseCoordinatePair(text);
    if (pair == null) return;
    _absorbing = true;
    _setField(_latitude, pair.latitude.toStringAsFixed(5));
    _setField(_longitude, pair.longitude.toStringAsFixed(5));
    _absorbing = false;
  }

  /// Writes [text] with the caret at its end, so the field stays editable
  /// after a paste has filled it.
  void _setField(TextEditingController controller, String text) {
    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  Future<void> _useCurrentLocation() async {
    final locations = context.read<LocationProvider?>();
    if (locations == null) {
      setState(() => _error = 'Location is not available right now.');
      return;
    }
    setState(() {
      _locating = true;
      _error = null;
    });
    final original = (_latitude.text, _longitude.text);
    await locations.updateCurrentPosition();
    if (!mounted) return;
    if (original != (_latitude.text, _longitude.text)) {
      setState(() => _locating = false);
      return;
    }
    final fix = locations.currentPosition;
    if (locations.status != LocationStatus.ready || fix == null) {
      setState(() {
        _locating = false;
        _error = locations.error ?? 'Could not get a GPS fix. Try again.';
      });
      return;
    }
    setState(() {
      _locating = false;
      _setField(_latitude, fix.latitude.toStringAsFixed(5));
      _setField(_longitude, fix.longitude.toStringAsFixed(5));
    });
  }

  Future<void> _save() async {
    final error = coordinatePairError(_latitude.text, _longitude.text);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    final latitude = double.parse(_latitude.text.trim());
    final longitude = double.parse(_longitude.text.trim());
    await _writeLocation(latitude, longitude);
  }

  Future<void> _writeLocation(double? latitude, double? longitude) async {
    if (_writing || _locating) return;
    FocusScope.of(context).unfocus();
    setState(() => _writing = true);
    final journeys = context.read<JourneyProvider>();
    await journeys.updateStop(
      widget.journey.id,
      widget.stop.id,
      latitude: latitude,
      longitude: longitude,
      clearCoordinates: latitude == null,
    );
    if (!mounted) return;
    final saved = journeys
        .getJourneyById(widget.journey.id)
        ?.stops
        .where((s) => s.id == widget.stop.id)
        .firstOrNull;
    if (saved == null ||
        saved.latitude != latitude ||
        saved.longitude != longitude) {
      setState(() {
        _writing = false;
        _error = 'Couldn’t update this stop. Try again.';
      });
      return;
    }
    if (ModalRoute.isCurrentOf(context) == true) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final hasLocation =
        widget.stop.latitude != null || widget.stop.longitude != null;
    return AlertDialog(
      title: Text(hasLocation ? 'Edit location' : 'Set location'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Latitude and longitude, or paste a point from Maps.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: AppSpacing.sm),
            TextField(
              key: const ValueKey('stop-location-lat'),
              readOnly: _writing,
              controller: _latitude,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              decoration: const InputDecoration(labelText: 'Latitude'),
              onChanged: _absorbPair,
            ),
            const SizedBox(height: AppSpacing.xs),
            TextField(
              key: const ValueKey('stop-location-lng'),
              readOnly: _writing,
              controller: _longitude,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              decoration: const InputDecoration(labelText: 'Longitude'),
              onChanged: _absorbPair,
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Text(
                  _error!,
                  key: const ValueKey('stop-location-error'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                TextButton.icon(
                  key: const ValueKey('stop-location-use-current'),
                  onPressed: _locating || _writing ? null : _useCurrentLocation,
                  icon: _locating
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.my_location_rounded),
                  label: Text(
                    _locating ? 'Finding location…' : 'Use current location',
                  ),
                ),
                TextButton(
                  key: const ValueKey('stop-location-clear'),
                  onPressed: _locating || _writing
                      ? null
                      : () => _writeLocation(null, null),
                  child: const Text('Clear location'),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('stop-location-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('stop-location-save'),
          onPressed: _locating || _writing ? null : _save,
          child: Text(_writing ? 'Saving…' : 'Save location'),
        ),
      ],
    );
  }
}

/// The role word a reader understands, rather than the enum's name.
String stopRoleLabel(JourneyStopRole role) {
  return switch (role) {
    JourneyStopRole.origin => 'Start',
    JourneyStopRole.waypoint => 'Waypoint',
    JourneyStopRole.destination => 'Destination',
  };
}

/// The read-only record of one stop: when it was logged, arrived and left, how
/// long it stayed, where it was, and the note and photo kept with it.
///
/// No destructive move lives here. The sheet is for inspecting a stop, and its
/// three actions are the edits that ADD information.
Future<void> showStopDetailsSheet(
  BuildContext context, {
  required String journeyId,
  required String stopId,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _StopDetailsSheet(journeyId: journeyId, stopId: stopId),
  );
}

class _StopDetailsSheet extends StatelessWidget {
  const _StopDetailsSheet({required this.journeyId, required this.stopId});

  final String journeyId;
  final String stopId;

  @override
  Widget build(BuildContext context) {
    // WATCHED, not passed: saving a location or a note from this sheet must
    // show the new value without closing it.
    final provider = context.watch<JourneyProvider>();
    final journey = provider.getJourneyById(journeyId);
    JourneyStop? stop;
    if (journey != null) {
      for (final candidate in journey.stops) {
        if (candidate.id == stopId) {
          stop = candidate;
          break;
        }
      }
    }
    if (journey == null || stop == null) return const SizedBox.shrink();

    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);
    final logged = stop.loggedAt;
    final arrived = stop.arrivedAt;
    final departed = stop.departedAt;
    final dwell = stop.dwellMinutes;
    final note = stop.notes.trim();
    final photo = stop.photo;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: SingleChildScrollView(
          key: const ValueKey('stop-details-sheet'),
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.xs,
            AppSpacing.md,
            AppSpacing.md,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(stop.name, style: AppType.rowTitle(scheme)),
              const SizedBox(height: AppSpacing.xxs),
              Text(
                stopRoleLabel(stop.role),
                style: AppType.meta(scheme)
                    .copyWith(color: tokens.textSecondary),
              ),
              if (photo != null) ...[
                const SizedBox(height: AppSpacing.sm),
                PhotoThumbnail(
                  key: const ValueKey('stop-details-photo'),
                  photo: photo,
                  photos: provider.photos,
                  width: 160,
                  height: 120,
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              _StopDetailField(
                key: const ValueKey('stop-details-logged'),
                label: 'Logged',
                value: logged == null ? '—' : AppFormat.dateTime(logged),
              ),
              _StopDetailField(
                key: const ValueKey('stop-details-arrived'),
                label: 'Arrived',
                value: arrived == null ? '—' : AppFormat.dateTime(arrived),
              ),
              _StopDetailField(
                key: const ValueKey('stop-details-departed'),
                label: 'Departed',
                value: departed == null ? '—' : AppFormat.dateTime(departed),
              ),
              _StopDetailField(
                key: const ValueKey('stop-details-dwell'),
                label: stop.detectDeparture ? 'Time spent' : 'Dwell',
                value: dwell == null
                    ? '—'
                    : stop.detectDeparture && dwell >= 60
                    ? AppFormat.duration(dwell.toDouble())
                    : '$dwell min',
              ),
              _StopDetailField(
                key: const ValueKey('stop-details-coordinates'),
                label: 'Coordinates',
                value: formatCoordinates(stop.latitude, stop.longitude),
              ),
              if (note.isNotEmpty)
                _StopDetailField(
                  key: const ValueKey('stop-details-note'),
                  label: 'Note',
                  value: note,
                ),
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  AppButton.secondary(
                    key: const ValueKey('stop-details-location'),
                    label: stop.latitude == null
                        ? 'Set location'
                        : 'Edit location',
                    height: 40,
                    onPressed: () => showStopLocationDialog(
                      context,
                      journey: journey,
                      stop: stop!,
                    ),
                  ),
                  AppButton.secondary(
                    key: const ValueKey('stop-details-note-action'),
                    label: note.isEmpty ? 'Add note' : 'Edit note',
                    height: 40,
                    onPressed: () => showStopNoteDialog(
                      context,
                      journey: journey,
                      stop: stop!,
                    ),
                  ),
                  AppButton.tertiary(
                    key: const ValueKey('stop-details-close'),
                    label: 'Close',
                    height: 40,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One labelled fact in the stop details sheet.
///
/// Label above value, not side by side: at 1.6x text a fixed label column
/// either clips the label or squeezes the value off the row. Stacking lets
/// every field wrap instead.
class _StopDetailField extends StatelessWidget {
  const _StopDetailField({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: AppType.meta(scheme).copyWith(color: tokens.textSecondary),
          ),
          Text(value, style: AppType.body(scheme)),
        ],
      ),
    );
  }
}

/// When the stop was written down, shown only when that differs from the
/// arrival by more than a minute.
///
/// A stop logged after the fact is the whole point: the record has to say both
/// "when it happened" and "when I wrote it", and a line that repeats the same
/// minute twice is noise.
String? _loggedLabel(JourneyStop stop) {
  final logged = stop.loggedAt;
  if (logged == null) return null;
  final arrived = stop.arrivedAt;
  if (arrived != null &&
      logged.difference(arrived).abs() <= const Duration(minutes: 1)) {
    return null;
  }
  return 'Logged ${displayDay(logged.toLocal(), DateFormat('d MMM, h:mm a'), year: false, time: 'h:mm a')}';
}

/// The instants [stopId]'s arrival has to sit between, in the DISPLAY order.
///
/// The bounds come from [Journey.displayRouteStops], because that is the route
/// the reader sees: a `Reached X` waypoint folded away by the display must not
/// create a neighbour that is not on screen.
///
/// Inclusive, deliberately. Editing an arrival to the same instant as its
/// neighbour is allowed — the rule is "not before the previous, not after the
/// next", and two stops reached in the same minute are a real thing.
///
/// A neighbour with NO arrival is not an absent bound. The previous stop falls
/// back to the trip's start and the next one to its end (or now, while the trip
/// is still running): an unstamped origin must not let the first waypoint be
/// dated before the trip began.
({DateTime? earliest, DateTime? latest}) arrivalBoundsFor(
  Journey journey,
  String stopId,
) {
  final route = journey.displayRouteStops;
  final index = route.indexWhere((stop) => stop.id == stopId);
  if (index == -1) return (earliest: null, latest: null);

  final DateTime earliest = index == 0
      ? journey.startTime
      : (route[index - 1].arrivedAt ?? journey.startTime);
  final DateTime latest = index == route.length - 1
      ? (journey.endTime ?? DateTime.now())
      : (route[index + 1].arrivedAt ?? journey.endTime ?? DateTime.now());

  return (earliest: earliest, latest: latest);
}

/// The bounds for a stop about to be planted, using the same route rules as
/// [JourneyProvider.addStop]: after [afterStopId], or directly before the
/// destination when none is given.
({DateTime? earliest, DateTime? latest}) _arrivalBoundsForInsertion(
  Journey journey,
  String? afterStopId, {
  required bool live,
}) {
  final route = journey.displayRouteStops;
  final index = Journey.waypointInsertionIndex(route, afterStopId);

  final DateTime earliest = index == 0
      ? journey.startTime
      : (route[index - 1].arrivedAt ?? journey.startTime);
  // A running trip with no arrival at the stop after the insertion point has
  // no upper bound: "now" is the next fact, not a boundary the dialog opened
  // a second too early to accept.
  final following = index < route.length ? route[index] : null;
  // The active trip can continue after reaching its named destination. That
  // old arrival (including one folded in from a legacy notice) does not cap a
  // new live stop. Historical entries still use the route's recorded times.
  final arrivalLimit = live && following?.role == JourneyStopRole.destination
      ? null
      : following?.arrivedAt;
  final DateTime? latest =
      arrivalLimit ?? journey.endTime ?? (live ? null : clock.now());

  return (earliest: earliest, latest: latest);
}

/// The refusal line for [at] against [earliest] and [latest], or null.
///
/// The copy names the BOUND, not the chosen value: the reader needs to know
/// what the route allows, and the picker already shows what they picked.
String? _arrivalOrderError(
  DateTime? at, {
  required DateTime? earliest,
  required DateTime? latest,
}) {
  if (at == null) return null;
  if (earliest != null && at.isBefore(earliest)) {
    return 'Must be after ${AppFormat.time(earliest)}';
  }
  if (latest != null && at.isAfter(latest)) {
    return 'Must be before ${AppFormat.time(latest)}';
  }
  return null;
}

/// The rendered height of one line of [style], in the ambient text scale.
///
/// The route node is centred on the FIRST TEXT LINE, and a row can be much
/// taller than that line — the stop menu is a 48dp target and the next stop
/// carries "Mark arrived" underneath its name. Measuring the line keeps the
/// node on the title in every one of those states.
double _lineHeight(BuildContext context, TextStyle style) {
  // MERGED with the default style, because that is what the Text widget will
  // actually lay out: Material's default text carries a line-height factor,
  // and measuring the bare style would under-state every line by that leading
  // and pull the node a few pixels off its title.
  final effective = DefaultTextStyle.of(context).style.merge(style);
  final painter = TextPainter(
    text: TextSpan(text: 'Route', style: effective),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  return painter.height;
}

/// Origin → waypoints → destination, drawn top to bottom on one continuous
/// line.
class _RouteStopsSection extends StatelessWidget {
  const _RouteStopsSection({
    required this.journey,
    required this.showInlineArrival,
  });

  final Journey journey;
  final bool showInlineArrival;

  @override
  Widget build(BuildContext context) {
    final provider = context.read<JourneyProvider>();
    // DISPLAY ONLY. Auto-added `Reached X` waypoints whose X is already a
    // later stop are folded into that stop here; the stored journey is never
    // rewritten. See [Journey.displayRouteStops].
    final route = journey.displayRouteStops;
    // A journey is finished when its STATUS says so — an end stamp is enough,
    // the `completed` flag is not the only way there. Adding a stop or marking
    // an arrival on one of those would edit a record that has already been
    // filed.
    final finished = journey.status == JourneyStatus.completed;
    // A planned trip has not reached anything yet: an arrival is a fact that
    // cannot be true before the start. Start now is the action it offers.
    final upcoming = journey.status == JourneyStatus.upcoming;
    // THE NEXT STOP is the first one still waiting for an arrival — not the
    // departure: a start is stamped by the trip itself, so the origin is never
    // the stop the reader can act on. It is the only stop that gets the inline
    // "Mark arrived" action and the emphasised name, because it is the only
    // one the reader can act on — a button on every unarrived stop asks the
    // reader to work out which one is actually next.
    //
    // When every non-origin stop already has an arrival there is NO next stop.
    // Falling back to the origin (the old `orElse: () => route.first`) marked
    // Home as next — and so filled it — on a completed trip whose destination
    // the display fold had already stamped with the end time.
    JourneyStop? nextStop;
    for (final stop in route) {
      if (stop.role == JourneyStopRole.origin) continue;
      if (stop.arrivedAt != null) continue;
      nextStop = stop;
      break;
    }
    final nextStopId = nextStop?.id;
    final allArrived = route.every((stop) => stop.arrivedAt != null);
    // A stop counts as REACHED once it is arrived or is the one being headed
    // for: the rail behind it is primary, the rail ahead is outline. That is
    // what makes the line read as progress rather than as a decoration.
    bool reached(int index) =>
        route[index].arrivedAt != null ||
        (nextStopId != null && route[index].id == nextStopId);

    return Column(
      key: const ValueKey('route-timeline'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isDaypass || route.length >= 2) ...[
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.xs,
            children: [
              if (isDaypass) const SectionHeader('Route stops'),
              if (route.length >= 2)
                IntrinsicWidth(
                  child: AppButton.tertiary(
                    key: const ValueKey('compare-stops'),
                    label: 'Compare stops',
                    icon: Icons.compare_arrows_rounded,
                    onPressed: () =>
                        showJourneyComparisonSheet(context, journey: journey),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
        ],
        for (var i = 0; i < route.length; i++) ...[
          _StopRow(
            stop: route[i],
            journey: journey,
            photos: provider.photos,
            isFirst: i == 0,
            isLast: i == route.length - 1,
            isNext: !allArrived && route[i].id == nextStopId,
            showInlineArrival: showInlineArrival,
            aboveReached: i != 0 && reached(i),
            belowReached: i + 1 < route.length && reached(i + 1),
            // The stop's own clock: "Left 6:44 AM" at the origin,
            // "Arrived 9:12 PM" at the destination. A folded `Reached X`
            // waypoint has already handed its arrival to this stop, so the
            // later time is what the destination says. The PREVIOUS DISPLAY
            // stop supplies the leg duration (`70 min from Junction`).
            meta: stopMetaLabel(
              journey,
              route[i],
              previous: i == 0 ? null : route[i - 1],
            ),
            // A finished trip is a record, not a form. "Mark arrived" and
            // "Add stop" would both edit a journey that has ended, so they are
            // absent — not disabled — once it is completed. The stops, nodes
            // and dates themselves are untouched. The stop MENU stays (see
            // onDetails/onLocation/onNote): correcting a stop's point or note
            // is metadata about a place that happened, not a route edit.
            //
            // The destination's arrival is the one that asks whether the trip
            // is over; a waypoint's just moves the route along.
            onArrive: finished || upcoming
                ? null
                : () => markArrivedOnRoute(context, journey, route[i]),
            arrivalAllowed: !finished && !upcoming,
            onAddAfter: finished
                ? null
                : () => showAddStopDialog(
                    context,
                    journey: journey,
                    afterStopId: route[i].id,
                  ),
            onEdit: finished
                ? null
                : () => _showEditStopDialog(context, route[i]),
            // METADATA SURVIVES THE END OF THE TRIP. A stop's coordinates,
            // note and record can be corrected after the user has left and the
            // trip is filed; the route itself cannot (no add/delete/move and no
            // arrival edits). These three actions are what the menu keeps on a
            // completed journey.
            onDetails: () => showStopDetailsSheet(
              context,
              journeyId: journey.id,
              stopId: route[i].id,
            ),
            onLocation: () => showStopLocationDialog(
              context,
              journey: journey,
              stop: route[i],
            ),
            onNote: () =>
                showStopNoteDialog(context, journey: journey, stop: route[i]),
            onDelete: !finished && canDeleteStop(route[i])
                ? () async {
                    final confirmed = await _confirmDeleteStop(
                      context,
                      route[i],
                    );
                    if (confirmed) {
                      await provider.deleteStop(journey.id, route[i].id);
                    }
                  }
                : null,
            onMoveDown: !finished && canMoveStop(route[i], journey, down: true)
                ? () => provider.moveStop(journey.id, route[i].id, down: true)
                : null,
          ),
        ],
        // The way to grow the route, at the end of it — the same dialog the
        // stop menu offers, anchored at the destination. Tertiary: growing a
        // route is a quiet move, not the screen's action. A completed journey
        // offers no way to grow: its route is what happened.
        if (!finished) ...[
          const SizedBox(height: AppSpacing.xs),
          Align(
            alignment: Alignment.centerLeft,
            child: IntrinsicWidth(
              child: AppButton.tertiary(
                key: const ValueKey('add-stop'),
                label: 'Add stop',
                onPressed: () => showAddStopDialog(
                  context,
                  journey: journey,
                  afterStopId: null,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _showEditStopDialog(
    BuildContext context,
    JourneyStop stop,
  ) async {
    final nameController = TextEditingController(text: stop.name);
    final notesController = TextEditingController(text: stop.notes);
    final legNoteController = TextEditingController(text: stop.legNote);
    JourneyStop latestStop() {
      final latest = context.read<JourneyProvider>().getJourneyById(journey.id);
      if (latest != null) {
        for (final candidate in latest.stops) {
          if (candidate.id == stop.id) return candidate;
        }
      }
      return stop;
    }

    DateTime? arrival = stop.arrivedAt;
    String? arrivalError;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          Future<void> pickArrival() async {
            final initial = arrival ?? DateTime.now();
            final date = await pickCivilDate(
              context: context,
              initialDate: initial,
              firstDate: DateTime(2000),
              lastDate: DateTime.now().add(const Duration(days: 1)),
            );
            if (date == null || !context.mounted) return;
            final time = await showTimePicker(
              context: context,
              initialTime: TimeOfDay.fromDateTime(initial),
            );
            if (time == null || !context.mounted) return;
            setDialogState(() {
              arrival = DateTime(
                date.year,
                date.month,
                date.day,
                time.hour,
                time.minute,
              );
              arrivalError = null;
            });
          }

          final bounds = arrivalBoundsFor(journey, stop.id);

          return AlertDialog(
            title: const Text('Edit stop'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    key: const ValueKey('edit-stop-name'),
                    controller: nameController,
                    autofocus: true,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(hintText: 'Stop name'),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  TextField(
                    key: const ValueKey('edit-stop-notes'),
                    controller: notesController,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      hintText: 'What happened',
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  TextField(
                    key: const ValueKey('edit-stop-legnote'),
                    controller: legNoteController,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      hintText: 'The leg ending here — describe it',
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  // Arrival belongs with the stop's other facts, and it is the
                  // one fact with a rule beyond "not in the future": it has to
                  // sit between its neighbours on the route.
                  ListTile(
                    key: const ValueKey('edit-stop-arrival'),
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.schedule_rounded),
                    title: Text(
                      arrival == null
                          ? 'Not arrived yet'
                          : displayDay(
                              arrival!.toLocal(),
                              DateFormat.yMMMd().add_Hm(),
                              time: 'HH:mm',
                            ),
                    ),
                    subtitle: const Text('Arrival time'),
                    onTap: pickArrival,
                  ),
                  if (arrivalError != null)
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.xxs),
                      child: Text(
                        arrivalError!,
                        key: const ValueKey('edit-stop-arrival-error'),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  // Location is a fact about where the stop was, and a past
                  // stop can gain or correct it. Same dialog as the menu, so a
                  // pasted point and its validation cannot drift apart.
                  ListTile(
                    key: const ValueKey('edit-stop-location'),
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.place_outlined),
                    title: Text(
                      formatCoordinates(
                        latestStop().latitude,
                        latestStop().longitude,
                      ),
                    ),
                    subtitle: const Text('Location'),
                    onTap: () async {
                      await showStopLocationDialog(
                        context,
                        journey: journey,
                        stop: latestStop(),
                      );
                      if (context.mounted) setDialogState(() {});
                    },
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  final message = _arrivalOrderError(
                    arrival,
                    earliest: bounds.earliest,
                    latest: bounds.latest,
                  );
                  if (message != null) {
                    setDialogState(() => arrivalError = message);
                    return;
                  }
                  context.read<JourneyProvider>().updateStop(
                    journey.id,
                    stop.id,
                    name: nameController.text,
                    notes: notesController.text,
                    legNote: legNoteController.text,
                    arrivedAt: arrival,
                  );
                  Navigator.pop(dialogContext);
                },
                child: const Text('Save stop'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<bool> _confirmDeleteStop(
    BuildContext context,
    JourneyStop stop,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete stop?'),
        content: Text(
          'This removes "${stop.name}" from the route. Its expenses keep the '
          'trip but lose this leg, and there is no undo.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    return confirmed == true;
  }
}

/// Whether a stop can be removed from the route: waypoints only. The route's
/// endpoints are what makes it a route.
bool canDeleteStop(JourneyStop stop) =>
    stop.role != JourneyStopRole.origin &&
    stop.role != JourneyStopRole.destination;

/// Whether a stop can slide one place [down] the route: a waypoint that would
/// stay between the two endpoints.
bool canMoveStop(JourneyStop stop, Journey journey, {required bool down}) {
  if (!canDeleteStop(stop)) return false;
  final route = journey.sortedStops;
  final index = route.indexWhere((s) => s.id == stop.id);
  if (index == -1) return false;
  final target = down ? index + 1 : index - 1;
  return target >= 1 && target <= route.length - 2;
}

/// The route rail connects stop markers and shows the legs already reached.
class _StopRail extends StatelessWidget {
  const _StopRail({
    required this.stopId,
    required this.role,
    required this.above,
    required this.below,
    required this.aboveReached,
    required this.belowReached,
    required this.nodeCenter,
  });

  final String stopId;
  final JourneyStopRole role;

  /// Whether the line extends above the node (hidden on the origin, which is
  /// where the route starts).
  final bool above;

  /// Whether the line extends below the node (hidden on the destination).
  final bool below;

  /// Whether the line above/below the node is behind the traveller (primary)
  /// or ahead (outline).
  final bool aboveReached;
  final bool belowReached;

  /// Distance from the rail's top to the node's centre: the middle of the
  /// row's first text line, so the node never drifts to the row's centre when
  /// a menu or "Mark arrived" makes the row taller.
  final double nodeCenter;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final scheme = Theme.of(context).colorScheme;

    // The endpoint is the route's anchor, the waypoint is a stop along it.
    final nodeSize = role == JourneyStopRole.waypoint ? 8.0 : 12.0;
    final node = BoxDecoration(
      shape: BoxShape.circle,
      // ORIGIN: a hollow ring. It is filled with the page rather than left
      // transparent so the dots behind it do not read through the hole.
      color: role == JourneyStopRole.origin ? scheme.surface : tokens.primary,
      border: role == JourneyStopRole.origin
          ? Border.all(color: tokens.outline, width: 1.5)
          : null,
    );

    return SizedBox(
      width: 20,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (above)
            Positioned(
              top: 0,
              left: 9,
              right: 9,
              height: nodeCenter,
              child: ColoredBox(
                key: ValueKey('route-above-$stopId'),
                color: aboveReached ? tokens.primary : scheme.outlineVariant,
              ),
            ),
          if (below)
            Positioned(
              top: nodeCenter,
              left: 9,
              right: 9,
              bottom: 0,
              child: ColoredBox(
                key: ValueKey('route-below-$stopId'),
                color: belowReached ? tokens.primary : scheme.outlineVariant,
              ),
            ),
          Positioned(
            top: nodeCenter - nodeSize / 2,
            left: 0,
            right: 0,
            child: Center(
              child: Container(
                key: ValueKey('route-node-$stopId'),
                width: nodeSize,
                height: nodeSize,
                decoration: node,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One stop on the route.
///
/// The row carries the stop's story — when it was reached, what happened
/// there, and what the leg into it was like. Money is not repeated here: the
/// trip's spending is one list, and the same figure printed twice would read
/// as two different totals when one of them rounded.
class _StopRow extends StatelessWidget {
  const _StopRow({
    required this.stop,
    required this.journey,
    required this.photos,
    required this.isFirst,
    required this.isLast,
    required this.isNext,
    required this.showInlineArrival,
    required this.aboveReached,
    required this.belowReached,
    this.meta,
    this.onArrive,
    this.arrivalAllowed = true,
    this.onAddAfter,
    this.onEdit,
    this.onDetails,
    this.onLocation,
    this.onNote,
    this.onDelete,
    this.onMoveDown,
  });

  final JourneyStop stop;

  /// The whole trip, for the arrival bounds this stop's menu needs.
  final Journey journey;

  /// Where the stop's photo (if any) is read from, for the future map and the
  /// record of where the user actually stopped.
  final PhotoStore photos;

  /// Rail flags: the line starts at the origin and ends at the destination.
  final bool isFirst;
  final bool isLast;

  /// The first stop without an arrival — the one the reader can act on.
  final bool isNext;
  final bool showInlineArrival;

  /// Whether the rail segment is behind the traveller (primary) or ahead
  /// (outline).
  final bool aboveReached;
  final bool belowReached;

  /// The line under the name: when the stop was left or reached. Null when
  /// the stop has nothing to say about its own clock.
  final String? meta;

  /// Null for a completed journey: arriving and adding are edits to a route
  /// that has already happened.
  final VoidCallback? onArrive;

  /// False on a completed or planned trip: neither can record an arrival. It
  /// gates the menu's arrival actions as well as the inline button.
  final bool arrivalAllowed;

  final VoidCallback? onAddAfter;

  /// Null on a completed journey: structural editing (name, leg note,
  /// arrival) belongs to a route that is still being written. The menu stays,
  /// carrying the metadata actions the record still accepts.
  final VoidCallback? onEdit;

  /// Opens the read-only stop record. Present on every trip, including a
  /// completed one.
  final VoidCallback? onDetails;

  /// Opens the coordinate editor. Present on every trip: a past stop can gain
  /// or correct its point after the trip is over.
  final VoidCallback? onLocation;

  /// Opens the stop note editor. Present on every trip for the same reason.
  final VoidCallback? onNote;

  /// Null for the endpoints, which cannot be deleted.
  final VoidCallback? onDelete;

  /// Null when this stop cannot slide down into a waypoint slot.
  final VoidCallback? onMoveDown;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);
    final isEndpoint = stop.role != JourneyStopRole.waypoint;

    // The route's two ends are anchors: 16/600. A waypoint is a stop along
    // the way: one step smaller and quieter, 15/500. The NEXT stop is still
    // the one the reader is heading for, so it takes the primary ink — but
    // only the endpoints carry the destination's weight, so "next" never
    // reads as a second destination.
    final titleStyle =
        (isEndpoint ? AppType.rowTitle(colorScheme) : AppType.body(colorScheme))
            .copyWith(
              fontSize: isEndpoint ? 16 : 15,
              fontWeight: isEndpoint ? FontWeight.w600 : FontWeight.w500,
              fontVariations: [FontVariation('wght', isEndpoint ? 600 : 500)],
              color: isNext && !tokens.isDot
                  ? tokens.primary
                  : tokens.textPrimary,
            );

    // ROWS ARE AT LEAST 56dp TALL, and the node is centred on the FIRST text
    // line rather than on that height. The first band is as tall as whatever
    // shares the name's line — the stop menu is a 48dp target, a photo is 36 —
    // so the node follows the TEXT through it, and a row grown by its menu or
    // by "Mark arrived" cannot move the node off the title.
    const double minRowHeight = 56;
    const double menuBand = 48;
    const double photoBand = 36;
    final lineHeight = _lineHeight(context, titleStyle);
    var bandHeight = lineHeight;
    if (stop.photo != null && bandHeight < photoBand) bandHeight = photoBand;
    if (onDetails != null && bandHeight < menuBand) bandHeight = menuBand;
    const topPadding = AppSpacing.sm;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Connect adjacent stops along the full height of the row.
          _StopRail(
            stopId: stop.id,
            role: stop.role,
            above: !isFirst,
            below: !isLast,
            aboveReached: aboveReached,
            belowReached: belowReached,
            nodeCenter: topPadding + bandHeight / 2,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: ConstrainedBox(
              // The minimum is on the CONTENT, so the intrinsic height above
              // already includes it and the rail stretches through it.
              constraints: const BoxConstraints(minHeight: minRowHeight),
              child: Padding(
                padding: const EdgeInsets.only(
                  top: topPadding,
                  bottom: AppSpacing.sm,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      // The name is centred in its band, and the node is
                      // measured from the same band, so both sit on one line.
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        if (stop.photo != null) ...[
                          // A picture of the stop as the user saw it.
                          // Display-only for now: there is no add-stop camera
                          // yet, and the future map is what reads these.
                          PhotoThumbnail(
                            key: ValueKey('stop-photo-${stop.id}'),
                            photo: stop.photo!,
                            photos: photos,
                            width: 36,
                            height: 36,
                          ),
                          const SizedBox(width: AppSpacing.xs),
                        ],
                        Expanded(
                          child: Text(
                            stop.name,
                            style: titleStyle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (onDetails != null)
                          _StopMenu(
                            stop: stop,
                            journey: journey,
                            onArrive: onArrive,
                            arrivalAllowed: arrivalAllowed,
                            onAddAfter: onAddAfter,
                            onEdit: onEdit,
                            onDetails: onDetails,
                            onLocation: onLocation,
                            onNote: onNote,
                            onDelete: onDelete,
                            onMoveDown: onMoveDown,
                          ),
                      ],
                    ),
                    if (meta != null)
                      Text(meta!, style: AppType.meta(colorScheme)),
                    if (_loggedLabel(stop) != null)
                      Text(
                        _loggedLabel(stop)!,
                        style: AppType.meta(colorScheme),
                      ),
                    if (showInlineArrival &&
                        stop.arrivedAt == null &&
                        isNext &&
                        onArrive != null)
                      // The arrival in one tap, on the next stop ONLY: "we got
                      // here" needs no dialog and no picker, and a button on
                      // every unarrived stop makes the reader work out which
                      // one is actually next. Secondary, not primary: arriving
                      // is not the screen's loudest action. Keyed per stop so a
                      // screen can act on one specific stop. Absent on a
                      // completed journey, where there is nothing left to mark.
                      Padding(
                        // 12dp below the stop's name: the button belongs to
                        // that stop, and 4 read as part of the row above it.
                        padding: const EdgeInsets.only(top: AppSpacing.sm),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: TutorialTarget(
                            name: 'journey.arriveNext',
                            child: AppButton.secondary(
                              key: ValueKey('stop-arrive-${stop.id}'),
                              label: 'Mark arrived',
                              onPressed: onArrive!,
                            ),
                          ),
                        ),
                      ),
                    if (stop.notes.isNotEmpty)
                      Text(stop.notes, style: AppType.meta(colorScheme)),
                    if (stop.legNote.isNotEmpty)
                      Text(
                        'On the way: ${stop.legNote}',
                        style: AppType.meta(colorScheme)
                            .copyWith(fontStyle: FontStyle.italic),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Per-stop actions in one menu so the row stays readable.
///
/// [onDelete] and [onMoveDown] are nullable for a reason, and it is the same
/// reason twice: null means the row's caller decided this stop CANNOT do it
/// (endpoints cannot be deleted or slid), so the item is absent — not
/// greyed out — and the menu cannot accidentally enable it.
class _StopMenu extends StatelessWidget {
  const _StopMenu({
    required this.stop,
    required this.journey,
    this.onArrive,
    this.arrivalAllowed = true,
    this.onAddAfter,
    this.onEdit,
    this.onDetails,
    this.onLocation,
    this.onNote,
    this.onDelete,
    this.onMoveDown,
  });
  final JourneyStop stop;
  final Journey journey;

  /// Null on a completed journey, where the menu offers neither.
  final VoidCallback? onArrive;

  /// False on a completed or planned trip: the menu offers no arrival rows.
  final bool arrivalAllowed;

  final VoidCallback? onAddAfter;

  /// Null on a completed journey: no structural edit, but the menu still
  /// carries [onDetails], [onLocation] and [onNote].
  final VoidCallback? onEdit;

  /// Opens the read-only stop record.
  final VoidCallback? onDetails;

  /// Opens the coordinate editor for this stop.
  final VoidCallback? onLocation;

  /// Opens the note editor for this stop.
  final VoidCallback? onNote;

  /// Null for the endpoints, which cannot be deleted.
  final VoidCallback? onDelete;

  /// Null when this stop cannot slide down.
  final VoidCallback? onMoveDown;

  Future<void> _pickArrival(BuildContext context) async {
    final initial = stop.arrivedAt ?? DateTime.now();
    final date = await pickCivilDate(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (date == null || !context.mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (time == null || !context.mounted) return;
    final at = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    final bounds = arrivalBoundsFor(journey, stop.id);
    final message = _arrivalOrderError(
      at,
      earliest: bounds.earliest,
      latest: bounds.latest,
    );
    if (message != null) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
      return;
    }
    await context.read<JourneyProvider>().markArrived(
      stop.journeyId,
      stop.id,
      arrival: at,
    );
    if (!context.mounted) return;
    // A historical arrival is not a pause. If this stop was the live pause,
    // put coordinate capture back rather than leaving it stopped with no
    // banner and no way to resume.
    final saved = context.read<JourneyProvider>().currentStopFor(
      stop.journeyId,
    );
    final tracks = context.read<JourneyTrackProvider?>();
    if (saved?.id != stop.id && tracks?.pausedStopId == stop.id) {
      await tracks!.resumeFromStop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      key: ValueKey('stop-menu-${stop.id}'),
      tooltip: 'Stop actions',
      onSelected: (value) {
        switch (value) {
          case 'details':
            onDetails?.call();
          case 'location':
            onLocation?.call();
          case 'note':
            onNote?.call();
          case 'arrive':
            onArrive?.call();
          case 'add-after':
            onAddAfter?.call();
          case 'time':
            _pickArrival(context);
          case 'down':
            onMoveDown?.call();
          case 'edit':
            onEdit?.call();
          case 'delete':
            // The row's callback opens the confirm dialog itself.
            onDelete?.call();
        }
      },
      itemBuilder: (context) => [
        if (onDetails != null)
          const PopupMenuItem(value: 'details', child: Text('Stop details')),
        if (onLocation != null)
          PopupMenuItem(
            value: 'location',
            child: Text(
              stop.latitude == null ? 'Set location' : 'Edit location',
            ),
          ),
        if (onNote != null)
          PopupMenuItem(
            value: 'note',
            child: Text(stop.notes.isEmpty ? 'Add note' : 'Edit note'),
          ),
        if (arrivalAllowed && onArrive != null)
          const PopupMenuItem(value: 'arrive', child: Text('Mark arrived')),
        if (onAddAfter != null)
          const PopupMenuItem(
            value: 'add-after',
            child: Text('Add stop after this'),
          ),
        if (arrivalAllowed && stop.role != JourneyStopRole.origin)
          PopupMenuItem(
            value: 'time',
            child: Text(
              stop.arrivedAt == null ? 'Set arrival time' : 'Edit arrival time',
            ),
          ),
        if (onMoveDown != null)
          const PopupMenuItem(value: 'down', child: Text('Move down')),
        if (onEdit != null)
          const PopupMenuItem(value: 'edit', child: Text('Edit stop')),
        if (onDelete != null)
          const PopupMenuItem(value: 'delete', child: Text('Delete stop')),
      ],
    );
  }
}

/// One entry on the log's TIME RAIL.
///
/// The time is the row's left column, the dotted rail runs through it, and the
/// entry reads to the right — the same motif as the route, turned into a
/// timetable. No kind icons: the words say what happened, and an icon per row
/// was five decorations in a column.
class _LogEntryRow extends StatelessWidget {
  const _LogEntryRow({
    required this.entry,
    required this.isLast,
    required this.currencySymbol,
    this.onDeleteNote,
  });

  final JourneyLogEntry entry;
  final bool isLast;
  final String currencySymbol;

  /// Set on note rows only: a note is the one entry the user can remove.
  final VoidCallback? onDeleteNote;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // THE TIME: fixed column, tabular figures, so the rail's nodes line
          // up down the feed whatever the entry's title length.
          SizedBox(
            width: 64,
            child: Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                AppFormat.time(entry.at),
                style: AppType.meta(colorScheme),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.xxs),
          // THE RAIL: dotted, with one small node per entry, at the top of
          // the row so it sits on the entry's reading line.
          SizedBox(
            width: 20,
            child: Column(
              children: [
                const SizedBox(height: 8),
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: tokens.outline,
                  ),
                ),
                if (!isLast)
                  Expanded(child: RouteRailLine(color: tokens.outline)),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 2, bottom: AppSpacing.xs),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.title,
                    style: AppType.body(colorScheme)
                        .copyWith(fontWeight: FontWeight.w600),
                  ),
                  if (entry.detail.isNotEmpty)
                    Text(entry.detail, style: AppType.meta(colorScheme)),
                ],
              ),
            ),
          ),
          if (entry.amount != null)
            Padding(
              padding: const EdgeInsets.only(left: AppSpacing.xs, top: 2),
              child: AmountText(
                entry.amount!,
                sign: AmountSign.signed,
                isExpense: true,
                role: AmountRole.transaction,
                tone: AmountTone.negative,
                symbol: currencySymbol,
              ),
            ),
          if (onDeleteNote != null)
            IconButton(
              tooltip: 'Delete note',
              iconSize: 20,
              color: tokens.textSecondary,
              onPressed: onDeleteNote,
              icon: const Icon(Icons.delete_outline_rounded),
            ),
        ],
      ),
    );
  }
}
