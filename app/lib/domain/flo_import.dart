import 'dart:convert';

import '../core/local_date.dart';
import 'categories.dart';

/// Reads the JSON data export that Flo's support team sends on request.
///
/// Flo doesn't publish this format. The fields read here follow open-source
/// importers that have seen real exports (period starts and ends under
/// `operationalData.cycles`, free-text `operationalData.notes`, and logged
/// items in `point_events_manual_v2`, found in a few places depending on the
/// export version). Anything unrecognised is skipped or, for symptoms and
/// moods Lil Dipper has no option for, kept as words in that day's note, so
/// nothing the user logged silently disappears.
class FloExport {
  FloExport._(this.periods, this.values, this.notes, this.skipped);

  /// Period ranges, oldest first, not overlapping.
  final List<({LocalDate start, LocalDate end})> periods;

  /// Logged values per day, in Lil Dipper's categories and option keys.
  final Map<LocalDate, Map<Category, Set<String>>> values;

  /// Note text per day: Flo's notes plus items with no matching option.
  final Map<LocalDate, String> notes;

  /// Items that couldn't be read at all (no usable date, unknown kind).
  final int skipped;

  /// Days with at least one logged value or note.
  int get loggedDays => {...values.keys, ...notes.keys}.length;

  static const _maxPeriodDays = 20;

  /// Parses [contents]. Throws [FormatException] with a user-facing message
  /// if it isn't a Flo JSON export.
  static FloExport parse(String contents, {LocalDate? today}) {
    final Object? root;
    try {
      root = jsonDecode(contents.trim().replaceFirst('\uFEFF', ''));
    } on FormatException {
      throw const FormatException(
          "This file isn't a Flo JSON export. Ask Flo for your data in JSON format and choose that file.");
    }
    if (root is! Map) throw const FormatException("This file isn't a Flo data export.");
    final op = root['operationalData'] is Map ? root['operationalData'] as Map : const {};
    final cycles = _list(op['cycles']);
    final events = _list(op['point_events_manual_v2']) ??
        _list(root['point_events_manual_v2']) ??
        (root['pointEventsManualData'] is Map
            ? _list((root['pointEventsManualData'] as Map)['point_events_manual_v2'])
            : null);
    final floNotes = _list(op['notes']);
    if (cycles == null && events == null && floNotes == null) {
      throw const FormatException("This file doesn't look like a Flo data export: no cycles or logs found.");
    }

    final b = _Builder(today ?? LocalDate.today());

    // Periods. Each starts at period_start_date; a missing or odd end means a
    // one-day period. Overlaps are clipped to the day before the next start.
    final raw = <({LocalDate start, LocalDate end, Object? intensity})>[];
    for (final c in cycles ?? const []) {
      if (c is! Map) {
        b.skipped++;
        continue;
      }
      final start = b.day(c['period_start_date']);
      if (start == null) {
        b.skipped++;
        continue;
      }
      var end = b.day(c['period_end_date']) ?? start;
      if (end.isBefore(start)) end = start;
      if (end.epochDay - start.epochDay >= _maxPeriodDays) end = start.addDays(_maxPeriodDays - 1);
      raw.add((start: start, end: end, intensity: c['period_intensity']));
    }
    raw.sort((a, b) => a.start.compareTo(b.start));
    final periods = <({LocalDate start, LocalDate end})>[];
    for (var i = 0; i < raw.length; i++) {
      final p = raw[i];
      if (periods.isNotEmpty && !p.start.isAfter(periods.last.end)) {
        // Same start (a duplicate) or inside the previous one: keep the longer end.
        final last = periods.removeLast();
        periods.add((start: last.start, end: p.end.isAfter(last.end) ? p.end : last.end));
      } else {
        periods.add((start: p.start, end: p.end));
      }
      b.intensity(p.start, p.intensity);
    }

    for (final e in events ?? const []) {
      if (e is Map) {
        b.event(e);
      } else {
        b.skipped++;
      }
    }
    for (final n in floNotes ?? const []) {
      if (n is! Map) {
        b.skipped++;
        continue;
      }
      final day = b.day(n['date']);
      final text = (n['text'] ?? '').toString().trim();
      if (day == null || text.isEmpty) {
        if (day == null && text.isNotEmpty) b.skipped++;
        continue;
      }
      b.note(day, text);
    }

    final notes = <LocalDate, String>{
      for (final d in {...b.notes.keys, ...b.extras.keys})
        d: [
          ...?b.notes[d],
          if (b.extras[d] != null) 'From Flo: ${b.extras[d]!.join(', ')}',
        ].join('\n'),
    };
    return FloExport._(periods, b.values, notes, b.skipped);
  }

