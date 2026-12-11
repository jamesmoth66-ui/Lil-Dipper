import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/core/hlc.dart';
import 'package:lil_dipper/core/local_date.dart';
import 'package:lil_dipper/data/database.dart';
import 'package:lil_dipper/data/repositories.dart';
import 'package:lil_dipper/domain/categories.dart';
import 'package:sqlite3/sqlite3.dart';

/// A database exactly as app 0.1 (schema v1) left it.
Database v1Database(LocalDate day) {
  final db = sqlite3.openInMemory();
  db.execute('''
    CREATE TABLE periods (id TEXT NOT NULL, start_day INTEGER NOT NULL, end_day INTEGER NOT NULL,
      created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, deleted_at INTEGER NULL,
      PRIMARY KEY (id));
    CREATE TABLE entries (id TEXT NOT NULL, day INTEGER NOT NULL, category TEXT NOT NULL,
      value TEXT NOT NULL, amount REAL NULL, extras TEXT NULL, created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL, deleted_at INTEGER NULL, PRIMARY KEY (id));
    CREATE TABLE settings (key TEXT NOT NULL, value TEXT NOT NULL, PRIMARY KEY (key));
    CREATE INDEX entries_day ON entries (day);
    PRAGMA user_version = 1;
  ''');
  final d = day.epochDay;
  db.execute('INSERT INTO periods VALUES (?,?,?,?,?,NULL)', ['p1', d, d + 4, 100, 200]);
  db.execute('INSERT INTO periods VALUES (?,?,?,?,?,NULL)', ['p2', d + 28, d + 30, 300, 400]);
  db.execute('INSERT INTO periods VALUES (?,?,?,?,?,?)', ['p0', d - 40, d - 36, 1, 2, 3]);
  // v1 churn: cramps toggled off and on leaves a tombstone plus a live row.
  db.execute("INSERT INTO entries VALUES ('a',?,'symptom','cramps',NULL,NULL,10,20,20)", [d]);
  db.execute("INSERT INTO entries VALUES ('b',?,'symptom','cramps',NULL,NULL,30,30,NULL)", [d]);
  db.execute("INSERT INTO entries VALUES ('c',?,'symptom','acne',NULL,NULL,10,10,15)", [d]);
  db.execute("INSERT INTO entries VALUES ('d',?,'symptom','acne',NULL,NULL,10,40,41)", [d]);
  // Notes: an old replaced note and the current one.
  db.execute("INSERT INTO entries VALUES ('n1',?,'note','text',NULL,'old',10,50,50)", [d]);
  db.execute("INSERT INTO entries VALUES ('n2',?,'note','text',NULL,'current',50,50,NULL)", [d]);
  db.execute("INSERT INTO settings VALUES ('cycle_length','31'), ('lock_pin_hash','h')");
  return db;
}

void main() {
  final day = LocalDate(2026, 1, 5);

  test('v1 database migrates to v2 without losing data', () async {
    final raw = v1Database(day);
    final db = AppDatabase(NativeDatabase.opened(raw));
    addTearDown(db.close);

    final ranges = await PeriodRepository(db).watchAll().first;
    expect(ranges.map((r) => (r.start, r.lengthDays)), [(day, 5), (day.addDays(28), 3)]);

    final log = await EntryRepository(db).watchDay(day).first;
    expect(log.of(Category.symptom), {'cramps'});
    expect(log.note, 'current');

    final entries = await db.select(db.entries).get();
    expect(entries, hasLength(3), reason: 'one row per (day, category, value)');
    expect(entries.every((e) => e.hlc != null), isTrue);
    expect(entries.firstWhere((e) => e.value == 'acne').id, 'd', reason: 'latest tombstone kept');

    final settings = {for (final s in await db.select(db.settings).get()) s.key: s};
    expect(settings['cycle_length']!.value, '31');
    expect(settings['lock_pin_hash']!.value, 'h');

    // The old table is untouched as a safety net.
    expect(await db.select(db.periods).get(), hasLength(3));
  });

  test('after migration, edits get newer clocks and reuse rows', () async {
    final db = AppDatabase(NativeDatabase.opened(v1Database(day)));
    addTearDown(db.close);
    final repo = EntryRepository(db);
    final before = Hlc.parse((await db.select(db.entries).get()).first.hlc!);

    await repo.setValues(day, Category.symptom, {'cramps', 'acne'});
    final rows = await db.select(db.entries).get();
    expect(rows, hasLength(3), reason: 'acne re-used its tombstone row');
    final acne = rows.firstWhere((e) => e.value == 'acne');
    expect(acne.deletedAt, isNull);
    expect(Hlc.parse(acne.hlc!) > before, isTrue);

    final queued = await db.select(db.outbox).get();
    expect(queued.map((o) => o.recordId), contains(acne.id));
  });

  test('fresh install creates schema v2 and keyed entries', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = EntryRepository(db);
    for (var i = 0; i < 5; i++) {
      await repo.setValues(day, Category.mood, i.isEven ? {'calm'} : {});
    }
    expect(await db.select(db.entries).get(), hasLength(1), reason: 'no tombstone churn');
    expect(db.schemaVersion, 2);
  });
}
