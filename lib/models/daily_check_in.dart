import '../utils/civil_calendar.dart';

typedef CheckInShareSummary = ({int totalDays, int bestStreak, int? milestone});

/// A streak counts calendar days the user chose to check in. Reading the
/// dashboard or recording a transaction never marks a day automatically.
class DailyCheckIn {
  factory DailyCheckIn(Iterable<int> savedDays, DateTime now) {
    final today = dayNumber(now);
    return DailyCheckIn._(
      today,
      Set.unmodifiable(savedDays.where((day) => day >= minDay && day <= today)),
    );
  }

  DailyCheckIn._(this.today, this.days);

  static const milestones = [3, 7, 30, 100];
  static final _epoch = DateTime(1970);
  static final minDay = dayNumber(DateTime(1914));
  static final maxDay = dayNumber(DateTime(2191, 12, 31));

  final Set<int> days;
  final int today;

  static int dayNumber(DateTime date) => daysBetween(_epoch, date.toLocal());

  bool get checkedInToday => days.contains(today);
  int get totalDays => days.length;

  /// Yesterday's streak stays current until there is a whole day missing.
  int get currentStreak {
    var day = checkedInToday ? today : today - 1;
    var count = 0;
    while (days.contains(day)) {
      count++;
      day--;
    }
    return count;
  }

  late final int bestStreak = _bestStreak();
  int _bestStreak() {
    var best = 0;
    var run = 0;
    int? previous;
    for (final day in days.toList()..sort()) {
      run = day - 1 == previous ? run + 1 : 1;
      if (run > best) best = run;
      previous = day;
    }
    return best;
  }

  int? get earnedMilestone =>
      milestones.where((days) => days <= bestStreak).lastOrNull;
  int? get nextMilestone =>
      milestones.where((days) => days > bestStreak).firstOrNull;

  CheckInShareSummary get shareSummary => (
    totalDays: totalDays,
    bestStreak: bestStreak,
    milestone: earnedMilestone,
  );
}
