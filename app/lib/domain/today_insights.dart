import '../core/local_date.dart';
import 'categories.dart';
import 'insights.dart';
import 'period_ranges.dart';

enum TodayInsightKind { periodLength, lastCycle, pattern }

/// A short note on Today, drawn only from what was logged. Counts, never
/// percentages or odds; no causes, no diagnoses.
class TodayInsight {
  const TodayInsight({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    this.category,
    this.key,
    this.label,
  });

  /// Stable and content-based, e.g. `insight:pattern:symptom:cramps`, so
  /// hiding it outlives copy changes. Never collides with phase-card ids.
  final String id;
  final TodayInsightKind kind;
  final String title;
  final String body;

  /// For patterns: the option it is about, so Today can offer to log it.
  final Category? category;
  final String? key;
  final String? label;
}

/// Pattern cards come from these; the day-feel is a willow choice, not a
/// symptom, so it gets no card.
const _cardCategories = {Category.symptom, Category.mood, Category.tag};

String _days(int n) => n == 1 ? '1 day' : '$n days';
String _dayRange(int a, int b) => a == b ? 'day $a' : 'days $a–$b';

/// At most [max] insights for [today], most useful first:
/// 1. on a period: how long past periods lasted;
/// 2. early in a cycle: the last cycle against the ones before (not on the
///    pill, where bleeds are withdrawal bleeds and lengths are set by the pack);
/// 3. symptoms, moods or tags logged around this cycle day in at least half
///    of the logged cycles, and not yet logged today.
List<TodayInsight> todayInsights({
  required Iterable<PeriodRange> periods,
  required Map<int, Map<Category, Set<String>>> logs,
  required LocalDate today,
  bool pill = false,
  Map<String, String> tags = const {},
  int max = 3,
}) {
  final sorted = PeriodRanges.sorted(periods.where((p) => !p.start.isAfter(today)));
  if (sorted.isEmpty) return const [];
  final out = <TodayInsight>[];

  // 1. Period length.
  final current = sorted.last;
  if (current.contains(today)) {
    final past = [for (final p in sorted.sublist(0, sorted.length - 1)) p.lengthDays];
    final recent = past.sublist(past.length > 6 ? past.length - 6 : 0);
    if (recent.length >= 2) {
      final lo = recent.reduce((a, b) => a < b ? a : b), hi = recent.reduce((a, b) => a > b ? a : b);
      out.add(TodayInsight(
        id: 'insight:period-length',
        kind: TodayInsightKind.periodLength,
        title: 'Day ${today.daysSince(current.start) + 1} of your period',
        body: lo == hi
            ? 'Your last ${recent.length} periods each lasted ${_days(lo)}.'
            : 'Your last ${recent.length} periods lasted $lo–${_days(hi)}.',
      ));
    }
  }

  final history = cycleHistory(sorted, today);
  final cycleDay = history.last.daysSoFar;

  // 2. Last cycle against the ones before it.
  if (!pill && cycleDay <= 7) {
    final done = [for (final c in history) if (!c.current) c.lengthDays!];
    final last = done.isEmpty ? null : done.last;
    // No finished cycle yet (the first period ever logged): nothing before it.
    final before = [for (final l in done.take(done.isEmpty ? 0 : done.length - 1)) if (l <= longCycleDays) l];
    final earlier = before.sublist(before.length > 6 ? before.length - 6 : 0);
    if (last != null && last <= longCycleDays && earlier.length >= 2) {
      final usual = (earlier.reduce((a, b) => a + b) / earlier.length).round();
      final diff = last - usual;
      out.add(TodayInsight(
        id: 'insight:last-cycle',
        kind: TodayInsightKind.lastCycle,
        title: 'Your last cycle: ${_days(last)}',
        body: diff == 0
            ? 'The same as your usual ${_days(usual)}.'
            : '${_days(diff.abs())} ${diff > 0 ? 'longer' : 'shorter'} than your usual ${_days(usual)}. '
                'A few days either way is common.',
      ));
    }
  }

  // 3. Patterns around this cycle day.
  final todayLog = logs[today.epochDay] ?? const {};
  for (final p in logPatterns(sorted, logs, tags: tags)) {
    if (out.length >= max) break;
    if (!_cardCategories.contains(p.category)) continue;
    if (p.cyclesWith * 2 < p.cycles) continue;
    // From two days before the busiest stretch to its last day.
    if (cycleDay < p.peakFrom - 2 || cycleDay > p.peakTo) continue;
    if (todayLog[p.category]?.contains(p.key) ?? false) continue;
    final label = p.label;
    out.add(TodayInsight(
      id: 'insight:pattern:${p.category.name}:${p.key}',
      kind: TodayInsightKind.pattern,
      title: cycleDay < p.peakFrom ? '$label in the next few days?' : '$label around now?',
      body: 'You logged $label around cycle ${_dayRange(p.peakFrom, p.peakTo)} '
          '${p.cyclesWith == p.cycles ? 'in all ${p.cycles}' : 'in ${p.cyclesWith} of the ${p.cycles}'} cycles you logged. '
          'Today is day $cycleDay.',
      category: p.category,
      key: p.key,
      label: label,
    ));
  }
  return out.length > max ? out.sublist(0, max) : out;
}
