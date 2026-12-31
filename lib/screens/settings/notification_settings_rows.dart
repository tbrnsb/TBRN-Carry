import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';

import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/services/notification_service.dart';
import 'package:daily_companion/services/reminder_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/theme/design_roles.dart';
import 'package:daily_companion/widgets/app_switch.dart';
import 'package:daily_companion/widgets/settings_controls.dart';

class SettingsDailyReminderRow extends StatelessWidget {
  const SettingsDailyReminderRow({super.key, required this.transaction});

  /// True for the "log a transaction" reminder, false for "start a journey".
  final bool transaction;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final enabled = transaction
        ? settings.transactionReminderEnabled
        : settings.journeyReminderEnabled;
    final times = transaction
        ? settings.transactionReminderTimes
        : settings.journeyReminderTimes;
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);
    final roles = DesignRoles.of(context);
    final quiet = SettingsQuietScope.of(context);

    // THE SWITCH IS THE STATE. "Paused" under a switch that is visibly off
    // said the same thing twice, so the caption only speaks when the words add
    // something: no times set, or today's times.
    final subtitle = !enabled
        ? null
        : times.isEmpty
        ? 'No times set'
        : 'Daily at ${_timesLabel(context, times)}';
    final label = transaction ? 'Log a transaction' : 'Start a journey';

    Future<void> onSwitch(bool value) async {
      if (value) {
        final allowed = await NotificationService.ensurePermission();
        if (!context.mounted) return;
        if (!allowed) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Notifications are off. Turn them on in Alerts first.',
              ),
              behavior: SnackBarBehavior.floating,
            ),
          );
          return;
        }
      }
      if (transaction) {
        await settings.setTransactionReminder(enabled: value);
      } else {
        await settings.setJourneyReminder(enabled: value);
      }
      await ReminderService.sync(settings);
    }

    final labelStyle = quiet
        ? TextStyle(
            fontFamily: 'Bricolage',
            fontSize: 16,
            fontWeight: FontWeight.w500,
            fontVariations: const [FontVariation('wght', 500)],
            color: roles.text,
          )
        : AppType.body(scheme);
    final subtitleStyle = quiet
        ? TextStyle(
            fontFamily: 'Bricolage',
            fontSize: 13,
            fontWeight: FontWeight.w500,
            fontVariations: const [FontVariation('wght', 500)],
            color: roles.sub,
          )
        : AppType.meta(scheme);

    return Semantics(
      container: true,
      button: true,
      toggled: enabled,
      label: '$label, currently ${enabled ? 'on' : 'off'}',
      child: InkWell(
        key: ValueKey(
          transaction ? 'reminder-transaction' : 'reminder-journey',
        ),
        onTap: () => _openTimes(context, settings, transaction),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: quiet ? (subtitle != null ? 56 : 52) : 0,
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: quiet ? 0 : AppSpacing.md,
              vertical: quiet ? 0 : AppSpacing.xxs,
            ),
            child: Row(
              crossAxisAlignment: quiet
                  ? CrossAxisAlignment.center
                  : CrossAxisAlignment.start,
              children: [
                if (!quiet) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(
                      transaction
                          ? Icons.receipt_long_rounded
                          : Icons.route_rounded,
                      color: tokens.textSecondary,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                ],
                Expanded(
                  flex: 2,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (quiet)
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(label, maxLines: 1, style: labelStyle),
                        )
                      else
                        Text(label, style: labelStyle),
                      if (subtitle != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: quiet
                              ? FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    subtitle,
                                    maxLines: 1,
                                    style: subtitleStyle,
                                  ),
                                )
                              : Text(subtitle, style: subtitleStyle),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                // The same switch the Appearance rows use: Material's M3
                // switch changes thumb size with its state, so a screen with
                // both would show two switch styles. The row's Semantics is
                // the one announcement, so this adds none of its own.
                AppSwitch(
                  value: enabled,
                  onChanged: onSwitch,
                  excludeSemantics: true,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _timesLabel(BuildContext context, List<int> times) {
    final localizations = MaterialLocalizations.of(context);
    final always24 = MediaQuery.alwaysUse24HourFormatOf(context);
    String format(int minutes) => localizations.formatTimeOfDay(
      TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
      alwaysUse24HourFormat: always24,
    );

    if (times.length <= 2) {
      return times.map(format).join(', ');
    }
    return '${format(times.first)} +${times.length - 1} more';
  }

  static Future<void> _openTimes(
    BuildContext context,
    SettingsProvider settings,
    bool transaction,
  ) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ReminderTimesSheet(transaction: transaction),
    );
  }
}

class _ReminderTimesSheet extends StatelessWidget {
  const _ReminderTimesSheet({required this.transaction});

  final bool transaction;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final times = transaction
        ? settings.transactionReminderTimes
        : settings.journeyReminderTimes;
    final theme = Theme.of(context);

