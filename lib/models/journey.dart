import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import 'commute.dart';
import 'local_photo.dart';
import 'location.dart';
import 'transaction.dart' show Expense, Transaction;
import 'trip_participant.dart';
import 'trip_settlement.dart' show paise;

enum JourneyStatus { draft, upcoming, active, completed }

/// What the user is doing: a short hop or a proper trip.
///
/// Stored, never inferred. The two are the same record with different amounts
/// of ceremony — a journey is route, dates, notes and expenses; a trip also
/// carries packing, people, stops and photos — and only the user knows which
/// one they are planning. Guessing at read time would rename their journey
/// under them the moment they added a packed item.
enum JourneyKind { journey, trip }

extension JourneyKindX on JourneyKind {
  String get label {
    switch (this) {
      case JourneyKind.journey:
        return 'Journey';
      case JourneyKind.trip:
        return 'Trip';
    }
  }
}

/// Whether [start] and [end] look like a long trip rather than a short one.
///
/// A SUGGESTION, never a rule: two places on different calendar days, or
/// anything packed or anybody coming along, is what makes a plan read as a
/// trip. The caller offers the switch and the user decides; switching the
/// stored kind behind their back is how a "short journey" turns into a trip
/// the first time they tick a bag.
bool looksLikeLongTrip({
  DateTime? start,
  DateTime? end,
  int participants = 0,
  int items = 0,
}) {
  if (participants > 0 || items > 0) return true;
  if (start == null || end == null) return false;
  return start.year != end.year ||
      start.month != end.month ||
      start.day != end.day;
}

extension JourneyStatusX on JourneyStatus {
  String get label {
    switch (this) {
      case JourneyStatus.draft:
        return 'Draft';
      case JourneyStatus.upcoming:
        return 'Upcoming';
      case JourneyStatus.active:
        return 'Active';
      case JourneyStatus.completed:
        return 'Completed';
    }
  }
}

/// One place on the route, ordered along it.
///
/// The stop identifies the LEG **ending at [this]** — that is what
/// `Expense.journeyStopId` points at: the leg Kathmandu → Pokhara is identified
/// by the Pokhara stop's id. `order` is the position along the route and is
/// what the timeline draws, so provider mutations renumber it.
class JourneyStop {
  final String id;
  final String journeyId;
  final JourneyStopRole role;
  final String name;

  /// What happened at this stop, as the user typed it.
  final String notes;

  /// Description of the leg ENDING at this stop.
  final String legNote;
  final DateTime? arrivedAt;

  /// When the user logged this stop, which is not always when they reached it.
  ///
  /// A stop recorded after the fact keeps the moment it was written down, while
  /// [arrivedAt] is the moment it happened. Legacy rows never wrote this key,
  /// so [fromJson] falls back to [arrivedAt] rather than claiming the stop was
  /// logged at an unknown time.
  final DateTime? loggedAt;

  /// When the user said they started moving again. Null means they are still
  /// here (or the stop was never marked as reached).
  final DateTime? departedAt;

  /// Whether this arrival is a LIVE at-stop moment.
  ///
  /// `arrivedAt` alone cannot say it: a stop logged after the fact has an
  /// arrival time but the user is not standing there. This flag is written
  /// true by the paths that mean "I am here now" (the arrival watcher, the
  /// add-stop Yes path, a manual mark-arrived) and false for a historical
  /// time, a departure, or a cleared arrival. Legacy rows never wrote it, so
  /// [fromJson] reads an absent key as false — an old record never pops a
  /// live banner or pauses tracking.
  final bool atStop;

  /// The recorder may check for departure while this detected stop is active.
  final bool detectDeparture;

  /// Position along the route: 0 is the origin, the highest is the destination.
  final int order;
  final double? latitude;
  final double? longitude;

  /// Link to a saved place, when this stop IS one the user saved.
  final String? locationId;

  /// Whether an unpinned name can use an exact saved-place match.
  final bool matchSavedPlace;

  /// A corrected destination must not inherit stamps from legacy arrival rows.
  final bool ignoreLegacyArrival;

  /// A photo of this stop, for the route timeline and the future map.
  final LocalPhoto? photo;

  JourneyStop({
    String? id,
    this.journeyId = '',
    required this.role,
    required this.name,
    this.notes = '',
    this.legNote = '',
    this.arrivedAt,
    this.loggedAt,
    this.departedAt,
    this.atStop = false,
    this.detectDeparture = false,
    required this.order,
    this.latitude,
    this.longitude,
    this.locationId,
    this.matchSavedPlace = true,
    this.ignoreLegacyArrival = false,
    this.photo,
  }) : id = id ?? const Uuid().v4();

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'journeyId': journeyId,
      'role': role.name,
      'name': name,
      'notes': notes,
      'legNote': legNote,
      'arrivedAt': arrivedAt?.toIso8601String(),
      if (loggedAt != null) 'loggedAt': loggedAt!.toIso8601String(),
      if (departedAt != null) 'departedAt': departedAt!.toIso8601String(),
      if (atStop) 'atStop': true,
      if (detectDeparture) 'detectDeparture': true,
      'order': order,
      'latitude': latitude,
      'longitude': longitude,
      'locationId': locationId,
      if (!matchSavedPlace) 'matchSavedPlace': false,
      if (ignoreLegacyArrival) 'ignoreLegacyArrival': true,
      'photo': photo?.toJson(),
    };
  }

  factory JourneyStop.fromJson(Map<String, dynamic> json) {
    final arrivedAt = _localInstant(json['arrivedAt']);
    final loggedRaw = json['loggedAt'];
    final loggedAt = _localInstant(loggedRaw);
    return JourneyStop(
      id: json['id']?.toString(),
      journeyId: json['journeyId']?.toString() ?? '',
      // Unknown reads as waypoint rather than throwing on real user data.
      role: JourneyStopRole.values.firstWhere(
        (role) => role.name == json['role'],
        orElse: () => JourneyStopRole.waypoint,
      ),
      name: json['name']?.toString() ?? '',
      notes: json['notes']?.toString() ?? '',
      legNote: json['legNote']?.toString() ?? '',
      // ARRIVALS WERE CAPTURED IN UTC. The position stream stamps a UTC
      // instant, and old rows were saved as `...Z`. Parsing keeps the instant
      // and `toLocal()` gives the model one representation, so a stored UTC
      // arrival renders in the zone the user lives in without rewriting the
      // record on disk.
      arrivedAt: arrivedAt,
      // Old rows have no log key at all: the arrival is the best answer they
      // can give, and claiming a made-up "now" would rewrite history.
      loggedAt: loggedAt ?? arrivedAt,
      departedAt: _localInstant(json['departedAt']),
      // An absent key is false: an old record has no live-at-stop claim.
      atStop: json['atStop'] == true,
      detectDeparture: json['detectDeparture'] == true,
      order: (json['order'] as num?)?.toInt() ?? 0,
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
      locationId: json['locationId']?.toString(),
      matchSavedPlace: json['matchSavedPlace'] != false,
      ignoreLegacyArrival: json['ignoreLegacyArrival'] == true,
      photo: LocalPhoto.fromJsonOrNull(json['photo']),
    );
  }

  /// One stored instant as a local time, or null when it is absent/unreadable.
  static DateTime? _localInstant(Object? raw) {
    if (raw == null) return null;
    return DateTime.tryParse(raw.toString())?.toLocal();
  }

  /// True while the user is LIVE at this stop: a current arrival, not a
  /// historical log entry, and no departure recorded.
  ///
  /// [atStop] carries the "now" intent; the timestamps stay for display and
  /// legacy rows. A row with an arrival but no flag is history, not a pause.
  bool get isAtStop => atStop && arrivedAt != null && departedAt == null;

  /// How long the user stayed, clamped at zero for a corrected departure that
  /// was entered before the arrival.
  Duration? get dwellTime {
    final arrived = arrivedAt;
    final departed = departedAt;
    if (arrived == null || departed == null) return null;
    final dwell = departed.difference(arrived);
    return dwell.isNegative ? Duration.zero : dwell;
  }

  int? get dwellMinutes => dwellTime?.inMinutes;

  JourneyStop copyWith({
    String? name,
    String? notes,
    String? legNote,
    DateTime? arrivedAt,
    DateTime? loggedAt,
    DateTime? departedAt,
    bool? atStop,
    bool? detectDeparture,
    double? latitude,
    double? longitude,
    String? locationId,
    bool? matchSavedPlace,
    bool? ignoreLegacyArrival,
    int? order,
    LocalPhoto? photo,
    bool clearArrivedAt = false,
    bool clearLoggedAt = false,
    bool clearDepartedAt = false,
    bool clearCoordinates = false,
    bool clearLocationId = false,
    bool clearPhoto = false,
    bool clearAtStop = false,
  }) {
    return JourneyStop(
      id: id,
      journeyId: journeyId,
      role: role,
      name: name ?? this.name,
      notes: notes ?? this.notes,
      legNote: legNote ?? this.legNote,
      arrivedAt: clearArrivedAt ? null : (arrivedAt ?? this.arrivedAt),
      loggedAt: clearLoggedAt ? null : (loggedAt ?? this.loggedAt),
      departedAt: clearDepartedAt ? null : (departedAt ?? this.departedAt),
      atStop: clearAtStop ? false : (atStop ?? this.atStop),
      detectDeparture: detectDeparture ?? this.detectDeparture,
      order: order ?? this.order,
      latitude: clearCoordinates ? null : (latitude ?? this.latitude),
      longitude: clearCoordinates ? null : (longitude ?? this.longitude),
      locationId: clearLocationId ? null : (locationId ?? this.locationId),
      matchSavedPlace: matchSavedPlace ?? this.matchSavedPlace,
      ignoreLegacyArrival: ignoreLegacyArrival ?? this.ignoreLegacyArrival,
      photo: clearPhoto ? null : (photo ?? this.photo),
    );
  }

  JourneyStop withSavedPlace(Location place) => copyWith(
    latitude: place.latitude,
    longitude: place.longitude,
    locationId: place.id,
    matchSavedPlace: true,
  );
}

