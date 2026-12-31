import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/calendar_event.dart';
import '../../models/index.dart';
import '../../models/schedule.dart';
import '../../services/app_haptics.dart';
import '../../services/daily_check_in_store.dart';
import '../../theme/app_theme.dart';
import '../../theme/design_roles.dart';
import '../../tutorial/practice_mode.dart';
import '../../utils/civil_calendar.dart';
import '../../utils/format.dart';
import '../schedules_screen.dart';
import '../../providers/schedule_provider.dart';
import '../../providers/settings_provider.dart';

import 'package:provider/provider.dart';

import 'daily_check_in_screen.dart';

class OverviewToday extends StatelessWidget {
  const OverviewToday({
    super.key,
    required this.now,
    required this.transactionCount,
    required this.payments,
    required this.checklists,
    required this.runningJourney,
    required this.upcomingJourney,
    required this.onOpenToday,
    required this.onOpenJourney,
    required this.onOpenPack,
    required this.onOpenPayment,
  });

  final DateTime now;
  final int? transactionCount;
  final List<Occurrence> payments;
  final List<Checklist> checklists;
  final Journey? runningJourney;
  final Journey? upcomingJourney;
  final VoidCallback onOpenToday;
  final ValueChanged<Journey> onOpenJourney;
  final ValueChanged<Checklist> onOpenPack;
  final ValueChanged<Occurrence> onOpenPayment;

  @override
  Widget build(BuildContext context) {
    final today = dayOnly(now);
    final icons = context.watch<SettingsProvider?>();
    // A repayment is not a bill and a collection is not a payday. Neither
    // should disappear behind an earlier recurring payment in the agenda.
    final recurring = payments.where((e) => !e.schedule.debt && !e.handled);
    final bills = recurring.where((entry) => !entry.schedule.payday).toList();
    final paydays = recurring.where((entry) => entry.schedule.payday).toList();
    final debts = payments.where((e) => e.schedule.debt && !e.handled);
    final due = debts.where((e) => !e.due.isAfter(today));
    final future = debts.where((e) => e.due.isAfter(today));

    final rows = [
      for (final item in due)
        _debt(item, today, icons?.eventIcon(CalendarEvent.debt)),
      if (bills.isNotEmpty && !bills.first.due.isAfter(today))
        _payment(bills, today),
      if (paydays.isNotEmpty && !paydays.first.due.isAfter(today))
        _payment(paydays, today, icons?.eventIcon(CalendarEvent.payday)),
      OverviewActionRow(
        key: const ValueKey('overview-today-ledger'),
        icon: Icons.receipt_long_outlined,
        title: 'Today’s ledger',
        detail: switch (transactionCount) {
          null => null,
          0 => 'No entries yet',
          1 => '1 entry',
          final count => '$count entries',
        },
        onTap: onOpenToday,
      ),
      if (upcomingJourney case final trip? when runningJourney != null)
        OverviewActionRow(
          key: const ValueKey('overview-next-journey'),
          icon: Icons.route_outlined,
          title: trip.title,
          detail: 'Starts ${_departure(trip, today)}',
          onTap: () => onOpenJourney(trip),
        ),
      if (runningJourney case final trip?)
        ..._packRows(
          checklists.where((pack) => pack.journeyId == trip.id),
          key: const ValueKey('overview-pack'),
          description: 'Current journey',
        ),
      if (upcomingJourney case final trip?)
        ..._packRows(
          checklists.where((pack) => pack.journeyId == trip.id),
          key: ValueKey(
            runningJourney == null ? 'overview-pack' : 'overview-next-pack',
          ),
          description: 'Upcoming journey',
        ),
      ..._packRows(
        checklists.where(
          (pack) => pack.isEverydayEssentials && pack.journeyId == null,
        ),
        key: ValueKey(
          runningJourney == null && upcomingJourney == null
              ? 'overview-pack'
              : 'overview-everyday-pack',
        ),
        description: 'Everyday',
      ),
      if (due.isEmpty && future.isNotEmpty)
        _debt(future.first, today, icons?.eventIcon(CalendarEvent.debt)),
      if (bills.isNotEmpty && bills.first.due.isAfter(today))
        _payment(bills, today),
      if (paydays.isNotEmpty && paydays.first.due.isAfter(today))
        _payment(paydays, today, icons?.eventIcon(CalendarEvent.payday)),
    ];

    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text('Agenda', style: AppType.screenTitleOf(context)),
              ),
            ),
            if (context.watch<ScheduleProvider?>() != null)
              TextButton(
                onPressed: () => SchedulesScreen.open(context, date: today),
                child: const Text('Bills & paydays'),
              ),
          ],
        ),
        for (final row in rows) ...[
          Divider(height: 1, color: scheme.outlineVariant),
          row,
        ],
      ],
    );
  }

  OverviewActionRow _debt(Occurrence item, DateTime today, IconData? icon) {
    final s = item.schedule;
    return OverviewActionRow(
      key: ValueKey('overview-debt-${item.key}'),
      icon: icon ?? Icons.handshake_outlined,
      title: s.payday ? 'Collect from ${s.name}' : 'Repay ${s.name}',
      detail: [
        if (item.due.isBefore(today))
          'Overdue since ${AppFormat.shortDate(item.due)}'
        else if (item.due == today)
          'Due today'
        else
          'Due ${AppFormat.shortDate(item.due)}',
        AppFormat.money(
          s.currency.fromMinorUnits(item.minor),
          symbol: s.currency.symbol,
        ),
      ].join(' · '),
      onTap: () => onOpenPayment(item),
    );
  }

  OverviewActionRow _payment(
    List<Occurrence> payments,
    DateTime today, [
    IconData? icon,
  ]) {
    final next = payments.first;
    final payday = next.schedule.payday;
    final when = next.due.isBefore(today)
        ? 'Overdue since ${AppFormat.shortDate(next.due)}'
        : next.due == today
        ? 'Due today'
        : 'Due ${AppFormat.shortDate(next.due)}';
    final isFuture = next.due.isAfter(today);
    final remaining = isFuture
        ? payments.length - 1
        : payments.skip(1).where((entry) => !entry.due.isAfter(today)).length;
    return OverviewActionRow(
      key: ValueKey(payday ? 'overview-next-payday' : 'overview-next-bill'),
      icon: payday ? icon ?? Icons.payments_rounded : Icons.event_note,
      title: next.schedule.name,
      detail: [
        if (payday) 'Payday',
        when,
        AppFormat.money(
          next.schedule.currency.fromMinorUnits(next.minor),
          symbol: next.schedule.currency.symbol,
        ),
        if (remaining > 0)
          isFuture ? '$remaining more this period' : '$remaining more due',
      ].join(' · '),
      onTap: () => onOpenPayment(next),
    );
  }

  Iterable<OverviewActionRow> _packRows(
    Iterable<Checklist> candidates, {
    required Key key,
    required String description,
  }) sync* {
    for (final pack in candidates) {
      if (pack.isPreset) continue;
      final left = pack.progressItems.where((item) => !item.isChecked).length;
      if (left == 0) continue;
      yield OverviewActionRow(
        key: key,
        icon: Icons.checklist_rounded,
        title: pack.name,
        detail: '$description · $left left to pack',
        onTap: () => onOpenPack(pack),
      );
      return;
    }
  }

  String _departure(Journey trip, DateTime today) {
    final local = trip.startTime.toLocal();
    final time = DateFormat.jm().format(local);
    final date = dayOnly(local);
    if (date == today) return 'today at $time';
    if (date == shiftDay(today, 1)) return 'tomorrow at $time';
    return '${AppFormat.shortDate(date)}, $time';
  }
}

