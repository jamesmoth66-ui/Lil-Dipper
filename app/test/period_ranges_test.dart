import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/core/local_date.dart';
import 'package:lil_dipper/domain/period_ranges.dart';

LocalDate d(int day) => LocalDate(2026, 3, day);
PeriodRange r(int s, int e, [String? id]) => PeriodRange(id: id, start: d(s), end: d(e));

void main() {
  group('LocalDate', () {
    test('round-trips and does arithmetic', () {
      final x = LocalDate(2026, 2, 28);
      expect(x.toString(), '2026-02-28');
      expect(x.addDays(1).toString(), '2026-03-01');
      expect(LocalDate.parse('2026-03-01').daysSince(x), 1);
      expect(LocalDate(2028, 2, 1).daysInMonth, 29);
      expect(LocalDate(2026, 12, 15).addMonths(1), LocalDate(2027, 1, 1));
      expect(LocalDate(2026, 3, 9).weekday, DateTime.monday);
    });
  });

  group('PeriodRanges.mark', () {
    test('creates a one-day range', () {
      expect(PeriodRanges.mark([], d(5)), [r(5, 5)]);
    });
    test('extends forward and backward', () {
      expect(PeriodRanges.mark([r(5, 7, 'a')], d(8)), [r(5, 8, 'a')]);
      expect(PeriodRanges.mark([r(5, 7, 'a')], d(4)), [r(4, 7, 'a')]);
    });
    test('bridges two ranges keeping the first id', () {
      expect(PeriodRanges.mark([r(1, 3, 'a'), r(5, 6, 'b')], d(4)), [r(1, 6, 'a')]);
    });
    test('is a no-op inside a range', () {
      expect(PeriodRanges.mark([r(1, 3, 'a')], d(2)), [r(1, 3, 'a')]);
    });
  });

  group('PeriodRanges.unmark', () {
    test('removes, shrinks and splits', () {
      expect(PeriodRanges.unmark([r(5, 5, 'a')], d(5)), isEmpty);
      expect(PeriodRanges.unmark([r(5, 8, 'a')], d(5)), [r(6, 8, 'a')]);
      expect(PeriodRanges.unmark([r(5, 8, 'a')], d(8)), [r(5, 7, 'a')]);
      expect(PeriodRanges.unmark([r(5, 8, 'a')], d(6)), [r(5, 5, 'a'), r(7, 8)]);
    });
  });

  group('cycle maths', () {
    final ranges = [r(1, 5, 'a'), r(29, 31, 'b')];
    test('cycle day counts from latest start', () {
      expect(PeriodRanges.cycleDay(ranges, d(1)), 1);
      expect(PeriodRanges.cycleDay(ranges, d(28)), 28);
      expect(PeriodRanges.cycleDay(ranges, d(30)), 2);
      expect(PeriodRanges.cycleDay([], d(30)), isNull);
    });
    test('cycle lengths', () {
      expect(PeriodRanges.cycleLengths(ranges), [28]);
    });
  });
}
