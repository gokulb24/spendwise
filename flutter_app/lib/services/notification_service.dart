import 'package:app_settings/app_settings.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;


/// Schedules on-device reminder notifications. All calls are guarded so they
/// safely no-op on unsupported platforms / in tests (no plugin channel).
class NotificationService {
  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  static bool get _supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  // Diagnostic logging (no-op in production; flip to print when debugging).
  static void _log(String m) {}

  static const NotificationDetails _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'reminders',
      'Reminders',
      channelDescription: 'Reminders you set in SpendWise',
      importance: Importance.max,
      priority: Priority.high,
      // No custom icon → uses the default from init (the app launcher icon),
      // which is guaranteed to exist in the release APK.
    ),
  );

  static Future<void> init() async {
    if (_ready || !_supported) return;
    try {
      tzdata.initializeTimeZones();
      try {
        final info = await FlutterTimezone.getLocalTimezone();
        tz.setLocalLocation(tz.getLocation(info.identifier));
      } catch (_) {
        tz.setLocalLocation(tz.getLocation('Asia/Kolkata'));
      }
      const android = AndroidInitializationSettings('@mipmap/ic_launcher');
      await _plugin.initialize(
          settings: const InitializationSettings(android: android));
      // Explicitly create the channel so notifications are guaranteed to show.
      await _plugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(const AndroidNotificationChannel(
            'reminders',
            'Reminders',
            description: 'Reminders you set in SpendWise',
            importance: Importance.max,
          ));
      _ready = true;
      _log('init OK, tz=${tz.local.name}');
    } catch (e) {
      _log('init FAILED: $e');
    }
  }

  /// Ask for notification permission (Android 13+). This is the normal
  /// system pop-up; Android itself stops showing it after the user declines.
  ///
  /// Exact-alarm access is NOT requested here: on Android 12+ that means
  /// opening a system settings page, so it is only offered once, when the
  /// user saves a reminder (see [shouldOfferExactAlarms]).
  static Future<bool> requestPermission() async {
    if (!_supported) return false;
    await init();
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      final granted = await android?.requestNotificationsPermission();
      return granted ?? true;
    } catch (_) {
      return false;
    }
  }

  static const _exactAskedKey = 'exactAlarmAsked';

  /// True the first time a reminder is saved while exact alarms aren't
  /// allowed. Asking only once keeps the app from sending people to a
  /// settings page over and over; reminders still fire (a little less
  /// precisely) without it.
  static Future<bool> shouldOfferExactAlarms() async {
    if (!_supported) return false;
    await init();
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (await android?.canScheduleExactNotifications() ?? true) return false;
      final prefs = await SharedPreferences.getInstance();
      return !(prefs.getBool(_exactAskedKey) ?? false);
    } catch (_) {
      return false;
    }
  }

  /// Remember the offer was made, and open the system page if [open].
  static Future<void> answerExactAlarmOffer({required bool open}) async {
    try {
      await (await SharedPreferences.getInstance()).setBool(_exactAskedKey, true);
      if (!open) return;
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await android?.requestExactAlarmsPermission();
    } catch (_) {}
  }

  static int _idFor(String docId) => docId.hashCode & 0x7fffffff;

  /// Schedule at [when], trying the most reliable alarm type first and falling
  /// back if permission for it isn't available. `alarmClock` is treated by
  /// Android like a user alarm — exempt from Doze and most OEM battery killing.
  static Future<bool> _scheduleAt({
    required int id,
    required DateTime when,
    required String title,
    required String body,
    bool asAlarm = true,
    DateTimeComponents? repeat,
  }) async {
    if (!_ready) return false;
    // To-dos use the alarm-clock type (most reliable, but shows an alarm icon
    // in the status bar); bill/date reminders skip it.
    final modes = [
      if (asAlarm) AndroidScheduleMode.alarmClock,
      AndroidScheduleMode.exactAllowWhileIdle,
      AndroidScheduleMode.inexactAllowWhileIdle,
    ];
    for (final mode in modes) {
      try {
        await _plugin.zonedSchedule(
          id: id,
          scheduledDate: tz.TZDateTime.from(when, tz.local),
          notificationDetails: _details,
          androidScheduleMode: mode,
          // Set: the phone repeats it (daily/weekly/monthly/yearly) by itself.
          matchDateTimeComponents: repeat,
          title: title,
          body: body,
        );
        _log('scheduled id=$id at $when via $mode (tz=${tz.local.name})');
        return true;
      } catch (e) {
        _log('mode $mode FAILED for id=$id: $e');
      }
    }
    _log('ALL MODES FAILED for id=$id');
    return false;
  }

  /// Whether the app is currently allowed to show notifications at all.
  static Future<bool> areEnabled() async {
    if (!_supported) return false;
    await init();
    try {
      final a = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      return (await a?.areNotificationsEnabled()) ?? true;
    } catch (_) {
      return true;
    }
  }

  /// Opens this app's system notification settings screen.
  static Future<void> openNotificationSettings() async {
    try {
      await AppSettings.openAppSettings(type: AppSettingsType.notification);
    } catch (_) {}
  }

  static Future<void> cancel(String docId) async {
    if (!_supported) return;
    await init();
    try {
      await _plugin.cancel(id: _idFor(docId));
    } catch (_) {}
  }

  /// Cancel everything and schedule [alerts] (to-dos, bills, EMIs, premiums,
  /// family dates). Past ones are skipped.
  static Future<void> rescheduleAll(List<PlannedAlert> alerts) async {
    if (!_supported) return;
    _log('rescheduleAll called with ${alerts.length} alert(s)');
    await init();
    if (!_ready) return;
    try {
      await _plugin.cancelAll();
    } catch (_) {}
    final now = DateTime.now();
    for (final a in alerts) {
      // One-off alerts in the past are dropped; repeating ones always book
      // (the phone works out the next matching day itself).
      if (a.repeat == AlertRepeat.none && !a.when.isAfter(now)) continue;
      await _scheduleAt(
          id: _idFor(a.key),
          when: a.when,
          title: a.title,
          body: a.body,
          asAlarm: a.asAlarm,
          repeat: switch (a.repeat) {
            AlertRepeat.none => null,
            AlertRepeat.daily => DateTimeComponents.time,
            AlertRepeat.weekly => DateTimeComponents.dayOfWeekAndTime,
            AlertRepeat.monthly => DateTimeComponents.dayOfMonthAndTime,
            AlertRepeat.yearly => DateTimeComponents.dateAndTime,
          });
    }
  }

  /// Show a notification right now (budget alerts).
  static Future<void> showNow(String key, String title, String body) async {
    if (!_supported) return;
    await init();
    if (!_ready) return;
    try {
      await _plugin.show(
          id: _idFor(key),
          title: title,
          body: body,
          notificationDetails: _details);
    } catch (e) {
      _log('showNow failed: $e');
    }
  }

  /// Budget alerts fire once per month, category and level on this phone.
  static Future<bool> claimOnce(String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('alertSent:$key') ?? false) return false;
      await prefs.setBool('alertSent:$key', true);
      return true;
    } catch (_) {
      return false;
    }
  }
}

