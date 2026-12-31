import '../utils/civil_calendar.dart';

/// All start times refer to the phone's wall clock. The end is exclusive.
/// An overnight window belongs to the date it started on.
typedef IslandWindow = ({int from, int to, int? scene});

int localMinute(Object? raw) {
  if (raw is! String ||
      !RegExp(r'^([01][0-9]|2[0-3]):[0-5][0-9]$').hasMatch(raw)) {
    throw const FormatException('Use local time in HH:mm format.');
  }
  return int.parse(raw.substring(0, 2)) * 60 + int.parse(raw.substring(3));
}

String minuteLabel(int value) =>
    '${(value ~/ 60).toString().padLeft(2, "0")}:${(value % 60).toString().padLeft(2, "0")}';

class IslandTiming {
  IslandTiming._(
    this.calendar,
    this.start,
    this.until,
    this.repeat,
    this.weekdays,
    this.hours,
    this.dates,
  );
  final CivilCalendar calendar;
  final DateTime start;
  final DateTime? until;
  final String repeat;
  final Set<int> weekdays;
  final IslandWindow hours;
  final Map<DateTime, IslandWindow> dates;
  late final orderedDays = dates.keys.toList(growable: false);
  late final dateIndices = {for (final (i, day) in orderedDays.indexed) day: i};
  String currentHours(DateTime at) {
    final matchDay = match(at)?.day;
    if (matchDay == null) return summary;
    return describe(dates[matchDay] ?? hours);
  }

  factory IslandTiming.parse(Object? raw, int count) {
    if (raw is! Map ||
        raw.keys.any(
          (k) => !const {
            'calendar',
            'start',
            'until',
            'repeat',
            'weekdays',
            'from',
            'to',
            'dates',
          }.contains(k),
        )) {
      throw const FormatException('Check the schedule fields.');
    }
    final cal = switch (raw['calendar']) {
      'ad' || null => CivilCalendar.ad,
      'bs' => CivilCalendar.bs,
      _ => throw const FormatException('Use ad or bs for the calendar.'),
    };
    DateTime date(Object? value) {
      if (value is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
        throw const FormatException('Use dates in YYYY-MM-DD format.');
      }
      final p = value.split('-').map(int.parse).toList();
      if (p.first < 2000 ||
          p.first > (cal == CivilCalendar.bs ? 2157 : 2100) ||
          p[1] < 1 ||
          p[1] > 12 ||
          p[2] < 1 ||
          p[2] > cal.length(p[0], p[1])) {
        throw const FormatException('Check the date and calendar.');
      }
      final d = cal.date(p[0], p[1], p[2]);
      if (d.year < 2000 || d.year > 2100) {
        throw const FormatException('Choose a date between 2000 and 2100 AD.');
      }
      return d;
    }

    IslandWindow window(Map item, {IslandWindow? defaults}) {
      final from = item.containsKey('from')
          ? localMinute(item['from'])
          : defaults?.from ?? 0;
      final to = item.containsKey('to')
          ? localMinute(item['to'])
          : defaults?.to ?? 1440;
      final n = item['scene'];
      if (n != null && (n is! int || n < 1 || n > count)) {
        throw const FormatException(
          'Scene numbers start at 1 and must exist in the file.',
        );
      }
      if (from == to) {
        throw const FormatException('Choose different start and end times.');
      }
      return (from: from, to: to, scene: n as int?);
    }

    final hours = window(raw);
    if (raw.containsKey('dates')) {
      final dates = raw['dates'];
      if (dates is! List ||
          dates.isEmpty ||
          ['repeat', 'start', 'until', 'weekdays'].any(raw.containsKey)) {
        throw const FormatException('Use a dates list or a repeat rule.');
      }
      final entries = <DateTime, IslandWindow>{};
      for (final item in dates) {
        if (item is! Map ||
            item.keys.any(
              (k) => !const {'date', 'from', 'to', 'scene'}.contains(k),
            )) {
          throw const FormatException(
            'Each event needs a date and optional times and scene.',
          );
        }
        final day = date(item['date']);
        if (entries.containsKey(day)) {
          throw const FormatException(
            'Use one window per date and scene times for changes within it.',
          );
        }
        entries[day] = window(item, defaults: hours);
      }
      final ordered = entries.keys.toList()..sort();
      return IslandTiming._(
        cal,
        ordered.first,
        ordered.last,
        'dates',
        {},
        hours,
        {for (final d in ordered) d: entries[d]!},
      );
    }
    final start = date(raw['start']);
    final end = raw.containsKey('until') ? date(raw['until']) : null;
    final rule = raw['repeat'] ?? 'once';
    if (!const ['weekly', 'yearly', 'once', 'daily'].contains(rule) ||
        end != null && (end.isBefore(start) || rule == 'once')) {
      throw const FormatException('Check the repeat rule and end date.');
    }
    final days = raw['weekdays'];
    if (rule == 'weekly') {
      if (days is! List ||
          days.isEmpty ||
          days.length > 7 ||
          days.any((d) => d is! int || d < 1 || d > 7) ||
          days.toSet().length != days.length) {
        throw const FormatException(
          'Use weekdays 1 to 7, starting with Monday.',
        );
      }
    } else if (raw.containsKey('weekdays')) {
      throw const FormatException('Weekdays need a weekly schedule.');
    }
    return IslandTiming._(
      cal,
      start,
      end,
      rule,
      (days as List?)?.cast<int>().toSet() ?? {},
      hours,
      {},
    );
  }

