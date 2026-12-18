import 'dart:async';

/// No isolates on the web: run inline, after letting a frame paint first so
/// any progress indicator shown before the call appears.
Future<T> runHeavy<T>(FutureOr<T> Function() computation) async {
  await Future<void>.delayed(const Duration(milliseconds: 50));
  return computation();
}
