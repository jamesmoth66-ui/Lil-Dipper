import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/core/local_date.dart';
import 'package:lil_dipper/domain/categories.dart';
import 'package:lil_dipper/domain/period_ranges.dart';
import 'package:lil_dipper/domain/today_insights.dart';

void main() {
  final d0 = LocalDate(2026, 1, 1);
  PeriodRange p(int startOffset, int len) =>
      PeriodRange(start: d0.addDays(startOffset), end: d0.addDays(startOffset + len - 1));
  Map<int, Map<Category, Set<String>>> on(List<int> offsets, Category c, String key) =>
      {for (final o in offsets) d0.addDays(o).epochDay: {c: {key}}};

  // Cycles of 28, 30 and 28 days, then a fourth starting on day 86.
  final four = [p(0, 5), p(28, 4), p(58, 6), p(86, 5)];

  test('nothing without periods', () {
    expect(todayInsights(periods: const [], logs: const {}, today: d0), isEmpty);
  });

  test('on a period: day number and how long past periods lasted', () {
    final i = todayInsights(periods: four, logs: const {}, today: d0.addDays(88));
    final card = i.firstWhere((x) => x.kind == TodayInsightKind.periodLength);
    expect(card.id, 'insight:period-length');
    expect(card.title, 'Day 3 of your period');
    expect(card.body, 'Your last 3 periods lasted 4–6 days.');
  });

  test('the first period ever logged, on its first day', () {
    // There is no finished cycle yet; this used to throw (seen on web).
    expect(todayInsights(periods: [p(0, 1)], logs: const {}, today: d0), isEmpty);
  });

  test('period length needs two past periods', () {
    final i = todayInsights(periods: [p(0, 5), p(28, 5)], logs: const {}, today: d0.addDays(29));
    expect(i.where((x) => x.kind == TodayInsightKind.periodLength), isEmpty);
  });

  test('early in a cycle: last cycle against the usual, in plain days', () {
    final i = todayInsights(periods: four, logs: const {}, today: d0.addDays(90));
    final card = i.firstWhere((x) => x.kind == TodayInsightKind.lastCycle);
    expect(card.title, 'Your last cycle: 28 days');
    expect(card.body, startsWith('1 day shorter than your usual 29 days.'));
    // Not after the first week of a cycle.
    expect(
      todayInsights(periods: four, logs: const {}, today: d0.addDays(94)).where((x) => x.kind == TodayInsightKind.lastCycle),
      isEmpty,
    );
  });

  test('last cycle needs two earlier cycles and skips long gaps', () {
    final three = [p(0, 5), p(28, 5), p(56, 5)];
    expect(
      todayInsights(periods: three, logs: const {}, today: d0.addDays(57)).where((x) => x.kind == TodayInsightKind.lastCycle),
      isEmpty,
    );
    // The last cycle is a 70-day gap: not compared.
    final gap = [p(0, 5), p(28, 5), p(56, 5), p(126, 5)];
    expect(
      todayInsights(periods: gap, logs: const {}, today: d0.addDays(127)).where((x) => x.kind == TodayInsightKind.lastCycle),
      isEmpty,
    );
  });

  test('on the pill: no cycle comparison, and no phase or fertility words anywhere', () {
    final logs = on([0, 1, 28, 29, 58, 59], Category.symptom, 'cramps');
    final i = todayInsights(periods: four, logs: logs, today: d0.addDays(86), pill: true);
    expect(i.where((x) => x.kind == TodayInsightKind.lastCycle), isEmpty);
    expect(i, isNotEmpty);
    for (final x in i) {
      expect('${x.title} ${x.body}'.toLowerCase(), isNot(matches(RegExp(r'ovulat|fertil|phase|%|chance|odds'))));
    }
  });

  test('pattern around now: counts, cycle days, and an id built from the option', () {
    final logs = on([0, 1, 28, 29, 58, 59], Category.symptom, 'cramps');
    final i = todayInsights(periods: four, logs: logs, today: d0.addDays(86));
    final card = i.firstWhere((x) => x.kind == TodayInsightKind.pattern);
    expect(card.id, 'insight:pattern:symptom:cramps');
    expect((card.category, card.key, card.label), (Category.symptom, 'cramps', 'Cramps'));
    expect(card.title, 'Cramps around now?');
    expect(card.body, 'You logged Cramps around cycle days 1–2 in all 3 cycles you logged. Today is day 1.');
  });

  test('pattern a little ahead, but not once its days have passed', () {
    final logs = on([4, 32, 62], Category.mood, 'sad');
    final soon = todayInsights(periods: four, logs: logs, today: d0.addDays(88)); // day 3, peak day 5
    expect(soon.firstWhere((x) => x.kind == TodayInsightKind.pattern).title, 'Sad in the next few days?');
    expect(
      todayInsights(periods: four, logs: logs, today: d0.addDays(85 + 6)).where((x) => x.kind == TodayInsightKind.pattern),
      isEmpty,
    );
  });

  test('no pattern card once it is logged today, or when it shows in under half the cycles', () {
    final logs = {
      ...on([0, 1, 28, 29, 58, 59], Category.symptom, 'cramps'),
      d0.addDays(86).epochDay: {Category.symptom: {'cramps'}},
    };
    expect(
      todayInsights(periods: four, logs: logs, today: d0.addDays(86)).where((x) => x.kind == TodayInsightKind.pattern),
      isEmpty,
    );
    // Headache in 2 of 5 logged cycles: too rare to mention.
    final five = [...four, p(114, 5)];
    final rare = {
      ...on([0, 1, 28, 29, 58, 86, 114], Category.mood, 'happy'),
      ...on([0, 1, 28], Category.symptom, 'headache'),
    };
    final i = todayInsights(periods: five, logs: rare, today: d0.addDays(115));
    expect(i.where((x) => x.key == 'headache'), isEmpty);
  });

  test('day-feel logs never become cards; deleted tags never show', () {
    final logs = {
      ...on([0, 1, 28, 29, 58, 59], Category.feeling, 'rain'),
      ...on([0, 1, 28, 29, 58, 59], Category.tag, 't1'),
    };
    final none = todayInsights(periods: four, logs: logs, today: d0.addDays(86));
    expect(none.where((x) => x.kind == TodayInsightKind.pattern), isEmpty);
    final named = todayInsights(periods: four, logs: logs, today: d0.addDays(86), tags: {'t1': 'Coffee'});
    expect(named.where((x) => x.kind == TodayInsightKind.pattern).single.title, 'Coffee around now?');
  });

  test('never more than the maximum', () {
    final logs = <int, Map<Category, Set<String>>>{
      for (final s in [0, 28, 58])
        d0.addDays(s).epochDay: {
          Category.symptom: {'cramps', 'headache', 'bloating', 'acne'},
        },
    };
    expect(todayInsights(periods: four, logs: logs, today: d0.addDays(86)).length, 3);
    expect(todayInsights(periods: four, logs: logs, today: d0.addDays(86), max: 2).length, 2);
  });
}
