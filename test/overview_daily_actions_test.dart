import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/models/schedule.dart';
import 'package:daily_companion/screens/overview/overview_today.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/utils/civil_calendar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'Today links to due payments, both trip packs and the daily ledger',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 1000);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final today = DateTime(2026, 12, 22);
      final current = Journey(destination: 'Brindlecombe', startTime: today);
      final upcoming = Journey(
        destination: 'Ostervale',
        startTime: shiftDay(today, 1).add(const Duration(hours: 9)),
      );
      Checklist pack(String id, Journey trip, {bool checked = false}) =>
          Checklist(
            id: id,
            name: '${trip.title} pack',
            description: '',
            journeyId: trip.id,
            items: [
              ChecklistItem(
                id: '$id-heading',
                checklistId: id,
                name: 'Essentials',
                isGroup: true,
              ),
              ChecklistItem(
                checklistId: id,
                name: 'Water bottle',
                isChecked: checked,
                parentId: '$id-heading',
              ),
            ],
          );
      final bill = Schedule(
        name: 'Storage renewal',
        first: shiftDay(today, -1),
        minor: 1250,
        currency: Currency.usd,
      ).occurrence(0);
      final payday = Schedule(
        name: 'Contract payday',
        first: today,
        minor: 3000,
        currency: Currency.rs,
        payday: true,
      ).occurrence(0);
      final intents = <Object>[];

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkFor(AppPalette.dot),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.6)),
            child: child!,
          ),
          home: Scaffold(
            body: ListView(
              padding: AppSpacing.screenPadding,
              children: [
                OverviewToday(
                  now: today,
                  transactionCount: 1,
                  payments: [bill, payday],
                  checklists: [
                    pack('current', current),
                    pack('finished', upcoming, checked: true),
                    pack('upcoming', upcoming),
                  ],
                  runningJourney: current,
                  upcomingJourney: upcoming,
                  onOpenToday: () => intents.add('today'),
                  onOpenJourney: intents.add,
                  onOpenPack: (pack) => intents.add(pack.id),
                  onOpenPayment: (occurrence) => intents.add(occurrence.key),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Overdue since'), findsOneWidget);
      expect(find.textContaining(r'12.50 $'), findsOneWidget);
      expect(find.textContaining('Payday · Due today'), findsOneWidget);
      expect(find.textContaining('Starts tomorrow'), findsOneWidget);
      expect(find.textContaining('1 left to pack'), findsNWidgets(2));
      expect(find.text('1 entry'), findsOneWidget);

      expect(find.byKey(const ValueKey('overview-check-in')), findsNothing);

      for (final key in [
        'overview-next-bill',
        'overview-next-payday',
        'overview-next-journey',
        'overview-pack',
        'overview-next-pack',
        'overview-today-ledger',
      ]) {
        final target = find.byKey(ValueKey(key));
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
      }
      expect(intents, [
        bill.key,
        payday.key,
        upcoming,
        'current',
        'upcoming',
        'today',
      ]);
      expect(tester.takeException(), isNull);
    },
  );
}
