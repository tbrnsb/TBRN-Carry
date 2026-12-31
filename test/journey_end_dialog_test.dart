import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/journeys/edit_journey_end.dart';
import 'package:daily_companion/services/journey_end.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'visual_smoke_test.dart' show initTestStorage;

class _Preview extends JourneyProvider {
  _Preview(this.preview);
  final JourneyEnd preview;
  bool? removed;
  @override
  Future<JourneyEnd> previewEnd(String id, DateTime end) async => preview;
  @override
  Future<void> completeJourney(
    String id, {
    DateTime? endedAt,
    bool removeLater = false,
  }) async {
    expect(id, preview.journey.id);
    expect(endedAt, preview.end);
    removed = removeLater;
  }

  @override
  Journey? getJourneyById(String id) =>
      preview.completed(removeLater: removed ?? false);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late JourneyEnd preview;
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await initTestStorage();
    final start = DateTime(2026, 12, 16, 11);
    final end = start.add(const Duration(minutes: 1));
    final later = end.add(const Duration(minutes: 2));
    final trip = Journey(
      id: 'hill',
      origin: 'Hill',
      destination: 'Lake',
      startTime: start,
      logNotes: [JourneyLogNote(text: 'Late note', createdAt: later)],
    );
    await StorageService().saveJourneyTrack(
      JourneyTrack(
        journeyId: trip.id,
        updatedAt: later,
        points: [
          for (final (i, at) in [start, end, later].indexed)
            TrackPoint(latitude: 27.7 + i / 1000, longitude: 85.3, at: at),
        ],
      ),
    );
    preview = await JourneyEnd.read(StorageService(), trip, end);
  });
  for (final (label, remove) in [
    ('Cancel', null),
    ('Save and keep actions', false),
    ('Save and remove actions', true),
  ]) {
    testWidgets('review before saving — $label', (tester) async {
      final provider = _Preview(preview);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<JourneyProvider>(create: (_) => provider),
            ChangeNotifierProvider(create: (_) => TransactionProvider()),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () =>
                      confirmJourneyEnd(context, preview.journey, preview.end),
                  child: const Text('Review'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Review'));
      await tester.pumpAndSettle();
      expect(find.textContaining('2 points kept'), findsOneWidget);
      expect(find.textContaining('1 later GPS'), findsOneWidget);
      expect(find.textContaining('Late note'), findsOneWidget);
      expect(provider.removed, isNull);
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(provider.removed, remove);
      expect(find.text('Review journey end'), findsNothing);
    });
  }
}
