import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

/// Opens this app's page in system Settings.
///
/// Reached when the only way forward is a permission the app cannot request
/// again itself, because the user chose "don't ask again" — the toggle the
/// phone wants moved lives on THIS page. For the system's location toggle see
/// [openLocationSettingsForLocation], which this used to be mistaken for.
/// `Geolocator.openAppSettings` is the geolocator-provided route, so it is
/// used rather than a hand-rolled intent.
///
/// This lives outside the add-place screen because it is a location-domain
/// escape hatch that several screens need, and importing the screen that owns
/// it would be circular.
Future<void> openAppSettingsForLocation(BuildContext context) async {
  await Geolocator.openAppSettings();
  if (!context.mounted) return;
  // The user is on their way to the toggle; nothing to do here until they come
  // back, and they can retry.
}

/// Opens the SYSTEM' S location-services page.
///
/// Reached when the problem is the phone's location toggle itself
/// ([LocationStatus.serviceDisabled]). The app's own Settings page — see
/// [openAppSettingsForLocation] — lists this app's permissions but has no
/// location toggle on it, so routing there with a "turn location on" label
/// sent the user to a page that could not fix what it was opened for.
Future<void> openLocationSettingsForLocation(BuildContext context) async {
  await Geolocator.openLocationSettings();
  if (!context.mounted) return;
}
