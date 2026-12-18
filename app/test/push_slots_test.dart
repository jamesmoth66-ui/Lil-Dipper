import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/data/repositories.dart';
import 'package:lil_dipper/domain/push_slots.dart';

void main() {
  test('daily reminders give the wake-up times, sorted and unique', () {
    expect(
      pushSlots(const AppSettings({
        'remind_pill': 'true', 'remind_pill_time': '21:00',
        'remind_log': 'true', 'remind_log_time': '08:05',
        'remind_period': 'true', 'remind_period_time': '09:00',
      })),
      ['08:05', '21:00'],
    );
  });

  test('period reminders alone use their own time', () {
    expect(
      pushSlots(const AppSettings({'remind_period': 'true', 'remind_period_time': '09:30'})),
      ['09:30'],
    );
  });

  test('no reminders, no wake-ups', () => expect(pushSlots(const AppSettings({})), isEmpty));
}
