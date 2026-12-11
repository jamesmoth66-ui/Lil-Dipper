import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/core/pin_hash.dart';

void main() {
  test('matches the RFC 7914 PBKDF2-HMAC-SHA256 test vector', () {
    // P="passwd", S="salt", c=1, first 32 bytes of the 64-byte output.
    final salt = base64Encode(utf8.encode('salt'));
    final hex = base64Decode(PinHash.hash('passwd', salt, iterations: 1))
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    expect(hex, '55ac046e56e3089fec1691c22544b605f94185216dde0465e68b9d57c20dacbc');
  });

  test('verifies the right PIN only', () {
    final salt = PinHash.newSalt();
    final h = PinHash.hash('2468', salt);
    expect(PinHash.verify('2468', salt, h), isTrue);
    expect(PinHash.verify('2469', salt, h), isFalse);
    expect(PinHash.verify('2468', PinHash.newSalt(), h), isFalse);
  });
}
