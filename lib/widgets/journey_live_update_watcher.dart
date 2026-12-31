import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import 'package:daily_companion/models/journey.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/services/notification_service.dart';
import 'package:daily_companion/tutorial/practice_mode.dart';

/// Keeps one ongoing "journey in progress" notification alive.
///
/// The card is a chronometer chip in the status bar and a normal ongoing
/// notification in the shade. It is posted as soon as a journey is active,
/// refreshed every 30 seconds so a multi-day trip says `12d 06:30` rather than
/// `292:30`, and cancelled when the journey ends or disappears.
///
/// The watcher sits above `MaterialApp` with the other journey side effects.
/// It never writes journey state; it only mirrors the provider.
class JourneyLiveUpdateWatcher extends StatefulWidget {
  const JourneyLiveUpdateWatcher({super.key, required this.child});

  final Widget child;

  @override
  State<JourneyLiveUpdateWatcher> createState() =>
      _JourneyLiveUpdateWatcherState();
}

class _JourneyLiveUpdateWatcherState extends State<JourneyLiveUpdateWatcher> {
  Timer? _ticker;
  JourneyProvider? _journeys;
  ChecklistProvider? _checklists;
  String? _journeyId;
  DateTime? _startedAt;
  String? _title;
  int _packed = 0;
  int _total = 0;
  bool? _live;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final journeys = context.read<JourneyProvider>();
    final checklists = context.read<ChecklistProvider>();
    if (!identical(_journeys, journeys)) {
      _journeys?.removeListener(_refresh);
      _journeys = journeys..addListener(_refresh);
    }
    if (!identical(_checklists, checklists)) {
      _checklists?.removeListener(_refresh);
      _checklists = checklists..addListener(_refresh);
    }
    _refresh();
  }

  /// Reads the current journey and pack progress, then posts or cancels.
  ///
  /// Called from provider notifications, not from `build`: a notification is a
  /// side effect, and posting it while the widget tree is dirty would make a
  /// rebuild depend on whether the plugin answers.
  void _refresh() {
    if (!mounted) return;
    // A practice session must not post a real notification for practice data.
    // A real journey that was already running keeps its card; this only stops
    // the watcher from replacing it while the tour is in the way.
    if (PracticeMode.active) return;

    final journey = context.read<JourneyProvider>().activeJourney;
    if (journey == null || journey.status != JourneyStatus.active) {
      _stop();
      return;
    }

    final pack = context.read<ChecklistProvider>().packProgressFor(journey.id);
    final destination = journey.destination.trim().isEmpty
        ? journey.title
        : journey.destination.trim();
    _journeyId = journey.id;
    _startedAt = journey.startTime;
    _title = journey.commute == null
        ? 'On the way to $destination'
        : 'Commute in progress';
    _packed = pack?.packed ?? 0;
    _total = pack?.total ?? 0;
    _live = true;
    _post();
    _ticker ??= Timer.periodic(const Duration(seconds: 30), (_) => _post());
  }

  void _post() {
    final id = _journeyId;
    final startedAt = _startedAt;
    final title = _title;
    if (id == null || startedAt == null || title == null) return;
    final duration = NotificationService.formatJourneyElapsed(
      DateTime.now().difference(startedAt),
    );
    final pack = _total > 0
        ? '$_packed of $_total packed'
        : 'Tap to open the trip';
    NotificationService.showJourneyLive(
      journeyId: id,
      title: title,
      body: '$duration · $pack',
      startedAt: startedAt,
      shortText: duration,
    );
  }

  void _stop() {
    _ticker?.cancel();
    _ticker = null;
    _journeyId = null;
    _startedAt = null;
    _title = null;
    _packed = 0;
    _total = 0;
    if (_live != false) {
      _live = false;
      NotificationService.cancelJourneyLive();
    }
  }

  @override
  void dispose() {
    _journeys?.removeListener(_refresh);
    _checklists?.removeListener(_refresh);
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
