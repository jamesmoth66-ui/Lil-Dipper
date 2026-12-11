import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show QueryExecutorUser, OpeningDetails;
import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/data/encrypted_db.dart';
import 'package:sqlite3/sqlite3.dart';

bool isPlaintext(File f) =>
    String.fromCharCodes(f.readAsBytesSync().take(16)) == 'SQLite format 3\u0000';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('ld_enc_'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('the bundled SQLite is SQLite3MultipleCiphers', () {
    final db = sqlite3.openInMemory();
    expect(() => assertCipherAvailable(db), returnsNormally);
    db.close();
  });

  test('data written with a key is unreadable without it', () {
    final f = File('${dir.path}/a.sqlite');
    final db = sqlite3.open(f.path)..execute("PRAGMA key = 'correct horse'");
    db.execute('CREATE TABLE t(x TEXT)');
    db.execute("INSERT INTO t VALUES ('cramps')");
    db.close();

    expect(isPlaintext(f), isFalse);
    expect(latin1.decode(f.readAsBytesSync()).contains('cramps'), isFalse);

    final noKey = sqlite3.open(f.path);
    expect(() => noKey.select('SELECT * FROM t'), throwsA(isA<SqliteException>()));
    noKey.close();

    final wrong = sqlite3.open(f.path)..execute("PRAGMA key = 'wrong'");
    expect(() => wrong.select('SELECT * FROM t'), throwsA(isA<SqliteException>()));
    wrong.close();

    final right = sqlite3.open(f.path)..execute("PRAGMA key = 'correct horse'");
    expect(right.select('SELECT x FROM t').first['x'], 'cramps');
    right.close();
  });

  test('legacy plaintext database is encrypted in place without data loss', () {
    final f = File('${dir.path}/legacy.sqlite');
    final db = sqlite3.open(f.path);
    db.execute('CREATE TABLE entries(day INTEGER, value TEXT)');
    for (var i = 0; i < 100; i++) {
      db.execute('INSERT INTO entries VALUES (?, ?)', [i, 'v$i']);
    }
    db.close();
    expect(isPlaintext(f), isTrue);

    encryptPlaintextFile(f, "k'ey with quote");
    expect(isPlaintext(f), isFalse);
    expect(File('${f.path}.pre-encryption').existsSync(), isFalse);

    final check = sqlite3.open(f.path)..execute("PRAGMA key = 'k''ey with quote'");
    expect(check.select('SELECT count(*) AS n FROM entries').first['n'], 100);
    check.close();

    // Running again on an already-encrypted file is a no-op.
    encryptPlaintextFile(f, "k'ey with quote");
    expect(isPlaintext(f), isFalse);
  });

  test('openEncrypted creates an encrypted drift database', () async {
    final f = File('${dir.path}/drift.sqlite');
    final executor = openEncrypted(f, 'secret');
    await executor.ensureOpen(_NoopUser());
    await executor.runCustom('CREATE TABLE t(x INTEGER)');
    await executor.runInsert('INSERT INTO t VALUES (?)', [42]);
    await executor.close();
    expect(isPlaintext(f), isFalse);
  });
}

class _NoopUser extends QueryExecutorUser {
  @override
  int get schemaVersion => 1;
  @override
  Future<void> beforeOpen(executor, OpeningDetails details) async {}
}