class OverviewActionRow extends StatelessWidget {
  const OverviewActionRow({
    super.key,
    required this.icon,
    required this.title,
    required this.detail,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String? detail;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = DesignRoles.of(context);
    final titleText = Text(
      title,
      style: AppType.rowTitle(scheme).copyWith(color: roles.text),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
    final chevron = Icon(
      Icons.chevron_right_rounded,
      size: 20,
      color: roles.sub,
    );
    final tap = onTap;
    return ListTile(
      onTap: tap == null
          ? null
          : () {
              AppHaptics.tap();
              tap();
            },
      contentPadding: const EdgeInsetsDirectional.only(end: AppSpacing.xs),
      minTileHeight: 48,
      minLeadingWidth: 24,
      horizontalTitleGap: AppSpacing.sm,
      leading: Icon(icon, size: 22, color: scheme.primary),
      title: titleText,
      subtitle: detail == null
          ? null
          : Text(
              detail!,
              style: AppType.meta(scheme).copyWith(color: roles.sub),
            ),
      trailing: onTap == null ? null : chevron,
    );
  }
}

class DailyCheckInButton extends StatefulWidget {
  const DailyCheckInButton({super.key, required this.now, required this.day});

  final DateTime now;
  final ValueListenable<DateTime> day;

  @override
  State<DailyCheckInButton> createState() => _DailyCheckInButtonState();
}

class _DailyCheckInButtonState extends State<DailyCheckInButton> {
  Future<DailyCheckInStore> _store = SharedPreferences.getInstance().then(
    DailyCheckInStore.new,
  );

  void _retry() => setState(() {
    _store = SharedPreferences.getInstance().then(DailyCheckInStore.new);
  });

  Future<void> _open(DailyCheckInStore store) async {
    await DailyCheckInScreen.open(context, store: store, day: widget.day);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (PracticeMode.active) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return FutureBuilder<DailyCheckInStore>(
      future: _store,
      builder: (context, snapshot) => ValueListenableBuilder<int>(
        valueListenable: DailyCheckInStore.revision,
        builder: (context, _, child) {
          final store = snapshot.data;
          final progress = store?.read(widget.now);
          final streak = progress?.currentStreak ?? 0;
          final checked = progress?.checkedInToday ?? false;
          final label = snapshot.hasError
              ? 'Check-ins unavailable. Try again'
              : [
                  checked ? 'Checked in today' : 'Daily check-in',
                  if (streak > 0) '$streak-day streak',
                ].join(', ');
          return Tooltip(
            message: label,
            child: TextButton(
              key: const ValueKey('overview-check-in'),
              onPressed: snapshot.hasError
                  ? _retry
                  : store == null
                  ? null
                  : () => _open(store),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                minimumSize: const Size(48, 48),
              ),
              child: ExcludeSemantics(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      snapshot.hasError
                          ? Icons.refresh_rounded
                          : Icons.local_fire_department_rounded,
                      size: 24,
                      color: scheme.brightness == Brightness.dark
                          ? const Color(0xffffbc79)
                          : const Color(0xffbc4316),
                    ),
                    if (streak > 0) ...[
                      const SizedBox(width: 4),
                      Text(
                        streak.toString(),
                        style: AppType.label(scheme)
                            .copyWith(color: scheme.onPrimaryContainer),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