enum JourneyStopRole { origin, waypoint, destination }

/// A free-text note the user typed NOW, at a moment they chose.
///
/// Carried on [Journey.logNotes] and stored with the trip — the journey log
/// itself is DERIVED (see [buildJourneyLog]) and stores nothing. These are the
/// only handwritten rows in it.
class JourneyLogNote {
  final String id;
  final String journeyId;
  final String text;
  final DateTime createdAt;

  JourneyLogNote({
    String? id,
    this.journeyId = '',
    required this.text,
    required this.createdAt,
  }) : id = id ?? const Uuid().v4();

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'journeyId': journeyId,
      'text': text,
      'createdAt': createdAt.toIso8601String(),
    };
  }

  factory JourneyLogNote.fromJson(Map<String, dynamic> json) {
    return JourneyLogNote(
      id: json['id']?.toString(),
      journeyId: json['journeyId']?.toString() ?? '',
      text: json['text']?.toString() ?? '',
      createdAt: DateTime.tryParse(json['createdAt'] ?? '') ?? DateTime.now(),
    );
  }
}

class JourneyLegBucket {
  const JourneyLegBucket({
    required this.stopId,
    required this.label,
    required this.amountInPaise,
    required this.count,
  });

  /// The id of the stop this leg ENDS at, or `null` for the unassigned bucket.
  final String? stopId;
  final String label;

  /// Money on this leg, in paise — integers so the buckets can be summed
  /// without the rounding a double fold would drift into.
  final int amountInPaise;
  final int count;
}

/// The spending of one trip, partitioned by leg — the data behind the expense
/// form's leg picker.
///
/// Pure: builds from the journey's own stops and the live transactions given.
/// The unassigned bucket is ALWAYS last and ALWAYS present, because the user
/// must be able to see money they have not yet pinned to a leg — an invisible
/// remainder is what would make the buckets lie about summing to the total.
/// Expenses whose stop id resolves to no stop on this route (a stop that was
/// deleted since they were filed) fall into unassigned for the same reason.
///
/// The buckets follow [Journey.displayRoute]: money filed on an omitted
/// `Reached X` waypoint merges into the leg of the stop it folded into, so the
/// summary has no duplicate "Reached" leg beside the real one.
List<JourneyLegBucket> journeyLegBuckets(
  Journey journey,
  Iterable<Transaction> source,
) {
  final route = journey.displayRoute;
  final stops = route.stops;
  final stopIds = stops.map((s) => s.id).toSet();

  final money = <String, int>{};
  final rows = <String, int>{};
  var unassignedPaise = 0;
  var unassignedRows = 0;

  for (final transaction in source) {
    if (transaction.isDeleted) continue;
    if (transaction is! Expense) continue;
    if (transaction.journeyId != journey.id) continue;

    final amount = paise(transaction.amount);
    final stopId = route.resolve(transaction.journeyStopId);
    if (stopId == null || !stopIds.contains(stopId)) {
      unassignedPaise += amount;
      unassignedRows++;
    } else {
      money[stopId] = (money[stopId] ?? 0) + amount;
      rows[stopId] = (rows[stopId] ?? 0) + 1;
    }
  }

  final List<JourneyLegBucket> bucketList = [
    for (var i = 0; i < stops.length; i++)
      JourneyLegBucket(
        stopId: stops[i].id,
        label: journeyLegLabel(journey, stops[i].id),
        amountInPaise: money[stops[i].id] ?? 0,
        count: rows[stops[i].id] ?? 0,
      ),
    JourneyLegBucket(
      stopId: null,
      label: 'Unassigned',
      amountInPaise: unassignedPaise,
      count: unassignedRows,
    ),
  ];
  return bucketList;
}

enum JourneyLogKind { start, arrival, expense, note, completed }

/// One row of the journey log — derived from the trip's data, never stored.
class JourneyLogEntry {
  const JourneyLogEntry({
    required this.kind,
    required this.at,
    required this.title,
    this.detail = '',
    this.amount,
    this.expenseId,
    this.noteId,
    this.stopId,
  });

  final JourneyLogKind kind;

  /// The moment the entry happened, ascending order comes from this.
  final DateTime at;
  final String title;
  final String detail;

  /// The money on an expense row, so the log can state it without the row
  /// opening the transaction. Null on every other kind.
  final double? amount;

  /// Set on the expense rows, so the log can open the expense itself.
  final String? expenseId;

  /// Set on the note rows, so the log can delete exactly the note the user
  /// wrote — separate from [expenseId] because nothing else in the feed is
  /// deletable and borrowing that id would be a lie about what it points at.
  final String? noteId;

  /// Set on the arrival rows and on the trip start.
  final String? stopId;
}

