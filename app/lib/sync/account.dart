import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';

import '../data/database.dart';
import '../data/secret_store.dart';
import 'sync_crypto.dart';
import 'sync_engine.dart';
import 'transport.dart';

enum SyncState { off, pending, active }

class AccountExistsException implements Exception {
  const AccountExistsException();
}

class NoAccountException implements Exception {
  const NoAccountException();
}

/// A device asking to join, with the code the user must compare.
class PendingDevice {
  const PendingDevice(this.device, this.code);
  final DeviceRecord device;
  final String code;
}

/// Enrolment, pairing, recovery and revocation (SYNC_DESIGN.md §8–9).
///
/// Secrets (device key seed, account keyring) live in the OS keystore via
/// [SecretStore]; plain bookkeeping (user id, device id, state) in the
/// device-local metadata table.
class AccountService {
  AccountService(this.db, this.secrets, {KdfParams? recoveryKdf})
      : recoveryKdf = recoveryKdf ?? const KdfParams();

  final AppDatabase db;
  final SecretStore secrets;
  final KdfParams recoveryKdf;

  static const _seedKey = 'sync_device_seed';
  static const _keyringKey = 'sync_keyring';

  // ------------------------------------------------------------ local state

  Future<String?> _meta(String key) async =>
      (await (db.select(db.localMeta)..where((t) => t.key.equals(key))).getSingleOrNull())?.value;

  Future<void> _setMeta(String key, String value) => db
      .into(db.localMeta)
      .insert(LocalMetaCompanion.insert(key: key, value: value), mode: InsertMode.insertOrReplace);

  Future<SyncState> state() async =>
      SyncState.values.asNameMap()[await _meta('sync_state')] ?? SyncState.off;

  Future<String?> deviceId() => _meta('sync_device_id');
  Future<String?> userId() => _meta('sync_user_id');
  Future<DateTime?> lastSyncedAt() async {
    final v = await _meta('sync_last_at');
    return v == null ? null : DateTime.parse(v).toLocal();
  }

  Future<BoxKeyPair> _deviceKeys() async {
    final seed = await secrets.read(_seedKey);
    if (seed != null) return BoxKeyPair.fromSeed(base64.decode(seed));
    final kp = await BoxKeyPair.generate();
    await secrets.write(_seedKey, base64.encode(kp.seed));
    return kp;
  }

  Future<Keyring?> keyring() async {
    final s = await secrets.read(_keyringKey);
    return s == null ? null : Keyring.decode(s);
  }

  Future<void> _saveKeyring(Keyring k) => secrets.write(_keyringKey, k.encode());

  static String deviceLabel(String platform) {
    const chars = '23456789ABCDEFGHJKMNPQRSTVWXYZ';
    final r = Random.secure();
    final tag = [for (var i = 0; i < 4; i++) chars[r.nextInt(chars.length)]].join();
    final name = platform.isEmpty ? 'Device' : platform[0].toUpperCase() + platform.substring(1);
    return '$name · $tag';
  }

  Future<DeviceRecord> _register(SyncTransport t, String label) async {
    final kp = await _deviceKeys();
    final id = await deviceId() ?? _uuid();
    final d = DeviceRecord(
      id: id,
      publicKey: base64.encode(kp.publicKey),
      label: label,
      createdAt: DateTime.now().toUtc(),
    );
    await t.registerDevice(d);
    await _setMeta('sync_device_id', id);
    await _setMeta('sync_user_id', t.userId);
    if (t is MemoryTransport) t.deviceId = id;
    return d;
  }

  static String _uuid() {
    final b = randomBytes(16);
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }

  Future<void> _activate(Keyring keys) async {
    await _saveKeyring(keys);
    await _setMeta('sync_state', SyncState.active.name);
    // Existing local data joins the account through the normal merge.
    await enqueueAll(db);
  }

  // ------------------------------------------------------------ first device

