import 'package:sqlite3/common.dart';

/// Thrown when the database exists but can't be opened with the stored key
/// (e.g. the OS keystore was wiped). The file is left untouched.
class DatabaseLockedException implements Exception {
  DatabaseLockedException(this.path, {this.keyMissing = false});
  final String path;

  /// True only when the stored key is gone altogether (e.g. the browser
  /// cleared its storage), as opposed to a key that doesn't fit. Only then
  /// does the web app offer to start fresh.
  final bool keyMissing;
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
String quoteSql(String s) => "'${s.replaceAll("'", "''")}'";

/// Fails unless the loaded SQLite is SQLite3MultipleCiphers.
void assertCipherAvailable(CommonDatabase db) {
  final rows = db.select('PRAGMA cipher');
  if (rows.isEmpty || (rows.first.values.first as String?)?.isEmpty != false) {
    throw EncryptionUnavailableException();
  }
}

void applyDbKey(CommonDatabase db, String key) {
  db.execute('PRAGMA key = ${quoteSql(key)}');
  // Touch the schema: with a wrong key this throws "file is not a database".
  db.select('SELECT count(*) FROM sqlite_master');
}
