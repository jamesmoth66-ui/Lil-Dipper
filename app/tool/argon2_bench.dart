// Measures pure-Dart Argon2id cost for backup key derivation.
// ignore_for_file: avoid_print
// Run AOT: dart compile exe tool/argon2_bench.dart -o build/argon2_bench.exe
import 'dart:convert';

import 'package:cryptography/dart.dart';
import 'package:cryptography/cryptography.dart';

Future<void> main() async {
  for (final (m, t) in [(19456, 2), (12288, 3)]) {
    final sw = Stopwatch()..start();
    final k = await DartArgon2id(parallelism: 1, memory: m, iterations: t, hashLength: 32)
        .deriveKey(secretKey: SecretKey(utf8.encode('benchmark passphrase')), nonce: List.filled(16, 1));
    await k.extractBytes();
    print('m=$m KiB t=$t: ${sw.elapsedMilliseconds} ms');
  }
}
