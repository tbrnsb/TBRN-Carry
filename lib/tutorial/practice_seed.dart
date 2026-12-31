import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/services/storage_service.dart';

/// The records a practice session starts from.
///
/// Money needs none: the mission teaches adding an expense from an empty
/// ledger. Journey needs one UPCOMING trip so its card, Start now and arrival
/// button all have a real record to act on. Pack uses that same trip: the pack
/// mission's picker links the new list to it, and a second copy would give the
/// user two identical rows to choose from.
///
/// The trip is upcoming, not a draft, because a draft is excluded from the pack
/// picker and needs the editor before it can be started.
class PracticeSeed {
  PracticeSeed._();

  /// Stable id so a practice write cannot be mistaken for a real record even if
  /// one somehow reached a real box.
  static const String journeyId = 'practice-home-goa';

  /// Writes the shared practice record. Idempotent because the caller clears
  /// the practice boxes first; putting the same id twice would be a no-op.
  static Future<void> seed(StorageService storage) async {
    await _seedJourney(storage);
  }

  static Future<void> _seedJourney(StorageService storage) async {
    final now = DateTime.now();
    final journey = Journey(
      id: journeyId,
      // TWO stops, origin and destination. The journey mission marks the
      // destination arrived; the origin never renders that control, so a
      // waypoint here would only add a row nobody can act on.
      stops: [
        JourneyStop(
          journeyId: journeyId,
          role: JourneyStopRole.origin,
          name: 'Home',
          order: 0,
        ),
        JourneyStop(
          journeyId: journeyId,
          role: JourneyStopRole.destination,
          name: 'Goa',
          order: 1,
        ),
      ],
      notes: 'Practice trip. Nothing here is saved.',
      // Upcoming, never active: the mission teaches starting it.
      startTime: now.add(const Duration(days: 3)),
      plannedEndTime: now.add(const Duration(days: 6)),
      // Solo, so the shared-trip block stays out of the way of the controls the
      // mission spotlights.
      isSolo: true,
      createdAt: now,
      updatedAt: now,
    );
    await storage.addJourney(journey);
  }
}
