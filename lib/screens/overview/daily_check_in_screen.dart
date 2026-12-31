import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../services/app_haptics.dart';
import '../../services/daily_check_in_store.dart';
import '../../theme/app_theme.dart';
import '../../theme/design_roles.dart';
import '../../tutorial/practice_mode.dart';
import '../../utils/civil_calendar.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_section.dart';
import '../../widgets/edition.dart';
import 'daily_check_in_share.dart';

class DailyCheckInScreen extends StatefulWidget {
  const DailyCheckInScreen({super.key, required this.store, required this.day});

  final DailyCheckInStore store;
  final ValueListenable<DateTime> day;

  static Future<void> open(
    BuildContext context, {
    required DailyCheckInStore store,
    required ValueListenable<DateTime> day,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => DailyCheckInScreen(store: store, day: day),
    ),
  );

  @override
  State<DailyCheckInScreen> createState() => _DailyCheckInScreenState();
}

class _DailyCheckInScreenState extends State<DailyCheckInScreen> {
  bool _saving = false;
  String? _error;
  int? _celebrate;

  /// Announce a successful check-in once, on its civil day.
  DateTime? _confirmedDay;

  Future<void> _checkIn() async {
    if (_saving || PracticeMode.active) return;
    final now = clock.now();
    final before = widget.store.read(now).earnedMilestone;
    setState(() {
      _saving = true;
      _error = null;
      _celebrate = null;
    });
    try {
      final saved = await widget.store.checkIn(now);
      if (!mounted) return;
      final after = widget.store.read(now).earnedMilestone;
      if (saved) {
        AppHaptics.success();
        _confirmedDay = DateUtils.dateOnly(now);
      }
      if (saved && before != after) _celebrate = after;
    } catch (_) {
      AppHaptics.error();
      _error = 'Couldn’t save your check-in. Try again.';
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = DesignRoles.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Daily check-in')),
      body: SafeArea(
        child: ValueListenableBuilder<DateTime>(
          valueListenable: widget.day,
          builder: (context, day, _) {
            final progress = widget.store.read(day);
            final earned = progress.earnedMilestone;
            final next = progress.nextMilestone;
            final streak = progress.currentStreak;
            final total = progress.totalDays;
            final week = <Widget>[
              for (var ago = 6; ago >= 0; ago--)
                _WeekDay(
                  day: shiftDay(day, -ago),
                  isToday: ago == 0,
                  checked: progress.days.contains(progress.today - ago),
                ),
            ];
            final today = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  container: true,
                  liveRegion:
                      _confirmedDay != null &&
                      DateUtils.isSameDay(_confirmedDay, day),
                  child: progress.checkedInToday
                      ? Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.check_circle_rounded,
                              size: 20,
                              color: roles.primary,
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                'Checked in today',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                          ],
                        )
                      : AppButton.primary(
                          key: const ValueKey('check-in-today'),
                          label: _saving ? 'Saving…' : 'Check in today',
                          onPressed: _saving || PracticeMode.active
                              ? null
                              : _checkIn,
                        ),
                ),
                if (_error case final message?)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        message,
                        style: TextStyle(color: scheme.error),
                      ),
                    ),
                  ),
              ],
            );
            final milestones = AppSection(
              title: 'Milestones',
              children: [
                Divider(height: 1, thickness: 1, color: roles.line),
                if (earned != null)
                  _Milestone(
                    key: ValueKey(earned),
                    days: earned,
                    celebrate: earned == _celebrate,
                  ),
                if (next != null)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    minTileHeight: 48,
                    leading: const Icon(Icons.flag_outlined),
                    title: Text('Next milestone · $next days in a row'),
                  ),
              ],
            );
            return ListView(
              padding: AppSpacing.screenPadding,
              children: [
                if (isDaypass) ...[
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppTheme.banner(context),
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.local_fire_department_rounded,
                              color: Color(0xffffd36d),
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                displayDay(
                                  day,
                                  DateFormat('EEEE, MMM d'),
                                  year: false,
                                ),
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(color: Colors.white),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        if (streak == 0) ...[
                          Text(
                            total == 0
                                ? 'Start your streak'
                                : 'Start a new streak',
                            style: Theme.of(context).textTheme.headlineMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                  height: 1.1,
                                ),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Check in to make today day 1. Days without spending count too.',
                            style: TextStyle(color: Colors.white),
                          ),
                        ] else
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Flexible(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    '$streak',
                                    style: AppType.cardFigure(scheme).copyWith(
                                      color: Colors.white,
                                      height: 1,
                                      fontSize: 56,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                flex: 2,
                                child: Text(
                                  streak == 1
                                      ? 'day checked in'
                                      : 'days in a row',
                                  style: Theme.of(context).textTheme.titleLarge
                                      ?.copyWith(color: Colors.white),
                                ),
                              ),
                            ],
                          ),
                        if (total > 0 && total != streak) ...[
                          const SizedBox(height: 8),
                          Text(
                            '$total ${total == 1 ? 'check-in' : 'check-ins'} · Best streak ${progress.bestStreak} ${progress.bestStreak == 1 ? 'day' : 'days'}',
                            style: const TextStyle(color: Colors.white),
                          ),
                        ],
                        const Divider(height: 28, color: Colors.white54),
                        const Text(
                          'Last 7 days',
                          style: TextStyle(color: Colors.white),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            for (final item in week) Expanded(child: item),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  today,
                ] else ...[
                  Text(
                    displayDay(day, DateFormat('EEE, MMM d'), year: false),
                    style: AppType.meta(scheme),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'Daily record',
                    style: Theme.of(context).textTheme.headlineMedium
                        ?.copyWith(fontFamily: 'serif'),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '$total check-ins · Current streak $streak · Best streak ${progress.bestStreak}',
                    style: AppType.meta(scheme),
                  ),
                  const SizedBox(height: 12),
                  today,
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    'Last 7 days',
                    style: AppType.screenTitleOf(context)
                        .copyWith(fontFamily: 'serif'),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  ...week,
                  const SizedBox(height: AppSpacing.md),
                ],
                if (!isDaypass && total == 0) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'Check in after a look at your day. Days without spending count too.',
                    style: AppType.body(scheme),
                  ),
                ],
                const SizedBox(height: AppSpacing.lg),
                if (isDaypass) milestones,
                if (progress.totalDays > 0 && !PracticeMode.active) ...[
                  const SizedBox(height: AppSpacing.md),
                  AppButton.secondary(
                    key: const ValueKey('check-in-share-preview'),
                    label: 'Preview image',
                    icon: Icons.image_outlined,
                    onPressed: () => DailyCheckInShare.open(
                      context,
                      summary: progress.shareSummary,
                    ),
                  ),
                ],
                if (!isDaypass) ...[
                  const SizedBox(height: AppSpacing.lg),
                  milestones,
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _WeekDay extends StatelessWidget {
  const _WeekDay({
    required this.day,
    required this.isToday,
    required this.checked,
  });

  final DateTime day;
  final bool isToday;
  final bool checked;

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);
    final scheme = Theme.of(context).colorScheme;
    if (!isDaypass) {
      return Column(
        children: [
          Divider(height: 1, color: roles.line),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    isToday
                        ? 'Today'
                        : displayDay(
                            day,
                            DateFormat('EEEE, MMM d'),
                            year: false,
                          ),
                  ),
                ),
                Icon(
                  checked
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  size: 18,
                  color: checked ? roles.primary : roles.sub,
                  semanticLabel: checked ? 'Checked in' : 'No check-in',
                ),
              ],
            ),
          ),
        ],
      );
    }
    return Semantics(
      label:
          '${isToday ? 'Today' : displayDay(day, DateFormat('EEEE, MMM d'), year: false)}, ${checked ? 'checked in' : 'no check-in'}',
      excludeSemantics: true,
      child: Column(
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: checked ? const Color(0xffffdc78) : null,
              border: Border.all(
                color: checked || isToday
                    ? const Color(0xffffdc78)
                    : Colors.white54,
                width: isToday ? 2 : 1,
              ),
            ),
            child: checked
                ? const Icon(
                    Icons.check_rounded,
                    size: 18,
                    color: Color(0xff103438),
                  )
                : null,
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            '${CivilCalendar.display.parts(day).day}',
            style: (isToday ? AppType.label(scheme) : AppType.meta(scheme))
                .copyWith(color: Colors.white),
          ),
        ],
      ),
    );
  }
}

class _Milestone extends StatelessWidget {
  const _Milestone({super.key, required this.days, required this.celebrate});

  final int days;
  final bool celebrate;

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);
    final seal = Icon(Icons.verified_outlined, color: roles.green);
    return Semantics(
      liveRegion: celebrate,
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        minTileHeight: 48,
        leading: celebrate && AppMotion.enabled(context)
            ? TweenAnimationBuilder<double>(
                key: const ValueKey('check-in-milestone-motion'),
                tween: Tween(begin: 0.7, end: 1),
                duration: AppMotion.medium,
                curve: Curves.easeOutCubic,
                builder: (context, value, child) =>
                    Transform.scale(scale: value, child: child),
                child: seal,
              )
            : seal,
        title: Text('$days days in a row · Milestone reached'),
      ),
    );
  }
}
