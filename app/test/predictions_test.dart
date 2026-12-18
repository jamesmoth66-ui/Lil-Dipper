import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/core/local_date.dart';
import 'package:lil_dipper/domain/period_ranges.dart';
import 'package:lil_dipper/domain/predictions.dart';

final base = LocalDate(2026, 1, 1);

/// Periods of [len] days starting at the given day offsets from [base].
List<PeriodRange> periodsAt(List<int> starts, {int len = 5}) => [
      for (final s in starts)
        PeriodRange(id: '$s', start: base.addDays(s), end: base.addDays(s + len - 1)),
    ];

void main() {
  test('no periods gives no prediction', () {
    expect(Predictions.compute(const PredictionInputs(periods: []), base), isNull);
  });

  test('one period falls back to stated lengths', () {
    final p = Predictions.compute(
      PredictionInputs(periods: periodsAt([0], len: 4), statedCycleLength: 30, statedPeriodLength: 6),
      base.addDays(10),
    )!;
    expect(p.cycleLength, 30);
    expect(p.basedOnCycles, 0);
    expect(p.next.start, base.addDays(30));
    expect(p.periodLength, 4, reason: 'completed period length beats stated');
    expect(p.currentWindow.ovulation, base.addDays(16));
    expect(p.currentWindow.start, base.addDays(11));
    expect(p.currentWindow.end, base.addDays(17));
  });

  test('regular 28-day cycles', () {
    final p = Predictions.compute(
      PredictionInputs(periods: periodsAt([0, 28, 56, 84])),
      base.addDays(90),
    )!;
    expect(p.cycleLength, 28);
    expect(p.spread, Predictions.minSpread);
    expect(p.irregular, isFalse);
    expect(p.lateDays, 0);
    expect(p.next.start, base.addDays(112));
    expect(p.periods[1].start, base.addDays(140));
    expect(p.on(base.addDays(112)), DayPrediction.period);
    expect(p.on(base.addDays(98)), DayPrediction.ovulation);
    expect(p.on(base.addDays(95)), DayPrediction.fertile);
    expect(p.on(base.addDays(105)), DayPrediction.none);
  });

  test('weights recent cycles more', () {
    // Cycles 26, 26, 32: weighted (26+52+96)/6 = 29.
    final p = Predictions.compute(
      PredictionInputs(periods: periodsAt([0, 26, 52, 84])),
      base.addDays(90),
    )!;
    expect(p.cycleLength, 29);
  });

  test('outlier cycles are ignored', () {
    // 28, 120 (missed logging), 28.
    final p = Predictions.compute(
      PredictionInputs(periods: periodsAt([0, 28, 148, 176])),
      base.addDays(180),
    )!;
    expect(p.cycleLength, 28);
    expect(p.basedOnCycles, 2);
  });

  test('irregular cycles widen the spread', () {
    // 22, 35, 25, 38: range 16.
    final p = Predictions.compute(
      PredictionInputs(periods: periodsAt([0, 22, 57, 82, 120])),
      base.addDays(125),
    )!;
    expect(p.irregular, isTrue);
    expect(p.spread, greaterThanOrEqualTo(8));
  });

  test('late period moves the next start to today', () {
    final today = base.addDays(31);
    final p = Predictions.compute(
      PredictionInputs(periods: periodsAt([0]), statedCycleLength: 28),
      today,
    )!;
    expect(p.lateDays, 3);
    expect(p.next.start, today);
  });

  test('positive LH test confirms ovulation this cycle', () {
    final p = Predictions.compute(
      PredictionInputs(periods: periodsAt([0]), positiveLhDays: [base.addDays(12)]),
      base.addDays(15),
    )!;
    expect(p.currentWindow.confirmed, isTrue);
    expect(p.currentWindow.ovulation, base.addDays(13));
  });

  test('LH history refines luteal length', () {
    // Two cycles of 28 with ovulation on day 16 -> luteal 12.
    final p = Predictions.compute(
      PredictionInputs(
        periods: periodsAt([0, 28, 56]),
        positiveLhDays: [base.addDays(15), base.addDays(43)],
      ),
      base.addDays(60),
    )!;
    expect(p.lutealLength, 12);
    expect(p.currentWindow.ovulation, base.addDays(84 - 12));
  });

  test('without fertile windows keeps the period predictions only', () {
    final today = LocalDate(2026, 3, 10);
    final p = Predictions.compute(
      PredictionInputs(periods: [
        PeriodRange(start: LocalDate(2026, 1, 1), end: LocalDate(2026, 1, 5)),
        PeriodRange(start: LocalDate(2026, 1, 29), end: LocalDate(2026, 2, 2)),
        PeriodRange(start: LocalDate(2026, 2, 26), end: LocalDate(2026, 3, 2)),
      ]),
      today,
    )!;
    final pill = p.withoutFertileWindows();
    expect(pill.windows, isEmpty);
    expect(pill.periods, p.periods);
    expect((pill.cycleLength, pill.spread, pill.lateDays), (p.cycleLength, p.spread, p.lateDays));
    for (var d = 0; d < 120; d++) {
      expect(pill.on(today.addDays(d)), isNot(anyOf(DayPrediction.fertile, DayPrediction.ovulation)));
    }
    expect(pill.on(p.next.start), DayPrediction.period);
  });
}
