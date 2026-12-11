import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/core/local_date.dart';
import 'package:lil_dipper/data/backup.dart';
import 'package:lil_dipper/data/database.dart';
import 'package:lil_dipper/data/repositories.dart';
import 'package:lil_dipper/domain/categories.dart';

void main() {
  late AppDatabase a;
  late AppDatabase b;
  setUp(() {
    a = AppDatabase(NativeDatabase.memory());
    b = AppDatabase(NativeDatabase.memory());
  });
  tearDown(() async {
    await a.close();
    await b.close();
  });

  final day = LocalDate(2026, 5, 1);

  test('round-trips data and keeps lock settings on the device', () async {
    await PeriodRepository(a).addRange(day, day.addDays(3));
    await EntryRepository(a).setValues(day, Category.symptom, {'cramps'});
    await EntryRepository(a).setNote(day, 'hello');
    await SettingsRepository(a).setAll({'cycle_length': '30', 'lock_pin_hash': 'secret'});

    final json = await BackupService(a).exportJson();
    expect(json, isNot(contains('secret')));
    expect(jsonDecode(json)['format'], BackupService.format);

    await SettingsRepository(b).setAll({'lock_pin_hash': 'mine', 'cycle_length': '25'});
    final summary = await BackupService(b).importJson(json);
    expect(summary.periods, 1);
    expect(summary.entries, 2);

    expect((await PeriodRepository(b).watchAll().first).single.lengthDays, 4);
    final log = await EntryRepository(b).watchDay(day).first;
    expect(log.of(Category.symptom), {'cramps'});
    expect(log.note, 'hello');
    final settings = {for (final s in await b.select(b.settings).get()) s.key: s.value};
    expect(settings['cycle_length'], '30');
    expect(settings['lock_pin_hash'], 'mine');
  });

  test('rejects files that are not backups and changes nothing', () async {
    await PeriodRepository(b).addRange(day, day);
    final svc = BackupService(b);
    await expectLater(svc.importJson('not json'), throwsFormatException);
    await expectLater(svc.importJson('{"app":"other"}'), throwsFormatException);
    await expectLater(
      svc.importJson('{"app":"lil_dipper","format":99}'),
      throwsFormatException,
    );
    await expectLater(
      svc.importJson('{"app":"lil_dipper","format":1,"periods":[{"id":1}]}'),
      throwsFormatException,
    );
    expect(await PeriodRepository(b).watchAll().first, hasLength(1));
  });
}