  static List? _list(Object? v) => v is List ? v : null;
}

class _Builder {
  _Builder(this.today);
  final LocalDate today;
  final values = <LocalDate, Map<Category, Set<String>>>{};
  final notes = <LocalDate, List<String>>{};
  final extras = <LocalDate, List<String>>{};
  int skipped = 0;

  static final _earliest = LocalDate(1990, 1, 1);

  /// A calendar day from Flo's date forms: "2018-10-22", "2018-10-22
  /// 00:00:00.0", "2018-10-22T00:00:00Z" (the day as written, not shifted),
  /// or epoch seconds/milliseconds. Days before 1990 or after tomorrow are
  /// treated as unreadable.
  LocalDate? day(Object? v) {
    LocalDate? d;
    if (v is String && v.length >= 10) {
      final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(v);
      if (m != null) {
        final y = int.parse(m[1]!), mo = int.parse(m[2]!), da = int.parse(m[3]!);
        if (mo >= 1 && mo <= 12 && da >= 1 && da <= 31) {
          d = LocalDate(y, mo, da);
          if (d.month != mo) d = null; // e.g. 31 February
        }
      }
    } else if (v is num) {
      final ms = v < 1e11 ? v * 1000 : v;
      d = LocalDate.fromDateTime(DateTime.fromMillisecondsSinceEpoch(ms.round(), isUtc: true));
    }
    if (d == null || d.isBefore(_earliest) || d.isAfter(today.addDays(1))) return null;
    return d;
  }

  void add(LocalDate day, Category c, String value) =>
      (values[day] ??= {}).putIfAbsent(c, () => {}).add(value);

  void note(LocalDate day, String text) => (notes[day] ??= []).add(text);

  void extra(LocalDate day, String words) {
    final list = extras[day] ??= [];
    if (!list.contains(words)) list.add(words);
  }

  /// Flow per day from a cycle's period_intensity: day index to level, as an
  /// object or a JSON string of one.
  void intensity(LocalDate start, Object? v) {
    if (v is String) {
      try {
        v = jsonDecode(v);
      } on FormatException {
        return;
      }
    }
    if (v is! Map) return;
    for (final MapEntry(:key, :value) in v.entries) {
      final i = int.tryParse(key.toString());
      final level = _flow(value);
      if (i == null || i < 0 || i > 30 || level == null) continue;
      add(start.addDays(i), Category.flow, level);
    }
  }

  void event(Map e) {
    final day = this.day(e['local_date']) ?? this.day(e['date']);
    final category = _norm(e['category']);
    var sub = (e['subcategory'] ?? '').toString().trim();
    if (sub.toUpperCase() == 'N/A') sub = '';
    final value = e['value'];
    if (day == null || (category.isEmpty && sub.isEmpty)) {
      skipped++;
      return;
    }
    final key = _norm(sub);

    if (RegExp(r'^(period|menstrualflow|flow|bleeding)$').hasMatch(category)) {
      final level = _flow(sub.isNotEmpty ? sub : value);
      level != null ? add(day, Category.flow, level) : skipped++;
      return;
    }
    if (category.contains('temperature') || category == 'bbt') {
      final t = _celsius(value ?? sub);
      t != null ? add(day, Category.temperature, t.toStringAsFixed(2)) : skipped++;
      return;
    }
    if (category.contains('pill')) {
      if (!RegExp(r'missed|skip|forgot').hasMatch(key)) add(day, Category.pill, 'taken');
      return;
    }
    if (category.contains('ovulation') || category.contains('lhtest')) {
      if (key.contains('positive') || key == 'peak' || key == 'high') {
        add(day, Category.ovulationTest, 'positive');
      } else if (key.contains('negative') || key == 'low') {
        add(day, Category.ovulationTest, 'negative');
      } else if (key.isNotEmpty) {
        extra(day, 'ovulation test ${_words(sub)}');
      }
      return;
    }

    final mapped = _bySubcategory[key];
    if (mapped != null) {
      if (mapped.$2 != null) add(day, mapped.$1, mapped.$2!);
      return;
    }
    if (key.startsWith('sex') || category.startsWith('sex')) {
      if (key.contains('unprotected')) {
        add(day, Category.sex, 'unprotected');
      } else if (key.contains('protected')) {
        add(day, Category.sex, 'protected');
      } else if (key.contains('drive')) {
        extra(day, 'sex drive ${_words(sub.replaceAll(RegExp('drive', caseSensitive: false), ''))}');
      }
      return;
    }
    if (key.endsWith('drive')) {
      extra(day, 'sex drive ${_words(sub.substring(0, sub.length - 5))}');
      return;
    }
    if (const {'weight', 'water', 'steps', 'sleep'}.contains(category)) {
      skipped++; // Not something Lil Dipper tracks.
      return;
    }
    // A symptom, mood or anything else with no matching option: keep the words.
    if (sub.isNotEmpty) {
      extra(day, _words(sub));
    } else {
      skipped++;
    }
  }

