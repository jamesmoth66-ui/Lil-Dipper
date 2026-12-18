import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/core/local_date.dart';
import 'package:lil_dipper/data/database.dart';
import 'package:lil_dipper/data/repositories.dart';
import 'package:lil_dipper/domain/categories.dart';

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  final day = LocalDate(2026, 3, 10);

  test('period toggling persists ranges and soft-deletes', () async {
    final repo = PeriodRepository(db);
    await repo.addRange(day, day.addDays(4));
    expect((await repo.watchAll().first).single.lengthDays, 5);

    await repo.toggleDay(day.addDays(2)); // split
    final split = await repo.watchAll().first;
    expect(split.map((r) => r.lengthDays), [2, 2]);

    await repo.toggleDay(day.addDays(2)); // bridge back
    final merged = await repo.watchAll().first;
    expect(merged.single.lengthDays, 5);
    expect(merged.single.id, split.first.id);
  });

  test('entries replace per category and notes', () async {
    final repo = EntryRepository(db);
    await repo.setValues(day, Category.symptom, {'cramps', 'acne'});
    await repo.setValues(day, Category.symptom, {'cramps'});
    await repo.setNote(day, '  hello ');

    final log = await repo.watchDay(day).first;
    expect(log.of(Category.symptom), {'cramps'});
    expect(log.note, 'hello');
    expect(await repo.watchDaysWithEntries(day, day).first, {day.epochDay});
  });

  test('settings defaults and overrides', () async {
    final repo = SettingsRepository(db);
    expect((await repo.watch().first).cycleLength, 28);
    await repo.setAll({'cycle_length': '31', 'onboarded': 'true', 'goal': 'conceive'});
    final s = await repo.watch().first;
    expect([s.cycleLength, s.onboarded, s.goal], [31, true, Goal.conceive]);
  });

  test('a pill alone does not mark a day as logged', () async {
    final repo = EntryRepository(db);
    await repo.setValues(day, Category.pill, {'taken'});
    expect(await repo.watchDaysWith(Category.pill, 'taken').first, [day]);
    expect(await repo.watchDaysWithEntries(day, day).first, isEmpty);
    await repo.setValues(day, Category.mood, {'happy'});
    expect(await repo.watchDaysWithEntries(day, day).first, {day.epochDay});
  });

  test('everything() reads all values and notes once, skipping removed ones', () async {
    final repo = EntryRepository(db);
    await repo.setValues(day, Category.symptom, {'cramps', 'acne'});
    await repo.setValues(day, Category.symptom, {'cramps'});
    await repo.setNote(day, 'Hello');
    await repo.setNote(day.addDays(1), 'Gone');
    await repo.setNote(day.addDays(1), '');
    await PeriodRepository(db).addRange(day, day.addDays(2));
    final all = await repo.everything();
    expect(all.values.keys, [day.epochDay]);
    expect(all.values[day.epochDay]![Category.symptom], {'cramps'});
    expect(all.notes, {day.epochDay: 'Hello'});
    final periods = await PeriodRepository(db).all();
    expect((periods.single.start, periods.single.end), (day, day.addDays(2)));
  });

  test('turning pill tracking off is a synced settings change', () async {
    final repo = SettingsRepository(db);
    await repo.setAll({'pill_pack_start': '2026-03-01', 'pill_active_days': '21', 'pill_free_days': '7'});
    expect((await repo.watch().first).pillPack, isNotNull);
    Future<String> queued() async =>
        (await (db.select(db.outbox)..where((t) => t.recordId.equals('pill_pack_start'))).getSingle()).hlc;
    final before = await queued();
    await repo.setAll({'pill_pack_start': '', 'pill_active_days': '', 'pill_free_days': ''});
    expect((await repo.watch().first).pillPack, isNull);
    expect(await queued(), isNot(before), reason: 'queued again for sync');
  });

  test('two devices log different single values: reads keep the newest, the next edit tidies', () async {
    final repo = EntryRepository(db);
    final t = DateTime(2026, 3, 10, 8);
    Future<void> synced(String id, Category c, String value, String hlc) => db.into(db.entries).insert(
          EntriesCompanion.insert(
            id: id,
            day: day.epochDay,
            category: c.name,
            value: value,
            createdAt: t,
            updatedAt: t,
            hlc: Value(hlc),
          ),
        );
    await synced('a', Category.temperature, '36.50', '000001765000000-00000-phone');
    await synced('b', Category.temperature, '36.70', '000001765000500-00000-tablet');
    await synced('c', Category.symptom, 'cramps', '000001765000000-00000-phone');
    await synced('d', Category.symptom, 'acne', '000001765000500-00000-tablet');

    expect((await repo.watchDay(day).first).of(Category.temperature), {'36.70'});
    // Multi-choice categories keep both.
    expect((await repo.watchDay(day).first).of(Category.symptom), {'cramps', 'acne'});
    expect((await repo.watchRange(day, day).first)[day.epochDay]![Category.temperature], {'36.70'});
    expect((await repo.everything()).values[day.epochDay]![Category.temperature], {'36.70'});

    await repo.setValues(day, Category.temperature, {'36.70'});
    final active = await (db.select(db.entries)
          ..where((e) => e.category.equals(Category.temperature.name) & e.deletedAt.isNull()))
        .get();
    expect(active.map((e) => e.value), ['36.70']);
  });
}
