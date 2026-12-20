import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'reminders.dart';

/// Schedules reminders on THIS phone. Nothing is sent through any server.
/// Everything is re-planned from scratch whenever data, consent or settings change, so edits and
/// revocations cancel obsolete reminders. Times follow the phone's time zone (daylight saving aware).
class NotificationService {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  static tz.Location get location => tz.local;

  static Future<void> init() async {
    tzdata.initializeTimeZones();
    try {
      tz.setLocalLocation(tz.getLocation(await FlutterTimezone.getLocalTimezone()));
    } catch (_) {}
    await _plugin.initialize(const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(),
    ));
    await _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
    _ready = true;
  }

  static Future<void> replaceAll(List<PlannedReminder> items) async {
    if (!_ready) return;
    await _plugin.cancelAll();
    var id = 1;
    for (final r in items.take(60)) {
      await _plugin.zonedSchedule(
        id++,
        'Period Care',
        r.body,
        r.at,
        const NotificationDetails(
          android: AndroidNotificationDetails('care', 'Care reminders', channelDescription: 'Cycle and care reminders'),
          iOS: DarwinNotificationDetails(),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
      );
    }
  }

  static Future<void> cancelAll() async {
    if (_ready) await _plugin.cancelAll();
  }
}
