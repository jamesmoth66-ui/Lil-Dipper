import '../core/local_date.dart';

/// A period as an inclusive range of calendar days.
class PeriodRange {
  PeriodRange({this.id, required this.start, required this.end})
      : assert(!end.isBefore(start), 'end before start');

  /// Database id; null for a range that doesn't exist yet.
  final String? id;
  final LocalDate start;
  final LocalDate end;

  int get lengthDays => end.daysSince(start) + 1;

  bool contains(LocalDate d) => !d.isBefore(start) && !d.isAfter(end);

  PeriodRange copyWith({String? id, LocalDate? start, LocalDate? end}) =>
      PeriodRange(id: id ?? this.id, start: start ?? this.start, end: end ?? this.end);

  @override
  bool operator ==(Object other) =>
      other is PeriodRange &&
      other.id == id &&
      other.start == start &&
      other.end == end;

  @override
  int get hashCode => Object.hash(id, start, end);

  @override
  String toString() => 'PeriodRange($id, $start..$end)';
}

/// Pure operations on a set of non-overlapping period ranges.
abstract final class PeriodRanges {
  /// Returns the ranges sorted by start date.
  static List<PeriodRange> sorted(Iterable<PeriodRange> ranges) =>
      ranges.toList()..sort((a, b) => a.start.compareTo(b.start));

  static bool isPeriodDay(Iterable<PeriodRange> ranges, LocalDate day) =>
      ranges.any((r) => r.contains(day));

  /// Marks [day] as a period day: extends an adjacent range, merges two ranges
  /// it bridges, or creates a one-day range. No-op if already a period day.
  static List<PeriodRange> mark(Iterable<PeriodRange> ranges, LocalDate day) {
    final list = sorted(ranges);
    if (isPeriodDay(list, day)) return list;

    final before = list.where((r) => r.end == day.addDays(-1)).firstOrNull;
    final after = list.where((r) => r.start == day.addDays(1)).firstOrNull;

    if (before != null && after != null) {
      // Bridge: keep the earlier range's id and drop the later one.
      return sorted([
        for (final r in list)
          if (r != before && r != after) r,
        before.copyWith(end: after.end),
      ]);
    }
    if (before != null) {
      return sorted([for (final r in list) r == before ? r.copyWith(end: day) : r]);
    }
    if (after != null) {
      return sorted([for (final r in list) r == after ? r.copyWith(start: day) : r]);
    }
    return sorted([...list, PeriodRange(start: day, end: day)]);
  }

  /// Unmarks [day]: shrinks a range at its edge, splits it in the middle
  /// (the second half gets a new id), or removes a one-day range.
  static List<PeriodRange> unmark(Iterable<PeriodRange> ranges, LocalDate day) {
    final list = sorted(ranges);
    final hit = list.where((r) => r.contains(day)).firstOrNull;
    if (hit == null) return list;

    final rest = [for (final r in list) if (r != hit) r];
    if (hit.start == day && hit.end == day) return rest;
    if (hit.start == day) return sorted([...rest, hit.copyWith(start: day.addDays(1))]);
    if (hit.end == day) return sorted([...rest, hit.copyWith(end: day.addDays(-1))]);
    return sorted([
      ...rest,
      hit.copyWith(end: day.addDays(-1)),
      PeriodRange(start: day.addDays(1), end: hit.end),
    ]);
  }

  static List<PeriodRange> toggle(Iterable<PeriodRange> ranges, LocalDate day) =>
      isPeriodDay(ranges, day) ? unmark(ranges, day) : mark(ranges, day);

  /// The latest period that started on or before [day].
  static PeriodRange? latestStartedBy(Iterable<PeriodRange> ranges, LocalDate day) {
    PeriodRange? best;
    for (final r in ranges) {
      if (!r.start.isAfter(day) && (best == null || r.start.isAfter(best.start))) {
        best = r;
      }
    }
    return best;
  }

  /// 1-based cycle day for [day], counted from the latest period start on or
  /// before it. Null if no period has started yet.
  static int? cycleDay(Iterable<PeriodRange> ranges, LocalDate day) {
    final r = latestStartedBy(ranges, day);
    return r == null ? null : day.daysSince(r.start) + 1;
  }

  /// Lengths of completed cycles (start to next start), oldest first.
  static List<int> cycleLengths(Iterable<PeriodRange> ranges) {
    final list = sorted(ranges);
    return [
      for (var i = 1; i < list.length; i++) list[i].start.daysSince(list[i - 1].start),
    ];
  }
}
