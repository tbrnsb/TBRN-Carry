import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import 'package:daily_companion/models/index.dart';

import 'location_insight_service.dart';

/// Optional foreground location enrichment shared by income and expenses.
/// Save never requests permissions or waits for a fix.
class TransactionLocationService {
  TransactionLocationService._();

  static const Duration _fixTimeout = Duration(seconds: 3);
  static const Duration _hardTimeout = Duration(seconds: 4);

  static Future<Position?> capturePosition() async {
    try {
      return await _readFix().timeout(_hardTimeout);
    } catch (_) {
      // Permission changes, missing hardware and timeouts leave the saved
      // transaction intact.
      return null;
    }
  }

  static Future<Position?> _readFix() async {
    if (!await Geolocator.isLocationServiceEnabled()) return null;
    final permission = await Geolocator.checkPermission();
    if (permission != LocationPermission.whileInUse &&
        permission != LocationPermission.always) {
      return null;
    }

    Position? live;
    try {
      // A medium fix can miss a 50 m place by a full city block.
      final fix = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: _fixTimeout,
      ).timeout(_fixTimeout);
      if (_recent(fix)) live = fix;
    } catch (_) {
      // Indoors, the phone may still have a precise, recent fix.
    }
    if (live != null && live.accuracy <= Location.defaultRadiusMeters) {
      return live;
    }

    final cached = await Geolocator.getLastKnownPosition();
    if (cached != null &&
        _recent(cached) &&
        cached.accuracy > 0 &&
        cached.accuracy <= Location.defaultRadiusMeters) {
      return cached;
    }
    return live;
  }

  static bool _recent(Position fix) =>
      fix.latitude.abs() <= 90 &&
      fix.longitude.abs() <= 180 &&
      fix.accuracy.isFinite &&
      DateTime.now().difference(fix.timestamp).abs() <=
          const Duration(seconds: 30);

  /// Skipping a single transaction must not silently disable suggestions for
  /// the entire day. Keep the existing cooldown as an explicit option.
  static Future<Location?> confirmProximity(
    BuildContext context, {
    required List<Location> locations,
    required double latitude,
    required double longitude,
    required String noun,
  }) async {
    final suggestion = LocationInsightService.suggestCheckpoint(
      locations,
      latitude,
      longitude,
    );
    if (suggestion == null) return null;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: Icon(PlaceIcons.resolve(suggestion.icon)),
        title: Text('Are you at ${suggestion.name}?'),
        content: Text('Link this $noun to ${suggestion.name}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Mute for 24h'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Skip'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Link place'),
          ),
        ],
      ),
    );
    if (accepted == true) return suggestion;
    if (accepted == false) {
      await LocationInsightService.declineCheckpoint(suggestion.id);
    }
    return null;
  }

  /// The unsaved spot this transaction just made worth naming, if any.
  ///
  /// Called AFTER the transaction is written, because the cluster count includes
  /// the transaction being saved — asking on the fourth record has to be able to
  /// see all four.
  static FrequentLocationCandidate? clusterAfterSave({
    required List<Transaction> transactions,
    required List<Location> savedLocations,
    required String transactionId,
  }) {
    final candidates = LocationInsightService.findFrequentLocations(
      transactions: transactions,
      savedLocations: savedLocations,
      transactionId: transactionId,
    );
    return candidates.isEmpty ? null : candidates.first;
  }
}

/// Asks whether to save a spot the user keeps transacting in.
///
/// Split out from [TransactionLocationService] so it can be reused verbatim from
/// both sheets without either of them owning the wording.
Future<bool> offerToSaveCluster(
  BuildContext context,
  FrequentLocationCandidate candidate,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final scheme = Theme.of(context).colorScheme;

  final choice = await showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      icon: const Icon(Icons.push_pin_rounded),
      title: const Text('Save this place?'),
      content: Text(
        'You’ve logged ${candidate.transactionCount} transactions here '
        '(${candidate.dayCount} '
        '${candidate.dayCount == 1 ? 'day' : 'days'}) near '
        '${candidate.coordinateLabel}. Save it as a place so the app can '
        'recognise it next time?',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, 'not-now'),
          child: const Text('Not now'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, 'save'),
          child: const Text('Save place'),
        ),
      ],
    ),
  );

  if (choice == 'save') return true;
  if (choice == 'not-now' && messenger.mounted) {
    await LocationInsightService.dismissFrequentLocation(candidate.key);
    messenger.showSnackBar(
      SnackBar(
        content: const Text('Saved coordinates kept. No place created.'),
        backgroundColor: scheme.surfaceContainerHighest,
      ),
    );
  }
  return false;
}
