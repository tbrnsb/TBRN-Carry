import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_track_provider.dart';
import 'package:daily_companion/services/journey_end.dart';
import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/services/journey_start_reminder.dart';
import 'package:daily_companion/services/notification_service.dart';
import 'package:daily_companion/services/photo_store.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/services/trip_importer.dart';
import 'package:daily_companion/services/trip_snapshot.dart';
import 'package:daily_companion/utils/iterable_ext.dart';

class JourneyProvider extends ChangeNotifier {
  JourneyProvider({
    this.recorder,
    this.resyncRecording,
    PhotoStore? photoStore,
    StorageService? storage,
    JourneyStartReminderScheduler? startReminderScheduler,
  }) : photos = photoStore ?? PhotoStore(),
       _storage = storage ?? StorageService(),
       _startReminders =
           startReminderScheduler ??
           const NotificationJourneyStartReminderScheduler();

  final StorageService _storage;
  final JourneyTrackProvider? recorder;
  final Future<void> Function(Journey?)? resyncRecording;
  final Set<String> _finishing = {};

  Future<void> _withRecorderStopped(
    String id,
    Future<void> Function() write,
  ) async {
    if (!_finishing.add(id)) {
      throw StateError('Journey change already in progress.');
    }
    final tracks = recorder;
    final running = _activeJourney?.id == id;
    try {
      if (running && tracks != null) {
        await tracks.suspended(write);
      } else {
        await write();
      }
    } finally {
      _finishing.remove(id);
      if (running) await resyncRecording?.call(_activeJourney);
    }
  }

  /// Schedules and cancels one-shot journey-start alarms.
  ///
  /// Injectable so the save rules can be tested without an OS; production uses
  /// [NotificationService] through the default implementation.
  final JourneyStartReminderScheduler _startReminders;

  bool _initialized = false;
  bool _initializing = false;

  /// Whether the first successful [initialize] has happened.
  bool get isInitialized => _initialized;

  /// The one place that copies and deletes the photo files a trip points at.
  final PhotoStore photos;

  Timer? _reminderTimer;

  List<Journey> _journeys = [];
  Journey? _activeJourney;
  bool _isLoading = false;
  String? _error;

  /// Stop keys (`journeyId::stopId`) with a departure write in flight.
  ///
  /// Two taps, or a button plus a timer, can both read `departedAt == null`
  /// before either write lands. The first call claims the key synchronously;
  /// the second is the same fact and returns instead of overwriting it.
  final Set<String> _departingStopIds = {};

  /// Every REAL journey — drafts are not on the list.
  ///
  /// The editor and [getJourneyById] still see drafts; everything that treats a
  /// record as a trip (the timeline, the calendar, counts, sharing, settlement)
  /// reads this, so a half-typed plan cannot be counted as somewhere the user
  /// has been.
  List<Journey> get journeys => _journeys.where((j) => !j.isDraft).toList();

