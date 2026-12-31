// Explicit fixture generator. Never call from the running application.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/models/island.dart';
import 'package:daily_companion/models/place_card.dart';
import 'package:daily_companion/models/money_plan.dart';
import 'package:daily_companion/models/payment_purpose.dart';
import 'package:daily_companion/models/schedule.dart';
import 'package:daily_companion/providers/budget_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/services/app_backup_service.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/utils/civil_calendar.dart';
import 'package:daily_companion/theme/app_palettes.dart';

import 'seed_fixture.dart';
import 'visual_smoke_test.dart' show initTestStorage;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initTestStorage);
  for (final full in [false, true]) {
    test('Generate, restore and spend against Kitchen, full=$full', () async {
      SharedPreferences.setMockInitialValues({});
      final db = StorageService();
      await db.clear();
      final now = DateTime.now();
      final day = DateTime(now.year, now.month, now.day);
      final prefs = SettingsProvider();
      await prefs.load();
      await prefs.setTransactionReminder(enabled: false);
      await prefs.setRecordTripPath(false);
      await prefs.chooseBackdrop('mountains-cycle');
      if (full) {
        await SeedFixture.seed();
        // Keep the sample from starting an active trip on the reader's phone.
        for (final j in await db.getAllJourneys()) {
          if (!j.completed && j.startTime.isBefore(now)) {
            await db.updateJourney(
              j.copyWith(
                startTime: day.add(const Duration(days: 3)),
                plannedEndTime: day.add(const Duration(days: 6)),
              ),
            );
          }
        }
        await prefs.setBirthday(
          day.add(const Duration(days: 1)),
          CivilCalendar.ad,
          true,
        );
        final card = PlaceCardDesign.parse(
          File('examples/Stillwater.card.json').readAsStringSync(),
        );
        await prefs.addPlaceCard(card);
        await prefs.customTheme(
          DesignFile.parse(
            File('examples/Juniper.theme.json').readAsStringSync(),
          ),
        );
        await prefs.setPalette(AppPalette.generic);
        final design = DesignFile.parse(
          File('examples/Fewa-day.island.json').readAsStringSync(),
        );
        await prefs.saveIsland(
          IslandSchedule(design, day, CivilCalendar.ad, 'daily', false),
        );
        await db.addLocation(
          Location(
            name: 'Courtyard café',
            icon: 'cafe',
            artwork: card.id,
            color: 'original',
            latitude: 27.679,
            longitude: 85.321,
            description: 'Inside the courtyard',
          ),
        );
        final budgets = BudgetProvider();
        await budgets.load();
        await budgets.setLimit(label: 'food', amount: 2500);
        budgets.dispose();
        for (final (name, minor, incoming, debt, days) in [
          ('Asha', 50000, false, true, 0),
          ('Milan', 125000, true, true, 1),
          ('Internet bill', 150000, false, false, 0),
          ('Payday', 8000000, true, false, 5),
        ]) {
          final date = day.add(Duration(days: days));
          await db.saveSchedule(
            Schedule(
              name: name,
              minor: minor,
              currency: Currency.rs,
              first: date,
              end: debt ? date : null,
              debt: debt,
              payday: incoming,
              categoryId: incoming
                  ? 'salary'
                  : debt
                  ? 'other'
                  : 'utilities',
            ),
          );
        }
        final start = day
            .subtract(const Duration(days: 4))
            .add(const Duration(hours: 8));
        final end = start.add(const Duration(hours: 1, minutes: 24));
        final route = Journey(
          customTitle: 'A morning in Patan',
          origin: 'Kupondole',
          destination: 'Mangal Bazaar',
          startTime: start,
          endTime: end,
          completed: true,
        );
        final trip = route.copyWith(
          stops: [
            route.stops.first.copyWith(arrivedAt: start),
            JourneyStop(
              journeyId: route.id,
              role: JourneyStopRole.waypoint,
              name: 'Courtyard café',
              arrivedAt: start.add(const Duration(minutes: 24)),
              departedAt: start.add(const Duration(minutes: 47)),
              order: 1,
            ),
            route.stops.last.copyWith(order: 2, arrivedAt: end),
          ],
        );
        const coords = [
          (0, 0),
          (3, 1),
          (5, 3),
          (8, 4),
          (11, 3),
          (16, 2),
          (17, 3),
          (19, 4),
          (21, 8),
          (27, 8),
          (27, 13),
          (30, 16),
          (34, 15),
          (36, 14),
          (36, 12),
          (44, 13),
          (48, 17),
          (52, 14),
          (57, 14),
          (57, 19),
          (61, 22),
        ];
        final track = JourneyTrack(
          journeyId: route.id,
          points: [
            for (final (i, v) in coords.indexed)
              TrackPoint(
                latitude: 27.683 - v.$2 * .00045,
                longitude: 85.312 + v.$1 * .00023,
                at: start.add(
                  Duration(minutes: i == coords.length - 1 ? 84 : 4 * i),
                ),
              ),
          ],
          updatedAt: end,
        );

        await db.addJourney(trip);
        await db.saveJourneyTrack(track);
      }
      final ledger = TransactionProvider();
      await ledger.initialize();
      // Build 4015 protects the full income for a savings row. Two rows
      // preserve the same split in that version and newer versions.
      expect(
        await ledger.addTransaction(
          Income(
            amount: 70000,
            description: 'Salary · everyday',
            category: 'salary',
            date: day,
          ),
        ),
        isTrue,
      );
      expect(
        await ledger.addTransaction(
          Income(
            amount: 10000,
            description: 'Salary · savings',
            category: 'salary',
            date: day,
            purpose: IncomePurpose.savings,
          ),
        ),
        isTrue,
      );
      final kitchen = (await ledger.createTransactionCategory(
        const CustomCategory(
          name: 'Kitchen',
          iconKey: 'restaurant',
          colorValue: 0xffa66026,
        ),
      ))!;
      final s = ledger.money();
      await ledger.editPlan(s, (plan) {
        plan.groups['home'] = 'Home';
        plan.fundCategory(kitchen.id, 'home', s.window.start, 500000);
        plan.fundCategory('utilities', 'home', s.window.start, 700000);
        plan.presets['Payday'] = {kitchen.id: 500000, 'utilities': 700000};
        plan.showDaily = true;
        plan.ideas['headphones'] = PurchaseIdea(
          'headphones',
          'Headphones',
          450000,
          review: day.add(const Duration(days: 3)),
        );
        if (full) {
          plan.groups['out'] = 'Going out';
          plan.fundCategory('food', 'out', s.window.start, 250000);
          plan.fundCategory('travel', 'out', s.window.start, 300000);
          plan.pots['rain'] = SavingPot(
            'Monsoon trip',
            target: 1200000,
            deadline: DateTime(now.year + 1, 6, 1),
          );
        }
      });
      Expense groceries(double amount) => Expense(
        amount: amount,
        category: ExpenseCategory.other,
        customCategoryId: kitchen.id,
        customCategoryName: 'Kitchen',
        description: 'Rice and spices',
        date: now,
      );
      expect(await ledger.addTransaction(groceries(500)), isTrue);
      final before = ledger.money();
      if (!full) {
        expect(before.free, 5800000);
        expect(before.everyday, 6950000);
        expect(before.groupHeld('home'), 1150000);
      }
      final payload = await AppBackupService.create();
      final text = const JsonEncoder.withIndent('  ')
          .convert(payload)
          .replaceAll('[Fixture] ', 'Demo · ');
      ledger.dispose();
      prefs.dispose();
      await db.clear();
      await (await SharedPreferences.getInstance()).clear();
      final support = await Directory.systemTemp.createTemp('companion-demo');
      addTearDown(() => support.delete(recursive: true));
      await AppBackupService.restore(
        jsonDecode(text) as Map<String, dynamic>,
        supportDirectory: () async => support,
      );
      final restored = TransactionProvider();
      await restored.initialize();
      addTearDown(restored.dispose);
      final snapshot = restored.money();
      expect(snapshot.categories[kitchen.id]!.left, 450000);
      expect(snapshot.everyday, before.everyday);
      expect(snapshot.free, before.free);
      if (full) {
        expect(db.schedules, hasLength(4));
        expect((await db.getAllJourneyTracks()).single.points, hasLength(21));
      }
      expect(await restored.addTransaction(groceries(250.75)), isTrue);
      expect(restored.money().categories[kitchen.id]!.left, 424925);
      expect(restored.money().free, snapshot.free);
      final out = Directory(
        Platform.environment['COMPANION_DEMO'] ?? 'build/demo',
      )..createSync(recursive: true);
      File('${out.path}/${full ? "TBRN-Carry-sample" : "Kitchen-only"}.json')
          .writeAsStringSync(text);
    });
  }
}
