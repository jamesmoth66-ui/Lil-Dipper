import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/core/local_date.dart';
import 'package:lil_dipper/domain/categories.dart';
import 'package:lil_dipper/domain/insights.dart';
import 'package:lil_dipper/domain/period_ranges.dart';
import 'package:lil_dipper/domain/predictions.dart';
import 'package:lil_dipper/domain/report.dart';

void main() {
  final today = LocalDate(2026, 12, 11);
  PeriodRange p(int daysAgo, int len) =>
      PeriodRange(start: today.addDays(-daysAgo), end: today.addDays(-daysAgo + len - 1));
  String fmt(LocalDate d) => d.toString();

  test('summary covers averages, long cycles, estimate, cycles and patterns', () {
    final periods = [p(186, 5), p(96, 5), p(68, 4), p(40, 5), p(12, 5)];
    final prediction = Predictions.compute(
      PredictionInputs(periods: periods, statedCycleLength: 28, statedPeriodLength: 5),
      today,
    );
    final pattern = LogPattern(
      category: Category.symptom,
      key: 'cramps',
      byCycleDay: List.filled(40, 0),
      cycles: 4,
      cyclesWith: 3,
      peakFrom: 1,
      peakTo: 2,
    );
    final r = cycleReport(periods: periods, today: today, prediction: prediction, patterns: [pattern], date: fmt);
    expect(r, contains('Average cycle: 28 days (3 cycles, range 28 days)'));
    expect(r, contains('Cycles over 60 days (not in the average): 1'));
    expect(r, contains('Average period: 5 days (range 4–5 days)'));
    expect(r, contains('Current cycle: day 13, started ${today.addDays(-12)}'));
    expect(r, contains('Next period estimated: '));
    expect(r, contains('${today.addDays(-186)}: period 5 days, 90-day cycle'));
    expect(r, contains('${today.addDays(-12)}: period 5 days, in progress, day 13'));
    expect(r, contains('Cramps: mostly cycle days 1–2, in 3 of 4 cycles'));
    expect(r, contains('not a diagnosis'));
    // No odds or "safe" wording.
    expect(r.toLowerCase(), isNot(contains('%')));
    expect(r.toLowerCase(), isNot(contains('safe')));
  });

  test('a period still going is left out of the average period', () {
    // Day 2 of a period: logged today, so it may not have ended.
    final r = cycleReport(periods: [p(30, 5), p(1, 2)], today: today, prediction: null, patterns: const [], date: fmt);
    expect(r, contains('Average period: 5 days (range 5 days)'));
    final first = cycleReport(periods: [p(0, 1)], today: today, prediction: null, patterns: const [], date: fmt);
    expect(first, contains('Average period: shows once the first period ends'));
  });

  test('empty history', () {
    final r = cycleReport(periods: const [], today: today, prediction: null, patterns: const [], date: fmt);
    expect(r, contains('No periods logged yet.'));
  });

  test('singular days and all-long cycles', () {
    final r = cycleReport(
      periods: [p(100, 1), p(10, 1)],
      today: today,
      prediction: null,
      patterns: const [],
      date: fmt,
    );
    expect(r, contains('Average period: 1 day (range 1 day)'));
    expect(r, contains('every logged cycle is over 60 days'));
    expect(r, isNot(contains('1 days')));
  });
}
