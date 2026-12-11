import 'dart:math';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/core/local_date.dart';
import 'package:lil_dipper/data/database.dart';
import 'package:lil_dipper/data/repositories.dart';
import 'package:lil_dipper/domain/categories.dart';
import 'package:lil_dipper/sync/sync_crypto.dart';
import 'package:lil_dipper/sync/sync_engine.dart';
import 'package:lil_dipper/sync/transport.dart';

class Device {
  Device(MemoryServer server, Keyring keys, String name)
      : db = AppDatabase(NativeDatabase.memory()) {
    engine = SyncEngine(db, server.connect('user-1', deviceId: name), keys);
  }
  final AppDatabase db;
  late final SyncEngine engine;

  PeriodRepository get periods => PeriodRepository(db);
  EntryRepository get entries => EntryRepository(db);
  SettingsRepository get settings => SettingsRepository(db);

  /// Everything a user could see, in comparable form.
  Future<Map<String, Object>> state() async => {
        'periodDays': {
          for (final d in await (db.select(db.periodDays)..where((t) => t.deleted.equals(false))).get()) d.day,
        },
        'entries': {
          for (final e in await (db.select(db.entries)..where((t) => t.deletedAt.isNull())).get())
            '${e.day}|${e.category}|${e.value}|${e.extras}',
        },
        'settings': {
          for (final s in await db.select(db.settings).get())
            if (!SettingsRepository.isDeviceOnly(s.key)) s.key: s.value,
        },
      };
}

void main() {
  final day = LocalDate(2026, 6, 1);
  late MemoryServer server;
  late Keyring keys;
  late List<Device> devices;

  setUp(() {
    server = MemoryServer();
    keys = Keyring([AccountKeys.generate()]);
    devices = [for (final n in ['a', 'b', 'c']) Device(server, keys, n)];
  });
  tearDown(() async {
    for (final d in devices) {
      await d.db.close();
    }
  });

  Future<void> syncAll([int rounds = 2]) async {
    for (var i = 0; i < rounds; i++) {
      for (final d in devices) {
        await d.engine.sync();
      }
    }
  }

  test('a change on one device reaches the others, and the server sees no plaintext', () async {
    final [a, b, _] = devices;
    await a.periods.addRange(day, day.addDays(2));
    await a.entries.setValues(day, Category.symptom, {'cramps'});
    await a.entries.setNote(day, 'tired today');
    await a.settings.setAll({'cycle_length': '30', 'lock_pin_hash': 'never-synced'});
    final report = await a.engine.sync();
    expect(report.pushed, 3 + 2 + 1);

    for (final r in server.records['user-1']!.values) {
      final text = String.fromCharCodes(r.ciphertext);
      for (final leak in ['cramps', 'tired', 'cycle_length', 'never-synced', 'symptom']) {
        expect(text.contains(leak), isFalse);
      }
    }

    await b.engine.sync();
    expect(await b.state(), await a.state());
    final bSettings = {for (final s in await b.db.select(b.db.settings).get()) s.key: s.value};
    expect(bSettings.containsKey('lock_pin_hash'), isFalse);
    expect(await b.db.select(b.db.outbox).get(), isEmpty, reason: 'pulled rows are not re-queued');
  });

  test('the latest change wins on both sides, including deletes', () async {
    final [a, b, _] = devices;
    await a.entries.setValues(day, Category.mood, {'calm'});
    await syncAll();
    await b.entries.setValues(day, Category.mood, {}); // removed later on b
    await syncAll();
    expect((await a.entries.watchDay(day).first).of(Category.mood), isEmpty);
    expect(await a.state(), await b.state());
  });

  test('concurrent note edits keep both texts', () async {
    final [a, b, _] = devices;
    await a.entries.setNote(day, 'start');
    await syncAll();
    await a.entries.setNote(day, 'from the phone');
    await b.entries.setNote(day, 'from the laptop');
    await syncAll(3);
    final note = (await a.entries.watchDay(day).first).note!;
    expect(note, contains('from the phone'));
    expect(note, contains('from the laptop'));
    expect(note, contains(noteConflictSeparator.trim()));
    expect(await a.state(), await b.state());
  });

  test('interrupted push: nothing is lost and retrying converges', () async {
    final [a, b, _] = devices;
    await a.periods.markDay(day);
    server.offline = true;
    await expectLater(a.engine.sync(), throwsStateError);
    server.offline = false;
    expect(await a.db.select(a.db.outbox).get(), isNotEmpty);
    await syncAll();
    expect(await b.state(), await a.state());
  });

  test('server keeps the newer version when an older one arrives late', () async {
    final t = server.connect('user-1');
    RemoteRecord rec(String hlc, int keyId) => RemoteRecord(
        id: 'r1', hlc: hlc, keyId: keyId, nonce: randomBytes(24), ciphertext: randomBytes(32));
    await t.pushRecords([rec('000000000000002-00000-b', 1)]);
    await t.pushRecords([rec('000000000000001-00000-a', 1)]);
    expect((await t.pullRecords(0)).single.hlc, '000000000000002-00000-b');
    // Same version re-encrypted under a newer key replaces it (rotation).
    await t.pushRecords([rec('000000000000002-00000-b', 2)]);
    expect((await t.pullRecords(0)).single.keyId, 2);
  });

  test('a stale offline edit loses to a later edit made elsewhere', () async {
    final [a, b, c] = devices;
    await a.entries.setValues(day, Category.flow, {'light'}); // a, offline for now
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await b.entries.setValues(day, Category.flow, {'light'});
    await b.entries.setValues(day, Category.flow, {}); // later: removed
    await b.engine.sync();
    await a.engine.sync(); // a comes online afterwards
    await syncAll();
    expect((await c.entries.watchDay(day).first).of(Category.flow), isEmpty);
    expect(await c.state(), await a.state());
  });

  test('fuzz: random edits on three devices with random syncs and outages converge', () async {
    for (final seed in [1, 2, 3]) {
      final rng = Random(seed);
      for (var step = 0; step < 150; step++) {
        final d = devices[rng.nextInt(3)];
        final when = day.addDays(rng.nextInt(10));
        switch (rng.nextInt(7)) {
          case 0:
            await d.periods.toggleDay(when);
          case 1:
            await d.periods.addRange(when, when.addDays(rng.nextInt(4)));
          case 2:
            await d.entries.setValues(when, Category.symptom,
                {for (final s in ['cramps', 'acne', 'headache']) if (rng.nextBool()) s});
          case 3:
            await d.entries.setValues(when, Category.mood, rng.nextBool() ? {'calm'} : {});
          case 4:
            await d.entries.setNote(when, rng.nextInt(4) == 0 ? '' : 'note ${rng.nextInt(1000)}');
          case 5:
            await d.settings.setAll({'cycle_length': '${25 + rng.nextInt(10)}'});
          case 6:
            server.offline = rng.nextInt(4) == 0;
            try {
              await d.engine.sync();
            } on StateError {
              // offline: retried later
            }
            server.offline = false;
        }
      }
      await syncAll(3);
      final reference = await devices.first.state();
      for (final d in devices.skip(1)) {
        expect(await d.state(), reference, reason: 'seed $seed');
      }
      for (final d in devices) {
        expect(await d.db.select(d.db.outbox).get(), isEmpty, reason: 'seed $seed');
      }
    }
  });
}
