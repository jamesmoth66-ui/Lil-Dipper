import '../core/local_date.dart';
import 'insights.dart';
import 'period_ranges.dart';
import 'predictions.dart';

/// A plain-text cycle summary to show a doctor or nurse. Dates are formatted
/// by [date] so this stays free of locale code. Self-logged data only, and
/// it says so.
String cycleReport({
  required List<PeriodRange> periods,
  required LocalDate today,
  required Prediction? prediction,
  required List<LogPattern> patterns,
  required String Function(LocalDate) date,
  int maxCycles = 12,
}) {
  final history = cycleHistory(periods, today);
  final b = StringBuffer()
    ..writeln('Cycle summary from Lil Dipper')
    ..writeln('Prepared ${date(today)}');
  if (history.isEmpty) {
    b
      ..writeln()
      ..writeln('No periods logged yet.');
    return b.toString();
  }

  final all = [for (final c in history) ?c.lengthDays];
  final counted = [
    for (final l in all)
      if (l <= longCycleDays) l,
  ];
  final periodsLen = finishedPeriodLengths(history);
  String avg(List<int> xs) => _days((xs.reduce((a, b) => a + b) / xs.length).round());
  String range(List<int> xs) {
    final lo = xs.reduce((a, b) => a < b ? a : b), hi = xs.reduce((a, b) => a > b ? a : b);
    return lo == hi ? _days(lo) : '$lo–$hi days';
  }

  b
    ..writeln()
    ..writeln('OVERVIEW');
  if (counted.isEmpty) {
    b.writeln(
      all.isEmpty
          ? 'Average cycle: needs two logged periods'
          : 'Average cycle: not shown, every logged cycle is over $longCycleDays days',
    );
  } else {
    b.writeln(
      'Average cycle: ${avg(counted)} (${counted.length} '
      '${counted.length == 1 ? 'cycle' : 'cycles'}, range ${range(counted)})',
    );
  }
  final leftOut = all.length - counted.length;
  if (leftOut > 0) {
    b.writeln('Cycles over $longCycleDays days (not in the average): $leftOut');
  }
  b.writeln(
    periodsLen.isEmpty
        ? 'Average period: shows once the first period ends'
        : 'Average period: ${avg(periodsLen)} (range ${range(periodsLen)})',
  );
  final reg = regularity(counted);
  b.writeln(
    'Variation: ${switch (reg.level) {
      RegularityLevel.unknown => 'needs three cycles',
      RegularityLevel.regular => 'small (${_days(reg.range)} between shortest and longest of the last ${counted.length.clamp(0, 6)})',
      RegularityLevel.somewhat => 'moderate (${_days(reg.range)} between shortest and longest of the last ${counted.length.clamp(0, 6)})',
      RegularityLevel.varies => 'large (${_days(reg.range)} between shortest and longest of the last ${counted.length.clamp(0, 6)})',
    }}',
  );
  final current = history.last;
  b.writeln('Current cycle: day ${current.daysSoFar}, started ${date(current.start)}');
  if (prediction != null) {
    final next = prediction.next;
    b.writeln('Next period estimated: ${date(next.start)} (±${_days(next.spread)})');
    if (prediction.lateDays > 0) b.writeln('Late by: ${_days(prediction.lateDays)} against the estimate');
  }

  b
    ..writeln()
    ..writeln('CYCLES (most recent first)');
  final rows = history.reversed.take(maxCycles);
  for (final c in rows) {
    final cycle = c.lengthDays == null ? 'in progress, day ${c.daysSoFar}' : '${c.lengthDays}-day cycle';
    b.writeln('${date(c.start)}: period ${c.periodDays} ${c.periodDays == 1 ? 'day' : 'days'}, $cycle');
  }
  if (history.length > maxCycles) b.writeln('(${history.length - maxCycles} older cycles not shown)');

  if (patterns.isNotEmpty) {
    b
      ..writeln()
      ..writeln('LOGGED MOST OFTEN');
    for (final p in patterns.take(8)) {
      final when = p.peakFrom == p.peakTo ? 'cycle day ${p.peakFrom}' : 'cycle days ${p.peakFrom}–${p.peakTo}';
      b.writeln('${p.label}: mostly $when, in ${p.cyclesWith} of ${p.cycles} cycles');
    }
  }

  b
    ..writeln()
    ..writeln(
      'Self-logged in the Lil Dipper app. Estimates are not a diagnosis '
      'and not a method of contraception.',
    );
  return b.toString();
}

String _days(int n) => n == 1 ? '1 day' : '$n days';