    Future<void> add() async {
      final picked = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.now(),
      );
      if (picked == null) return;
      final minutes = picked.hour * 60 + picked.minute;
      if (transaction) {
        await settings.addTransactionReminderTime(minutes);
      } else {
        await settings.addJourneyReminderTime(minutes);
      }
      await ReminderService.sync(settings);
    }

    Future<void> remove(int minutes) async {
      if (transaction) {
        await settings.removeTransactionReminderTime(minutes);
      } else {
        await settings.removeJourneyReminderTime(minutes);
      }
      await ReminderService.sync(settings);
    }

    final localizations = MaterialLocalizations.of(context);
    final always24 = MediaQuery.alwaysUse24HourFormatOf(context);
    String format(int minutes) => localizations.formatTimeOfDay(
      TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
      alwaysUse24HourFormat: always24,
    );

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                0,
                AppSpacing.md,
                AppSpacing.xs,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    transaction ? 'Transaction reminders' : 'Journey reminders',
                    style: theme.textTheme.titleLarge,
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  if (times.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(AppSpacing.md),
                      child: Text('No times yet. Add one below.'),
                    ),
                  for (final minutes in times)
                    ListTile(
                      title: Text(format(minutes)),
                      trailing: IconButton(
                        tooltip: 'Remove this time',
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => remove(minutes),
                      ),
                    ),
                  ListTile(
                    key: const ValueKey('reminder-add-time'),
                    leading: const Icon(Icons.add_alarm_rounded),
                    title: const Text('Add a time'),
                    onTap: add,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Done'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The "can alerts appear at all?" row.
///
/// Why this exists: every alert control in the app — the per-place "Notify
/// when I arrive" switch, the trip reminders — is silently void while the
/// system permission is off, and no screen said so. The user's evidence was a
/// toggle reading ON and a phone showing nothing.
///
/// It is a row, not a nav row and not a dropdown: it opens neither an in-app
/// screen nor a sheet of choices, so it has neither a chevron nor an expand
/// caret — those two marks mean "there is more of this app behind me" on this
/// page, and this row leads out to system Settings or puts a system prompt on
/// screen.
class SettingsNotificationsRow extends StatefulWidget {
  const SettingsNotificationsRow({super.key});

  /// Reads permission without prompting. Null means the system did not answer.
  static Future<bool?> readEnabled() => _NotificationsRowState._bounded(
    NotificationService.notificationsEnabled(),
  );

  @override
  State<SettingsNotificationsRow> createState() => _NotificationsRowState();
}

class _NotificationsRowState extends State<SettingsNotificationsRow> {
  /// How long the row waits for the phone before it gives up.
  ///
  /// Long enough that a busy phone is not mistaken for a hang, short enough
  /// that "Checking…" is a moment rather than a state the row sits on. Both
  /// reads go out TOGETHER and each is bounded by this one deadline, so the
  /// row waits at most this long — not this twice over, which is what two
  /// sequential bounded reads cost.
  static const Duration _readTimeout = Duration(seconds: 4);

  /// What the phone says: the answer, or null when there is not one.
  ///
  /// Null covers two very different things and [_gaveUp] is what tells them
  /// apart. While a read is genuinely outstanding the row says "Checking…";
  /// once a read has given up the row says "Unknown" and offers the retry,
  /// because a read that never came back has read nothing and may not claim
  /// "Off" — that was the defect: an unknown painted as Off, in the error
  /// colour, with nothing able to re-read it.
  bool? _enabled;

  /// Whether the last read gave up rather than still being in flight.
  ///
  /// True exactly when [_enabled] is null after the deadline passed or the
  /// channel threw, which is what turns "Checking…" into "Unknown" and turns
  /// the tap into a re-read.
  bool _gaveUp = false;

  /// Whether the system prompt has been answered before. Decides between
  /// asking and sending the user to Settings — see
  /// [NotificationService.hasAskedPermission].
  bool _asked = false;

  bool _busy = false;

  /// Serial number of the newest read.
  ///
  /// A read started at startup that is still outstanding when the user taps
  /// would otherwise land LATER than the answer the tap just fetched and
  /// overwrite it with its own stale "Unknown". Only the newest read writes.
  int _readGeneration = 0;

  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refresh);
    _refresh();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  /// One read of the phone, with a deadline on it.
  ///
  /// Every path here crosses a platform channel, and a channel that never
  /// answers — a stalled method channel, a plugin race at startup — left this
  /// row on "Checking…" for as long as the screen stayed up, with no retry and
  /// nothing on it to tap. So the wait is bounded, and what comes back when it
  /// expires is NULL, not false: false is a claim — "the permission is off" —
  /// and nothing here was able to check it. The row paints null as an honest
  /// unknown with its own way out.
  static Future<bool?> _bounded(Future<bool> read) async {
    try {
      return await read.timeout(_readTimeout);
    } catch (_) {
      // Includes the timeout itself.
      return null;
    }
  }

  Future<void> _refresh() async {
    final generation = ++_readGeneration;
    // Both reads go out together, each bounded by the SAME deadline, so
    // "Checking…" lasts [_readTimeout] at most rather than twice it. They are
    // still bounded separately: the permission history lands even when it is
    // the state read that has stalled. A false "asked" is the safe direction
    // to be wrong in — the tap then tries the prompt once more, and a request
    // Android decides to swallow simply answers false.
    final answers = await Future.wait<bool?>([
      SettingsNotificationsRow.readEnabled(),
      _bounded(NotificationService.hasAskedPermission()),
    ]);
    if (!mounted || generation != _readGeneration) return;
    setState(() {
      _enabled = answers[0];
      _gaveUp = answers[0] == null;
      _asked = answers[1] ?? false;
    });
  }

  /// One tap, three possible answers.
  ///
  /// Nothing could be read: this is the retry. Re-read, and only re-read —
  /// acting on a state nobody knows would mean prompting on a guess, and the
  /// prompt is one-shot.
  ///
  /// Not asked yet: the prompt can still be put on screen, so ask. Asked
  /// already: Android swallows a second request, so the switch in system
  /// Settings is the only route left — one app's page deep, since nothing in
  /// pubspec opens the notifications sub-page directly and none may be added.
  Future<void> _onTap() async {
    if (_busy || (!_gaveUp && _enabled != false)) return;
    setState(() => _busy = true);
    final retry = _gaveUp;
    if (!retry) {
      try {
        // Bounded, like the read above: `_busy` is what disables this row, and
        // a call that never returns would leave it un-tappable for the rest of
        // the screen's life.
        if (_asked) {
          await Geolocator.openAppSettings().timeout(_readTimeout);
        } else {
          await NotificationService.ensurePermission().timeout(_readTimeout);
        }
      } catch (_) {
        // Neither a permission prompt nor a Settings intent is allowed to take
        // the tap down: the row keeps reporting whatever it could read.
      }
    }
    await _refresh();
    if (!mounted) return;
    setState(() => _busy = false);
  }

  String get _state {
    if (_busy) return 'Checking…';
    if (_enabled == null) return _gaveUp ? 'Unknown' : 'Checking…';
    return _enabled! ? 'On' : 'Off';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = DesignRoles.of(context);
    final quiet = SettingsQuietScope.of(context);
    final action = _gaveUp
        ? 'Check again'
        : _enabled != false
        ? null
        : _asked
        ? 'Open phone settings'
        : 'Allow notifications';
    final canAct = action != null && !_busy;
    final status = Text(
      _state,
      key: const ValueKey('settings-notifications-state'),
      textAlign: TextAlign.end,
      style: AppType.body(scheme).copyWith(
        color: _busy || _enabled == null
            ? roles.sub
            : _enabled!
            ? roles.text
            : scheme.error,
        fontWeight: FontWeight.w500,
      ),
    );
    return MergeSemantics(
      child: Semantics(
        liveRegion: true,
        button: canAct,
        child: InkWell(
          key: const ValueKey('settings-row-notifications'),
          onTap: canAct ? _onTap : null,
          borderRadius: AppRadii.controlRadius,
          child: Container(
            constraints: const BoxConstraints(minHeight: 52),
            padding: EdgeInsetsDirectional.fromSTEB(
              quiet ? 0 : AppSpacing.md,
              8,
              (quiet ? 0 : AppSpacing.md) + AppSpacing.xs + 20,
              8,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    if (!quiet) ...[
                      Icon(
                        Icons.notifications_rounded,
                        size: 20,
                        color: roles.sub,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                    ],
                    Expanded(
                      child: Text(
                        'Notification permission',
                        style: AppType.body(scheme).copyWith(
                          fontWeight: FontWeight.w500,
                          color: roles.text,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    status,
                  ],
                ),
                if (_enabled == false)
                  Padding(
                    padding: EdgeInsetsDirectional.only(
                      start: quiet ? 0 : 28,
                      top: 4,
                    ),
                    child: Text(
                      'Reminders are paused on this phone.',
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: roles.sub),
                    ),
                  ),
                if (action != null)
                  Padding(
                    padding: EdgeInsetsDirectional.only(
                      start: quiet ? 0 : 28,
                      top: 4,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          _gaveUp
                              ? Icons.refresh_rounded
                              : _asked
                              ? Icons.open_in_new_rounded
                              : Icons.notifications_active_outlined,
                          size: 16,
                          color: canAct ? roles.primary : roles.sub,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            action,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: canAct ? roles.primary : roles.sub,
                                ),
                          ),
                        ),
                      ],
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

class WeeklyReminderRow extends StatelessWidget {
  const WeeklyReminderRow(this.name, {super.key});
  final String name;
  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    return SettingsSwitchRow(
      label: name,
      supporting: name == 'Midweek plan'
          ? 'Check spending groups on Wednesdays at 6 pm.'
          : 'Review bills on Fridays at 6 pm.',
      value: settings.weeklyEnabled(name),
      onChanged: (v) async {
        if (v && !await NotificationService.ensurePermission()) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Allow notifications in Alerts first.'),
              ),
            );
          }
          return;
        }
        await settings.setWeekly(name, v);
        await ReminderService.syncWeekly(settings);
      },
    );
  }
}
