import 'package:intl/intl.dart';
import 'package:nepali_utils/nepali_utils.dart';

typedef DateWindow = ({DateTime start, DateTime end});

DateTime dayOnly(DateTime date) => DateTime(date.year, date.month, date.day);
DateTime shiftDay(DateTime date, int days) =>
    DateTime(date.year, date.month, date.day + days);
int daysBetween(DateTime start, DateTime end) => DateTime.utc(
  end.year,
  end.month,
  end.day,
).difference(DateTime.utc(start.year, start.month, start.day)).inDays;

/// A calendar changes civil labels and boundaries, never the stored instant.
/// Count whole days from the embassy's 2083 New Year. Using the library's
/// month lengths avoids converting local midnight into another time zone.
enum CivilCalendar {
  ad('Gregorian AD'),
  bs('Bikram Sambat BS');

  const CivilCalendar(this.label);
  final String label;
  static CivilCalendar display = ad;
  static const names = [
    'Baisakh',
    'Jestha',
    'Asar',
    'Shrawan',
    'Bhadra',
    'Ashoj',
    'Kartik',
    'Mangsir',
    'Poush',
    'Magh',
    'Falgun',
    'Chaitra',
  ];
  static final _epoch = DateTime(2026, 4, 14);
  static final _starts = <int, int>{2083: 0};
  static int _offset(int year) => _starts[year] ??= year > 2083
      ? _offset(year - 1) + NepaliDateTime(year - 1).totalDaysInYear
      : _offset(year + 1) - NepaliDateTime(year).totalDaysInYear;
  static bool supported(DateTime d) => d.year >= 1914 && d.year <= 2191;
  int length(int year, int month) => this == ad
      ? DateTime(year, month + 1, 0).day
      : NepaliDateTime(year, month).totalDays;
  ({int year, int month, int day}) parts(DateTime d) {
    if (this == ad || !supported(d)) {
      return (year: d.year, month: d.month, day: d.day);
    }
    final offset = daysBetween(_epoch, d);
    var year = d.year + 57;
    while (_offset(year) > offset) {
      year--;
    }
    while (_offset(year + 1) <= offset) {
      year++;
    }
    var left = offset - _offset(year);
    var m = 1;
    while (m < 12 && left >= length(year, m)) {
      left -= length(year, m++);
    }
    return (year: year, month: m, day: left + 1);
  }

  DateTime date(int year, int month, [int day = 1]) {
    year += (month - 1) ~/ 12;
    if (month < 1 && (month - 1) % 12 != 0) year--;
    month = (month - 1) % 12 + 1;
    if (this == ad) return DateTime(year, month, day);
    var days = _offset(year) + day - 1;
    for (var m = 1; m < month; m++) {
      days += length(year, m);
    }
    return shiftDay(_epoch, days);
  }

  DateTime addMonths(DateTime anchor, int count) {
    final p = parts(anchor);
    final first = date(p.year, p.month + count);
    final next = date(p.year, p.month + count + 1);
    return shiftDay(first, p.day.clamp(1, daysBetween(first, next)) - 1);
  }

  DateWindow window(DateTime anchor) {
    if (this == bs && !supported(anchor)) return ad.window(anchor);
    final p = parts(anchor);
    return (start: date(p.year, p.month), end: date(p.year, p.month + 1));
  }

  String title(DateTime d) {
    if (this == ad || !supported(d)) return DateFormat.yMMMM().format(d);
    final p = parts(d);
    return '${names[p.month - 1]} ${p.year} BS';
  }

  String format(DateTime d, {bool year = true}) {
    d = d.toLocal();
    if (this == ad || !supported(d)) {
      return (year ? DateFormat.yMMMd() : DateFormat.MMMd()).format(d);
    }
    final p = parts(d);
    return '${names[p.month - 1]} ${p.day}${year ? ', ${p.year} BS' : ''}';
  }

  bool sameMonth(DateTime? a, DateTime b) {
    if (a == null) return false;
    final w = window(a);
    return !b.isBefore(w.start) && b.isBefore(w.end);
  }

  String range(DateTime month, {bool year = true}) {
    if (this == ad || !supported(month)) {
      return (year ? DateFormat.yMMMM() : DateFormat.MMMM()).format(month);
    }
    return year ? title(month) : names[parts(month).month - 1];
  }
}

/// Each change starts after the current period closes. A short first period
/// bridges the old boundary to the next natural start in the new calendar.
class BudgetCalendar {
  static BudgetCalendar current = BudgetCalendar();
  BudgetCalendar([Map<DateTime, CivilCalendar> changes = const {}])
    : changes = Map.unmodifiable(changes);
  final Map<DateTime, CivilCalendar> changes;
  CivilCalendar at(DateTime day) =>
      changes.entries.where((e) => !e.key.isAfter(day)).lastOrNull?.value ??
      CivilCalendar.ad;
  DateWindow window(DateTime day) {
    var (:start, :end) = at(day).window(day);
    for (final boundary in changes.keys) {
      if (boundary.isAfter(day)) {
        if (boundary.isBefore(end)) end = boundary;
        break;
      }
      if (boundary.isAfter(start)) start = boundary;
    }
    return (start: start, end: end);
  }

  // A saved budget can still be on its original calendar. Label it by
  // that month instead of making a span of two partial months look normal.
  String monthLabel(DateWindow period) {
    final cal = at(period.start);
    if (cal.window(period.start) == period) {
      return cal.title(period.start) +
          (cal == CivilCalendar.ad && CivilCalendar.display != cal
              ? ' AD'
              : '');
    }
    return '${cal.format(period.start)} – ${cal.format(shiftDay(period.end, -1))}';
  }

  BudgetCalendar plan(DateTime today, CivilCalendar next) {
    final past = Map.of(changes)..removeWhere((d, _) => d.isAfter(today));
    if (next != at(today)) past[window(today).end] = next;
    return BudgetCalendar(past);
  }

  List<String> encode() => [
    for (final e in changes.entries)
      '${e.key.toIso8601String().split("T").first}|${e.value.name}',
  ];
  factory BudgetCalendar.decode(List<String> rows) {
    final changes = <DateTime, CivilCalendar>{};
    for (final row in rows) {
      final bits = row.split('|');
      final day = DateTime.tryParse(bits.first);
      if (bits.length != 2 ||
          day == null ||
          bits.first != day.toIso8601String().split('T').first ||
          day != dayOnly(day) ||
          !CivilCalendar.supported(day) ||
          (changes.isNotEmpty && !day.isAfter(changes.keys.last))) {
        throw const FormatException('Invalid calendar boundary');
      }
      changes[day] = CivilCalendar.values.byName(bits.last);
    }
    return BudgetCalendar(changes);
  }
}

String displayDay(
  DateTime value,
  DateFormat ad, {
  bool year = true,
  String? time,
}) {
  if (CivilCalendar.display == CivilCalendar.ad) return ad.format(value);
  final date = CivilCalendar.bs.format(value, year: year);
  return time == null
      ? date
      : '$date, ${DateFormat(time).format(value.toLocal())}';
}
