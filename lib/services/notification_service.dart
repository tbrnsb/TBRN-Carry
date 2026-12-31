import 'dart:async';
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import 'package:daily_companion/tutorial/practice_mode.dart';

class NotificationService {
  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  /// The native builder for the journey chip. Android 16's promoted ongoing
  /// card needs builder flags the plugin does not expose; other platforms fall
  /// back to the plugin below.
  static const MethodChannel _journeyLiveChannel = MethodChannel(
    'com.tbrnsb.daily_companion/journey_live',
  );

  /// Drawable names for the two notification groups.
  ///
  /// Android's status-bar icon is a white mask, so these are the dedicated
  /// `res/drawable/ic_stat_*` vectors rather than the launcher icon. They are
  /// also listed in `res/raw/keep.xml` so the release shrinker cannot drop the
  /// resources that are only named in Dart strings.
  static const String journeyIcon = 'ic_stat_journey';
  static const String moneyIcon = 'ic_stat_money';

  /// The accent Android paints behind notification icons.
  ///
  /// Starts on Solitude's dark primary so a notification posted before the
  /// first frame still has the app's colour; [setAccentColor] replaces it with
  /// the active theme's primary from `MaterialApp.builder`.
  static Color accentColor = const Color(0xFFA8ADB0);

  /// Updates [accentColor] from the live theme.
  static void setAccentColor(Color color) => accentColor = color;

  /// Payloads from notifications the user tapped after launch.
  ///
  /// A broadcast stream so the root screen can subscribe once. The app owns
  /// navigation; this service only reports that a notification asked for a
  /// destination.
  static final StreamController<String> _taps =
      StreamController<String>.broadcast();
  static Stream<String> get taps => _taps.stream;

  /// A tap that launched the app before any screen existed to hear it.
  static String? _pendingPayload;

  static String? takePendingPayload() {
    final payload = _pendingPayload;
    _pendingPayload = null;
    return payload;
  }

  /// Prefs key recording that the system prompt has been answered.
  ///
  /// Persisted rather than kept in memory, because "has it been asked yet" is
  /// a question about the INSTALL, not about this run. Android answers
  /// `POST_NOTIFICATIONS` at most once: a second request after a refusal is a
  /// silent no-op that never reaches the user, so a user who refused at launch
  /// and opens Settings after a restart has to be sent to system Settings
  /// rather than shown a prompt the system will swallow.
  static const String _permissionAskedKey = 'notification_permission_asked';

  /// The last answer to [hasAskedPermission]; null until it has been read.
  static bool? _permissionAsked;

  /// The clock-seeded counter behind [nextNotificationId].
  static int _lastNotificationId = 0;

  /// Forgets everything this class remembers. For tests only: the prompt flag
  /// and the id counter are both static, so without this the second test in a
  /// file would inherit the first one's answers.
  @visibleForTesting
  static void resetForTesting() {
    _permissionAsked = null;
    _lastNotificationId = 0;
  }

  /// The id for the next notification.
  ///
  /// A monotonic counter SEEDED FROM THE CLOCK, but folded into the positive
  /// 32-bit range. The clock itself is 13 digits and the plugin's platform
  /// channel takes a Java `int`, so passing millisecondsSinceEpoch threw
  /// `Invalid argument (id): must fit within the size of a 32-bit integer` —
  /// and because an arrival check runs after every location fix, that surfaced
  /// as "Failed to get location" on the Add-place screen.
  ///
  /// Counting up from the folded seed still makes every id unique while
  /// starting near the present, and never runs backwards if the clock moves to
  /// an earlier date mid-run.
  static const int _maxNotificationId = 0x7FFFFFFF;

  @visibleForTesting
  static int nextNotificationId() {
    final seed = DateTime.now().millisecondsSinceEpoch % _maxNotificationId;
    if (seed > _lastNotificationId) {
      _lastNotificationId = seed;
    }
    final id = _lastNotificationId;
    _lastNotificationId = id >= _maxNotificationId - 1 ? 1 : id + 1;
    return id;
  }

  static Future<void> initialize() async {
    if (kIsWeb) return;
    try {
      await _initialize();
    } catch (_) {
      // Notifications unavailable (e.g. in tests) — non-fatal.
    }
  }

