import '../core/local_date.dart';

/// A pill pack: [active] pill days followed by [free] pill-free days,
/// repeating from [start] (the first day of a pack). Packs with placebo
/// pills taken every day are set up with no pill-free days.
class PillPack {
  const PillPack({required this.start, required this.active, required this.free});

  final LocalDate start;
  final int active;
  final int free;

  static const maxActive = 90, maxFree = 7;

  int get length => active + free;

  /// Builds a pack from stored settings; null if any part is missing or
  /// out of range, so a bad value never breaks Today or reminders.
  static PillPack? tryParse(String? start, String? active, String? free) {
    final a = int.tryParse(active ?? '');
    final f = int.tryParse(free ?? '');
    if (start == null || a == null || f == null) return null;
    if (a < 1 || a > maxActive || f < 0 || f > maxFree) return null;
    try {
      return PillPack(start: LocalDate.parse(start), active: a, free: f);
    } catch (_) {
      return null;
    }
  }

  /// Where [day] falls in its pack, or null before the first pack starts.
  PillDay? dayOf(LocalDate day) {
    if (day.isBefore(start)) return null;
    final index = day.daysSince(start) % length;
    return PillDay(
      number: index + 1,
      active: index < active,
      packStart: day.addDays(-index),
    );
  }

  /// Pill days of [day]'s pack before [day] that have no "taken" log.
  /// [taken] holds epoch days. Called "not logged", never "missed": the
  /// pill may well have been taken without being logged.
  List<LocalDate> notLogged(LocalDate day, Set<int> taken) {
    final d = dayOf(day);
    if (d == null) return const [];
    return [
      for (var i = 0; i < active && i < d.number - 1; i++)
        if (!taken.contains(d.packStart.addDays(i).epochDay)) d.packStart.addDays(i),
    ];
  }

  /// Pill-free days from [from] for [days] days.
  List<LocalDate> freeDays(LocalDate from, int days) => [
        for (var i = 0; i < days; i++)
          if (dayOf(from.addDays(i)) case final d? when !d.active) from.addDays(i),
      ];

  /// The first day of the pack after [day]'s.
  LocalDate? nextPackStart(LocalDate day) => dayOf(day)?.packStart.addDays(length);
}

class PillDay {
  const PillDay({required this.number, required this.active, required this.packStart});

  /// 1-based day of the pack.
  final int number;

  /// A pill day (false on pill-free days).
  final bool active;

  final LocalDate packStart;
}

/// Pack layouts offered in Settings.
const pillPresets = [
  (active: 21, free: 7, label: '21 pills, then 7 pill-free days'),
  (active: 24, free: 4, label: '24 pills, then 4 pill-free days'),
  (active: 28, free: 0, label: 'A pill every day, no break'),
  (active: 84, free: 7, label: '84 pills, then 7 pill-free days'),
];
