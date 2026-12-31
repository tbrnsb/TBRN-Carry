import '../services/commute_provider.dart';
import '../screens/commutes/commutes_screen.dart';

import 'package:flutter/foundation.dart' show setEquals;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/budget_provider.dart';
import '../providers/journey_provider.dart';
import '../providers/savings_provider.dart';
import '../providers/schedule_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/transaction_provider.dart';
import '../screens/budgets/budgets_screen.dart';
import '../screens/budgets/money_plan_screen.dart';
import '../screens/journeys/journey_detail_screen.dart';
import '../screens/schedules_screen.dart';
import '../screens/reviews/reviews_screen.dart';
import '../services/notification_service.dart';
import '../services/planning_reminders.dart';
import '../services/storage_service.dart';
import '../tutorial/practice_mode.dart';

/// Lives on the home route. A form, picker or modal above it keeps its focus
/// and contents until the user returns. No reminder pushes a route by itself.
class PlanningReminderHost extends StatefulWidget {
  const PlanningReminderHost({super.key, required this.child});
  final Widget child;
  static void acknowledge(BuildContext context, Uri uri) {
    final host = context.findAncestorStateOfType<_PlanningReminderHostState>();
    final identity = uri.queryParameters['reminder'];
    if (host != null && identity != null) host._acknowledge(identity);
  }

  @override
  State<PlanningReminderHost> createState() => _PlanningReminderHostState();
}

