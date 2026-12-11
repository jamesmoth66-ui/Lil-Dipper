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
}