/// How a scheduled alert repeats. Repeating ones are re-armed by the phone
/// itself, so they keep coming even if the app isn't opened.
enum AlertRepeat { none, daily, weekly, monthly, yearly }

/// One notification to schedule.
class PlannedAlert {
  final String key; // stable id, e.g. "todo:abc" or "emi:loan1:2026-12-05"
  final DateTime when; // first time; for repeats, its day/time is the pattern
  final String title;
  final String body;
  final bool asAlarm;
  final AlertRepeat repeat;
  const PlannedAlert(
      {required this.key,
      required this.when,
      required this.title,
      required this.body,
      this.asAlarm = false,
      this.repeat = AlertRepeat.none});
}

/// Which kinds of alerts this phone wants (Settings > Alerts). Stored on the
/// device, so each family member chooses for themselves.
class AlertPrefs {
  static bool bills = true; // bills, EMIs and insurance premiums
  static bool budgets = true; // budget and allowance alerts
  static bool dates = true; // birthdays and anniversaries

  static Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      bills = p.getBool('alerts.bills') ?? true;
      budgets = p.getBool('alerts.budgets') ?? true;
      dates = p.getBool('alerts.dates') ?? true;
    } catch (_) {}
  }

  static Future<void> set({bool? bills, bool? budgets, bool? dates}) async {
    if (bills != null) AlertPrefs.bills = bills;
    if (budgets != null) AlertPrefs.budgets = budgets;
    if (dates != null) AlertPrefs.dates = dates;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool('alerts.bills', AlertPrefs.bills);
      await p.setBool('alerts.budgets', AlertPrefs.budgets);
      await p.setBool('alerts.dates', AlertPrefs.dates);
    } catch (_) {}
  }
}
