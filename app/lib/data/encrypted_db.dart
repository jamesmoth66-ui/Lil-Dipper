import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import 'secret_store.dart';

/// Thrown when the database exists but can't be opened with the stored key
/// (e.g. the OS keystore was wiped). The file is left untouched.
class DatabaseLockedException implements Exception {
  DatabaseLockedException(this.path);
  final String path;
  @override
  String toString() => 'DatabaseLockedException($path)';
}

/// Thrown if the SQLite library in use can't encrypt (a build problem: the
/// sqlite3mc binary was not bundled). We refuse to store data unencrypted.
class EncryptionUnavailableException implements Exception {
  @override
  String toString() => 'SQLite encryption (sqlite3mc) is not available';
}

const dbKeyName = 'db_key_v1';
const dbFileName = 'lil_dipper.sqlite';

/// Escapes a value for use inside a single-quoted SQL string literal.
String _quote(String s) => "'${s.replaceAll("'", "''")}'";

bool _isPlaintextSqlite(File f) {
  if (!f.existsSync() || f.lengthSync() < 16) return false;
  final header = f.openSync()..setPositionSync(0);
  try {
    final bytes = header.readSync(16);
    return String.fromCharCodes(bytes) == 'SQLite format 3\u0000';
  } finally {
    header.closeSync();
  }
}

/// Fails unless the loaded SQLite is SQLite3MultipleCiphers.
void assertCipherAvailable(Database db) {
  final rows = db.select('PRAGMA cipher');
  if (rows.isEmpty || (rows.first.values.first as String?)?.isEmpty != false) {
    throw EncryptionUnavailableException();
  }
}

void _applyKey(Database db, String key) {
  db.execute('PRAGMA key = ${_quote(key)}');
  // Touch the schema: with a wrong key this throws "file is not a database".
  db.select('SELECT count(*) FROM sqlite_master');
}

/// Encrypts an existing plaintext database file in place (M5 migration for
/// installs created before encryption). A copy is kept until the encrypted
/// file has been verified, then removed.
void encryptPlaintextFile(File file, String key) {
  if (!_isPlaintextSqlite(file)) return;
  final backup = File('${file.path}.pre-encryption');
  file.copySync(backup.path);
  try {
    final db = sqlite3.open(file.path);
    try {
      assertCipherAvailable(db);
      // rekey can't run in WAL mode; drift's default is a rollback journal,
      // but make sure.
      db.execute('PRAGMA journal_mode = DELETE');
      final before = db.select('SELECT count(*) AS n FROM sqlite_master').first['n'];
      db.execute('PRAGMA rekey = ${_quote(key)}');
      db.close();
      final check = sqlite3.open(file.path);
      try {
        _applyKey(check, key);
        final after = check.select('SELECT count(*) AS n FROM sqlite_master').first['n'];
        if (after != before) throw StateError('Schema mismatch after encryption');
      } finally {
        check.close();
      }
    } catch (_) {
      // Restore the original so no data is lost, then rethrow.
      try {
        db.close();
      } catch (_) {}
      backup.copySync(file.path);
      rethrow;
    }
    if (_isPlaintextSqlite(file)) throw StateError('File still plaintext after rekey');
    backup.deleteSync();
  } catch (e) {
    if (backup.existsSync()) {
      backup.copySync(file.path);
      backup.deleteSync();
    }
    rethrow;
  }
}

/// Opens (creating if needed) the encrypted database at [file].
QueryExecutor openEncrypted(File file, String key, {bool logStatements = false}) {
  return NativeDatabase.createInBackground(
    file,
    logStatements: logStatements,
    setup: (db) {
      assertCipherAvailable(db);
      _applyKey(db, key);
      db.execute('PRAGMA foreign_keys = ON');
      db.execute('PRAGMA temp_store = MEMORY');
    },
  );
}

/// Gets or creates the database key, encrypts a legacy plaintext file if
/// present, and returns the executor for the app database.
Future<QueryExecutor> openAppDatabase(SecretStore secrets) async {
  final dir = await getApplicationDocumentsDirectory();
  final file = File(p.join(dir.path, dbFileName));
  var key = await secrets.read(dbKeyName);
  if (key == null) {
    if (file.existsSync() && !_isPlaintextSqlite(file)) {
      // Encrypted file but no key: never overwrite it.
      throw DatabaseLockedException(file.path);
    }
    key = randomSecret();
    await secrets.write(dbKeyName, key);
  }
  final wasPlaintext = _isPlaintextSqlite(file);
  encryptPlaintextFile(file, key);
  if (kDebugMode) {
    // Diagnostics only: no key material or health data.
    debugPrint('LD-DB: legacyPlaintext=$wasPlaintext '
        'encryptedOnDisk=${file.existsSync() ? !_isPlaintextSqlite(file) : 'new'}');
  }
  final k = key;
  return LazyDatabase(() async {
    final probe = sqlite3.open(file.path);
    try {
      assertCipherAvailable(probe);
      if (file.lengthSync() > 0) {
        try {
          _applyKey(probe, k);
        } on SqliteException {
          throw DatabaseLockedException(file.path);
        }
      }
    } finally {
      probe.close();
    }
    return openEncrypted(file, k);
  });
}