/// The journey log, built from data — start, stop arrivals, expenses, manual
/// notes, completion.
///
/// Deriving is the point: stored log rows would go stale the moment an expense
/// changed its leg or a stop was renamed, and the user would read a trip
/// summary arguing with itself. Ascending by the moment each entry happened.
List<JourneyLogEntry> buildJourneyLog(
  Journey journey,
  Iterable<Transaction> source,
) {
  final entries = <JourneyLogEntry>[
    JourneyLogEntry(
      kind: JourneyLogKind.start,
      at: journey.startTime,
      title: 'Trip started',
      detail: '${journey.origin} to ${journey.destination}',
      stopId: journey.sortedStops.first.id,
    ),
    for (final stop in journey.displayRouteStops)
      if (stop.arrivedAt != null)
        JourneyLogEntry(
          kind: JourneyLogKind.arrival,
          at: stop.arrivedAt!,
          title: 'Arrived at ${stop.name}',
          detail: stop.notes.isEmpty ? '' : stop.notes,
          stopId: stop.id,
        ),
    for (final transaction in source)
      if (!transaction.isDeleted &&
          transaction is Expense &&
          transaction.journeyId == journey.id)
        JourneyLogEntry(
          kind: JourneyLogKind.expense,
          at: transaction.date,
          title: transaction.description,
          // An unassigned expense stays silent about a leg. The leg picker
          // still offers "Unassigned" as a choice, but a log row that says it
          // reads like an error rather than a state.
          detail: _assignedLegLabel(journey, transaction.journeyStopId),
          amount: transaction.amount,
          expenseId: transaction.id,
          stopId: transaction.journeyStopId,
        ),
    // The trip's own Notes field. It is not timestamped in the form, so the
    // last edit is the closest fact the record has; without this the words
    // typed under More options never reached the log at all.
    if (journey.notes.trim().isNotEmpty)
      JourneyLogEntry(
        kind: JourneyLogKind.note,
        at:
            journey.endTime != null &&
                journey.updatedAt.isAfter(journey.endTime!)
            ? journey.endTime!
            : journey.updatedAt,
        title: journey.notes.trim(),
      ),
    for (final note in journey.logNotes)
      JourneyLogEntry(
        kind: JourneyLogKind.note,
        at: note.createdAt,
        title: note.text,
        noteId: note.id,
      ),
    if (journey.completed && journey.endTime != null)
      JourneyLogEntry(
        kind: JourneyLogKind.completed,
        at: journey.endTime!,
        title: 'Trip completed',
        detail: journey.durationText,
      ),
  ];

  entries.sort((a, b) => a.at.compareTo(b.at));
  return entries;
}

/// The later of two optional instants — either one alone, null when both are.
///
/// Display folds facts from one record into another and the two can disagree;
/// the later stamp answers "when were you there last". Nothing here writes to
/// the store.
DateTime? _laterInstant(DateTime? a, DateTime? b) {
  if (a == null) return b;
  if (b == null) return a;
  return a.isAfter(b) ? a : b;
}

/// The place named by an auto-added `Reached X` waypoint, or null when [name]
/// is an ordinary stop name.
///
/// The prefix is the marker, not part of the place: it is matched
/// case-insensitively and with any run of whitespace after it, so hand-edited
/// `reached  Pokhara` still reads as the same duplicate.
String? reachedWaypointTarget(String name) {
  final match = RegExp(
    r'^reached\s+(.+)$',
    caseSensitive: false,
  ).firstMatch(name.trim());
  final target = match?.group(1)?.trim();
  return target == null || target.isEmpty ? null : target;
}

/// The route as it should be shown, together with the fold that produced it.
///
/// [foldedIds] maps every omitted `Reached X` waypoint id to the later stop it
/// was folded into. It exists so a summary that speaks about a stored stop id
/// (a leg label, a spending bucket) can resolve it to the stop the reader can
/// actually see, using the SAME decision the timeline drew — the two can never
/// disagree about whether a waypoint was folded.
class JourneyDisplayRoute {
  const JourneyDisplayRoute({required this.stops, required this.foldedIds});

  /// Stops in display order, with omitted waypoints folded away.
  final List<JourneyStop> stops;

  /// Omitted waypoint id -> the later stop id it folded into.
  final Map<String, String> foldedIds;

  /// The display stop id that stands for a stored [stopId], or null.
  ///
  /// A stored id that is neither on the display route nor folded maps to
  /// itself, so the caller can tell "not on this route" from "no id at all".
  String? resolve(String? stopId) =>
      stopId == null ? null : (foldedIds[stopId] ?? stopId);
}

/// The trip's name, or its route as a sentence when no name was set.
///
/// [Journey.title] defaults to the destination alone. A row that asks WHICH
/// TRIP, not just where it ended, must say both ends or two trips to the same
/// place read identically. Falls back to [Journey.title] when neither endpoint
/// is named, so an untitled draft still has words.
///
/// The arrow glyph is not used here: the route line owns it, prose says "to".
/// The stop side keeps [journeyLegLabel], which names the leg a row rode; this
/// names the whole trip.
String journeyRouteTitle(Journey journey) {
  if (journey.customTitle.isNotEmpty) return journey.customTitle;
  final origin = journey.origin.trim();
  final destination = journey.destination.trim();
  if (origin.isEmpty) return destination.isEmpty ? journey.title : destination;
  if (destination.isEmpty) return origin;
  return '$origin to $destination';
}

/// The trip's dates in the app's range style, shared by the Trips row and the
/// detail header so the two cannot drift.
///
/// Same day: `Nov 30, 5:55 AM to 6:00 AM`.
/// Across days: `12 Dec, 6:00 AM to 16 Dec, 8:00 PM`, with the year on both
/// ends when the range crosses a year boundary.
/// No end, or an end equal to the start: just `Nov 30, 6:09 AM` — a second
/// clock reading that matches the first says nothing, and "0m" is the
/// duration's answer, not the range's.
///
/// The end is the actual end when there is one, otherwise the plan. Local time
/// is already on the model; formatting it here keeps the caller from choosing
/// a different clock.
String journeyRangeLabel(Journey journey) {
  final start = journey.startTime;
  final end = journey.endTime ?? journey.plannedEndTime;
  final startLabel = DateFormat('MMM d, h:mm a').format(start);
  if (end == null || end == start) return startLabel;

  final sameDay =
      start.year == end.year &&
      start.month == end.month &&
      start.day == end.day;
  if (sameDay) {
    return '$startLabel to ${DateFormat('h:mm a').format(end)}';
  }
  // A cross-day range states the day AND the clock on both ends: without a
  // time, "12 Dec to 16 Dec" cannot say whether the trip ended in the morning
  // or the evening. The year is only information when the two ends disagree
  // about it.
  final format = start.year == end.year
      ? 'd MMM, h:mm a'
      : 'd MMM yyyy, h:mm a';
  return '${DateFormat(format).format(start)} to '
      '${DateFormat(format).format(end)}';
}

/// "Bukavu to Goma" for the leg ending at [stopId], the stop's own name for
/// the origin's leg, and "Unassigned" for null or a stop that is not on this
/// route — never silence: an expense must be answerable about where it
/// happened even after the stop it named was deleted.
///
/// The label is built from [Journey.displayRoute], so a stored id on an
/// omitted `Reached X` waypoint reads the leg of the stop it folded into —
/// "Home to Riverside", never "Home to Reached Riverside".
///
/// The arrow glyph belongs to the route line, not to prose: in a sentence the
/// leg reads as words ("Kathmandu to Pokhara").
///
/// Shared by the total log, the expense form's leg picker and the expense
/// detail row, so no screen can spell the same leg two different ways.
/// The leg label for a log row, or the empty string when nothing is assigned.
///
/// [journeyLegLabel] answers "Unassigned" for null so picks in the expense
/// form can name the choice; a log row is not a picker, and printing the word
/// there reads as a warning about a perfectly ordinary expense.
String _assignedLegLabel(Journey journey, String? stopId) {
  if (stopId == null) return '';
  final label = journeyLegLabel(journey, stopId);
  return label == 'Unassigned' ? '' : label;
}

