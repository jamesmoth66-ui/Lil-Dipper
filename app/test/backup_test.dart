import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/core/local_date.dart';
import 'package:lil_dipper/data/backup.dart';
import 'package:lil_dipper/data/database.dart';
import 'package:lil_dipper/data/repositories.dart';
import 'package:lil_dipper/domain/categories.dart';

// Cheapest Argon2id cost the importer accepts, to keep tests fast.
BackupService svc(AppDatabase db) => BackupService(db, kdfMemoryKiB: 8192, kdfIterations: 1);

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
  const pass = 'willow by the water';

  test('encrypted round trip keeps data and leaves lock settings on the device', () async {
    await PeriodRepository(a).addRange(day, day.addDays(3));
    await EntryRepository(a).setValues(day, Category.symptom, {'cramps'});
    await EntryRepository(a).setNote(day, 'hello');
    await SettingsRepository(a).setAll({'cycle_length': '30', 'lock_pin_hash': 'secret'});

    final file = await svc(a).exportEncrypted(pass);
    expect(BackupService.isEncrypted(file), isTrue);
    for (final leak in ['secret', 'cramps', 'hello', 'cycle_length']) {
      expect(file, isNot(contains(leak)));
    }
    expect(jsonDecode(file)['format'], 2);

    await SettingsRepository(b).setAll({'lock_pin_hash': 'mine', 'cycle_length': '25'});
    await expectLater(svc(b).import(file), throwsA(isA<PassphraseRequired>()));
    final summary = await svc(b).import(file, passphrase: pass);
    expect(summary.periodDays, 4);
    expect(summary.entries, 2);

    expect((await PeriodRepository(b).watchAll().first).single.lengthDays, 4);
    final log = await EntryRepository(b).watchDay(day).first;
    expect(log.of(Category.symptom), {'cramps'});
    expect(log.note, 'hello');
    final settings = {for (final s in await b.select(b.settings).get()) s.key: s.value};
    expect(settings['cycle_length'], '30');
    expect(settings['lock_pin_hash'], 'mine');
  });

  test('wrong passphrase or tampered header is rejected and changes nothing', () async {
    await EntryRepository(a).setValues(day, Category.mood, {'calm'});
    final file = await svc(a).exportEncrypted(pass);
    await expectLater(svc(b).import(file, passphrase: 'not the passphrase'), throwsFormatException);

    final tampered = jsonDecode(file) as Map<String, dynamic>;
    (tampered['kdf'] as Map)['t'] = 2; // header is authenticated
    await expectLater(svc(b).import(jsonEncode(tampered), passphrase: pass), throwsFormatException);

    expect((await EntryRepository(b).watchDay(day).first).isEmpty, isTrue);
  });

  test('import merges: newer local changes are kept', () async {
    await EntryRepository(a).setValues(day, Category.symptom, {'cramps', 'acne'});
    final file = await svc(a).exportEncrypted(pass);

    await svc(b).import(file, passphrase: pass);
    // Edited on b after the backup was made: removing acne must survive a
    // second import of the same (older) backup.
    await EntryRepository(b).setValues(day, Category.symptom, {'cramps'});
    await EntryRepository(b).setValues(day.addDays(1), Category.mood, {'calm'});
    final again = await svc(b).import(file, passphrase: pass);
    expect(again.changed, 0);
    expect((await EntryRepository(b).watchDay(day).first).of(Category.symptom), {'cramps'});
    expect((await EntryRepository(b).watchDay(day.addDays(1)).first).of(Category.mood), {'calm'});
  });

  test('format 1 (plain JSON from app 0.1) still imports', () async {
    final v1 = jsonEncode({
      'app': 'lil_dipper',
      'format': 1,
      'exportedAt': '2026-05-10T10:00:00.000Z',
      'settings': {'cycle_length': '29', 'lock_pin_hash': 'x'},
      'periods': [
        {
          'id': 'p1', 'startDay': day.epochDay, 'endDay': day.epochDay + 2,
          'createdAt': '2026-05-01T08:00:00.000Z', 'updatedAt': '2026-05-03T08:00:00.000Z',
          'deletedAt': null,
        },
        {
          'id': 'p0', 'startDay': day.epochDay - 30, 'endDay': day.epochDay - 28,
          'createdAt': '2026-04-01T08:00:00.000Z', 'updatedAt': '2026-04-03T08:00:00.000Z',
          'deletedAt': '2026-04-04T08:00:00.000Z',
        },
      ],
      'entries': [
        {
          'id': 'e1', 'day': day.epochDay, 'category': 'symptom', 'value': 'cramps',
          'amount': null, 'extras': null, 'createdAt': '2026-05-01T08:00:00.000Z',
          'updatedAt': '2026-05-01T08:00:00.000Z', 'deletedAt': null,
        },
      ],
    });
    final s = await svc(b).import(v1);
    expect(s.periodDays, 3);
    expect((await PeriodRepository(b).watchAll().first).single.lengthDays, 3);
    expect((await EntryRepository(b).watchDay(day).first).of(Category.symptom), {'cramps'});
    final settings = {for (final r in await b.select(b.settings).get()) r.key: r.value};
    expect(settings['cycle_length'], '29');
    expect(settings.containsKey('lock_pin_hash'), isFalse);
  });

  test('rejects files that are not backups and changes nothing', () async {
    await PeriodRepository(b).addRange(day, day);
    final s = svc(b);
    await expectLater(s.import('not json'), throwsFormatException);
    await expectLater(s.import('{"app":"other"}'), throwsFormatException);
    await expectLater(s.import('{"app":"lil_dipper","format":99}'), throwsFormatException);
    await expectLater(
      s.import('{"app":"lil_dipper","format":1,"periods":[{"id":1}]}'),
      throwsFormatException,
    );
    expect(await PeriodRepository(b).watchAll().first, hasLength(1));
  });

  test('passphrases shorter than the minimum are refused', () {
    expect(() => svc(a).exportEncrypted('short'), throwsArgumentError);
  });
}
