import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../services/app_haptics.dart';
import '../../theme/app_theme.dart';
import '../../utils/civil_calendar.dart';

/// A contact sheet of nearby days. A dot represents a real ledger entry.
/// Reduce the number of frames before reducing their tap area or text size.
class DayStrip extends StatelessWidget {
  const DayStrip({
    super.key,
    required this.today,
    this.offset = 0,
    this.onBand = false,
    required this.entries,
    required this.open,
  });
  final DateTime today;
  final int offset;
  final bool onBand;

  static int countFor(BuildContext context, double width) {
    final cell = (MediaQuery.textScalerOf(context).scale(12) * 3 + 10).clamp(
      48.0,
      110.0,
    );
    return (width / cell).floor().clamp(2, 7);
  }

  final Set<DateTime> entries;
  final ValueChanged<DateTime> open;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final calendar = CivilCalendar.display;
    final weekday = DateFormat('EEE');

    return LayoutBuilder(
      builder: (context, box) {
        final count = countFor(context, box.maxWidth);
        final past = (count - 1) * 2 ~/ 3;
        return Row(
          children: [
            for (int i = 0; i < count; i++)
              Expanded(
                child: Builder(
                  builder: (context) {
                    final day = shiftDay(today, offset + i - past);
                    final current = offset + i == past;
                    final active = entries.contains(day);
                    final ink = onBand
                        ? (current
                              ? scheme.onPrimaryContainer
                              : scheme.onPrimary)
                        : current
                        ? scheme.onPrimary
                        : scheme.onSurface;
                    final date = calendar.format(day);
                    return Semantics(
                      label: [
                        if (current) 'Today',
                        weekday.format(day),
                        date,
                        if (active) 'Ledger entries',
                      ].join(', '),
                      button: true,
                      selected: current,
                      child: Material(
                        color: current
                            ? (onBand
                                  ? scheme.primaryContainer
                                  : scheme.primary)
                            : Colors.transparent,
                        borderRadius: AppRadii.controlRadius,
                        child: InkWell(
                          key: ValueKey('overview-day-${offset + i - past}'),
                          borderRadius: AppRadii.controlRadius,
                          onTap: () {
                            AppHaptics.tap();
                            open(day);
                          },
                          child: ExcludeSemantics(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 7),
                              child: Column(
                                children: [
                                  Text(
                                    weekday.format(day),
                                    style: AppType.label(scheme).copyWith(
                                      fontSize: 12,
                                      color: current || onBand
                                          ? ink
                                          : scheme.onSurfaceVariant,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    '${calendar.parts(day).day}',
                                    style: AppType.rowTitle(scheme)
                                        .copyWith(color: ink, fontSize: 18),
                                  ),
                                  const SizedBox(height: 4),
                                  SizedBox.square(
                                    dimension: 5,
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: active
                                            ? (current || onBand
                                                  ? ink
                                                  : scheme.primary)
                                            : Colors.transparent,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        );
      },
    );
  }
}
