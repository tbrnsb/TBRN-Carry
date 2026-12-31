import 'package:clock/clock.dart';

import 'locations/place_timeline_screen.dart';
import '../widgets/theme_landscape.dart';
import '../widgets/app_icon_controls.dart' show themeGridOrder;
import '../widgets/imported_theme_preview.dart';
import '../widgets/feedback_controls.dart';
import '../widgets/slide_segmented.dart';
import '../models/island.dart';
import '../services/daily_check_in_store.dart';
import '../widgets/journey_stop_threshold_row.dart';
import 'journeys/road_comparison_screen.dart';
import 'settings/festival_settings.dart';
import 'settings/island_studio.dart';
import 'settings/automatic_backup_panel.dart';
import 'settings/backup_folder.dart';
import '../services/automatic_backup.dart';
import 'budgets/money_plan_screen.dart';
import 'commutes/commute_privacy_screen.dart';

import 'package:shared_preferences/shared_preferences.dart';

import 'reviews/reviews_screen.dart';
import '../services/commute_provider.dart';
import '../services/place_timeline.dart';

import 'package:flutter/material.dart';

import '../providers/schedule_provider.dart';
import '../utils/civil_calendar.dart';
import '../utils/format.dart';

import 'package:provider/provider.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/budget_provider.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/journey_track_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/savings_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/services/app_backup_service.dart';
import 'package:daily_companion/services/csv_export.dart';
import 'package:daily_companion/services/photo_store.dart';
import 'package:daily_companion/screens/transactions/csv_import_sheet.dart';
import 'package:daily_companion/screens/transactions/archived_transactions_screen.dart';
import 'package:daily_companion/screens/budgets/budgets_screen.dart';
import 'package:daily_companion/screens/map/map_screen.dart';
import 'package:daily_companion/screens/settings/category_management_screen.dart';
import 'package:daily_companion/screens/settings/help_screen.dart';
import 'package:daily_companion/screens/settings/notification_settings_rows.dart';
import 'package:daily_companion/screens/settings/nudge_voice_screen.dart';
import 'package:daily_companion/screens/app_icon_screen.dart';
import 'package:daily_companion/screens/settings/widgets_screen.dart';
import 'package:daily_companion/screens/theme_preview_screen.dart';
import 'package:daily_companion/screens/trash_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/design_roles.dart';
import 'package:daily_companion/utils/number_style.dart';
import 'package:daily_companion/tutorial/practice_mode.dart';
import 'package:daily_companion/tutorial/tutorial_controller.dart';
import 'package:daily_companion/tutorial/tutorial_target.dart';
import 'package:daily_companion/widgets/app_gear.dart';
import 'package:daily_companion/widgets/app_icon_preview.dart';
import 'package:daily_companion/widgets/app_snack_bar.dart';
import 'package:daily_companion/widgets/settings_controls.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, bool showAllSettings = false})
    : _topic = showAllSettings ? _SettingsTopic.all : null;

  const SettingsScreen._topic(this._topic);

  final _SettingsTopic? _topic;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  String _query = '';
  String? _sectionFilter;
  int? _tip;
  bool _hideTip = false;
  Widget _tipRow(SettingsProvider settings) {
    final tips = <(IconData, String, VoidCallback)>[
      (
        Icons.notifications_none_rounded,
        settings.transactionReminderEnabled
            ? 'Pick a time for your daily money reminder.'
            : 'Set a reminder to log today’s spending.',
        () => _openTopic(_SettingsTopic.alerts),
      ),
      (
        Icons.widgets_outlined,
        'Put your balance on the home screen. You can hide the amounts.',
        () => _openTopic(_SettingsTopic.widgets),
      ),
      (
        Icons.landscape_outlined,
        'Change the scenery on Overview each morning.',
        () => _pushThenReload('islands', const IslandStudio()),
      ),
      if (Theme.of(context).platform == TargetPlatform.android)
        (
          Icons.folder_copy_outlined,
          'Keep a daily backup in a folder you choose.',
          () => _openTopic(_SettingsTopic.data),
        ),
      (
        Icons.account_balance_wallet_outlined,
        'Keep part of your salary in a savings pot.',
        () => MoneyPlanScreen.open(context, tab: 1),
      ),
    ];
    final i = _tip ?? clock.now().day % tips.length;
    final (icon, text, open) = tips[i];
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon),
      title: Text(text, style: Theme.of(context).textTheme.bodyMedium),
      onTap: open,
      trailing: IconButton(
        tooltip: 'Next tip',
        icon: const Icon(Icons.navigate_next_rounded),
        onPressed: () => setState(() {
          _tip = (i + 1) % tips.length;
          _hideTip = _tip == clock.now().day % tips.length;
        }),
      ),
    );
  }

  StorageCounts? _counts;

  @override
  void initState() {
    super.initState();
    _loadCounts();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  /// Pushes [screen], then re-reads the counts.
  ///
  /// The counts are read ONCE in initState, so a category added or deleted on
  /// the Categories screen left this page saying "1 yours" after the only one
  /// had been deleted -- the number was true when it was read and wrong by the
  /// time it was on screen again.
  ///
  /// AWAITED and reloaded on the way back, rather than reloading in
  /// [didChangeDependencies]: that fires on every provider tick, and the count
  /// only changes when one of the two screens this page pushes has been used.
  ///
  /// The route keeps a name under [AppGearButton.settingsRoutePrefix] so the
  /// gear still knows it is inside Settings and hides itself. A screen opened
  /// from here is reached by the back arrow, and a gear offering to re-open the
  /// page you came from is the thing that change exists to prevent.
  Future<void> _pushThenReload(String name, Widget screen) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        settings: RouteSettings(
          name: '${AppGearButton.settingsRoutePrefix}/$name',
        ),
        builder: (_) => screen,
      ),
    );
    await _loadCounts();
  }

  Future<void> _loadCounts() async {
    try {
      final counts = await StorageService().getStorageCounts();
      if (!mounted) return;
      setState(() => _counts = counts);
    } catch (e) {
      // A count that cannot be read is not worth failing the screen over; the
      // section falls back to its "checking" copy.
      if (!mounted) return;
      setState(() => _counts = null);
    }
  }

  /// Reloads every provider that caches records, then the counts.
  ///
  /// Both matter after any change made straight to storage. The counts used to
  /// live in the Data section alone, so a change elsewhere left the "Stored on
  /// this device" numbers showing what was there before.
  Future<void> _reloadEverything() async {
    // A restored backup also replaces the preferences (theme, currency, number
    // style, budget limits), so the providers that hold them must re-read as
    // well as the box-backed lists.
    final settings = context.read<SettingsProvider>();
    final budgets = context.read<BudgetProvider>();
    final providers = _DataProviders.read(context);
    await settings.load();
    await budgets.load();
    await providers.reload();
    if (!mounted) return;
    await _loadCounts();
  }

  Future<void> _openTopic(_SettingsTopic topic) {
    FocusScope.of(context).unfocus();
    final screen = topic == _SettingsTopic.help
        ? const HelpScreen()
        : topic == _SettingsTopic.widgets
        ? const WidgetsScreen()
        : SettingsScreen._topic(topic);
    return _pushThenReload(topic.name, screen);
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final inPractice =
        PracticeMode.active ||
        (TutorialController.maybeOf(context)?.isPracticing ?? false);
    final topic = widget._topic ?? (inPractice ? _SettingsTopic.all : null);
    final query = _query.trim().toLowerCase();
    if (topic == null && query.isEmpty) {
      return _buildDirectory(context, settings);
    }

    // The page as data first: each row carries the words it can be found by,
    // including its current value. Filtering never rebuilds a row into a
    // different shape, so switches, chevrons and values stay exactly as they
    // were.
    final groups = <_SettingsGroup>[
      // Display first: it is the one setting that changes how every other
      // screen here looks, so it belongs above the preferences it governs.
      const _SettingsGroup(
        title: 'Display',
        topic: _SettingsTopic.appearance,
        entries: [
          _SettingsEntry(
            child: _DisplayScaleRow(),
            searchText: 'display scale size zoom dpi text 0.5 0.75 1 1.25 1.5',
          ),
        ],
      ),
      // Feedback next: it is a preference about how every control answers the
      // hand, so it belongs beside the display settings rather than at the
      // bottom of the page.
      _SettingsGroup(
        title: 'Feedback',
        topic: _SettingsTopic.appearance,
        entries: [
          _SettingsEntry(
            searchText:
                'haptic feedback vibration buzz tactile tap selection save',
            child: SettingsSwitchRow(
              key: const ValueKey('settings-row-haptic-feedback'),
              label: 'Haptic feedback',
              supporting: 'Light vibration on taps, selections and saves',
              value: settings.hapticFeedbackEnabled,
              onChanged: settings.setHapticFeedback,
            ),
          ),
          _SettingsEntry(
            searchText: 'receipt printer sound audio volume',
            child: SettingsSwitchRow(
              key: const ValueKey('settings-row-printer-sound'),
              label: 'Receipt sound',
              supporting: 'Uses media volume when the ringer is on',
              value: settings.printerSoundEnabled,
              onChanged: settings.setPrinterSound,
            ),
          ),
          _SettingsEntry(
            searchText: 'receipt colour paper style theme match classic ivory',
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Receipt style',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 12),
                  SlideSegmented(
                    key: const ValueKey('receipt-style'),
                    labels: const ['Classic', 'Match theme'],
                    selectedIndex: settings.matchReceipt ? 1 : 0,
                    onChanged: (index) => settings.setMatchReceipt(index == 1),
                  ),
                  if (settings.matchReceipt &&
                      settings.themeFile == null &&
                      settings.palette == AppPalette.gruvbox) ...[
                    const SizedBox(height: 12),
                    SlideSegmented(
                      key: const ValueKey('gruvbox-paper'),
                      labels: const ['Light paper', 'Dark paper'],
                      selectedIndex: settings.lightGruvboxPaper ? 0 : 1,
                      onChanged: (index) =>
                          settings.setLightGruvboxPaper(index == 0),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    !settings.matchReceipt
                        ? 'Ivory paper and green ink in every theme.'
                        : settings.themeFile != null
                        ? 'Uses the receipt colour from your imported theme.'
                        : 'The layout and paper follow your theme.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
          const _SettingsEntry(
            searchText: 'adjust vibration and volume haptics intensity strength test pulses printer sound',
            child: FeedbackControls(),
          ),
        ],
      ),
      // Alerts next. It is not a preference, it is a precondition: when
      // the system permission is off, every alert the app can show is
      // dropped by the phone in silence. A row that decides whether
      // everything else here can mean anything is worth seeing first.
      _SettingsGroup(
        title: 'Alerts',
        topic: _SettingsTopic.alerts,
        entries: [
          const _SettingsEntry(
            child: SettingsNotificationsRow(),
            searchText: 'alerts notifications permission sound',
          ),
          const _SettingsEntry(
            child: SettingsDailyReminderRow(transaction: true),
            searchText: 'log a transaction reminder daily at',
          ),
          const _SettingsEntry(
            child: SettingsDailyReminderRow(transaction: false),
            searchText: 'start a journey reminder daily at',
          ),
          const _SettingsEntry(
            child: WeeklyReminderRow('Midweek plan'),
            searchText: 'midweek plan spending reminder Wednesday',
          ),
          const _SettingsEntry(
            child: WeeklyReminderRow('Weekend review'),
            searchText: 'weekend bills reminder Friday',
          ),
          _SettingsEntry(
            searchText: 'leaving stops pack checklist departure',
            child: SettingsSwitchRow(
              label: 'Check my pack at stops',
              supporting: 'Remind me when I leave with items still unchecked.',
              value: settings.packReminders,
              onChanged: settings.setPackReminders,
            ),
          ),
          _SettingsEntry(
            searchText: 'monthly review reminder budget month reports alerts',
            child: SettingsSwitchRow(
              label: 'Monthly review reminder',
              supporting: 'At 9 am on the first day of each budget month.',
              value: settings.reviewsSince != null,
              onChanged: settings.setReviewReminder,
            ),
          ),
        ],
      ),
      _SettingsGroup(
        title: 'Appearance',
        topic: _SettingsTopic.appearance,
        entries: [
          _SettingsEntry(
            searchText:
                'theme appearance ${settings.themeName} '
                '${settings.palette.name}',
            child: SettingsOptionRow<Object>(
              key: const ValueKey('settings-row-theme'),
              label: 'Theme',
              options: [...settings.themeFiles, ...themeGridOrder],
              selectedOption: settings.themeFile ?? settings.palette,
              value: settings.themeName,
              titleOf: (p) =>
                  p is DesignFile ? p.name : (p as AppPalette).label,
              subtitleOf: (p) => p is DesignFile
                  ? 'Imported theme'
                  : (p as AppPalette).description,
              swatchOf: (p) => p is DesignFile
                  ? ThemeInks.imported(p)
                  : ThemeInks(p as AppPalette),
              badgeOf: (p) => p == AppTheme.defaultPalette ? 'Default' : null,
              onSelected: (p) => p is DesignFile
                  ? settings.customTheme(p)
                  : settings.setPalette(p as AppPalette),
              onPreview: (p) => p is DesignFile
                  ? _previewImported(context, settings, p, true)
                  : _previewTheme(context, settings, p as AppPalette),
            ),
          ),
          _SettingsEntry(
            searchText:
                'brightness ${settings.palette.labelForVariant(settings.variant)}',
            child: SettingsOptionRow<ThemeVariant>(
              key: const ValueKey('settings-row-brightness'),
              label: 'Brightness',
              options: settings.palette.variants,
              value: settings.palette.labelForVariant(settings.variant),
              titleOf: (v) => settings.palette.labelForVariant(v),
              onSelected: settings.setVariant,
            ),
          ),
          _SettingsEntry(
            searchText: 'app icon launcher logo mono monochrome follow theme',
            child: SettingsNavRow(
              key: const ValueKey('settings-row-app-icon'),
              label: 'App icon',
              // The 24dp preview sits in the LABEL row, immediately after the
              // name. It shows the effective pack (follow ? live : fixed,
              // Generic -> last applied) without moving the value or chevron
              // off the column every other row ends on. The App icon screen
              // still owns the full-size preview.
              labelSuffix: AppIconPreview(
                key: const ValueKey('settings-app-icon-preview'),
                palette: _appIconPreviewPalette(settings),
                mono: settings.iconMono,
                size: 24,
              ),
              valueWrap: true,
              supporting: _appIconSupporting(settings),
              value: _appIconValue(settings),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  settings: const RouteSettings(
                    name: '${AppGearButton.settingsRoutePrefix}/app-icon',
                  ),
                  builder: (_) => const AppIconScreen(),
                ),
              ),
            ),
          ),
        ],
      ),
      _SettingsGroup(
        title: 'Widgets',
        topic: _SettingsTopic.widgets,
        entries: [
          _SettingsEntry(
            searchText:
                'choose a preset widgets 7 presets home screen launcher',
            child: TutorialTarget(
              name: 'settings.widgets',
              child: SettingsNavRow(
                key: const ValueKey('settings-row-widgets'),
                label: inPractice ? 'Widgets' : 'Choose a preset',
                value: '7 presets',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const WidgetsScreen(),
                  ),
                ),
              ),
            ),
          ),
          // The voice has its own screen. "Nudge voice" is what the owner
          // searches for, and it stays a direct row with the current tone on
          // the right.
          _SettingsEntry(
            searchText:
                'nudge voice ${settings.nudgeVoice.label} '
                '${settings.nudgeVoice.sample} gentle sassy dramatic plain off '
                'widget',
            child: SettingsNavRow(
              key: const ValueKey('settings-row-nudge-voice'),
              label: 'Nudge voice',
              value: settings.nudgeVoice.label,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  settings: const RouteSettings(
                    name: '${AppGearButton.settingsRoutePrefix}/nudge-voice',
                  ),
                  builder: (_) => const NudgeVoiceScreen(),
                ),
              ),
            ),
          ),
        ],
      ),
      _SettingsGroup(
        title: 'Privacy',
        topic: _SettingsTopic.widgets,
        entries: [
          _SettingsEntry(
            searchText: 'hide widget amounts widget',
            child: SettingsSwitchRow(
              key: const ValueKey('settings-row-hide-widget-amounts'),
              label: 'Hide widget amounts',
              value: settings.hideWidgetAmounts,
              onChanged: settings.setHideWidgetAmounts,
            ),
          ),
        ],
      ),
      _SettingsGroup(
        title: 'Formats',
        topic: _SettingsTopic.money,
        entries: [
          _SettingsEntry(
            searchText:
                'number format ${settings.numberStyle.label} '
                '${settings.numberStyle.title}',
            child: SettingsOptionRow<NumberStyle>(
              key: const ValueKey('settings-row-number-style'),
              label: 'Number format',
              options: NumberStyle.values,
              value: settings.numberStyle.label,
              titleOf: (s) => s.label,
              subtitleOf: (s) => s.title,
              onSelected: settings.setNumberStyle,
              // The label is an example — `1,234,567.89` — and the decimals
              // are the part a small phone was cutting off. Shrunk, the
              // whole shape is readable at 360 logical pixels.
              shrinkValue: true,
            ),
          ),
          _SettingsEntry(
            searchText:
                'currency ${settings.currency.name} '
                '${settings.currency.code} ${settings.currency.title}',
            child: SettingsOptionRow<Currency>(
              key: const ValueKey('settings-row-currency'),
              label: 'Currency',
              options: Currency.values,
              value: settings.currency.name,
              titleOf: (c) => '${c.name}  ${c.title}',
              subtitleOf: (c) => c.code,
              onSelected: _selectCurrency,
            ),
          ),
        ],
      ),
      _SettingsGroup(
        title: 'Calendars',
        topic: _SettingsTopic.money,
        entries: [
          _SettingsEntry(
            searchText:
                'display calendar gregorian nepali bikram sambat bs dates',
            child: SettingsOptionRow<CivilCalendar>(
              label: 'Display calendar',
              options: CivilCalendar.values,
              value: settings.displayCalendar.name.toUpperCase(),
              titleOf: (c) => c.label,
              subtitleOf: (c) => c.format(DateTime.now()),
              onSelected: settings.setDisplayCalendar,
            ),
          ),
          _SettingsEntry(
            searchText:
                'budget calendar gregorian nepali bikram sambat bs months',
            child: SettingsOptionRow<CivilCalendar>(
              label: 'Budget calendar',
              options: CivilCalendar.values,
              value: _budgetChoice(settings),
              titleOf: (c) => c.label,
              subtitleOf: (c) => c.title(DateTime.now()),
              onSelected: _chooseBudgetCalendar,
            ),
          ),
          _SettingsEntry(
            searchText:
                'festival dates automatic updates nepal holidays dashain tihar',
            child: ListenableBuilder(
              listenable: settings.festivals,
              builder: (_, _) => SettingsNavRow(
                label: 'Festival dates',
                value: settings.festivals.automatic ? 'Automatic' : 'Manual',
                onTap: () => showFestivalSettings(context, settings.festivals),
              ),
            ),
          ),
        ],
      ),
      _SettingsGroup(
        title: 'Spending',
        topic: _SettingsTopic.money,
        entries: [
          _SettingsEntry(
            searchText: 'money plan payday savings preset spending groups',
            child: TextButton.icon(
              onPressed: () => MoneyPlanScreen.open(context),
              icon: const Icon(Icons.account_balance_wallet_outlined),
              label: const Text('Money plan'),
            ),
          ),
          _SettingsEntry(
            searchText: 'budgets ${_budgetSummary(context)} customize',
            child: SettingsNavRow(
              label: 'Budgets',
              value: _budgetSummary(context),
              onTap: () => _pushThenReload('budgets', const BudgetsScreen()),
            ),
          ),
          _SettingsEntry(
            searchText: 'categories ${_categorySummary(context)} customize',
            child: TutorialTarget(
              name: 'settings.categories',
              child: SettingsNavRow(
                label: 'Categories',
                value: _categorySummary(context),
                onTap: () {
                  TutorialController.maybeOf(context)
                      ?.signal('settings.categories');
                  _pushThenReload(
                    'categories',
                    const CategoryManagementScreen(),
                  );
                },
              ),
            ),
          ),
          _SettingsEntry(
            searchText: 'monthly annual year review reports share export pdf',
            child: SettingsNavRow(
              label: 'Reviews and PDFs',
              onTap: () => ReviewsScreen.open(context),
            ),
          ),
        ],
      ),
      _SettingsGroup(
        title: 'Journeys',
        topic: _SettingsTopic.journeys,
        entries: [
          _SettingsEntry(
            searchText: 'enable map journeys map',
            child: SettingsSwitchRow(
              key: const ValueKey('settings-row-enable-map'),
              label: 'Enable map',
              value: settings.enableMap,
              onChanged: settings.setEnableMap,
            ),
          ),
          if (!PracticeMode.active && context.watch<PlaceTimeline?>() != null)
            _SettingsEntry(
              searchText: 'timeline places location history visits',
              child: SettingsNavRow(
                label: 'Place timeline',
                value: context.watch<PlaceTimeline?>()!.enabled ? 'On' : 'Off',
                onTap: () =>
                    _pushThenReload('timeline', const PlaceTimelineScreen()),
              ),
            ),
          _SettingsEntry(
            searchText: 'record trip path journey gps',
            child: SettingsSwitchRow(
              key: const ValueKey('settings-row-record-path'),
              label: 'Record trip path',
              value: settings.recordTripPath,
              onChanged: (value) async {
                final tracks = context.read<JourneyTrackProvider>();
                await settings.setRecordTripPath(value);
                if (!context.mounted) return;
                if (value) {
                  final allowed = await context
                      .read<LocationProvider>()
                      .requestPermission();
                  if (!context.mounted) return;
                  if (!allowed) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Location permission is needed to record the path.',
                        ),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  }
                }
                if (!context.mounted) return;
                await tracks.sync(
                  activeJourney: context.read<JourneyProvider>().activeJourney,
                  enabled: value,
                  watchArrivals: settings.autoSaveStops,
                );
              },
            ),
          ),
          _SettingsEntry(
            searchText: 'auto-save stops journey',
            child: SettingsSwitchRow(
              key: const ValueKey('settings-row-auto-stops'),
              label: 'Auto-save stops',
              value: settings.autoSaveStops,
              onChanged: (value) async {
                if (value) {
                  final allowed = await context
                      .read<LocationProvider>()
                      .requestPermission();
                  if (!context.mounted) return;
                  if (!allowed) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Location permission is needed to detect stops.',
                        ),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                    return;
                  }
                }
                await settings.setAutoSaveStops(value);
              },
            ),
          ),
          if (settings.autoSaveStops)
            const _SettingsEntry(
              searchText: 'suggest stop after automatic stop detection minimum duration threshold',
              child: JourneyStopThresholdRow(),
            ),
          if (context.watch<CommuteProvider?>() != null)
            _SettingsEntry(
              searchText: 'commute privacy home arrival notification background departure detection forgotten trips visits',
              child: SettingsNavRow(
                label: 'Commute privacy',
                supporting: 'Destination alerts and visit history',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => const CommutePrivacyScreen(),
                  ),
                ),
              ),
            ),
          _SettingsEntry(
            searchText:
                'offline roads patan nepal matching download walking paths',
            child: SettingsNavRow(
              label: 'Offline roads',
              value: 'Nepal',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => const RoadComparisonScreen(),
                ),
              ),
            ),
          ),
          if (settings.enableMap)
            _SettingsEntry(
              searchText: 'open map journeys map',
              child: SettingsNavRow(
                label: 'Open map',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const MapScreen()),
                ),
              ),
            ),
        ],
      ),
      _SettingsGroup(
        title: 'Data and backup',
        topic: _SettingsTopic.data,
        entries: [
          _SettingsEntry(
            searchText:
                'data and backup automatic schedule daily weekly monthly folder restore export import csv '
                'remove all stored on this device',
            child: _DataSection(
              counts: _counts,
              onReload: _reloadEverything,
              standalone: widget._topic == _SettingsTopic.data,
            ),
          ),
          // The trash entry is HIDDEN when empty, rather than present
          // and leading to a screen with nothing on it.
          if ((_counts?.trashedTransactions ?? 0) > 0)
            _SettingsEntry(
              searchText: 'trash deleted restore',
              child: _TrashRow(count: _counts!.trashedTransactions),
            ),
          // The archive entry is ALWAYS present, even at zero, so the way back
          // to a restored record is discoverable before anything has been
          // archived. It states None while empty. Places and transactions
          // share the screen, so either kind counts toward the same figure.
          _SettingsEntry(
            searchText: 'archived archive restore hidden totals',
            child: _ArchivedRow(
              count:
                  (_counts?.archivedTransactions ?? 0) +
                  (_counts?.archivedPlaces ?? 0),
            ),
          ),
        ],
      ),
      _SettingsGroup(
        title: 'Help',
        topic: _SettingsTopic.help,
        entries: [
          _SettingsEntry(
            child: SettingsNavRow(
              key: const ValueKey('settings-row-help'),
              label: 'How this works',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const HelpScreen()),
              ),
            ),
            searchText: 'help how this works',
          ),
        ],
      ),
    ];

    if (topic != null && topic != _SettingsTopic.all) {
      return _buildTopic(context, topic, groups);
    }

    final terms = query.split(RegExp(r'\s+'));
    final visibleGroups = <_SettingsGroup>[];
    for (final group in groups) {
      if (_sectionFilter != null && group.title != _sectionFilter) continue;
      final sectionMatches = group.title.toLowerCase().contains(query);
      final rows = query.isEmpty || sectionMatches
          ? group.entries
          : group.entries.where((entry) {
              final searchable =
                  '${entry.searchText} ${group.title} ${group.topic.title}'
                      .toLowerCase();
              return terms.every(searchable.contains);
            }).toList();
      if (rows.isNotEmpty) {
        visibleGroups.add(
          _SettingsGroup(title: group.title, topic: group.topic, entries: rows),
        );
      }
    }

    if (topic == null) {
      return _buildDirectory(context, settings, results: visibleGroups);
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(widget._topic == null ? 'Settings' : 'All settings'),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Filter by section',
            icon: const Icon(Icons.segment_rounded),
            initialValue: _sectionFilter ?? '',
            onSelected: (section) {
              FocusScope.of(context).unfocus();
              _searchController.text = section;
              setState(() {
                _query = section;
                _sectionFilter = section.isEmpty ? null : section;
              });
              if (_scrollController.hasClients) _scrollController.jumpTo(0);
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: '', child: Text('All settings')),
              for (final group in groups)
                PopupMenuItem(value: group.title, child: Text(group.title)),
            ],
          ),
          IconButton(
            tooltip: 'Open the guide',
            icon: const Icon(Icons.help_outline_rounded),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const HelpScreen()),
            ),
          ),
        ],
      ),
      body: SettingsQuietScope(
        quiet: true,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              controller: _scrollController,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.xs,
                AppSpacing.md,
                AppSpacing.xl,
              ),
              children: [
                _searchField(),
                if (query.isNotEmpty && visibleGroups.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.sm),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        _resultCount(visibleGroups),
                        style: AppType.meta(Theme.of(context).colorScheme),
                      ),
                    ),
                  ),
                const SizedBox(height: AppSpacing.sm),
                // The results cross-fade when the query changes, including the
                // switch to and from "No settings found". The search field stays
                // outside the switcher, so its focus, selection and clear button
                // never leave the tree mid-transition. Reduced motion swaps
                // instantly rather than fading.
                AnimatedSwitcher(
                  duration:
                      MediaQuery.maybeOf(context)?.disableAnimations ?? false
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeOutCubic,
                  // Top-align the outgoing and incoming lists: centring them in
                  // the taller old child would make the whole page jump as the
                  // fade finishes.
                  layoutBuilder: (currentChild, previousChildren) => Stack(
                    alignment: Alignment.topCenter,
                    children: [...previousChildren, ?currentChild],
                  ),
                  transitionBuilder: (child, animation) =>
                      FadeTransition(opacity: animation, child: child),
                  child: Column(
                    key: ValueKey<String>('settings-results-$query'),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (query.isNotEmpty && visibleGroups.isEmpty)
                        const _SettingsEmptySearch()
                      else
                        for (var i = 0; i < visibleGroups.length; i++) ...[
                          if (i > 0) const SizedBox(height: AppSpacing.md),
                          _SettingsSection(
                            title: visibleGroups[i].title,
                            children: [
                              for (final entry in visibleGroups[i].entries)
                                entry.child,
                            ],
                          ),
                        ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDirectory(
    BuildContext context,
    SettingsProvider settings, {
    List<_SettingsGroup>? results,
  }) {
    final roles = DesignRoles.of(context);
    Widget row(_SettingsTopic topic, String supporting) =>
        _SettingsDirectoryRow(
          topic: topic,
          supporting: supporting,
          onTap: () => _openTopic(topic),
        );

    final topics = [
      (
        title: 'Preferences',
        items: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.landscape_outlined),
            title: const Text('Overview islands'),
            subtitle: const Text('Festivals, custom scenes and themes'),
            trailing: const Icon(Icons.arrow_forward_rounded),
            onTap: () => _pushThenReload('islands', const IslandStudio()),
          ),
          row(_SettingsTopic.widgets, 'Themes, sizes and privacy'),
          _AlertsDirectoryRow(onTap: () => _openTopic(_SettingsTopic.alerts)),
          row(
            _SettingsTopic.money,
            '${settings.currency.code} · formats, calendars, budgets',
          ),
        ],
      ),
      (
        title: 'Records and support',
        items: [
          row(_SettingsTopic.journeys, 'Tracking, stops and offline maps'),
          row(
            _SettingsTopic.data,
            Theme.of(context).platform == TargetPlatform.android
                ? 'Automatic backup, restore and CSV'
                : 'Backups, CSV files and archives',
          ),
          row(_SettingsTopic.help, 'How to use the app'),
        ],
      ),
    ];

    return Scaffold(
      backgroundColor: roles.bg,
      appBar: AppBar(
        backgroundColor: roles.bg,
        actions: [
          TextButton.icon(
            key: const ValueKey('settings-all'),
            onPressed: () => _openTopic(_SettingsTopic.all),
            icon: const Icon(Icons.format_list_bulleted_rounded, size: 17),
            label: const Text('All settings'),
          ),
          const SizedBox(width: 14),
        ],
      ),
      body: _directoryList(
        children: [
          const _SettingsHeading('Settings', root: true),
          const SizedBox(height: 16),
          _searchField(),
          if (results != null) ...[
            const SizedBox(height: 20),
            if (results.isEmpty)
              const _SettingsEmptySearch()
            else ...[
              Semantics(
                liveRegion: true,
                child: Text(
                  _resultCount(results),
                  style: AppType.meta(Theme.of(context).colorScheme),
                ),
              ),
              for (final group in results)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: _SettingsSection(
                    title: group.title == group.topic.title
                        ? group.title
                        : '${group.topic.title} · ${group.title}',
                    children: [for (final entry in group.entries) entry.child],
                  ),
                ),
            ],
          ] else ...[
            if (!_hideTip) _tipRow(settings),
            const SizedBox(height: 12),
            _AppearanceTicket(
              palette: settings.palette,
              variant: settings.variant,
              displayScale: settings.displayScale,
              hapticsEnabled: settings.hapticFeedbackEnabled,
              onTap: () => _openTopic(_SettingsTopic.appearance),
            ),
            for (final directory in topics) ...[
              Padding(
                padding: const EdgeInsets.only(top: 26, bottom: 9),
                child: Semantics(
                  header: true,
                  child: Text(
                    directory.title,
                    style: AppType.rowTitle(Theme.of(context).colorScheme)
                        .copyWith(color: roles.text, fontSize: 17),
                  ),
                ),
              ),
              Divider(height: 1, color: roles.line),
              for (final item in directory.items) ...[
                item,
                Divider(height: 1, color: roles.line),
              ],
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildTopic(
    BuildContext context,
    _SettingsTopic topic,
    List<_SettingsGroup> groups,
  ) {
    final roles = DesignRoles.of(context);
    List<Widget> entries(String section) => [
      for (final group in groups)
        if (group.topic == topic && group.title == section)
          for (final entry in group.entries) entry.child,
    ];

    if (topic == _SettingsTopic.appearance) {
      return _appearanceControls(
        context,
        entries('Appearance'),
        entries('Display'),
        entries('Feedback'),
      );
    }

    return Scaffold(
      backgroundColor: roles.bg,
      appBar: AppBar(backgroundColor: roles.bg),
      body: _directoryList(
        children: [
          _SettingsHeading(topic.title),
          if (topic == _SettingsTopic.money)
            Builder(
              builder: (ctx) {
                final prefs = ctx.watch<SettingsProvider>();
                final cs = Theme.of(ctx).colorScheme;
                return Container(
                  margin: const EdgeInsets.only(top: 12),
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    border: Border(
                      left: BorderSide(color: cs.primary, width: 4),
                    ),
                    color: cs.surfaceContainerLow,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Display preview', style: AppType.meta(cs)),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          AppFormat.money(
                            123456.78,
                            symbol: prefs.currency.symbol,
                          ),
                          style: Theme.of(ctx).textTheme.headlineMedium
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                      ),
                      const Divider(),
                      Text(
                        '${prefs.displayCalendar.format(DateTime.now())} · ${prefs.displayCalendar.label}',
                      ),
                    ],
                  ),
                );
              },
            ),

          for (final section in topic.sections)
            if (entries(section) case final rows when rows.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 24),
                child: _SettingsSection(
                  title: section == topic.title ? null : section,
                  children: rows,
                ),
              ),
        ],
      ),
    );
  }

  Widget _appearanceControls(
    BuildContext context,
    List<Widget> appearance,
    List<Widget> display,
    List<Widget> feedback,
  ) {
    final settings = context.watch<SettingsProvider>();
    final scheme = Theme.of(context).colorScheme;
    final roles = DesignRoles.of(context);

    return Scaffold(
      backgroundColor: roles.bg,
      appBar: AppBar(
        title: const Text('Appearance'),
        backgroundColor: roles.bg,
      ),
      body: _directoryList(
        children: [
          ThemeLandscape(
            name: settings.themeName,
            scheme: scheme,
            onPreview: () => settings.themeFile != null
                ? _previewImported(
                    context,
                    settings,
                    settings.themeFile!,
                    false,
                  )
                : _previewTheme(
                    context,
                    settings,
                    settings.palette,
                    closePicker: false,
                  ),
          ),
          const SizedBox(height: 4),
          appearance.first,
          Divider(height: 1, color: scheme.outlineVariant),
          const SizedBox(height: 16),
          Text('Brightness', style: AppType.rowTitle(scheme)),
          const SizedBox(height: 10),
          _BrightnessChooser(settings: settings),
          const SizedBox(height: 12),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.landscape_outlined),
            title: const Text('Islands and custom themes'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => _pushThenReload('islands', const IslandStudio()),
          ),
          const SizedBox(height: 20),
          _SettingsSection(
            title: 'Display and feedback',
            children: [...display, ...feedback],
          ),
          const SizedBox(height: 18),
          if (Theme.of(context).platform == TargetPlatform.android)
            _SettingsSection(title: 'Launcher', children: [appearance.last]),
        ],
      ),
    );
  }

  Widget _directoryList({required List<Widget> children}) => SettingsQuietScope(
    quiet: true,
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: ListView(
          controller: _scrollController,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(20, 2, 20, 36),
          children: children,
        ),
      ),
    ),
  );

  String _resultCount(List<_SettingsGroup> groups) {
    final count = groups.fold<int>(
      0,
      (sum, group) => sum + group.entries.length,
    );
    return count == 1 ? '1 matching setting' : '$count matching settings';
  }

  Widget _searchField() {
    final scheme = Theme.of(context).colorScheme;
    return TextField(
      key: const ValueKey('settings-search'),
      controller: _searchController,
      onChanged: (value) => setState(() {
        _query = value;
        _sectionFilter = null;
      }),
      textInputAction: TextInputAction.search,
      style: AppType.body(scheme),
      decoration: InputDecoration(
        hintText: 'Search settings',
        hintStyle: AppType.body(scheme)
            .copyWith(color: scheme.onSurfaceVariant),
        prefixIcon: const Icon(Icons.search_rounded),
        suffixIcon: _query.isEmpty
            ? null
            : IconButton(
                key: const ValueKey('settings-search-clear'),
                tooltip: 'Clear search',
                icon: const Icon(Icons.close_rounded),
                onPressed: () {
                  _searchController.clear();
                  setState(() {
                    _query = '';
                    _sectionFilter = null;
                  });
                },
              ),
        filled: true,
        fillColor: scheme.surface,
        constraints: const BoxConstraints(minHeight: 52),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.sm,
        ),
        border: OutlineInputBorder(
          borderRadius: AppRadii.controlRadius,
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: AppRadii.controlRadius,
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: AppRadii.controlRadius,
          borderSide: BorderSide(color: scheme.primary, width: 2),
        ),
      ),
    );
  }

  Future<void> _previewImported(
    BuildContext context,
    SettingsProvider settings,
    DesignFile file,
    bool closePicker,
  ) async {
    final apply = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(file.name),
        scrollable: true,
        content: ImportedThemePreview(file),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Use this theme'),
          ),
        ],
      ),
    );
    if (apply != true) return;
    await settings.customTheme(file);
    if (closePicker && context.mounted) Navigator.pop(context);
  }

  /// Previews a family ABOVE the still-open theme sheet.
  ///
  /// The sheet is a route on this screen's navigator and the preview is pushed
  /// on the root navigator, so Back only pops the preview. `Use this theme`
  /// applies immediately and then pops the sheet, which is the Settings
  /// contract: a choice made here is not staged.
  Future<void> _previewTheme(
    BuildContext context,
    SettingsProvider settings,
    AppPalette palette, {
    bool closePicker = true,
  }) async {
    final chosen = await Navigator.of(context, rootNavigator: true)
        .push<AppPalette>(
          MaterialPageRoute<AppPalette>(
            builder: (_) => ThemePreviewScreen(
              settings: settings,
              palette: palette,
              source: ThemePreviewSource.settings,
            ),
          ),
        );
    if (chosen == null) return;
    await settings.setPalette(chosen);
    if (closePicker && context.mounted) Navigator.of(context).pop();
  }

  /// While following, that is the live palette when it has artwork, otherwise
  /// the last pack that was applied. While
  /// fixed, it is the frozen choice.
  static AppPalette _appIconPreviewPalette(SettingsProvider settings) {
    if (!settings.iconFollowsTheme) return settings.iconFixedPalette;
    return settings.palette.hasLauncherIcon
        ? settings.palette
        : settings.iconLastAppliedPalette;
  }

  /// The App icon row's value: the palette while following, the frozen palette
  /// otherwise, plus the mono suffix. Following a theme without artwork says what
  /// happens — nothing — rather than naming a theme with no icon.
  static String _appIconValue(SettingsProvider settings) {
    final String base;
    if (settings.iconFollowsTheme) {
      base = settings.palette.hasLauncherIcon ? 'Follow theme' : 'Stays as is';
    } else {
      base = settings.iconFixedPalette.label;
    }
    return settings.iconMono ? '$base · Monochrome' : base;
  }

  /// Explains why a following icon stays on the last applied pack.
  static String? _appIconSupporting(SettingsProvider settings) {
    if (settings.iconFollowsTheme && !settings.palette.hasLauncherIcon) {
      return '${settings.palette.label} keeps your current icon.';
    }
    return null;
  }

  /// Selects the currency for new entries or corrects existing currency labels.
  String _budgetChoice(SettingsProvider settings) {
    final changes = settings.budgetCalendar.changes;
    if (changes.isEmpty) return 'AD';
    final date = changes.keys.last;
    final code = changes.values.last.name.toUpperCase();
    return date.isAfter(DateTime.now())
        ? '$code from ${AppFormat.dayMonth(date)}'
        : code;
  }

  Future<void> _chooseBudgetCalendar(CivilCalendar next) async {
    final settings = context.read<SettingsProvider>();
    final now = DateTime.now();
    final current = settings.budgetCalendar;
    final proposed = current.plan(now, next);
    final start = current.window(now).end;
    final end = proposed.window(start).end;
    if (current.changes.values.lastOrNull == next ||
        (current.changes.isEmpty && next == CivilCalendar.ad)) {
      return;
    }
    final accept = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(
          next == current.at(now)
              ? 'Keep current calendar?'
              : 'Switch budget months?',
        ),
        content: Text(
          next == current.at(now)
              ? 'Cancel the scheduled change.'
              : 'The current budget ends ${AppFormat.shortDate(shiftDay(start, -1))}. The first ${next.name.toUpperCase()} period runs from ${AppFormat.shortDate(start)} to ${AppFormat.shortDate(shiftDay(end, -1))}. Full months follow.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Back'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
    if (accept == true) await settings.setBudgetCalendar(proposed);
  }

  Future<void> _selectCurrency(Currency next) async {
    final settings = context.read<SettingsProvider>();
    if (next == settings.currency) return;

    final canRelabel = await StorageService().canRelabelTo(next);
    if (!mounted) return;
    final choice = await showDialog<_CurrencyChangeChoice>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Change currency to ${next.title}?'),
        scrollable: true,
        content: Text(
          !canRelabel
              ? 'A money plan or trip budget uses another currency. Keep its entries and change the currency for new ones.'
              : 'Use this currency for new entries. Choose relabeling only if '
                    'your earlier entries were recorded in this currency already. '
                    'Relabeling keeps each numeric amount exactly as entered.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('settings-currency-only-new'),
            onPressed: () =>
                Navigator.pop(dialogContext, _CurrencyChangeChoice.onlyNew),
            child: const Text('Only new entries'),
          ),
          if (canRelabel)
            TextButton(
              key: const ValueKey('settings-currency-change-all'),
              onPressed: () =>
                  Navigator.pop(dialogContext, _CurrencyChangeChoice.all),
              child: const Text('Relabel existing entries'),
            ),
        ],
      ),
    );
    if (choice == null || !mounted) return;

    final transactions = context.read<TransactionProvider>()
      ..attachSettings(settings);
    await transactions.changeCurrency(
      next,
      updateExisting: choice == _CurrencyChangeChoice.all,
    );
  }

  /// What the Budgets row says on the right, or a nudge if none is set.
  String _budgetSummary(BuildContext context) {
    final budgets = context.watch<BudgetProvider>().budgets.where(
      (b) => b.limit != null,
    );
    final count = budgets.length;
    if (count == 0) return 'None set';
    return '$count set';
  }

  /// How many categories are in play, counting the ones the user added.
  ///
  /// From the storage counts rather than from the provider, because the counts
  /// are already loaded for the Data section and a second read of the box would
  /// be a second thing that can disagree with the number printed below it.
  String _categorySummary(BuildContext context) {
    final builtIn =
        CategoryRegistry.expenseCategories().length +
        CategoryRegistry.incomeCategories().length;
    final custom = _counts?.customCategories;
    // "15 built in + 13 custom" runs out of the value column and ellipsised on
    // a 360dp phone. With customs, the count worth reading is the user's own;
    // without, the bare built-in total. Both fit at 1.3x.
    return custom != null && custom > 0 ? '$custom yours' : '$builtIn';
  }
}

