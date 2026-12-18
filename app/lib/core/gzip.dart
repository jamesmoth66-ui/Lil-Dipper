/// Gzip for backups. Native: dart:io. Web: the browser's CompressionStream.
library;

export 'gzip_io.dart' if (dart.library.js_interop) 'gzip_web.dart';
