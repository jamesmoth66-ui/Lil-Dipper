/// Web only: deletes this browser's locked (unreadable) database so the app
/// can start fresh and sync can bring the data back. No-op elsewhere.
library;

export 'local_reset_stub.dart' if (dart.library.js_interop) 'local_reset_web.dart';