/// The three-way answer to a currency change.
enum _CurrencyChangeChoice { onlyNew, all }

/// One settings row plus the words a search can find it by.
///
/// The text includes the row's current value, so "Nepali" finds Currency and
/// "Millions" finds Number format even when neither label contains the word.
enum _SettingsTopic {
  all('All settings', Icons.format_list_bulleted_rounded, []),
  appearance('Appearance', Icons.palette_outlined, [
    'Appearance',
    'Display',
    'Feedback',
  ]),
  widgets('Widgets', Icons.widgets_outlined, ['Widgets', 'Privacy']),
  alerts('Alerts', Icons.notifications_outlined, ['Alerts']),
  money('Money and dates', Icons.account_balance_wallet_outlined, [
    'Formats',
    'Calendars',
    'Spending',
  ]),
  journeys('Journeys', Icons.route_outlined, ['Journeys']),
  data('Data and backup', Icons.storage_outlined, ['Data and backup']),
  help('Help', Icons.help_outline_rounded, []);

  const _SettingsTopic(this.title, this.icon, this.sections);

  final String title;
  final IconData icon;
  final List<String> sections;
}

class _SettingsHeading extends StatelessWidget {
  const _SettingsHeading(this.title, {this.root = false});

  final String title;
  final bool root;

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);
    return Semantics(
      header: true,
      child: Text(
        title,
        style: AppType.displayFigure(Theme.of(context).colorScheme).copyWith(
          fontSize: root ? 52 : 42,
          letterSpacing: root ? -1.8 : -1.2,
          color: roles.text,
        ),
      ),
    );
  }
}

