import 'package:flutter/material.dart';

import '../utils/civil_calendar.dart';

Future<DateTime?> pickCivilDate({
  required BuildContext context,
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
  String? helpText,
  CivilCalendar? calendar,
}) {
  final first = dayOnly(firstDate), last = dayOnly(lastDate);
  var selected = dayOnly(initialDate);
  if (selected.isBefore(first)) selected = first;
  if (selected.isAfter(last)) selected = last;
  if ((calendar ?? CivilCalendar.display) == CivilCalendar.ad) {
    return showDatePicker(
      context: context,
      initialDate: selected,
      firstDate: first,
      lastDate: last,
      helpText: helpText,
    );
  }
  return showDialog<DateTime>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, refresh) => AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 20),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        scrollable: true,
        title: Text(helpText ?? 'Choose date'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                CivilCalendar.bs.format(selected),
                style: Theme.of(ctx).textTheme.titleLarge,
              ),
              Text(CivilCalendar.ad.format(selected)),
              NepaliPicker(
                initial: selected,
                first: first,
                last: last,
                onSelected: (day) => refresh(() => selected = day),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, selected),
            child: const Text('OK'),
          ),
        ],
      ),
    ),
  );
}

class NepaliPicker extends StatefulWidget {
  const NepaliPicker({
    super.key,
    required this.initial,
    required this.first,
    required this.last,
    required this.onSelected,
  });
  final DateTime initial, first, last;
  final ValueChanged<DateTime> onSelected;
  @override
  State<NepaliPicker> createState() => _NepaliPickerState();
}

class _NepaliPickerState extends State<NepaliPicker> {
  static const bs = CivilCalendar.bs;
  late DateTime month = bs.window(widget.initial).start;
  @override
  Widget build(BuildContext context) {
    final end = bs.window(month).end;
    final offset = month.weekday % 7;
    final count = daysBetween(month, end);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'Previous month',
              onPressed: month.isAfter(dayOnly(widget.first))
                  ? () => setState(() => month = bs.addMonths(month, -1))
                  : null,
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(child: Text(bs.title(month), textAlign: TextAlign.center)),
            IconButton(
              tooltip: 'Next month',
              onPressed: end.isAfter(widget.last)
                  ? null
                  : () => setState(() => month = end),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        Row(
          children: [
            for (final label in 'SMTWTFS'.split(''))
              Expanded(child: Center(child: Text(label))),
          ],
        ),
        for (var r = 0; r < (offset + count + 6) ~/ 7; r++)
          Row(
            children: [
              for (var c = 0; c < 7; c++)
                Expanded(child: cell(r * 7 + c - offset, count)),
            ],
          ),
      ],
    );
  }

  Widget cell(int i, int count) {
    if (i < 0 || i >= count) return const SizedBox.shrink();
    final day = shiftDay(month, i);
    final enabled =
        !day.isBefore(dayOnly(widget.first)) && !day.isAfter(widget.last);
    return Semantics(
      selected: day == widget.initial,
      label: bs.format(day),
      child: TextButton(
        style: TextButton.styleFrom(
          padding: EdgeInsets.zero,
          minimumSize: const Size(0, 48),
          backgroundColor: day == widget.initial
              ? Theme.of(context).colorScheme.primaryContainer
              : null,
        ),
        onPressed: enabled ? () => widget.onSelected(day) : null,
        child: FittedBox(child: Text('${i + 1}')),
      ),
    );
  }
}
