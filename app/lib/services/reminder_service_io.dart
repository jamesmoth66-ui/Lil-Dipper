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
    iOS: DarwinNotificationDetails(),
    macOS: DarwinNotificationDetails(),
    windows: WindowsNotificationDetails(),
  );

  Future<void> _ensureInit() => _init ??= () async {
        tzdata.initializeTimeZones();
        try {
          final info = await FlutterTimezone.getLocalTimezone();
          tz.setLocalLocation(tz.getLocation(info.identifier));
        } catch (_) {
          tz.setLocalLocation(tz.UTC);
        }
        // Every platform needs its own settings, or initialize() fails and no
        // reminder is ever scheduled there (audit F5). Permission prompts are
        // deferred to requestPermission().
        const darwin = DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        );
        await _plugin.initialize(
          settings: const InitializationSettings(
            android: AndroidInitializationSettings('ic_launcher_foreground'),
            iOS: darwin,
            macOS: darwin,
            windows: WindowsInitializationSettings(
              appName: 'Lil Dipper',
              appUserModelId: 'App.LilDipper.LilDipper',
              guid: '6c1f3e0a-7d2b-4c4e-9a51-3b8f2d6e9c47',
            ),
          ),
        );
      }();

  /// Asks for permission to notify (Android 13+, iOS, macOS). True if
  /// granted, or if the platform needs no permission (Windows).
  Future<bool> requestPermission() async {
    await _ensureInit();
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (android != null) return await android.requestNotificationsPermission() ?? false;
    final ios = _plugin.resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin>();
    if (ios != null) {
      return await ios.requestPermissions(alert: true, sound: true) ?? false;
    }
    final mac = _plugin.resolvePlatformSpecificImplementation<
        MacOSFlutterLocalNotificationsPlugin>();
    if (mac != null) return await mac.requestPermissions(alert: true, sound: true) ?? false;
    return true;
  }

  /// Replaces all scheduled reminders with [plans]. Errors are logged, not
  /// thrown, so a notification problem never breaks the app.
  Future<void> apply(List<PlannedReminder> plans) async {
    if (listEquals(plans, _applied)) return;
    try {
      await _ensureInit();
      await _plugin.cancelAll();
      for (final p in expandSkips(plans, DateTime.now())) {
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
