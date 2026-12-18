import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/core/local_date.dart';
import 'package:lil_dipper/domain/categories.dart';
import 'package:lil_dipper/domain/insights.dart';
import 'package:lil_dipper/domain/period_ranges.dart';

void main() {
  final d0 = LocalDate(2026, 1, 1);
  PeriodRange p(int startOffset, int len) =>
      PeriodRange(start: d0.addDays(startOffset), end: d0.addDays(startOffset + len - 1));

  test('cycle history: lengths between starts, last cycle is current', () {
    final h = cycleHistory([p(28, 4), p(0, 5), p(58, 5)], d0.addDays(70));
    expect(h.map((c) => c.lengthDays), [28, 30, null]);
    expect(h.map((c) => c.periodDays), [5, 4, 5]);
    expect(h.last.current, isTrue);
    expect(h.last.daysSoFar, 13);
  });

  test('regularity needs three cycles and grades the spread', () {
    expect(regularity([28, 29]).level, RegularityLevel.unknown);
    expect(regularity([28, 29, 30]).level, RegularityLevel.regular);
    final r = regularity([26, 28, 33]);
    expect((r.level, r.min, r.max), (RegularityLevel.somewhat, 26, 33));
    expect(regularity([24, 40, 30]).level, RegularityLevel.varies);
    // Only the last six count.
    expect(regularity([60, 28, 28, 29, 28, 30, 28]).level, RegularityLevel.regular);
  });

  test('patterns need two cycles and find the peak days', () {
    final periods = [p(0, 5), p(28, 5), p(56, 5)];
    final byDay = <int, Map<Category, Set<String>>>{
      for (final s in [0, 28, 56]) ...{
        d0.addDays(s).epochDay: {Category.symptom: {'cramps'}},
        d0.addDays(s + 1).epochDay: {Category.symptom: {'cramps'}},
      },
      // Only one cycle: never shown.
      d0.addDays(10).epochDay: {Category.symptom: {'headache'}},
      d0.addDays(11).epochDay: {Category.symptom: {'headache'}},
      d0.addDays(12).epochDay: {Category.symptom: {'headache'}},
      // Flow is not a pattern category.
      d0.addDays(2).epochDay: {Category.flow: {'heavy'}},
    };
    final pats = logPatterns(periods, byDay);
    expect(pats, hasLength(1));
    final c = pats.single;
    expect((c.key, c.cyclesWith, c.cycles, c.total), ('cramps', 3, 3, 6));
    expect((c.peakFrom, c.peakTo), (1, 2));
    expect(c.label, 'Cramps');
  });

  test('days before the first period are ignored', () {
    final byDay = {
      d0.addDays(-3).epochDay: {Category.mood: {'sad'}},
    };
    expect(logPatterns([p(0, 5)], byDay), isEmpty);
    expect(logPatterns(const [], byDay), isEmpty);
  });

  test('temperature labels and conversion', () {
    expect(optionLabel(Category.temperature, '36.55'), '36.55 °C');
    expect(optionLabel(Category.temperature, '36.55', fahrenheit: true), '97.8 °F');
    expect(temperatureKey(fToC(98.1)), '36.72');
    expect(cToF(double.parse(temperatureKey(fToC(98.1)))).toStringAsFixed(1), '98.1');
    expect(formatTemperature(null), '–');
  });

  test('tag patterns use the tag name; deleted tags are dropped', () {
    final periods = [p(0, 5), p(28, 5)];
    final byDay = {
      for (final s in [3, 4, 31, 32]) d0.addDays(s).epochDay: {Category.tag: {'t1', 'gone'}},
    };
    final pats = logPatterns(periods, byDay, tags: {'t1': 'Coffee'});
    expect(pats.map((x) => x.label), ['Coffee']);
    expect((pats.single.peakFrom, pats.single.peakTo), (4, 5));
  });
}
