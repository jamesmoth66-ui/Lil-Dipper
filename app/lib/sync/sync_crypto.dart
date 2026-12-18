import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../core/heavy.dart';

/// End-to-end encryption for sync. The server only ever stores output of
/// this file. Primitives: XChaCha20-Poly1305, X25519, HKDF-SHA256,
/// HMAC-SHA256, Argon2id (pure Dart; see SECURITY.md).

Uint8List randomBytes(int n) {
  final r = Random.secure();
  return Uint8List.fromList([for (var i = 0; i < n; i++) r.nextInt(256)]);
}

/// The account's secrets, shared by all of its devices.
///
/// - [dek] encrypts records and is rotated when a device is revoked.
/// - [idKey] derives opaque server record ids; it never rotates, so ids stay
///   stable across rotations.
class AccountKeys {
  AccountKeys({required this.keyId, required this.dek, required this.idKey})
      : assert(dek.length == 32 && idKey.length == 32);

  factory AccountKeys.generate() =>
      AccountKeys(keyId: 1, dek: randomBytes(32), idKey: randomBytes(32));

  /// A new data key with the next id, keeping [idKey].
  AccountKeys rotated() => AccountKeys(keyId: keyId + 1, dek: randomBytes(32), idKey: idKey);

  final int keyId;
  final Uint8List dek;
  final Uint8List idKey;

  Uint8List encode() => Uint8List.fromList(utf8.encode(jsonEncode({
        'v': 1,
        'keyId': keyId,
        'dek': base64.encode(dek),
        'idKey': base64.encode(idKey),
      })));

  factory AccountKeys.decode(List<int> bytes) {
    final m = jsonDecode(utf8.decode(bytes)) as Map;
    return AccountKeys(
      keyId: m['keyId'] as int,
      dek: base64.decode(m['dek'] as String),
      idKey: base64.decode(m['idKey'] as String),
    );
  }
}

/// A device's (or the recovery slot's) X25519 key pair.
class BoxKeyPair {
  BoxKeyPair._(this.seed, this.publicKey);
  final Uint8List seed;
  final Uint8List publicKey;

  static final _x = X25519();

  static Future<BoxKeyPair> generate() => fromSeed(randomBytes(32));

  static Future<BoxKeyPair> fromSeed(List<int> seed) async {
    final kp = await _x.newKeyPairFromSeed(seed);
    final pub = await kp.extractPublicKey();
    return BoxKeyPair._(Uint8List.fromList(seed), Uint8List.fromList(pub.bytes));
  }
}

final _aead = Xchacha20.poly1305Aead();
const _macLength = 16;

Future<Uint8List> _seal(List<int> key, List<int> nonce, List<int> plain, List<int> aad) async {
  final box = await _aead.encrypt(plain, secretKey: SecretKey(key), nonce: nonce, aad: aad);
  return Uint8List.fromList([...box.cipherText, ...box.mac.bytes]);
}

Future<Uint8List> _open(List<int> key, List<int> nonce, List<int> sealed, List<int> aad) async {
  if (sealed.length < _macLength) throw SecretBoxAuthenticationError();
  final plain = await _aead.decrypt(
    SecretBox(
      sealed.sublist(0, sealed.length - _macLength),
      nonce: nonce,
      mac: Mac(sealed.sublist(sealed.length - _macLength)),
    ),
    secretKey: SecretKey(key),
    aad: aad,
  );
  return Uint8List.fromList(plain);
}

Future<Uint8List> _sealKey(List<int> shared, List<int> ephPub, List<int> recipientPub) async {
  final k = await Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
    secretKey: SecretKey(shared),
    nonce: [...ephPub, ...recipientPub],
    info: utf8.encode('lildipper/seal/v1'),
  );
  return Uint8List.fromList(await k.extractBytes());
}

/// Anonymous public-key encryption (like libsodium's sealed box): only the
/// holder of [recipientPublicKey]'s private key can open it.
/// Layout: ephemeral public key (32) ‖ nonce (24) ‖ ciphertext ‖ tag (16).
Future<Uint8List> sealTo(List<int> plain, List<int> recipientPublicKey) async {
  final x = X25519();
  final eph = await x.newKeyPair();
  final ephPub = (await eph.extractPublicKey()).bytes;
  final shared = await x.sharedSecretKey(
    keyPair: eph,
    remotePublicKey: SimplePublicKey(recipientPublicKey, type: KeyPairType.x25519),
  );
  final key = await _sealKey(await shared.extractBytes(), ephPub, recipientPublicKey);
  final nonce = randomBytes(24);
  return Uint8List.fromList(
      [...ephPub, ...nonce, ...await _seal(key, nonce, plain, recipientPublicKey)]);
}

Future<Uint8List> openSealed(List<int> blob, BoxKeyPair recipient) async {
  if (blob.length < 32 + 24 + _macLength) throw SecretBoxAuthenticationError();
  final ephPub = blob.sublist(0, 32);
  final nonce = blob.sublist(32, 56);
  final x = X25519();
  final shared = await x.sharedSecretKey(
    keyPair: await x.newKeyPairFromSeed(recipient.seed),
    remotePublicKey: SimplePublicKey(ephPub, type: KeyPairType.x25519),
  );
  final key = await _sealKey(await shared.extractBytes(), ephPub, recipient.publicKey);
  return _open(key, nonce, blob.sublist(56), recipient.publicKey);
}

// ------------------------------------------------------------- recovery code

/// Crockford base32 without I, L, O, U: easy to read aloud and type.
const _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

