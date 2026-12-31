import 'dart:convert';

import '../screens/overview/festival_calendar.dart';
import '../utils/civil_calendar.dart';

typedef FestivalDates = Map<Occasion, Set<int>>;

int festivalDay(DateTime day) => day.year * 10000 + day.month * 100 + day.day;

DateTime _parseDay(String value) {
  if (!RegExp(r'^(?:\d{8}|\d{4}-\d{2}-\d{2})$').hasMatch(value)) {
    throw const FormatException();
  }
  final digits = value.replaceAll('-', '');
  final key = int.parse(digits);
  final date = DateTime(key ~/ 10000, key ~/ 100 % 100, key % 100);
  if (festivalDay(date) != key || !CivilCalendar.supported(date)) {
    throw const FormatException();
  }
  return date;
}

// Only known identifiers can select local artwork. Never display feed text.
const _ids = {
  'buddha-jayanti': Occasion.buddha,
  'janai-purnima': Occasion.janai,
  'gai-jatra': Occasion.gai,
  'haritalika-teej': Occasion.teej,
  'indra-jatra': Occasion.indra,
  'phulpati': Occasion.dashain,
  'maha-ashtami': Occasion.dashain,
  'maha-navami': Occasion.dashain,
  'vijaya-dashami': Occasion.dashain,
  'laxmi-puja': Occasion.tihar,
  'mha-puja': Occasion.tihar,
  'govardhan-puja': Occasion.tihar,
  'bhai-tika': Occasion.tihar,
  'chhath': Occasion.chhath,
  'sonam-lhosar': Occasion.sonam,
  'gyalpo-lhosar': Occasion.gyalpo,
  'maha-shivaratri': Occasion.shiva,
  'fagu-purnima-hill': Occasion.holi,
  'fagu-purnima-terai': Occasion.holi,
  'eid-al-fitr': Occasion.fitr,
  'eid-al-adha': Occasion.adha,
};

const _titles = {
  'Buddha Jayanti': Occasion.buddha,
  'Janai Purnima': Occasion.janai,
  'Gai Jatra': Occasion.gai,
  'Indra Jatra': Occasion.indra,
  'Hartalika Teej': Occasion.teej,
  'Haritalika Teej': Occasion.teej,
  'Phulpati (Dashain)': Occasion.dashain,
  'Astami (Dashain)': Occasion.dashain,
  'Ashtami (Dashain)': Occasion.dashain,
  'Nawami (Dashain)': Occasion.dashain,
  'Navami (Dashain)': Occasion.dashain,
  'Dashami (Dashain)': Occasion.dashain,
  'Ekadashi (Dashain)': Occasion.dashain,
  'Duwadashi (Dashain)': Occasion.dashain,
  'Laxmi Puja (Tihar)': Occasion.tihar,
  'Gobhardan Pujan (Tihar)': Occasion.tihar,
  'Bhai Tika (Tihar)': Occasion.tihar,
  'Gai Tihar': Occasion.tihar,
  'Tihar Holiday': Occasion.tihar,
  'Chhat Parwa': Occasion.chhath,
  'Chhath Puja': Occasion.chhath,
  'Sonam Losar': Occasion.sonam,
  'Sonam Lhosar': Occasion.sonam,
  'Gyalpo Losar': Occasion.gyalpo,
  'Gyalpo Lhosar': Occasion.gyalpo,
  'Maha Shivaratri': Occasion.shiva,
  'Fagu Purnima': Occasion.holi,
  'Holi': Occasion.holi,
  'Ramjan Edul Fikra': Occasion.fitr,
  'Edul Aajaha': Occasion.adha,
  'Eid al-Fitr': Occasion.fitr,
  'Eid al-Adha': Occasion.adha,
};

