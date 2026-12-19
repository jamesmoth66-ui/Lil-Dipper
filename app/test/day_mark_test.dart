import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/core/local_date.dart';
import 'package:lil_dipper/data/repositories.dart';
import 'package:lil_dipper/domain/period_ranges.dart';
import 'package:lil_dipper/ui/design/day_mark.dart';

void main() {
  final today = LocalDate(2026, 12, 19);
  PeriodRange range(int fromDaysAgo, int toDaysAgo) =>
      PeriodRange(start: today.addDays(-fromDaysAgo), end: today.addDays(-toDaysAgo));

  group('rest of the current period', () {
    test('started yesterday, usual 5 days: today to day 5 are expected', () {
      final periods = [range(1, 1)];
      bool rest(int offset) => restOfCurrentPeriod(today.addDays(offset), periods, 5, today);
      expect([for (var o = -2; o <= 5; o++) rest(o)], [false, false, true, true, true, true, false, false]);
    });

    test('logged through today: only the days after it', () {
      final periods = [range(1, 0)];
      expect(restOfCurrentPeriod(today, periods, 5, today), isFalse);
      expect(restOfCurrentPeriod(today.addDays(1), periods, 5, today), isTrue);
      expect(restOfCurrentPeriod(today.addDays(3), periods, 5, today), isTrue);
      expect(restOfCurrentPeriod(today.addDays(4), periods, 5, today), isFalse);
    });

    test('nothing once the period was last logged two days ago', () {
      expect(restOfCurrentPeriod(today, [range(3, 2)], 5, today), isFalse);
    });

    test('nothing when the period is already as long as usual', () {
      expect(restOfCurrentPeriod(today.addDays(1), [range(4, 0)], 5, today), isFalse);
    });

    test('only the latest period counts', () {
      final periods = [range(1, 1), range(40, 36)];
      expect(restOfCurrentPeriod(today, periods, 5, today), isTrue);
    });
  });

  test('the late card stays dismissed for the day it was dismissed', () {
    expect(AppSettings({'late_dismissed_on': '${today.epochDay}'}).lateDismissedOn, today);
    expect(const AppSettings({}).lateDismissedOn, isNull);
    expect(const AppSettings({'late_dismissed_on': 'x'}).lateDismissedOn, isNull);
  });
}
