import 'package:shared_preferences/shared_preferences.dart';

import '../models/index.dart';
import '../models/review.dart';

class ReviewNotes {
  ReviewNotes._();

  static String _key(ReviewPeriod period, Currency currency) {
    final day = period.window.start.toIso8601String().split('T').first;
    return 'review_note_${period.span.name}_${currency.code}_$day';
  }

  static Future<String> read(ReviewPeriod period, Currency currency) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_key(period, currency)) ?? '';
  }

  static Future<void> write(
    ReviewPeriod period,
    Currency currency,
    String value,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final key = _key(period, currency);
    final saved = value.trim().isEmpty
        ? await prefs.remove(key)
        : await prefs.setString(key, value.trim());
    if (!saved) throw StateError('Could not save review note.');
  }
}