/// A recovery code carrying 130 random bits, shown as 26 characters in
/// groups: `XXXX-XXXX-XXXX-XXXX-XXXX-XXXX-XX`.
String newRecoveryCode() {
  final r = Random.secure();
  final chars = [for (var i = 0; i < 26; i++) _alphabet[r.nextInt(32)]].join();
  return formatRecoveryCode(chars);
}

String formatRecoveryCode(String raw) {
  final s = normaliseRecoveryCode(raw);
  return [for (var i = 0; i < s.length; i += 4) s.substring(i, min(i + 4, s.length))].join('-');
}

/// Uppercases, drops separators and maps look-alikes (O→0, I/L→1).
String normaliseRecoveryCode(String input) => input
    .toUpperCase()
    .replaceAll(RegExp(r'[\s-]'), '')
    .replaceAll('O', '0')
    .replaceAll(RegExp('[IL]'), '1');

bool isValidRecoveryCode(String input) {
  final s = normaliseRecoveryCode(input);
  return s.length == 26 && s.split('').every(_alphabet.contains);
}

/// Argon2id parameters for the recovery code (stored with the blob).
class KdfParams {
  const KdfParams({this.memoryKiB = 65536, this.iterations = 3});
  final int memoryKiB;
  final int iterations;
}

/// Encrypts [plain] under a key derived from the recovery [code].
/// Layout: salt (16) ‖ nonce (24) ‖ ciphertext ‖ tag; params in the header.
Future<Map<String, Object>> wrapWithCode(List<int> plain, String code,
    {KdfParams params = const KdfParams()}) async {
  final salt = randomBytes(16);
  final key = await _codeKey(normaliseRecoveryCode(code), salt, params.memoryKiB, params.iterations);
  final nonce = randomBytes(24);
  return {
    'm': params.memoryKiB,
    't': params.iterations,
    'blob': base64.encode([...salt, ...nonce, ...await _seal(key, nonce, plain, utf8.encode('lildipper/recovery/v1'))]),
  };
}

/// Throws [SecretBoxAuthenticationError] if the code is wrong.
Future<Uint8List> unwrapWithCode(Map wrapped, String code) async {
  final m = wrapped['m'] as int, t = wrapped['t'] as int;
  if (m < 8192 || m > 1 << 20 || t < 1 || t > 10) throw const FormatException('Bad KDF parameters');
  final blob = base64.decode(wrapped['blob'] as String);
  final key = await _codeKey(normaliseRecoveryCode(code), blob.sublist(0, 16), m, t);
  return _open(key, blob.sublist(16, 40), blob.sublist(40), utf8.encode('lildipper/recovery/v1'));
}

Future<Uint8List> _codeKey(String code, List<int> salt, int m, int t) => runHeavy(() async {
      final k = await Argon2id(parallelism: 1, memory: m, iterations: t, hashLength: 32)
          .deriveKey(secretKey: SecretKey(utf8.encode(code)), nonce: salt);
      return Uint8List.fromList(await k.extractBytes());
    });

// ------------------------------------------------------------- records

/// Opaque, stable server id for a record: HMAC(idKey, naturalKey) as a UUID.
Future<String> serverRecordId(AccountKeys keys, String naturalKey) async {
  final mac = await Hmac.sha256().calculateMac(utf8.encode(naturalKey), secretKey: SecretKey(keys.idKey));
  final b = mac.bytes.sublist(0, 16);
  b[6] = (b[6] & 0x0f) | 0x80; // version 8 (custom)
  b[8] = (b[8] & 0x3f) | 0x80; // RFC 4122 variant
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

/// Associated data binding a ciphertext to its slot, so the server can't
/// move a record to another id, user, key or version.
List<int> recordAad(String userId, String id, int keyId, String hlc) =>
    utf8.encode('lildipper/record/v1|$userId|$id|$keyId|$hlc');

/// Pads to a multiple of 256 bytes so sizes reveal little.
/// Layout: 4-byte big-endian length ‖ data ‖ zeros.
Uint8List pad(List<int> data) {
  final total = ((data.length + 4 + 255) ~/ 256) * 256;
  final out = Uint8List(total);
  ByteData.sublistView(out).setUint32(0, data.length);
  out.setRange(4, 4 + data.length, data);
  return out;
}

Uint8List unpad(List<int> padded) {
  final len = ByteData.sublistView(Uint8List.fromList(padded.sublist(0, 4))).getUint32(0);
  if (len > padded.length - 4) throw const FormatException('Bad padding');
  return Uint8List.fromList(padded.sublist(4, 4 + len));
}

Future<({Uint8List nonce, Uint8List ciphertext})> encryptRecord(
    AccountKeys keys, String userId, String id, String hlc, Map<String, Object?> body) async {
  final nonce = randomBytes(24);
  final ct = await _seal(keys.dek, nonce, pad(utf8.encode(jsonEncode(body))),
      recordAad(userId, id, keys.keyId, hlc));
  return (nonce: nonce, ciphertext: ct);
}

Future<Map<String, Object?>> decryptRecord(Uint8List dek, int keyId, String userId, String id,
    String hlc, List<int> nonce, List<int> ciphertext) async {
  final plain = await _open(dek, nonce, ciphertext, recordAad(userId, id, keyId, hlc));
  return (jsonDecode(utf8.decode(unpad(plain))) as Map).cast<String, Object?>();
}

/// Six-digit code shown on both the new device and the approving device.
/// It is derived from the new device's public key, so if the server swapped
/// in its own key the codes would differ and the user would refuse.
Future<String> pairingCode(List<int> newDevicePub) async {
  final h = await Sha256().hash([...utf8.encode('lildipper/pair/v1'), ...newDevicePub]);
  final n = ByteData.sublistView(Uint8List.fromList(h.bytes.sublist(0, 4))).getUint32(0);
  return (n % 1000000).toString().padLeft(6, '0');
}
