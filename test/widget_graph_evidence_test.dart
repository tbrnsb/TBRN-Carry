import 'dart:convert';
import 'dart:io';

import 'package:daily_companion/models/home_widget_snapshot.dart';
import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/services/home_widget_service.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_chart_colors.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/design_roles.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'visual_smoke_test.dart' show initTestStorage;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initTestStorage);

  test(
    'widget snapshot resolves the reference roles and each graph filter',
    () async {
      SharedPreferences.setMockInitialValues({});
      await StorageService().clear();
      final settings = SettingsProvider();
      await settings.load();
      final transactions = TransactionProvider();
      await transactions.initialize();
      final journeys = JourneyProvider();
      await journeys.initialize();
      final now = DateTime.now();
      final month = DateTime(now.year, now.month);
      for (final (category, value, days) in [
        (ExpenseCategory.utilities, 2400.0, 0),
        (ExpenseCategory.food, 2380.0, 1),
        (ExpenseCategory.shopping, 1980.0, 2),
        (ExpenseCategory.travel, 1530.0, 4),
      ]) {
        final date = now.subtract(Duration(days: days));
        await transactions.addTransaction(
          Expense(
            category: category,
            amount: value,
            description: 'Widget evidence',
            date: date.isBefore(month) ? month : date,
          ),
        );
      }
      await transactions.addTransaction(
        Income(
          category: 'salary',
          description: 'Widget evidence',
          amount: 2350,
          date: now,
        ),
      );
      final journey = await journeys.startJourney(
        origin: 'Ostervale',
        destination: 'Brindlecombe',
        plannedStart: now.subtract(const Duration(hours: 2, minutes: 25)),
      );

      for (final palette in AppPalette.values) {
        await settings.setPalette(palette);
        for (final mode in [ThemeMode.light, ThemeMode.dark]) {
          if (palette == AppPalette.gruvbox && mode == ThemeMode.light) {
            continue;
          }
          await settings.setThemeMode(mode);
          final snapshot = HomeWidgetSnapshotBuilder.build(
            settings: settings,
            transactions: transactions,
            journeys: journeys,
            now: now,
          );
          final scheme = settings.activeTheme.colorScheme;
          final roles = DesignRoles.forPalette(palette, scheme.brightness);
          final chart = AppCategoryColour.allBuiltInOn(
            roles.surface,
            scheme: scheme,
          );
          expect(
            snapshot.widgetPalette!['surface'],
            homeWidgetHex(roles.surface),
          );
          expect(snapshot.widgetPalette!['text'], homeWidgetHex(roles.text));
          expect(
            snapshot.widgetPalette!['primary'],
            homeWidgetHex(roles.primary),
          );
          expect(snapshot.widgetPalette!['heat'], homeWidgetHex(roles.data));
          expect(snapshot.widgetRanks['expenses'], hasLength(4));
          expect(snapshot.widgetRanks['all']!.map((row) => row.amount), [
            2400,
            2380,
            2350,
            1980,
            1530,
          ]);
          expect(snapshot.widgetRanks['income']!.single.amount, 2350);
          expect(snapshot.journey?.id, journey.id);
          for (final ranks in snapshot.widgetRanks.values) {
            for (final row in ranks) {
              expect(row.colour, homeWidgetHex(chart[row.label]!));
            }
          }
          final json =
              jsonDecode(jsonEncode(snapshot.toJson())) as Map<String, dynamic>;
          final restored = HomeWidgetSnapshot.fromJson(json);
          expect(restored.widgetPalette, snapshot.widgetPalette);
          expect(restored.widgetRanks['all']!.first.label, 'Utilities');
          const capture = String.fromEnvironment('WIDGET_ANDROID_FIXTURE');
          if (capture.isNotEmpty &&
              palette == AppPalette.everforest &&
              mode == ThemeMode.dark) {
            File(capture).writeAsStringSync(jsonEncode(snapshot.toJson()));
          }
        }
      }
    },
  );
}
