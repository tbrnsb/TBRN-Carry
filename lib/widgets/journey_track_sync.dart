import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:daily_companion/models/commute.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/journey_track_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';

/// Keeps journey path recording in step with the active journey and the
/// user's setting.
///
/// This is a widget rather than provider wiring because it has to react to
/// THREE facts at once — which journey is running, whether recording is on,
/// and whether the app just came back to the foreground after the stream was
/// paused by the OS. It renders nothing.
class JourneyTrackSync extends StatefulWidget {
  const JourneyTrackSync({super.key, required this.child});

  final Widget child;

  @override
  State<JourneyTrackSync> createState() => _JourneyTrackSyncState();
}

class _JourneyTrackSyncState extends State<JourneyTrackSync>
    with WidgetsBindingObserver {
  String? _lastJourneyId;
  DateTime? _lastStartedAt;
  bool? _lastEnabled;
  bool? _lastWatchArrivals;
  CommuteRecordingMode? _lastCommuteMode;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _sync(resumed: true);
  }

  void _sync({bool resumed = false}) {
    if (!mounted) return;
    final journeys = context.read<JourneyProvider>();
    final settings = context.read<SettingsProvider>();
    unawaited(
      context.read<JourneyTrackProvider>().sync(
        activeJourney: journeys.activeJourney,
        enabled: settings.recordTripPath,
        // Arrival-based stops need a position feed even when the user asked
        // not to keep a path. The stream is shared, but only records points
        // when path recording is on.
        watchArrivals: settings.autoSaveStops,
        resumed: resumed,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final journey = context.watch<JourneyProvider>().activeJourney;
    final journeyId = journey?.isRunning == true ? journey!.id : null;
    final mode = journey?.commute?.mode;
    final enabled = context.watch<SettingsProvider>().recordTripPath;
    final watchArrivals = context.watch<SettingsProvider>().autoSaveStops;

    if (journeyId != _lastJourneyId ||
        journey?.startTime != _lastStartedAt ||
        mode != _lastCommuteMode ||
        enabled != _lastEnabled ||
        watchArrivals != _lastWatchArrivals) {
      _lastJourneyId = journeyId;
      _lastStartedAt = journey?.startTime;
      _lastCommuteMode = mode;
      _lastEnabled = enabled;
      _lastWatchArrivals = watchArrivals;
      // The providers have already notified; the stream starts after this
      // frame so a build never waits on the location plugin.
      WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
    }
    return widget.child;
  }
}
