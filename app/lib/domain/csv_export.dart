import '../core/local_date.dart';
import 'categories.dart';
import 'period_ranges.dart';

/// Columns after Date, Period and Cycle day, in this order. Notes come last.
const csvCategories = [
  Category.flow,
  Category.symptom,
  Category.mood,
  Category.feeling,
  Category.discharge,
  Category.sex,
  Category.ovulationTest,
  Category.temperature,
  Category.pill,
  Category.tag,
];

/// The whole log as a spreadsheet: one row per day that has anything
/// recorded, oldest first. Values use their display labels, several values
/// are joined with "; ", and temperatures are plain numbers in the user's
/// unit (named in the header) so spreadsheets can chart them.
///
/// [values] and [notes] are keyed by epoch day. [tags] maps tag ids to names;
/// tags that were deleted are left out. Also returns how many days it has.
({String csv, int days}) buildLogCsv({
  required List<PeriodRange> periods,
  required Map<int, Map<Category, Set<String>>> values,
  required Map<int, String> notes,
  bool fahrenheit = false,
  Map<String, String> tags = const {},
}) {
  final days = <int>{
    ...values.keys.where((d) => values[d]!.values.any((s) => s.isNotEmpty)),
    ...notes.keys.where((d) => notes[d]!.trim().isNotEmpty),
    for (final p in periods)
      for (var d = p.start.epochDay; d <= p.end.epochDay; d++) d,
  }.toList()
    ..sort();

  String header(Category c) => switch (c) {
        Category.temperature => fahrenheit ? 'Temperature (°F)' : 'Temperature (°C)',
        _ => c.label,
      };

  String cell(Category c, Set<String> logged) {
    if (logged.isEmpty) return '';
    if (c == Category.temperature) {
      final celsius = double.tryParse(logged.first);
      if (celsius == null) return '';
      return fahrenheit ? cToF(celsius).toStringAsFixed(1) : celsius.toStringAsFixed(2);
    }
    if (c == Category.pill) return logged.contains('taken') ? 'Taken' : '';
    final options = categoryOptions[c];
    // Written order for fixed options, so rows read consistently.
    final keys = options == null
        ? (logged.toList()..sort())
        : [
            ...options.map((o) => o.key).where(logged.contains),
            ...(logged.where((k) => !options.any((o) => o.key == k)).toList()..sort()),
          ];
    return keys.map((k) => optionLabel(c, k, tags: tags)).where((l) => l.isNotEmpty).join('; ');
  }

  final rows = <List<String>>[
    ['Date', 'Period', 'Cycle day', for (final c in csvCategories) header(c), 'Note'],
    for (final d in days)
      () {
        final day = LocalDate.fromEpochDay(d);
        final logged = values[d] ?? const <Category, Set<String>>{};
        return [
          '$day',
          PeriodRanges.isPeriodDay(periods, day) ? 'Yes' : '',
          '${PeriodRanges.cycleDay(periods, day) ?? ''}',
          for (final c in csvCategories) cell(c, logged[c] ?? const {}),
          (notes[d] ?? '').trim(),
        ];
      }(),
  ];
  return (csv: '${rows.map((r) => r.map(csvField).join(',')).join('\r\n')}\r\n', days: days.length);
}

/// One CSV field (RFC 4180). Text a spreadsheet would run as a formula
/// (starting with =, +, -, @, tab or return) gets a leading apostrophe;
/// numbers such as "-1.5" are left alone.
String csvField(String s) {
  var v = s;
  if (v.isNotEmpty && '=+-@\t\r'.contains(v[0]) && double.tryParse(v) == null) v = "'$v";
  if (v.contains(RegExp(r'[",\r\n]'))) v = '"${v.replaceAll('"', '""')}"';
  return v;
}
