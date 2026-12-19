import 'dart:math' as math;

import '../core/local_date.dart';
import 'categories.dart';
import 'period_ranges.dart';

/// One cycle as recorded: from a period start to the day before the next.
class CycleRecord {
  const CycleRecord({
    required this.start,
    required this.periodDays,
    this.lengthDays,
    required this.daysSoFar,
    this.periodOngoing = false,
  });

  final LocalDate start;
  final int periodDays;

  /// Null for the cycle still in progress.
  final int? lengthDays;

  /// For the current cycle: days elapsed including today.
  final int daysSoFar;

  bool get current => lengthDays == null;

  /// The period may still be going: it is the latest one and was logged
  /// today or yesterday. Its length so far is not a finished length.
  final bool periodOngoing;
}

/// Lengths of periods that have ended, oldest first. A period still going
/// would pull the average down (day 1 counts as a 1-day period).
List<int> finishedPeriodLengths(List<CycleRecord> history) => [
  for (final c in history)
    if (!c.periodOngoing) c.periodDays,
];

/// Cycles oldest first; the last one is the current cycle.
List<CycleRecord> cycleHistory(Iterable<PeriodRange> periods, LocalDate today) {
  final p = PeriodRanges.sorted(periods);
  return [
    for (var i = 0; i < p.length; i++)
      CycleRecord(
        start: p[i].start,
        periodDays: p[i].lengthDays,
        lengthDays: i + 1 < p.length ? p[i + 1].start.daysSince(p[i].start) : null,
        daysSoFar: today.daysSince(p[i].start) + 1,
        periodOngoing: i == p.length - 1 && !p[i].end.isBefore(today.addDays(-1)),
      ),
  ];
}

/// Cycles longer than this are shown but left out of averages and
/// regularity: one long gap (a missed log, a pause) would skew them.
const longCycleDays = 60;

enum RegularityLevel { unknown, regular, somewhat, varies }

class Regularity {
  const Regularity(this.level, this.min, this.max);
  final RegularityLevel level;
  final int min;
  final int max;

  int get range => max - min;
}

/// How much the recent completed cycle lengths vary. Needs three cycles; uses
/// the last six. Thresholds describe spread only, not health.
Regularity regularity(List<int> cycleLengths) {
  if (cycleLengths.length < 3) return const Regularity(RegularityLevel.unknown, 0, 0);
  final recent = cycleLengths.sublist(math.max(0, cycleLengths.length - 6));
  final lo = recent.reduce(math.min), hi = recent.reduce(math.max);
  final r = hi - lo;
  final level = r <= 4
      ? RegularityLevel.regular
      : r <= 9
      ? RegularityLevel.somewhat
      : RegularityLevel.varies;
  return Regularity(level, lo, hi);
}

/// How often one logged option falls on each cycle day.
class LogPattern {
  const LogPattern({
    required this.category,
    required this.key,
    required this.byCycleDay,
    required this.cycles,
    required this.cyclesWith,
    required this.peakFrom,
    required this.peakTo,
    this.customLabel,
  });

  /// Set for tags, whose names live in settings rather than in code.
  final String? customLabel;
  final Category category;
  final String key;

  /// Index 0 is cycle day 1.
  final List<int> byCycleDay;

  /// Cycles (the current one included) with any symptom, mood or day-feel
  /// log, and how many of them had this option.
  final int cycles;
  final int cyclesWith;

  /// The 3-day stretch (1-based cycle days) where it was logged most.
  final int peakFrom;
  final int peakTo;

  int get total => byCycleDay.fold(0, (a, b) => a + b);
  String get label => customLabel ?? optionLabel(category, key);
}

const patternCategories = [Category.symptom, Category.mood, Category.feeling, Category.tag];

/// Patterns worth showing: logged in at least two cycles, at least three
/// times. Ordered by how many cycles had it, then by count.
List<LogPattern> logPatterns(
  Iterable<PeriodRange> periods,
  Map<int, Map<Category, Set<String>>> byDay, {
  int maxDay = 40,
  int minCycles = 2,
  int minTotal = 3,
  Map<String, String> tags = const {},
}) {
  final starts = [for (final p in PeriodRanges.sorted(periods)) p.start.epochDay];
  if (starts.isEmpty) return const [];

  int? cycleIndex(int day) {
    for (var i = starts.length - 1; i >= 0; i--) {
      if (starts[i] <= day) return i;
    }
    return null;
  }

  final counts = <(Category, String), List<int>>{};
  final cyclesFor = <(Category, String), Set<int>>{};
  final loggedCycles = <int>{};
  for (final MapEntry(key: day, value: cats) in byDay.entries) {
    final ci = cycleIndex(day);
    if (ci == null) continue;
    final cd = day - starts[ci];
    var any = false;
    for (final c in patternCategories) {
      for (final v in cats[c] ?? const <String>{}) {
        any = true;
        if (cd >= maxDay) continue;
        (counts[(c, v)] ??= List.filled(maxDay, 0))[cd]++;
        (cyclesFor[(c, v)] ??= {}).add(ci);
      }
    }
    if (any) loggedCycles.add(ci);
  }

  final out = <LogPattern>[];
  for (final MapEntry(key: k, value: days) in counts.entries) {
    final nCycles = cyclesFor[k]!.length;
    final total = days.fold(0, (a, b) => a + b);
    if (nCycles < minCycles || total < minTotal) continue;
    // A deleted tag has no name left to show.
    if (k.$1 == Category.tag && !tags.containsKey(k.$2)) continue;
    var best = 0, bestAt = 0;
    for (var i = 0; i + 2 < days.length; i++) {
      final s = days[i] + days[i + 1] + days[i + 2];
      if (s > best) (best, bestAt) = (s, i);
    }
    // Trim the window to the days that actually have logs.
    var from = bestAt, to = bestAt + 2;
    while (from < to && days[from] == 0) {
      from++;
    }
    while (to > from && days[to] == 0) {
      to--;
    }
    out.add(
      LogPattern(
        category: k.$1,
        key: k.$2,
        byCycleDay: days,
        cycles: loggedCycles.length,
        cyclesWith: nCycles,
        peakFrom: from + 1,
        peakTo: to + 1,
        customLabel: k.$1 == Category.tag ? tags[k.$2] : null,
      ),
    );
  }
  out.sort((a, b) {
    final c = b.cyclesWith.compareTo(a.cyclesWith);
    return c != 0 ? c : b.total.compareTo(a.total);
  });
  return out;
}