class _SettingsDirectoryRow extends StatelessWidget {
  const _SettingsDirectoryRow({
    required this.topic,
    required this.supporting,
    required this.onTap,
  });

  final _SettingsTopic topic;
  final String supporting;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = DesignRoles.of(context);
    return InkWell(
      key: ValueKey('settings-topic-${topic.name}'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: Color.alphaBlend(
                  roles.primary.withValues(alpha: .08),
                  roles.bg,
                ),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(topic.icon, size: 21, color: roles.primary),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    topic.title,
                    style: AppType.rowTitle(scheme)
                        .copyWith(fontSize: 17, color: roles.text),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    supporting,
                    style: AppType.meta(scheme).copyWith(color: roles.sub),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Icon(Icons.chevron_right_rounded, color: roles.primary, size: 23),
          ],
        ),
      ),
    );
  }
}

class _AlertsDirectoryRow extends StatefulWidget {
  const _AlertsDirectoryRow({required this.onTap});

  final Future<void> Function() onTap;

  @override
  State<_AlertsDirectoryRow> createState() => _AlertsDirectoryRowState();
}

class _AlertsDirectoryRowState extends State<_AlertsDirectoryRow> {
  late Future<bool?> _permission;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _permission = SettingsNotificationsRow.readEnabled();
    _lifecycle = AppLifecycleListener(onResume: _refresh);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _refresh() {
    final pending = SettingsNotificationsRow.readEnabled();
    setState(() {
      _permission = pending;
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<bool?>(
    future: _permission,
    builder: (context, snapshot) {
      final status = switch (snapshot.data) {
        true => 'Notifications on',
        false => 'Notifications off',
        null when snapshot.connectionState == ConnectionState.done =>
          'Notification status unknown',
        null => 'Checking notifications…',
      };

      return _SettingsDirectoryRow(
        topic: _SettingsTopic.alerts,
        supporting: '$status · reminders',
        onTap: () async {
          await widget.onTap();
          if (mounted) _refresh();
        },
      );
    },
  );
}

class _AppearanceTicket extends StatelessWidget {
  const _AppearanceTicket({
    required this.palette,
    required this.variant,
    required this.displayScale,
    required this.hapticsEnabled,
    required this.onTap,
  });

  final AppPalette palette;
  final ThemeVariant variant;
  final double displayScale;
  final bool hapticsEnabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final scaled = MediaQuery.textScalerOf(context).scale(16);
        final stub = (constraints.maxWidth * (scaled > 24 ? .27 : .35))
            .clamp(64.0, 166.0)
            .toDouble();
        const radius = BorderRadius.all(Radius.circular(16));
        return Material(
          color: roles.primary,
          clipBehavior: Clip.antiAlias,
          borderRadius: radius,
          child: CustomPaint(
            foregroundPainter: _TicketArtwork(
              stub: stub,
              roles: roles,
              highlight: scheme.primaryContainer,
            ),
            child: InkWell(
              key: const ValueKey('settings-appearance-ticket'),
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 144),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(17, 15, stub + 13, 15),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              'Appearance',
                              style: AppType.label(
                                scheme,
                              ).copyWith(color: roles.onPrimary, fontSize: 14),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.arrow_forward_rounded,
                            color: roles.onPrimary,
                            size: 15,
                          ),
                        ],
                      ),
                      const SizedBox(height: 9),
                      Text(
                        context.watch<SettingsProvider>().themeName,
                        style: AppType.displayFigure(scheme).copyWith(
                          color: roles.onPrimary,
                          fontSize: 33,
                          letterSpacing: -1,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${palette.labelForVariant(variant)} · '
                        '${_formatDisplayScale(displayScale)} display',
                        style: AppType.body(scheme)
                            .copyWith(color: roles.onPrimary, fontSize: 13),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        hapticsEnabled ? 'Haptics on' : 'Haptics off',
                        style: AppType.body(scheme)
                            .copyWith(color: roles.onPrimary, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The stub combines a perforation, three spot inks and an inked mountain motif.
class _TicketArtwork extends CustomPainter {
  const _TicketArtwork({
    required this.stub,
    required this.roles,
    required this.highlight,
  });

  final double stub;
  final DesignRoles roles;
  final Color highlight;

  @override
  void paint(Canvas canvas, Size size) {
    final seam = size.width - stub;
    final cutout = Paint()..color = roles.bg;
    canvas.drawCircle(Offset(seam, 0), 7, cutout);
    canvas.drawCircle(Offset(seam, size.height), 7, cutout);

    final perforation = Paint()
      ..color = roles.onPrimary.withValues(alpha: .52)
      ..strokeWidth = 1;
    for (var y = 12.0; y + 4 < size.height - 8; y += 8) {
      canvas.drawLine(Offset(seam, y), Offset(seam, y + 3), perforation);
    }

    final scale = (stub / 104).clamp(0.55, 1.25).toDouble();
    canvas.save();
    canvas.translate(seam + stub / 2, size.height / 2);
    canvas.scale(scale);

    final sun = Paint()..color = highlight;
    canvas.drawCircle(const Offset(17, -22), 10, sun);

    final ink = Paint()
      ..color = roles.onPrimary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    final ridge = Path()
      ..moveTo(-38, 13)
      ..quadraticBezierTo(-24, 1, -14, -16)
      ..quadraticBezierTo(-12, -21, -9, -17)
      ..lineTo(6, 0)
      ..quadraticBezierTo(11, 4, 18, -3)
      ..lineTo(22, -8)
      ..quadraticBezierTo(25, -10, 28, -4)
      ..lineTo(38, 10);
    canvas.drawPath(ridge, ink);
    canvas.drawPath(
      Path()
        ..moveTo(-22, -4)
        ..lineTo(-13, -8)
        ..lineTo(-10, -4)
        ..lineTo(-5, -8),
      ink,
    );
    canvas.drawPath(
      Path()
        ..moveTo(-37, 16)
        ..cubicTo(-11, 8, 7, 17, 35, 8)
        ..moveTo(-32, 22)
        ..cubicTo(-14, 17, 13, 23, 33, 15),
      ink..color = roles.onPrimary.withValues(alpha: .7),
    );

    final swatches = [highlight, roles.bg, roles.accent];
    for (var i = 0; i < swatches.length; i++) {
      final center = Offset((i - 1) * 15, 37);
      canvas.drawCircle(center, 4, Paint()..color = swatches[i]);
      canvas.drawCircle(
        center,
        4.4,
        ink
          ..color = roles.onPrimary
          ..strokeWidth = .7,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _TicketArtwork oldDelegate) =>
      oldDelegate.stub != stub ||
      oldDelegate.roles != roles ||
      oldDelegate.highlight != highlight;
}

class _SettingsEntry {
  const _SettingsEntry({required this.child, required this.searchText});

  final Widget child;
  final String searchText;
}

/// A named group of rows. The search keeps the group only when it still has a
/// row to show.
class _SettingsGroup {
  const _SettingsGroup({
    required this.title,
    required this.topic,
    required this.entries,
  });

  final String title;
  final _SettingsTopic topic;
  final List<_SettingsEntry> entries;
}

/// The quiet state when a search matches nothing.
class _SettingsEmptySearch extends StatelessWidget {
  const _SettingsEmptySearch();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xl),
      child: Semantics(
        liveRegion: true,
        child: Column(
          children: [
            Text(
              'No settings found',
              key: const ValueKey('settings-search-empty'),
              style: Theme.of(context).textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Try a different search term.',
              style: AppType.meta(scheme),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({required this.title, required this.children});

  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title case final title?)
          Padding(
            padding: const EdgeInsets.only(
              top: AppSpacing.xs,
              bottom: AppSpacing.xs,
            ),
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ),
        Divider(height: 1, color: roles.line),
        for (var i = 0; i < children.length; i++) ...[
          children[i],
          if (i < children.length - 1) Divider(height: 1, color: roles.line),
        ],
      ],
    );
  }
}

String _formatDisplayScale(double value) {
  final isHalfStep = value * 2 == (value * 2).roundToDouble();
  final text = value.toStringAsFixed(isHalfStep ? 1 : 2);
  return '$text×';
}

/// The app-wide display scale row: a label, the current value, and a full-width
/// slider.
///
/// The slider is DELIBERATELY below the label rather than beside it. At 360dp
/// and 1.5x system text a label column, a value and a usable slider on one line
/// leaves the slider a few dozen pixels wide, and its drag target is then the
/// whole row's problem. Stacked, the label and value keep their own line and the
/// slider keeps the full width at every text scale.
///
/// The row holds a DRAFT while dragging so the number and the thumb move
/// together, and writes only on `onChangeEnd`: persisting every intermediate
/// value of a drag would repaint (and re-layout) the entire app dozens of times
/// per gesture.
class _DisplayScaleRow extends StatefulWidget {
  const _DisplayScaleRow();

  @override
  State<_DisplayScaleRow> createState() => _DisplayScaleRowState();
}

class _DisplayScaleRowState extends State<_DisplayScaleRow> {
  /// The value under the thumb during a drag, or null when the provider's value
  /// is the truth.
  double? _draft;

  Future<void> _commit(double value) async {
    final settings = context.read<SettingsProvider>();
    await settings.setDisplayScale(value);
    if (!mounted) return;
    setState(() => _draft = null);
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final roles = DesignRoles.of(context);
    final value = _draft ?? settings.displayScale;

    final labelStyle = TextStyle(
      fontFamily: 'Bricolage',
      fontSize: 16,
      fontWeight: FontWeight.w500,
      fontVariations: const [FontVariation('wght', 500)],
      color: roles.text,
    );
    final supportingStyle = TextStyle(
      fontFamily: 'Bricolage',
      fontSize: 13,
      fontWeight: FontWeight.w500,
      fontVariations: const [FontVariation('wght', 500)],
      color: roles.sub,
    );
    final valueStyle = TextStyle(
      fontFamily: 'Bricolage',
      fontSize: 15,
      fontWeight: FontWeight.w500,
      fontVariations: const [FontVariation('wght', 500)],
      color: roles.sub,
    );

    return Semantics(
      container: true,
      label:
          'Display scale, currently ${_formatDisplayScale(value)}. Applies to every screen',
      child: Padding(
        key: const ValueKey('settings-display-scale'),
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // FittedBox, like every quiet row: the label is one line
                      // at every system text scale, never a wrapped or clipped
                      // fragment.
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Display scale',
                          maxLines: 1,
                          style: labelStyle,
                        ),
                      ),
                      const SizedBox(height: 1),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Applies to every screen',
                          maxLines: 1,
                          style: supportingStyle,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    _formatDisplayScale(value),
                    maxLines: 1,
                    softWrap: false,
                    style: valueStyle,
                  ),
                ),
              ],
            ),
            Slider(
              key: const ValueKey('settings-display-scale-slider'),
              value: value.clamp(
                SettingsProvider.minDisplayScale,
                SettingsProvider.maxDisplayScale,
              ),
              min: SettingsProvider.minDisplayScale,
              max: SettingsProvider.maxDisplayScale,
              divisions:
                  ((SettingsProvider.maxDisplayScale -
                              SettingsProvider.minDisplayScale) /
                          SettingsProvider.displayScaleStep)
                      .round(),
              label: _formatDisplayScale(value),
              onChanged: (next) => setState(() => _draft = next),
              onChangeEnd: _commit,
            ),
            Padding(
              key: const ValueKey('settings-display-scale-stops'),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  for (final stop in const [
                    '0.5×',
                    '0.75×',
                    '1×',
                    '1.25×',
                    '1.5×',
                  ])
                    Expanded(
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            stop,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'Bricolage',
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              fontVariations: const [
                                FontVariation('wght', 500),
                              ],
                              color: roles.sub,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The deleted-records entry: a flat navigation row, present only when there is
/// something to restore.
class _TrashRow extends StatelessWidget {
  const _TrashRow({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return SettingsNavRow(
      key: const ValueKey('settings-trash-entry'),
      label: count == 1 ? '1 deleted record' : '$count deleted records',
      onTap: () async {
        await Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => const TrashScreen()));
        // Coming back, the trash may be empty now. The counts are the only
        // thing that decides whether this entry exists, so they have to be
        // re-read or a row that should have vanished stays on screen.
        if (!context.mounted) return;
        final state = context.findAncestorStateOfType<_SettingsScreenState>();
        await state?._loadCounts();
      },
    );
  }
}

/// The archived-records entry: a flat navigation row, always present so the
/// archive is findable before it has anything in it.
class _ArchivedRow extends StatelessWidget {
  const _ArchivedRow({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final value = count == 0
        ? 'None'
        : count == 1
        ? '1 item'
        : '$count items';
    return SettingsNavRow(
      key: const ValueKey('settings-archived-entry'),
      label: 'Archived',
      // Always visible, even at zero, so the way back to a restored record is
      // discoverable. The supporting line says why it is worth opening when the
      // count reads None.
      supporting: 'Hidden from totals, restorable',
      value: value,
      onTap: () async {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const ArchivedTransactionsScreen(),
          ),
        );
        // Coming back, the archive may be empty now, and the counts are what
        // decide whether this entry exists at all.
        if (!context.mounted) return;
        final state = context.findAncestorStateOfType<_SettingsScreenState>();
        await state?._loadCounts();
      },
    );
  }
}

/// Manual transfers and the phone's independent backup permission.
class _DataSection extends StatefulWidget {
  const _DataSection({
    required this.counts,
    required this.onReload,
    this.standalone = false,
  });
  final bool standalone;

  final StorageCounts? counts;

  /// Re-reads every provider and the counts. Called after any change made
  /// straight to storage.
  final Future<void> Function() onReload;

  @override
  State<_DataSection> createState() => _DataSectionState();
}

class _DataSectionState extends State<_DataSection> {
  bool _busy = false;

  int _scheduleRevision = 0;
  Widget _automaticBackup(BuildContext context) =>
      Theme.of(context).platform == TargetPlatform.android
      ? AutomaticBackupPanel(
          key: ValueKey('backup-$_scheduleRevision'),
          disabled: _busy,
        )
      : const SizedBox.shrink();

  /// Empties every box, then reloads each provider.
  ///
  /// Without the reload the wipe would leave the app showing the records it
  /// just deleted until something else happened to trigger a refresh.
  ///
  /// The busy flag is cleared in a `finally`. If the clear itself throws, the
  /// section would otherwise stay disabled for the life of the screen, with no
  /// way to retry and no message saying what went wrong.
  Future<void> _removeAllData() async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);

    try {
      await _replaceData(() async {
        await StorageService().clear();
        await PhotoStore.removeAllManagedPhotos();
        final prefs = await SharedPreferences.getInstance();
        for (final key in prefs.getKeys().where(
          (k) =>
              k == DailyCheckInStore.preferenceKey ||
              k == PlaceTimeline.enabledKey ||
              k == PlaceTimeline.historyKey ||
              k == 'active_journey_stop_suggestions' ||
              k.startsWith('review_note_') ||
              k.startsWith('road_method_'),
        )) {
          await prefs.remove(key);
        }
      }, cleared: true);
      messenger.showSnackBar(
        const SnackBar(content: Text('All records and local photos removed.')),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Could not remove all data: $e')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmRemoveAll() async {
    final counts = widget.counts;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: const Text('Remove all records?'),
        content: Text(
          counts == null
              ? 'This permanently deletes your records and local photos. '
                    'Your app settings are kept.'
                    "${Theme.of(context).platform == TargetPlatform.android ? ' Automatic backup stops to protect your last copy.' : ''}"
              : 'This permanently deletes these records and their local photos:\n\n'
                    '• ${counts.checklists} checklists '
                    '(${counts.checklistItems} items)\n'
                    '• ${counts.locations} places '
                    '(${counts.locationLogs} location logs)\n'
                    '• ${counts.transactions} transactions\n'
                    '• ${counts.journeys} journeys\n'
                    '• ${counts.plans} money plans\n'
                    '• ${counts.schedules} bills and paydays\n'
                    '• ${counts.savingsGoals} savings goals\n'
                    '• ${counts.customCategories} custom categories\n\n'
                    'Your app settings are kept.'
                    "${Theme.of(context).platform == TargetPlatform.android ? ' Automatic backup stops to protect your last copy.' : ''}",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('Remove records'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    await _removeAllData();
  }

  Future<void> _backupAll() async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await context.read<JourneyTrackProvider?>()?.flush();
      final result = await AppBackupService.share();
      messenger.showSnackBar(
        SnackBar(content: Text('Shared ${result.fileName}.')),
      );
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text('Could not create the backup: $error')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<T> _replaceData<T>(
    Future<T> Function() change, {
    bool cleared = false,
  }) async {
    final commutes = context.read<CommuteProvider?>();
    final timeline = context.read<PlaceTimeline?>();
    final recorder = context.read<JourneyTrackProvider?>();
    final journeys = context.read<JourneyProvider>();
    final settings = context.read<SettingsProvider>();
    // Capture the providers before the file work. Settings may have
    // been dismissed by the time the replacement has finished.
    final providers = _DataProviders.read(context);
    final budgets = context.read<BudgetProvider>();
    final schedules = context.read<ScheduleProvider?>();
    final reload = widget.onReload;
    Future<T> apply() async {
      await commutes?.suspendForDataReplacement();
      final T result;
      await timeline?.suspendForDataReplacement();
      try {
        try {
          result = await AutomaticBackup.replacing(change);
        } finally {
          if (mounted) setState(() => _scheduleRevision++);
        }
      } catch (_) {
        await commutes?.reloadAfterDataChange(resetDetection: false);
        rethrow;
      } finally {
        await timeline?.reloadAfterDataChange();
      }
      schedules?.reload();
      await recorder?.load();
      if (mounted) {
        await reload();
      } else {
        await settings.load();
        await budgets.load();
        await providers.reload();
      }
      await commutes?.reloadAfterDataChange(cleared: cleared);
      return result;
    }

    if (recorder == null) return apply();
    try {
      return await recorder.suspended(apply);
    } finally {
      await recorder.sync(
        activeJourney: journeys.activeJourney,
        enabled: settings.recordTripPath,
        watchArrivals: settings.autoSaveStops,
      );
    }
  }

  Future<void> _restoreBackup() async {
    setState(() => _busy = true);
    try {
      // The picker, the confirmation and the success/failure message all live
      // in the service so there is one restore path, not one per screen.
      await AppBackupService.pickAndRestore(
        context,
        apply: (payload) =>
            _replaceData(() => AppBackupService.restore(payload)),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportCsv() async {
    setState(() => _busy = true);
    // Read before the async gap for the same reason as the wipe above.
    final provider = context.read<TransactionProvider>();
    final message = await _exportMessageFor(provider);

    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: AppSnackBar.duration),
    );
  }

  Future<void> _importCsv() async {
    // The picker is a platform channel, so it is reached through the sheet's own
    // static helper and this method only reports what came back. `mounted` is
    // checked after every await because a picker can take arbitrarily long and
    // the user may have left the screen while it was open.
    final imported = await CsvImportSheet.pickAndImport(context);
    if (!mounted) return;
    if (imported == null) return;
    if (imported == 0) return;

    // Every cached provider is re-read: an import can add records in months the
    // user is not browsing, so a screen still quoting the old numbers would be
    // wrong in a way nothing else would correct.
    await widget.onReload();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          imported == 1
              ? 'Imported 1 transaction.'
              : 'Imported $imported transactions.',
        ),
        duration: AppSnackBar.duration,
      ),
    );
  }

  /// What to tell the user, whether the export worked, had nothing to do, or
  /// failed. A share sheet is a platform channel, so the failure has to become
  /// a sentence rather than an unhandled error.
  Future<String> _exportMessageFor(TransactionProvider provider) async {
    try {
      // Read BEFORE the share sheet's await: saved places are not owned by the
      // transaction provider, and the export needs their names beside the ids.
      final locations = context.read<LocationProvider>().locations;
      final result = await CsvExport.shareCurrentMonth(
        provider,
        locations: locations,
      );
      return result.shared
          ? 'Shared ${result.fileName}.'
          : 'No transactions recorded this month.';
    } catch (e) {
      return 'Could not export: $e';
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final roles = DesignRoles.of(context);
    final counts = widget.counts;

    if (widget.standalone) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 12),
          BackupFolder(
            counts: counts,
            export: _busy ? null : _backupAll,
            restore: _busy ? null : _restoreBackup,
          ),
          const SizedBox(height: 6),
          if (_busy) const LinearProgressIndicator(),
          _automaticBackup(context),
          const SizedBox(height: 8),
          Text('Transaction files', style: theme.textTheme.titleMedium),
          ListTile(
            contentPadding: EdgeInsets.zero,
            key: const ValueKey('settings-export-csv'),
            leading: const Icon(Icons.ios_share_rounded),
            onTap: _busy ? null : _exportCsv,
            title: const Text('Export this month as CSV'),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            key: const ValueKey('settings-import-csv'),
            leading: const Icon(Icons.upload_file_rounded),
            onTap: _busy ? null : _importCsv,
            title: const Text('Import transactions from CSV'),
          ),
          const Divider(),
          ListTile(
            contentPadding: EdgeInsets.zero,
            key: const ValueKey('settings-remove-all'),
            leading: Icon(
              Icons.delete_forever_outlined,
              color: colorScheme.error,
            ),
            onTap: _busy ? null : _confirmRemoveAll,
            title: Text(
              'Remove all records',
              style: TextStyle(color: colorScheme.error),
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ONE row for the whole Data module. The row names what it holds and
        // how much; the actions are one tap inside it. The long per-box count
        // block is gone: seven number pairs are not the thing anyone opens
        // Settings to read, and the subtitle already says the total.
        Theme(
          data: theme.copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            key: const ValueKey('settings-data-toggle'),
            visualDensity: VisualDensity.standard,
            tilePadding: EdgeInsets.zero,
            minTileHeight: 64,
            shape: const Border(),
            collapsedShape: const Border(),
            iconColor: roles.sub,
            collapsedIconColor: roles.sub,
            title: Text(
              'Backup and restore',
              maxLines: 1,
              style: AppType.body(colorScheme)
                  .copyWith(fontSize: 16, color: roles.text),
            ),
            // The value the row carries: how much is stored, so the collapsed
            // row is not indistinguishable from an empty one. One line, scaled
            // rather than wrapped, at 1.6x.
            subtitle: counts == null
                ? FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Checking what is stored\u2026',
                      maxLines: 1,
                      style: AppType.meta(colorScheme),
                    ),
                  )
                : FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '${counts.total} record${counts.total == 1 ? '' : 's'} '
                      'stored on this device'
                      '${counts.archivedTransactions + counts.archivedPlaces > 0 ? ' — ${counts.archivedTransactions + counts.archivedPlaces} archived' : ''}',
                      maxLines: 1,
                      style: AppType.meta(colorScheme),
                    ),
                  ),
            childrenPadding: const EdgeInsets.only(bottom: AppSpacing.sm),
            children: [
              _automaticBackup(context),
              const SizedBox(height: AppSpacing.sm),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    OutlinedButton(
                      key: const ValueKey('settings-backup-all'),
                      onPressed: _busy ? null : _backupAll,
                      child: const Text('Back up all data'),
                    ),
                    OutlinedButton(
                      key: const ValueKey('settings-restore-backup'),
                      onPressed: _busy ? null : _restoreBackup,
                      child: const Text('Restore from backup'),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: double.infinity,
                child: MenuAnchor(
                  builder: (menuContext, controller, _) => OutlinedButton.icon(
                    key: const ValueKey('settings-data-menu'),
                    onPressed: _busy
                        ? null
                        : () => controller.isOpen
                              ? controller.close()
                              : controller.open(),
                    icon: const Icon(Icons.more_horiz_rounded),
                    label: const Text('More data actions'),
                  ),
                  menuChildren: [
                    MenuItemButton(
                      key: const ValueKey('settings-export-csv'),
                      onPressed: _busy ? null : _exportCsv,
                      leadingIcon: const Icon(Icons.ios_share_rounded),
                      child: const Text('Export this month as CSV'),
                    ),
                    MenuItemButton(
                      key: const ValueKey('settings-import-csv'),
                      onPressed: _busy ? null : _importCsv,
                      leadingIcon: const Icon(Icons.upload_file_rounded),
                      child: const Text('Import transactions from CSV'),
                    ),
                    const PopupMenuDivider(),
                    MenuItemButton(
                      key: const ValueKey('settings-remove-all'),
                      onPressed: _busy ? null : _confirmRemoveAll,
                      leadingIcon: Icon(
                        Icons.delete_forever_rounded,
                        color: _busy ? null : colorScheme.error,
                      ),
                      child: Text(
                        'Remove all records',
                        style: AppType.body(colorScheme)
                            .copyWith(color: _busy ? null : colorScheme.error),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The providers that cache records from storage.
///
/// Captured before an await so no BuildContext is read across an async gap,
/// which is what the `use_build_context_synchronously` lint exists to catch.
class _DataProviders {
  const _DataProviders(
    this.checklists,
    this.journeys,
    this.locations,
    this.transactions,
    this.savings,
  );

  final ChecklistProvider checklists;
  final JourneyProvider journeys;
  final LocationProvider locations;
  final TransactionProvider transactions;
  final SavingsProvider savings;

  static _DataProviders read(BuildContext context) => _DataProviders(
    context.read<ChecklistProvider>(),
    context.read<JourneyProvider>(),
    context.read<LocationProvider>(),
    context.read<TransactionProvider>(),
    context.read<SavingsProvider>(),
  );

  /// Re-reads every box-backed list. Needed after any change made straight to
  /// storage, otherwise the UI keeps showing what was there before.
  Future<void> reload() async {
    await transactions.loadLocalParticipants();
    await Future.wait([
      checklists.loadChecklists(),
      journeys.loadJourneys(),
      locations.loadLocations(),
      // Reloads the month on screen, which is where a deleted transaction
      // would otherwise linger.
      transactions.goToCurrentMonth(),
      savings.load(),
    ]);
    // AFTER the month, not beside it. A restored backup can add or remove
    // custom categories, and this call also republishes them to the registry
    // and rewrites rows through the category-id migration. Run concurrently
    // with `goToCurrentMonth()` the two wrote the same records at once, so the
    // month could be read mid-migration. Serialised here: month first, then the
    // categories and their id repair.
    await transactions.loadRecentCustomCategories();
  }
}

class _BrightnessChooser extends StatelessWidget {
  const _BrightnessChooser({required this.settings});
  final SettingsProvider settings;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final custom = settings.themeFile != null;
    final variants = custom ? ThemeVariant.values : settings.palette.variants;
    return LayoutBuilder(
      builder: (context, c) {
        final wide =
            c.maxWidth >=
            variants.length * 100 * MediaQuery.textScalerOf(context).scale(1);
        return Material(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Wrap(
              children: [
                for (final variant in variants)
                  SizedBox(
                    width: wide
                        ? (c.maxWidth - 8) / variants.length
                        : c.maxWidth - 8,
                    child: Semantics(
                      selected: settings.variant == variant,
                      child: TextButton.icon(
                        onPressed: () => settings.setVariant(variant),
                        style: TextButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          minimumSize: const Size(0, 48),
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          backgroundColor: settings.variant == variant
                              ? scheme.primary
                              : null,
                          foregroundColor: settings.variant == variant
                              ? scheme.onPrimary
                              : scheme.onSurface,
                        ),
                        icon: Icon(switch (variant) {
                          ThemeVariant.system => Icons.brightness_auto_outlined,
                          ThemeVariant.light => Icons.light_mode_outlined,
                          ThemeVariant.dark => Icons.dark_mode_outlined,
                        }, size: 18),
                        label: Text(
                          (custom ? AppPalette.generic : settings.palette)
                              .labelForVariant(variant),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
