import 'dart:typed_data';

/// False: not supported here; the caller falls back to the file picker.
Future<bool> shareFile(Uint8List bytes, String fileName, String mimeType) async => false;
