/// Web Push registration (web only; a no-op elsewhere).
library;

export 'web_push_stub.dart' if (dart.library.js_interop) 'web_push_web.dart';
