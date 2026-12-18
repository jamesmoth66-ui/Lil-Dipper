/// Runs CPU-heavy work (Argon2id) off the UI isolate where the platform can.
/// Native: `Isolate.run`. Web: inline, as isolates aren't available there.
library;

export 'heavy_io.dart' if (dart.library.js_interop) 'heavy_web.dart';
