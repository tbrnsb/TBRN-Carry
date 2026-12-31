import 'package:daily_companion/utils/civil_calendar.dart';
import 'package:daily_companion/widgets/civil_picker.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/services/app_haptics.dart';
import 'package:daily_companion/services/notification_service.dart';
import 'package:daily_companion/services/journey_start_reminder.dart';
import 'package:daily_companion/services/place_ledger.dart';
import 'package:daily_companion/screens/journeys/journey_packs_sheet.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/theme/design_roles.dart';
import 'package:daily_companion/widgets/app_button.dart';
import 'package:daily_companion/widgets/app_switch.dart';
import 'package:daily_companion/widgets/place_autocomplete_field.dart';
import 'package:daily_companion/widgets/slide_segmented.dart';

typedef _EndpointPoint = ({
  double? latitude,
  double? longitude,
  String? locationId,
});

/// The full-screen journey editor.
///
/// It replaces the inline card that used to live on the Journeys tab, for one
/// reason: a form that is also a draft cannot live inside an `ExpansionTile`.
/// Collapsing the tile threw the typing away, the sheet could not host more
/// than a handful of controls, and there was nowhere to put a save that runs on
/// a timer.
///
/// The record is a DRAFT from the moment the screen opens: every change is
/// written onto it (debounced by 400 ms), the back gesture flushes and closes,
/// and a plan the user never started waits on the Journeys tab as
/// "Continue planning".
class AddJourneyScreen extends StatefulWidget {
  const AddJourneyScreen({
    super.key,
    this.draft,
    this.ensureNotificationPermission,
  });

  /// The draft to keep editing, or null for a new plan.
  final Journey? draft;

  /// Asks for notification permission and reports whether alerts can fire.
  ///
  /// Injected by tests; production uses [NotificationService.ensurePermission].
  /// The prompt is only ever asked from the reminder switch, never from build.
  final Future<bool> Function()? ensureNotificationPermission;

  @override
  State<AddJourneyScreen> createState() => _AddJourneyScreenState();
}

