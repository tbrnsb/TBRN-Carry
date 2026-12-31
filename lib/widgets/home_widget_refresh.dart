import 'dart:async';

import '../services/commute_provider.dart';
import '../providers/schedule_provider.dart';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/services/home_widget_service.dart';
import 'package:daily_companion/services/reminder_service.dart';

/// Keeps the Android home-screen widgets in step with the app.
///
/// One listener per source of truth, and one debounced service. A transaction
/// add fires several notifications in a row (the row, the month total, the wide
/// cache); refreshing on each would render the same PNG several times and send
/// several broadcasts. The service coalesces the burst and the UI never waits
/// for the write.
class HomeWidgetRefresh extends StatefulWidget {
  const HomeWidgetRefresh({super.key, required this.child, this.platform});

  final Widget child;

  /// The channel to the Android widgets. Null in production, where the service
  /// uses the plugin; injected by the isolation test so it can count calls
  /// without a platform channel.
  final HomeWidgetPlatform? platform;

  @override
  State<HomeWidgetRefresh> createState() => _HomeWidgetRefreshState();
}

class _HomeWidgetRefreshState extends State<HomeWidgetRefresh>
    with WidgetsBindingObserver {
  HomeWidgetService? _service;
  final List<ChangeNotifier> _sources = [];
  Timer? _periodic;
  Timer? _midnight;
  Timer? _reminderTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  /// The system moved between light and dark. A System-variant snapshot wears
  /// whichever brightness was in force when it was built, so it has to be
  /// rebuilt or the launcher keeps yesterday's card.
  @override
  void didChangePlatformBrightness() {
    _service?.refresh();
  }

  /// The theme may have changed while the app was backgrounded (Settings can be
  /// edited from the app, and the OS can change brightness), so rebuild on the
  /// way back in. The debounce and the 30-minute/midnight timers are unchanged.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _service?.scheduleRefresh();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_service != null) return;

    final service = HomeWidgetService(
      transactions: context.read<TransactionProvider>(),
      journeys: context.read<JourneyProvider>(),
      checklists: context.read<ChecklistProvider>(),
      settings: context.read<SettingsProvider>(),
      schedules: context.read<ScheduleProvider?>(),
      commutes: context.read<CommuteProvider?>(),
      platform: widget.platform,
    );
    _service = service;
    _transactions = service.transactions;
    _revision = _transactions!.dataRevision;
    _transactions!.addListener(_ledgerChanged);
    _sources.addAll([
      context.read<JourneyProvider>(),
      context.read<ChecklistProvider>(),
      context.read<SettingsProvider>(),
      context.read<SettingsProvider>().festivals,
      ?context.read<ScheduleProvider?>(),
      ?context.read<CommuteProvider?>(),
    ]);
    for (final source in _sources) {
      source.addListener(_onSourceChanged);
    }

    // AFTER the first frame: the providers may still be loading, and a snapshot
    // built at mount time would publish an empty ledger. The providers notify
    // when their loads finish, which schedules the real refresh.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.platform == null) {
        service.scheduleRefresh();
      } else {
        service.refresh();
      }
      _scheduleReminderSync();
    });

    // Android redraws the widget itself every 30 minutes, but that only repeats
    // the last snapshot. While the app is open, rebuild the snapshot on the same
    // cadence and at the day boundary, so "Today" and the running balance do not
    // go stale during a long session.
    _periodic = Timer.periodic(
      const Duration(minutes: 30),
      (_) => service.refresh(),
    );
    _scheduleMidnight(service);
  }

  void _scheduleMidnight(HomeWidgetService service) {
    final now = DateTime.now();
    final next = DateTime(now.year, now.month, now.day + 1);
    _midnight = Timer(next.difference(now), () {
      if (widget.platform == null) {
        service.scheduleRefresh();
      } else {
        service.refresh();
      }
      _scheduleReminderSync();
      if (mounted) _scheduleMidnight(service);
    });
  }

  TransactionProvider? _transactions;
  int _revision = 0;
  void _ledgerChanged() {
    if (_revision == _transactions!.dataRevision) return;
    _revision = _transactions!.dataRevision;
    _onSourceChanged();
  }

  void _onSourceChanged() {
    _service?.scheduleRefresh();
    _scheduleReminderSync();
  }

  /// Rebuilds the notification copy after the widget snapshot settles.
  ///
  /// The Nudge widget and the notification share one line. A transaction, a
  /// journey start or a voice change all change what that line should be, so
  /// the reminder schedule is refreshed on the same debounce window.
  void _scheduleReminderSync() {
    if (!mounted) return;
    _reminderTimer?.cancel();
    _reminderTimer = Timer(const Duration(seconds: 1), () {
      if (!mounted) return;
      ReminderService.sync(
        context.read<SettingsProvider>(),
        transactions: context.read<TransactionProvider>(),
        journeys: context.read<JourneyProvider>(),
      );
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _periodic?.cancel();
    _midnight?.cancel();
    _reminderTimer?.cancel();
    for (final source in _sources) {
      source.removeListener(_onSourceChanged);
    }
    _transactions?.removeListener(_ledgerChanged);
    _service?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