/// An unpublished year is different from a published year with zero holidays.
/// Check both calendars so a renamed file or wrong month cannot shift a scene.
FestivalDates? readNepalYear(String body, int year) {
  final data = jsonDecode(body);
  if (data is! Map || data['bsYear'] != year || data['events'] is! List) {
    throw const FormatException();
  }
  if (data['verified'] == false) return null;
  if (data['verified'] != true) throw const FormatException();
  final dates = <Occasion, Set<int>>{};
  for (final item in data['events']) {
    if (item is! Map || item['verified'] != true) continue;
    final event = _ids[item['id']];
    if (event == null) continue;
    if (item['ad'] is! String || item['bs'] is! Map) {
      throw const FormatException();
    }
    final date = _parseDay(item['ad']);
    final bs = CivilCalendar.bs.parts(date);
    final actual = item['bs'];
    if (bs.year != year ||
        actual['year'] != year ||
        actual['month'] != bs.month ||
        actual['day'] != bs.day) {
      throw const FormatException('Calendar dates disagree');
    }
    (dates[event] ??= {}).add(festivalDay(date));
  }
  if (dates.isEmpty) throw const FormatException('Empty calendar');
  return dates;
}

/// Only accept individual, confirmed all-day dates from the public Nepal feed.
/// Recurrences, timed events, cancellations and tentative dates are excluded.
Map<int, FestivalDates> readNepalCalendar(String body, Set<int> years) {
  final text = body.replaceAll('\r\n', '\n').replaceAll(RegExp(r'\n[ \t]'), '');
  if (!text.startsWith('BEGIN:VCALENDAR\n') ||
      !text.contains('\nX-WR-CALNAME:Holidays in Nepal\n') ||
      !text.trimRight().endsWith('\nEND:VCALENDAR')) {
    throw const FormatException('Invalid Nepal calendar');
  }
  final result = <int, FestivalDates>{};
  for (final block in text.split('\nBEGIN:VEVENT\n').skip(1)) {
    final end = block.indexOf('\nEND:VEVENT');
    if (end < 0) throw const FormatException();
    final fields = <String, String>{};
    for (final line in block.substring(0, end).split('\n')) {
      final colon = line.indexOf(':');
      if (colon > 0) {
        fields[line.substring(0, colon)] = line.substring(colon + 1);
      }
    }
    final event = _titles[fields['SUMMARY']];
    final start = fields['DTSTART;VALUE=DATE'];
    if (event == null ||
        start == null ||
        fields['STATUS'] != 'CONFIRMED' ||
        fields.containsKey('RRULE') ||
        RegExp(
          'tentative|estimated|provisional',
          caseSensitive: false,
        ).hasMatch(fields['DESCRIPTION'] ?? '')) {
      continue;
    }
    final day = _parseDay(start);
    if (fields['DTEND;VALUE=DATE'] !=
        festivalDay(shiftDay(day, 1)).toString()) {
      continue;
    }
    final year = CivilCalendar.bs.parts(day).year;
    if (!years.contains(year)) continue;
    ((result[year] ??= {})[event] ??= {}).add(festivalDay(day));
  }
  return result;
}

bool eligibleForUpdate(int year, Occasion event) =>
    _ids.containsValue(event) &&
    (year >= 2084 || (year == 2083 && event == Occasion.fitr));

/// Restored preferences and remote dates go through the same bounds check.
bool validFestivalDays(int year, Occasion event, Set<int> days) {
  if (!eligibleForUpdate(year, event) || days.isEmpty) return false;
  final span = switch (event) {
    Occasion.dashain || Occasion.tihar => 9,
    Occasion.holi => 1,
    // A lunar year can begin and end within one BS year.
    Occasion.fitr || Occasion.adha => 365,
    _ => 0,
  };
  if (days.length > (span == 365 ? 2 : span + 1)) return false;
  final sorted = days.toList()..sort();
  final first = _parseDay(sorted.first.toString());
  final last = _parseDay(sorted.last.toString());
  final distance = daysBetween(first, last);
  return (year != 2083 || first.year == 2027) &&
      CivilCalendar.bs.parts(first).year == year &&
      CivilCalendar.bs.parts(last).year == year &&
      distance <= span &&
      (span != 365 || distance == 0 || distance >= 350);
}
