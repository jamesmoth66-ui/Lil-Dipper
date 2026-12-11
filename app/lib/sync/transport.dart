import 'dart:typed_data';

/// One encrypted record as the server stores it. The server sees the id
/// (an HMAC), the HLC (a timestamp it could infer from write times anyway),
/// the key id, and padded ciphertext.
class RemoteRecord {
  const RemoteRecord({
    required this.id,
    required this.hlc,
    required this.keyId,
    required this.nonce,
    required this.ciphertext,
    this.seq = 0,
  });

  final String id;
  final String hlc;
  final int keyId;
  final Uint8List nonce;
  final Uint8List ciphertext;

  /// Server-assigned order; 0 when pushing.
  final int seq;

  RemoteRecord withSeq(int s) =>
      RemoteRecord(id: id, hlc: hlc, keyId: keyId, nonce: nonce, ciphertext: ciphertext, seq: s);
}

class DeviceRecord {
  const DeviceRecord({
    required this.id,
    required this.publicKey,
    required this.label,
    required this.createdAt,
    this.revokedAt,
  });

  final String id;

  /// X25519 public key, base64.
  final String publicKey;

  /// Generic, app-chosen label such as "Android · K7Q2" (never user text).
  final String label;
  final DateTime createdAt;
  final DateTime? revokedAt;

  bool get revoked => revokedAt != null;
}

/// A push was refused because the account's data key has been rotated
/// since this device last fetched it.
class StaleKeyException implements Exception {
  const StaleKeyException(this.currentKeyId);
  final int currentKeyId;
  @override
  String toString() => 'StaleKeyException(current: $currentKeyId)';
}

/// This device has been revoked: it may no longer read or write.
class DeviceRevokedException implements Exception {
  const DeviceRevokedException();
}

/// What sync needs from a server. Implementations: [MemoryTransport] (tests
/// and the server's reference semantics) and the Supabase transport.
abstract class SyncTransport {
  String get userId;

  /// Upserts each record **only if** `(hlc, keyId)` is greater than the
  /// stored row's, assigning a new `seq`. Throws [StaleKeyException] if any
  /// record uses a key id older than the account's current one.
  Future<void> pushRecords(List<RemoteRecord> records);

  /// Records with `seq > afterSeq`, oldest first.
  Future<List<RemoteRecord>> pullRecords(int afterSeq, {int limit = 500});

  /// Wrapped-key slots. [recipient] is a device id, `recovery` (account keys
  /// sealed to the recovery key pair), `recovery-secret` (the recovery key
  /// pair wrapped by the recovery code) or `recovery-public`.
  Future<void> putKey(String recipient, int keyId, Map<String, Object?> blob);
  Future<Map<String, Object?>?> getKey(String recipient, int keyId);

  /// The account's current data key id; 0 if the account doesn't exist yet.
  Future<int> currentKeyId();

  Future<void> registerDevice(DeviceRecord device);
  Future<List<DeviceRecord>> listDevices();
  Future<void> revokeDevice(String deviceId);

  /// Deletes every record, key and device of the account on the server.
  Future<void> deleteAccountData();
}

/// An in-memory server with the same rules as the Supabase schema. Used by
/// tests, and as the executable specification of the server's behaviour.
class MemoryServer {
  final records = <String, Map<String, RemoteRecord>>{};
  final keys = <String, Map<(String, int), Map<String, Object?>>>{};
  final devices = <String, Map<String, DeviceRecord>>{};
  var _seq = 0;

  /// Simulated outage: every call throws while true.
  bool offline = false;

  MemoryTransport connect(String userId, {String? deviceId}) =>
      MemoryTransport(this, userId, deviceId: deviceId);
}

class MemoryTransport implements SyncTransport {
  MemoryTransport(this._server, this.userId, {this.deviceId});
  final MemoryServer _server;
  @override
  final String userId;

  /// The device making calls; revoked devices are refused (mirrors RLS).
  String? deviceId;

  void _check() {
    if (_server.offline) throw StateError('offline');
    final d = deviceId == null ? null : _server.devices[userId]?[deviceId];
    if (d != null && d.revoked) throw const DeviceRevokedException();
  }

  @override
  Future<void> pushRecords(List<RemoteRecord> records) async {
    _check();
    final current = await currentKeyId();
    for (final r in records) {
      if (r.keyId < current) throw StaleKeyException(current);
    }
    final mine = _server.records.putIfAbsent(userId, () => {});
    for (final r in records) {
      final old = mine[r.id];
      final newer = old == null ||
          r.hlc.compareTo(old.hlc) > 0 ||
          (r.hlc == old.hlc && r.keyId > old.keyId);
      if (newer) mine[r.id] = r.withSeq(++_server._seq);
    }
  }

  @override
  Future<List<RemoteRecord>> pullRecords(int afterSeq, {int limit = 500}) async {
    _check();
    final all = (_server.records[userId]?.values ?? const <RemoteRecord>[])
        .where((r) => r.seq > afterSeq)
        .toList()
      ..sort((a, b) => a.seq.compareTo(b.seq));
    return all.take(limit).toList();
  }

  @override
  Future<void> putKey(String recipient, int keyId, Map<String, Object?> blob) async {
    _check();
    _server.keys.putIfAbsent(userId, () => {})[(recipient, keyId)] = blob;
  }

  @override
  Future<Map<String, Object?>?> getKey(String recipient, int keyId) async {
    _check();
    return _server.keys[userId]?[(recipient, keyId)];
  }

  @override
  Future<int> currentKeyId() async {
    if (_server.offline) throw StateError('offline');
    final ids = (_server.keys[userId]?.keys ?? const <(String, int)>[])
        .where((k) => k.$1 == 'recovery')
        .map((k) => k.$2);
    return ids.isEmpty ? 0 : ids.reduce((a, b) => a > b ? a : b);
  }

  @override
  Future<void> registerDevice(DeviceRecord device) async {
    if (_server.offline) throw StateError('offline');
    _server.devices.putIfAbsent(userId, () => {})[device.id] = device;
  }

  @override
  Future<List<DeviceRecord>> listDevices() async {
    _check();
    return (_server.devices[userId]?.values ?? const <DeviceRecord>[]).toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  }

  @override
  Future<void> revokeDevice(String id) async {
    _check();
    final d = _server.devices[userId]?[id];
    if (d == null) return;
    _server.devices[userId]![id] = DeviceRecord(
      id: d.id,
      publicKey: d.publicKey,
      label: d.label,
      createdAt: d.createdAt,
      revokedAt: DateTime.now(),
    );
    _server.keys[userId]?.removeWhere((k, _) => k.$1 == id);
  }

  @override
  Future<void> deleteAccountData() async {
    _check();
    _server.records.remove(userId);
    _server.keys.remove(userId);
    _server.devices.remove(userId);
  }
}
