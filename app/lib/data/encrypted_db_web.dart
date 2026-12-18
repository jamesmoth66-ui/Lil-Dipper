import 'dart:js_interop';

import 'package:drift/drift.dart';
import 'package:drift/wasm.dart';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:sqlite3/wasm.dart';
import 'package:web/web.dart' as web;

import 'db_common.dart';
import 'secret_store.dart';

export 'db_common.dart';

/// IndexedDB database holding the (encrypted) SQLite file blocks.
const _idbName = 'lil_dipper';
const _path = '/$dbFileName';
const _baseVfs = 'ld-indexeddb';
const _cipherVfs = 'multipleciphers-$_baseVfs';

/// Web: SQLite3MultipleCiphers compiled to WebAssembly (web/sqlite3mc.wasm,
/// from the sqlite3.dart release that matches the locked sqlite3 package),
/// stored in IndexedDB. Pages are encrypted before they reach IndexedDB.
///
/// The key lives in flutter_secure_storage_web, i.e. in the same browser
/// origin as the data. That stops casual reading of the stored blocks but is
/// much weaker than the Android Keystore / iOS Keychain (see SECURITY.md).
Future<QueryExecutor> openAppDatabase(SecretStore secrets) async {
  final fs = await IndexedDbFileSystem.open(dbName: _idbName, vfsName: _baseVfs);
  final exists = fs.xAccess(_path, 0) != 0;
  var key = await secrets.read(dbKeyName);
  if (key == null) {
    // Encrypted data but no key: never overwrite it.
    if (exists) {
      await fs.close(); // don't hold IndexedDB open (it would block a reset)
      throw DatabaseLockedException('indexeddb:$_idbName$_path', keyMissing: true);
    }
    key = randomSecret();
    await secrets.write(dbKeyName, key);
  }
  _requestPersistentStorage();

  final sqlite = await WasmSqlite3.loadFromUrlString('sqlite3mc.wasm');
  // sqlite3mc encrypts through a wrapper VFS it creates on first use,
  // "multipleciphers-<name>". Opening through the plain VFS can't encrypt.
  sqlite.registerVirtualFileSystem(fs, makeDefault: false);

  final probe = sqlite.open(_path, vfs: _cipherVfs);
  try {
    assertCipherAvailable(probe);
    if (exists) {
      try {
        applyDbKey(probe, key);
      } on SqliteException catch (e) {
        // Only "file is not a database" means the key doesn't fit; anything
        // else (e.g. a storage read error) is reported as itself, never as a
        // locked database that could be reset.
        if (e.resultCode != 26) rethrow;
        probe.close();
        await fs.close();
        throw DatabaseLockedException('indexeddb:$_idbName$_path');
      }
    }
  } finally {
    probe.close();
  }
  if (kDebugMode) debugPrint('LD-DB(web): existing=$exists');

  // Writes reach IndexedDB automatically, shortly after each change; also
  // flush when the app is hidden, as iOS may stop it soon after.
  web.document.addEventListener(
    'visibilitychange',
    ((web.Event _) {
      if (web.document.visibilityState == 'hidden') fs.flush().ignore();
    }).toJS,
  );

  final k = key;
  return WasmDatabase.opened(
    sqlite.open(_path, vfs: _cipherVfs),
    setup: (db) {
      assertCipherAvailable(db);
      applyDbKey(db, k);
      db.execute('PRAGMA foreign_keys = ON');
      db.execute('PRAGMA temp_store = MEMORY');
    },
  );
}

/// Asks the browser not to evict our storage under pressure (Safari evicts
/// site data after weeks without use; a home-screen app is exempt).
void _requestPersistentStorage() {
  try {
    web.window.navigator.storage.persist().toDart.ignore();
  } catch (_) {}
}
