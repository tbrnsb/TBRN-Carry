import 'package:flutter/material.dart';

import '../providers/schedule_provider.dart';

import 'package:provider/provider.dart';

import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/tutorial/tutorial_controller.dart';

/// Puts the controller above `MaterialApp`, where Home and every route can
/// reach it through [TutorialController.maybeOf].
class TutorialHost extends StatelessWidget {
  const TutorialHost({
    super.key,
    required this.controller,
    required this.child,
  });

  final TutorialController controller;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      TutorialScope(controller: controller, child: child);
}

/// Mounts the three providers that write during a mission over the practice
/// storage instance.
///
/// Only the three writers are overridden. Everything else stays the real root
/// instance, because no mission reaches another write path. The providers use
/// the mount-time initialiser so a remount inside a mission does not re-read
/// and re-notify the boxes the user is working with.
class PracticeScope extends StatelessWidget {
  const PracticeScope({
    super.key,
    required this.active,
    required this.storage,
    required this.child,
  });

  final bool active;
  final StorageService storage;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!active) return child;
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ScheduleProvider(storage)),
        ChangeNotifierProvider(
          create: (_) =>
              TransactionProvider(storage: storage)..initializeIfNeeded(),
        ),
        ChangeNotifierProvider(
          create: (_) =>
              JourneyProvider(storage: storage)..initializeIfNeeded(),
        ),
        ChangeNotifierProvider(
          create: (_) =>
              ChecklistProvider(storage: storage)..initializeIfNeeded(),
        ),
      ],
      child: child,
    );
  }
}
