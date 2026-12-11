import '../core/local_date.dart';
import '../data/repositories.dart';
import 'predictions.dart';

/// One notification to schedule. [daily] repeats at the same time each day.
class PlannedReminder {
  const PlannedReminder({
    required this.id,
    required this.title,
    required this.body,
    required this.at,
    this.daily = false,
  });

  final int id;
  final String title;
  final String body;

  /// Local wall-clock time of the (first) notification.
  final DateTime at;
  final bool daily;

  @override
  bool operator ==(Object other) =>
      other is PlannedReminder &&
      other.id == id &&
      other.title == title &&
      other.body == body &&
      other.at == at &&
      other.daily == daily;

  @override
  int get hashCode => Object.hash(id, title, body, at, daily);

  @override
  String toString() => 'PlannedReminder($id, $at, daily: $daily, $body)';
}

/// Notification ids: fixed for daily reminders, a range for period reminders.
abstract final class ReminderIds {
  static const pill = 1;
  static const log = 2;
  static const periodBase = 100;
}

/// Pure: what to schedule given settings, predictions and the current time.
/// Text is deliberately discreet, as notifications show on the lock screen.
List<PlannedReminder> planReminders(
  AppSettings s,
  Prediction? prediction,
  DateTime now, {
  int periodCount = 3,
}) {
  DateTime nextDaily(ReminderTime t) {
    var at = DateTime(now.year, now.month, now.day, t.hour, t.minute);
    if (!at.isAfter(now)) at = at.add(const Duration(days: 1));
    return at;
  }

  final plans = <PlannedReminder>[
    if (s.remindPill)
      PlannedReminder(
        id: ReminderIds.pill,
        title: 'Lil Dipper',
        body: 'Time for your pill',
        at: nextDaily(s.remindPillTime),
        daily: true,
      ),
    if (s.remindLog)
      PlannedReminder(
        id: ReminderIds.log,
        title: 'Lil Dipper',
        body: 'How are you today? Tap to log.',
        at: nextDaily(s.remindLogTime),
        daily: true,
      ),
  ];

  if (s.remindPeriod && prediction != null && prediction.lateDays == 0) {
    final before = s.remindPeriodDaysBefore;
    final t = s.remindPeriodTime;
    final today = LocalDate.fromDateTime(now);
    var k = 0;
    for (final p in prediction.periods.take(periodCount)) {
      final day = p.start.addDays(-before);
      final at = DateTime(day.year, day.month, day.day, t.hour, t.minute);
      if (at.isAfter(now) && !day.isBefore(today)) {
        plans.add(PlannedReminder(
          id: ReminderIds.periodBase + k,
          title: 'Lil Dipper',
          body: before == 0
              ? 'Your period may start today'
              : 'Your period may start in ${before == 1 ? '1 day' : '$before days'}',
          at: at,
        ));
      }
      k++;
    }
  }
  return plans;
}
