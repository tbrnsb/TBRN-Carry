import 'dart:async';

import 'package:daily_companion/models/journey.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/widgets/journey_live_update_watcher.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _Trips extends JourneyProvider {
  Journey? trip;
  @override
  Journey? get activeJourney => trip;

  void change(Journey? value) {
    trip = value;
    notifyListeners();
  }
}

void main() {
  testWidgets(
    'cold idle, End and a delayed failed native post leave no live card',
    (tester) async {
      const live = MethodChannel('com.tbrnsb.daily_companion/journey_live');
      const fallback = MethodChannel(
        'dexterous.com/flutter/local_notifications',
      );
      final messenger = tester.binding.defaultBinaryMessenger;
      final pending = Completer<bool>();
      final calls = <String>[];
      messenger.setMockMethodCallHandler(live, (call) async {
        calls.add(call.method);
        if (call.method == 'show') return pending.future;
        return true;
      });
      messenger.setMockMethodCallHandler(fallback, (call) async {
        calls.add('plugin-${call.method}');
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(live, null);
        messenger.setMockMethodCallHandler(fallback, null);
      });
      final trips = _Trips();
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<JourneyProvider>(create: (_) => trips),
            ChangeNotifierProvider(create: (_) => ChecklistProvider()),
          ],
          child: const JourneyLiveUpdateWatcher(child: SizedBox()),
        ),
      );
      expect(calls, contains('hide'));
      calls.clear();
      trips.change(
        Journey(
          origin: 'Hill',
          destination: 'Lake',
          startTime: DateTime.now().subtract(const Duration(minutes: 1)),
        ),
      );
      await tester.pump();
      trips.change(null);
      await tester.pump();
      pending.complete(false);
      await tester.pump(const Duration(minutes: 1));
      expect(calls.where((s) => !s.startsWith('plugin-')), ['show', 'hide']);
      expect(calls, isNot(contains('plugin-show')));
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