  IslandWindow? _on(DateTime day) {
    if (day.isBefore(start) || until != null && day.isAfter(until!)) {
      return null;
    }
    if (repeat == 'dates') return dates[day];
    if (repeat == 'once' && day != start ||
        repeat == 'weekly' && !weekdays.contains(day.weekday)) {
      return null;
    }
    if (repeat == 'yearly') {
      final a = calendar.parts(start), b = calendar.parts(day);
      if (a.month != b.month || a.day != b.day) return null;
    }
    return hours;
  }

  ({DateTime day, int? scene})? match(DateTime at) {
    final minute = at.hour * 60 + at.minute;
    final day = dayOnly(at);
    final today = _on(day);
    if (today != null &&
        minute >= today.from &&
        (today.to < today.from || minute < today.to)) {
      return (day: day, scene: today.scene);
    }
    final yesterday = shiftDay(day, -1);
    final late = _on(yesterday);
    if (late != null && late.to < late.from && minute < late.to) {
      return (day: yesterday, scene: late.scene);
    }
    return null;
  }

  Iterable<int> boundaries(DateTime day) sync* {
    final current = _on(dayOnly(day)), previous = _on(shiftDay(day, -1));
    if (current != null) {
      yield current.from;
      if (current.to > current.from && current.to < 1440) yield current.to;
    }
    if (previous != null && previous.from > previous.to) yield previous.to;
  }

  String describe(IslandWindow w) {
    if (w.from == 0 && w.to == 1440) return 'All day';
    return '${minuteLabel(w.from)} – ${minuteLabel(w.to % 1440)}${w.to < w.from || w.to == 1440 ? " next day" : ""}';
  }

  String get summary {
    if (repeat == 'dates') {
      return '${dates.length} scheduled ${dates.length == 1 ? "date" : "dates"} · ${calendar.label}';
    }
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final rule = switch (repeat) {
      'weekly' =>
        (weekdays.toList()..sort()).map((d) => names[d - 1]).join(', '),
      'yearly' => 'Yearly',
      'daily' => 'Daily',
      _ => 'Once',
    };
    return '$rule · ${describe(hours)}\n${calendar.format(start)}${until != null ? " through ${calendar.format(until!)}" : ""}';
  }
}
