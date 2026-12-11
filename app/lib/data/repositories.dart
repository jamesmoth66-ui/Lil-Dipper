import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../core/local_date.dart';
import '../domain/categories.dart';
import '../domain/period_ranges.dart';
import 'database.dart';

const _uuid = Uuid();

class PeriodRepository {
  PeriodRepository(this._db);
  final AppDatabase _db;

  Stream<List<PeriodRange>> watchAll() {
    final q = _db.select(_db.periods)
      ..where((t) => t.deletedAt.isNull())
      ..orderBy([(t) => OrderingTerm(expression: t.startDay)]);
    return q.watch().map((rows) => [
          for (final r in rows)
            PeriodRange(
              id: r.id,
              start: LocalDate.fromEpochDay(r.startDay),
              end: LocalDate.fromEpochDay(r.endDay),
            ),
        ]);
  }

  Future<List<PeriodRange>> _current() => watchAll().first;

  Future<void> toggleDay(LocalDate day) async =>
      _apply(PeriodRanges.toggle(await _current(), day));

  Future<void> markDay(LocalDate day) async =>
      _apply(PeriodRanges.mark(await _current(), day));

  Future<void> addRange(LocalDate start, LocalDate end) async {
    var ranges = await _current();
    for (var d = start; !d.isAfter(end); d = d.addDays(1)) {
      ranges = PeriodRanges.mark(ranges, d);
    }
    await _apply(ranges);
  }

  /// Writes [next] as the full set of active ranges: inserts new ones,
  /// updates changed ones and soft-deletes ranges that disappeared.
  Future<void> _apply(List<PeriodRange> next) async {
    final now = DateTime.now();
    await _db.transaction(() async {
      final existing = {for (final r in await _current()) r.id!: r};
      final keep = <String>{};
      for (final r in next) {
        if (r.id == null) {
          await _db.into(_db.periods).insert(PeriodsCompanion.insert(
                id: _uuid.v4(),
                startDay: r.start.epochDay,
                endDay: r.end.epochDay,
                createdAt: now,
                updatedAt: now,
              ));
          continue;
        }
        keep.add(r.id!);
        if (existing[r.id] != r) {
          await (_db.update(_db.periods)..where((t) => t.id.equals(r.id!))).write(
            PeriodsCompanion(
              startDay: Value(r.start.epochDay),
              endDay: Value(r.end.epochDay),
              updatedAt: Value(now),
            ),
          );
        }
      }
      for (final id in existing.keys.where((id) => !keep.contains(id))) {
        await (_db.update(_db.periods)..where((t) => t.id.equals(id))).write(
          PeriodsCompanion(deletedAt: Value(now), updatedAt: Value(now)),
        );
      }
    });
  }
}

/// What is logged for one day, by category.
class DayLog {
  const DayLog(this.values, this.note);
  final Map<Category, Set<String>> values;
  final String? note;

  Set<String> of(Category c) => values[c] ?? const {};
  bool get isEmpty => values.values.every((s) => s.isEmpty) && (note ?? '').isEmpty;
}

class EntryRepository {
  EntryRepository(this._db);
  final AppDatabase _db;

  SimpleSelectStatement<$EntriesTable, EntryRow> _active() =>
      _db.select(_db.entries)..where((t) => t.deletedAt.isNull());

  Stream<DayLog> watchDay(LocalDate day) {
    final q = _active()..where((t) => t.day.equals(day.epochDay));
    return q.watch().map((rows) {
      final values = <Category, Set<String>>{};
      String? note;
      for (final r in rows) {
        final c = Category.byKey(r.category);
        if (c == null) continue;
        if (c == Category.note) {
          note = r.extras;
        } else {
          values.putIfAbsent(c, () => {}).add(r.value);
        }
      }
      return DayLog(values, note);
    });
  }

  /// Epoch days in [from, to] that have at least one entry.
  Stream<Set<int>> watchDaysWithEntries(LocalDate from, LocalDate to) {
    final q = _active()
      ..where((t) => t.day.isBetweenValues(from.epochDay, to.epochDay));
    return q.watch().map((rows) => {for (final r in rows) r.day});
  }

  /// Days with the given [category] and [value] logged, e.g. positive LH tests.
  Stream<List<LocalDate>> watchDaysWith(Category category, String value) {
    final q = _active()
      ..where((t) => t.category.equals(category.name) & t.value.equals(value))
      ..orderBy([(t) => OrderingTerm(expression: t.day)]);
    return q.watch().map((rows) => [for (final r in rows) LocalDate.fromEpochDay(r.day)]);
  }

  /// Replaces the values logged for [category] on [day].
  Future<void> setValues(LocalDate day, Category category, Set<String> values) async {
    final now = DateTime.now();
    await _db.transaction(() async {
      final current = await (_active()
            ..where((t) => t.day.equals(day.epochDay) & t.category.equals(category.name)))
          .get();
      final have = {for (final r in current) r.value: r};
      for (final r in current.where((r) => !values.contains(r.value))) {
        await (_db.update(_db.entries)..where((t) => t.id.equals(r.id))).write(
          EntriesCompanion(deletedAt: Value(now), updatedAt: Value(now)),
        );
      }
      for (final v in values.where((v) => !have.containsKey(v))) {
        await _db.into(_db.entries).insert(EntriesCompanion.insert(
              id: _uuid.v4(),
              day: day.epochDay,
              category: category.name,
              value: v,
              createdAt: now,
              updatedAt: now,
            ));
      }
    });
  }

  Future<void> setNote(LocalDate day, String text) async {
    final now = DateTime.now();
    await _db.transaction(() async {
      await (_db.update(_db.entries)
            ..where((t) =>
                t.day.equals(day.epochDay) &
                t.category.equals(Category.note.name) &
                t.deletedAt.isNull()))
          .write(EntriesCompanion(deletedAt: Value(now), updatedAt: Value(now)));
      if (text.trim().isNotEmpty) {
        await _db.into(_db.entries).insert(EntriesCompanion.insert(
              id: _uuid.v4(),
              day: day.epochDay,
              category: Category.note.name,
              value: 'text',
              extras: Value(text.trim()),
              createdAt: now,
              updatedAt: now,
            ));
      }
    });
  }
}

enum Goal { track, conceive, avoid }

class AppSettings {
  const AppSettings(this._map);
  final Map<String, String> _map;

  bool get onboarded => _map['onboarded'] == 'true';
  int get cycleLength => int.tryParse(_map['cycle_length'] ?? '') ?? 28;
  int get periodLength => int.tryParse(_map['period_length'] ?? '') ?? 5;
  Goal get goal => Goal.values.asNameMap()[_map['goal']] ?? Goal.track;
}

class SettingsRepository {
  SettingsRepository(this._db);
  final AppDatabase _db;

  Stream<AppSettings> watch() => _db
      .select(_db.settings)
      .watch()
      .map((rows) => AppSettings({for (final r in rows) r.key: r.value}));

  Future<void> setAll(Map<String, String> values) => _db.batch((b) {
        for (final e in values.entries) {
          b.insert(
            _db.settings,
            SettingsCompanion.insert(key: e.key, value: e.value),
            mode: InsertMode.insertOrReplace,
          );
        }
      });
}
