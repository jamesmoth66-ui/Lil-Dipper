import 'dart:convert';

import 'package:drift/drift.dart';

import '../core/local_date.dart';
import '../domain/categories.dart';
import '../domain/lockout.dart';
import '../domain/period_ranges.dart';
import '../domain/pill.dart';
import 'database.dart';

class PeriodRepository {
  PeriodRepository(this._db);
  final AppDatabase _db;

  /// Active period days grouped into ranges of consecutive days. A range's id
  /// is the record id of its first day.
  Stream<List<PeriodRange>> watchAll() {
    final q = _db.select(_db.periodDays)
      ..where((t) => t.deleted.equals(false))
      ..orderBy([(t) => OrderingTerm(expression: t.day)]);
    return q.watch().map(rangesFromDays);
  }

  /// Every period range, read once (for exports).
  Future<List<PeriodRange>> all() => watchAll().first;

  static List<PeriodRange> rangesFromDays(List<PeriodDayRow> rows) {
    final out = <PeriodRange>[];
    PeriodDayRow? first;
    PeriodDayRow? last;
    for (final r in rows) {
      if (last != null && r.day == last.day + 1) {
        last = r;
        continue;
      }
      if (first != null) out.add(_range(first, last!));
      first = last = r;
    }
    if (first != null) out.add(_range(first, last!));
    return out;
  }

  static PeriodRange _range(PeriodDayRow a, PeriodDayRow b) =>
      PeriodRange(id: a.id, start: LocalDate.fromEpochDay(a.day), end: LocalDate.fromEpochDay(b.day));

  Future<void> toggleDay(LocalDate day) => _db.transaction(() async {
    final row = await _row(day);
    await _set(day, row == null || row.deleted, row);
  });

  Future<void> markDay(LocalDate day) => _db.transaction(() async {
    final row = await _row(day);
    if (row == null || row.deleted) await _set(day, true, row);
  });

  Future<void> addRange(LocalDate start, LocalDate end) => _db.transaction(() async {
    for (var d = start; !d.isAfter(end); d = d.addDays(1)) {
      final row = await _row(d);
      if (row == null || row.deleted) await _set(d, true, row);
    }
  });

  Future<PeriodDayRow?> _row(LocalDate day) =>
      (_db.select(_db.periodDays)..where((t) => t.day.equals(day.epochDay))).getSingleOrNull();

