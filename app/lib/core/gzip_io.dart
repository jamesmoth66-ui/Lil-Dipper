import 'dart:io' show gzip;

Future<List<int>> gzipEncode(List<int> data) async => gzip.encode(data);
Future<List<int>> gzipDecode(List<int> data) async => gzip.decode(data);