String journeyLegLabel(Journey journey, String? stopId) {
  final route = journey.displayRoute;
  final id = route.resolve(stopId);
  if (id == null) return 'Unassigned';
  final stops = route.stops;
  for (var i = 0; i < stops.length; i++) {
    if (stops[i].id != id) continue;
    return i == 0 ? stops[i].name : '${stops[i - 1].name} to ${stops[i].name}';
  }
  return 'Unassigned';
}

class Journey {
  final String id;
  final String customTitle;

  /// The route, origin first — but read [sortedStops] for display order.
  ///
  /// ONE SOURCE OF TRUTH for origin and destination: the [JourneyStopRole.origin]
  /// and [JourneyStopRole.destination] entries. The `origin`/`destination`
  /// strings below are DERIVED from these, kept for every screen and reader
  /// that speaks in the two legacy fields. Nothing may set the strings and the
  /// stops independently.
  final List<JourneyStop> stops;

  /// Handwritten rows for the journey log. Derived log entries are built at
  /// read time and store nothing — see [buildJourneyLog].
  final List<JourneyLogNote> logNotes;

  final String notes;
  final List<String> items;

  /// The photo that stands for this whole trip.
  ///
  /// Null is a legitimate, common state: the card and the detail header fall
  /// back to a gradient and a route icon. A cover is never required to make a
  /// trip feel finished.
  final LocalPhoto? coverPhoto;

  final DateTime startTime;

  /// The end the user planned, for an upcoming or running trip.
  ///
  /// Distinct from [endTime], which is the ACTUAL end recorded when the trip
  /// is completed. A plan is a statement about the future and an actual end is
  /// a fact about the past; folding them into one field made a trip that
  /// overran indistinguishable from one still to come.
  final DateTime? plannedEndTime;

  /// The actual end, set when the trip was completed. Null while it is not.
  final DateTime? endTime;
  final bool completed;

  /// What kind of outing this is. Stored, so a trip does not become a journey
  /// because the user happened to add nothing this time.
  final JourneyKind kind;
  final CommuteJourney? commute;

  /// True while this record is a plan the user has not started.
  ///
  /// A draft is not a journey yet: it is excluded from the active trip, the
  /// counts, reminders, settlement and the expense picker, and it owns no
  /// packing checklist. It exists so a form the user closed without pressing
  /// Start is not thrown away — the bug report this stream answers.
  final bool isDraft;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Who is sharing this trip's costs.
  ///
  /// Empty by default, which is what every journey created before this feature
  /// reads back as — a trip is not shared because a field exists, it is shared
  /// because the user added people to it.
  final List<TripParticipant> participants;

  /// Which participant is "me" on this trip.
  ///
  /// Required before the app can say what *you* owe, which is the one number an
  /// importing user wants. Null means the user has not answered yet — not
  /// "you owe nothing", which would be the confidently wrong answer.
  final String? localParticipantId;

  /// Transfers the user has ticked as paid, as keys not rows.
  ///
  /// The settlement is recomputed from the expenses every time it is shown, so
  /// this has to be recognisable across recomputes. See [Transfer.key]:
  /// "fromId>toId:amountInPaise", which two devices that imported the same
  /// snapshot both compute identically.
  final List<String> settledTransfers;

  /// The user said this trip is theirs alone, at the moment they made it.
  ///
  /// NOT the same as having no participants. A journey with an empty roster is
  /// a shared trip nobody has joined yet, and the app says "Solo so far" and
  /// offers the field to add people. This flag takes the OTHER branch of that
  /// same "Shared" block on the trip screen — it is not a switch that hides the
  /// block. What that branch draws is a header with "Solo" beside it, one line
  /// saying there is nothing to split and nobody to add, and a single control,
  /// "This trip is shared after all", which clears the flag.
  ///
  /// How the flag comes OFF in this app: that control, and nothing else you
  /// can reach. `addParticipant` clears it too, but its only call site is the
  /// add field, and that field is drawn only in the non-solo branch above — so
  /// a solo trip offers no way to add anybody, which leaves the one control as
  /// the only route out.
  ///
  /// How it comes back ON: nothing, at present. The only `setSolo` call site
  /// in the app passes `solo: false`, so a trip that starts shared cannot be
  /// marked solo again — a control for doing so is missing, not hidden. What
  /// CAN still set it is the start-trip form, which writes the flag once when
  /// the trip is created.
  final bool isSolo;

  /// A short code friends can read aloud to confirm they are on the same trip.
  ///
  /// It identifies the trip and does NOTHING else: no sync, no room, no live
  /// state. It exists so two people can confirm they are looking at the same
  /// trip rather than two trips that happen to share a name. Never word it as
  /// though joining it connects them.
  final String? tripCode;

  /// Whether the user asked to be reminded before this trip starts.
  ///
  /// Off by default, including for every record written before the field
  /// existed: an alarm nobody switched on is not a helpful default.
  final bool startReminderEnabled;

  /// How many minutes before [startTime] the reminder should fire.
  ///
  /// Null when the user has not chosen a lead. Only meaningful while
  /// [startReminderEnabled] is true; the UI supplies 10 minutes the moment the
  /// switch is turned on.
  final int? startReminderLeadMinutes;

  /// Ids the user has deliberately deleted from this trip.
  ///
  /// This is what makes "import only ever adds" safe. Without a record of the
  /// deletion, an older snapshot still listing that expense would put it back —
  /// and the user would watch an expense they deleted on purpose reappear every
  /// time a friend re-shared, with no way to stop it. A tombstone is the cost of
  /// add-only merging: the app refuses to forget, so it also refuses to undo.
  ///
  /// Ids are UUIDs minted by this app and unique across every record type, so
  /// one list covers deleted expenses and deleted participants alike.
  ///
  /// Capped at [_maxRemovedIds]. It only ever grows, and a trip shared between
  /// friends can accumulate deletions over years; without a cap the journey
  /// record grows without bound and every read pays for it. Dropping the OLDEST
  /// is the right end to drop: the newest deletion is the one most likely to
  /// still have a file in flight that would otherwise resurrect it, and an old
  /// one whose file has long since been re-shared is not coming back.
  final List<String> removedIds;

  /// How many tombstones one trip keeps.
  ///
  /// Generous enough that nobody will ever hit it in practice — 200 deleted rows
  /// on a single trip — while keeping the stored record a bounded size.
  static const int _maxRemovedIds = 200;