  Future<void> _set(LocalDate day, bool active, PeriodDayRow? existing) async {
    final hlc = _db.tick();
    final id = existing?.id ?? _db.recordId('period_day|${day.epochDay}');
    await _db
        .into(_db.periodDays)
        .insertOnConflictUpdate(
          PeriodDaysCompanion.insert(id: id, day: day.epochDay, hlc: hlc.toString(), deleted: Value(!active)),
        );
    await _db.enqueue(RecordKind.periodDay, id, hlc);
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

  /// Two devices can each log a different value for a single-choice
  /// category (a temperature, a flow level) on the same day, and sync keeps
  /// both rows. Reads keep only the one written last; the next edit of that
  /// day removes the other.
  static List<EntryRow> _latestSingles(List<EntryRow> rows) {
    final newest = <(int, String), EntryRow>{};
    final out = <EntryRow>[];
    for (final r in rows) {
      final c = Category.byKey(r.category);
      if (c == null || !c.single || c == Category.note) {
        out.add(r);
        continue;
      }
      final key = (r.day, r.category);
      final kept = newest[key];
      if (kept == null || _newer(r, kept)) newest[key] = r;
    }
    return [...out, ...newest.values];
  }

  /// By HLC (fixed-width text, so it sorts as text), then edit time, then
  /// value so every device picks the same row.
  static bool _newer(EntryRow a, EntryRow b) {
    final h = (a.hlc ?? '').compareTo(b.hlc ?? '');
    if (h != 0) return h > 0;
    final t = a.updatedAt.compareTo(b.updatedAt);
    if (t != 0) return t > 0;
    return a.value.compareTo(b.value) > 0;
  }

  Stream<DayLog> watchDay(LocalDate day) {
    final q = _active()..where((t) => t.day.equals(day.epochDay));
    return q.watch().map((rows) {
      final values = <Category, Set<String>>{};
      String? note;
      for (final r in _latestSingles(rows)) {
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

  /// Everything logged, read once (for exports): values and notes by epoch day.
  Future<({Map<int, Map<Category, Set<String>>> values, Map<int, String> notes})> everything() async {
    final values = <int, Map<Category, Set<String>>>{};
    final notes = <int, String>{};
    for (final r in _latestSingles(await _active().get())) {
      final c = Category.byKey(r.category);
      if (c == null) continue;
      if (c == Category.note) {
        if ((r.extras ?? '').isNotEmpty) notes[r.day] = r.extras!;
      } else {
        (values[r.day] ??= {}).putIfAbsent(c, () => {}).add(r.value);
      }
    }
    return (values: values, notes: notes);
  }

  /// Logged values per epoch day in [from, to], notes excluded.
  Stream<Map<int, Map<Category, Set<String>>>> watchRange(LocalDate from, LocalDate to) {
    final q = _active()
      ..where((t) => t.day.isBetweenValues(from.epochDay, to.epochDay) & t.category.equals(Category.note.name).not());
    return q.watch().map((rows) {
      final out = <int, Map<Category, Set<String>>>{};
      for (final r in _latestSingles(rows)) {
        final c = Category.byKey(r.category);
        if (c == null) continue;
        (out[r.day] ??= {}).putIfAbsent(c, () => {}).add(r.value);
      }
      return out;
    });
  }

  /// Epoch days in [from, to] that have at least one entry. A daily pill
  /// doesn't count, or every day of a pack would look logged.
  Stream<Set<int>> watchDaysWithEntries(LocalDate from, LocalDate to) {
    final q = _active()
      ..where((t) => t.day.isBetweenValues(from.epochDay, to.epochDay) & t.category.equals(Category.pill.name).not());
    return q.watch().map((rows) => {for (final r in rows) r.day});
  }

  /// Days with the given [category] and [value] logged, e.g. positive LH tests.
  Stream<List<LocalDate>> watchDaysWith(Category category, String value) {
    final q = _active()
      ..where((t) => t.category.equals(category.name) & t.value.equals(value))
      ..orderBy([(t) => OrderingTerm(expression: t.day)]);
    return q.watch().map((rows) => [for (final r in rows) LocalDate.fromEpochDay(r.day)]);
  }

  /// Replaces the values logged for [category] on [day]. Rows are keyed by
  /// (day, category, value): removing and re-adding a value reuses its row.
  Future<void> setValues(LocalDate day, Category category, Set<String> values) => _db.transaction(() async {
    final rows = await (_db.select(
      _db.entries,
    )..where((t) => t.day.equals(day.epochDay) & t.category.equals(category.name))).get();
    final byValue = {for (final r in rows) r.value: r};
    for (final r in rows) {
      final active = r.deletedAt == null;
      if (active && !values.contains(r.value)) await _write(r, deleted: true);
      if (!active && values.contains(r.value)) await _write(r, deleted: false);
    }
    for (final v in values.where((v) => !byValue.containsKey(v))) {
      await _insert(day, category, v);
    }
  });

  /// Sets the day's note; empty text removes it.
  Future<void> setNote(LocalDate day, String text) => _db.transaction(() async {
    final trimmed = text.trim();
    final row =
        await (_db.select(_db.entries)..where(
              (t) => t.day.equals(day.epochDay) & t.category.equals(Category.note.name) & t.value.equals(_noteValue),
            ))
            .getSingleOrNull();
    if (row == null) {
      if (trimmed.isNotEmpty) await _insert(day, Category.note, _noteValue, extras: trimmed);
      return;
    }
    if (trimmed.isEmpty) {
      if (row.deletedAt == null) await _write(row, deleted: true);
    } else if (row.deletedAt != null || row.extras != trimmed) {
      await _write(row, deleted: false, extras: Value(trimmed));
    }
  });

  static const _noteValue = 'text';

  Future<void> _insert(LocalDate day, Category category, String value, {String? extras}) async {
    final now = DateTime.now();
    final hlc = _db.tick();
    final id = _db.recordId('entry|${day.epochDay}|${category.name}|$value');
    await _db
        .into(_db.entries)
        .insert(
          EntriesCompanion.insert(
            id: id,
            day: day.epochDay,
            category: category.name,
            value: value,
            extras: Value(extras),
            createdAt: now,
            updatedAt: now,
            hlc: Value(hlc.toString()),
          ),
        );
    await _db.enqueue(RecordKind.entry, id, hlc);
  }

  Future<void> _write(EntryRow r, {required bool deleted, Value<String?> extras = const Value.absent()}) async {
    final now = DateTime.now();
    final hlc = _db.tick();
    await (_db.update(_db.entries)..where((t) => t.id.equals(r.id))).write(
      EntriesCompanion(
        deletedAt: Value(deleted ? now : null),
        updatedAt: Value(now),
        extras: extras,
        hlc: Value(hlc.toString()),
      ),
    );
    await _db.enqueue(RecordKind.entry, r.id, hlc);
  }
}

enum Goal { track, conceive, avoid }

/// Light or dark colours, or follow the phone's own setting.
enum Appearance { system, light, dark }

class AppSettings {
  const AppSettings(this._map);
  final Map<String, String> _map;

  bool get onboarded => _map['onboarded'] == 'true';
  int get cycleLength => int.tryParse(_map['cycle_length'] ?? '') ?? 28;
  int get periodLength => int.tryParse(_map['period_length'] ?? '') ?? 5;
  Goal get goal => Goal.values.asNameMap()[_map['goal']] ?? Goal.track;

  /// Per device: a phone can stay dark while a tablet is light.
  Appearance get appearance => Appearance.values.asNameMap()[_map['device_appearance']] ?? Appearance.system;

  bool _flag(String key) => _map[key] == 'true';

  /// The user's own tags, oldest first. Stored as JSON; anything malformed
  /// is skipped rather than breaking the app. The limits the tag editor
  /// enforces are applied here too, as the value can arrive by sync.
  List<CustomTag> get customTags {
    try {
      final raw = jsonDecode(_map['custom_tags'] ?? '[]');
      if (raw is! List) return const [];
      final out = <CustomTag>[];
      final ids = <String>{};
      for (final t in raw) {
        if (out.length >= CustomTag.maxCount) break;
        if (t is! Map || t['id'] is! String || t['label'] is! String) continue;
        final id = t['id'] as String;
        final runes = (t['label'] as String).trim().runes;
        final label = String.fromCharCodes(runes.take(CustomTag.maxLength)).trim();
        if (id.isEmpty || id.length > 64 || label.isEmpty || !ids.add(id)) continue;
        out.add(CustomTag(id, label));
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Map<String, String> get tagLabels => {for (final t in customTags) t.id: t.label};

  /// The user's pill pack, or null when pill tracking is off.
  PillPack? get pillPack =>
      PillPack.tryParse(_map['pill_pack_start'], _map['pill_active_days'], _map['pill_free_days']);

  /// Temperature unit: 'f' for Fahrenheit, anything else Celsius.
  bool get fahrenheit => _map['temp_unit'] == 'f';
  Set<String> _list(String key) => {...?_map[key]?.split('|').where((s) => s.isNotEmpty)};

  /// Phase cards marked "Not for me" / "Useful" (ids: `kind:title`).
  Set<String> get hiddenCards => _list('cards_hidden');
  Set<String> get likedCards => _list('cards_liked');

  /// The day "Not yet" was tapped on the late-period card; the card stays
  /// hidden for the rest of that day, also after the app is reopened.
  LocalDate? get lateDismissedOn => switch (int.tryParse(_map['late_dismissed_on'] ?? '')) {
    final d? => LocalDate.fromEpochDay(d),
    null => null,
  };
  ReminderTime _time(String key, ReminderTime fallback) => ReminderTime.tryParse(_map[key]) ?? fallback;

  // Reminders
  bool get remindPeriod => _flag('remind_period');
  int get remindPeriodDaysBefore => int.tryParse(_map['remind_period_days'] ?? '') ?? 2;
  ReminderTime get remindPeriodTime => _time('remind_period_time', const ReminderTime(9, 0));
  bool get remindPill => _flag('remind_pill');
  ReminderTime get remindPillTime => _time('remind_pill_time', const ReminderTime(21, 0));
  bool get remindLog => _flag('remind_log');
  ReminderTime get remindLogTime => _time('remind_log_time', const ReminderTime(20, 0));

  // App lock (device-only, never exported)
  bool get lockEnabled => _flag('lock_enabled') && lockPinHash != null;
  bool get lockBiometric => _flag('lock_biometric');
  String? get lockPinHash => _map['lock_pin_hash'];
  String? get lockSalt => _map['lock_salt'];
}

/// A wall-clock time of day, stored as `HH:MM`.
class ReminderTime {
  const ReminderTime(this.hour, this.minute);
  final int hour;
  final int minute;

  static ReminderTime? tryParse(String? s) {
    final parts = s?.split(':');
    if (parts == null || parts.length != 2) return null;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) return null;
    return ReminderTime(h, m);
  }

  @override
  String toString() => '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  @override
  bool operator ==(Object other) => other is ReminderTime && other.hour == hour && other.minute == minute;

  @override
  int get hashCode => Object.hash(hour, minute);
}

class SettingsRepository {
  SettingsRepository(this._db);
  final AppDatabase _db;

  Stream<AppSettings> watch() =>
      _db.select(_db.settings).watch().map((rows) => AppSettings({for (final r in rows) r.key: r.value}));

  Future<void> remove(Iterable<String> keys) => (_db.delete(_db.settings)..where((t) => t.key.isIn(keys))).go();

  /// Setting keys that stay on this device: never synced or exported.
  static bool isDeviceOnly(String key) => key.startsWith('lock_') || key.startsWith('device_');

  Future<void> setAll(Map<String, String> values) => _db.transaction(() async {
    for (final e in values.entries) {
      final hlc = _db.tick();
      await _db
          .into(_db.settings)
          .insert(
            SettingsCompanion.insert(key: e.key, value: e.value, hlc: Value(hlc.toString())),
            mode: InsertMode.insertOrReplace,
          );
      if (!isDeviceOnly(e.key)) await _db.enqueue(RecordKind.setting, e.key, hlc);
    }
  });
}

/// Wrong-PIN count and block time, stored in device-local metadata so a
/// restart doesn't reset them. Never synced or exported.
class LockoutStore {
  LockoutStore(this._db);
  final AppDatabase _db;

  static const _failures = 'lock_failures';
  static const _until = 'lock_blocked_until';

  Future<({int failures, DateTime? blockedUntil})> load() async {
    final rows = await (_db.select(_db.localMeta)..where((t) => t.key.isIn([_failures, _until]))).get();
    final m = {for (final r in rows) r.key: r.value};
    final until = int.tryParse(m[_until] ?? '');
    return (
      failures: int.tryParse(m[_failures] ?? '') ?? 0,
      blockedUntil: until == null ? null : DateTime.fromMillisecondsSinceEpoch(until),
    );
  }

  /// Records a wrong PIN at [now]; returns when entry is allowed again.
  Future<DateTime?> recordFailure(DateTime now) async {
    final failures = (await load()).failures + 1;
    final delay = Lockout.delayAfter(failures);
    final until = delay == Duration.zero ? null : now.add(delay);
    await _db.batch((b) {
      b.insert(
        _db.localMeta,
        LocalMetaCompanion.insert(key: _failures, value: '$failures'),
        mode: InsertMode.insertOrReplace,
      );
      if (until != null) {
        b.insert(
          _db.localMeta,
          LocalMetaCompanion.insert(key: _until, value: '${until.millisecondsSinceEpoch}'),
          mode: InsertMode.insertOrReplace,
        );
      }
    });
    return until;
  }

  Future<void> reset() => (_db.delete(_db.localMeta)..where((t) => t.key.isIn([_failures, _until]))).go();
}
