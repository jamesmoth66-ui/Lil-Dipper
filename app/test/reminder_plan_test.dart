import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/core/local_date.dart';
import 'package:lil_dipper/data/repositories.dart';
import 'package:lil_dipper/domain/period_ranges.dart';
import 'package:lil_dipper/domain/predictions.dart';
import 'package:lil_dipper/domain/reminder_plan.dart';

void main() {
  final now = DateTime(2026, 3, 1, 21, 30);
  final today = LocalDate.fromDateTime(now);

  Prediction prediction() => Predictions.compute(
        PredictionInputs(
          periods: [PeriodRange(id: 'a', start: today.addDays(-20), end: today.addDays(-16))],
        ),
        today,
      )!;

  test('nothing enabled plans nothing', () {
    expect(planReminders(const AppSettings({}), prediction(), now), isEmpty);
  });

  test('daily reminders roll to tomorrow once the time has passed', () {
    final plans = planReminders(
      const AppSettings({
        'remind_pill': 'true',
        'remind_pill_time': '21:00',
        'remind_log': 'true',
        'remind_log_time': '22:15',
      }),
      null,
      now,
    );
    expect(plans.map((p) => (p.id, p.at, p.daily)), [
      (ReminderIds.pill, DateTime(2026, 3, 2, 21, 0), true),
      (ReminderIds.log, DateTime(2026, 3, 1, 22, 15), true),
    ]);
  });

  test('period reminders fire N days before each predicted start', () {
    final p = prediction();
    final plans = planReminders(
      const AppSettings({'remind_period': 'true', 'remind_period_days': '2', 'remind_period_time': '09:00'}),
      p,
      now,
    );
    expect(plans, hasLength(3));
    final first = p.periods.first.start.addDays(-2);
    expect(plans.first.at, DateTime(first.year, first.month, first.day, 9));
    expect(plans.first.body, 'Your period may start in 2 days');
    expect(plans.map((x) => x.id), [100, 101, 102]);
  });

  test('no period reminder while late', () {
    final late = Predictions.compute(
      PredictionInputs(periods: [PeriodRange(id: 'a', start: today.addDays(-40), end: today.addDays(-36))]),
      today,
    )!;
    expect(late.lateDays, greaterThan(0));
    expect(planReminders(const AppSettings({'remind_period': 'true'}), late, now), isEmpty);
  });

  test('times parse defensively', () {
    expect(ReminderTime.tryParse('07:05'), const ReminderTime(7, 5));
    expect(ReminderTime.tryParse('25:00'), isNull);
    expect(ReminderTime.tryParse('nope'), isNull);
    expect(const ReminderTime(7, 5).toString(), '07:05');
  });

  group("clock changes (this machine's time zone)", () {
    // The first day in 2026–2027 when the clocks jump forward, and the hour
    // that never happens that night. Null in a zone without clock changes.
    (LocalDate, int)? gap() {
      for (var d = LocalDate(2026, 1, 1); d.isBefore(LocalDate(2028, 1, 1)); d = d.addDays(1)) {
        for (var h = 0; h < 23; h++) {
          if (DateTime(d.year, d.month, d.day, h, 30).hour != h) return (d, h);
        }
      }
      return null;
    }

    test('a time that exists is kept', () {
      expect(localAt(LocalDate(2026, 6, 10), 21, 5), DateTime(2026, 6, 10, 21, 5));
    });

    test('a skipped time becomes the moment the clocks jump', () {
      final g = gap();
      if (g == null) return markTestSkipped('no clock change in this time zone');
      final (day, h) = g;
      final at = localAt(day, h, 30);
      expect(LocalDate.fromDateTime(at), day);
      expect(at.minute, 0, reason: 'the first minute after the jump');
      expect(at.subtract(const Duration(minutes: 1)).hour, lessThan(h));
    });

    test('daily reminders keep their time of day across the change', () {
      final g = gap();
      if (g == null) return markTestSkipped('no clock change in this time zone');
      final (day, h) = g;
      // Evening before: tomorrow's 21:00 is 21:00, not 24 h on (22:00).
      final eve = DateTime(day.year, day.month, day.day - 1, 21, 30);
      final plans = planReminders(
          const AppSettings({'remind_log': 'true', 'remind_log_time': '21:00'}), null, eve);
      expect(plans.single.at, DateTime(day.year, day.month, day.day, 21, 0));
      // A time the change night skips: the repeating one starts the day after.
      final t = '${h.toString().padLeft(2, '0')}:30';
      final skipped = planReminders(AppSettings({'remind_log': 'true', 'remind_log_time': t}), null, eve);
      expect(skipped.single.at, DateTime(day.year, day.month, day.day + 1, h, 30));
    });

    test('one-off pill reminders on the change night fire when the clocks jump', () {
      final g = gap();
      if (g == null) return markTestSkipped('no clock change in this time zone');
      final (day, h) = g;
      final now = DateTime(day.year, day.month, day.day - 2, 12, 0);
      final t = '${h.toString().padLeft(2, '0')}:30';
      final plans = planReminders(AppSettings({'remind_pill': 'true', 'remind_pill_time': t}), null, now,
          pillTaken: {LocalDate.fromDateTime(now).epochDay});
      final out = expandSkips(plans, now);
      final onGapDay = out.where((p) => LocalDate.fromDateTime(p.at) == day).single;
      expect(onGapDay.at, localAt(day, h, 30));
      expect(onGapDay.at.minute, 0);
      final after = out.where((p) => LocalDate.fromDateTime(p.at) == day.addDays(1)).single;
      expect((after.at.hour, after.at.minute), (h, 30), reason: 'back to the set time');
    });
  });
}