class _AddJourneyScreenState extends State<AddJourneyScreen>
    with WidgetsBindingObserver {
  final _originController = TextEditingController();
  final _destinationController = TextEditingController();
  final _titleController = TextEditingController();
  final _notesController = TextEditingController();
  final _stopEntryController = TextEditingController();
  _EndpointPoint? _originPoint;
  _EndpointPoint? _destinationPoint;
  Location? _originMatch;
  Location? _destinationMatch;

  /// The two route fields' focus, owned here so a recent-place row can fill the
  /// field the user is in rather than guessing.
  final FocusNode _originFocus = FocusNode();
  final FocusNode _destinationFocus = FocusNode();

  /// Whether a person has typed in From. The saved-place default may only fill
  /// a field nobody has touched; a draft is never overwritten.
  bool _originUserEdited = false;

  /// True for the instant the default is written, so the controller listener
  /// does not mistake the programmatic text for typing.
  bool _applyingOriginDefault = false;

  /// The record every keystroke is saved onto. Null for the instant between
  /// `initState` and the first write.
  Journey? _draft;

  /// The waypoints between the two ends. They live in state and are written
  /// onto the draft as part of [Journey.stops], so the record the provider
  /// hands back never disagrees with what the form shows.
  final List<JourneyStop> _waypoints = [];

  /// The start the user PICKED. Null means "now", which is also how the model
  /// records it: a draft whose `startTime` equals `createdAt` never had one
  /// chosen, and [JourneyProvider.startDraft] is where that distinction
  /// matters.
  DateTime? _plannedStart;
  int _startMode = 0; // 0 = Now, 1 = In 1 hour, 2 = Pick time.

  DateTime? _plannedEnd;
  bool _solo = false;

  /// The start reminder is off until the user asks for it, and the lead is
  /// null until the switch is on (where it defaults to 10 minutes).
  bool _reminderEnabled = false;
  int? _reminderLead;

  /// "More options" is closed until the user opens it. End, stops, notes and
  /// the pack link are all details; the route and a start are the form.
  bool _moreOptions = false;

  /// The route error is shown only after the first Start tap.
  bool _showRouteErrors = false;
  String? _endError;

  /// The 400 ms auto-save. Every field change restarts it, so a burst of
  /// keystrokes is one write rather than one per character.
  Timer? _debounce;

  /// Set once the screen is on its way out, so a late debounce cannot write to
  /// a draft that was just discarded.
  bool _closing = false;
  Future<void>? _creatingDraft;
  bool _draftFailed = false;
  bool _needsInsert = false;
  int _saveGeneration = 0;

  /// True while [_adopt] fills the controllers. Those writes fire the field
  /// listeners, but adopting a saved draft is not an edit: scheduling a save
  /// here would write the record back unchanged and, on a test clock, leave a
  /// write pending before the first real keystroke.
  bool _adopting = false;

  /// True while the draft is being converted into a real journey.
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    final existing = widget.draft;
    if (existing != null) {
      _adopt(existing);
    } else {
      _creatingDraft = _createDraft();
    }

    _originController.addListener(_scheduleSave);
    _destinationController.addListener(_scheduleSave);
    _titleController.addListener(_scheduleSave);
    _notesController.addListener(_scheduleSave);
    // The route error is a statement about what is typed RIGHT NOW, so it
    // clears as soon as the field stops being empty.
    _originController.addListener(_refreshRouteErrors);
    _destinationController.addListener(_refreshRouteErrors);
    // The bottom action is enabled by the same text, so both route fields
    // rebuild the page as they change.
    _originController.addListener(_onOriginChanged);
    _destinationController.addListener(_onDestinationChanged);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _debounce?.cancel();
    _originController.dispose();
    _destinationController.dispose();
    _titleController.dispose();
    _notesController.dispose();
    _stopEntryController.dispose();
    _originFocus.dispose();
    _destinationFocus.dispose();
    super.dispose();
  }

  void _onOriginChanged() {
    if (_applyingOriginDefault) return;
    _originUserEdited = true;
    if (mounted) setState(() {});
  }

  void _onDestinationChanged() {
    if (mounted) setState(() {});
  }

  void _refreshRouteErrors() {
    if (!_showRouteErrors || !mounted) return;
    setState(() {});
  }

  /// Writes everything that is typed so far onto a fresh draft.
  ///
  /// The provider is captured before the await, as every async gap here does:
  /// the widget may be gone by the time the write returns.
  Future<void> _createDraft() async {
    final provider = context.read<JourneyProvider>();
    final draft = await provider.createDraft();
    if (!mounted) return;
    setState(() {
      _draft = draft;
      _needsInsert = provider.getJourneyById(draft.id) == null;
      _draftFailed = _needsInsert;
    });
    // A brand-new plan starts From at the saved current place. The field is
    // only filled while it is still empty and untouched: an adopted draft, or
    // anything the person has already typed, is never overwritten.
    _applyCurrentPlaceDefault();
    // Typing before the first write finished would otherwise be lost, because
    // the debounce had nothing to save onto.
    if (_originController.text.isNotEmpty ||
        _destinationController.text.isNotEmpty ||
        _titleController.text.isNotEmpty ||
        _notesController.text.isNotEmpty ||
        _waypoints.isNotEmpty) {
      _scheduleSave();
    }
  }

  /// Fills the form from [draft].
  void _adopt(Journey draft) {
    _draft = draft;
    _adopting = true;
    try {
      // The seeded endpoint stops are called 'Start' and 'Destination' so the
      // route timeline has a label. In a text field those read as typed text,
      // so a placeholder is shown as the blank it is.
      _originController.text = _typed(draft.origin);
      _destinationController.text = _typed(draft.destination);
      _titleController.text = draft.customTitle;
      for (final stop in draft.stops) {
        if (stop.role == JourneyStopRole.waypoint) continue;
        _setEndpointPoint(
          stop.role == JourneyStopRole.origin
              ? _originController
              : _destinationController,
          (
            latitude: stop.latitude,
            longitude: stop.longitude,
            locationId: stop.locationId,
          ),
        );
      }
      _notesController.text = draft.notes;
      _waypoints
        ..clear()
        ..addAll(
          draft.sortedStops.where(
            (stop) => stop.role == JourneyStopRole.waypoint,
          ),
        );
    } finally {
      _adopting = false;
    }
    // `startTime != createdAt` is the model's record of "a start was picked".
    _plannedStart = draft.startTime == draft.createdAt ? null : draft.startTime;
    _startMode = _plannedStart == null ? 0 : 2;
    _plannedEnd = draft.plannedEndTime;
    _solo = draft.isSolo;
    _reminderEnabled = draft.startReminderEnabled;
    // An enabled reminder with no stored lead reads as the UI's default. When
    // the switch is off the lead is deliberately null: enabling starts at 10.
    _reminderLead = _reminderEnabled
        ? (draft.startReminderLeadMinutes ?? 10)
        : null;
  }

  /// Fills From with the saved current place, once, only into a blank field.
  ///
  /// Called after a NEW draft exists. A draft that came in through [widget]
  /// never reaches here, so re-opening a plan cannot have its route rewritten
  /// by whatever place the app currently thinks the person is in.
  void _applyCurrentPlaceDefault() {
    if (!mounted ||
        _originUserEdited ||
        _originController.text.trim().isNotEmpty) {
      return;
    }
    final LocationProvider provider;
    try {
      provider = context.read<LocationProvider>();
    } on ProviderNotFoundException {
      return;
    }
    final id = provider.currentLocationId;
    final location = id == null ? null : provider.getLocationById(id);
    if (location == null || !mounted) return;
    _applyingOriginDefault = true;
    _choosePlace(_originController, location);
    _applyingOriginDefault = false;
  }

  /// The seeded placeholder names read as "nothing typed".
  static String _typed(String name) {
    final trimmed = name.trim();
    if (trimmed == 'Start' || trimmed == 'Destination') return '';
    return trimmed;
  }

  void _scheduleSave() {
    if (_adopting || _closing || _starting || _draft == null) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      if (!_closing) unawaited(_saveNow());
    });
  }

  /// The start that will be stored, for validation.
  ///
  /// Mirrors [JourneyProvider.startDraft]: a start the user never picked means
  /// "now", not the instant the screen happened to open.
  DateTime get _effectiveStart => _plannedStart ?? DateTime.now();

  /// Whether the planned end falls on a later calendar day than the start.
  bool get _crossesMidnight {
    final end = _plannedEnd;
    if (end == null) return false;
    final start = _effectiveStart;
    return start.year != end.year ||
        start.month != end.month ||
        start.day != end.day;
  }

  /// Trip or journey, derived rather than asked.
  ///
  /// A waypoint or a night between the ends is what makes a route a proper
  /// trip; everything else is the same simple form. The stored kind is written
  /// from this on every save, so the derived answer is also the recorded one
  /// and two screens reading the record agree.
  JourneyKind get _derivedKind => _waypoints.isNotEmpty || _crossesMidnight
      ? JourneyKind.trip
      : JourneyKind.journey;

  /// The route the form describes: both endpoints plus the waypoints.
  ///
  /// Endpoint names come from the draft (it owns them); the waypoints are this
  /// form's own list, renumbered so a removal cannot leave a gap in `order`.
  List<JourneyStop> _composeStops(Journey draft) {
    final existing = draft.sortedStops;
    JourneyStop endpoint(
      JourneyStopRole role,
      _EndpointPoint? point,
      Location? match,
    ) {
      final stop = existing.firstWhere(
        (stop) => stop.role == role,
        orElse: () => JourneyStop(
          journeyId: draft.id,
          role: role,
          name: role == JourneyStopRole.origin ? 'Start' : 'Destination',
          order: 0,
        ),
      );
      if (match != null) return stop.withSavedPlace(match);
      if (point?.latitude == null || point?.longitude == null) {
        return stop
            .copyWith(clearCoordinates: true, clearLocationId: true)
            .copyWith(
              latitude: point?.latitude,
              longitude: point?.longitude,
              locationId: point?.locationId,
            );
      }
      return stop.copyWith(
        latitude: point?.latitude,
        longitude: point?.longitude,
        locationId: point?.locationId,
        clearLocationId: point?.locationId == null,
      );
    }

    final route = [
      endpoint(JourneyStopRole.origin, _originPoint, _originMatch),
      ..._waypoints,
      endpoint(
        JourneyStopRole.destination,
        _destinationPoint,
        _destinationMatch,
      ),
    ];
    return [for (var i = 0; i < route.length; i++) route[i].copyWith(order: i)];
  }

  void _addWaypoint() {
    final typed = _stopEntryController.text.trim();
    if (typed.isEmpty || _draft == null) return;
    setState(() {
      _waypoints.add(
        JourneyStop(
          journeyId: _draft!.id,
          role: JourneyStopRole.waypoint,
          name: typed,
          order: _waypoints.length + 1,
        ),
      );
      _stopEntryController.clear();
    });
    // A waypoint is what makes this a trip; the derived kind is saved with it.
    _scheduleSave();
  }

  void _removeWaypoint(JourneyStop stop) {
    setState(() => _waypoints.removeWhere((item) => item.id == stop.id));
    _scheduleSave();
  }

  Journey _formDraft(Journey draft) {
    return draft.copyWith(
      customTitle: _titleController.text,
      destination: _destinationController.text.trim(),
      origin: _originController.text.trim(),
      notes: _notesController.text.trim(),
      stops: _composeStops(draft),
      startTime: _plannedStart ?? draft.createdAt,
      plannedEndTime: _plannedEnd,
      clearPlannedEnd: _plannedEnd == null,
      isSolo: _solo,
      kind: _derivedKind,
      startReminderEnabled: _reminderEnabled,
      startReminderLeadMinutes: _reminderEnabled ? (_reminderLead ?? 10) : null,
      clearStartReminderLead: !_reminderEnabled,
    );
  }

  Future<bool> _saveNow() async {
    final draft = _draft;
    if (draft == null || _starting) return false;
    final generation = ++_saveGeneration;
    final next = _formDraft(draft);
    _draft = next;
    final journeys = context.read<JourneyProvider>();
    final saved = await journeys.saveDraft(next, insertIfMissing: _needsInsert);
    if (mounted && generation == _saveGeneration) {
      if (saved) _needsInsert = false;
      final failed = !saved;
      if (_draftFailed != failed) setState(() => _draftFailed = failed);
    }
    return saved;
  }

  Future<void> _flushAndClose() async {
    if (_closing || _starting) return;
    setState(() => _closing = true);
    _debounce?.cancel();
    FocusScope.of(context).unfocus();
    if (_draft == null) await _creatingDraft;
    if (!mounted) return;
    final journeys = context.read<JourneyProvider>();
    final checklists = context.read<ChecklistProvider?>();
    final saved = await _saveNow();
    if (!mounted) return;

    if (!saved) {
      final leave = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Couldn’t save the draft'),
          content: const Text('Leaving now will lose your latest changes.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(ctx).colorScheme.error,
              ),
              child: const Text('Leave without saving'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Keep editing'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      if (leave != true) {
        setState(() => _closing = false);
        return;
      }
    } else if (_draft case final draft? when draft.isEmptyDraft) {
      if (checklists?.getChecklistsForJourney(draft.id).isEmpty ?? true) {
        await journeys.discardDraft(draft.id, checklists: checklists);
      }
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // A phone call or the app switcher is exactly the moment the report is
    // about: the user stops typing and never comes back. The debounce is
    // cancelled and the write is fired immediately.
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _debounce?.cancel();
      if (!_closing) unawaited(_saveNow());
    }
  }

  /// Swaps the two ends as one edit.
  ///
  /// Assigning through the controllers fires their listeners, and the debounce
  /// coalesces the pair into a single write. Focus is left alone so a field
  /// the user was typing in keeps the keyboard.
  void _swapEnds() {
    AppHaptics.select();
    final origin = _originController.text;
    _originController.text = _destinationController.text;
    _destinationController.text = origin;
    final originPoint = _originPoint;
    _originPoint = _destinationPoint;
    _destinationPoint = originPoint;
    final originMatch = _originMatch;
    _originMatch = _destinationMatch;
    _destinationMatch = originMatch;
    _scheduleSave();
  }

  /// Moves the Start segment, writing the time it promises.
  ///
  /// Now stores null, which is the model's "no start was chosen" value. In 1
  /// hour stores a concrete instant. Pick time only reaches its state write
  /// after the picker returns a date, so cancelling leaves the segment where it
  /// was.
  void _onStartSegment(int index) {
    if (index == 0) {
      setState(() {
        _startMode = 0;
        _plannedStart = null;
        _endError = null;
      });
      _scheduleSave();
    } else if (index == 1) {
      setState(() {
        _startMode = 1;
        _plannedStart = DateTime.now().add(const Duration(hours: 1));
        _endError = null;
      });
      _scheduleSave();
    } else {
      unawaited(_pickStart());
    }
  }

  /// Fills the route field the person is in; From when neither has focus.
  void _fillFromRecent(Location location) {
    final controller = _destinationFocus.hasFocus
        ? _destinationController
        : _originController;
    _choosePlace(controller, location);
  }

  void _setEndpointPoint(
    TextEditingController controller,
    _EndpointPoint? point,
  ) {
    if (controller == _originController) {
      _originPoint = point;
    } else {
      _destinationPoint = point;
    }
  }

  void _choosePlace(TextEditingController controller, Location place) {
    controller.value = TextEditingValue(
      text: place.name,
      selection: TextSelection.collapsed(offset: place.name.length),
    );
    _setEndpointPoint(controller, (
      latitude: place.latitude,
      longitude: place.longitude,
      locationId: place.id,
    ));
    if (controller == _originController) {
      _originMatch = null;
    } else {
      _destinationMatch = null;
    }
    _scheduleSave();
  }

  void _matchPlace(TextEditingController controller, String name) {
    final place = exactSavedPlaceMatch(
      context.read<LocationProvider?>()?.locations ?? [],
      name,
    );
    // Typing starts a new endpoint choice. Only a fresh exact match can
    // attach coordinates to the new label.
    _setEndpointPoint(controller, null);
    if (controller == _originController) {
      _originMatch = place;
    } else {
      _destinationMatch = place;
    }
    _scheduleSave();
  }

  /// Fills [controller] with the name of the place the app thinks you are at.
  void _fillFromCurrentLocation(
    BuildContext context,
    TextEditingController controller,
  ) {
    final locationProvider = context.read<LocationProvider>();
    final currentId = locationProvider.currentLocationId;
    final location = currentId == null
        ? null
        : locationProvider.getLocationById(currentId);

    if (location == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No current location saved yet'),
          behavior: SnackBarBehavior.floating,
          margin: EdgeInsets.all(AppSpacing.md),
        ),
      );
      return;
    }
    _choosePlace(controller, location);
  }

  Future<void> _linkPack(BuildContext context) async {
    final draft = _draft;
    if (draft == null || _needsInsert) return;
    await showJourneyPacks(context, draft);
  }

  /// Turns the start reminder on or off.
  ///
  /// The permission prompt is asked HERE, from the user's own tap — never from
  /// build. Turning it off clears the lead so switching back on starts at the
  /// 10-minute default.
  ///
  /// A DENIED PERMISSION turns the switch back off. A reminder the phone will
  /// never show is worse than no reminder: it reads as "you will be told" and
  /// silently is not. The message names the one place that can fix it.
  Future<void> _onReminderToggled(bool enabled) async {
    if (!enabled) {
      setState(() {
        _reminderEnabled = false;
        _reminderLead = null;
      });
      _scheduleSave();
      return;
    }

    setState(() {
      _reminderEnabled = true;
      _reminderLead = _reminderLead ?? 10;
    });
    // Honest side effect of a deliberate action: no prompt on screen build.
    final ensure =
        widget.ensureNotificationPermission ??
        NotificationService.ensurePermission;
    final allowed = await ensure();
    if (!mounted) return;
    if (!allowed) {
      setState(() {
        _reminderEnabled = false;
        _reminderLead = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Notifications are off for this app, so the reminder cannot '
            'fire. Turn notifications on in system Settings to use reminders.',
          ),
        ),
      );
    }
    _scheduleSave();
  }

  void _selectReminderLead(int minutes) {
    AppHaptics.select();
    setState(() => _reminderLead = minutes);
    _scheduleSave();
  }

  Future<void> _pickCustomReminderLead(BuildContext context) async {
    final minutes = await showDialog<int>(
      context: context,
      builder: (_) => _CustomLeadDialog(initial: _reminderLead ?? 10),
    );
    if (minutes == null || !mounted) return;
    setState(() => _reminderLead = minutes);
    _scheduleSave();
  }

  /// The switch, presets and computed absolute time.
  ///
  /// Only drawn for a future start: a trip starting now (or already running)
  /// has no moment to be reminded of, so the whole block stays out of the form.
  Widget _startReminderBlock(BuildContext context) {
    final start = _plannedStart;
    if (start == null || !start.isAfter(DateTime.now())) {
      return const SizedBox.shrink();
    }

    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);
    final lead = _reminderLead;
    final reminder = lead == null
        ? null
        : journeyReminderTime(
            start: start,
            leadMinutes: lead,
            now: DateTime.now(),
          );
    final tooLong = _reminderEnabled && lead != null && reminder == null;
    const presets = <int>[2, 5, 10, 15, 30];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Remind me before we start',
                style: AppType.rowTitle(scheme),
              ),
            ),
            AppSwitch(
              key: const ValueKey('start-reminder-switch'),
              value: _reminderEnabled,
              label: 'Remind me before we start',
              onChanged: _onReminderToggled,
            ),
          ],
        ),
        if (_reminderEnabled) ...[
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              for (final minutes in presets)
                ChoiceChip(
                  key: ValueKey('reminder-lead-$minutes'),
                  label: Text('$minutes min'),
                  selected: lead == minutes,
                  onSelected: (_) => _selectReminderLead(minutes),
                ),
              ChoiceChip(
                key: const ValueKey('reminder-lead-custom'),
                label: const Text('Custom'),
                selected: lead != null && !presets.contains(lead),
                onSelected: (_) => _pickCustomReminderLead(context),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          if (tooLong)
            Text(
              'That lead is longer than the time until start. '
              'Choose a shorter reminder.',
              key: const ValueKey('journey-start-reminder-warning'),
              style: AppType.meta(scheme).copyWith(color: scheme.error),
            )
          else if (reminder != null)
            Text(
              'Reminder at ${DateFormat('EEE, h:mm a').format(reminder)}',
              key: const ValueKey('journey-start-reminder-time'),
              style: AppType.meta(scheme).copyWith(color: tokens.textSecondary),
            ),
        ],
      ],
    );
  }

  Future<void> _pickStart() async {
    final now = DateTime.now();
    final base = _plannedStart ?? now;
    final picked = await pickCivilDate(
      context: context,
      initialDate: base,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(base),
    );
    if (!mounted) return;
    setState(() {
      _plannedStart = DateTime(
        picked.year,
        picked.month,
        picked.day,
        time?.hour ?? base.hour,
        time?.minute ?? base.minute,
      );
      _startMode = 2;
      // A new date is a new answer; the old complaint is re-checked on Start.
      _endError = null;
    });
    _scheduleSave();
  }

  Future<void> _pickEnd() async {
    final now = DateTime.now();
    final base = _plannedEnd ?? _plannedStart ?? now;
    final picked = await pickCivilDate(
      context: context,
      initialDate: base,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(base),
    );
    if (!mounted) return;
    setState(() {
      _plannedEnd = DateTime(
        picked.year,
        picked.month,
        picked.day,
        time?.hour ?? base.hour,
        time?.minute ?? base.minute,
      );
      _endError = null;
    });
    _scheduleSave();
  }

  /// Validates, converts the draft, and leaves.
  Future<void> _start() async {
    final destination = _destinationController.text.trim();
    final origin = _originController.text.trim();
    if (destination.isEmpty || origin.isEmpty) {
      AppHaptics.warning();
      if (!mounted) return;
      // The error belongs beside the field it is about, not only in a banner
      // that disappears. A snackbar on top of that is noise.
      setState(() => _showRouteErrors = true);
      return;
    }

    // A route that ends where it starts is not a journey. Same surface as an
    // empty field, because it is the same kind of mistake: the To is wrong.
    if (destination == origin) {
      AppHaptics.warning();
      if (!mounted) return;
      setState(() => _showRouteErrors = true);
      return;
    }

    // A range is stored only when it can be true. The pickers allow any two
    // dates, so the refusal is stated here rather than silently clamping.
    final effectiveStart = _effectiveStart;
    if (_plannedEnd != null && _plannedEnd!.isBefore(effectiveStart)) {
      AppHaptics.warning();
      if (!mounted) return;
      setState(() {
        _moreOptions = true;
        _endError = 'The end must be on or after the start.';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Semantics(
            container: true,
            liveRegion: true,
            child: const Text('The end must be on or after the start.'),
          ),
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.all(AppSpacing.md),
        ),
      );
      return;
    }
    if (_endError != null) setState(() => _endError = null);

    final draft = _draft;
    if (draft == null || _starting || _closing) return;

    setState(() => _starting = true);
    _debounce?.cancel();
    final journeys = context.read<JourneyProvider>();
    final now = DateTime.now();
    final startsNow =
        !effectiveStart.isAfter(now) && !(_plannedEnd?.isBefore(now) ?? false);
    final running = journeys.activeJourney;
    if (startsNow && running?.status == JourneyStatus.active) {
      final replace = await _confirmReplaceRunningJourney(context);
      if (!mounted) return;
      if (replace != true) {
        setState(() => _starting = false);
        // Starting cancelled the debounce. Flush the last keystrokes now.
        await _saveNow();
        return;
      }
      await journeys.completeJourney(running!.id);
      if (!mounted) return;
      if (journeys.getJourneyById(running.id)?.completed != true) {
        setState(() => _starting = false);
        await _saveNow();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Semantics(
              container: true,
              liveRegion: true,
              child: const Text(
                'Could not end the current journey. Try again.',
              ),
            ),
          ),
        );
        return;
      }
    }

    final messenger = ScaffoldMessenger.of(context);
    ChecklistProvider? checklists;
    try {
      checklists = context.read<ChecklistProvider>();
    } on ProviderNotFoundException {
      checklists = null;
    }

    if (startsNow &&
        _originMatch == null &&
        _originPoint?.latitude == null &&
        _originPoint?.longitude == null) {
      final fix = context.read<LocationProvider?>()?.currentPosition;
      if (fix != null &&
          fix.timestamp.difference(effectiveStart).abs() <=
              const Duration(minutes: 1)) {
        _originPoint = (
          latitude: fix.latitude,
          longitude: fix.longitude,
          locationId: null,
        );
      }
    }
    final edits = _formDraft(draft);
    final started = await journeys.startDraft(
      draft.id,
      checklists: checklists,
      edits: edits,
    );
    if (!mounted) return;

    if (started == null) {
      AppHaptics.error();
      setState(() => _starting = false);
      _scheduleSave();
      messenger.showSnackBar(
        SnackBar(
          content: Semantics(
            container: true,
            liveRegion: true,
            child: const Text('Could not save the trip. Try again.'),
          ),
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.all(AppSpacing.md),
        ),
      );
      return;
    }

    _closing = true;
    AppHaptics.success();
    Navigator.of(context).pop(started);
    messenger.showSnackBar(
      SnackBar(
        content: Semantics(
          container: true,
          liveRegion: true,
          child: Text(switch (started.status) {
            JourneyStatus.upcoming => 'Trip scheduled',
            JourneyStatus.completed => 'Past trip saved',
            _ => 'Journey started!',
          }),
        ),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.all(AppSpacing.md),
      ),
    );
  }

  /// "You already have a journey in progress."
  ///
  /// Returns true for "End it and start this", false or null otherwise. The
  /// completion itself is the caller's job, so this sheet decides only what the
  /// reader chose.
  Future<bool?> _confirmReplaceRunningJourney(BuildContext context) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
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
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'You already have a journey in progress',
                  style: AppType.screenTitleOf(context),
                ),
                const SizedBox(height: AppSpacing.sm),
                AppButton.primary(
                  key: const ValueKey('end-active-and-start'),
                  label: 'End it and start this',
                  onPressed: () => Navigator.of(sheetContext).pop(true),
                ),
                const SizedBox(height: AppSpacing.xs),
                Align(
                  alignment: Alignment.centerLeft,
                  child: IntrinsicWidth(
                    child: AppButton.tertiary(
                      key: const ValueKey('cancel-active-start'),
                      label: 'Cancel',
                      onPressed: () => Navigator.of(sheetContext).pop(false),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);
    final origin = _originController.text.trim();
    final destination = _destinationController.text.trim();
    final originMissing = _showRouteErrors && origin.isEmpty;
    final destinationMissing = _showRouteErrors && destination.isEmpty;
    final destinationSame =
        _showRouteErrors && !destinationMissing && origin == destination;
    final locations = context.watch<LocationProvider>().locations;
    // Recent places are an optional convenience. Some embeddings of this form
    // (the focused journey tests) do not mount a TransactionProvider; the form
    // must still open, just without the recent list.
    List<Transaction> ledgerRows;
    try {
      ledgerRows = context.watch<TransactionProvider>().allLiveTransactions();
    } on ProviderNotFoundException {
      ledgerRows = const <Transaction>[];
    }
    final recent = _recentPlaces(ledgerRows, locations);
    final canStart = origin.isNotEmpty && destination.isNotEmpty;
    final now = DateTime.now();
    final actionLabel = _effectiveStart.isAfter(now) && _plannedStart != null
        ? 'Schedule trip'
        : (_plannedEnd?.isBefore(now) ?? false) && _plannedStart != null
        ? 'Save past trip'
        : 'Start now';

    return PopScope(
      // The pop is postponed so the final edits can be written. Letting it
      // through and saving in `dispose` would write after the provider context
      // is gone.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        unawaited(_flushAndClose());
      },
      child: Scaffold(
        backgroundColor: roles.bg,
        body: AbsorbPointer(
          absorbing: _closing || _starting,
          child: SafeArea(
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _appBar(context, roles),
                Expanded(
                  child: SingleChildScrollView(
                    key: const ValueKey('journey-form-scroll'),
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _RouteFields(
                          origin: _originController,
                          destination: _destinationController,
                          originFocus: _originFocus,
                          destinationFocus: _destinationFocus,
                          originError: originMissing
                              ? 'From is required'
                              : null,
                          destinationError: destinationMissing
                              ? 'To is required'
                              : destinationSame
                              ? 'Pick a different destination'
                              : null,
                          onSwap: _swapEnds,
                          onUseCurrentOrigin: () => _fillFromCurrentLocation(
                            context,
                            _originController,
                          ),
                          onUseCurrentDestination: () =>
                              _fillFromCurrentLocation(
                                context,
                                _destinationController,
                              ),
                          onPlaceSelected: _choosePlace,
                          onNameChanged: _matchPlace,
                        ),
                        const SizedBox(height: 20),
                        TextField(
                          key: const ValueKey('journey-title'),
                          controller: _titleController,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: const InputDecoration(
                            labelText: 'Trip name (optional)',
                          ),
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        _startBlock(context, roles),
                        if (recent.isNotEmpty) ...[
                          const SizedBox(height: 20),
                          _recentPlacesBlock(context, roles, recent),
                        ],
                        const SizedBox(height: 20),
                        _MoreOptionsRow(
                          expanded: _moreOptions,
                          onTap: () {
                            AppHaptics.select();
                            setState(() => _moreOptions = !_moreOptions);
                          },
                        ),
                        if (_moreOptions) ...[
                          const SizedBox(height: AppSpacing.md),
                          _WhenChip(
                            key: const ValueKey('journey-end'),
                            label: 'End',
                            value: _plannedEnd == null
                                ? 'Not set'
                                : displayDay(
                                    _plannedEnd!,
                                    DateFormat.MMMd().add_jm(),
                                    year: false,
                                    time: 'h:mm a',
                                  ),
                            onTap: _pickEnd,
                          ),
                          if (_endError != null)
                            Padding(
                              padding: const EdgeInsets.only(
                                top: AppSpacing.xxs,
                              ),
                              child: Text(
                                _endError!,
                                key: const ValueKey('journey-end-error'),
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .error,
                                    ),
                              ),
                            ),
                          // The reminder is only askable about a start that has
                          // not happened: with "Now" (or a start already in the
                          // past) there is no future moment to be reminded of, so
                          // the block waits until a future start is selected.
                          if (_plannedStart != null &&
                              _plannedStart!.isAfter(DateTime.now()))
                            Padding(
                              padding: const EdgeInsets.only(
                                top: AppSpacing.xs,
                              ),
                              child: _startReminderBlock(context),
                            ),
                          const SizedBox(height: AppSpacing.lg),
                          _WaypointEditor(
                            entryController: _stopEntryController,
                            stops: _waypoints,
                            onAdd: _addWaypoint,
                            onRemove: _removeWaypoint,
                          ),
                          const SizedBox(height: AppSpacing.lg),
                          TextField(
                            key: const ValueKey('journey-notes'),
                            controller: _notesController,
                            minLines: 3,
                            maxLines: 6,
                            textCapitalization: TextCapitalization.sentences,
                            decoration: const InputDecoration(
                              labelText: 'Notes',
                              hintText:
                                  'Anything worth remembering about this trip',
                            ),
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          // A Row, not an Align: an AppButton grows to the width
                          // it is given, and Align hands it the whole column. The
                          // Row's child is laid out unbounded on the main axis,
                          // so the tertiary action keeps its intrinsic width and
                          // starts on the 16dp edge.
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AppButton.tertiary(
                                key: const ValueKey('link-pack-action'),
                                label: 'Link a pack',
                                onPressed: _draft == null || _needsInsert
                                    ? null
                                    : () => _linkPack(context),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        // The action is pinned: the form is longer than a phone, and a Start
        // button that scrolls away is a button the user has to hunt for at the
        // exact moment they have finished typing.
        bottomNavigationBar: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_draftFailed && !_closing)
                  Row(
                    children: [
                      Expanded(
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            'Draft not saved',
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: _starting
                            ? null
                            : () {
                                _debounce?.cancel();
                                unawaited(_saveNow());
                              },
                        child: const Text('Try again'),
                      ),
                    ],
                  ),
                _StartJourneyButton(
                  key: const ValueKey('start-journey'),
                  enabled:
                      canStart &&
                      !_starting &&
                      !_closing &&
                      !_needsInsert &&
                      _draft != null,
                  label: _starting || _closing ? 'Saving…' : actionLabel,
                  onPressed: _start,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _appBar(BuildContext context, DesignRoles roles) {
    return Container(
      height: 56,
      padding: const EdgeInsets.only(left: 8),
      decoration: BoxDecoration(
        color: roles.bg,
        border: Border(bottom: BorderSide(color: roles.line)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 48,
            height: 48,
            child: IconButton(
              key: const ValueKey('journey-back'),
              tooltip: 'Back',
              onPressed: _flushAndClose,
              padding: EdgeInsets.zero,
              iconSize: 24,
              color: roles.text,
              icon: const Icon(Icons.arrow_back_rounded),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'New journey',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppType.screenTitleOf(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _startBlock(BuildContext context, DesignRoles roles) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Start', style: _labelStyle(roles, size: 13, weight: 500)),
        const SizedBox(height: 8),
        SlideSegmented(
          key: const ValueKey('journey-start'),
          labels: const ['Now', 'In 1 hour', 'Pick time'],
          selectedIndex: _startMode,
          onChanged: _onStartSegment,
          height: 52,
        ),
      ],
    );
  }

  Widget _recentPlacesBlock(
    BuildContext context,
    DesignRoles roles,
    List<_RecentPlace> recent,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Recent places', style: _labelStyle(roles, size: 13, weight: 500)),
        const SizedBox(height: 4),
        for (final entry in recent)
          _RecentPlaceRow(
            place: entry.location,
            lastDate: entry.lastDate,
            onTap: () => _fillFromRecent(entry.location),
          ),
      ],
    );
  }

  static List<_RecentPlace> _recentPlaces(
    Iterable<Transaction> rows,
    List<Location> locations,
  ) {
    final ledger = buildPlaceLedger(rows);
    final used = <_RecentPlace>[];
    for (final location in locations) {
      final last = ledger[location.id]?.lastDate;
      if (last != null) used.add(_RecentPlace(location, last));
    }
    used.sort((a, b) => b.lastDate.compareTo(a.lastDate));
    return used.take(3).toList(growable: false);
  }
}

/// A saved place and the last time a transaction was filed against it.
class _RecentPlace {
  const _RecentPlace(this.location, this.lastDate);

  final Location location;
  final DateTime lastDate;
}

/// One 64dp recent-place row: a tile, a name and when it was last used.
class _RecentPlaceRow extends StatelessWidget {
  const _RecentPlaceRow({
    required this.place,
    required this.lastDate,
    required this.onTap,
  });

  final Location place;
  final DateTime lastDate;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);
    final tokens = AppTokens.of(context);
    final name = place.name.toLowerCase();
    final icon = name.contains('home')
        ? Icons.home_rounded
        : name.contains('college') || name.contains('school')
        ? Icons.school_rounded
        : Icons.place_rounded;

    return InkWell(
      key: ValueKey('recent-place-${place.id}'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        height: 64,
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: roles.surface2,
                borderRadius: BorderRadius.circular(12),
              ),
              alignment: Alignment.center,
              child: Icon(icon, size: 20, color: roles.text),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    place.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: tokens.displayFamily,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      fontVariations: const [FontVariation('wght', 600)],
                      color: roles.text,
                    ),
                  ),
                  Text(
                    'Last ${displayDay(lastDate, DateFormat.MMMd(), year: false)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _labelStyle(roles, size: 13, weight: 500),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The form's small upper-case label: 11sp, tracked, secondary ink.
TextStyle _labelStyle(
  DesignRoles roles, {
  required double size,
  required double weight,
}) {
  return TextStyle(
    fontFamily: 'Bricolage',
    fontSize: size,
    height: 1.1,
    letterSpacing: size == 11 ? 0.88 : 0,
    fontWeight: weight >= 600 ? FontWeight.w600 : FontWeight.w500,
    fontVariations: [FontVariation('wght', weight)],
    color: roles.sub,
  );
}

/// The pinned primary action: 56dp, 18 radius, full width.
class _StartJourneyButton extends StatelessWidget {
  const _StartJourneyButton({
    super.key,
    required this.enabled,
    required this.label,
    required this.onPressed,
  });

  final bool enabled;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);

    return Semantics(
      button: true,
      enabled: enabled,
      child: SizedBox(
        height: 56,
        width: double.infinity,
        child: Material(
          color: enabled ? roles.primary : roles.surface2,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            onTap: enabled ? onPressed : null,
            borderRadius: BorderRadius.circular(18),
            child: Center(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Bricolage',
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  fontVariations: const [FontVariation('wght', 600)],
                  color: enabled ? roles.onPrimary : roles.sub,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// From and To, joined by the same dotted thread a trip card uses.
///
/// Two fields stacked with the route rail between them, and one swap button
/// centred on the pair. The rail is dots, not a solid line, and the swap is an
/// icon rather than an arrow in prose: the form states the route the way every
/// other screen draws it.
class _RouteFields extends StatefulWidget {
  const _RouteFields({
    required this.origin,
    required this.destination,
    required this.originFocus,
    required this.destinationFocus,
    required this.onSwap,
    required this.onUseCurrentOrigin,
    required this.onUseCurrentDestination,
    required this.onPlaceSelected,
    required this.onNameChanged,
    this.originError,
    this.destinationError,
  });

  final TextEditingController origin;
  final TextEditingController destination;
  final FocusNode originFocus;
  final FocusNode destinationFocus;
  final VoidCallback onSwap;
  final VoidCallback onUseCurrentOrigin;
  final VoidCallback onUseCurrentDestination;
  final void Function(TextEditingController, Location) onPlaceSelected;
  final void Function(TextEditingController, String) onNameChanged;

  /// The validation line under each field. Null means the field is fine.
  final String? originError;
  final String? destinationError;

  @override
  State<_RouteFields> createState() => _RouteFieldsState();
}

class _RouteFieldsState extends State<_RouteFields> {
  final GlobalKey _stackKey = GlobalKey();
  final GlobalKey _originFieldKey = GlobalKey();
  final GlobalKey _destinationFieldKey = GlobalKey();

  /// The MEASURED vertical centre of each field, in the stack's coordinates.
  ///
  /// The two fields are 72dp boxes, but a validation line below one of them
  /// moves the other. Measuring the boxes keeps the two dots on the centres the
  /// reader actually sees rather than on the no-error arithmetic.
  double? _originCenterY;
  double? _destinationCenterY;

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) => _measureDots());
    final measured = _originCenterY != null && _destinationCenterY != null;
    // The thread between the dots is neither the card edge nor the label: it
    // is a quiet mix of the two, so no palette gets a hard-coded grey.
    final railColor = Color.lerp(roles.line, roles.sub, 0.5)!;

    return SizedBox(
      key: _stackKey,
      child: Stack(
        key: const ValueKey('journey-route-block'),
        children: [
          Container(
            decoration: BoxDecoration(
              color: roles.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: roles.line),
            ),
            padding: const EdgeInsets.fromLTRB(18, 0, 16, 0),
            child: Padding(
              padding: const EdgeInsets.only(left: 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _field(
                    context,
                    roles,
                    valueKey: 'journey-origin',
                    fieldKey: _originFieldKey,
                    controller: widget.origin,
                    focusNode: widget.originFocus,
                    label: 'From',
                    onUseCurrent: widget.onUseCurrentOrigin,
                    error: widget.originError,
                    errorKey: 'journey-origin-error',
                  ),
                  Container(height: 1, color: roles.line),
                  _field(
                    context,
                    roles,
                    valueKey: 'journey-destination',
                    fieldKey: _destinationFieldKey,
                    controller: widget.destination,
                    focusNode: widget.destinationFocus,
                    label: 'To',
                    onUseCurrent: widget.onUseCurrentDestination,
                    error: widget.destinationError,
                    errorKey: 'journey-destination-error',
                  ),
                ],
              ),
            ),
          ),
          // The rail is an overlay, not part of the row: its dots follow the
          // measured field centres and its run is the space between them.
          if (measured) ...[
            Positioned(
              left: 19,
              top: 0,
              bottom: 0,
              width: 14,
              child: IgnorePointer(
                child: CustomPaint(
                  key: const ValueKey('journey-route-rail'),
                  painter: RouteFieldRailPainter(
                    lineColor: railColor,
                    top: _originCenterY!,
                    bottom: _destinationCenterY!,
                  ),
                ),
              ),
            ),
            Positioned(
              left: 20,
              top: _originCenterY! - 6,
              child: _RouteDot(
                key: const ValueKey('journey-route-origin-dot'),
                borderColor: roles.sub,
              ),
            ),
            Positioned(
              left: 20,
              top: _destinationCenterY! - 6,
              child: _RouteDot(
                key: const ValueKey('journey-route-destination-dot'),
                color: roles.accent,
              ),
            ),
            // 48dp target, 36dp visual: the mock's right:56px measured from the
            // card edge, which is the Stack's edge here.
            Positioned(
              right: 56,
              top: (_originCenterY! + _destinationCenterY!) / 2 - 24,
              child: SizedBox(
                key: const ValueKey('journey-swap'),
                width: 48,
                height: 48,
                child: InkResponse(
                  onTap: widget.onSwap,
                  radius: 24,
                  child: Center(
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: roles.surface2,
                        shape: BoxShape.circle,
                        border: Border.all(color: roles.line),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.swap_vert_rounded,
                        size: 18,
                        color: roles.text,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _field(
    BuildContext context,
    DesignRoles roles, {
    required String valueKey,
    required GlobalKey fieldKey,
    required TextEditingController controller,
    required FocusNode focusNode,
    required String label,
    required VoidCallback onUseCurrent,
    required String? error,
    required String errorKey,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KeyedSubtree(
          key: ValueKey(valueKey),
          child: SizedBox(
            key: fieldKey,
            height: 72,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _labelStyle(roles, size: 11, weight: 500),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Expanded(
                      child: PlaceAutocompleteField(
                        controller: controller,
                        focusNode: focusNode,
                        label: label,
                        onUseCurrentLocation: onUseCurrent,
                        onSelected: (location) =>
                            widget.onPlaceSelected(controller, location),
                        onChanged: (name) =>
                            widget.onNameChanged(controller, name),
                        style: TextStyle(
                          fontFamily: 'Bricolage',
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                          fontVariations: const [FontVariation('wght', 600)],
                          color: roles.text,
                          height: 1.2,
                        ),
                        decoration: const InputDecoration(
                          isCollapsed: true,
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 48,
                      height: 48,
                      child: IconButton(
                        tooltip: 'Use my current location',
                        onPressed: onUseCurrent,
                        padding: EdgeInsets.zero,
                        iconSize: 22,
                        color: roles.sub,
                        icon: const Icon(Icons.my_location_rounded),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xxs),
            child: Text(
              error,
              key: ValueKey(errorKey),
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: Theme.of(context).colorScheme.error),
            ),
          ),
      ],
    );
  }

  /// Reads the field boxes after they have a size and updates the dots.
  ///
  /// Post-frame, because the positions exist only once the fields have been
  /// laid out at the CURRENT text scale. The values are compared before the
  /// `setState`, so the callback that every build schedules settles after one
  /// extra frame instead of rebuilding forever.
  void _measureDots() {
    if (!mounted) return;
    final stack = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    final origin =
        _originFieldKey.currentContext?.findRenderObject() as RenderBox?;
    final destination =
        _destinationFieldKey.currentContext?.findRenderObject() as RenderBox?;
    if (stack == null ||
        origin == null ||
        destination == null ||
        !stack.hasSize ||
        !origin.hasSize ||
        !destination.hasSize) {
      return;
    }

    final originY = origin
        .localToGlobal(Offset(0, origin.size.height / 2), ancestor: stack)
        .dy;
    final destinationY = destination
        .localToGlobal(Offset(0, destination.size.height / 2), ancestor: stack)
        .dy;

    final unchanged =
        _originCenterY != null &&
        _destinationCenterY != null &&
        (originY - _originCenterY!).abs() <= 0.01 &&
        (destinationY - _destinationCenterY!).abs() <= 0.01;
    if (unchanged) return;

    setState(() {
      _originCenterY = originY;
      _destinationCenterY = destinationY;
    });
  }
}

/// One 12dp end dot on the route rail.
class _RouteDot extends StatelessWidget {
  const _RouteDot({super.key, this.color, this.borderColor});

  final Color? color;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 12,
      height: 12,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color ?? Colors.transparent,
        border: borderColor == null
            ? null
            : Border.all(color: borderColor!, width: 2),
      ),
    );
  }
}

/// The dotted run between the route's two dots.
///
/// The dots themselves are widgets positioned on the measured field centres;
/// this painter draws only the 2dp thread, so the run starts and ends exactly
/// between them.
class RouteFieldRailPainter extends CustomPainter {
  const RouteFieldRailPainter({
    required this.lineColor,
    required this.top,
    required this.bottom,
  });

  final Color lineColor;

  /// Dot centres, in the painter's own coordinates.
  final double top;
  final double bottom;

  @override
  void paint(Canvas canvas, Size size) {
    if (bottom <= top) return;
    const x = 7.0;

    final linePaint = Paint()..color = lineColor;
    const pitch = 4.5;
    var y = top + 10;
    while (y <= bottom - 10) {
      canvas.drawCircle(Offset(x, y), 1, linePaint);
      y += pitch;
    }
  }

  @override
  bool shouldRepaint(RouteFieldRailPainter oldDelegate) =>
      oldDelegate.lineColor != lineColor ||
      oldDelegate.top != top ||
      oldDelegate.bottom != bottom;
}

class _CustomLeadDialog extends StatefulWidget {
  const _CustomLeadDialog({required this.initial});

  final int initial;

  @override
  State<_CustomLeadDialog> createState() => _CustomLeadDialogState();
}

class _CustomLeadDialogState extends State<_CustomLeadDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: '${widget.initial}',
  );
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final value = int.tryParse(_controller.text.trim());
    if (value == null || value < 1 || value > 1440) {
      setState(() => _error = 'Enter a whole number of minutes from 1 to 1440');
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Remind me before we start'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            key: const ValueKey('reminder-custom-field'),
            controller: _controller,
            keyboardType: TextInputType.number,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Minutes before start',
            ),
            onSubmitted: (_) => _save(),
          ),
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.xxs),
            Text(
              _error!,
              key: const ValueKey('reminder-custom-error'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          key: const ValueKey('reminder-custom-save'),
          onPressed: _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// A date as a chip: label above, value below, one tap to change.
///
/// "Now" and "Not set" are states, not empty boxes — so they read as chips,
/// the same control language as the expense form's date chip. The label stays
/// visible ("Start", "End") so the pair answers what each value means even
/// after the time is picked.
class _WhenChip extends StatelessWidget {
  const _WhenChip({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);
    final isPlaceholder = value == 'Not set';

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: AppRadii.controlRadius,
        onTap: onTap,
        child: Ink(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.xs,
          ),
          decoration: BoxDecoration(
            color: tokens.field,
            borderRadius: AppRadii.controlRadius,
            border: Border.all(color: tokens.cardBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label, style: AppType.meta(scheme)),
              const SizedBox(height: 2),
              Text(
                value,
                style: AppType.rowTitle(scheme).copyWith(
                  color: isPlaceholder
                      ? tokens.textSecondary
                      : tokens.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The one disclosure row under the form: everything that is not the route.
///
/// A tertiary row, not a button: more options is a door to details, not the
/// form's action. Collapsed by default keeps the screen to three fields, one
/// chip and one button — the whole point of this form.
class _MoreOptionsRow extends StatelessWidget {
  const _MoreOptionsRow({required this.expanded, required this.onTap});

  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);

    return InkWell(
      key: const ValueKey('more-options-toggle'),
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        height: 48,
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: roles.line)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'More options',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Bricolage',
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                  fontVariations: const [FontVariation('wght', 500)],
                  color: roles.text,
                ),
              ),
            ),
            Icon(
              expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
              size: 22,
              color: roles.sub,
            ),
          ],
        ),
      ),
    );
  }
}

/// The waypoints between From and To: a short list with a one-field add.
///
/// Waypoints are what makes a route a trip (see [_derivedKind] on the screen),
/// so they earn their place in More options. Names are enough here — the
/// arrival times and notes belong to the route on the trip's own screen.
class _WaypointEditor extends StatelessWidget {
  const _WaypointEditor({
    required this.entryController,
    required this.stops,
    required this.onAdd,
    required this.onRemove,
  });

  final TextEditingController entryController;
  final List<JourneyStop> stops;
  final VoidCallback onAdd;
  final ValueChanged<JourneyStop> onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The label belongs to the FIELD, not to the block: a floating
        // `labelText` states which box the typing lands in even after the hint
        // has been replaced by a typed stop.
        TextField(
          key: const ValueKey('journey-stop-entry'),
          controller: entryController,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => onAdd(),
          decoration: InputDecoration(
            labelText: 'Stops',
            hintText: stops.isEmpty ? 'Add a stop on the way' : 'Add another',
            suffixIcon: IconButton(
              tooltip: 'Add stop to the route',
              icon: const Icon(Icons.add_rounded),
              onPressed: onAdd,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        for (final stop in stops)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xxs),
            child: Row(
              children: [
                Icon(Icons.circle, size: 8, color: scheme.onSurfaceVariant),
                const SizedBox(width: AppSpacing.xs),
                Expanded(child: Text(stop.name, style: AppType.body(scheme))),
                IconButton(
                  tooltip: 'Remove ${stop.name}',
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () => onRemove(stop),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
