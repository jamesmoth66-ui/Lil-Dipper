import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/domain/astro/lunar_alignment.dart';
import 'package:lil_dipper/domain/cycle_phase.dart';

void main() {
  PhasePosition at(int day) => PhasePosition.of(cycleDay: day, periodLength: 5, ovulationDay: 14);

  test('phases across a 28-day cycle', () {
    expect(at(1).phase, CyclePhase.menstrual);
    expect(at(5).phase, CyclePhase.menstrual);
    expect(at(6).phase, CyclePhase.follicular);
    expect(at(11).phase, CyclePhase.follicular);
    expect(at(12).phase, CyclePhase.ovulation);
    expect(at(15).phase, CyclePhase.ovulation);
    expect(at(16).phase, CyclePhase.luteal);
    expect(at(40).phase, CyclePhase.luteal, reason: 'late cycles stay luteal');
  });

  test('last day of a phase blends half-way to the next season', () {
    expect(at(4).season, 0);
    expect(at(5).season, 0.5);
    expect(at(11).season, 1.5);
    expect(at(15).season, 2.5);
    expect(at(20).season, 3);
  });

  test('short cycle where ovulation overlaps the period end', () {
    final p = PhasePosition.of(cycleDay: 6, periodLength: 7, ovulationDay: 8);
    expect(p.phase, CyclePhase.menstrual, reason: 'recorded bleeding wins');
    final q = PhasePosition.of(cycleDay: 8, periodLength: 7, ovulationDay: 8);
    expect(q.phase, CyclePhase.ovulation);
  });

  test('lunar alignment from elongation', () {
    expect(LunarAlignment.fromElongation(10), LunarAlignment.white);
    expect(LunarAlignment.fromElongation(350), LunarAlignment.white);
    expect(LunarAlignment.fromElongation(180), LunarAlignment.red);
    expect(LunarAlignment.fromElongation(90), LunarAlignment.pink);
    expect(LunarAlignment.fromElongation(270), LunarAlignment.purple);
  });

  test('lunar alignment for real dates', () {
    // Full moon 2025-03-14 (06:55 UTC): a period starting that day is "red".
    expect(LunarAlignment.forPeriodStart(DateTime(2025, 3, 14)), LunarAlignment.red);
    // New moon 2024-04-08: "white".
    expect(LunarAlignment.forPeriodStart(DateTime(2024, 4, 8)), LunarAlignment.white);
  });
}
