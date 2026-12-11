import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'database.g.dart';

/// Period ranges. Days are stored as epoch days (see `LocalDate`).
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

/// Every logged item: one row per (day, category, value).
@DataClassName('EntryRow')
@TableIndex(name: 'entries_day', columns: {#day})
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

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('SettingRow')
class Settings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

@DriftDatabase(tables: [Periods, Entries, Settings])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
      : super(executor ?? driftDatabase(name: 'lil_dipper'));

  @override
  int get schemaVersion => 1;
}
