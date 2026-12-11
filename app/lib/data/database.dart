import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../core/hlc.dart';
import 'secret_store.dart' show randomSecret;

part 'database.g.dart';

/// v1 period ranges. Superseded by [PeriodDays] in schema v2; kept read-only
/// as a safety net for existing installs and never written any more.
@DataClassName('PeriodRow')
class Periods extends Table {
  TextColumn get id => text()();
  IntColumn get startDay => integer()();
  IntColumn get endDay => integer()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// One row per day marked as a period day (schema v2). Ranges are derived on
/// read, so two devices marking different days merge cleanly.
@DataClassName('PeriodDayRow')
class PeriodDays extends Table {
  TextColumn get id => text()();
  IntColumn get day => integer().unique()();
  TextColumn get hlc => text()();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Every logged item: one row per (day, category, value). Notes use the
/// value `text` and keep the text in [extras].
@DataClassName('EntryRow')
@TableIndex(name: 'entries_day', columns: {#day})
@TableIndex(name: 'entries_key', columns: {#day, #category, #value}, unique: true)
class Entries extends Table {
  TextColumn get id => text()();
  IntColumn get day => integer()();
  TextColumn get category => text()();
  TextColumn get value => text()();
  RealColumn get amount => real().nullable()();
  TextColumn get extras => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('SettingRow')
class Settings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {key};
}

/// Records changed locally that a sync engine still has to push. Local only.
@DataClassName('OutboxRow')
class Outbox extends Table {
  TextColumn get kind => text()();
  TextColumn get recordId => text()();
  TextColumn get hlc => text()();

  @override
  Set<Column> get primaryKey => {kind, recordId};
}

/// Device-local values that are never synced or exported.
@DataClassName('LocalMetaRow')
class LocalMeta extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

abstract final class RecordKind {
  static const periodDay = 'period_day';
  static const entry = 'entry';
  static const setting = 'setting';
}

const _uuid = Uuid();

@DriftDatabase(tables: [Periods, PeriodDays, Entries, Settings, Outbox, LocalMeta])
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor);

  @override
  int get schemaVersion => 2;

  late HlcClock clock;
  late String _idSalt;

  /// Stable, unlinkable id for a record identified by [naturalKey].
  String recordId(String naturalKey) =>
      _uuid.v5(Namespace.url.value, 'lildipper:$_idSalt:$naturalKey');

  /// Next timestamp for a local write.
  Hlc tick() => clock.tick();

  /// Marks a record as changed locally. Call inside the write's transaction.
  Future<void> enqueue(String kind, String id, Hlc hlc) =>
      into(outbox).insert(
        OutboxCompanion.insert(kind: kind, recordId: id, hlc: hlc.toString()),
        mode: InsertMode.insertOrReplace,
      );

  Future<String> _meta(String key, String Function() create) async {
    final row = await (select(localMeta)..where((t) => t.key.equals(key))).getSingleOrNull();
    if (row != null) return row.value;
    final v = create();
    await into(localMeta).insert(LocalMetaCompanion.insert(key: key, value: v));
    return v;
  }

  Future<Hlc> _latestHlc(String node) async {
    final row = await customSelect(
      'SELECT max(h) AS h FROM ('
      ' SELECT max(hlc) AS h FROM period_days'
      ' UNION ALL SELECT max(hlc) FROM entries'
      ' UNION ALL SELECT max(hlc) FROM settings)',
    ).getSingle();
    final h = row.read<String?>('h');
    if (h == null) return Hlc.zero(node);
    final last = Hlc.parse(h);
    return Hlc(last.millis, last.counter, node);
  }

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) => m.createAll(),
        onUpgrade: (m, from, to) async {
          if (from < 2) await _migrateV1toV2(m);
        },
        beforeOpen: (details) async {
          final node = await _meta('device_node', () => randomSecret(6));
          _idSalt = await _meta('id_salt', randomSecret);
          clock = HlcClock(await _latestHlc(node));
        },
      );

  /// v1 → v2, in one transaction (drift runs migrations transactionally):
  /// period ranges become period days; rows get an HLC from `updatedAt`;
  /// duplicate (day, category, value) entries left by v1's soft-delete
  /// churn collapse to the most relevant row so the unique key can apply.
  Future<void> _migrateV1toV2(Migrator m) async {
    await m.createTable(periodDays);
    await m.createTable(outbox);
    await m.createTable(localMeta);
    await m.addColumn(entries, entries.hlc);
    await m.addColumn(settings, settings.hlc);

    final node = randomSecret(6);
    final salt = randomSecret();
    await into(localMeta).insert(LocalMetaCompanion.insert(key: 'device_node', value: node));
    await into(localMeta).insert(LocalMetaCompanion.insert(key: 'id_salt', value: salt));
    _idSalt = salt;
    String hlcOf(DateTime t) => Hlc.fromDateTime(t, node).toString();

    // Keep one row per key: active first, then most recently updated.
    await customStatement('''
      DELETE FROM entries WHERE id IN (
        SELECT id FROM (
          SELECT id, row_number() OVER (
            PARTITION BY day, category, value
            ORDER BY deleted_at IS NOT NULL, updated_at DESC, id
          ) AS rn FROM entries
        ) WHERE rn > 1
      )''');
    for (final e in await select(entries).get()) {
      await (update(entries)..where((t) => t.id.equals(e.id)))
          .write(EntriesCompanion(hlc: Value(hlcOf(e.updatedAt))));
    }
    await m.createIndex(Index('entries_key',
        'CREATE UNIQUE INDEX entries_key ON entries (day, category, value)'));

    final now = DateTime.now();
    await customStatement('UPDATE settings SET hlc = ?', [hlcOf(now)]);

    final days = <int, DateTime>{};
    for (final p in await (select(periods)..where((t) => t.deletedAt.isNull())).get()) {
      for (var d = p.startDay; d <= p.endDay; d++) {
        days[d] = p.updatedAt;
      }
    }
    for (final MapEntry(key: d, value: t) in days.entries) {
      await into(periodDays).insert(PeriodDaysCompanion.insert(
        id: recordId('period_day|$d'),
        day: d,
        hlc: hlcOf(t),
      ));
    }
  }
}
