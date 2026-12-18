import 'dart:async';
import 'dart:isolate';

Future<T> runHeavy<T>(FutureOr<T> Function() computation) => Isolate.run(computation);
