import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../utils/civil_calendar.dart';
import 'day_strip.dart';

/// A dated pass. Adjacent weeks are previews, a tap opens the actual calendar.
class DayHeader extends StatefulWidget {
  const DayHeader({
    super.key,
    required this.today,
    required this.entries,
    required this.open,
  });
  final DateTime today;
  final Set<DateTime> entries;
  final ValueChanged<DateTime> open;

  @override
  State<DayHeader> createState() => _DayHeaderState();
}

class _DayHeaderState extends State<DayHeader> {
  int _offset = 0;
  int _visible = 7;
  double _distance = 0;
  int _next(int direction) => (_offset + direction * _visible).clamp(-728, 728);
  void _move(int delta) => setState(() => _offset = _next(delta));
  @override
  void didUpdateWidget(DayHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!DateUtils.isSameDay(oldWidget.today, widget.today)) _offset = 0;
  }

  @override
  Widget build(BuildContext context) {
    final calendar = CivilCalendar.display;
    final anchor = shiftDay(widget.today, _offset);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_offset != 0)
          Row(
            children: [
              Expanded(child: Text(calendar.title(anchor))),
              TextButton(
                onPressed: () => setState(() => _offset = 0),
                child: const Text('Today'),
              ),
            ],
          ),
        LayoutBuilder(
          builder: (context, box) {
            _visible = DayStrip.countFor(context, box.maxWidth);
            return Semantics(
              onIncrease: _offset < 728 ? () => _move(1) : null,
              increasedValue: _offset < 728
                  ? calendar.format(shiftDay(widget.today, _next(1)))
                  : null,
              onDecrease: _offset > -728 ? () => _move(-1) : null,
              decreasedValue: _offset > -728
                  ? calendar.format(shiftDay(widget.today, _next(-1)))
                  : null,
              label: 'Nearby dates',
              value: calendar.format(anchor),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragStart: (_) => _distance = 0,
                onHorizontalDragUpdate: (d) => _distance += d.delta.dx,
                onHorizontalDragEnd: (details) {
                  final v = details.primaryVelocity ?? 0;
                  if (_distance.abs() >= math.min(56, box.maxWidth * .18)) {
                    _move(_distance < 0 ? 1 : -1);
                  } else if (v.abs() > 350) {
                    _move(v < 0 ? 1 : -1);
                  }
                },
                child: AnimatedSwitcher(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  switchInCurve: Curves.easeOutCubic,
                  child: DayStrip(
                    key: ValueKey(_offset),
                    today: widget.today,
                    offset: _offset,
                    entries: widget.entries,
                    open: widget.open,
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
