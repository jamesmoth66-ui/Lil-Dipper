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

/// iOS keeps at most this many scheduled notifications per app and drops
/// the rest, so everything planned at once has to fit.
const maxPendingNotifications = 64;

/// [hour]:[minute] on [day], local time. On the night the clocks go forward
/// that time may not exist (02:30 when 02:00 jumps to 03:00): then it is the
/// moment the clocks jump (03:00), not the time pushed on by the jump (03:30).
DateTime localAt(LocalDate day, int hour, int minute) {
  final at = DateTime(day.year, day.month, day.day, hour, minute);
  if (at.hour == hour && at.minute == minute) return at;
  final wanted = hour * 60 + minute;
  var x = at;
  for (var i = 0; i < 24 * 60; i++) {
    final prev = x.subtract(const Duration(minutes: 1));
    if (prev.day != day.day || prev.hour * 60 + prev.minute < wanted) break;
    x = prev;
  }
  return x;
}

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
  // The first time the clock shows [t] after now. By calendar day, not
  // +24 h, which lands an hour off on the day the clocks change. A day where
  // that time doesn't exist is passed over: a repeating reminder takes its
  // time of day from this, and must keep the one that was set.
  DateTime nextDaily(ReminderTime t) {
    for (var d = today;; d = d.addDays(1)) {
      final at = DateTime(d.year, d.month, d.day, t.hour, t.minute);
      if (at.hour == t.hour && at.minute == t.minute && at.isAfter(now)) return at;
    }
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
      final at = localAt(day, t.hour, t.minute);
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
      final at = localAt(day, p.at.hour, p.at.minute);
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
