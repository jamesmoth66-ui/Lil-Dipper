/// Opens the app database: a file encrypted with SQLite3MultipleCiphers on
/// native platforms, IndexedDB + sqlite3mc.wasm on the web.
library;

export 'encrypted_db.dart'
    if (dart.library.js_interop) 'encrypted_db_web.dart'
    show openAppDatabase, DatabaseLockedException, EncryptionUnavailableException;