  /// Creates a journey.
  ///
  /// [origin] and [destination] are the LEGACY two-string shape, kept so every
  /// existing caller and 1.2.0-shaped JSON keeps working: they become the
  /// names of the endpoint [stops] (defaults "Start" / "Destination" when a
  /// string is empty). A trip created without stops never has zero:
  /// endpoints are seeded, because a route with no endpoints cannot show a
  /// timeline, a leg picker or a per-leg total.
  factory Journey({
    String? id,
    String customTitle = '',
    String? destination,
    String? origin,
    String? notes = '',
    List<String>? items,
    List<JourneyStop>? stops,
    List<JourneyLogNote>? logNotes,
    LocalPhoto? coverPhoto,
    DateTime? startTime,
    DateTime? plannedEndTime,
    DateTime? endTime,
    bool completed = false,
    bool isDraft = false,
    JourneyKind kind = JourneyKind.journey,
    CommuteJourney? commute,
    DateTime? createdAt,
    DateTime? updatedAt,
    List<TripParticipant>? participants,
    String? localParticipantId,
    List<String>? settledTransfers,
    bool isSolo = false,
    String? tripCode,
    bool startReminderEnabled = false,
    int? startReminderLeadMinutes,
    List<String>? removedIds,
  }) {
    final seededId = id ?? const Uuid().v4();
    final created = createdAt ?? DateTime.now();
    final originName = (origin ?? '').trim();
    final destinationName = (destination ?? '').trim();
    final seededStops = (stops == null || stops.isEmpty)
        ? [
            JourneyStop(
              journeyId: seededId,
              role: JourneyStopRole.origin,
              name: originName.isEmpty ? 'Start' : originName,
              order: 0,
            ),
            JourneyStop(
              journeyId: seededId,
              role: JourneyStopRole.destination,
              name: destinationName.isEmpty ? 'Destination' : destinationName,
              order: 1,
            ),
          ]
        : List.of(stops);

    return Journey._(
      id: seededId,
      customTitle: customTitle.trim(),
      stops: seededStops,
      logNotes: logNotes ?? const [],
      notes: notes ?? '',
      items: items ?? const [],
      coverPhoto: coverPhoto,
      participants: participants ?? const [],
      settledTransfers: settledTransfers ?? const [],
      removedIds: removedIds ?? const [],
      startTime: startTime ?? (isDraft ? created : DateTime.now()),
      plannedEndTime: plannedEndTime,
      endTime: endTime,
      completed: completed,
      isDraft: isDraft,
      kind: kind,
      commute: commute,
      localParticipantId: localParticipantId,
      isSolo: isSolo,
      tripCode: tripCode,
      startReminderEnabled: startReminderEnabled,
      startReminderLeadMinutes: startReminderLeadMinutes,
      createdAt: created,
      updatedAt: updatedAt ?? DateTime.now(),
    );
  }

  Journey._({
    required this.id,
    required this.customTitle,
    required this.stops,
    required this.logNotes,
    required this.notes,
    required this.items,
    required this.coverPhoto,
    required this.participants,
    required this.settledTransfers,
    required this.removedIds,
    required this.startTime,
    required this.plannedEndTime,
    required this.endTime,
    required this.completed,
    required this.isDraft,
    required this.kind,
    required this.commute,
    required this.localParticipantId,
    required this.isSolo,
    required this.tripCode,
    required this.startReminderEnabled,
    required this.startReminderLeadMinutes,
    required this.createdAt,
    required this.updatedAt,
  });

  /// Whether this trip is shared between people.
  ///
  /// Two or more participants, not one. A one-person trip has nobody to owe and
  /// to be owed by, so every shared-trip affordance stays out of the way.
  bool get isShared => participants.length >= 2;

  /// Stops in route order.
  ///
  /// [stops] is the contract field; this is the DISPLAY order, so a caller
  /// drawing the timeline never re-sorts it and two screens can never disagree.
  List<JourneyStop> get sortedStops {
    final list = [...stops]
      ..sort((a, b) {
        final role = a.role.index.compareTo(b.role.index);
        return role == 0 ? a.order.compareTo(b.order) : role;
      });
    return list;
  }

  /// Insert between the endpoints even if an action uses the destination as its anchor.
  static int waypointInsertionIndex(List<JourneyStop> route, String? afterId) {
    final destination = route.indexWhere(
      (stop) => stop.role == JourneyStopRole.destination,
    );
    final limit = destination == -1 ? route.length : destination;
    final after = route.indexWhere((stop) => stop.id == afterId);
    return after == -1 || after >= limit ? limit : after + 1;
  }

  JourneyStop? get arrivedDestination => displayRouteStops
      .where(
        (stop) =>
            stop.role == JourneyStopRole.destination && stop.arrivedAt != null,
      )
      .firstOrNull;

  /// The last waypoint reached by time, including detours after the destination.
  JourneyStop? get latestArrivedWaypoint {
    JourneyStop? latest;
    for (final stop in displayRouteStops) {
      final arrival = stop.arrivedAt;
      if (stop.role != JourneyStopRole.waypoint || arrival == null) continue;
      if (latest == null || !arrival.isBefore(latest.arrivedAt!)) latest = stop;
    }
    return latest;
  }

  JourneyStop? get currentWaypoint {
    if (status != JourneyStatus.active) return null;
    final waypoint = latestArrivedWaypoint;
    if (waypoint == null || !waypoint.isAtStop) return null;
    final destinationArrival = arrivedDestination?.arrivedAt;
    return destinationArrival == null ||
            waypoint.arrivedAt!.isAfter(destinationArrival)
        ? waypoint
        : null;
  }

  JourneyStop? get forgottenEndDestination {
    final destination = arrivedDestination;
    final arrival = destination?.arrivedAt;
    if (arrival == null) return null;
    final hasNewerStop = stops.any(
      (stop) =>
          stop.role == JourneyStopRole.waypoint &&
          (stop.arrivedAt?.isAfter(arrival) == true ||
              stop.departedAt?.isAfter(arrival) == true),
    );
    return hasNewerStop ? null : destination;
  }

  JourneyStop? get firstRecordedStop {
    JourneyStop? first;
    for (final stop in sortedStops) {
      if (stop.role == JourneyStopRole.origin) continue;
      final at = stop.arrivedAt ?? stop.departedAt;
      if (at == null) continue;
      final earliest = first?.arrivedAt ?? first?.departedAt;
      if (earliest == null || at.isBefore(earliest)) first = stop;
    }
    return first;
  }

  /// Display stops with auto-added arrival duplicates folded away.
  ///
  /// ARRIVAL WATCHER LEGACY: older builds could auto-add a waypoint literally
  /// named `Reached X` when a saved place was reached, and X was already the
  /// next stop (usually the destination). The trip then printed the same place
  /// twice — once as a made-up waypoint and once as the real stop. The record
  /// itself is not rewritten; only its DISPLAY is, here, so every screen that
  /// lists the route agrees without a migration.
  ///
  /// A `Reached X` stop is omitted when some LATER stop on the route is named
  /// X (case-insensitively). Its arrival is handed to that stop, and where the
  /// two disagree the LATER stamp is shown — a destination stamped 11:49 AM
  /// with a `Reached X` waypoint at 8:57 PM reads 8:57 PM. That is what fills
  /// the matched node. With no match the waypoint is kept exactly as stored.
  ///
  /// THE REAL DATA HAS NO WAYPOINT STAMP AT ALL: the auto waypoint answered
  /// "did you reach X?" yes, and never recorded when. On a COMPLETED trip the
  /// journey's own end time is when that place was reached, so the folded
  /// arrival falls back to it — the destination node reads "Arrived 8:57 PM"
  /// instead of staying blank while the trip says it finished. A RUNNING trip
  /// has no such fact and gets no invented time.
  List<JourneyStop> get displayRouteStops => displayRoute.stops;

  /// The display route AND the fold that produced it.
  ///
  /// ONE shared decision for the timeline, the leg labels and the spending
  /// buckets: [JourneyDisplayRoute.foldedIds] is exactly the set of waypoints
  /// [displayRouteStops] omitted, mapped to where their arrival went. Nothing
  /// here writes to the store.
  JourneyDisplayRoute get displayRoute {
    final route = sortedStops;
    final absorbed = <String, DateTime>{};
    final foldedIds = <String, String>{};

    for (var i = 0; i < route.length; i++) {
      final target = reachedWaypointTarget(route[i].name);
      if (target == null) continue;
      final key = target.toLowerCase();
      JourneyStop? match;
      for (var j = i + 1; j < route.length; j++) {
        if (route[j].name.trim().toLowerCase() == key) {
          match = route[j];
          break;
        }
      }
      if (match == null) continue;
      if (match.ignoreLegacyArrival) continue;

      foldedIds[route[i].id] = match.id;
      final at =
          route[i].arrivedAt ?? (completed && endTime != null ? endTime : null);
      if (at == null) continue;
      final held = absorbed[match.id];
      if (held == null || at.isAfter(held)) absorbed[match.id] = at;
    }

    final shown = <JourneyStop>[];
    for (final stop in route) {
      if (foldedIds.containsKey(stop.id)) continue;
      // THE STOP'S OWN ARRIVAL IS NOT THE LAST WORD: a `Reached X` waypoint
      // folded into it may have been stamped later (the screenshot case: the
      // destination had an 11:49 AM arrival, the waypoint that folds into it
      // 8:57 PM). The later one is when the reader was actually there.
      final at = _laterInstant(stop.arrivedAt, absorbed[stop.id]);
      shown.add(
        at == null || at == stop.arrivedAt
            ? stop
            : stop.copyWith(arrivedAt: at),
      );
    }
    return JourneyDisplayRoute(stops: shown, foldedIds: foldedIds);
  }