  /// Plans the user has not started, most recently edited first.
  List<Journey> get drafts {
    final list = _journeys.where((j) => j.isDraft).toList();
    list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  Journey? get activeJourney => _activeJourney;
  bool get isLoading => _isLoading;
  String? get error => _error;

  Journey? getJourneyById(String id) =>
      _journeys.where((j) => j.id == id).firstOrNull;

  void _refreshActiveJourney() {
    // A draft is never the running trip, whatever its start says.
    final trips = _journeys.where((j) => !j.isDraft);
    // Prefer a journey that has already started over a future (upcoming) one.
    _activeJourney =
        trips
            .where((j) => !j.completed && !j.startTime.isAfter(DateTime.now()))
            .firstOrNull ??
        trips.where((j) => !j.completed).firstOrNull;
  }

  int get totalJourneys => journeys.length;
  int get completedJourneys => journeys.where((j) => j.completed).length;
  int get totalPackedItems => journeys.expand((j) => j.items).length;

  /// The trips whose START month is [month].
  ///
  /// Deliberately start-month-only for TOTALS: a Nov 30–Dec 2 trip counts
  /// once, in November. Counting it in both months would double the trip
  /// count, the duration totals and the spend attributed to a month. The
  /// calendar and the day sheet are range-aware through [journeysOn]; the
  /// monthly totals are not.
  List<Journey> getJourneysForMonth(DateTime month) {
    return journeys
        .where(
          (journey) =>
              journey.startTime.year == month.year &&
              journey.startTime.month == month.month,
        )
        .toList();
  }

  /// Journeys whose start date falls on [day].
  List<Journey> journeysStartingOn(DateTime day) {
    return journeys.where((j) => _isSameDay(j.startTime, day)).toList();
  }

  /// Journeys that finished on [day].
  ///
  /// An open-ended journey has no end date, so it is not "finishing" on any
  /// particular day and is excluded.
  List<Journey> journeysEndingOn(DateTime day) {
    return journeys
        .where((j) => j.endTime != null && _isSameDay(j.endTime!, day))
        .toList();
  }

  /// Every journey that is present on the local calendar day [day].
  ///
  /// Range-aware, unlike [journeysStartingOn]/[journeysEndingOn]: day 2 of a
  /// 5-day trip is a day the user is still on the trip. This delegates to
  /// [Journey.coversDay] so the calendar screen, the day sheet and this
  /// provider cannot drift into three different answers. A running trip that
  /// overran its plan still covers today; an open-ended running trip covers
  /// its start through today.
  List<Journey> journeysOn(DateTime day, {DateTime? today}) {
    return journeys.where((j) => j.coversDay(day, today: today)).toList();
  }

  /// Whether anything at all is recorded on [day].
  bool hasActivityOn(DateTime day, {DateTime? today}) {
    return journeysOn(day, today: today).isNotEmpty;
  }

  static bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  Map<String, dynamic> getMonthlySummary(DateTime month) {
    final journeys = getJourneysForMonth(month);
    final totalMinutes = journeys.fold<int>(
      0,
      (sum, journey) => sum + journey.durationMinutes,
    );
    final completed = journeys.where((journey) => journey.completed).length;
    final longest = journeys.isEmpty
        ? 0
        : journeys
              .map((journey) => journey.durationMinutes)
              .reduce((a, b) => a > b ? a : b);

    return {
      'totalTrips': journeys.length,
      'completedTrips': completed,
      'averageMinutes': journeys.isEmpty ? 0 : totalMinutes / journeys.length,
      'longestMinutes': longest,
    };
  }

  String buildShareSummaryText({
    DateTime? month,
    bool Function(Journey)? hideRoute,
  }) {
    final targetMonth = month ?? DateTime.now();
    final summary = getMonthlySummary(targetMonth);
    final lines = <String>[
      'Journey summary for ${DateTime(targetMonth.year, targetMonth.month).toString().substring(0, 7)}',
      'Trips: ${summary['totalTrips']}',
      'Completed: ${summary['completedTrips']}',
      'Average trip time: ${summary['averageMinutes'].round()} min',
      'Longest trip: ${summary['longestMinutes']} min',
      '---',
      ...journeys
          .take(5)
          .map(
            (journey) =>
                '${hideRoute?.call(journey) == true ? 'Commute' : '${journey.origin} to ${journey.destination}'} '
                '(${journey.completed ? 'Completed' : 'Active'})',
          ),
    ];
    return lines.join('\n');
  }

  double get averageJourneyMinutes {
    final completed = journeys.where((j) => j.completed).toList();
    if (completed.isEmpty) return 0;
    final total = completed.fold<int>(
      0,
      (sum, item) => sum + item.durationMinutes,
    );
    return total / completed.length;
  }

  List<String> get smartReminders {
    final active = _activeJourney;
    if (active == null) return const [];

    final elapsedMinutes = DateTime.now()
        .difference(active.startTime)
        .inMinutes;
    final essentials = active.items.isEmpty
        ? 'documents, charger, wallet'
        : active.items.take(3).join(', ');

    if (elapsedMinutes < 15) {
      return [
        'Quick check: confirm your essentials before you leave.',
        'Don’t forget: $essentials.',
      ];
    }
    if (elapsedMinutes < 60) {
      return [
        'Your trip is active. Recheck route, weather, and travel documents.',
        'If you are planning a stop, check your packing list before leaving.',
      ];
    }
    return [
      'Trip is in motion — keep essentials visible and route notes handy.',
      'Use your saved place geofence to trigger the right reminder at your destination.',
    ];
  }

  /// Reloads the provider. Always a real read: a caller that has changed
  /// storage can call this and see the change.
  Future<void> initialize() async {
    await loadJourneys();
    // Upgrades from the fixed-id build: one alarm may still be armed under the
    // old key. Clearing it once here means it cannot fire for a trip the user
    // deleted or edited before this build existed.
    await _startReminders.cancel(legacyJourneyStartReminderId);
    startReminderMonitoring();
    _initialized = true;
  }

  /// The mount-time initialiser. Home calls this on every mount, including the
  /// remount back to real data after a tour; a second call must not notify
  /// `HomeWidgetRefresh`. An explicit [initialize] still reloads.
  Future<void> initializeIfNeeded() async {
    if (_initialized || _initializing) return;
    _initializing = true;
    try {
      await initialize();
    } finally {
      _initializing = false;
    }
  }

  void startReminderMonitoring() {
    _reminderTimer?.cancel();
    // A tick, not a nag. The old version posted a "check your essentials"
    // notification every 15 minutes while a trip was running; the checklist
    // belongs at the destination, not on the road. This only keeps the
    // running-duration text live.
    _reminderTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (_activeJourney != null) notifyListeners();
    });
  }

  Future<void> loadJourneys() async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      _journeys = await _storage.getAllJourneys();
      _refreshActiveJourney();
    } catch (e) {
      _error = 'Failed to load journeys: $e';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> addJourney(Journey journey) async {
    try {
      await _storage.addJourney(journey);
      _journeys.add(journey);
      _journeys.sort((a, b) => b.startTime.compareTo(a.startTime));
      _refreshActiveJourney();
      notifyListeners();
      if (!journey.isDraft) await _syncJourneyStartReminder(journey);
    } catch (e) {
      _error = 'Failed to add journey: $e';
      notifyListeners();
    }
  }

  void _putJourneyInMemory(Journey journey) {
    final index = _journeys.indexWhere((item) => item.id == journey.id);
    if (index != -1) {
      _journeys[index] = journey;
    } else {
      _journeys.add(journey);
    }
  }

  Future<void> _persistJourney(Journey journey) async {
    final previous = getJourneyById(journey.id);
    if (_finishing.contains(journey.id) ||
        (previous?.completed == true && !journey.completed)) {
      return;
    }
    await _storage.updateJourney(journey);
    _putJourneyInMemory(journey);
    _refreshActiveJourney();
    notifyListeners();
    // An ordinary stop or note edit must not re-arm the alarm; only the fields
    // the reminder is derived from force a sync.
    if (_startReminderNeedsSync(previous, journey)) {
      await _syncJourneyStartReminder(journey);
    }
    final previousArrival = previous?.forgottenEndDestination?.arrivedAt;
    if (previousArrival != null &&
        previousArrival != journey.forgottenEndDestination?.arrivedAt) {
      await NotificationService.cancelScheduled('journey_end_${journey.id}');
    }
  }

  /// Whether [next] changed something the start reminder depends on.
  bool _startReminderNeedsSync(Journey? previous, Journey next) {
    if (previous == null) return true;
    return previous.startReminderEnabled != next.startReminderEnabled ||
        previous.startReminderLeadMinutes != next.startReminderLeadMinutes ||
        previous.startTime != next.startTime ||
        previous.isDraft != next.isDraft ||
        previous.completed != next.completed ||
        previous.endTime != next.endTime;
  }

  /// Arms, replaces or clears the one-shot reminder for [journey].
  ///
  /// Idempotent by [journeyStartReminderId]: a changed start or lead schedules
  /// the same key again, so the OS replaces the old alarm instead of stacking a
  /// second one the user can never find. Anything that makes the reminder
  /// impossible or unwanted cancels that same key.
  Future<void> _syncJourneyStartReminder(Journey journey) async {
    final id = journeyStartReminderId(journey.id);
    final lead = journey.startReminderLeadMinutes;
    final wantsReminder =
        journey.startReminderEnabled &&
        !journey.isDraft &&
        !journey.completed &&
        journey.endTime == null &&
        lead != null;
    final reminder = wantsReminder
        ? journeyReminderTime(
            start: journey.startTime,
            leadMinutes: lead,
            now: DateTime.now(),
          )
        : null;
    if (reminder == null) {
      await _startReminders.cancel(id);
      return;
    }
    await _startReminders.schedule(id: id, scheduledTime: reminder);
  }

  Future<void> updateJourney(Journey journey) async {
    if (journey.isDraft) {
      await saveDraft(journey);
      return;
    }
    try {
      await _persistJourney(journey);
    } catch (e) {
      _error = 'Failed to update journey: $e';
      notifyListeners();
    }
  }

  Future<bool> editJourneyIdentity(
    String id, {
    String? customTitle,
    String? origin,
    String? destination,
    Location? originPlace,
    Location? destinationPlace,
    bool removeOriginPin = false,
    bool removeDestinationPin = false,
    bool retainInferredDestinationPin = false,
  }) async {
    final journey = getJourneyById(id);
    if (journey == null || _finishing.contains(id)) return false;

    JourneyStop editEndpoint(JourneyStop stop) {
      if (stop.role == JourneyStopRole.waypoint) return stop;
      final isDestination = stop.role == JourneyStopRole.destination;
      final name = isDestination ? destination : origin;
      final place = isDestination ? destinationPlace : originPlace;
      final removePin = isDestination ? removeDestinationPin : removeOriginPin;
      var edited = stop.copyWith(name: name);
      if (removePin) {
        edited = edited.copyWith(
          clearCoordinates: true,
          clearLocationId: true,
          matchSavedPlace: false,
        );
      } else if (place != null) {
        edited = edited.withSavedPlace(place);
      }
      final moved =
          edited.latitude != stop.latitude ||
          edited.longitude != stop.longitude ||
          edited.locationId != stop.locationId ||
          edited.matchSavedPlace != stop.matchSavedPlace ||
          (edited.latitude == null &&
              edited.locationId == null &&
              edited.name.trim().toLowerCase() !=
                  stop.name.trim().toLowerCase());
      if (!isDestination ||
          !moved ||
          (retainInferredDestinationPin && place != null && !removePin)) {
        return edited;
      }
      return edited.copyWith(
        clearArrivedAt: true,
        clearDepartedAt: true,
        clearLoggedAt: true,
        clearAtStop: true,
        detectDeparture: false,
        ignoreLegacyArrival: true,
      );
    }

    try {
      await _persistJourney(
        journey.copyWith(
          customTitle: customTitle,
          stops: journey.stops.map(editEndpoint).toList(),
        ),
      );
      return true;
    } catch (e) {
      _error = 'Failed to update journey: $e';
      notifyListeners();
      return false;
    }
  }

  Future<void> deleteJourney(String id) async {
    try {
      final removed = getJourneyById(id);
      if (removed == null) return;
      await _withRecorderStopped(id, () async {
        final rows = await _storage.getTransactionsByJourney(id);
        await _storage.commitJourneyEdit(
          original: removed,
          replacement: null,
          track: null,
          detach: rows.whereType<Expense>(),
        );
        recorder?.replaceSavedTrack(id, null);
        _journeys.removeWhere((j) => j.id == id);
        _refreshActiveJourney();
        notifyListeners();
      });
      await NotificationService.cancelScheduled('journey_end_$id');
      await _startReminders.cancel(journeyStartReminderId(id));
      // After the records, for the same reason as a checklist item: a failed
      // delete must not leave a record pointing at a file that is gone.
      final candidates = [
        removed.coverPhoto,
        ...removed.stops.map((s) => s.photo),
      ].whereType<LocalPhoto>();
      if (candidates.isNotEmpty) {
        // One archived file can be referenced by both a trip and a pack.
        final retained = <LocalPhoto?>[
          for (final trip in _journeys) ...[
            trip.coverPhoto,
            ...trip.stops.map((s) => s.photo),
          ],
          for (final pack in await _storage.getAllChecklists())
            ...pack.items.map((i) => i.photo),
        ];
        final paths = {
          for (final photo in retained.whereType<LocalPhoto>()) ...[
            photo.path,
            ?photo.originalPath,
          ],
        };
        for (final photo in candidates) {
          for (final path in {photo.path, ?photo.originalPath}) {
            if (!paths.contains(path)) {
              await photos.delete(LocalPhoto(path: path));
            }
          }
        }
      }
    } catch (e) {
      _error = 'Failed to delete journey: $e';
      notifyListeners();
    }
  }

  /// Starts a journey and returns it.
  ///
  /// [plannedEnd] is the end the user entered. A journey whose whole span is
  /// already in the past is recorded COMPLETED on save: it is a retrospective
  /// record, and leaving it "active" would park a finished trip in the hero
  /// card and the reminders. An end still to come is stored as
  /// [Journey.plannedEndTime] with no actual end; an end before the start is
  /// refused, because no record can honestly claim it.
  ///
  /// [checklists] is not optional in practice: when a journey is created with
  /// items, those items must become a real checklist in the same breath, or the
  /// trip carries a packing list nothing can tick, the Pack tab never shows it,
  /// and the trip's own "Pack for this trip" button stays on screen forever
  /// reporting that the user has already packed.
  ///
  /// The step lives here rather than in the screen that calls it, because that
  /// was the bug: a caller that forgot it got a journey whose items went
  /// nowhere. A test that called this method directly, without the screen around
  /// it, proved exactly that.
  Future<Journey> startJourney({
    required String destination,
    required String origin,
    String notes = '',
    List<String>? items,
    DateTime? plannedStart,
    DateTime? plannedEnd,
    bool isSolo = false,
    JourneyKind kind = JourneyKind.journey,
    ChecklistProvider? checklists,
  }) async {
    final start = plannedStart ?? DateTime.now();
    final now = DateTime.now();
    final usableEnd = plannedEnd != null && !plannedEnd.isBefore(start)
        ? plannedEnd
        : null;
    // Both ends in the past means the trip already happened. The check is on
    // the END: an end before now implies a start before now too, because an
    // end before the start was refused above.
    final isRetrospective = usableEnd != null && usableEnd.isBefore(now);
    final journey = Journey(
      destination: destination,
      origin: origin,
      notes: notes,
      items: items ?? const [],
      startTime: start,
      plannedEndTime: usableEnd,
      endTime: isRetrospective ? usableEnd : null,
      completed: isRetrospective,
      isSolo: isSolo,
      kind: kind,
    );
    await addJourney(journey);

    final planned = items ?? const <String>[];
    if (checklists != null && planned.any((i) => i.trim().isNotEmpty)) {
      await checklists.adoptJourneyItems(
        journey,
        Checklist(
          name: journey.title.isEmpty ? 'Pack' : 'Pack for ${journey.title}',
          description: 'Packing list for ${journey.title}',
          journeyId: journey.id,
        ),
      );
    }
    return journey;
  }

  /// Starts an UPCOMING journey now, without creating a new record.
  ///
  /// The planned trip already exists: it is the record the user looked at, with
  /// its route, pack and planned end. Starting it early moves its start to
  /// this instant and keeps [Journey.plannedEndTime] as the plan it still is.
  /// [startJourney] is not reused here even though both end with a running
  /// trip: that method CREATES a record, so reusing it would leave the planned
  /// one behind as a second, duplicate trip.
  ///
  /// The one-active-trip rule still applies. A running trip refuses the start
  /// with null, and the caller decides how to say so (the A6 sheet in the
  /// editor, a message on the trip screen). An upcoming or completed trip does
  /// not block.
  Future<Journey?> startUpcomingJourney(String id) async {
    final journey = getJourneyById(id);
    if (journey == null || journey.isDraft) return null;
    if (journey.status != JourneyStatus.upcoming) return null;

    final running = activeJourney;
    if (running != null &&
        running.id != journey.id &&
        running.status == JourneyStatus.active) {
      return null;
    }

    final started = journey.copyWith(startTime: DateTime.now(), isDraft: false);
    await updateJourney(started);
    return started;
  }

  /// Creates an empty draft for the journey editor and returns it.
  ///
  /// The record is written the moment the editor opens, not when the user
  /// leaves. That is the whole point of the stream: a phone call, a dead
  /// battery or a stray back gesture must not throw away typing. Every field
  /// change afterwards is a save onto THIS record.
  ///
  /// [plannedStart] is the start the user picked in the editor, if any. When
  /// none was picked, `startTime` is set to the SAME instant as `createdAt`, so
  /// "the user chose a start" can be answered by comparing the two without a
  /// second field on the model. See [startDraft].
  Future<Journey> createDraft({
    String destination = '',
    Location? destinationPlace,
    String origin = '',
    Location? originPlace,
    String notes = '',
    List<String>? items,
    DateTime? plannedStart,
    DateTime? plannedEnd,
    bool isSolo = false,
    JourneyKind kind = JourneyKind.journey,
  }) async {
    final now = DateTime.now();
    var draft = Journey(
      destination: destinationPlace?.name ?? destination,
      origin: originPlace?.name ?? origin,
      notes: notes,
      items: items ?? const [],
      startTime: plannedStart ?? now,
      plannedEndTime: plannedEnd,
      isSolo: isSolo,
      kind: kind,
      isDraft: true,
      createdAt: now,
      updatedAt: now,
    );
    if (originPlace != null || destinationPlace != null) {
      draft = draft.copyWith(
        stops: [
          for (final stop in draft.stops)
            if (stop.role == JourneyStopRole.origin && originPlace != null)
              stop.withSavedPlace(originPlace)
            else if (stop.role == JourneyStopRole.destination &&
                destinationPlace != null)
              stop.withSavedPlace(destinationPlace)
            else
              stop,
        ],
      );
    }
    await addJourney(draft);
    return draft;
  }

  /// Draft ids being converted or discarded right now.
  ///
  /// A save that was already in flight when the state changed must not win.
  /// These sets are checked before the write and again after it, so the later
  /// conversion or discard can repair whatever the save left behind.
  final Set<String> _convertingDrafts = <String>{};
  final Set<String> _discardedDrafts = <String>{};

  /// Autosave can only update a record that is still a draft.
  ///
  /// The cache is updated BEFORE the write so the form and the list agree the
  /// moment the debounce fires. The write is still authoritative: if a
  /// conversion or discard happened while it was in flight, the repair below
  /// puts that newer state back into storage.
  Future<bool> saveDraft(Journey draft, {bool insertIfMissing = false}) async {
    final current = getJourneyById(draft.id);
    if (!draft.isDraft || !(current?.isDraft ?? insertIfMissing)) return false;
    if (_convertingDrafts.contains(draft.id) ||
        _discardedDrafts.contains(draft.id)) {
      return false;
    }
    _putJourneyInMemory(draft);
    notifyListeners();
    try {
      await _storage.updateJourney(draft);
      if (_discardedDrafts.contains(draft.id)) {
        await _storage.deleteJourney(draft.id);
        return false;
      }
      final latest = getJourneyById(draft.id);
      if (latest != null && !latest.isDraft) {
        // The conversion won while this save was awaiting storage. Write the
        // converted record back so the stale draft cannot resurface.
        await _storage.updateJourney(latest);
      }
      if (_error?.startsWith('Failed to save draft:') ?? false) {
        _error = null;
        notifyListeners();
      }
      return latest?.isDraft == true;
    } catch (e) {
      // A failed write must not appear in the list as a saved edit. Never
      // replace a newer edit, conversion or deletion with this older record.
      if (identical(getJourneyById(draft.id), draft)) {
        if (current != null) {
          _putJourneyInMemory(current);
        } else {
          _journeys.removeWhere((j) => j.id == draft.id);
        }
      }
      _error = 'Failed to save draft: $e';
      notifyListeners();
      return false;
    }
  }

  /// A linked pack may predate the draft. Removing a trip never gives
  /// permission to delete the user's pack, its rows or its photos.
  Future<bool> discardDraft(String id, {ChecklistProvider? checklists}) async {
    if (getJourneyById(id)?.isDraft != true ||
        _convertingDrafts.contains(id) ||
        !_discardedDrafts.add(id)) {
      return false;
    }
    final detached = <Checklist>[];
    try {
      if (checklists != null) {
        for (final pack in checklists.getChecklistsForJourney(id)) {
          if (!await checklists.updateChecklist(
            pack.copyWith(clearJourney: true),
          )) {
            throw StateError('Could not unlink a pack');
          }
          detached.add(pack);
        }
      }
      await _storage.deleteJourney(id);
      _journeys.removeWhere((journey) => journey.id == id);
      _refreshActiveJourney();
      notifyListeners();
      return true;
    } catch (e) {
      _discardedDrafts.remove(id);
      for (final pack in detached) {
        await checklists!.updateChecklist(pack);
      }
      _error = 'Failed to discard draft: $e';
      notifyListeners();
      return false;
    }
  }

  /// Converts the draft into a real journey and returns it.
  ///
  /// Carries J5's save rules verbatim: an end in the past makes the trip a
  /// completed, retrospective record; an end still to come is stored as the
  /// planned end; no end (or one before the start, which the form refuses) is
  /// an open-ended ACTIVE trip once the start is in the past.
  ///
  /// A start the user never picked means "now". Keeping the draft's creation
  /// instant would file a plan abandoned last week as a trip that began last
  /// week; picking a start is how a retroactive trip says so.
  ///
  /// The packing checklist is created at most ONCE: the query comes first, so a
  /// conversion that ran twice cannot produce two lists for one trip.
  Future<Journey?> startDraft(
    String id, {
    ChecklistProvider? checklists,
    Journey? edits,
  }) async {
    final current = getJourneyById(id);
    if (current == null || !current.isDraft || _discardedDrafts.contains(id)) {
      return null;
    }
    if (edits != null && (edits.id != id || !edits.isDraft)) return null;
    _convertingDrafts.add(id);
    try {
      final draft = edits ?? current;

      final now = DateTime.now();
      final start = draft.startTime == draft.createdAt ? now : draft.startTime;
      final requestedEnd = draft.plannedEndTime;
      final usableEnd = requestedEnd != null && !requestedEnd.isBefore(start)
          ? requestedEnd
          : null;
      final isRetrospective = usableEnd != null && usableEnd.isBefore(now);

      final started = draft.copyWith(
        isDraft: false,
        startTime: start,
        plannedEndTime: usableEnd,
        clearPlannedEnd: usableEnd == null,
        endTime: isRetrospective ? usableEnd : null,
        completed: isRetrospective,
      );
      final running = activeJourney;
      if (started.status == JourneyStatus.active &&
          running?.status == JourneyStatus.active) {
        return null;
      }

      try {
        await _persistJourney(started);
      } catch (e) {
        _error = 'Failed to save journey: $e';
        notifyListeners();
        return null;
      }

      if (checklists != null &&
          checklists.getChecklistsForJourney(started.id).isEmpty) {
        final planned = started.items
            .where((item) => item.trim().isNotEmpty)
            .toList();
        if (planned.isNotEmpty) {
          await checklists.adoptJourneyItems(
            started,
            Checklist(
              name: 'Pack for ${started.title}',
              description: 'Packing list for ${started.title}',
              journeyId: started.id,
            ),
          );
        }
      }
      return started;
    } finally {
      _convertingDrafts.remove(id);
    }
  }

  /// Ends the trip with [id].
  ///
  /// An id that matches NOTHING does nothing at all. It used to answer a
  /// missing id with the active journey — `orElse: () => _activeJourney ??
  /// Journey(destination: '', origin: '')` — so a stale id (a screen that
  /// rebuilt, a trip already ended somewhere else, a trip that has since been
  /// deleted) silently ended whichever trip happened to be running. The caller
  /// asked to end one trip and a different, unrelated one ended, with no error
  /// and no undo.
  ///
  /// Publish completion only after all three boxes are durable.
  Future<void> completeJourney(
    String id, {
    DateTime? endedAt,
    bool removeLater = false,
  }) async {
    final journey = getJourneyById(id);
    if (journey == null ||
        journey.isDraft ||
        (journey.completed && endedAt == null)) {
      return;
    }
    final end = endedAt ?? DateTime.now();
    try {
      await _withRecorderStopped(id, () async {
        final current = await _storage.getJourney(id);
        if (current == null) throw StateError('Journey no longer exists.');
        final edit = await JourneyEnd.read(_storage, current, end);
        final completed = edit.completed(removeLater: removeLater);
        final track = edit.retained;
        await _storage.commitJourneyEdit(
          original: current,
          replacement: completed,
          track: track,
          detach: removeLater ? edit.expenses : const [],
        );
        recorder?.replaceSavedTrack(id, track);
        _putJourneyInMemory(completed);
        _refreshActiveJourney();
        _error = null;
        notifyListeners();
      });
      await NotificationService.cancelScheduled('journey_end_$id');
      await _startReminders.cancel(journeyStartReminderId(id));
    } catch (e) {
      _error = 'Failed to end journey: $e';
      notifyListeners();
    }
  }

  Future<JourneyEnd> previewEnd(String id, DateTime end) async {
    await recorder?.flush();
    return JourneyEnd.read(_storage, getJourneyById(id)!, end);
  }

  Future<int> pointsBeforeStart(String id, DateTime start) async {
    await recorder?.flush();
    final track = await _storage.getJourneyTrack(id);
    return track?.points.where((point) => point.at.isBefore(start)).length ?? 0;
  }

  Future<int> expensesBeforeStart(String id, DateTime start) async {
    final rows = await _storage.getLiveTransactionsByJourney(id);
    return rows
        .whereType<Expense>()
        .where((expense) => expense.date.isBefore(start))
        .length;
  }

  /// Correct the recorded start, with an optional trim of prior GPS history.
  /// The journey and its trimmed route are published together after the write.
  Future<bool> editJourneyStart(
    String id,
    DateTime start, {
    bool trimEarlier = false,
  }) async {
    final journey = getJourneyById(id);
    if (journey == null || _finishing.contains(id)) return false;

    Journey edit(Journey current) {
      final actualEnd = current.endTime;
      final plannedEnd = current.plannedEndTime;
      final firstStop = current.firstRecordedStop;
      final firstStopTime = firstStop?.arrivedAt ?? firstStop?.departedAt;
      if (firstStopTime != null && start.isAfter(firstStopTime)) {
        throw StateError('Choose a start on or before ${firstStop!.name}.');
      }
      if ((actualEnd != null && start.isAfter(actualEnd)) ||
          (actualEnd == null &&
              plannedEnd != null &&
              start.isAfter(plannedEnd)) ||
          (current.status != JourneyStatus.upcoming &&
              start.isAfter(clock.now()))) {
        throw StateError('Start time is outside the journey range.');
      }
      return current.copyWith(
        startTime: start,
        stops: [
          for (final stop in current.stops)
            if (stop.role == JourneyStopRole.origin)
              stop.copyWith(
                arrivedAt:
                    stop.arrivedAt?.isAtSameMomentAs(current.startTime) == true
                    ? start
                    : null,
                departedAt:
                    stop.departedAt?.isAtSameMomentAs(current.startTime) == true
                    ? start
                    : null,
              )
            else
              stop,
        ],
      );
    }

    try {
      if (!trimEarlier || !start.isAfter(journey.startTime)) {
        final wasRunning = _activeJourney?.id == id;
        await _persistJourney(edit(journey));
        if (wasRunning || _activeJourney?.id == id) {
          await resyncRecording?.call(_activeJourney);
        }
        return true;
      }
      await _withRecorderStopped(id, () async {
        final current = await _storage.getJourney(id);
        if (current == null) throw StateError('Journey no longer exists.');
        final edited = edit(current);
        final track = (await _storage.getJourneyTrack(id))?.startingAt(start);
        await _storage.commitJourneyEdit(
          original: current,
          replacement: edited,
          track: track,
          detach: const [],
        );
        recorder?.replaceSavedTrack(id, track);
        _putJourneyInMemory(edited);
        _refreshActiveJourney();
        _error = null;
        notifyListeners();
      });
      return true;
    } catch (e) {
      _error = 'Failed to update journey start: $e';
      notifyListeners();
      return false;
    }
  }

  // ===== THE ROUTE: STOPS, THEIR NOTES AND ARRIVALS =====
  //
  // One trip can now have waypoints between its endpoints, and every stop can
  // say what happened there and what the leg ending at it was like. All of it
  // edits the SAME Journey record through [updateJourney]: the route is not a
  // side file, it is the trip.
  //
  // TWO INVARIANTS every method here keeps:
  //   1. `order` runs 0..n-1 contiguous in route order after any mutation, so
  //      the timeline never has to guess.
  //   2. The endpoint stops are REALITIES of the route, not rows of it: they
  //      cannot be deleted and cannot be reordered — a route without a start
  //      and an end is not a route.

  /// Puts [name] between the stops — after [afterStopId], or, with none given,
  /// directly before the destination.
  ///
  /// Waypoint insertion is the DEFAULT, and that is deliberate: "add a stop"
  /// from the trip screen means "I stopped somewhere on the way", and the
  /// caller names the exact neighbouring stop when it knows one.
  Future<JourneyStop?> addStop(
    String journeyId,
    String name, {
    String notes = '',
    String? afterStopId,
    double? latitude,
    double? longitude,
    String? locationId,
    DateTime? arrivedAt,
    DateTime? loggedAt,
    DateTime? departedAt,
    bool atStop = false,
    bool detectDeparture = false,
  }) async {
    final journey = getJourneyById(journeyId);
    final trimmed = name.trim();
    if (journey == null || trimmed.isEmpty) return null;

    final route = journey.sortedStops;
    final index = Journey.waypointInsertionIndex(route, afterStopId);

    final stop = JourneyStop(
      journeyId: journeyId,
      role: JourneyStopRole.waypoint,
      name: trimmed,
      notes: notes,
      order: index,
      latitude: latitude,
      longitude: longitude,
      locationId: locationId,
      arrivedAt: arrivedAt?.toLocal(),
      loggedAt: loggedAt ?? DateTime.now(),
      departedAt: departedAt?.toLocal(),
      atStop: atStop && departedAt == null,
      detectDeparture: detectDeparture,
    );

    final withStop = [
      ...route.sublist(0, index),
      stop,
      ...route.sublist(index),
    ];
    await updateJourney(journey.copyWith(stops: _renumbered(withStop)));
    return getJourneyById(journeyId)?.stops
        .where((row) => row.id == stop.id)
        .firstOrNull;
  }

  /// Edits a stop's name, its "what happened here" notes, or its incoming leg
  /// description. The stop's id never changes on an edit: expenses assigned to
  /// this leg keep pointing at it.
  Future<void> updateStop(
    String journeyId,
    String stopId, {
    String? name,
    String? notes,
    String? legNote,
    double? latitude,
    double? longitude,
    String? locationId,
    DateTime? arrivedAt,
    DateTime? departedAt,
    bool clearArrivedAt = false,
    bool clearCoordinates = false,
    bool clearLocationId = false,
  }) async {
    final journey = getJourneyById(journeyId);
    if (journey == null) return;

    final now = clock.now();
    final next = [
      for (final stop in journey.stops)
        stop.id == stopId
            ? _editedStop(
                stop,
                now: now,
                name: name,
                notes: notes,
                legNote: legNote,
                latitude: latitude,
                longitude: longitude,
                locationId: locationId,
                arrivedAt: arrivedAt,
                departedAt: departedAt,
                clearArrivedAt: clearArrivedAt,
                clearCoordinates: clearCoordinates,
                clearLocationId: clearLocationId,
              )
            : stop,
    ];
    await updateJourney(journey.copyWith(stops: next));
  }

  /// Applies one stop edit while keeping the live-at-stop flag honest.
  ///
  /// A new historical arrival clears it; a departure clears it; clearing the
  /// arrival clears it. An edit that does not touch the arrival leaves the
  /// flag alone — renaming a stop must not drop the banner the user is
  /// standing in.
  static JourneyStop _editedStop(
    JourneyStop stop, {
    required DateTime now,
    String? name,
    String? notes,
    String? legNote,
    double? latitude,
    double? longitude,
    String? locationId,
    DateTime? arrivedAt,
    DateTime? departedAt,
    required bool clearArrivedAt,
    required bool clearCoordinates,
    bool clearLocationId = false,
  }) {
    final bool? atStop;
    if (clearArrivedAt || departedAt != null) {
      atStop = false;
    } else if (arrivedAt != null) {
      atStop = _isLiveArrival(role: stop.role, at: arrivedAt, now: now);
    } else {
      atStop = null;
    }
    // A MANUAL POINT IS NOT THE SAVED PLACE. Typing coordinates (or taking the
    // phone's own fix) records where the stop really was; keeping a link to the
    // old place would leave the row claiming a saved place it no longer sits
    // at. Clearing the point drops the link for the same reason.
    final manualPoint = latitude != null || longitude != null;
    return stop.copyWith(
      name: name?.trim(),
      notes: notes,
      legNote: legNote,
      latitude: latitude,
      longitude: longitude,
      locationId: locationId,
      arrivedAt: arrivedAt,
      // loggedAt is deliberately absent: when a stop was written down is a
      // fact about the log, not a field the editor owns.
      departedAt: departedAt,
      atStop: atStop,
      clearArrivedAt: clearArrivedAt,
      clearCoordinates: clearCoordinates,
      matchSavedPlace: clearCoordinates || (manualPoint && locationId == null)
          ? false
          : null,
      clearLocationId:
          clearLocationId ||
          clearCoordinates ||
          (manualPoint && locationId == null),
    );
  }

  /// Removes a waypoint and renumbers the route.
  ///
  /// Returns whether anything happened: `false` means a missing stop or an
  /// endpoint — the route WILL KEEP its endpoints, and the caller can say
  /// "endpoints cannot be deleted" rather than the delete silently doing
  /// nothing.
  /// Replaces (or clears) the trip's cover photo, deleting the file it
  /// replaced. The record is written first: an orphaned file is invisible,
  /// a record pointing at a deleted file is a broken image the user sees.
  Future<bool> setJourneyCover(
    String journeyId,
    LocalPhoto? photo, {
    LocalPhoto? expected,
  }) async {
    final journey = getJourneyById(journeyId);
    if (journey == null) return false;
    final old = journey.coverPhoto;
    if (expected != null && old != expected) return false;
    await updateJourney(
      journey.copyWith(coverPhoto: photo, clearCoverPhoto: photo == null),
    );
    final saved = getJourneyById(journeyId);
    if (saved == null || saved.coverPhoto != photo) return false;
    await photos.delete(old, keeping: photo);
    return true;
  }

  /// Attaches (or clears) one stop's photo.
  Future<bool> setStopPhoto(
    String journeyId,
    String stopId,
    LocalPhoto? photo, {
    LocalPhoto? expected,
  }) async {
    final journey = getJourneyById(journeyId);
    if (journey == null) return false;
    final target = journey.stops.where((stop) => stop.id == stopId).firstOrNull;
    if (target == null) return false;
    final old = target.photo;
    if (expected != null && old != expected) return false;
    final next = [
      for (final stop in journey.stops)
        stop.id == stopId
            ? stop.copyWith(photo: photo, clearPhoto: photo == null)
            : stop,
    ];
    await updateJourney(journey.copyWith(stops: next));
    final saved = getJourneyById(journeyId)?.stops
        .where((stop) => stop.id == stopId)
        .firstOrNull;
    if (saved == null || saved.photo != photo) return false;
    await photos.delete(old, keeping: photo);
    return true;
  }

  Future<bool> deleteStop(String journeyId, String stopId) async {
    final journey = getJourneyById(journeyId);
    if (journey == null) return false;
    final target = journey.stops.where((stop) => stop.id == stopId).firstOrNull;
    if (target == null) return false;
    if (target.role == JourneyStopRole.origin ||
        target.role == JourneyStopRole.destination) {
      return false;
    }

    final next = journey.stops.where((stop) => stop.id != stopId).toList();
    await updateJourney(journey.copyWith(stops: _renumbered(next)));
    await photos.delete(target.photo);
    return true;
  }

  /// Slides one waypoint one position up or down the route.
  ///
  /// A stop that would land ON an endpoint does not move: the endpoints anchor
  /// the route. A screen turning this into up/down buttons can therefore
  /// disable them at the edges without needing to know why.
  Future<void> moveStop(
    String journeyId,
    String stopId, {
    required bool down,
  }) async {
    final journey = getJourneyById(journeyId);
    if (journey == null) return;

    final route = journey.sortedStops;
    final index = route.indexWhere((stop) => stop.id == stopId);
    if (index == -1) return;
    // An endpoint refuses by IDENTITY, not by target: the route starts and
    // ends with the same stops, always.
    if (route[index].role == JourneyStopRole.origin ||
        route[index].role == JourneyStopRole.destination) {
      return;
    }

    final target = down ? index + 1 : index - 1;
    if (target <= 0 || target >= route.length - 1) return;

    // Swapping the POSITIONS in a list does nothing while `order` still says
    // otherwise — the renumber below sorts by `order`, so the two stops swap
    // their ORDER VALUES, not their places in a list no one reads again.
    final next = [...route];
    final movingOrder = route[index].order;
    final displaced = route[target].order;
    next[target] = next[target].copyWith(order: movingOrder);
    next[index] = next[index].copyWith(order: displaced);
    await updateJourney(journey.copyWith(stops: _renumbered(next)));
  }

  /// Stamps "we got here" on one stop.
  ///
  /// The arrival drives THREE things: the timeline shows when the route got
  /// there, the leg suggestion uses its window (see
  /// [Journey.suggestedStopFor]) and the journey log derives an arrival row
  /// from it. Everything else about the stop is untouched.
  ///
  /// [atStop] controls the live-at-stop flag. When omitted it is derived from
  /// the arrival itself: "now" (or an explicit time within five minutes) is a
  /// live arrival; an older time is history and must not pause anything. The
  /// destination is never an at-stop: reaching it offers to finish the trip.
  Future<void> markArrived(
    String journeyId,
    String stopId, {
    DateTime? arrival,
    bool? atStop,
    bool detectDeparture = false,
  }) async {
    final journey = getJourneyById(journeyId);
    if (journey == null) return;

    // DEFENSIVE NORMALISATION. Every caller stores a local instant, except an
    // old position fix that arrived as UTC. Converting here means a stale
    // caller, an imported value or the device wake-up path cannot write a UTC
    // wall time into a ledger that reads local. Local stays local.
    final now = clock.now();
    final at = (arrival ?? now).toLocal();
    final target = journey.stops.where((stop) => stop.id == stopId).firstOrNull;
    final wantsLive =
        atStop ?? _isLiveArrival(role: target?.role, at: at, now: now);
    // Only a waypoint can be a live at-stop: the origin's arrival is the
    // "left at" stamp, and the destination is handled as an arrival.
    final live = wantsLive && target?.role == JourneyStopRole.waypoint;

    final next = [
      for (final stop in journey.stops)
        stop.id == stopId
            ? stop.copyWith(
                arrivedAt: at,
                atStop: live,
                detectDeparture: detectDeparture && live,
              )
            : stop,
    ];
    await updateJourney(journey.copyWith(stops: next));
  }

  /// Whether [at] is a LIVE arrival rather than a logged historical one.
  ///
  /// Five minutes is the tolerance for a watcher fix that was captured just
  /// before the write; anything older is a record the user entered by hand.
  /// Only a waypoint can be a live at-stop: the endpoints are the route's
  /// bookends, not places to park.
  static bool _isLiveArrival({
    required JourneyStopRole? role,
    required DateTime at,
    required DateTime now,
  }) {
    if (role != JourneyStopRole.waypoint) return false;
    return !at.isBefore(now.subtract(const Duration(minutes: 5)));
  }

  /// Stamps "we started moving again" on one stop.
  ///
  /// Only a stop that was actually reached can be departed, and only once: a
  /// second tap is the same fact, not a later one. A correction earlier than
  /// the arrival is clamped to the arrival, so dwell can never read negative.
  /// One write — the caller may resume GPS beside it, but this method owns the
  /// ledger.
  ///
  /// The in-flight key is claimed BEFORE the first await, so two overlapping
  /// calls cannot both see `departedAt == null` and write different times.
  Future<void> markDeparted(
    String journeyId,
    String stopId, {
    DateTime? at,
  }) async {
    final key = '$journeyId::$stopId';
    if (_departingStopIds.contains(key)) return;
    _departingStopIds.add(key);
    try {
      final journey = getJourneyById(journeyId);
      if (journey == null) return;

      final target = journey.stops
          .where((stop) => stop.id == stopId)
          .firstOrNull;
      if (target == null ||
          target.arrivedAt == null ||
          target.departedAt != null) {
        return;
      }

      // Same normalisation as [markArrived]: the ledger speaks the user's
      // local clock, and a stale UTC caller must not write a wall time that
      // reads hours off.
      final local = (at ?? clock.now()).toLocal();
      final arrived = target.arrivedAt!;
      final departedAt = local.isBefore(arrived) ? arrived : local;

      final next = [
        for (final stop in journey.stops)
          stop.id == stopId
              ? stop.copyWith(departedAt: departedAt, atStop: false)
              : stop,
      ];
      await updateJourney(journey.copyWith(stops: next));
    } finally {
      _departingStopIds.remove(key);
    }
  }

  /// The stop the running trip is dwelling at right now, if any.
  ///
  /// A destination arrival ends the trip rather than pausing it, so it is not
  /// a dwell stop. Completed and upcoming trips have no "right now" at all.
  JourneyStop? currentStopFor(String journeyId) =>
      getJourneyById(journeyId)?.currentWaypoint;

  /// Adds a handwritten row to the journey log.
  ///
  /// Blank refuses — an empty note is nothing the user meant to write, and a
  /// log row the user never typed would read back as if they had.
  Future<JourneyLogNote?> addLogNote(String journeyId, String text) async {
    final journey = getJourneyById(journeyId);
    final trimmed = text.trim();
    if (journey == null || trimmed.isEmpty) return null;

    final note = JourneyLogNote(
      journeyId: journeyId,
      text: trimmed,
      createdAt: DateTime.now(),
    );
    await updateJourney(
      journey.copyWith(logNotes: [...journey.logNotes, note]),
    );
    return note;
  }

  /// Takes a handwritten row back out. Derived log entries (arrivals,
  /// expenses, the trip's own bookends) are unaffected — they are built from
  /// the trip's data, never stored.
  Future<void> deleteLogNote(String journeyId, String noteId) async {
    final journey = getJourneyById(journeyId);
    if (journey == null) return;

    await updateJourney(
      journey.copyWith(
        logNotes: journey.logNotes.where((note) => note.id != noteId).toList(),
      ),
    );
  }

  /// Route order, contiguous again: 0..n-1 through the sorted copy.
  ///
  /// The one way the route's `order` gets repaired after ANY mutation — an
  /// insert, a delete, a move — so no caller ever reimplements it.
  static List<JourneyStop> _renumbered(List<JourneyStop> stops) {
    final sorted = [...stops]..sort((a, b) => a.order.compareTo(b.order));
    return [
      for (var i = 0; i < sorted.length; i++) sorted[i].copyWith(order: i),
    ];
  }

  // ===== SHARED TRIP COSTS =====
  //
  // Everything below is about one question — who owes whom — and nothing here
  // creates a transaction. Ticking a settled payment deliberately writes NO
  // income record: a reimbursement is money coming back to you for money you
  // already spent, and counting it as income would inflate income, corrupt the
  // balance, double it in the charts and push every budget off. The expense
  // still counts FULLY against the user's own spending; what the split tracks is
  // a receivable, not a second expense.

  /// Adds someone to the trip's roster, by name.
  ///
  /// Returns the new participant, or null when the name was blank or already on
  /// the list. Two people with the same name are a real thing — a trip with two
  /// Rajs needs distinguishing — so the check is on the exact string the user
  /// typed and they are told rather than blocked.
  Future<TripParticipant?> addParticipant(String journeyId, String name) async {
    final journey = getJourneyById(journeyId);
    final trimmed = name.trim();
    if (journey == null || trimmed.isEmpty) return null;

    final participant = TripParticipant.create(name: trimmed);
    await _saveSharedTripFields(
      journey,
      participants: [...journey.participants, participant],
      // Adding somebody is the clearest possible statement that this is no
      // longer a solo trip, so the flag stops applying. A trip could not be
      // both declared solo and have a roster without the two contradicting
      // each other on the same screen.
      isSolo: false,
    );
    return participant;
  }

  /// Declares a trip solo, or takes the declaration back.
  ///
  /// One direction is set from the start-trip form and the other from the trip's
  /// own Shared block, which means the flag has to be reversible from the trip
  /// and not only at creation. Declaring a trip solo and then finding no way to
  /// undeclare it is the app refusing a decision the user is entitled to change.
  Future<void> setSolo(String journeyId, {required bool solo}) async {
    final journey = getJourneyById(journeyId);
    if (journey == null || journey.isSolo == solo) return;
    await _saveSharedTripFields(
      journey,
      isSolo: solo,
      // Going solo EMPTIES the roster. Flipping the flag alone left the
      // participants on the record while the trip switched to the solo branch
      // of every screen: a trip that says nobody is on it, still carrying the
      // people it used to carry, and a roster that came back the moment the
      // flag was taken off. Taking the flag off empties nothing — there is no
      // roster to restore, and inventing one would be worse.
      participants: solo ? const <TripParticipant>[] : null,
    );
  }

  Future<void> removeParticipant(String journeyId, String participantId) async {
    final journey = getJourneyById(journeyId);
    if (journey == null) return;

    // A tombstone, so a re-shared file that still lists them does not put them
    // straight back. Their expenses stay — the money was really spent on this
    // trip — they just stop being attributable to a person, which the settlement
    // reports as unassigned rather than dropping from the total.
    final updated = journey.withRemoved(participantId);

    await _saveSharedTripFields(
      updated,
      participants: updated.participants
          .where((p) => p.id != participantId)
          .toList(),
      // Removing the person who was "me" has to clear it too, or the app would
      // go on reporting a balance for someone no longer on the trip.
      localParticipantId: updated.localParticipantId,
      clearLocalParticipant: updated.localParticipantId == null,
      // Any tick naming the removed person is meaningless now.
      settledTransfers: updated.settledTransfers
          .where((key) => !key.startsWith('$participantId>'))
          .toList(),
    );
  }

  /// Records which participant on this trip is the user.
  ///
  /// This is the step that makes an imported trip answer "what do I owe?",
  /// which is the only number the person importing actually wants. It is asked
  /// during import and changeable afterwards.
  Future<void> setLocalParticipant(
    String journeyId,
    String? participantId,
  ) async {
    final journey = getJourneyById(journeyId);
    if (journey == null) return;
    await _saveSharedTripFields(
      journey,
      localParticipantId: participantId,
      clearLocalParticipant: participantId == null,
    );
  }

  Future<List<ParticipantTotal>> participantTotalsFor(
    String journeyId, {
    Currency currency = Currency.rs,
  }) async {
    final results = await tripSettlements(journeyId, fallback: currency);
    return [
      for (final balance
          in results[currency]?.settlement.balances ??
              const <ParticipantBalance>[])
        ParticipantTotal(
          id: balance.id,
          name: balance.name,
          amountPaidInPaise: balance.amountPaidInPaise,
        ),
    ];
  }

  Future<int> unattributedInPaiseFor(String journeyId) async =>
      (await tripSettlement(journeyId)).unattributedInPaise;

  Future<TripSettlement> tripSettlement(
    String journeyId, {
    Currency currency = Currency.rs,
  }) async {
    final results = await tripSettlements(journeyId, fallback: currency);
    return results[currency]?.settlement ?? settlementFor(const []);
  }

  Future<Map<Currency, TripCurrencySettlement>> tripSettlements(
    String journeyId, {
    required Currency fallback,
  }) async {
    final journey = getJourneyById(journeyId);
    if (journey == null) return const {};
    final expensesByCurrency = <Currency, List<Expense>>{};
    for (final expense in (await _storage.getTransactionsByJourney(
      journeyId,
    )).whereType<Expense>()) {
      expensesByCurrency
          .putIfAbsent(expense.currencyOr(fallback), () => [])
          .add(expense);
    }
    for (final key in journey.settledTransfers) {
      if (!key.contains('|')) continue;
      final currency = CurrencyX.fromCode(key.split('|').first);
      if (currency != null) expensesByCurrency.putIfAbsent(currency, () => []);
    }
    if (expensesByCurrency.isEmpty) expensesByCurrency[fallback] = [];
    final legacyCurrency = expensesByCurrency.containsKey(fallback)
        ? fallback
        : expensesByCurrency.keys.first;
    final legacyKeys = journey.settledTransfers
        .where((key) => !key.contains('|'))
        .toSet();
    final roster = {
      for (final participant in journey.participants) participant.id,
    };
    return {
      for (final entry in expensesByCurrency.entries)
        entry.key: _settlementForCurrency(
          journey,
          entry.key,
          entry.value,
          roster,
          legacyKeys: entry.key == legacyCurrency ? legacyKeys : const {},
        ),
    };
  }

  TripCurrencySettlement _settlementForCurrency(
    Journey journey,
    Currency currency,
    List<Expense> expenses,
    Set<String> roster, {
    required Set<String> legacyKeys,
  }) {
    final paidById = <String, int>{};
    final missingPayers = <Expense>[];
    var unattributed = 0;
    for (final expense in expenses) {
      final payer = expense.paidByParticipantId;
      final amount = expense.amountInMinorUnits;
      if (payer == null || !roster.contains(payer)) {
        missingPayers.add(expense);
        unattributed += amount;
      } else {
        paidById.update(
          payer,
          (total) => total + amount,
          ifAbsent: () => amount,
        );
      }
    }
    final prefix = '${currency.code}|';
    return TripCurrencySettlement(
      missingPayers: missingPayers,
      settlement: settlementFor(
        [
          for (final participant in journey.participants)
            ParticipantTotal(
              id: participant.id,
              name: participant.name,
              amountPaidInPaise: paidById[participant.id] ?? 0,
            ),
        ],
        unattributedInPaise: unattributed,
        paidKeys: {
          ...legacyKeys,
          ...journey.settledTransfers.where((key) => key.startsWith(prefix)),
        },
        keyPrefix: expenses.every((expense) => expense.currency == null)
            ? ''
            : prefix,
      ),
    );
  }

  /// Marks one transfer paid, or unmarks it.
  ///
  /// Records a KEY, not a row. The settlement is recomputed from the expenses
  /// every time it is shown, so a stored row would drift out of step the moment
  /// anyone added an expense. `fromId>toId:amountInPaise` is deterministic, so
  /// the same transfer keeps its tick across recomputes, and a file imported
  /// from another phone carries the same keys.
  ///
  /// NO TRANSACTION IS WRITTEN HERE, and that is deliberate rather than an
  /// oversight. See the note at the head of this section: a reimbursement is not
  /// income, and recording one would inflate income, the balance, the charts and
  /// every budget, while the original expense still counted in full.
  Future<void> toggleTransferSettled(
    String journeyId,
    String transferKey,
  ) async {
    final journey = getJourneyById(journeyId);
    if (journey == null) return;

    final ticks = [...journey.settledTransfers];
    final index = ticks.indexOf(transferKey);
    if (index == -1) {
      ticks.add(transferKey);
    } else {
      ticks.removeAt(index);
    }
    await _saveSharedTripFields(journey, settledTransfers: ticks);
  }

  /// "We're even" — clears every outstanding tick in one action.
  ///
  /// People say this and move on. Without it the app nags about an outstanding
  /// balance after the group has already settled over a table, which is worse
  /// than saying nothing at all. It records the keys rather than hiding them, so
  /// what happened is still in the data.
  Future<void> markWholeTripSettled(
    String journeyId, {
    Currency fallback = Currency.rs,
  }) async {
    final journey = getJourneyById(journeyId);
    if (journey == null) return;

    final settlements = await tripSettlements(journeyId, fallback: fallback);
    if (settlements.values.any((group) => group.missingPayers.isNotEmpty)) {
      return;
    }

    final keys = {
      ...journey.settledTransfers,
      for (final group in settlements.values)
        for (final transfer in group.settlement.transfers) transfer.key,
    }.toList();
    if (keys.length == journey.settledTransfers.length) return;
    await _saveSharedTripFields(journey, settledTransfers: keys);
  }

  /// Undoes "we're even".
  Future<void> clearSettledTransfers(String journeyId) async {
    final journey = getJourneyById(journeyId);
    if (journey == null) return;
    await _saveSharedTripFields(journey, settledTransfers: const []);
  }

  bool isTransferSettled(Journey journey, String transferKey) {
    return journey.settledTransfers.contains(transferKey);
  }

  /// Every shared trip with money still outstanding, across all journeys.
  ///
  /// Drives the "On `trip`" card on Transactions. Uses each trip's own stored
  /// ticks rather than assuming nothing is settled, so a trip the user has
  /// already closed stops appearing.
  Future<List<TripOutstanding>> outstandingAcrossTrips({
    Currency fallback = Currency.rs,
  }) async {
    final outstanding = <TripOutstanding>[];
    for (final journey in journeys) {
      if (!journey.isShared) continue;
      final groups = await tripSettlements(journey.id, fallback: fallback);
      final settledKeys = journey.settledTransfers.toSet();
      for (final entry in groups.entries) {
        final group = entry.value;
        final settlement = group.settlement;
        final remaining = settlement.transfers
            .where((transfer) => !settledKeys.contains(transfer.key))
            .toList();
        if (remaining.isEmpty && group.missingPayers.isEmpty) continue;
        final localNet =
            settlement
                .balancesAfterPaid(settledKeys)
                .where((balance) => balance.id == journey.localParticipantId)
                .firstOrNull
                ?.netInPaise ??
            0;
        outstanding.add(
          TripOutstanding(
            journey: journey,
            settlement: settlement,
            currency: entry.key,
            remainingTransfers: remaining,
            localNetInPaise: localNet,
            missingPayerCount: group.missingPayers.length,
          ),
        );
      }
    }
    return outstanding;
  }

  /// Builds the file to hand to a friend.
  Future<TripSnapshot> buildSnapshot(String journeyId) async {
    final journey = getJourneyById(journeyId);
    if (journey == null) {
      return TripSnapshot(
        journey: Journey(destination: '', origin: ''),
        expenses: const [],
        exportedBy: 'Someone',
      );
    }
    final localName = journey.localParticipant?.name;
    return TripSnapshot.fromJourney(
      journey: journey,
      expenses: await _storage.getTransactionsByJourney(journeyId),
      exportedBy: localName ?? 'Someone',
    );
  }

  /// Applies a snapshot from another phone.
  Future<TripImportResult> importSnapshot(
    TripSnapshot snapshot, {
    Currency fallbackCurrency = Currency.rs,
  }) async {
    final result = await const TripImporter().apply(
      snapshot: snapshot,
      // Merge into this phone's copy of the same trip when there is one. The
      // trip's own id is what links the two: two phones that exported the same
      // trip carry the same id, which is how a re-import lands in the trip it
      // came from instead of creating a second copy of it.
      existing: getJourneyById(snapshot.journey.id),
      fallbackCurrency: fallbackCurrency,
    );
    await loadJourneys();
    return result;
  }

  /// Persists only the shared-trip fields, leaving everything else alone.
  ///
  /// One place, because each of these is an optional key on a record that also
  /// carries a packing list and a date range, and a caller assembling that
  /// journey itself is how an unrelated field gets clobbered.
  Future<void> _saveSharedTripFields(
    Journey journey, {
    List<TripParticipant>? participants,
    String? localParticipantId,
    bool clearLocalParticipant = false,
    List<String>? settledTransfers,
    String? tripCode,
    List<String>? removedIds,
    bool? isSolo,
  }) async {
    await updateJourney(
      journey.copyWith(
        participants: participants,
        localParticipantId: localParticipantId,
        clearLocalParticipant: clearLocalParticipant,
        settledTransfers: settledTransfers,
        tripCode: tripCode,
        removedIds: removedIds,
        isSolo: isSolo,
      ),
    );
  }

  /// Notes on [journey] that [transactionId] was deleted here.
  ///
  /// Called by `TransactionProvider` when an expense on a shared trip is
  /// deleted. Without the tombstone, the next file a friend shares would put the
  /// expense back and the user would have no way to stop it — the app would be
  /// undoing a deletion on purpose, forever.
  ///
  /// Best-effort by design: a failed note is worth a swallowed error, because
  /// the deletion itself has already happened and reporting a failure here would
  /// suggest otherwise.
  Future<void> noteRemovedOnSharedTrip(
    String? journeyId,
    String transactionId,
  ) async {
    if (journeyId == null) return;
    final journey = getJourneyById(journeyId);
    if (journey == null || !journey.isShared) return;

    try {
      await updateJourney(journey.withRemoved(transactionId));
    } catch (_) {
      // See above.
    }
  }

  @override
  void dispose() {
    _reminderTimer?.cancel();
    super.dispose();
  }
}

/// A shared trip that still owes somebody money, for the Transactions card.
///
/// `remainingTransfers` holds the transfers that still need paying.
class TripCurrencySettlement {
  const TripCurrencySettlement({
    required this.settlement,
    required this.missingPayers,
  });

  final TripSettlement settlement;
  final List<Expense> missingPayers;
}

class TripOutstanding {
  const TripOutstanding({
    required this.journey,
    required this.settlement,
    required this.remainingTransfers,
    required this.localNetInPaise,
    required this.currency,
    required this.missingPayerCount,
  });

  final Journey journey;
  final TripSettlement settlement;

  /// Transfers not yet ticked. The full list stays on [settlement] for the
  /// screen that shows every row; this is what is actually outstanding.
  final List<Transfer> remainingTransfers;
  final Currency currency;
  final int missingPayerCount;

  /// The local user's position, in paise. Positive means they are owed it.
  final int localNetInPaise;

  double get localNet => localNetInPaise / 100;

  int get remainingCount => remainingTransfers.length;

  /// Only meaningful when [localNetInPaise] is non-zero — before the user says
  /// which participant they are, "you are owed" has no answer.
  bool get localIsOwed => localNetInPaise > 0;
  bool get localOwes => localNetInPaise < 0;
}
