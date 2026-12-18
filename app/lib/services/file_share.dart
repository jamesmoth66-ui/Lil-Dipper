/// Hands a file to the system share sheet (web only; on iPhone that offers
/// Save to Files, AirDrop and so on). Native platforms use the file picker.
library;

export 'file_share_stub.dart' if (dart.library.js_interop) 'file_share_web.dart';