  /// The trip's starting point — read FROM the endpoint stop.
  ///
  /// Derived, not stored: renaming the stop changes this the same instant, and
  /// `toJson` writes it to the legacy key for 1.2.0 readers.
  String get origin {
    for (final stop in sortedStops) {
      if (stop.role == JourneyStopRole.origin) return stop.name;
    }
    // Defensive zero: the invariant seed guarantees the stop exists, and an
    // empty string keeps every caller readable instead of throwing on data
    // that lost its origin stop some other way.
    return '';
  }

  /// The trip's destination — read FROM the endpoint stop, like [origin].
  String get destination {
    for (final stop in sortedStops) {
      if (stop.role == JourneyStopRole.destination) return stop.name;
    }
    return '';
  }

  /// The stop the user most recently got to at or before [at].
  ///
  /// THE leg suggestion for an expense filed at [at]: the stop whose arrival
  /// window contains the time. No arrivals yet — or an expense from before the
  /// first one — means null, NOT the first stop: pretending the user is
  /// somewhere they have not yet reported being is a confident wrong answer.
  JourneyStop? suggestedStopFor(DateTime at) {
    JourneyStop? best;
    for (final stop in sortedStops) {
      final arrived = stop.arrivedAt;
      if (arrived == null) continue;
      if (arrived.isAfter(at)) continue;
      if (best == null || !arrived.isBefore(best.arrivedAt!)) best = stop;
    }
    return best;
  }

  /// The next stop on the route the user has not reached yet.
  ///
  /// The origin is skipped: a running trip has not "reached" the place it
  /// started from, and "Next: Kathmandu" on the way to Pokhara reads as a
  /// wrong turn. Null means every stop on the route has an arrival.
  JourneyStop? get nextStop {
    for (final stop in sortedStops) {
      if (stop.role == JourneyStopRole.origin) continue;
      if (stop.arrivedAt == null) return stop;
    }
    return null;
  }

  /// The user themselves, or null when they have not said which one they are.
  TripParticipant? get localParticipant {
    final id = localParticipantId;
    if (id == null) return null;
    for (final participant in participants) {
      if (participant.id == id) return participant;
    }
    return null;
  }

  /// Whether the local participant is known. Distinct from "owes nothing".
  bool get hasLocalParticipant => localParticipant != null;

