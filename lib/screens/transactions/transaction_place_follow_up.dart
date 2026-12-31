import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';

import '../../models/index.dart';
import '../../providers/location_provider.dart';
import '../../providers/transaction_provider.dart';
import '../../services/transaction_location_service.dart';
import '../../tutorial/practice_mode.dart';
import '../locations/add_location_screen.dart';

/// The entry has already been saved and the form dismissed. This optional
/// follow-up belongs to the app's navigator so it survives the form closing.
Future<void> followUpTransactionLocation({
  required NavigatorState navigator,
  required TransactionProvider ledger,
  required Transaction row,
  required Future<Position?> fix,
}) async {
  final position = await fix;
  if (position == null || !navigator.mounted || PracticeMode.active) return;

  // Only amend the matching live record. A delayed GPS fix or confirmation
  // must never restore a deleted entry or replace later edits to its amount.
  Future<bool> attach({String? place}) => ledger.enrichTransactionLocation(
    row.id,
    latitude: position.latitude,
    longitude: position.longitude,
    locationCapturedAt: position.timestamp,
    expectedLocationId: row.locationId,
    locationId: place,
  );

  if (!await attach() || row.locationId != null || !navigator.mounted) return;
  final context = navigator.overlay?.context;
  if (context == null || !context.mounted || PracticeMode.active) return;
  final places = context.read<LocationProvider>();
  final nearby = places.checkpointsAt(position.latitude, position.longitude);
  if (nearby.isNotEmpty) {
    final linked = await TransactionLocationService.confirmProximity(
      context,
      locations: nearby,
      latitude: position.latitude,
      longitude: position.longitude,
      noun: row.isIncome ? 'income' : 'expense',
    );
    if (linked == null || !context.mounted || PracticeMode.active) return;
    // The place itself may have moved or been archived while the prompt was up.
    if (places
        .checkpointsAt(position.latitude, position.longitude)
        .any((place) => place.id == linked.id)) {
      await attach(place: linked.id);
    }
    return;
  }

  bool matches(Transaction current) =>
      current.id == row.id &&
      current.locationId == null &&
      current.locationCapturedAt == position.timestamp;
  final transactions = ledger.allLiveTransactions();
  if (!transactions.any(matches)) return;
  final candidate = TransactionLocationService.clusterAfterSave(
    transactions: transactions,
    savedLocations: places.locations,
    transactionId: row.id,
  );
  if (candidate == null) return;
  final wantsSave = await offerToSaveCluster(context, candidate);
  if (!wantsSave ||
      !context.mounted ||
      PracticeMode.active ||
      !ledger.allLiveTransactions().any(matches)) {
    return;
  }
  await AddLocationScreen.show(
    context,
    initialLatitude: candidate.centerLatitude,
    initialLongitude: candidate.centerLongitude,
  );
}
