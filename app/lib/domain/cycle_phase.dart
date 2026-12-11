/// The four cycle phases the app's visuals follow. These are broad,
/// population-level labels for orientation, not a statement about how any
/// individual body behaves on a given day.
enum CyclePhase {
  menstrual('Menstrual', 'Winter', 'Release'),
  follicular('Follicular', 'Spring', 'Renewal'),
  ovulation('Ovulation', 'Summer', 'Full bloom'),
  luteal('Luteal', 'Autumn', 'Grounding');

  const CyclePhase(this.label, this.season, this.theme);
  final String label;
  final String season;
  final String theme;
}

/// Where a day sits in the cycle, for visuals.
class PhasePosition {
  const PhasePosition(this.phase, this.season);
  final CyclePhase phase;

  /// Continuous position on the seasonal wheel, 0 ≤ season < 4
  /// (0 menstrual, 1 follicular, 2 ovulation, 3 luteal). Whole numbers hold
  /// for most of each phase; the last day of a phase blends towards the next
  /// so the willow changes gradually rather than switching overnight.
  final double season;

  /// [cycleDay] is 1-based. [ovulationDay] is the estimated (or confirmed)
  /// ovulation cycle day. Ovulation phase = ovulation day −2 … +1.
  static PhasePosition of({
    required int cycleDay,
    required int periodLength,
    required int ovulationDay,
  }) {
    final ovStart = ovulationDay - 2;
    final ovEnd = ovulationDay + 1;
    final CyclePhase phase;
    final int phaseEnd; // last cycle day of this phase, or -1 if open-ended
    if (cycleDay <= periodLength) {
      phase = CyclePhase.menstrual;
      phaseEnd = periodLength;
    } else if (cycleDay < ovStart) {
      phase = CyclePhase.follicular;
      phaseEnd = ovStart - 1;
    } else if (cycleDay <= ovEnd) {
      phase = CyclePhase.ovulation;
      phaseEnd = ovEnd;
    } else {
      phase = CyclePhase.luteal;
      phaseEnd = -1; // ends when the next period starts
    }
    var season = phase.index.toDouble();
    if (phaseEnd != -1 && cycleDay == phaseEnd) season += 0.5;
    return PhasePosition(phase, season % 4);
  }
}
