/// Reminders. Native: local notifications scheduled on the device. Web: the
/// plan is handed to the service worker, and Web Push wakes it at the right
/// times (see `web_push.dart`).
library;

export 'reminder_service_io.dart' if (dart.library.js_interop) 'reminder_service_web.dart';
