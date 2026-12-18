import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

bool get canResetLocalData => true;

/// Deletes the IndexedDB database holding the encrypted blocks (it can't be
/// read without its key anyway), then reloads the page.
Future<void> resetLocalDataAndReload() async {
  final done = Completer<void>();
  final req = web.window.indexedDB.deleteDatabase('lil_dipper');
  req.onsuccess = ((web.Event _) => done.complete()).toJS;
  req.onerror = ((web.Event _) => done.complete()).toJS;
  req.onblocked = ((web.Event _) => done.complete()).toJS;
  // The app holds no IndexedDB connection on this screen, so the delete
  // shouldn't be blocked; if it is, it still runs once the page unloads.
  await done.future.timeout(const Duration(seconds: 5), onTimeout: () {});
  web.window.location.reload();
}