  /// Creates the account's keys on the first device. Returns the recovery
  /// code, which must be shown once and confirmed by the user.
  Future<String> createAccount(SyncTransport t, {required String label}) async {
    if (await t.currentKeyId() != 0) throw const AccountExistsException();
    final keys = AccountKeys.generate();
    final me = await _register(t, label);
    await t.putKey(me.id, keys.keyId, {'sealed': base64.encode(await sealTo(keys.encode(), await _pub()))});
    final code = await _setUpRecovery(t, keys);
    await _activate(Keyring([keys]));
    return code;
  }

  Future<List<int>> _pub() async => (await _deviceKeys()).publicKey;

  /// New recovery key pair, wrapped by a fresh code; the account keys are
  /// sealed to it. Writing the `recovery` slot last makes [keys] current.
  Future<String> _setUpRecovery(SyncTransport t, AccountKeys keys) async {
    final code = newRecoveryCode();
    final rk = await BoxKeyPair.generate();
    await t.putKey('recovery-secret', 0, await wrapWithCode(rk.seed, code, params: recoveryKdf));
    await t.putKey('recovery-public', 0, {'pub': base64.encode(rk.publicKey)});
    await t.putKey('recovery', keys.keyId, {'sealed': base64.encode(await sealTo(keys.encode(), rk.publicKey))});
    return code;
  }

  /// Replaces the recovery code (the old one stops working).
  Future<String> regenerateRecoveryCode(SyncTransport t) async {
    final keys = await keyring();
    if (keys == null) throw const NoAccountException();
    return _setUpRecovery(t, keys.current);
  }

  // ------------------------------------------------------------ joining

  /// Registers this device and waits for approval from another device.
  /// Returns the pairing code to show on this screen.
  Future<String> requestJoin(SyncTransport t, {required String label}) async {
    if (await t.currentKeyId() == 0) throw const NoAccountException();
    await _register(t, label);
    await _setMeta('sync_state', SyncState.pending.name);
    return pairingCode(await _pub());
  }

  /// True once another device has approved this one.
  Future<bool> tryCompleteJoin(SyncTransport t) async {
    final id = await deviceId();
    if (id == null) return false;
    final blob = await t.getKey(id, await t.currentKeyId());
    if (blob == null) return false;
    final keys = AccountKeys.decode(await openSealed(base64.decode(blob['sealed'] as String), await _deviceKeys()));
    await _activate(Keyring([keys]));
    return true;
  }

  /// Joins without another device, using the recovery code. Throws
  /// `SecretBoxAuthenticationError` if the code is wrong.
  Future<void> joinWithRecoveryCode(SyncTransport t, String code, {required String label}) async {
    final current = await t.currentKeyId();
    if (current == 0) throw const NoAccountException();
    final secret = await t.getKey('recovery-secret', 0);
    final sealed = await t.getKey('recovery', current);
    if (secret == null || sealed == null) throw const NoAccountException();
    final rk = await BoxKeyPair.fromSeed(await unwrapWithCode(secret, code));
    final keys = AccountKeys.decode(await openSealed(base64.decode(sealed['sealed'] as String), rk));
    final me = await _register(t, label);
    await t.putKey(me.id, keys.keyId, {'sealed': base64.encode(await sealTo(keys.encode(), await _pub()))});
    await _activate(Keyring([keys]));
  }

  // ------------------------------------------------------------ approving

  Future<List<PendingDevice>> pendingDevices(SyncTransport t) async {
    final current = await t.currentKeyId();
    final me = await deviceId();
    final out = <PendingDevice>[];
    for (final d in await t.listDevices()) {
      if (d.revoked || d.id == me) continue;
      if (await t.getKey(d.id, current) != null) continue;
      out.add(PendingDevice(d, await pairingCode(base64.decode(d.publicKey))));
    }
    return out;
  }

  /// Gives [device] the account keys. Only call after the user has
  /// confirmed the pairing codes match.
  Future<void> approve(SyncTransport t, DeviceRecord device) async {
    final keys = await keyring();
    if (keys == null) throw const NoAccountException();
    await t.putKey(device.id, keys.current.keyId,
        {'sealed': base64.encode(await sealTo(keys.current.encode(), base64.decode(device.publicKey)))});
  }

