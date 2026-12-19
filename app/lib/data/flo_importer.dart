import '../core/local_date.dart';
import '../domain/categories.dart';
import '../domain/flo_import.dart';
import 'database.dart';
import 'repositories.dart';

/// Merges a parsed Flo export into the app without overwriting anything:
/// period days are added, multi-choice items (symptoms, moods) are added to
/// what is logged, a single-choice item (flow, discharge…) is only set on a
/// day that has none, and note text is appended. Importing the same file
/// twice changes nothing the second time.
class FloImporter {
  FloImporter(this._db, this._periods, this._entries);
  final AppDatabase _db;
  final PeriodRepository _periods;
  final EntryRepository _entries;

  /// Returns how many items were added (period days count once each).
  Future<int> apply(FloExport flo) async {
    // Read with a stream query before the transaction, not inside it.
    final before = await _periods.all();
    return _db.transaction(() async {
      var added = 0;
      final existingDays = {
        for (final r in before)
          for (var d = r.start; !d.isAfter(r.end); d = d.addDays(1)) d.epochDay,
      };
      for (final p in flo.periods) {
        for (var d = p.start; !d.isAfter(p.end); d = d.addDays(1)) {
          if (existingDays.add(d.epochDay)) added++;
        }
        await _periods.addRange(p.start, p.end);
      }

      final have = await _entries.everything();
      for (final MapEntry(key: day, value: byCategory) in flo.values.entries) {
        for (final MapEntry(key: c, value: imported) in byCategory.entries) {
          final current = have.values[day.epochDay]?[c] ?? const <String>{};
          final Set<String> next;
          if (c.single) {
            if (current.isNotEmpty) continue;
            next = {_pick(c, imported)};
          } else {
            next = {...current, ...imported};
          }
          if (next.length == current.length) continue;
          added += next.length - current.length;
          await _entries.setValues(day, c, next);
        }
      }

      for (final MapEntry(key: day, value: text) in flo.notes.entries) {
        final current = have.notes[day.epochDay] ?? '';
        if (current.contains(text)) continue;
        await _entries.setNote(day, current.isEmpty ? text : '$current\n\n$text');
        added++;
      }
      return added;
    });
  }

  /// One value for a single-choice category: the heaviest flow, else the
  /// option that comes first in the app's list.
  static String _pick(Category c, Set<String> values) {
    final order = [for (final o in categoryOptions[c] ?? const <CategoryOption>[]) o.key];
    final sorted = values.toList()
      ..sort((a, b) {
        final ia = order.indexOf(a), ib = order.indexOf(b);
        return (ia < 0 ? 999 : ia).compareTo(ib < 0 ? 999 : ib);
      });
    return c == Category.flow ? sorted.last : sorted.first;
  }
}

/// For callers that only have a [LocalDate] range to show.
String floRangeLabel(FloExport flo) {
  if (flo.periods.isEmpty) return '';
  String f(LocalDate d) => '${d.day}/${d.month}/${d.year}';
  return '${f(flo.periods.first.start)} to ${f(flo.periods.last.end)}';
}
