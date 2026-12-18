// Known-answer tests: fixtures produced on the Dart VM (Android/iOS/Windows
// code path). Run on the web too (`flutter test --platform chrome
// test/crypto_kat_test.dart`) to prove the browser build derives the same
// keys, ids and HLCs and can open what native devices encrypted.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/core/hlc.dart';
import 'package:lil_dipper/sync/sync_crypto.dart';

String hex(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

void main() {
  final seed = List<int>.generate(32, (i) => i * 7 + 1);
  final keys = AccountKeys(
      keyId: 3,
      dek: Uint8List.fromList(List.generate(32, (i) => 200 - i)),
      idKey: Uint8List.fromList(List.generate(32, (i) => i * 3)));

  test('X25519 public key from a fixed seed', () async {
    expect(hex((await BoxKeyPair.fromSeed(seed)).publicKey), 'c8feca81be196cdf2cadeabf13c4903d7632dce4955aa68b6e5d9adef54e2616');
  });

  test('sealed box made natively opens here', () async {
    final recip = await BoxKeyPair.fromSeed(seed);
    expect(utf8.decode(await openSealed(base64.decode('VKPPdWRmSzoY1hK8vYqt/REMQOQCV/CkXrn9a4NluFpn/biJpoSmwYRClWTchQjs2Wl9d+cZUwtCH7ePoVjC7NdwlThkmAczZZvi+LgJ/KtTHAYl'), recip)), 'sealed hello');
  });

  test('recovery-code wrap (Argon2id + XChaCha20-Poly1305) made natively opens here', () async {
    final wrapped = {'m': 8192, 't': 1, 'blob': 'ILAQh3y3kGqLOD2GeS/UUWLrtbZHKhVy7VIChL+/SOnKFJFxqGTjBOvgn2hp5L+AJ48REbybAGOIc7LhYUtd7VJS1g1j'};
    expect(utf8.decode(await unwrapWithCode(wrapped, 'ABCD-EFGH-JKMN-PQRS')), 'wrapped hello');
  });

  test('server record id and pairing code', () async {
    expect(await serverRecordId(keys, 'entry|20435|flow'), 'c91f644b-eb8e-8a38-8876-f19392649900');
    expect(await pairingCode((await BoxKeyPair.fromSeed(seed)).publicKey), '092920');
  });

  test('record encrypted natively decrypts here, 53-bit ints intact', () async {
    final h = Hlc(1765843200123, 42, 'node1').toString();
    final body = await decryptRecord(keys.dek, 3, 'user-1', 'rec-1', h,
        base64.decode('oMx6eVyBAJYudIROgZeIDEdsvMnEualB'), base64.decode('f0EBn95mQ9oU1XNtR1oT6mPyiFq6OALwqzPPBvqLnPbcwQbnDbN71afuMPVjl/LfOtFcVVPiwECMCBBBjowKtUCGpO3qwkS8wRm8p5hs+v8AVGbS2P2Aq0AZzhPRds3tEZGKXwXR5MiN1724HQQn/2Hp27m8kc6Y+KsgBKFg32x9TqEGr2VjASefLC2RLNzch17qGNk7FsF0DmR9eu49xHJMnCcpl9e12NJmJjGT1eVeYeoTkMaJW2XUa//oCJyWSu6zZJ4fgva1tfo+MjzB6i3bEK/F5F8ZzjAdEAAsaBIK0j1RIhuT3e76bI1r9xhW8d7uImWF/Vhc32M7Fyxlmgb4KPoACyct91EQZsZZX4U='));
    expect(body, {'day': 20435, 'v': 'flow:heavy', 'n': 9007199254740991});
  });

  test('HLC send and ordering', () {
    expect(Hlc(1765843200123, 42, 'node1').send(1765843200100).toString(), '001765843200123-00043-node1');
    expect(Hlc.parse('001765843200123-00043-node1').compareTo(Hlc(1765843200123, 42, 'node1')), greaterThan(0));
  });
}
