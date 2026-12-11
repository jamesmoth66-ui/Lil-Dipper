import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../domain/reminder_plan.dart';

/// Schedules [PlannedReminder]s as local notifications. Nothing leaves the
/// device; inexact alarms avoid the exact-alarm permission.
class ReminderService {
  final _plugin = FlutterLocalNotificationsPlugin();
  Future<void>? _init;
  List<PlannedReminder>? _applied;

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'reminders',
      'Reminders',
      channelDescription: 'Period, pill and logging reminders',
      importance: Importance.defaultImportance,
      visibility: NotificationVisibility.private,
    ),
  );

  Future<void> _ensureInit() => _init ??= () async {
        tzdata.initializeTimeZones();
        try {
          final info = await FlutterTimezone.getLocalTimezone();
          tz.setLocalLocation(tz.getLocation(info.identifier));
        } catch (_) {
          tz.setLocalLocation(tz.UTC);
        }
        await _plugin.initialize(
          settings: const InitializationSettings(
            android: AndroidInitializationSettings('ic_launcher_foreground'),
          ),
        );
      }();

  /// Asks for the Android 13+ notification permission. True if granted.
  Future<bool> requestPermission() async {
    await _ensureInit();
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    return await android?.requestNotificationsPermission() ?? false;
  }

  /// Replaces all scheduled reminders with [plans]. Errors are logged, not
  /// thrown, so a notification problem never breaks the app.
  Future<void> apply(List<PlannedReminder> plans) async {
    if (listEquals(plans, _applied)) return;
    try {
      await _ensureInit();
      await _plugin.cancelAll();
      for (final p in plans) {
        await _plugin.zonedSchedule(
          id: p.id,
          title: p.title,
          body: p.body,
          scheduledDate: tz.TZDateTime(
            tz.local, p.at.year, p.at.month, p.at.day, p.at.hour, p.at.minute),
          notificationDetails: _details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          matchDateTimeComponents: p.daily ? DateTimeComponents.time : null,
        );
      }
      _applied = List.of(plans);
    } catch (e) {
      debugPrint('Reminder scheduling failed: $e');
    }
  }
}
