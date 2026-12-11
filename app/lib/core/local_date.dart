/// A calendar date with no time or time zone, stored as days since 1970-01-01.
///
/// Cycle data is about calendar days, so using local dates (not timestamps)
/// avoids time-zone shift bugs.
class LocalDate implements Comparable<LocalDate> {
  const LocalDate.fromEpochDay(this.epochDay);

  factory LocalDate(int year, int month, int day) =>
      LocalDate.fromEpochDay(
        DateTime.utc(year, month, day).millisecondsSinceEpoch ~/ _msPerDay,
      );

  factory LocalDate.fromDateTime(DateTime dt) =>
      LocalDate(dt.year, dt.month, dt.day);

  factory LocalDate.today() => LocalDate.fromDateTime(DateTime.now());

  /// Parses `yyyy-mm-dd`.
  factory LocalDate.parse(String iso) {
    final p = iso.split('-').map(int.parse).toList();
    return LocalDate(p[0], p[1], p[2]);
  }

  static const _msPerDay = 86400000;

  final int epochDay;

  DateTime toDateTime() =>
      DateTime.fromMillisecondsSinceEpoch(epochDay * _msPerDay, isUtc: true);

  int get year => toDateTime().year;
  int get month => toDateTime().month;
  int get day => toDateTime().day;

  /// 1 = Monday … 7 = Sunday.
  int get weekday => toDateTime().weekday;

  LocalDate addDays(int days) => LocalDate.fromEpochDay(epochDay + days);

  /// Whole days from [other] to this date (positive if this is later).
  int daysSince(LocalDate other) => epochDay - other.epochDay;

  LocalDate get firstOfMonth => LocalDate(year, month, 1);

  LocalDate addMonths(int months) {
    final total = year * 12 + (month - 1) + months;
    return LocalDate(total ~/ 12, total % 12 + 1, 1);
  }

  int get daysInMonth => addMonths(1).daysSince(firstOfMonth);

  bool isBefore(LocalDate o) => epochDay < o.epochDay;
  bool isAfter(LocalDate o) => epochDay > o.epochDay;

  @override
  int compareTo(LocalDate other) => epochDay.compareTo(other.epochDay);

  @override
  bool operator ==(Object other) =>
      other is LocalDate && other.epochDay == epochDay;

  @override
  int get hashCode => epochDay.hashCode;

  @override
  String toString() {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${year.toString().padLeft(4, '0')}-${two(month)}-${two(day)}';
  }
}
