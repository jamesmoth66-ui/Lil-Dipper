import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

Future<List<int>> gzipEncode(List<int> data) =>
    _pipe(data, web.CompressionStream('gzip') as web.ReadableWritablePair);
Future<List<int>> gzipDecode(List<int> data) =>
    _pipe(data, web.DecompressionStream('gzip') as web.ReadableWritablePair);

Future<List<int>> _pipe(List<int> data, web.ReadableWritablePair transform) async {
  final blob = web.Blob([Uint8List.fromList(data).toJS].toJS);
  final out = blob.stream().pipeThrough(transform);
  final buffer = await web.Response(out).arrayBuffer().toDart;
  return buffer.toDart.asUint8List();
}
