import '../data/repositories.dart';

/// Times of day (local, `HH:MM`) at which the push server should wake this
/// device. Derived from reminder settings only, never from predictions, so
/// the server learns nothing when a period starts, is late or is predicted.
/// iOS shows every push, so period reminders ride on the daily slots; with no
/// daily reminder switched on, the period reminder's own time is used (on
/// other days that push shows the logging nudge).
List<String> pushSlots(AppSettings s) {
  String hm(ReminderTime t) => '${pad2(t.hour)}:${pad2(t.minute)}';
  final daily = {
    if (s.remindPill) hm(s.remindPillTime),
    if (s.remindLog) hm(s.remindLogTime),
  };
  final slots = daily.isNotEmpty ? daily : {if (s.remindPeriod) hm(s.remindPeriodTime)};
  return slots.toList()..sort();
}

String pad2(int n) => n.toString().padLeft(2, '0');
