import 'dart:math' as math;

import '../core/local_date.dart';
import 'period_ranges.dart';

/// Everything the engine needs. Built from logged data and settings.
class PredictionInputs {
  const PredictionInputs({
    required this.periods,
    this.statedCycleLength = 28,
    this.statedPeriodLength = 5,
    this.positiveLhDays = const [],
  });

  final List<PeriodRange> periods;
  final int statedCycleLength;
  final int statedPeriodLength;

  /// Days with a positive ovulation (LH) test.
  final List<LocalDate> positiveLhDays;
}

class PredictedPeriod {
  const PredictedPeriod({required this.start, required this.lengthDays, required this.spread});
  final LocalDate start;
  final int lengthDays;

  /// ± days of uncertainty around [start].
  final int spread;

  LocalDate get end => start.addDays(lengthDays - 1);
  bool contains(LocalDate d) => !d.isBefore(start) && !d.isAfter(end);
}

class FertileWindow {
  const FertileWindow({required this.ovulation, required this.confirmed});
  final LocalDate ovulation;

  /// True when a positive LH test placed the ovulation day.
  final bool confirmed;

  LocalDate get start => ovulation.addDays(-5);
  LocalDate get end => ovulation.addDays(1);
  bool contains(LocalDate d) => !d.isBefore(start) && !d.isAfter(end);
}

enum DayPrediction { none, period, fertile, ovulation }

class Prediction {
  const Prediction({
    required this.cycleLength,
    required this.periodLength,
    required this.lutealLength,
    required this.spread,
    required this.irregular,
    required this.basedOnCycles,
    required this.lateDays,
    required this.periods,
    required this.windows,
  });

  final int cycleLength;
  final int periodLength;
  final int lutealLength;
  final int spread;

  /// Recent cycle lengths vary by more than [Predictions.irregularRange] days.
  final bool irregular;

  /// Completed cycles used for the average (0 = stated length used).
  final int basedOnCycles;

  /// Days past the expected start with no new period logged (0 if not late).
  final int lateDays;

  /// Upcoming periods, earliest first.
  final List<PredictedPeriod> periods;

  /// Fertile windows: the current cycle's first, then one per upcoming cycle.
  final List<FertileWindow> windows;

  PredictedPeriod get next => periods.first;
  FertileWindow get currentWindow => windows.first;

  /// Hormonal contraception such as the pill usually stops ovulation, so
  /// fertile-window and ovulation estimates would mislead. Bleeding
  /// predictions stay.
  Prediction withoutFertileWindows() => Prediction(
        cycleLength: cycleLength,
        periodLength: periodLength,
        lutealLength: lutealLength,
        spread: spread,
        irregular: irregular,
        basedOnCycles: basedOnCycles,
        lateDays: lateDays,
        periods: periods,
        windows: const [],
      );

  DayPrediction on(LocalDate d) {
    if (periods.any((p) => p.contains(d))) return DayPrediction.period;
    for (final w in windows) {
      if (w.ovulation == d) return DayPrediction.ovulation;
      if (w.contains(d)) return DayPrediction.fertile;
    }
    return DayPrediction.none;
  }
}

/// Deterministic, on-device cycle predictions. See docs/architecture §5.
abstract final class Predictions {
  static const maxCycles = 6;
  static const minCycle = 15;
  static const maxCycle = 90;
  static const defaultLuteal = 14;
  static const minSpread = 2;
  static const irregularRange = 8;

