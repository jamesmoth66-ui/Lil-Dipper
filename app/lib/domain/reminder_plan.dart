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
    this.skip = const [],
  });

  final int id;
  final String title;
  final String body;

  /// Local wall-clock time of the (first) notification.
  final DateTime at;
  final bool daily;

  /// Days a [daily] reminder stays quiet (pill taken, pill-free days),
  /// sorted. Only days within [pillHorizonDays] of planning are listed.
  final List<LocalDate> skip;

  @override
  bool operator ==(Object other) =>
      other is PlannedReminder &&
      other.id == id &&
      other.title == title &&
      other.body == body &&
      other.at == at &&
      other.daily == daily &&
      _sameDays(other.skip, skip);

  @override
  int get hashCode => Object.hash(id, title, body, at, daily, Object.hashAll(skip));

  @override
  String toString() => 'PlannedReminder($id, $at, daily: $daily, skip: $skip, $body)';

  static bool _sameDays(List<LocalDate> a, List<LocalDate> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Notification ids: fixed for daily reminders, a range for period reminders.
abstract final class ReminderIds {
  static const pill = 1;
  static const log = 2;
  static const periodBase = 100;
  static const pillBase = 200;
}

/// How far ahead pill-free days are listed, and how many days of one-off
/// pill reminders a device schedules when a daily reminder has to skip days.
const pillHorizonDays = 56;

/// Pure: what to schedule given settings, predictions and the current time.
/// Text is deliberately discreet, as notifications show on the lock screen.
List<PlannedReminder> planReminders(
  AppSettings s,
  Prediction? prediction,
  DateTime now, {
  int periodCount = 3,
  Set<int> pillTaken = const {},
}) {
  final today = LocalDate.fromDateTime(now);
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
        skip: {
          if (pillTaken.contains(today.epochDay)) today,
          ...?s.pillPack?.freeDays(today, pillHorizonDays + 1),
        }.toList()
          ..sort(),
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

/// For devices that schedule notifications themselves: a daily reminder
/// with days to [PlannedReminder.skip] can't repeat, so it becomes one-off
/// reminders for the next [horizon] days. The last one asks to open the
/// app, which plans the next stretch; opening it any time before does too.
List<PlannedReminder> expandSkips(List<PlannedReminder> plans, DateTime now,
    {int horizon = pillHorizonDays}) {
  final out = <PlannedReminder>[];
  for (final p in plans) {
    if (!p.daily || p.skip.isEmpty) {
      out.add(p);
      continue;
    }
    final first = LocalDate.fromDateTime(p.at);
    final skip = p.skip.toSet();
    final days = <(int, DateTime)>[];
    for (var k = 0; k < horizon; k++) {
      final day = first.addDays(k);
      if (skip.contains(day)) continue;
      final at = DateTime(day.year, day.month, day.day, p.at.hour, p.at.minute);
      if (at.isAfter(now)) days.add((k, at));
    }
    for (final (i, (k, at)) in days.indexed) {
      out.add(PlannedReminder(
        id: ReminderIds.pillBase + k,
        title: p.title,
        body: i == days.length - 1 ? '${p.body}. Open Lil Dipper to keep these reminders coming.' : p.body,
        at: at,
      ));
    }
  }
  return out;
}