  /// Picks up keys rotated by another device since this one last synced.
  Future<Keyring> refreshKeyring(SyncTransport t) async {
    final keys = await keyring();
    final id = await deviceId();
    if (keys == null || id == null) throw const NoAccountException();
    final current = await t.currentKeyId();
    for (var k = keys.current.keyId + 1; k <= current; k++) {
      final blob = await t.getKey(id, k);
      if (blob == null) continue; // not given this key: revoked, or approval pending
      keys.add(AccountKeys.decode(await openSealed(base64.decode(blob['sealed'] as String), await _deviceKeys())));
    }
    await _saveKeyring(keys);
    return keys;
  }

  // ------------------------------------------------------------ revocation

  /// Revokes [deviceId], rotates the data key for every remaining device
  /// and the recovery slot, and re-encrypts all records under the new key.
  /// The revoked device keeps what it already has locally, but can't read
  /// anything written afterwards.
  Future<void> revoke(SyncTransport t, String revokedId) async {
    final keys = await keyring();
    if (keys == null) throw const NoAccountException();
    await t.revokeDevice(revokedId);
    final next = keys.current.rotated();
    final me = await deviceId();
    for (final d in await t.listDevices()) {
      if (d.revoked) continue;
      // Pending devices get the new key when they are approved.
      if (d.id != me && await t.getKey(d.id, keys.current.keyId) == null) continue;
      await t.putKey(d.id, next.keyId,
          {'sealed': base64.encode(await sealTo(next.encode(), base64.decode(d.publicKey)))});
    }
    final recoveryPub = await t.getKey('recovery-public', 0);
    if (recoveryPub != null) {
      await t.putKey('recovery', next.keyId,
          {'sealed': base64.encode(await sealTo(next.encode(), base64.decode(recoveryPub['pub'] as String)))});
    }
    keys.add(next);
    await _saveKeyring(keys);
    await _reencryptAll(t, keys);
  }

  Future<void> _reencryptAll(SyncTransport t, Keyring keys) async {
    final next = keys.current;
    var cursor = 0;
    while (true) {
      final page = await t.pullRecords(cursor, limit: 200);
      if (page.isEmpty) return;
      final out = <RemoteRecord>[];
      for (final r in page) {
        if (r.keyId >= next.keyId) continue;
        final old = keys[r.keyId];
        if (old == null) continue;
        final body = await decryptRecord(old.dek, r.keyId, t.userId, r.id, r.hlc, r.nonce, r.ciphertext);
        final e = await encryptRecord(next, t.userId, r.id, r.hlc, body);
        out.add(RemoteRecord(id: r.id, hlc: r.hlc, keyId: next.keyId, nonce: e.nonce, ciphertext: e.ciphertext));
      }
      if (out.isNotEmpty) await t.pushRecords(out);
      cursor = page.last.seq;
      if (page.length < 200) return;
    }
  }

  // ------------------------------------------------------------ leaving

  /// Stops syncing on this device. Local data stays.
  Future<void> leave() async {
    await secrets.delete(_keyringKey);
    await secrets.delete(_seedKey);
    await (db.delete(db.localMeta)..where((t) => t.key.like('sync\\_%', escapeChar: '\\'))).go();
    await db.delete(db.outbox).go();
  }

  /// Deletes everything on the server for this account, then leaves.
  Future<void> deleteSyncedData(SyncTransport t) async {
    await t.deleteAccountData();
    await leave();
  }

  /// A sync engine for this device's account.
  Future<SyncEngine> engine(SyncTransport t) async {
    final keys = await keyring();
    if (keys == null || await state() != SyncState.active) throw const NoAccountException();
    if (t is MemoryTransport) t.deviceId = await deviceId();
    return SyncEngine(db, t, keys, refreshKeyring: () => refreshKeyring(t));
  }
}