class _PlanningReminderHostState extends State<PlanningReminderHost>
    with WidgetsBindingObserver {
  static const _armedKey = 'planning_alarm_keys';
  static const _shownKey = 'planning_shown_thresholds';
  static const _dismissedKey = 'planning_dismissed';
  final _sources = <ChangeNotifier>[];
  final _events = <PlanningReminder>[];
  final _dismissed = <String>{};
  final _opened = <String>{};
  void _acknowledge(String identity) {
    _opened.add(identity);
    _changed();
  }

  final _armed = <String, String>{};
  final _seenWarnings = <String>{};
  int? _generation;
  PlanningReminder? _banner;
  Timer? _timer, _debounce;
  bool _visible = true, _running = false, _dirty = false, _loaded = false;

  @override
  void initState() {
    super.initState();
    if (PracticeMode.active || !StorageService().isInitialized) return;
    WidgetsBinding.instance.addObserver(this);
    NotificationService.inApp = _receive;
    _sources.addAll([
      ?context.read<CommuteProvider?>(),
      context.read<ScheduleProvider>(),
      context.read<TransactionProvider>(),
      context.read<JourneyProvider>(),
      context.read<SavingsProvider>(),
      context.read<BudgetProvider>(),
      context.read<SettingsProvider>(),
    ]);
    for (final source in _sources) {
      source.addListener(_changed);
    }
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => _refresh());
    _changed();
  }

  @override
  void dispose() {
    if (NotificationService.inApp == _receive) NotificationService.inApp = null;
    for (final source in _sources) {
      source.removeListener(_changed);
    }
    _timer?.cancel();
    _debounce?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed &&
        state != AppLifecycleState.paused) {
      return;
    }
    _visible = state == AppLifecycleState.resumed;
    _refresh();
  }

  static const _arrivalsKey = 'planning_arrivals';
  Future<void> _saveEvents(SharedPreferences prefs) async {
    await prefs.setStringList(_arrivalsKey, [
      for (final e in _events)
        jsonEncode([e.key, e.at.toIso8601String(), e.title, e.body, e.route]),
    ]);
  }

  Future<bool> _receive(
    String title,
    String body,
    String? route,
    String key,
  ) async {
    if (!mounted || PracticeMode.active) return false;
    if (_events.any(
      (e) => e.title == title && e.body == body && e.route == (route ?? ''),
    )) {
      return true;
    }
    _events.add(
      PlanningReminder(key, DateTime.now(), title, body, route ?? ''),
    );
    _changed();
    try {
      final prefs = await SharedPreferences.getInstance();
      // Merge any pending alerts from the previous session first.
      if (_loaded) await _saveEvents(prefs);
    } catch (_) {
      // Keep the event in memory if the phone cannot write preferences.
    }
    return _visible;
  }

  void _changed() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), _refresh);
  }

  Future<void> _refresh() async {
    if (!mounted || PracticeMode.active) return;
    if (_running) {
      _dirty = true;
      return;
    }
    _running = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || PracticeMode.active) return;
      final generation = context.read<ScheduleProvider>().generation;
      if (_generation != null && generation != _generation) {
        for (final e in _events) {
          await NotificationService.cancelScheduled(e.key);
        }
        _events.clear();
        await prefs.remove(_arrivalsKey);
        if (!mounted) return;
        _dismissed.clear();
        _seenWarnings.clear();
        _shown.clear();
        _loaded = false;
      }
      _generation = generation;
      if (!_loaded) {
        _dismissed.addAll(prefs.getStringList(_dismissedKey) ?? []);
        // A scheduled notification alone does not prove delivery.
        _dismissed.addAll(prefs.getStringList(_shownKey) ?? []);
        for (final key in prefs.getStringList(_armedKey) ?? []) {
          if (key.startsWith('schedule-') ||
              key.startsWith('saving-') ||
              key.startsWith('review-') ||
              key.startsWith('budget-') ||
              key.startsWith('journey_start_') ||
              key.startsWith('commute-departure-')) {
            _armed[key] = '';
          }
        }
        for (final raw
            in prefs.getStringList(_arrivalsKey) ?? const <String>[]) {
          try {
            final parts = (jsonDecode(raw) as List).cast<String>();
            if (parts.first.startsWith('arrival-') &&
                !_events.any((e) => e.key == parts.first)) {
              _events.add(
                PlanningReminder(
                  parts.first,
                  DateTime.parse(parts[1]),
                  parts[2],
                  parts[3],
                  parts[4],
                ),
              );
            }
          } catch (_) {
            /* Ignore a damaged local notification record. */
          }
        }
        _loaded = true;
        if (_events.isNotEmpty) await _saveEvents(prefs);
        if (!mounted) return;
      }
      if (_opened.isNotEmpty) {
        _events.removeWhere((e) => _opened.contains(e.key));
        _dismissed.addAll(_opened.where((k) => !k.startsWith('arrival-')));
        _opened.clear();
        await _saveEvents(prefs);
        await prefs.setStringList(
          _dismissedKey,
          _dismissed.toList().reversed.take(256).toList().reversed.toList(),
        );
        if (!mounted) return;
      }
      final now = DateTime.now();
      final journeys = context.read<JourneyProvider>();
      final obsolete = <PlanningReminder>[];
      for (final event in [..._events]) {
        final route = Uri.tryParse(event.route);
        final id = route?.host == 'journey'
            ? route?.pathSegments.firstOrNull
            : null;
        final trip = id == null ? null : journeys.getJourneyById(id);
        // Discard queued saved-place banners written by older versions.
        if ((event.route.isEmpty &&
                event.title.startsWith('You have arrived at ')) ||
            now.difference(event.at) > const Duration(days: 1) ||
            (id != null &&
                journeys.isInitialized &&
                (trip == null || trip.completed || trip.endTime != null))) {
          obsolete.add(event);
        }
        if (_visible || obsolete.contains(event)) {
          await NotificationService.cancelScheduled(event.key);
        }
      }
      if (obsolete.isNotEmpty) {
        _events.removeWhere(obsolete.contains);
        await _saveEvents(prefs);
      }
      if (!mounted || PracticeMode.active) return;
      final settings = context.read<SettingsProvider>();
      final ledger = context.read<TransactionProvider>();
      final reminders = [
        ...reviewReminders(
          now: now,
          enabledAt: settings.reviewsSince,
          calendar: settings.budgetCalendar,
          hasRecords:
              settings.reviewsSince != null &&
              ledger.isInitialized &&
              ledger.allLiveMyLedgerTransactions().isNotEmpty,
        ),
        ...planningReminders(
          now: now,
          schedules: context.read<ScheduleProvider>().schedules,
          trips: context.read<JourneyProvider>().journeys,
          goals: context.read<SavingsProvider>().goals,
          ledger: context.read<TransactionProvider>(),
          budgets: context.read<BudgetProvider>(),
        ),
        ...?context.read<CommuteProvider?>()?.departureReminders,
      ]..sort((a, b) => a.at.compareTo(b.at));
      final pending = [
        ..._events,
        ...reminders.where(
          (e) => e.pending(now) && !_dismissed.contains(e.identity),
        ),
      ];
      final next = pending.firstOrNull;
      if (_banner?.identity != next?.identity ||
          _banner?.body != next?.body ||
          _banner?.occurrence?.schedule != next?.occurrence?.schedule) {
        setState(() => _banner = next);
      }
      // Limit money alarms independently so they cannot displace trip alerts.
      final future = reminders.where((r) => r.scheduleOnDevice(now, _visible));
      final desired = {
        for (final r in future.where((r) => !r.journey).take(64)) r.key: r,
        for (final r in future.where((r) => r.journey)) r.key: r,
      };
      final before = _armed.keys.toSet();
      final savingsReady =
          context.read<SavingsProvider>().isInitialized &&
          context.read<TransactionProvider>().isInitialized;
      for (final warning in pending.where((e) => e.key.startsWith('budget-'))) {
        if (!_seenWarnings.add(warning.identity) ||
            _visible ||
            _armed.containsKey(warning.key)) {
          continue;
        }
        // A ledger write can finish after the phone is put away.
        if (await NotificationService.schedulePlan(
          warning.key,
          now.add(const Duration(seconds: 5)),
          warning.title,
          warning.body,
          warning.payload,
        )) {
          _armed[warning.key] = warning.identity;
        }
      }
      for (final key in alarmsToCancel(
        armed: before,
        reminders: reminders,
        desired: desired.keys.toSet(),
        visible: _visible,
        now: now,
      )) {
        if (!mounted || _dirty || PracticeMode.active) break;
        // Home loads sources sequentially. An empty list during startup
        // must not erase the previous session's alarms.
        if (key.startsWith('saving-') && !savingsReady) continue;
        if (key.startsWith('review-') && !ledger.isInitialized) continue;
        if (key.startsWith('commute-departure-') &&
            context.read<CommuteProvider?>()?.ready == false) {
          continue;
        }
        if (key.startsWith('journey_start_') && !journeys.isInitialized) {
          continue;
        }
        await NotificationService.cancelScheduled(key);
        _armed.remove(key);
      }
      for (final r in desired.values) {
        if (!mounted || _dirty || PracticeMode.active) break;
        final stamp = '${r.identity}:${r.title}:${r.body}';
        if (_armed[r.key] == stamp) continue;
        if (await NotificationService.schedulePlan(
          r.key,
          r.at,
          r.title,
          r.body,
          r.payload,
          journey: r.journey,
        )) {
          _armed[r.key] = stamp;
        }
      }
      if (!setEquals(before, _armed.keys.toSet()) ||
          (_armed.isNotEmpty && !prefs.containsKey(_armedKey))) {
        await prefs.setStringList(_armedKey, _armed.keys.toList());
      }
    } catch (error) {
      debugPrint('Reminder sync failed: $error');
    } finally {
      _running = false;
      if (_dirty && mounted) {
        _dirty = false;
        _changed();
      }
    }
  }

  Future<void> _dismiss(PlanningReminder r) async {
    _events.remove(r);
    if (mounted) setState(() => _banner = null);
    _dismissed.add(r.identity);
    if (r.occurrence case final item?) {
      try {
        await context.read<ScheduleProvider>().change(item, dismiss: true);
      } catch (_) {
        _dismissed.remove(r.identity);
      }
    } else if (r.key.startsWith('arrival-')) {
      await _saveEvents(await SharedPreferences.getInstance());
    } else {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _dismissedKey,
        _dismissed.toList().reversed.take(256).toList().reversed.toList(),
      );
    }
    await NotificationService.cancelScheduled(r.key);
    if (mounted) _changed();
  }

  void _open(PlanningReminder r) {
    final uri = Uri.tryParse(r.route);
    if (uri?.host == 'bills') {
      SchedulesScreen.open(context, focusKey: r.occurrence?.key);
    } else if (uri?.host == 'review') {
      ReviewsScreen.open(
        context,
        initialDate: DateTime.tryParse(uri!.pathSegments.firstOrNull ?? ''),
      );
    } else if (uri?.host == 'plan') {
      MoneyPlanScreen.open(
        context,
        tab: uri!.queryParameters.containsKey('savings') ? 1 : 0,
      );
    } else if (uri?.host == 'commutes') {
      Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) =>
              CommutesScreen(focusRouteId: uri!.pathSegments.lastOrNull),
        ),
      );
    } else if (uri?.host == 'budgets') {
      BudgetsScreen.open(context, reminder: uri);
    } else if (uri != null &&
        uri.host == 'journey' &&
        uri.pathSegments.isNotEmpty) {
      final journey = context.read<JourneyProvider>().getJourneyById(
        uri.pathSegments.first,
      );
      if (journey != null) {
        Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => JourneyDetailScreen(journey: journey),
          ),
        );
      }
    }
    if (r.occurrence == null) {
      unawaited(_dismiss(r));
    } else {
      _acknowledge(r.identity);
    }
  }

  final _shown = <String>{};
  Future<void> _rememberShown(String identity) async {
    if (!_shown.add(identity)) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || PracticeMode.active || !_shown.contains(identity)) return;
      final previous = prefs.getStringList(_shownKey) ?? const <String>[];
      await prefs.setStringList(
        _shownKey,
        {
          ...previous,
          ..._shown,
        }.toList().reversed.take(512).toList().reversed.toList(),
      );
    } catch (_) {
      _shown.remove(identity);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _banner;
    final current =
        ModalRoute.isCurrentOf(context) == true && !PracticeMode.active;
    if (current &&
        _visible &&
        r != null &&
        r.key.startsWith('budget-plan-') &&
        !_shown.contains(r.identity)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            _visible &&
            _banner?.identity == r.identity &&
            ModalRoute.of(context)?.isCurrent == true) {
          unawaited(_rememberShown(r.identity));
        }
      });
    }
    return Column(
      children: [
        Expanded(child: widget.child),
        if (r != null && current)
          Material(
            color: Theme.of(context).colorScheme.secondaryContainer,
            child: SafeArea(
              top: false,
              child: Semantics(
                liveRegion: true,
                child: ListTile(
                  title: Text(
                    r.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    r.body,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: r.route.isEmpty ? null : () => _open(r),
                  trailing: IconButton(
                    tooltip: 'Dismiss reminder',
                    onPressed: () => _dismiss(r),
                    icon: const Icon(Icons.close),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
