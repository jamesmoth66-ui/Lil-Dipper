import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Opens the share sheet with [bytes] as a file. Must be called from a tap
/// (browsers require a user gesture). True if the sheet was shown and not
/// cancelled with an error; false if sharing files isn't supported here.
Future<bool> shareFile(Uint8List bytes, String fileName, String mimeType) async {
  final nav = web.window.navigator;
  if (!(nav as JSObject).has('canShare')) return false;
  final file = web.File([bytes.toJS].toJS, fileName, web.FilePropertyBag(type: mimeType));
  final data = web.ShareData(files: [file].toJS);
  if (!nav.canShare(data)) return false;
  try {
    await nav.share(data).toDart;
    return true;
  } catch (e) {
    // AbortError: the user closed the sheet. Anything else: let the caller
    // fall back to a download.
    return _errorName(e) == 'AbortError';
  }
}

String? _errorName(Object e) {
  try {
    return ((e as JSObject).getProperty<JSString?>('name'.toJS))?.toDart;
  } catch (_) {
    return e.toString().contains('AbortError') ? 'AbortError' : null;
  }
}
