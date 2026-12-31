import '../services/printer_audio.dart';
import '../services/festival_updates.dart';
import '../models/widget_style.dart';
import '../models/island.dart';
import '../models/place_card.dart';
import '../models/calendar_event.dart';
import '../screens/overview/festival_calendar.dart';

import 'package:flutter/material.dart';

import '../utils/civil_calendar.dart';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/services/app_haptics.dart';
import 'package:daily_companion/services/nudge_copy.dart';
import 'package:daily_companion/models/currency.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/utils/number_style.dart';
import 'package:daily_companion/theme/app_theme.dart';

// Currency lives in its own file because the formatter needs its symbol and
// placement rules without importing a provider (and Flutter/SharedPreferences).
// Re-exported here so every existing `import settings_provider.dart` that names
// `Currency` keeps compiling unchanged.
export 'package:daily_companion/models/currency.dart';

class SettingsProvider extends ChangeNotifier {
  final festivals = FestivalUpdates();
  final _eventIcons = <CalendarEvent, String>{};
  String eventChoice(CalendarEvent event) =>
      _eventIcons[event] ?? event.defaultChoice;
  IconData eventIcon(CalendarEvent event) => event.choices[eventChoice(event)]!;

  Future<void> setEventIcon(CalendarEvent event, String name) async {
    if (!event.choices.containsKey(name) || eventChoice(event) == name) return;
    _eventIcons[event] = name;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(event.preferenceKey, name);
  }

  final _choices = <String, IslandChoice>{};
  final _disabled = <String>{};
  final _custom = <IslandSchedule>[];
  List<PlaceCardDesign> _placeCards = const [];
  List<PlaceCardDesign> get placeCards => _placeCards;
  PlaceCardDesign? placeCard(String id) => id.startsWith('card:')
      ? _placeCards.where((d) => d.id == id).firstOrNull
      : null;

  Future<void> addPlaceCard(PlaceCardDesign design) async {
    if (placeCard(design.id) != null) return;
    if (_placeCards.any(
      (d) => d.name.toLowerCase() == design.name.toLowerCase(),
    )) {
      throw const FormatException(
        'A different design has this name. Rename the card in the file and try again.',
      );
    }
    if (_placeCards.length >= PlaceCardDesign.maxCards) {
      throw const FormatException(
        'Remove an unused card before adding another.',
      );
    }
    await _storeCards([design, ..._placeCards]);
  }

  Future<void> removePlaceCard(String id) =>
      _storeCards(_placeCards.where((d) => d.id != id).toList());

