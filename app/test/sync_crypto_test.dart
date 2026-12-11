import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/sync/sync_crypto.dart';

const fastKdf = KdfParams(memoryKiB: 8192, iterations: 1);

void main() {
  test('sealed boxes open only with the recipient key', () async {
    final alice = await BoxKeyPair.generate();
    final mallory = await BoxKeyPair.generate();
    final blob = await sealTo(utf8.encode('account keys'), alice.publicKey);
    expect(utf8.decode(await openSealed(blob, alice)), 'account keys');
    await expectLater(openSealed(blob, mallory), throwsA(isA<SecretBoxAuthenticationError>()));
    blob[blob.length - 1] ^= 1;
    await expectLater(openSealed(blob, alice), throwsA(isA<SecretBoxAuthenticationError>()));
  });

  test('key pairs rebuild from their seed', () async {
    final a = await BoxKeyPair.generate();
    final b = await BoxKeyPair.fromSeed(a.seed);
    expect(b.publicKey, a.publicKey);
  });

  test('account keys encode and rotate', () {
    final k = AccountKeys.generate();
    final d = AccountKeys.decode(k.encode());
    expect([d.keyId, d.dek, d.idKey], [k.keyId, k.dek, k.idKey]);
    final r = k.rotated();
    expect(r.keyId, 2);
    expect(r.dek, isNot(k.dek));
    expect(r.idKey, k.idKey);
  });

  test('recovery codes: format, normalisation, wrong code rejected', () async {
    final code = newRecoveryCode();
    expect(code, matches(RegExp(r'^([0-9A-Z]{4}-){6}[0-9A-Z]{2}$')));
    expect(isValidRecoveryCode(code.toLowerCase().replaceAll('-', ' ')), isTrue);
    expect(isValidRecoveryCode('ABCD'), isFalse);
    expect(normaliseRecoveryCode('o0-il'), '0011');

    final wrapped = await wrapWithCode(utf8.encode('secret'), code, params: fastKdf);
    expect(utf8.decode(await unwrapWithCode(wrapped, code.toLowerCase())), 'secret');
    final wrong = code.substring(0, 25) + (code.endsWith('0') ? '1' : '0');
    await expectLater(unwrapWithCode(wrapped, wrong), throwsA(isA<SecretBoxAuthenticationError>()));
  });

  test('record ids are stable per key and unlinkable across accounts', () async {
    final k = AccountKeys.generate();
    final a = await serverRecordId(k, 'entry|20000|symptom|cramps');
    expect(await serverRecordId(k.rotated(), 'entry|20000|symptom|cramps'), a);
    expect(await serverRecordId(AccountKeys.generate(), 'entry|20000|symptom|cramps'), isNot(a));
    expect(a, matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-8[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
  });

  test('records round-trip; padding hides size; AAD binds the slot', () async {
    final k = AccountKeys.generate();
    final body = {'t': 'entry', 'day': 20000, 'category': 'symptom', 'value': 'cramps'};
    final e = await encryptRecord(k, 'user-1', 'id-1', 'hlc-1', body);
    expect(e.ciphertext.length, 256 + 16);
    expect(await decryptRecord(k.dek, k.keyId, 'user-1', 'id-1', 'hlc-1', e.nonce, e.ciphertext), body);
    for (final (user, id, hlc) in [('user-2', 'id-1', 'hlc-1'), ('user-1', 'id-2', 'hlc-1'), ('user-1', 'id-1', 'hlc-2')]) {
      await expectLater(
        decryptRecord(k.dek, k.keyId, user, id, hlc, e.nonce, e.ciphertext),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
    }
    expect(unpad(pad(utf8.encode('x' * 300))).length, 300);
    expect(pad(List.filled(252, 1)).length, 256);
    expect(pad(List.filled(253, 1)).length, 512);
  });

  test('pairing code is six digits and changes with the key', () async {
    final a = await BoxKeyPair.generate();
    final b = await BoxKeyPair.generate();
    final code = await pairingCode(a.publicKey);
    expect(code, matches(RegExp(r'^\d{6}$')));
    expect(await pairingCode(a.publicKey), code);
    expect(await pairingCode(b.publicKey), isNot(code));
  });
}
