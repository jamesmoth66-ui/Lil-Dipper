import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/core/local_date.dart';
import 'package:lil_dipper/data/database.dart';
import 'package:lil_dipper/data/repositories.dart';
import 'package:lil_dipper/data/secret_store.dart';
import 'package:lil_dipper/domain/categories.dart';
import 'package:lil_dipper/sync/account.dart';
import 'package:lil_dipper/sync/sync_crypto.dart';
import 'package:lil_dipper/sync/transport.dart';

class Phone {
  Phone(this.server, String name)
      : db = AppDatabase(NativeDatabase.memory()),
        secrets = MemorySecretStore() {
    account = AccountService(db, secrets, recoveryKdf: const KdfParams(memoryKiB: 8192, iterations: 1));
    transport = server.connect('user-1');
    label = name;
  }
  final MemoryServer server;
  final AppDatabase db;
  final MemorySecretStore secrets;
  late final AccountService account;
  late final MemoryTransport transport;
  late final String label;

  Future<void> sync() async => (await account.engine(transport)).sync();
  Future<Set<String>> symptoms(LocalDate d) async =>
      (await EntryRepository(db).watchDay(d).first).of(Category.symptom);
}

void main() {
  final day = LocalDate(2026, 7, 1);
  late MemoryServer server;
  late Phone phone, laptop;

  setUp(() {
    server = MemoryServer();
    phone = Phone(server, 'Android · AAAA');
    laptop = Phone(server, 'Windows · BBBB');
  });
  tearDown(() async {
    await phone.db.close();
    await laptop.db.close();
  });

  test('first device creates the account; a second device pairs with matching codes', () async {
    await EntryRepository(phone.db).setValues(day, Category.symptom, {'cramps'});
    final code = await phone.account.createAccount(phone.transport, label: phone.label);
    expect(isValidRecoveryCode(code), isTrue);
    expect(await phone.account.state(), SyncState.active);
    expect(phone.secrets.values.keys, containsAll(['sync_device_seed', 'sync_keyring']));
    await phone.sync();

    // The laptop has its own offline data, which must survive joining.
    await EntryRepository(laptop.db).setValues(day.addDays(1), Category.symptom, {'acne'});
    await expectLater(
      laptop.account.createAccount(laptop.transport, label: laptop.label),
      throwsA(isA<AccountExistsException>()),
    );
    final shownOnLaptop = await laptop.account.requestJoin(laptop.transport, label: laptop.label);
    expect(await laptop.account.state(), SyncState.pending);
    expect(await laptop.account.tryCompleteJoin(laptop.transport), isFalse);

    final pending = await phone.account.pendingDevices(phone.transport);
    expect(pending.single.code, shownOnLaptop, reason: 'both screens show the same code');
    await phone.account.approve(phone.transport, pending.single.device);
    expect(await laptop.account.tryCompleteJoin(laptop.transport), isTrue);

    await laptop.sync();
    await phone.sync();
    expect(await laptop.symptoms(day), {'cramps'});
    expect(await phone.symptoms(day.addDays(1)), {'acne'});
    expect(await phone.account.pendingDevices(phone.transport), isEmpty);
  });

  test('recovery code restores access on a new device; a wrong code does not', () async {
    await PeriodRepository(phone.db).markDay(day);
    final code = await phone.account.createAccount(phone.transport, label: phone.label);
    await phone.sync();

    final wrong = code.replaceRange(0, 1, code.startsWith('A') ? 'B' : 'A');
    await expectLater(
      laptop.account.joinWithRecoveryCode(laptop.transport, wrong, label: laptop.label),
      throwsA(isA<SecretBoxAuthenticationError>()),
    );
    await laptop.account.joinWithRecoveryCode(laptop.transport, code.toLowerCase(), label: laptop.label);
    await laptop.sync();
    expect((await PeriodRepository(laptop.db).watchAll().first).single.start, day);
  });

  test('revoking a device rotates the key; the revoked device is locked out', () async {
    await phone.account.createAccount(phone.transport, label: phone.label);
    await laptop.account.requestJoin(laptop.transport, label: laptop.label);
    await phone.account.approve(phone.transport, (await phone.account.pendingDevices(phone.transport)).single.device);
    await laptop.account.tryCompleteJoin(laptop.transport);
    final tablet = Phone(server, 'iOS · CCCC');
    addTearDown(tablet.db.close);
    await tablet.account.requestJoin(tablet.transport, label: tablet.label);
    await phone.account.approve(phone.transport, (await phone.account.pendingDevices(phone.transport)).single.device);
    await tablet.account.tryCompleteJoin(tablet.transport);

    await EntryRepository(phone.db).setValues(day, Category.symptom, {'cramps'});
    for (final d in [phone, laptop, tablet]) {
      await d.sync();
    }

    await phone.account.revoke(phone.transport, (await laptop.account.deviceId())!);
    expect(await phone.transport.currentKeyId(), 2);
    expect(server.records['user-1']!.values.every((r) => r.keyId == 2), isTrue, reason: 're-encrypted');

    // The tablet hasn't seen the rotation yet: its push is refused as stale,
    // it fetches the new key and carries on.
    await EntryRepository(tablet.db).setValues(day, Category.symptom, {'cramps', 'headache'});
    await tablet.sync();
    expect((await tablet.account.keyring())!.current.keyId, 2);
    await phone.sync();
    expect(await phone.symptoms(day), {'cramps', 'headache'});

    // The revoked laptop can no longer use the server at all.
    await expectLater(laptop.sync(), throwsA(isA<DeviceRevokedException>()));

    // Recovery still works after rotation.
    final code = await phone.account.regenerateRecoveryCode(phone.transport);
    final newPhone = Phone(server, 'Android · DDDD');
    addTearDown(newPhone.db.close);
    await newPhone.account.joinWithRecoveryCode(newPhone.transport, code, label: newPhone.label);
    await newPhone.sync();
    expect(await newPhone.symptoms(day), {'cramps', 'headache'});
  });

  test('leaving keeps local data; deleting synced data clears the server', () async {
    await EntryRepository(phone.db).setValues(day, Category.mood, {'calm'});
    await phone.account.createAccount(phone.transport, label: phone.label);
    await phone.sync();
    expect(server.records['user-1'], isNotEmpty);

    await phone.account.deleteSyncedData(phone.transport);
    expect(server.records['user-1'], isNull);
    expect(server.keys['user-1'], isNull);
    expect(await phone.account.state(), SyncState.off);
    expect(phone.secrets.values, isEmpty);
    expect((await EntryRepository(phone.db).watchDay(day).first).of(Category.mood), {'calm'});
  });
}