  Future<void> _storeCards(List<PlaceCardDesign> cards) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setStringList(PlaceCardDesign.storageKey, [
      for (final d in cards) d.json,
    ])) {
      throw StateError('Could not save the card library.');
    }
    _placeCards = List.unmodifiable(cards);
    notifyListeners();
  }

  List<IslandSchedule> get customIslands => List.unmodifiable(_custom);
  final _themes = <String, DesignFile>{};
  List<DesignFile> get themeFiles => List.unmodifiable(_themes.values);
  String get themeName => themeFile?.name ?? palette.label;
  DesignFile? _themeFile;
  DesignFile? get themeFile => _themeFile;
  bool shown(Occasion event) => !_disabled.contains(event.name);
  IslandChoice choice(Occasion event) =>
      _choices[event.name] ?? defaultChoice(event);
  bool artB(Occasion event, DateTime date) => switch (choice(event)) {
    IslandChoice.first => false,
    IslandChoice.second => true,
    IslandChoice.rotate =>
      defaultSecondPrints.contains(event.name) != sceneYear(event, date).isOdd,
  };
  static const backdrops = {
    'mountains-cycle': 'Mountains · day and night',
    'mountains': 'Mountains · fixed',
    'forest': 'Pine ridge',
    'dots': 'Dot skyline',
    'valley': 'Valley cable cars',
    'harbour': 'Harbour lights',
    'mill': 'Windmill fields',
    'rotate': 'Change every day',
  };
  final _defaults = <String, String>{};
  bool _byTheme = false, _matchReceipt = true;
  bool _lightGruvboxPaper = false;
  bool get lightGruvboxPaper => _lightGruvboxPaper;
  bool get byTheme => _byTheme;
  bool _packReminders = true;
  bool get packReminders => _packReminders;
  Future<void> setPackReminders(bool value) async {
    if (value == _packReminders) return;
    _packReminders = value;
    notifyListeners();
    await (await SharedPreferences.getInstance()).setBool(
      'pack_reminders',
      value,
    );
  }

  bool get matchReceipt => _matchReceipt;
  String get _scope => !_byTheme ? '*' : themeFile?.fingerprint ?? palette.name;
  String get backdrop {
    final pick =
        _defaults[_scope] ??
        (_byTheme
            ? switch (palette) {
                AppPalette.dot => 'dots',
                AppPalette.everforest || AppPalette.nord => 'forest',
                _ => 'mountains-cycle',
              }
            : '');
    if (backdrops.containsKey(pick) ||
        _custom.any((i) => i.enabled && i.file.fingerprint == pick)) {
      return pick;
    }
    return 'mountains-cycle';
  }

  String landscapeOn(DateTime day) {
    if (backdrop != 'rotate') return backdrop;
    const scenes = [
      'mountains-cycle',
      'valley',
      'forest',
      'harbour',
      'dots',
      'mill',
    ];
    return scenes[DateTime.utc(
          day.year,
          day.month,
          day.day,
        ).difference(DateTime.utc(2000)).inDays %
        scenes.length];
  }

  // Legacy "every day" imports act as the default until an explicit choice.
  String activeBackdrop(DateTime day) {
    if (_byTheme || _defaults.containsKey(_scope)) return backdrop;
    return _custom
            .where((i) => i.repeat == 'daily' && i.on(day) != null)
            .firstOrNull
            ?.file
            .fingerprint ??
        backdrop;
  }

  Future<void> setLightGruvboxPaper(bool value) async {
    _lightGruvboxPaper = value;
    notifyListeners();
    await (await SharedPreferences.getInstance()).setBool(
      'gruvbox_light_paper',
      value,
    );
  }

  Future<void> setMatchReceipt(bool value) async {
    _matchReceipt = value;
    notifyListeners();
    await (await SharedPreferences.getInstance()).setBool(
      'match_receipt',
      value,
    );
  }

  Future<void> useThemeScenery(bool value) async {
    _byTheme = value;
    notifyListeners();
    await (await SharedPreferences.getInstance()).setBool(
      'scene_by_theme',
      value,
    );
  }

  Future<void> chooseBackdrop(String pick) async {
    if (!backdrops.containsKey(pick) &&
        !_custom.any((i) => i.enabled && i.file.fingerprint == pick)) {
      throw ArgumentError.value(pick);
    }
    _defaults[_scope] = pick;
    _todayPick = const [];
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('island_today');
    await prefs.setStringList('scene_defaults', [
      for (final e in _defaults.entries) '${e.key}:${e.value}',
    ]);
  }

  IslandSchedule? get everyday {
    final key = backdrop;
    final choice = _custom
        .where((i) => i.enabled && i.file.fingerprint == key)
        .firstOrNull;
    return choice == null
        ? null
        : IslandSchedule(
            choice.file,
            DateTime(2000),
            CivilCalendar.ad,
            'daily',
            true,
          );
  }

  List<String> _todayPick = const [];
  String _islandId(Object item) {
    if (item is Occasion) return 'event/${item.name}';
    final i = item as IslandSchedule;
    return '${i.file.fingerprint}/${i.start}/${i.calendar.name}/${i.repeat}';
  }

  Future<void> chooseIsland(DateTime day, Object? item) async {
    _todayPick = item == null
        ? []
        : [dayOnly(day).toIso8601String(), _islandId(item)];
    notifyListeners();
    await (await SharedPreferences.getInstance()).setStringList(
      'island_today',
      _todayPick,
    );
  }

  List<int> sceneChanges(DateTime day) => <int>{
    ..._custom.expand((i) => i.changes(day)),
    ...?everyday?.changes(day),
  }.toList()..sort();

  List<Object> scenesFor(
    DateTime day,
    Iterable<String> events, {
    Iterable<Occasion>? updates,
  }) {
    final visible = occasionsFor(
      day,
      updates: updates ?? festivals.onDay(day).keys,
      events: [if (birthdayCalendar(day) != null) 'Birthday', ...events],
    ).where(shown).toList();
    final personal = _custom.where((i) => i.on(day) != null).toList();
    final selected = everyday;
    final options = <Object>[
      if (visible.remove(Occasion.birthday)) Occasion.birthday,
      ...personal.where((i) => i.repeat != 'daily'),
      ...visible,
      if (selected != null &&
          !personal.any(
            (i) =>
                i.file.fingerprint == selected.file.fingerprint &&
                i.repeat != 'daily',
          ))
        selected,
      for (final i in personal)
        if (!_byTheme &&
            i.repeat == 'daily' &&
            i.file.fingerprint != selected?.file.fingerprint &&
            !_defaults.containsKey(_scope))
          i,
    ];
    if (_todayPick.length == 2 &&
        _todayPick.first == dayOnly(day).toIso8601String()) {
      final i = options.indexWhere(
        (item) => _islandId(item) == _todayPick.last,
      );
      if (i > 0) options.insert(0, options.removeAt(i));
    }
    return options;
  }

  Future<void> showScene(Occasion event, bool value) async {
    if (value) {
      _disabled.remove(event.name);
    } else {
      _disabled.add(event.name);
    }
    notifyListeners();
    await (await SharedPreferences.getInstance()).setStringList(
      'island_hidden',
      _disabled.toList(),
    );
  }

  Future<void> pickScene(Occasion event, IslandChoice value) async {
    _choices[event.name] = value;
    notifyListeners();
    await (await SharedPreferences.getInstance()).setStringList(
      'island_choices',
      [for (final e in _choices.entries) '${e.key}:${e.value.name}'],
    );
  }

  Future<void> saveIsland(IslandSchedule? value, {int? replace}) async {
    final next = [..._custom];
    if (replace != null) next.removeAt(replace);
    if (value != null) next.insert(replace ?? 0, value);
    if (next.fold<int>(0, (n, e) => n + e.file.json.length) > 4194304) {
      throw StateError('Design storage full');
    }
    final saved = await (await SharedPreferences.getInstance()).setStringList(
      'custom_islands',
      [for (final e in next) e.encode()],
    );
    if (!saved) throw StateError('Could not save the design.');
    _custom
      ..clear()
      ..addAll(next);
    notifyListeners();
  }

  Future<void> customTheme(DesignFile? file) async {
    if (file != null && !file.theme) throw const FormatException();
    final prefs = await SharedPreferences.getInstance();
    final next = {..._themes};
    if (file != null) {
      next[file.name] = file;
    }
    if (!await prefs.setStringList('theme_library', [
      for (final item in next.values) item.json,
    ])) {
      throw StateError('Theme storage full');
    }
    _themes
      ..clear()
      ..addAll(next);
    if (file == null) {
      await prefs.remove('user_theme');
    } else {
      await prefs.setString('user_theme', file.json);
    }
    _themeFile = file;
    _widgetStyles.updateAll(
      (_, style) => WidgetStyle.read(style.stored, _themes),
    );
    notifyListeners();
  }

  void _loadStudio(SharedPreferences prefs) {
    final savedCards = <PlaceCardDesign>[];
    for (final raw
        in (prefs.getStringList(PlaceCardDesign.storageKey) ?? const <String>[])
            .take(PlaceCardDesign.maxCards)) {
      try {
        savedCards.add(PlaceCardDesign.parse(raw));
      } on FormatException {
        // One invalid drawing should not prevent a user from opening a place.
      }
    }
    _placeCards = List.unmodifiable(savedCards);
    _packReminders = prefs.getBool('pack_reminders') ?? true;
    _byTheme = prefs.getBool('scene_by_theme') ?? false;
    _matchReceipt = prefs.getBool('match_receipt') ?? true;
    _lightGruvboxPaper = prefs.getBool('gruvbox_light_paper') ?? false;
    _defaults.clear();
    for (final row
        in prefs.getStringList('scene_defaults') ?? const <String>[]) {
      final parts = row.split(':');
      if (parts.length == 2) _defaults[parts.first] = parts.last;
    }
    _todayPick = prefs.getStringList('island_today') ?? const [];
    _disabled
      ..clear()
      ..addAll(prefs.getStringList('island_hidden') ?? []);
    _choices.clear();
    // Only differences from legacy defaults represent explicit choices.
    final old = prefs.getStringList(_alternatePrintsKey);
    if (old != null) {
      for (final event in Occasion.values) {
        if (old.contains(event.name) !=
            defaultSecondPrints.contains(event.name)) {
          _choices[event.name] = old.contains(event.name)
              ? IslandChoice.second
              : IslandChoice.first;
        }
      }
    }
    for (final entry
        in prefs.getStringList('island_choices') ?? const <String>[]) {
      final pair = entry.split(':');
      final choice = IslandChoice.values
          .where((v) => v.name == pair.last)
          .firstOrNull;
      if (choice != null) _choices[pair.first] = choice;
    }
    _custom.clear();
    for (final raw
        in prefs.getStringList('custom_islands') ?? const <String>[]) {
      try {
        _custom.add(IslandSchedule.decode(raw));
      } catch (_) {
        continue;
      }
    }
    _themes.clear();
    for (final raw
        in prefs.getStringList('theme_library') ?? const <String>[]) {
      try {
        final file = DesignFile.parse(raw);
        if (file.theme) _themes[file.name] = file;
      } catch (_) {
        continue;
      }
    }
    _themeFile = null;
    if (prefs.get('user_theme') case final String raw) {
      try {
        final file = DesignFile.parse(raw);
        if (file.theme) {
          _themeFile = file;
          _themes[file.name] = file;
        }
      } catch (_) {
        return;
      }
    }
  }

  @override
  void dispose() {
    festivals.dispose();
    super.dispose();
  }

  /// The currency, stored BY NAME under this key.
  ///
  /// See [Currency]: the list is about to grow, and an index would silently
  /// re-point every saved user's money at a different currency.
  static const _currencyNameKey = 'currency_name';
  static const _reviewKey = 'monthly_review_enabled_at';
  DateTime? _reviewsSince;
  DateTime? get reviewsSince => _reviewsSince;

  Future<void> setReviewReminder(bool enabled) async {
    if (enabled == (_reviewsSince != null)) return;
    final prefs = await SharedPreferences.getInstance();
    final since = enabled ? DateTime.now() : null;
    if (since == null) {
      await prefs.remove(_reviewKey);
    } else {
      await prefs.setString(_reviewKey, since.toIso8601String());
    }
    _reviewsSince = since;
    notifyListeners();
  }

  /// Where the currency USED to be stored, as an enum index.
  ///
  /// Read once, for a migration, then left alone. Not deleted: a downgrade would
  /// find it, and it costs nothing to keep.
  static const _legacyCurrencyIndexKey = 'currency';
  static const _themeKey = 'theme_mode';

  /// The palette, stored BY NAME.
  ///
  /// It used to be stored as an enum INDEX, which is the whole reason this class
  /// carries a migration table. An index is positional: remove Kanagawa and
  /// everything after it shifts down, so a user whose saved index was 2 came back
  /// in Gruvbox, one whose index was 3 came back in Catppuccin, and none of it
  /// threw or logged. The app just came up in a palette nobody chose.
  /// The number shape, stored BY NAME (see [NumberStyle] and [Currency] for why
  /// an index is not safe here).
  static const _numberStyleKey = 'number_style';

  /// Whether the home-screen widgets replace money with bullets.
  ///
  /// Default OFF: the widget's job is to show the balance at a glance. The
  /// setting is for a phone left on a desk, and it changes only the widget, not
  /// the app's own screens.
  static const _hideWidgetAmountsKey = 'hide_widget_amounts';

  /// Whether the app's controls and saves vibrate.
  ///
  /// Default ON: the app is a tactile companion, and a tap that answers is the
  /// baseline. Persisted so a vibration-sensitive user opts out once and stays
  /// out across launches.
  static const _printerVolumeKey = 'receipt_volume';
  static const _directKey = 'haptic_direct';
  static const _hapticIntensityKey = 'haptic_intensity';
  static const _printerSoundKey = 'receipt_sound';
  static const _hapticFeedbackKey = 'haptic_feedback';

  // Save just the month, day and calendar. Never infer a date of birth.
  static const _birthdaysKey = 'overview_birthdays';
  Set<String> _birthdays = {};

  String _birthdayKey(DateTime date, CivilCalendar calendar) {
    final parts = calendar.parts(date);
    return '${calendar.name}/${parts.month}/${parts.day}';
  }

  CivilCalendar? birthdayCalendar(DateTime date) {
    if (_birthdays.isEmpty) return null;
    for (final cal in CivilCalendar.values) {
      if (cal == CivilCalendar.bs && !CivilCalendar.supported(date)) continue;
      if (_birthdays.contains(_birthdayKey(date, cal))) return cal;
    }
    return null;
  }

  Future<void> setBirthday(
    DateTime date,
    CivilCalendar calendar,
    bool enabled,
  ) async {
    final key = _birthdayKey(date, calendar);
    if (enabled ? !_birthdays.add(key) : !_birthdays.remove(key)) return;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_birthdaysKey, _birthdays.toList());
  }

  /// Store the selected B scenes by name so reordering the list is safe.
  static const _alternatePrintsKey = 'holiday_print_b';
  static const defaultSecondPrints = {
    'dashain',
    'chhath',
    'buddha',
    'gai',
    'easter',
    'nowruz',
    'halloween',
    'muertos',
    'patrick',
    'workers',
  };
  bool secondPrint(String name) => switch (_choices[name]) {
    IslandChoice.first => false,
    IslandChoice.second => true,
    _ => defaultSecondPrints.contains(name),
  };
  Future<void> choosePrint(String name, bool second) => pickScene(
    Occasion.values.byName(name),
    second ? IslandChoice.second : IslandChoice.first,
  );

  static const _nudgeVoiceKey = 'nudge_voice';

  /// Available by default. An explicit user choice survives upgrades.
  static const _enableMapKey = 'enable_map';

  /// Whether the app records the path travelled during a journey.
  ///
  /// Default ON: a map with no line is the complaint this feature answers.
  /// Nothing leaves the phone; the points live in `journey_tracks` until the
  /// user deletes the trip or the path.
  static const _recordTripPathKey = 'record_trip_path';
  static const _autoSaveStopsKey = 'auto_save_stops';
  static const _stopDetectionMinutesKey = 'stop_detection_minutes';
  static const stopDetectionChoices = [3, 5, 10, 15, 20];

  /// Whether the user has dismissed the Trips screen's saved-place notice.
  ///
  /// A dismissed notice that returns on the next launch is not a dismissal —
  /// the close affordance would be a lie. Persisted so one close is final.
  static const _savedPlaceNoticeDismissedKey = 'saved_place_notice_dismissed';

  /// Daily reminders. Minutes are since local midnight, one key each, so a
  /// time and its switch cannot disagree about which reminder they configure.
  static const _transactionReminderEnabledKey = 'reminder_transaction_enabled';
  static const _transactionReminderMinutesKey = 'reminder_transaction_minutes';
  static const _transactionReminderTimesKey = 'reminder_transaction_times';
  static const _journeyReminderEnabledKey = 'reminder_journey_enabled';
  static const _journeyReminderMinutesKey = 'reminder_journey_minutes';
  static const _journeyReminderTimesKey = 'reminder_journey_times';

  static const _paletteNameKey = 'theme_palette_name';

  /// Whether the launcher icon follows [palette] (default) or stays on
  /// [iconFixedPalette].
  static const _iconFollowsThemeKey = 'app_icon_follows_theme';

  /// The palette the launcher icon stays on when it does not follow the theme.
  ///
  /// Stored BY NAME, like [palette]. Only written once an explicit choice
  /// exists or the user turns follow OFF; until then the getter falls back to
  /// the current palette.
  static const _iconFixedPaletteKey = 'app_icon_fixed_palette';

  /// The last palette whose icon was actually applied to the launcher.
  ///
  /// Generic has no artwork, so it can never be this value. The previews while
  /// following Generic show this pack instead of inventing a `generic` icon.
  static const _iconLastAppliedPaletteKey = 'app_icon_last_applied_palette';

  /// Whether the launcher icon uses the flat mono silhouette.
  static const _iconMonoKey = 'app_icon_mono';

  /// The owner's app-wide display scale (a DPI-style zoom), stored as a double.
  ///
  /// 1.0 is the untransformed UI, so a stored scale that cannot be read must
  /// fall back to 1.0 rather than to an extreme: a corrupt preference may cost
  /// the setting, never the ability to use the app.
  static const _displayScaleKey = 'display_scale';

  /// The scale slider's ends, and the size of one step.
  ///
  /// Public because the row's slider and its tests both need the same bounds;
  /// the provider is the one place that decides them.
  // Shrinking the whole layout also shrinks its physical touch targets.
  static const double minDisplayScale = 0.5;
  static const double maxDisplayScale = 1.5;
  static const double displayScaleStep = 0.25;

  /// The pre-name key. Read once, translated, and REMOVED.
  static const _legacyPaletteIndexKey = 'theme_palette';

  /// Legacy index -> the palette that index MEANT at the time it was written.
  ///
  /// LITERAL, and that is the entire point. It is tempting to write this as
  /// `AppPalette.values[index]`, which is precisely the bug restated: the enum
  /// has changed since those indices were written, so recomputing from it
  /// reproduces the original corruption. This table encodes what the indices meant
  /// BEFORE Kanagawa was removed, and it never needs changing again because it
  /// reads nothing from the enum.
  static const Map<int, AppPalette> _legacyPaletteByIndex = {
    // 0 meant a family that no longer exists. It resolves to the default, which
    // is Fieldbook, rather than to an index in the current enum.
    0: AppTheme.defaultPalette,
    // 1 was Kanagawa. It no longer exists, so it maps to the DEFAULT rather than
    // throwing: a user who had it loses a palette, which is a smaller harm than
    // being unable to launch the app.
    1: AppTheme.defaultPalette,
    2: AppPalette.solitude,
    3: AppPalette.gruvbox,
    4: AppPalette.catppuccin,
  };

  Currency _currency = Currency.rs;
  ThemeMode _themeMode = ThemeMode.system;

  /// The palette, separate from [themeMode].
  ///
  /// Two settings, not one, and that is the user's explicit instruction: light /
  /// dark / system stays the top group and its `ThemeMode.system` default must not
  /// change, so a user who has never opened Settings is not forced out of their
  /// way. The palette picks the colours WITHIN whichever mode is in force.
  ///
  /// Defaults to Generic, the plain fresh-install identity.
  AppPalette _palette = AppTheme.defaultPalette;

  /// True once [setPalette] has run.
  ///
  /// Exists for one reason: [_readPalette] calls [setPalette] to write the
  /// migrated name, and without this the `if (_palette == palette) return` guard
  /// would skip that write whenever the migrated value happens to equal the
  /// default — which is exactly the Kanagawa case, and exactly the case the
  /// migration exists to resolve.
  bool _migratedPalette = false;

  /// Whether the launcher icon follows [palette]. Default ON: the icon agreeing
  /// with the app is the point of the feature.
  bool _iconFollowsTheme = true;

  /// The palette frozen for the launcher icon. Null means "not chosen yet", so
  /// [iconFixedPalette] resolves to the current palette.
  AppPalette? _iconFixedPalette;

  /// The last icon-bearing palette that was applied. Never Generic.
  ///
  /// Gruvbox is the fresh-install pack: Generic ships no artwork, and the
  /// manifest enables the Gruvbox alias by default, so following Generic must
  /// leave that alias on screen rather than invent a fifth icon.
  AppPalette _iconLastAppliedPalette = AppPalette.gruvbox;

  /// Whether the launcher icon is the flat mono silhouette. Default OFF.
  bool _iconMono = false;

  Currency get currency => _currency;

  /// The number shape the user chose. See [AppFormat.numberStyle] for why the
  /// value is also held statically.
  ///
  /// Auto is the default: rupees group in lakh/crore shape, everything else in
  /// threes. An explicit stored style still wins.
  NumberStyle _numberStyle = NumberStyle.auto;

  /// True when the home-screen widget should hide every amount.
  bool _hideWidgetAmounts = false;
  final _widgetStyles = <LauncherCard, WidgetStyle>{};
  WidgetStyle widgetStyle(LauncherCard card) =>
      _widgetStyles[card] ?? const WidgetStyle();
  Future<void> setWidgetStyle(LauncherCard card, WidgetStyle value) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setStringList('widget_style_${card.name}', value.stored)) {
      throw StateError('Could not save widget style');
    }
    _widgetStyles[card] = value;
    notifyListeners();
  }

  /// True when controls and saves may vibrate.
  bool _hapticFeedback = true;

  /// The nudge's voice. Sassy is the owner's asked-for default.
  NudgeVoice _nudgeVoice = NudgeVoice.sassy;

  /// True when the optional map is enabled.
  bool _enableMap = true;

  /// True when a journey's travelled path should be recorded.
  bool _recordTripPath = true;
  bool _autoSaveStops = true;
  int _stopDetectionMinutes = 5;
  bool _savedPlaceNoticeDismissed = false;

  bool _transactionReminderEnabled = true;
  final _weekly = <String>{};
  bool weeklyEnabled(String key) => _weekly.contains(key);
  Future<void> setWeekly(String key, bool enabled) async {
    if (enabled) {
      _weekly.add(key);
    } else {
      _weekly.remove(key);
    }
    await (await SharedPreferences.getInstance()).setStringList(
      'weekly_checkpoints',
      _weekly.toList(),
    );
    notifyListeners();
  }

  List<int> _transactionReminderTimes = const [20 * 60]; // 20:00
  bool _journeyReminderEnabled = false;
  List<int> _journeyReminderTimes = const [8 * 60]; // 08:00

  /// The app-wide display scale. 1.0 is the untransformed UI.
  double _displayScale = 1.0;

  NumberStyle get numberStyle => _numberStyle;
  double get displayScale => _displayScale;
  String? _pinnedBudget;
  String? get pinnedBudget => _pinnedBudget;
  Future<void> pinBudget(String? id) async {
    final prefs = await SharedPreferences.getInstance();
    if (id == null) {
      await prefs.remove('widget_budget_category');
    } else {
      await prefs.setString('widget_budget_category', id);
    }
    _pinnedBudget = id;
    notifyListeners();
  }

  bool get hideWidgetAmounts => _hideWidgetAmounts;
  bool get hapticFeedbackEnabled => _hapticFeedback;
  NudgeVoice get nudgeVoice => _nudgeVoice;
  bool get enableMap => _enableMap;
  bool get recordTripPath => _recordTripPath;
  bool get autoSaveStops => _autoSaveStops;
  int get stopDetectionMinutes => _stopDetectionMinutes;

  /// True once the user has dismissed the Trips screen's saved-place notice.
  bool get savedPlaceNoticeDismissed => _savedPlaceNoticeDismissed;
  bool get transactionReminderEnabled => _transactionReminderEnabled;
  List<int> get transactionReminderTimes =>
      List.unmodifiable(_transactionReminderTimes);
  List<int> get journeyReminderTimes =>
      List.unmodifiable(_journeyReminderTimes);
  int get transactionReminderMinutes => _transactionReminderTimes.isEmpty
      ? 20 * 60
      : _transactionReminderTimes.first;
  bool get journeyReminderEnabled => _journeyReminderEnabled;
  int get journeyReminderMinutes =>
      _journeyReminderTimes.isEmpty ? 8 * 60 : _journeyReminderTimes.first;
  ThemeMode get themeMode => _themeMode;
  AppPalette get palette => _palette;

  /// Whether the launcher icon follows [palette].
  bool get iconFollowsTheme => _iconFollowsTheme;

  /// The palette frozen for the launcher icon when it does not follow the
  /// theme. Falls back to the current palette until one is chosen — or to the
  /// last applied pack when the current theme has no icon, because Generic can
  /// never be a fixed icon.
  AppPalette get iconFixedPalette =>
      _iconFixedPalette ??
      (_palette.hasLauncherIcon ? _palette : _iconLastAppliedPalette);

  /// The last palette whose launcher icon was applied. Never Generic: it has no
  /// artwork, so this is what the previews show while the app theme is Generic.
  AppPalette get iconLastAppliedPalette => _iconLastAppliedPalette;

  /// Whether the launcher icon is the flat mono silhouette.
  bool get iconMono => _iconMono;

  /// The VARIANT within the chosen family.
  ///
  /// Mirrors [themeMode] exactly, because it is the same fact read through the
  /// two-level model. A palette is not a brightness and a brightness is not a
  /// palette: a family has variants, and this is which one. Kept as a [ThemeMode]
  /// so `MaterialApp.themeMode` is unchanged and its `ThemeMode.system` default
  /// — which a user who never opens Settings must keep — stays exactly where it
  /// was.
  ThemeVariant get variant => switch (_themeMode) {
    ThemeMode.system => ThemeVariant.system,
    ThemeMode.light => ThemeVariant.light,
    ThemeMode.dark => ThemeVariant.dark,
  };

  set variant(ThemeVariant value) => setThemeMode(switch (value) {
    ThemeVariant.system => ThemeMode.system,
    ThemeVariant.light => ThemeMode.light,
    ThemeVariant.dark => ThemeMode.dark,
  });

  /// The light theme for the chosen family.
  ThemeData get lightTheme => _resolveTheme(Brightness.light);

  /// The dark theme for the chosen family.
  ThemeData get darkTheme => _resolveTheme(Brightness.dark);
  final _themeCache = <(AppPalette, Brightness, DesignFile?), ThemeData>{};
  ThemeData _resolveTheme(Brightness brightness) {
    final light = brightness == Brightness.light;
    final seed = light ? _themeFile?.light : _themeFile?.dark;
    if (_themeCache.length > 12) _themeCache.clear();
    return _themeCache.putIfAbsent(
      (_palette, brightness, _themeFile),
      () => seed == null
          ? AppTheme.forVariant(
              _palette,
              light ? ThemeVariant.light : ThemeVariant.dark,
            )
          : AppTheme.imported(
              seed,
              brightness,
              roles: _themeFile!.roles(brightness),
            ),
    );
  }

  /// Use the same theme for the launcher and the Overview card.
  ColorScheme islandScheme(
    ColorScheme base, {
    bool widget = false,
    WidgetStyle? preview,
  }) {
    return base;
  }

  ThemeData get activeTheme => switch (_themeMode) {
    ThemeMode.system => _resolveTheme(
      WidgetsBinding.instance.platformDispatcher.platformBrightness,
    ),
    ThemeMode.light => lightTheme,
    ThemeMode.dark => darkTheme,
  };

  /// Reads persisted settings.
  ///
  /// Callers must await this before the first frame. Firing it off from the
  /// constructor left a window where the app rendered with the default
  /// currency and theme and then snapped to the persisted ones, which showed up
  /// as a launch flash. `main()` awaits it, so no listener is missed.
  CivilCalendar get displayCalendar => CivilCalendar.display;
  BudgetCalendar get budgetCalendar => BudgetCalendar.current;
  Future<void> setDisplayCalendar(CivilCalendar choice) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString('display_calendar', choice.name)) {
      throw StateError('Could not save calendar');
    }
    CivilCalendar.display = choice;
    notifyListeners();
  }

  Future<void> setBudgetCalendar(BudgetCalendar plan) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setStringList('budget_calendar', plan.encode())) {
      throw StateError('Could not save calendar');
    }
    BudgetCalendar.current = plan;
    notifyListeners();
  }

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    festivals.load(prefs);
    _eventIcons.clear();
    for (final event in CalendarEvent.values) {
      final name = prefs.get(event.preferenceKey);
      if (name is String && event.choices.containsKey(name)) {
        _eventIcons[event] = name;
      }
    }
    // Read BEFORE `_readPalette`, which may call `setPalette` for a legacy
    // migration and would otherwise overwrite the stored last-applied pack.
    final lastAppliedName = prefs.getString(_iconLastAppliedPaletteKey);
    // Not a stored-index fallback of 0: 0 was `rs` under the old enum AND is
    // `rs` under the new one, so the first entry is the same either way and the
    // index is only consulted when a real legacy value is present.
    _reviewsSince = DateTime.tryParse(prefs.get(_reviewKey)?.toString() ?? '');
    final legacyCurrencyIndex = prefs.getInt(_legacyCurrencyIndexKey);
    // `ThemeMode.system`, NOT the number 2.
    //
    // `ThemeMode.values` is [system, light, dark], so a `?? 2` fallback resolved
    // to DARK — and `load()` runs on every launch, so the documented
    // `ThemeMode.system` default was overwritten before the first frame. The
    // field initialiser said system; the value that actually reached
    // `MaterialApp` did not. Named rather than written as 0 so the intent cannot
    // rot if the enum is ever reordered.
    //
    // A STORED 2 is still honoured as dark: it was written by an older build
    // meaning dark, and this fix is about the absent case only.
    final themeIndex = prefs.getInt(_themeKey) ?? ThemeMode.system.index;

    _currency = _readCurrency(prefs, legacyCurrencyIndex);
    CivilCalendar.display = prefs.get('display_calendar') == 'bs'
        ? CivilCalendar.bs
        : CivilCalendar.ad;
    try {
      BudgetCalendar.current = BudgetCalendar.decode(
        prefs.getStringList('budget_calendar') ?? [],
      );
    } catch (_) {
      BudgetCalendar.current = BudgetCalendar();
    }
    _numberStyle = _readNumberStyle(prefs);
    _displayScale = _readDisplayScale(prefs);
    _loadStudio(prefs);
    for (final card in LauncherCard.values) {
      _widgetStyles[card] = WidgetStyle.read(
        prefs.getStringList('widget_style_${card.name}'),
        _themes,
      );
    }
    _pinnedBudget = prefs.getString('widget_budget_category');
    _hideWidgetAmounts = prefs.getBool(_hideWidgetAmountsKey) ?? false;
    _hapticFeedback = prefs.getBool(_hapticFeedbackKey) ?? true;
    AppHaptics.direct = prefs.getBool(_directKey) ?? AppHaptics.defaultDirect;
    AppHaptics.setEnabled(_hapticFeedback);
    int readLevel(String key, int fallback) {
      final stored = prefs.get(key);
      return stored is int ? stored.clamp(0, 100) : fallback;
    }

    AppHaptics.intensity = readLevel(
      _hapticIntensityKey,
      AppHaptics.defaultIntensity,
    );
    PrinterAudio.volume = readLevel(
      _printerVolumeKey,
      PrinterAudio.defaultVolume,
    );
    PrinterAudio.enabled = prefs.getBool(_printerSoundKey) ?? true;
    _birthdays = prefs.getStringList(_birthdaysKey)?.toSet() ?? {};
    _nudgeVoice = NudgeVoice.byName(prefs.getString(_nudgeVoiceKey));
    _enableMap = prefs.getBool(_enableMapKey) ?? true;
    _recordTripPath = prefs.getBool(_recordTripPathKey) ?? true;
    _autoSaveStops = prefs.getBool(_autoSaveStopsKey) ?? true;
    final stopMinutes = prefs.getInt(_stopDetectionMinutesKey);
    _stopDetectionMinutes = stopDetectionChoices.contains(stopMinutes)
        ? stopMinutes!
        : 5;
    _savedPlaceNoticeDismissed =
        prefs.getBool(_savedPlaceNoticeDismissedKey) ?? false;
    _weekly
      ..clear()
      ..addAll(prefs.getStringList("weekly_checkpoints") ?? const <String>[]);
    _transactionReminderEnabled =
        prefs.getBool(_transactionReminderEnabledKey) ?? true;
    _transactionReminderTimes = await _readReminderTimes(
      prefs,
      listKey: _transactionReminderTimesKey,
      legacyKey: _transactionReminderMinutesKey,
      fallback: const [20 * 60],
    );
    _journeyReminderEnabled =
        prefs.getBool(_journeyReminderEnabledKey) ?? false;
    _journeyReminderTimes = await _readReminderTimes(
      prefs,
      listKey: _journeyReminderTimesKey,
      legacyKey: _journeyReminderMinutesKey,
      fallback: const [8 * 60],
    );
    // Pushed into the formatter HERE, once, rather than at each call site.
    AppFormat.setNumberStyle(_numberStyle);
    AppFormat.setCurrencyCode(_currency.code);
    // ThemeMode is STILL stored as an index, deliberately. Its enum is not
    // changing, nothing is being removed from it, and rewriting working
    // persistence for no benefit is scope this was not asked for. Currency and
    // the palette were different because THEIR enums did change.
    _themeMode =
        ThemeMode.values[themeIndex.clamp(0, ThemeMode.values.length - 1)];
    _palette = await _readPalette(prefs);

    _iconFollowsTheme = prefs.getBool(_iconFollowsThemeKey) ?? true;
    _iconMono = prefs.getBool(_iconMonoKey) ?? false;
    final fixedName = prefs.getString(_iconFixedPaletteKey);
    _iconFixedPalette = fixedName == null ? null : _paletteByName(fixedName);
    // Rule 13: an upgrade with no stored value falls back to the current theme
    // when it has artwork, otherwise to Gruvbox, the pack the manifest enables.
    // A stored Generic (which no build should write) is likewise repaired,
    // never kept.
    final storedLast = lastAppliedName == null
        ? null
        : _paletteByName(lastAppliedName);
    _iconLastAppliedPalette = storedLast != null && storedLast.hasLauncherIcon
        ? storedLast
        : (_palette.hasLauncherIcon ? _palette : AppPalette.gruvbox);
    await prefs.setString(
      _iconLastAppliedPaletteKey,
      _iconLastAppliedPalette.name,
    );
    notifyListeners();
  }

  /// The saved palette, by name; migrated from the legacy index exactly once.
  Future<AppPalette> _readPalette(SharedPreferences prefs) async {
    // The name key FIRST, and it is a DIFFERENT key from the legacy one.
    // `SharedPreferences.getString` on a key holding an int throws, so sharing
    // the key would have turned every returning user's first launch into a
    // crash rather than a silent re-theme.
    final name = prefs.getString(_paletteNameKey);
    if (name != null) {
      // `dusk` and `tbrn` were removed as families. A saved user resolves to
      // their replacement, Solitude, and the stored name is REWRITTEN so no
      // later read can see a palette that no longer exists. No other name is
      // migrated.
      if (name == 'tbrn' || name == 'dusk') {
        await setPalette(AppPalette.solitude);
        return AppPalette.solitude;
      }
      // An unrecognised NAME falls back to the default rather than throwing. A
      // future build may write a palette this one has never heard of, and a
      // launch failure over a colour is not an acceptable trade.
      return _paletteByName(name) ?? AppTheme.defaultPalette;
    }

    final legacyIndex = prefs.getInt(_legacyPaletteIndexKey);
    if (legacyIndex == null) return AppTheme.defaultPalette;

    final migrated =
        _legacyPaletteByIndex[legacyIndex] ?? AppTheme.defaultPalette;
    await setPalette(migrated);
    return migrated;
  }

  static AppPalette? _paletteByName(String name) {
    for (final palette in AppPalette.values) {
      if (palette.name == name) return palette;
    }
    return null;
  }

  /// The persisted currency, by name, with the old index honoured once.
  ///
  /// An unrecognised name falls back to the rupee rather than throwing: a
  /// corrupt or hand-edited value should cost a user their currency preference,
  /// not the ability to open the app.
  static Currency storedCurrency(SharedPreferences prefs) =>
      _readCurrency(prefs, prefs.getInt(_legacyCurrencyIndexKey));

  static Currency _readCurrency(SharedPreferences prefs, int? legacyIndex) {
    final stored = prefs.getString(_currencyNameKey);
    if (stored != null) {
      for (final currency in Currency.values) {
        if (currency.code == stored) return currency;
      }
    }
    // A legacy index is only meaningful against the OLD three-value enum, whose
    // order was [rs, usd, eur] -- and those three are the first, second and
    // fifth values now. Read against the CURRENT list it would turn a saved
    // Euro into Pounds, so the old meaning is stated here rather than inferred.
    if (legacyIndex != null && legacyIndex >= 0 && legacyIndex < 3) {
      return switch (legacyIndex) {
        0 => Currency.rs,
        1 => Currency.usd,
        _ => Currency.eur,
      };
    }
    return Currency.rs;
  }

  /// The persisted number shape, by name, defaulting when absent or unreadable.
  static NumberStyle _readNumberStyle(SharedPreferences prefs) {
    final stored = prefs.getString(_numberStyleKey);
    if (stored == null) return NumberStyle.auto;
    for (final style in NumberStyle.values) {
      if (style.name == stored) return style;
    }
    // A corrupt value costs a preference, not the ability to open the app.
    return NumberStyle.auto;
  }

  /// The persisted display scale, clamped and stepped, defaulting to 1.0.
  ///
  /// Reads the raw value rather than calling `getDouble`: a preference written
  /// by an older or hand-edited build may hold an int, a string or a bool, and
  /// `getDouble` on those throws. A corrupt value falls back to the untransformed
  /// UI instead of failing launch.
  static double _readDisplayScale(SharedPreferences prefs) {
    final stored = prefs.get(_displayScaleKey);
    if (stored is! num) return 1.0;
    final value = stored.toDouble();
    if (!value.isFinite) return 1.0;
    return _normaliseDisplayScale(value);
  }

  /// Clamps [value] to the slider's ends and rounds it to a 0.25 step.
  ///
  /// The snap happens AFTER the clamp, so a corrupt 99 resolves to the maximum
  /// (1.5) rather than to an out-of-range step. A non-finite input is 1.0: the
  /// UI has no meaningful answer for NaN or infinity, and returning the default
  /// is the least surprising repair.
  static double _normaliseDisplayScale(double value) {
    if (!value.isFinite) return 1.0;
    final clamped = value.clamp(minDisplayScale, maxDisplayScale).toDouble();
    final steps = (clamped / displayScaleStep).round();
    return (steps * displayScaleStep)
        .clamp(minDisplayScale, maxDisplayScale)
        .toDouble();
  }

  /// Chooses the app-wide display scale.
  ///
  /// The persisted value is the NORMALISED one, not the raw argument, so what
  /// comes back after a relaunch is exactly what the row last showed. An
  /// unchanged value is ignored: the slider's `onChangeEnd` can fire with the
  /// value already in force, and re-writing it would notify the whole app for
  /// no change.
  Future<void> setDisplayScale(double value) async {
    final next = _normaliseDisplayScale(value);
    if (next == _displayScale) return;
    _displayScale = next;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_displayScaleKey, next);
    notifyListeners();
  }

  /// Chooses the number shape.
  Future<void> setNumberStyle(NumberStyle style) async {
    if (style == _numberStyle) return;
    _numberStyle = style;
    AppFormat.setNumberStyle(style);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_numberStyleKey, style.name);
    notifyListeners();
  }

  Future<void> setHideWidgetAmounts(bool value) async {
    if (value == _hideWidgetAmounts) return;
    _hideWidgetAmounts = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_hideWidgetAmountsKey, value);
    notifyListeners();
  }

  int get printerVolume => PrinterAudio.volume;
  int get hapticIntensity => AppHaptics.intensity;

  Future<void> setPrinterVolume(int value) async {
    final level = value.clamp(0, 100);
    if (printerVolume == level) return;
    PrinterAudio.volume = level;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_printerVolumeKey, printerVolume);
  }

  bool get directHaptics => AppHaptics.direct;
  Future<void> setDirectHaptics(bool value) async {
    if (value == directHaptics) return;
    AppHaptics.direct = value;
    notifyListeners();
    await (await SharedPreferences.getInstance()).setBool(_directKey, value);
  }

  Future<void> setHapticIntensity(int value) async {
    final level = value.clamp(0, 100);
    if (hapticIntensity == level) return;
    AppHaptics.intensity = level;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_hapticIntensityKey, hapticIntensity);
  }

  bool get printerSoundEnabled => PrinterAudio.enabled;
  Future<void> setPrinterSound(bool value) async {
    if (PrinterAudio.enabled == value) return;
    PrinterAudio.enabled = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_printerSoundKey, PrinterAudio.enabled);
  }

  /// Turns haptic feedback on or off.
  ///
  /// Enabling confirms itself with one tap, after the flag is on so the tap is
  /// actually sent. Disabling is already felt on the switch that turned it off,
  /// so it stays silent and the flag goes off before the next control can fire.
  Future<void> setHapticFeedback(bool value) async {
    if (value == _hapticFeedback) return;
    _hapticFeedback = value;
    AppHaptics.setEnabled(value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_hapticFeedbackKey, value);
    if (value) AppHaptics.tap();
    notifyListeners();
  }

  /// Chooses the nudge voice. Stored by name so a future enum cannot re-point it.
  Future<void> setNudgeVoice(NudgeVoice voice) async {
    if (voice == _nudgeVoice) return;
    _nudgeVoice = voice;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_nudgeVoiceKey, voice.name);
    notifyListeners();
  }

  Future<void> setEnableMap(bool value) async {
    if (value == _enableMap) return;
    _enableMap = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enableMapKey, value);
    notifyListeners();
  }

  Future<void> setRecordTripPath(bool value) async {
    if (value == _recordTripPath) return;
    _recordTripPath = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_recordTripPathKey, value);
    notifyListeners();
  }

  Future<void> setStopDetectionMinutes(int value) async {
    if (_stopDetectionMinutes == value ||
        !stopDetectionChoices.contains(value)) {
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_stopDetectionMinutesKey, value);
    _stopDetectionMinutes = value;
    notifyListeners();
  }

  Future<void> setAutoSaveStops(bool value) async {
    if (value == _autoSaveStops) return;
    _autoSaveStops = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_autoSaveStopsKey, value);
    notifyListeners();
  }

  /// Records the saved-place notice's dismissal, once and permanently.
  ///
  /// Idempotent rather than "notify only on change": a notice that reappears
  /// during the SAME session because a re-dismiss was a no-op is worse than an
  /// extra notification the UI never sees.
  Future<void> dismissSavedPlaceNotice() async {
    _savedPlaceNoticeDismissed = true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_savedPlaceNoticeDismissedKey, true);
    notifyListeners();
  }

  Future<void> setTransactionReminder({
    bool? enabled,
    int? minutes,
    List<int>? times,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (enabled != null && enabled != _transactionReminderEnabled) {
      _transactionReminderEnabled = enabled;
      await prefs.setBool(_transactionReminderEnabledKey, enabled);
    }
    final next = times ?? (minutes == null ? null : [minutes]);
    if (next != null) {
      _transactionReminderTimes = _normaliseTimes(next);
      await _writeReminderTimes(
        prefs,
        _transactionReminderTimesKey,
        _transactionReminderTimes,
      );
    }
    notifyListeners();
  }

  Future<void> setJourneyReminder({
    bool? enabled,
    int? minutes,
    List<int>? times,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (enabled != null && enabled != _journeyReminderEnabled) {
      _journeyReminderEnabled = enabled;
      await prefs.setBool(_journeyReminderEnabledKey, enabled);
    }
    final next = times ?? (minutes == null ? null : [minutes]);
    if (next != null) {
      _journeyReminderTimes = _normaliseTimes(next);
      await _writeReminderTimes(
        prefs,
        _journeyReminderTimesKey,
        _journeyReminderTimes,
      );
    }
    notifyListeners();
  }

  Future<void> addTransactionReminderTime(int minutes) async {
    await setTransactionReminder(
      times: [..._transactionReminderTimes, minutes],
    );
  }

  Future<void> removeTransactionReminderTime(int minutes) async {
    await setTransactionReminder(
      times: [..._transactionReminderTimes]..remove(minutes),
    );
  }

  Future<void> addJourneyReminderTime(int minutes) async {
    await setJourneyReminder(times: [..._journeyReminderTimes, minutes]);
  }

  Future<void> removeJourneyReminderTime(int minutes) async {
    await setJourneyReminder(
      times: [..._journeyReminderTimes]..remove(minutes),
    );
  }

  static List<int> _normaliseTimes(Iterable<int> values) {
    final set = <int>{};
    for (final value in values) {
      set.add(value.clamp(0, 24 * 60 - 1));
    }
    final list = set.toList()..sort();
    return list;
  }

  static Future<List<int>> _readReminderTimes(
    SharedPreferences prefs, {
    required String listKey,
    required String legacyKey,
    required List<int> fallback,
  }) async {
    final stored = prefs.getStringList(listKey);
    if (stored != null) {
      final parsed = <int>[];
      for (final value in stored) {
        final minutes = int.tryParse(value);
        if (minutes != null) parsed.add(minutes);
      }
      return _normaliseTimes(parsed);
    }
    final legacy = prefs.getInt(legacyKey);
    final migrated = legacy == null ? fallback : [legacy];
    final values = _normaliseTimes(migrated);
    await _writeReminderTimes(prefs, listKey, values);
    await prefs.remove(legacyKey);
    return values;
  }

  static Future<void> _writeReminderTimes(
    SharedPreferences prefs,
    String key,
    List<int> times,
  ) async {
    await prefs.setStringList(key, [for (final minutes in times) '$minutes']);
  }

  Future<void> setCurrency(Currency currency) async {
    // The formatter follows the currency even when the value did not move: a
    // direct/programmatic set is still the point where the grouping rule and
    // the symbol placement are decided.
    AppFormat.setCurrencyCode(currency.code);
    if (_currency == currency) return;
    _currency = currency;
    final prefs = await SharedPreferences.getInstance();
    // BY NAME, and the legacy index is REMOVED rather than left behind. Leaving
    // it means a user who somehow ended up holding both has two sources of truth
    // for one setting, and the one that wins is whichever is read first.
    await prefs.setString(_currencyNameKey, currency.code);
    await prefs.remove(_legacyCurrencyIndexKey);
    notifyListeners();
  }

  /// Chooses a VARIANT of the current family.
  ///
  /// Writes through to [setThemeMode] so there is exactly one persisted fact
  /// about brightness. Two setters writing two keys would let them disagree, and
  /// which one won would depend on read order.
  Future<void> setVariant(ThemeVariant value) => setThemeMode(switch (value) {
    ThemeVariant.system => ThemeMode.system,
    ThemeVariant.light => ThemeMode.light,
    ThemeVariant.dark => ThemeMode.dark,
  });

  Future<void> setThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_themeKey, mode.index);
    notifyListeners();
  }

  Future<void> setPalette(AppPalette palette) async {
    if (_themeFile != null) await customTheme(null);
    if (_palette == palette && _migratedPalette) return;
    _palette = palette;
    _migratedPalette = true;

    // A family change must not leave a variant the new family does not have.
    // Switching to Gruvbox while the app was in Light would otherwise keep a
    // stored "light" that Gruvbox has no answer for, and the next launch would
    // have to guess. System is the safe landing: every family offers it.
    if (!palette.hasVariant(variant)) {
      _themeMode = ThemeMode.system;
      final prefsEarly = await SharedPreferences.getInstance();
      await prefsEarly.setInt(_themeKey, _themeMode.index);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_paletteNameKey, palette.name);
    // Applying a family with artwork is the moment its icon becomes the pack
    // on screen. Generic writes nothing here: it has no icon to apply.
    if (palette.hasLauncherIcon) {
      _iconLastAppliedPalette = palette;
      await prefs.setString(_iconLastAppliedPaletteKey, palette.name);
    }
    // Removed once the name is written, so the legacy value cannot be read again
    // by a later build and re-migrated onto top of a newer preference.
    await prefs.remove(_legacyPaletteIndexKey);
    notifyListeners();
  }

  /// Whether the launcher icon follows the app palette.
  ///
  /// Turning follow OFF freezes what the user is looking at right now: if no
  /// fixed palette was ever saved, the current palette is persisted in the same
  /// operation, so the icon cannot silently jump to a stale default.
  Future<void> setIconFollowsTheme(bool follow) async {
    _iconFollowsTheme = follow;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_iconFollowsThemeKey, follow);
    if (!follow) {
      if (_iconFixedPalette == null) {
        // First No freezes what the user is looking at. While the theme is
        // Generic, that is the last icon that actually has artwork.
        _iconFixedPalette = _palette.hasLauncherIcon
            ? _palette
            : _iconLastAppliedPalette;
        await prefs.setString(_iconFixedPaletteKey, _iconFixedPalette!.name);
      } else if (!_iconFixedPalette!.hasLauncherIcon) {
        // Repair a value no build should have written rather than freeze an
        // alias that does not exist.
        _iconFixedPalette = _iconLastAppliedPalette;
        await prefs.setString(_iconFixedPaletteKey, _iconFixedPalette!.name);
      }
      // Freezing a pack applies it, so it becomes the last applied pack too.
      _iconLastAppliedPalette = _iconFixedPalette!;
      await prefs.setString(
        _iconLastAppliedPaletteKey,
        _iconLastAppliedPalette.name,
      );
    }
    notifyListeners();
  }

  /// Freezes the launcher icon on [palette] (used when follow is OFF).
  Future<void> setIconFixedPalette(AppPalette palette) async {
    assert(
      palette.hasLauncherIcon,
      '${palette.name} has no launcher icon and cannot be a fixed choice',
    );
    if (!palette.hasLauncherIcon) return;
    _iconFixedPalette = palette;
    _iconLastAppliedPalette = palette;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_iconFixedPaletteKey, palette.name);
    await prefs.setString(_iconLastAppliedPaletteKey, palette.name);
    notifyListeners();
  }

  /// Switches the launcher icon between the colour mark and the mono silhouette.
  Future<void> setIconMono(bool mono) async {
    _iconMono = mono;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_iconMonoKey, mono);
    notifyListeners();
  }
}