  /// [participantId] resolved to a name, falling back to the id itself.
  ///
  /// An id that resolves to nobody is a real state — an expense imported from a
  /// file whose participant list has not been merged yet — and the fallback keeps
  /// the screen readable instead of printing an empty row.
  String participantName(String? participantId) {
    if (participantId == null || participantId.isEmpty) return 'Unassigned';
    for (final participant in participants) {
      if (participant.id == participantId) return participant.name;
    }
    return participantId;
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      if (customTitle.isNotEmpty) 'customTitle': customTitle,
      // The two legacy strings stay IN the file, read from the endpoint stops,
      // so a 1.2.0 reader of this record still sees the trip it knows.
      'destination': destination,
      'origin': origin,
      'notes': notes,
      'items': items,
      'coverPhoto': coverPhoto?.toJson(),
      'startTime': startTime.toIso8601String(),
      'plannedEndTime': plannedEndTime?.toIso8601String(),
      'endTime': endTime?.toIso8601String(),
      'completed': completed ? 1 : 0,
      'isDraft': isDraft ? 1 : 0,
      'kind': kind.name,
      if (commute != null) 'commute': commute!.toJson(),
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      // Optional keys. Every one of these reads back as its default on a
      // record written before the field existed, which is what makes adding
      // them safe for existing data.
      'participants': participantsToJson(participants),
      'localParticipantId': localParticipantId,
      'settledTransfers': settledTransfers,
      'isSolo': isSolo,
      'tripCode': tripCode,
      'startReminderEnabled': startReminderEnabled,
      'startReminderLeadMinutes': startReminderLeadMinutes,
      'removedIds': removedIds,
      'stops': [for (final stop in stops) stop.toJson()],
      'logNotes': [for (final note in logNotes) note.toJson()],
    };
  }

  factory Journey.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    final parsedItems = rawItems is List
        ? rawItems.map((item) => item.toString()).toList()
        : <String>[];

    // Prefer stored stops; fall back to the legacy strings, which the
    // constructor turns into fresh endpoint stops.
    final rawStops = json['stops'];
    final parsedStops = rawStops is List
        ? [
            for (final stop in rawStops)
              if (stop is Map)
                JourneyStop.fromJson(Map<String, dynamic>.from(stop)),
          ]
        : const <JourneyStop>[];

    final rawNotes = json['logNotes'];
    final parsedNotes = rawNotes is List
        ? [
            for (final note in rawNotes)
              if (note is Map)
                JourneyLogNote.fromJson(Map<String, dynamic>.from(note)),
          ]
        : const <JourneyLogNote>[];

    return Journey(
      id: json['id'],
      customTitle: json['customTitle']?.toString() ?? '',
      destination: json['destination'] ?? '',
      origin: json['origin'] ?? '',
      notes: json['notes'] ?? '',
      items: parsedItems,
      coverPhoto: LocalPhoto.fromJsonOrNull(json['coverPhoto']),
      // Pass through ONLY when stops actually exist, so a legacy record takes
      // the constructor's seeding path with the legacy names.
      stops: parsedStops.isEmpty ? null : parsedStops,
      logNotes: parsedNotes.isEmpty ? null : parsedNotes,
      startTime: DateTime.parse(
        json['startTime'] ?? DateTime.now().toIso8601String(),
      ),
      plannedEndTime: json['plannedEndTime'] == null
          ? null
          : DateTime.tryParse(json['plannedEndTime']),
      endTime: json['endTime'] == null
          ? null
          : DateTime.tryParse(json['endTime']),
      completed: json['completed'] == 1 || json['completed'] == true,
      // Absent means false: every trip written before drafts existed was a
      // real trip, and treating it as a draft would hide it everywhere.
      isDraft: json['isDraft'] == 1 || json['isDraft'] == true,
      // Absent means TRIP, deliberately the opposite of the constructor's
      // default: a record written before this field existed already carries
      // participants, packing and settlement, so calling it a short journey
      // would hide features it has. Only records written AFTER this field
      // exist say `journey` themselves.
      kind: JourneyKind.values.firstWhere(
        (kind) => kind.name == json['kind'],
        orElse: () => JourneyKind.trip,
      ),
      // Absent means false: a trip written before this flag existed was never
      // declared solo, and treating "unknown" as "solo" would hide the shared
      // section on every existing trip.
      isSolo: json['isSolo'] == true,
      commute: CommuteJourney.fromJson(json['commute']),
      createdAt: DateTime.parse(
        json['createdAt'] ?? DateTime.now().toIso8601String(),
      ),
      updatedAt: DateTime.parse(
        json['updatedAt'] ?? DateTime.now().toIso8601String(),
      ),
      participants: participantsFromJson(json['participants']),
      localParticipantId: json['localParticipantId']?.toString(),
      settledTransfers: _stringList(json['settledTransfers']),
      tripCode: json['tripCode']?.toString(),
      // Absent means OFF: a trip written before this field existed never asked
      // for an alarm, and inventing one would buzz the user about a reminder
      // they never set.
      startReminderEnabled:
          json['startReminderEnabled'] == 1 ||
          json['startReminderEnabled'] == true,
      startReminderLeadMinutes: (json['startReminderLeadMinutes'] as num?)
          ?.toInt(),
      removedIds: _stringList(json['removedIds']),
    );
  }

  Journey copyWith({
    String? customTitle,
    String? destination,
    String? origin,
    String? notes,
    List<String>? items,
    List<JourneyStop>? stops,
    List<JourneyLogNote>? logNotes,
    LocalPhoto? coverPhoto,
    DateTime? startTime,
    DateTime? plannedEndTime,
    DateTime? endTime,
    bool? completed,
    bool? isDraft,
    JourneyKind? kind,
    bool clearCommute = false,
    CommuteJourney? commute,
    List<TripParticipant>? participants,
    String? localParticipantId,
    List<String>? settledTransfers,
    bool? isSolo,
    String? tripCode,
    bool? startReminderEnabled,
    int? startReminderLeadMinutes,
    List<String>? removedIds,
    bool clearLocalParticipant = false,
    bool clearTripCode = false,
    bool clearCoverPhoto = false,
    bool clearPlannedEnd = false,
    bool clearStartReminderLead = false,
  }) {
    // The two strings edit their endpoint stops — the stops are the ONLY
    // source of truth, so a copyWith that wrote a string would create a trip
    // disagreeing with its own timeline.
    var nextStops = stops ?? this.stops;
    if (origin != null) {
      nextStops = _renameEndpointStop(
        nextStops,
        JourneyStopRole.origin,
        origin,
      );
    }
    if (destination != null) {
      nextStops = _renameEndpointStop(
        nextStops,
        JourneyStopRole.destination,
        destination,
      );
    }

    return Journey(
      id: id,
      customTitle: customTitle ?? this.customTitle,
      notes: notes ?? this.notes,
      items: items ?? this.items,
      coverPhoto: clearCoverPhoto ? null : (coverPhoto ?? this.coverPhoto),
      stops: nextStops,
      logNotes: logNotes ?? this.logNotes,
      startTime: startTime ?? this.startTime,
      // A start conversion can REFUSE the planned end it carried (it may now
      // be before the start), and `null` cannot mean both "unchanged" and
      // "cleared".
      plannedEndTime: clearPlannedEnd
          ? null
          : (plannedEndTime ?? this.plannedEndTime),
      endTime: endTime ?? this.endTime,
      completed: completed ?? this.completed,
      isDraft: isDraft ?? this.isDraft,
      kind: kind ?? this.kind,
      commute: clearCommute ? null : commute ?? this.commute,
      createdAt: createdAt,
      updatedAt: DateTime.now(),
      participants: participants ?? this.participants,
      localParticipantId: clearLocalParticipant
          ? null
          : (localParticipantId ?? this.localParticipantId),
      settledTransfers: settledTransfers ?? this.settledTransfers,
      isSolo: isSolo ?? this.isSolo,
      tripCode: clearTripCode ? null : (tripCode ?? this.tripCode),
      startReminderEnabled: startReminderEnabled ?? this.startReminderEnabled,
      // Null cannot mean both "unchanged" and "cleared", so turning the
      // reminder off passes [clearStartReminderLead].
      startReminderLeadMinutes: clearStartReminderLead
          ? null
          : (startReminderLeadMinutes ?? this.startReminderLeadMinutes),
      removedIds: removedIds ?? this.removedIds,
    );
  }

  /// Renames the stop of [role] in [stops], without touching anything else.
  ///
  /// `copyWith(origin:)` is a rename, never a reseeding: the stop keeps its id
  /// (where expenses point), its arrival and its notes, and only the name
  /// moves.
  static List<JourneyStop> _renameEndpointStop(
    List<JourneyStop> stops,
    JourneyStopRole role,
    String name,
  ) {
    final index = stops.indexWhere((stop) => stop.role == role);
    if (index == -1) return stops;
    final next = [...stops];
    next[index] = next[index].copyWith(name: name);
    return next;
  }

  /// Whether the user deleted this record from this trip.
  ///
  /// Checked by the importer before adding anything: a file that still lists a
  /// deleted record must not put it back.
  bool isRemoved(String recordId) => removedIds.contains(recordId);

  /// This trip with [recordId] tombstoned, oldest tombstones dropped past
  /// [_maxRemovedIds].
  ///
  /// The one way to add a tombstone, so the cap cannot be forgotten at a call
  /// site. Existing records are left alone: an already-over-cap list loads and
  /// stays as it is until the next deletion, when it is pruned. Losing a
  /// tombstone on READ is how a deleted expense reappears, so reading is
  /// deliberately lossless.
  Journey withRemoved(String recordId) {
    if (recordId.isEmpty || removedIds.contains(recordId)) return this;

    final next = [...removedIds, recordId];
    final overflow = next.length - _maxRemovedIds;
    final trimmed = overflow > 0 ? next.sublist(overflow, next.length) : next;
    return copyWith(removedIds: trimmed);
  }

  /// Derived status: completed once it has an actual end; upcoming if it
  /// starts in the future; otherwise the journey is currently active.
  ///
  /// A [plannedEndTime] that has passed deliberately does NOT complete a trip:
  /// the user ends a journey, and a trip that overran its plan is still the
  /// running trip. Treating the plan as the end would also silence the "Heading
  /// home?" reminder for exactly the user who is still out there.
  JourneyStatus get status {
    // FIRST, before anything else: a draft is not a journey in any state. It
    // may carry a start (so the form can show it) without that start meaning
    // the trip has begun.
    if (isDraft) return JourneyStatus.draft;
    if (completed || endTime != null) return JourneyStatus.completed;
    if (startTime.isAfter(DateTime.now())) return JourneyStatus.upcoming;
    return JourneyStatus.active;
  }

  /// Whether [at] falls inside the journey's dates: start to actual end on a
  /// completed trip, start to planned end on a planned one, start onward when
  /// there is no end at all.
  bool containsDate(DateTime at) {
    if (at.isBefore(startTime)) return false;
    final end = endTime ?? plannedEndTime;
    if (end != null && at.isAfter(end)) return false;
    return true;
  }

  /// The last calendar day this trip is shown against.
  ///
  /// Completed: the actual end, because a finished trip covers what it
  /// actually did. Upcoming: the planned end, because the plan is the only
  /// span that exists. Running: the plan while it is still ahead, otherwise
  /// today — a trip that overran its plan is still running, and showing its
  /// markers stop on the planned day would hide the user who is still out
  /// there. An active trip with no plan at all is open-ended and therefore
  /// covers from its start through today.
  ///
  /// Dates are compared as calendar days in the user's local zone. The
  /// returned instant is a date-only [DateTime.utc] value built from the
  /// LOCAL year/month/day, so a DST change cannot turn a two-day trip into a
  /// one-day or three-day span. Callers format their own local values.
  DateTime? displayEndDate({DateTime? today}) {
    final now = today ?? DateTime.now();
    final todayDate = _dateOnlyUtc(now);
    final startDate = _dateOnlyUtc(startTime);
    final actual = endTime;
    if (actual != null) {
      final actualDate = _dateOnlyUtc(actual);
      return actualDate.isBefore(startDate) ? startDate : actualDate;
    }
    final planned = plannedEndTime;
    if (completed) {
      // A completed record with no actual end (old or hand-edited data) still
      // covers its start day rather than vanishing from every list.
      return planned == null ? startDate : _dateOnlyUtc(planned);
    }
    if (isDraft) {
      return planned == null ? startDate : _dateOnlyUtc(planned);
    }
    if (startDate.isAfter(todayDate)) {
      // Upcoming. With no planned end there is no span yet, so only the start
      // day is a fact.
      return planned == null ? startDate : _dateOnlyUtc(planned);
    }
    // Running now. The plan while it is still ahead; today once it has passed
    // (or from the start when no plan was given at all).
    if (planned == null) return todayDate;
    final plannedDate = _dateOnlyUtc(planned);
    return plannedDate.isBefore(todayDate) ? todayDate : plannedDate;
  }

  /// Whether the local calendar day [day] falls inside this trip.
  ///
  /// This is the ONE range rule shared by the calendar, the day sheet and the
  /// provider's [JourneyProvider.journeysOn]: start day through [displayEndDate]
  /// inclusive. A same-day trip therefore covers exactly one day. [today] is
  /// injectable so tests do not depend on the wall clock; production callers
  /// omit it.
  bool coversDay(DateTime day, {DateTime? today}) {
    if (isDraft) return false;
    final date = _dateOnlyUtc(day);
    final start = _dateOnlyUtc(startTime);
    final end = displayEndDate(today: today) ?? start;
    return !date.isBefore(start) && !date.isAfter(end);
  }

  /// Inclusive number of calendar days this trip covers: at least 1.
  ///
  /// A one-night trip spans two days, a five-day tour spans five. The count
  /// follows the same actual/planned/today rule as [displayEndDate].
  int calendarDaySpan({DateTime? today}) {
    final start = _dateOnlyUtc(startTime);
    final end = displayEndDate(today: today) ?? start;
    final span = end.difference(start).inDays + 1;
    return span < 1 ? 1 : span;
  }

  /// The 1-based day of a RUNNING trip today falls on, or null.
  ///
  /// Null for a same-day trip and for any trip that is not active: "Day 1 of
  /// 1" says nothing a time range does not already say, and a finished trip
  /// has no "today" inside it. A multi-day running trip is the only case
  /// where the number is useful.
  int? get dayIndex {
    if (status != JourneyStatus.active) return null;
    final span = calendarDaySpan();
    if (span <= 1) return null;
    final today = _dateOnlyUtc(DateTime.now());
    final start = _dateOnlyUtc(startTime);
    final index = today.difference(start).inDays + 1;
    if (index < 1) return 1;
    return index > span ? span : index;
  }

  /// Inclusive calendar-day count for a running multi-day trip, else null.
  ///
  /// Paired with [dayIndex] so the card can say "Day 3 of 5" without inventing
  /// a total for a same-day trip.
  int? get dayCount => dayIndex == null ? null : calendarDaySpan();

  static DateTime _dateOnlyUtc(DateTime at) {
    final local = at.toLocal();
    return DateTime.utc(local.year, local.month, local.day);
  }

  /// Display name — journeys are destination-centric.
  ///
  /// A draft with no endpoint typed yet still has to be listed somewhere, and
  /// an empty string would leave the "Continue planning" card with no title at
  /// all.
  String get title {
    if (customTitle.isNotEmpty) return customTitle;
    // A draft's endpoint stops are SEEDED with 'Start' and 'Destination' so
    // the route timeline always has a label. On a draft those are
    // placeholders, not a place the user typed: until they type one, the
    // record is called what it is.
    if (isDraft) {
      final typedDestination = _typedEndpoint(destination);
      if (typedDestination.isNotEmpty) return typedDestination;
      final typedOrigin = _typedEndpoint(origin);
      if (typedOrigin.isNotEmpty) return typedOrigin;
      return 'Untitled journey';
    }
    if (destination.isNotEmpty) return destination;
    if (origin.isNotEmpty) return origin;
    return 'Untitled journey';
  }

  /// An endpoint name with a seeded placeholder read as "not typed".
  ///
  /// A blank name is the third case: typing a place and clearing it renames the
  /// stop to nothing, and that is not a destination either.
  static String _typedEndpoint(String name) {
    final trimmed = name.trim();
    if (trimmed == 'Start' || trimmed == 'Destination') return '';
    return trimmed;
  }

  /// Whether a draft carries nothing worth keeping.
  ///
  /// ONE definition, used by the editor when the user backs out and by the
  /// tests. Every field a form can write is checked; the endpoint stops are
  /// allowed because every journey seeds them, and their default names are the
  /// only stop names that count as untouched. A BLANK endpoint name counts
  /// too: typing a place and deleting it renames the stop to nothing, and a
  /// form the user emptied is empty however the text got there.
  bool get isEmptyDraft =>
      isDraft &&
      customTitle.isEmpty &&
      _typedEndpoint(destination).isEmpty &&
      _typedEndpoint(origin).isEmpty &&
      notes.trim().isEmpty &&
      items.every((i) => i.trim().isEmpty) &&
      startTime == createdAt &&
      !startReminderEnabled &&
      plannedEndTime == null &&
      coverPhoto == null &&
      stops.every(
        (s) =>
            s.notes.trim().isEmpty &&
            (s.name.trim().isEmpty ||
                s.name == 'Start' ||
                s.name == 'Destination') &&
            s.arrivedAt == null &&
            s.photo == null,
      );

  /// How long the trip ran, in minutes.
  ///
  /// Completed: the actual end minus the start. Running: now minus the start,
  /// not zero. Upcoming: the planned span, because the honest answer to "how
  /// long is this trip" before it begins is its plan.
  int get durationMinutes {
    // A plan that has not started has no elapsed time to report.
    if (isDraft) return 0;
    final actualEnd = endTime;
    if (actualEnd != null) {
      return actualEnd.difference(startTime).inMinutes.abs();
    }
    final now = DateTime.now();
    if (startTime.isAfter(now)) {
      // A planned trip's span, when it has one. With no plan there is nothing
      // honest to measure yet, so it reports zero rather than a negative span
      // that abs() would dress up as a real duration.
      final plannedEnd = plannedEndTime;
      return plannedEnd == null
          ? 0
          : plannedEnd.difference(startTime).inMinutes.abs();
    }
    return now.difference(startTime).inMinutes.abs();
  }

  /// True while the trip is actually running, so a caller can say "so far"
  /// rather than implying the trip is over. Derived from [status], so a
  /// completed record with no end time is not called running.
  bool get isRunning => status == JourneyStatus.active;

  /// Human duration, with days so a week-long trip does not read "168h 0m".
  String get durationText {
    final totalMinutes = durationMinutes;
    if (totalMinutes <= 0) return isRunning ? 'Just started' : '0m';

    final days = totalMinutes ~/ (60 * 24);
    final hours = (totalMinutes ~/ 60) % 24;
    final minutes = totalMinutes % 60;

    final parts = <String>[
      if (days > 0) '${days}d',
      if (hours > 0) '${hours}h',
    ];
    // Minutes only when they carry information: "2d 3h" reads, "2d 3h 0m" is
    // noise, and "0m" on its own is the only case worth printing.
    if (minutes > 0 || parts.isEmpty) parts.add('${minutes}m');
    return parts.join(' ');
  }
}

/// Reads a list of string keys, defensively.
///
/// Entries are stringified rather than skipped, and anything that is not a list
/// at all reads as empty. A settled-transfer key is a value the app wrote, so a
/// future build that changes its shape must not be able to make an existing trip
/// fail to load.
List<String> _stringList(Object? raw) {
  if (raw is! List) return const <String>[];
  return [for (final entry in raw) entry.toString()];
}