  /// Whether the timezone database has been loaded.
  ///
  /// `tz.local` answers in UTC until it is, which would schedule every
  /// reminder hours off from the time the user picked — silently, because UTC
  /// is a perfectly valid timezone to schedule in.
  static bool _timezonesLoaded = false;

  static void _ensureTimezones() {
    if (_timezonesLoaded) return;
    try {
      tz_data.initializeTimeZones();
      _timezonesLoaded = true;
    } catch (_) {
      // Already loaded, or the data is unavailable — either way there is
      // nothing more to load.
    }
  }

  static Future<void> _initialize() async {
    // BEFORE anything schedules: `tz.local` answers in UTC until the database
    // is loaded, and every zonedSchedule goes through it.
    _ensureTimezones();

    const android = AndroidInitializationSettings('@drawable/ic_stat_journey');
    // Only ask from ensurePermission when someone turns on an alert.
    const ios = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    const linux = LinuxInitializationSettings(defaultActionName: 'Open app');
    const settings = InitializationSettings(
      android: android,
      iOS: ios,
      linux: linux,
    );

    await _plugin.initialize(
      settings,
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload;
        if (payload != null && payload.isNotEmpty) _taps.add(payload);
      },
    );

    // A cold launch from a notification happens before HomeScreen exists.
    // Keep that payload until the root screen asks for it.
    final launch = await _plugin.getNotificationAppLaunchDetails();
    final launchedPayload = launch?.didNotificationLaunchApp == true
        ? launch?.notificationResponse?.payload
        : null;
    if (launchedPayload != null && launchedPayload.isNotEmpty) {
      _pendingPayload = launchedPayload;
    }
  }

  /// Whether alerts from this app are allowed to appear right now.
  ///
  /// Reads state only and never prompts: Android's request is one-shot, so the
  /// Settings row has to be able to report "Off" — and send the user to system
  /// Settings — without re-asking a question that would be ignored.
  ///
  /// Returns false when the platform could not be reached at all, rather than
  /// guessing "On": a promise that alerts will appear is the one claim nothing
  /// here was able to check.
  static Future<bool> notificationsEnabled() async {
    if (kIsWeb) return true;
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (android != null) {
        return await android.areNotificationsEnabled() ?? false;
      }

      final ios = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      if (ios != null) {
        return (await ios.checkPermissions())?.isEnabled ?? false;
      }

      // Linux and Windows have no runtime notification permission: nothing to
      // be missing, so nothing is blocking the alert.
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Whether the system prompt has already been answered for this install.
  ///
  /// This is the fork in the road for Settings: if it has not been asked yet,
  /// the app can still put the prompt on screen; once it has, Android swallows
  /// a second request, so the only route left is the switch in system Settings.
  ///
  /// Reads the persisted flag once and then answers from memory. If the
  /// preferences cannot be read at all, the answer is "not asked" — the worst
  /// case is one request that Android would swallow anyway.
  static Future<bool> hasAskedPermission() async {
    final cached = _permissionAsked;
    if (cached != null) return cached;
    try {
      final prefs = await SharedPreferences.getInstance();
      _permissionAsked = prefs.getBool(_permissionAskedKey) ?? false;
    } catch (_) {
      _permissionAsked = false;
    }
    return _permissionAsked!;
  }

  /// Records that the prompt has been put on screen, in memory and in prefs.
  ///
  /// Called only once the request has RETURNED — never before it goes out, and
  /// never from a `finally`.
  ///
  /// Written BEFORE the request, a process killed while the system dialog is
  /// up (OOM kill, swipe-away, a crash) never resumed, so `true` was persisted
  /// for a prompt the user may never have seen, and every later
  /// [ensurePermission] then answered false WITHOUT asking: the per-place
  /// toggle recorded `enabled=true`, the user waited for alerts the phone would
  /// never show, and nothing pointed at Settings.
  ///
  /// Written from a `finally` after the request, a throw — a
  /// `MissingPluginException` from a plugin nothing registered, a
  /// `PlatformException` from a channel that is down — displayed NOTHING and
  /// still burned the one ask Android grants per install, so the user lost
  /// their only prompt to a failure they never saw. A throw now skips this
  /// method entirely and leaves the flag unwritten: the next attempt asks
  /// again, and a repeat Android decides to swallow is harmless, because it
  /// just answers false.
  static Future<void> _markPermissionAsked() async {
    _permissionAsked = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_permissionAskedKey, true);
    } catch (_) {
      // Best effort: this run already has the answer in memory, and losing the
      // persistent copy costs at most one swallowed request later.
    }
  }

  /// Asks for the notification permission if it has not been asked for yet,
  /// and reports whether alerts are allowed afterwards.
  ///
  /// Must be called AFTER [initialize]: the plugin requires initialization
  /// before it can ask. On Android 13+ `POST_NOTIFICATIONS` starts DENIED on a
  /// fresh install, so without this call every `showTripReminder` is dropped
  /// by the system in silence — the toggle in a place's settings says ON and
  /// nothing arrives.
  ///
  /// Never throws. A failure to reach the platform comes back as false, which
  /// is the state the caller would have read anyway; a permission already
  /// answered returns that answer without prompting again. See
  /// [hasAskedPermission].
  static Future<bool> ensurePermission() async {
    if (kIsWeb) return true;
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (android != null) {
        if (await android.areNotificationsEnabled() ?? false) return true;
        if (await hasAskedPermission()) return false;
        final answered =
            await android.requestNotificationsPermission() ?? false;
        // Only a request that CAME BACK is an attempt worth recording. A throw
        // skips this line and the flag stays unwritten, so the next call asks
        // again. See [_markPermissionAsked].
        await _markPermissionAsked();
        return answered;
      }

      final ios = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      if (ios != null) {
        if ((await ios.checkPermissions())?.isEnabled ?? false) return true;
        if (await hasAskedPermission()) return false;
        final answered = await ios.requestPermissions() ?? false;
        await _markPermissionAsked();
        return answered;
      }

      // No runtime permission on this platform — nothing to ask.
      return true;
    } catch (_) {
      // Non-fatal, like `initialize()` above: the alerts stay as they are and
      // the Settings row reports what it could read.
      return false;
    }
  }

  // Set only while the real home route is mounted. The ongoing recording
  // notification always uses its own Android path.
  static Future<bool> Function(String, String, String?, String)? inApp;

  static const samples = <String, (String, String, String)>{
    'Midweek plan': (
      'Midweek money check',
      'Check what’s left in your spending groups before the weekend.',
      'plan',
    ),
    'Weekend review': (
      'Before the weekend',
      'Review upcoming bills and mark anything you’ve already paid.',
      'bills',
    ),
    'Arrival': (
      'You’ve reached home',
      'Review today’s agenda and check in.',
      'overview',
    ),
    'Journey': (
      'Time to leave for Patan',
      'Your trip starts in 15 minutes. Check your pack before you leave.',
      'start-journey',
    ),
    'Budget': (
      'Rs. 420 left for food',
      'You’ve spent Rs. 2,580 of Rs. 3,000 this month.',
      'budgets',
    ),
    'Payday': (
      'Payday is here',
      'Review your bills before you allocate this month’s income.',
      'plan',
    ),
    'Bill': (
      'Rent is due today',
      'Rs. 2,000 is due. Open bills to record a payment.',
      'bills',
    ),
    'Ledger': (
      'Three days since your last entry',
      'Log an expense or review your recent transactions.',
      'transactions',
    ),
    'Check-in': (
      'Your evening check-in',
      'Take a moment to review your day.',
      'overview',
    ),
  };

  static Future<bool> preview(String name) async {
    final sample = samples[name];
    if (sample == null || PracticeMode.active || kIsWeb) return false;
    try {
      await initialize();
      if (!await ensurePermission()) return false;
      final (title, body, target) = sample;
      final journey = target == 'start-journey' || target == 'overview';
      await _plugin.show(
        _stableId('debug-preview-$name'),
        'Test · $title',
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            'companion_previews',
            'Test notifications',
            icon: journey ? journeyIcon : moneyIcon,
            color: accentColor,
            importance: Importance.high,
            priority: Priority.high,
            styleInformation: BigTextStyleInformation(
              body,
              summaryText: 'TBRN Carry · Preview',
            ),
            timeoutAfter: 60000,
            autoCancel: true,
          ),
        ),
        payload: 'dailycompanion://$target',
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> showTripReminder({
    required String title,
    required String body,
    String icon = journeyIcon,
    String? payload,
    String? deviceNotificationKey,
  }) async {
    if (PracticeMode.active) {
      PracticeMode.suppressed++;
      return;
    }
    // Stop suggestions own their presentation and acknowledgement. A stable
    // device key lets that flow withdraw the system alert when its prompt opens.
    final handler = deviceNotificationKey == null ? inApp : null;
    final key =
        deviceNotificationKey ??
        'arrival-${DateTime.now().microsecondsSinceEpoch}';
    if (handler != null && await handler(title, body, payload, key)) return;
    if (kIsWeb) return;

    final androidDetails = AndroidNotificationDetails(
      'journey_reminders',
      'Journey reminders',
      styleInformation: BigTextStyleInformation(
        body,
        summaryText: icon == moneyIcon
            ? 'TBRN Carry · Money'
            : 'TBRN Carry · Journeys',
      ),
      icon: icon,
      color: accentColor,
      importance: Importance.max,
      priority: Priority.high,
      channelDescription: 'Trip reminders and active journey arrivals',
    );
    const iosDetails = DarwinNotificationDetails();
    const linuxDetails = LinuxNotificationDetails();
    final details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
      linux: linuxDetails,
    );

    try {
      await _plugin.show(
        handler == null && deviceNotificationKey == null
            ? nextNotificationId()
            : _stableId(key),
        title,
        body,
        details,
        payload: handler != null && payload != null
            ? Uri.parse(payload)
                  .replace(queryParameters: {'reminder': key})
                  .toString()
            : payload,
      );
    } catch (_) {
      // A notification that cannot be posted must never fail the action that
      // asked for it. The arrival check runs on every location fix; letting
      // this exception escape turned a good GPS fix into "Failed to get
      // location" on the Add-place screen.
    }
  }

  /// The one ongoing journey notification.
  ///
  /// A stable id, unlike [nextNotificationId], because this is a single card
  /// that is replaced while the journey runs and cancelled when it ends. A
  /// fresh id on every minute would leave a trail of stale timers.
  static const int journeyLiveId = 731001;
  static int _liveGeneration = 0;

  /// A compact elapsed clock: `01:10` under a day, `12d 06:30` after.
  ///
  /// The status-bar chip's chronometer counts up by itself; this is the body
  /// line, where a trip that has run for twelve days must say `12d`, not
  /// `292:30`. Negative durations are clamped to zero so a clock change cannot
  /// print a minus sign into a notification.
  static String formatJourneyElapsed(Duration elapsed) {
    final total = elapsed.isNegative ? Duration.zero : elapsed;
    final days = total.inDays;
    final hours = total.inHours % 24;
    final minutes = total.inMinutes % 60;
    String two(int value) => value.toString().padLeft(2, '0');
    return days > 0
        ? '${days}d ${two(hours)}:${two(minutes)}'
        : '${two(hours)}:${two(minutes)}';
  }

  /// Posts or replaces the ongoing journey card.
  ///
  /// [startedAt] is the chronometer base, not the post time: Android counts
  /// from it, so the chip is already at the real elapsed value when the card
  /// first appears. The body is refreshed by the watcher so a multi-day trip
  /// keeps the day count current.
  static Future<void> showJourneyLive({
    required String journeyId,
    required String title,
    required String body,
    required DateTime startedAt,
    String? shortText,
  }) async {
    if (PracticeMode.active || kIsWeb) return;
    final generation = ++_liveGeneration;
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        final shown = await _journeyLiveChannel.invokeMethod<bool>('show', {
          'title': title,
          'body': body,
          'shortText': shortText ?? body,
          'startedAt': startedAt.millisecondsSinceEpoch,
          'journeyId': journeyId,
          'color': accentColor.toARGB32(),
        });
        if (shown == true) return;
      } catch (_) {
        // Fall through to the plugin when the native side is unavailable
        // (an older install, a test harness, or the engine not attached).
      }
    }
    if (generation != _liveGeneration) return;
    final androidDetails = AndroidNotificationDetails(
      'journey_live',
      'Journey in progress',
      channelDescription:
          'Elapsed time and packing progress for the journey you are on',
      icon: journeyIcon,
      color: accentColor,
      importance: Importance.low,
      priority: Priority.low,
      ongoing: true,
      autoCancel: false,
      onlyAlertOnce: true,
      showWhen: true,
      when: startedAt.millisecondsSinceEpoch,
      usesChronometer: true,
      chronometerCountDown: false,
      playSound: false,
      enableVibration: false,
      category: AndroidNotificationCategory.progress,
      visibility: NotificationVisibility.public,
      styleInformation: BigTextStyleInformation(body),
    );
    try {
      await _plugin.show(
        journeyLiveId,
        title,
        body,
        NotificationDetails(android: androidDetails),
        payload: 'dailycompanion://journey/$journeyId',
      );
    } catch (_) {
      // A journey notification is an accessory. If the channel is missing or
      // the permission was refused, the trip still works.
    }
  }

  /// Removes the ongoing journey card.
  static Future<void> cancelJourneyLive() async {
    final generation = ++_liveGeneration;
    if (kIsWeb) return;
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        await _journeyLiveChannel.invokeMethod<bool>('hide');
      } catch (_) {
        // Fall through to the plugin.
      }
    }
    try {
      if (generation == _liveGeneration) await _plugin.cancel(journeyLiveId);
    } catch (_) {
      // Same rule as [showJourneyLive]: never fail the journey action.
    }
  }

  /// Schedules a one-shot notification for [scheduledTime].
  ///
  /// ONE-SHOT, deliberately: the previous version passed
  /// `matchDateTimeComponents: DateTimeComponents.dateAndTime`, which tells
  /// the OS to repeat the notification EVERY DAY at that time — a "leave now"
  /// reminder for one trip that never stops firing. A journey reminder is a
  /// single fact about a single day.
  ///
  /// Answers whether the platform ACCEPTED the schedule, so the caller can
  /// report a failure instead of promising an alert that was dropped. On web
  /// there is no scheduler at all, so the answer is always false.
  static Future<bool> scheduleAt({
    required String id,
    required String title,
    required String body,
    required DateTime scheduledTime,
    String icon = journeyIcon,
    String? payload,
  }) async {
    if (PracticeMode.active) {
      PracticeMode.suppressed++;
      return false;
    }
    if (kIsWeb) return false;
    _ensureTimezones();

    final androidDetails = AndroidNotificationDetails(
      'journey_reminders',
      'Journey reminders',
      styleInformation: BigTextStyleInformation(
        body,
        summaryText: 'TBRN Carry · Trips',
      ),
      icon: icon,
      color: accentColor,
      importance: Importance.max,
      priority: Priority.high,
      channelDescription: 'Scheduled reminders for trips and important events',
    );
    const iosDetails = DarwinNotificationDetails();
    const linuxDetails = LinuxNotificationDetails();
    final details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
      linux: linuxDetails,
    );

    // Android 12+ refuses the `alarmClock` mode below unless the user has
    // granted "Alarms & reminders". The permission itself is declared in
    // AndroidManifest.xml — without that declaration the toggle does not even
    // exist and every schedule on a modern phone throws inside the plugin.
    // This asks ONCE, from the user's own "Remind me" tap, when the toggle is
    // still off, and gives up honestly when they decline. On Android 11 and
    // older, or on desktop, `android` is null and nothing here runs.
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (android != null) {
        final canSchedule = await android.canScheduleExactNotifications();
        if (canSchedule == false) {
          final granted = await android.requestExactAlarmsPermission();
          if (granted != true) return false;
        }
      }
    } catch (_) {
      // No platform behind the plugin at all (unit test, older engine), the
      // permission channel is missing, or another request is in flight. Let
      // the schedule attempt below be the judge: it fails closed on 31+, and
      // succeeds where no permission gate exists.
    }

    try {
      await _plugin.zonedSchedule(
        _stableId(id),
        title,
        body,
        tz.TZDateTime.from(scheduledTime, tz.local),
        details,
        androidScheduleMode: AndroidScheduleMode.alarmClock,
        payload: payload,
      );
      return true;
    } catch (_) {
      // The plugin is missing, the platform refused, or the channel cannot be
      // created. None of those will get better by throwing at the tap handler.
      return false;
    }
  }

  /// Schedules a notification that repeats every day at [minutesSinceMidnight].
  ///
  /// The first occurrence is the next local time that matches, today or
  /// tomorrow; `matchDateTimeComponents: time` then lets the OS repeat it.
  /// Inexact on purpose: a ledger nudge does not justify the "Alarms &
  /// reminders" permission or a wake-up at the exact second.
  static Future<bool> scheduleDaily({
    required String id,
    required String title,
    required String body,
    required int minutesSinceMidnight,
    String icon = journeyIcon,
  }) async {
    if (PracticeMode.active) {
      PracticeMode.suppressed++;
      return false;
    }
    if (kIsWeb) return false;
    _ensureTimezones();
    final next = nextDailyInstance(DateTime.now(), minutesSinceMidnight);

    final androidDetails = AndroidNotificationDetails(
      'daily_reminders',
      'Daily reminders',
      styleInformation: BigTextStyleInformation(
        body,
        summaryText: icon == moneyIcon
            ? 'TBRN Carry · Transactions'
            : 'TBRN Carry · Trips',
      ),
      icon: icon,
      color: accentColor,
      importance: Importance.high,
      priority: Priority.high,
      channelDescription: 'Daily nudges to log money or start a journey',
    );
    const iosDetails = DarwinNotificationDetails();
    const linuxDetails = LinuxNotificationDetails();
    final details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
      linux: linuxDetails,
    );

    try {
      await _plugin.zonedSchedule(
        _stableId(id),
        title,
        body,
        tz.TZDateTime.from(next, tz.local),
        details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: icon == moneyIcon
            ? 'dailycompanion://transactions'
            : 'dailycompanion://start-journey',
        matchDateTimeComponents: DateTimeComponents.time,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Schedules a notification that repeats every week on [weekday] at
  /// [minutesSinceMidnight].
  ///
  /// Used only for the Sunday recap, and only when the daily slot is free.
  /// [weekday] follows `DateTime`'s 1..7 (Monday..Sunday).
  static Future<bool> scheduleWeekly({
    required String id,
    required String title,
    required String body,
    required int weekday,
    required int minutesSinceMidnight,
    String icon = journeyIcon,
    String? destination,
  }) async {
    if (PracticeMode.active) {
      PracticeMode.suppressed++;
      return false;
    }
    if (kIsWeb) return false;
    _ensureTimezones();
    final now = DateTime.now();
    final next = nextWeeklyInstance(now, weekday, minutesSinceMidnight);

    final androidDetails = AndroidNotificationDetails(
      'daily_reminders',
      'Daily reminders',
      styleInformation: BigTextStyleInformation(
        body,
        summaryText: icon == moneyIcon
            ? 'TBRN Carry · Transactions'
            : 'TBRN Carry · Trips',
      ),
      icon: icon,
      color: accentColor,
      importance: Importance.high,
      priority: Priority.high,
      channelDescription: 'Daily nudges to log money or start a journey',
    );
    const iosDetails = DarwinNotificationDetails();
    const linuxDetails = LinuxNotificationDetails();
    final details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
      linux: linuxDetails,
    );

    try {
      await _plugin.zonedSchedule(
        _stableId(id),
        title,
        body,
        tz.TZDateTime.from(next, tz.local),
        details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: destination != null
            ? "dailycompanion://$destination"
            : icon == moneyIcon
            ? 'dailycompanion://transactions'
            : 'dailycompanion://start-journey',
        matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  /// The next local instant on [weekday] at [minutesSinceMidnight], strictly
  /// after [now].
  @visibleForTesting
  static DateTime nextWeeklyInstance(
    DateTime now,
    int weekday,
    int minutesSinceMidnight,
  ) {
    final minutes = minutesSinceMidnight.clamp(0, 1439);
    final hour = minutes ~/ 60;
    final minute = minutes % 60;
    final target = weekday.clamp(1, 7);
    var day = DateTime(now.year, now.month, now.day);
    var next = DateTime(day.year, day.month, day.day, hour, minute);
    while (next.weekday != target || !next.isAfter(now)) {
      day = day.add(const Duration(days: 1));
      next = DateTime(day.year, day.month, day.day, hour, minute);
    }
    return next;
  }

  /// Money reminders are approximate. A background sync must never open
  /// Android's exact-alarm permission screen.
  static Future<bool> schedulePlan(
    String key,
    DateTime at,
    String title,
    String body,
    String payload, {
    bool journey = false,
  }) async {
    if (kIsWeb || PracticeMode.active) return false;
    _ensureTimezones();
    if (journey) {
      try {
        final android = _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        if (await android?.canScheduleExactNotifications() == true) {
          await _plugin.zonedSchedule(
            _stableId(key),
            title,
            body,
            tz.TZDateTime.from(at, tz.local),
            NotificationDetails(
              android: AndroidNotificationDetails(
                'journey_reminders',
                'Journey reminders',
                styleInformation: BigTextStyleInformation(
                  body,
                  summaryText: 'TBRN Carry · Trips',
                ),
                color: accentColor,
                icon: journeyIcon,
                importance: Importance.max,
                priority: Priority.high,
              ),
            ),
            androidScheduleMode: AndroidScheduleMode.alarmClock,
            payload: payload,
          );
          return true;
        }
      } catch (_) {
        // Permission may have changed. Fall back without opening Settings.
      }
    }
    try {
      await _plugin.zonedSchedule(
        _stableId(key),
        title,
        body,
        tz.TZDateTime.from(at, tz.local),
        NotificationDetails(
          android: AndroidNotificationDetails(
            journey ? 'journey_reminders' : 'planning_reminders',
            journey ? 'Journey reminders' : 'Bills and savings',
            styleInformation: BigTextStyleInformation(
              body,
              summaryText: journey
                  ? 'TBRN Carry · Trips'
                  : 'TBRN Carry · Bills and savings',
            ),
            icon: journey ? journeyIcon : moneyIcon,
            color: accentColor,
            importance: Importance.high,
            priority: Priority.high,
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: payload,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Removes a scheduled reminder by its string key.
  static Future<void> cancelScheduled(String id) async {
    if (PracticeMode.active) {
      PracticeMode.suppressed++;
      return;
    }
    if (kIsWeb) return;
    try {
      await _plugin.cancel(_stableId(id));
    } catch (_) {
      // Nothing to cancel on a platform without notifications.
    }
  }

  /// The next local instant at [minutesSinceMidnight], strictly after [now].
  ///
  /// Pure so the day rollover and the exact-minute case can be tested without
  /// a plugin or a clock.
  @visibleForTesting
  static DateTime nextDailyInstance(DateTime now, int minutesSinceMidnight) {
    final minutes = minutesSinceMidnight.clamp(0, 1439);
    final hour = minutes ~/ 60;
    final minute = minutes % 60;
    var next = DateTime(now.year, now.month, now.day, hour, minute);
    if (!next.isAfter(now)) {
      // The DateTime constructor, not +24h: a daylight-saving day is not 24
      // hours, and the reminder should still land at the same wall-clock time.
      next = DateTime(now.year, now.month, now.day + 1, hour, minute);
    }
    return next;
  }

  /// A notification id that is the same number on every run of the app.
  ///
  /// [Object.hashCode] for strings is seeded per process: scheduling
  /// 'journey_start_reminder' on Monday and again on Tuesday produced two
  /// different ints, so the second alarm stacked next to the first instead of
  /// replacing it, and a cancel keyed on the string could never find the
  /// original. FNV-1a over the code units is boring arithmetic with one
  /// answer, kept inside a positive 32-bit int because the platform channel
  /// hands Java an `int`.
  static int _stableId(String id) {
    var hash = 0x811C9DC5; // FNV-1a 32-bit offset basis.
    for (final unit in id.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF; // FNV-1a 32-bit prime.
    }
    return hash & 0x7FFFFFFF;
  }
}
