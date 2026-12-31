import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../screens/overview/festival_calendar.dart';
import '../utils/civil_calendar.dart';
import 'festival_dates.dart';

enum DateSource { trisambat, google }

/// No personal calendar access, account, or application data in either request.
Future<String> _download(Uri uri) async {
  const limit = 512 * 1024;
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
  Future<String> read() async {
    final request = await client.getUrl(uri);
    request.followRedirects = false;
    final response = await request.close();
    if (response.statusCode != 200 || response.contentLength > limit) {
      throw const HttpException('Calendar unavailable');
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response) {
      if (bytes.length + chunk.length > limit) throw const FormatException();
      bytes.add(chunk);
    }
    return utf8.decode(bytes.takeBytes());
  }

  try {
    return await read().timeout(const Duration(seconds: 10));
  } finally {
    client.close(force: true);
  }
}

class FestivalUpdates extends ChangeNotifier {
  FestivalUpdates([this._fetch = _download]);
  static const _key = 'nepal_festival_dates_v1';
  static const _enabled = 'automatic_festival_updates';
  static final _google = Uri.parse(
    'https://calendar.google.com/calendar/ical/en.np%23holiday%40group.v.calendar.google.com/public/basic.ics',
  );
  final Future<String> Function(Uri) _fetch;
  final _dates = <(DateSource, int), FestivalDates>{};
  SharedPreferences? _prefs;
  int _generation = 0;
  bool _automatic = true, _checking = false, _incomplete = false;
  bool get automatic => _automatic;
  bool get checking => _checking;
  bool get incomplete => _incomplete;
  DateTime? lastAttempt, lastChecked;
  int get currentYear => CivilCalendar.bs.parts(clock.now().toLocal()).year;

  // A verified local date takes precedence. Use secondary dates for other
  // festival days only if the calendars agree on the main celebration.
  Map<Occasion, DateSource> onDay(DateTime date) {
    if (_dates.isEmpty || !CivilCalendar.supported(date)) return const {};
    final year = CivilCalendar.bs.parts(date).year;
    final key = festivalDay(date);
    final main = _dates[(DateSource.trisambat, year)] ?? const {};
    final other = _dates[(DateSource.google, year)] ?? const {};
    final found = <Occasion, DateSource>{};
    for (final entry in main.entries) {
      if (entry.value.contains(key)) found[entry.key] = DateSource.trisambat;
    }
    for (final entry in other.entries) {
      final event = entry.key;
      if (found.containsKey(event) || !entry.value.contains(key)) continue;
      final known = main[event];
      if (known == null ||
          ((event == Occasion.dashain || event == Occasion.tihar) &&
              known.intersection(entry.value).isNotEmpty)) {
        found[event] = DateSource.google;
      }
    }
    return found;
  }

  int festivalCount(int year) => {
    for (final entry in _dates.entries)
      if (entry.key.$2 == year) ...entry.value.keys,
  }.length;

  void load(SharedPreferences prefs) {
    _generation++;
    _prefs = prefs;
    _automatic = prefs.get(_enabled) != false;
    _checking = _incomplete = false;
    lastAttempt = lastChecked = null;
    _dates.clear();
    try {
      final raw = prefs.get(_key);
      if (raw is String && raw.length <= 32768) {
        final data = jsonDecode(raw);
        if (data is Map) {
          for (final row in data['dates'] as List) {
            final source = DateSource.values.byName(row[0] as String);
            final year = row[1] as int;
            final event = Occasion.values.byName(row[2] as String);
            final days = (row[3] as List).cast<int>().toSet();
            if (validFestivalDays(year, event, days)) {
              (_dates[(source, year)] ??= {})[event] = days;
            }
          }
          lastAttempt = DateTime.tryParse('${data['attempt']}')?.toLocal();
          lastChecked = DateTime.tryParse('${data['checked']}')?.toLocal();
          _incomplete = data['incomplete'] == true;
        }
      }
    } catch (_) {
      // A malformed cache must never prevent startup or restore.
      _dates.clear();
      lastAttempt = lastChecked = null;
    }
    notifyListeners();
  }

  Future<void> setAutomatic(bool value) async {
    _automatic = value;
    _generation++;
    _checking = false;
    notifyListeners();
    await _prefs?.setBool(_enabled, value);
    if (value) await refresh();
  }

  Future<void> refresh({bool manual = false}) async {
    final prefs = _prefs;
    if (prefs == null || checking || (!automatic && !manual)) return;
    final now = clock.now().toLocal();
    if (!CivilCalendar.supported(now)) return;
    final bs = CivilCalendar.bs.parts(now);
    final year = bs.year;
    if (year < 2083) return;
    final previous = lastAttempt;
    if (!manual &&
        previous != null &&
        !previous.isAfter(now) &&
        CivilCalendar.bs.parts(previous).year == year &&
        now.difference(previous) < Duration(days: incomplete ? 1 : 7)) {
      return;
    }

    final token = _generation;
    _checking = true;
    notifyListeners();
    var failed = false;
    var responded = false;
    final years = {year, if (bs.month >= 9) year + 1};
    final next = {..._dates}
      ..removeWhere((k, _) => k.$2 < year - 1 || k.$2 > year + 1);
    void merge(DateSource source, int y, FestivalDates dates) {
      final saved = {...?next[(source, y)]};
      for (final entry in dates.entries) {
        if (!eligibleForUpdate(y, entry.key)) continue;
        if (!validFestivalDays(y, entry.key, entry.value)) {
          throw const FormatException('Invalid festival range');
        }
        saved[entry.key] = entry.value;
      }
      if (saved.isNotEmpty) next[(source, y)] = saved;
    }

    try {
      for (final y in years.where((y) => y >= 2084)) {
        try {
          final uri = Uri.https('trisambat.com', '/api/v1/holidays/$y.json');
          final dates = readNepalYear(await _fetch(uri), y);
          if (dates != null) merge(DateSource.trisambat, y, dates);
          responded = true;
        } catch (_) {
          failed = true;
        }
        if (token != _generation) return;
      }
      try {
        final more = readNepalCalendar(await _fetch(_google), years);
        for (final entry in more.entries) {
          merge(DateSource.google, entry.key, entry.value);
        }
        responded = true;
      } catch (_) {
        failed = true;
      }
      if (token != _generation) return;
      lastAttempt = now;
      if (responded) lastChecked = now;
      _incomplete = failed;
      _dates
        ..clear()
        ..addAll(next);
      final stored = await prefs.setString(
        _key,
        jsonEncode({
          'attempt': now.toUtc().toIso8601String(),
          'checked': lastChecked?.toUtc().toIso8601String(),
          'incomplete': incomplete,
          'dates': [
            for (final group in next.entries)
              for (final entry in group.value.entries)
                [
                  group.key.$1.name,
                  group.key.$2,
                  entry.key.name,
                  entry.value.toList(),
                ],
          ],
        }),
      );
      if (!stored && token == _generation) _incomplete = true;
    } catch (_) {
      if (token == _generation) _incomplete = true;
    } finally {
      if (token == _generation) {
        _checking = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _generation++;
    super.dispose();
  }
}