  static Prediction? compute(PredictionInputs input, LocalDate today, {int count = 6}) {
    final ranges = PeriodRanges.sorted(input.periods.where((p) => !p.start.isAfter(today)));
    if (ranges.isEmpty) return null;

    final cycles = PeriodRanges.cycleLengths(ranges)
        .where((c) => c >= minCycle && c <= maxCycle)
        .toList();
    final recent = cycles.length > maxCycles ? cycles.sublist(cycles.length - maxCycles) : cycles;

    int cycleLength;
    int spread;
    var irregular = false;
    if (recent.length >= 2) {
      cycleLength = _weightedAverage(recent).round();
      spread = math.max(minSpread, _stdDev(recent).round());
      final range = recent.reduce(math.max) - recent.reduce(math.min);
      if (range > irregularRange) {
        irregular = true;
        spread = math.max(spread, (range / 2).ceil());
      }
    } else {
      cycleLength = input.statedCycleLength.clamp(minCycle, maxCycle);
      spread = minSpread + 1;
    }

    final last = ranges.last;
    final completed = ranges.where((p) => p.end.isBefore(today) || p != last).toList();
    final periodLengths = completed.map((p) => p.lengthDays).toList();
    final recentLengths = periodLengths.length > maxCycles
        ? periodLengths.sublist(periodLengths.length - maxCycles)
        : periodLengths;
    final periodLength = recentLengths.isEmpty
        ? input.statedPeriodLength.clamp(1, 14)
        : (recentLengths.reduce((a, b) => a + b) / recentLengths.length).round();

    final luteal = _lutealLength(ranges, input.positiveLhDays);

    final expected = last.start.addDays(cycleLength);
    final lateDays = today.isAfter(expected) ? today.daysSince(expected) : 0;
    // When late, assume the period could start any day from today.
    final firstStart = lateDays > 0 ? today : expected;

    final periods = [
      for (var k = 0; k < count; k++)
        PredictedPeriod(
          start: firstStart.addDays(k * cycleLength),
          lengthDays: periodLength,
          spread: spread,
        ),
    ];

    // Current cycle: a positive LH test since the last period wins.
    final lhThisCycle = input.positiveLhDays
        .where((d) => !d.isBefore(last.start) && !d.isAfter(today))
        .toList()
      ..sort();
    final windows = [
      lhThisCycle.isNotEmpty
          ? FertileWindow(ovulation: lhThisCycle.first.addDays(1), confirmed: true)
          : FertileWindow(ovulation: expected.addDays(-luteal), confirmed: false),
      for (final p in periods.skip(1))
        FertileWindow(ovulation: p.start.addDays(-luteal), confirmed: false),
    ];

    return Prediction(
      cycleLength: cycleLength,
      periodLength: periodLength,
      lutealLength: luteal,
      spread: spread,
      irregular: irregular,
      basedOnCycles: recent.length >= 2 ? recent.length : 0,
      lateDays: lateDays,
      periods: periods,
      windows: windows,
    );
  }

  /// Personal luteal length from completed cycles with a positive LH test
  /// (ovulation = day after the first positive). Defaults to 14.
  static int _lutealLength(List<PeriodRange> ranges, List<LocalDate> lh) {
    final values = <int>[];
    for (var i = 0; i + 1 < ranges.length; i++) {
      final from = ranges[i].start;
      final to = ranges[i + 1].start;
      final inCycle = lh.where((d) => !d.isBefore(from) && d.isBefore(to)).toList()..sort();
      if (inCycle.isEmpty) continue;
      final value = to.daysSince(inCycle.first.addDays(1));
      if (value >= 9 && value <= 18) values.add(value);
    }
    if (values.isEmpty) return defaultLuteal;
    return (values.reduce((a, b) => a + b) / values.length).round();
  }

  /// Weights 1..n, the most recent (last) cycle highest.
  static double _weightedAverage(List<int> xs) {
    var sum = 0.0;
    var weights = 0;
    for (var i = 0; i < xs.length; i++) {
      sum += xs[i] * (i + 1);
      weights += i + 1;
    }
    return sum / weights;
  }

  static double _stdDev(List<int> xs) {
    final mean = xs.reduce((a, b) => a + b) / xs.length;
    final variance = xs.map((x) => (x - mean) * (x - mean)).reduce((a, b) => a + b) / xs.length;
    return math.sqrt(variance);
  }
}
