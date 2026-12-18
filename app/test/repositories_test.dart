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
}