  /// Subcategory (normalised) to category and option; a null option means
  /// "read, nothing to log" (e.g. "everything is fine").
  static const Map<String, (Category, String?)> _bySubcategory = {
    // Symptoms
    'cramps': (Category.symptom, 'cramps'),
    'drawingpain': (Category.symptom, 'cramps'),
    'lowerabdominalpain': (Category.symptom, 'cramps'),
    'abdominalcramps': (Category.symptom, 'cramps'),
    'headache': (Category.symptom, 'headache'),
    'migraine': (Category.symptom, 'headache'),
    'bloating': (Category.symptom, 'bloating'),
    'tenderbreasts': (Category.symptom, 'tender_breasts'),
    'breasttenderness': (Category.symptom, 'tender_breasts'),
    'acne': (Category.symptom, 'acne'),
    'backache': (Category.symptom, 'backache'),
    'backpain': (Category.symptom, 'backache'),
    'lowerbackpain': (Category.symptom, 'backache'),
    'fatigue': (Category.symptom, 'fatigue'),
    'tiredness': (Category.symptom, 'fatigue'),
    'nausea': (Category.symptom, 'nausea'),
    'cravings': (Category.symptom, 'cravings'),
    'everythingfine': (Category.symptom, null),
    'fine': (Category.symptom, null),
    // Moods
    'calm': (Category.mood, 'calm'),
    'happy': (Category.mood, 'happy'),
    'energetic': (Category.mood, 'energetic'),
    'sad': (Category.mood, 'sad'),
    'anxious': (Category.mood, 'anxious'),
    'irritated': (Category.mood, 'irritable'),
    'irritable': (Category.mood, 'irritable'),
    'swings': (Category.mood, 'mood_swings'),
    'moodswings': (Category.mood, 'mood_swings'),
    // Discharge
    'dry': (Category.discharge, 'none'),
    'nodischarge': (Category.discharge, 'none'),
    'sticky': (Category.discharge, 'sticky'),
    'creamy': (Category.discharge, 'creamy'),
    'watery': (Category.discharge, 'watery'),
    'eggwhite': (Category.discharge, 'egg_white'),
    'clumpywhite': (Category.discharge, 'unusual'),
    'unusual': (Category.discharge, 'unusual'),
    'atypical': (Category.discharge, 'unusual'),
    'gray': (Category.discharge, 'unusual'),
    'grey': (Category.discharge, 'unusual'),
    // Sex
    'sexprotected': (Category.sex, 'protected'),
    'protectedsex': (Category.sex, 'protected'),
    'sexunprotected': (Category.sex, 'unprotected'),
    'unprotectedsex': (Category.sex, 'unprotected'),
    'sexnone': (Category.sex, null),
    'didnthavesex': (Category.sex, null),
  };

  static String? _flow(Object? v) {
    if (v is num) {
      return switch (v.round()) { 0 => 'spotting', 1 => 'light', 2 => 'medium', 3 => 'heavy', _ => null };
    }
    final k = _norm(v);
    if (const {'0', '1', '2', '3'}.contains(k)) return _flow(int.parse(k));
    if (k.contains('spot')) return 'spotting';
    if (k.contains('light')) return 'light';
    if (k.contains('medium') || k.contains('moderate')) return 'medium';
    if (k.contains('heavy')) return 'heavy';
    return null;
  }

  /// A basal temperature in Celsius; Fahrenheit readings are converted.
  static double? _celsius(Object? v) {
    final t = v is num ? v.toDouble() : double.tryParse(v.toString().replaceAll(',', '.'));
    if (t == null) return null;
    final c = t > 50 ? (t - 32) * 5 / 9 : t;
    return c >= minTemperatureC && c <= maxTemperatureC ? c : null;
  }

  static String _norm(Object? v) => (v ?? '').toString().toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');

  /// Flo names whose spelling doesn't split into words cleanly.
  static const _labels = {'veryselfcritical': 'very self-critical', 'pms': 'PMS'};

  /// "LowerAbdominalPain" or "very_self_critical" to "lower abdominal pain".
  static String _words(String s) => _labels[_norm(s)] ?? s
      .replaceAllMapped(RegExp(r'([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}')
      .replaceAll(RegExp(r'[_\-]+'), ' ')
      .trim()
      .toLowerCase();
}
