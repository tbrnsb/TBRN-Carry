import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/services/storage_service.dart';

/// A cut is inclusive. The route always ends here. Later log entries
/// remain linked unless the user explicitly asks to remove them.
class JourneyEnd {
  JourneyEnd._(this.journey, this.end, this.track, this.expenses);

  final Journey journey;
  final DateTime end;
  final JourneyTrack? track;
  final List<Expense> expenses;

  static Future<JourneyEnd> read(
    StorageService storage,
    Journey journey,
    DateTime end,
  ) async {
    if (end.isBefore(journey.startTime) || end.isAfter(DateTime.now())) {
      throw ArgumentError('Choose an end between the start and now.');
    }
    final rows = await storage.getTransactionsByJourney(journey.id);
    return JourneyEnd._(
      journey,
      end,
      await storage.getJourneyTrack(journey.id),
      rows.whereType<Expense>().where((e) => e.date.isAfter(end)).toList(),
    );
  }

  JourneyTrack? get retained => track?.endingAt(end);

  List<({DateTime time, String label})> get actions {
    final entries = [
      for (final expense in expenses)
        (time: expense.date, label: 'Expense · ${expense.description}'),
      for (final note in journey.logNotes)
        if (note.createdAt.isAfter(end))
          (time: note.createdAt, label: 'Note · ${note.text}'),
      for (final stop in journey.stops) ...[
        if (stop.arrivedAt?.isAfter(end) == true)
          (time: stop.arrivedAt!, label: 'Arrived · ${stop.name}'),
        if (stop.departedAt?.isAfter(end) == true)
          (time: stop.departedAt!, label: 'Left · ${stop.name}'),
      ],
    ];
    entries.sort((a, b) => a.time.compareTo(b.time));
    return entries;
  }

  Journey completed({required bool removeLater}) {
    JourneyStop finish(JourneyStop stop) {
      final clearArrival = removeLater && stop.arrivedAt?.isAfter(end) == true;
      final clearDeparture =
          clearArrival ||
          (removeLater && stop.departedAt?.isAfter(end) == true);
      return stop.copyWith(
        clearAtStop: true,
        clearArrivedAt: clearArrival,
        clearLoggedAt: clearArrival,
        clearDepartedAt: clearDeparture,
        departedAt: stop.isAtStop && !stop.arrivedAt!.isAfter(end) ? end : null,
      );
    }

    var result = journey.copyWith(
      endTime: end,
      completed: true,
      stops: journey.stops.map(finish).toList(),
      logNotes: removeLater
          ? journey.logNotes.where((n) => !n.createdAt.isAfter(end)).toList()
          : null,
      settledTransfers: removeLater && expenses.isNotEmpty ? [] : null,
    );
    if (removeLater && journey.isShared) {
      for (final expense in expenses) {
        result = result.withRemoved(expense.id);
      }
    }
    return result;
  }
}
