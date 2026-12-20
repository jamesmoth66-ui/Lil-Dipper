import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import '../data/secret_store.dart';
import '../services/web_push.dart';
import 'account.dart';
import 'supabase_transport.dart';
import 'transport.dart';

/// Sign-in plus a transport: what the sync screen needs from a server.
abstract class SyncBackend {
  Future<void> sendCode(String email, {String inviteCode = ''});
  Future<void> verifyCode(String email, String code);
  Future<bool> get signedIn;
  Future<void> signOut();
  SyncTransport get transport;
}

class SupabaseBackend implements SyncBackend {
  SupabaseBackend(SupabaseConfig config, SecretStore secrets) : auth = SupabaseAuth(config, secrets) {
    transport = SupabaseTransport(auth);
  }

  final SupabaseAuth auth;
  @override
  late final SyncTransport transport;

  @override
  Future<void> sendCode(String email, {String inviteCode = ''}) =>
      auth.sendCode(email, inviteCode: inviteCode);
  @override
  Future<void> verifyCode(String email, String code) => auth.verifyCode(email, code);

  @override
  Future<bool> get signedIn async {
    if (!await auth.hasSession) return false;
    try {
      await auth.accessToken(); // also restores userId after a restart
      return true;
    } on SignedOutException {
      return false;
    }
  }

  @override
  Future<void> signOut() async {
    // Web: stop this browser's reminder pushes first (no-op elsewhere).
    await WebPush(auth, '').unregister();
    await auth.signOut();
  }
}

/// Null when this build has no sync server configured.
final syncBackendProvider = Provider<SyncBackend?>((ref) {
  final config = SupabaseConfig.fromEnvironment;
  if (config == null) return null;
  return SupabaseBackend(config, ref.watch(secretStoreProvider));
});

/// Public VAPID key for Web Push, supplied at build time like the server
/// address (`--dart-define=WEB_PUSH_PUBLIC_KEY=...`). Web only.
const _webPushPublicKey = String.fromEnvironment('WEB_PUSH_PUBLIC_KEY');

/// Null unless this is a web build with sync and push configured.
final webPushProvider = Provider<WebPush?>((ref) {
  if (!kIsWeb || _webPushPublicKey.isEmpty) return null;
  final backend = ref.watch(syncBackendProvider);
  if (backend is! SupabaseBackend) return null;
  return WebPush(backend.auth, _webPushPublicKey);
});

final accountServiceProvider =
    Provider((ref) => AccountService(ref.watch(databaseProvider), ref.watch(secretStoreProvider)));

String platformName() {
  if (kIsWeb) {
    // "iOS web" etc., so the device list tells the home-screen app apart.
    return switch (defaultTargetPlatform) {
      TargetPlatform.iOS => 'iOS web',
      TargetPlatform.android => 'Android web',
      _ => 'web',
    };
  }
  try {
    return Platform.operatingSystem;
  } catch (_) {
    return 'device';
  }
}

enum SyncPhase { off, idle, syncing, error }

class SyncStatus {
  const SyncStatus(this.phase, {this.lastSyncedAt, this.message});
  final SyncPhase phase;
  final DateTime? lastSyncedAt;
  final String? message;
}

/// Runs sync in the background while it is switched on: at start, when the
/// app comes back to the foreground, a few seconds after local changes, and
/// every few minutes. Never more than one sync at a time.
class SyncController extends Notifier<SyncStatus> {
  static const debounce = Duration(seconds: 4);
  static const period = Duration(minutes: 5);

  Timer? _debounce;
  Timer? _periodic;
  StreamSubscription<Object?>? _outboxSub;
  bool _running = false;
  bool _again = false;

  @override
  SyncStatus build() {
    ref.onDispose(() {
      _debounce?.cancel();
      _stopTimers();
    });
    Future.microtask(start);
    return const SyncStatus(SyncPhase.off);
  }

  AccountService get _account => ref.read(accountServiceProvider);

  /// Re-reads the account state and (re)starts the timers.
  Future<void> start() async {
    _stopTimers();
    final on = ref.read(syncBackendProvider) != null && await _account.state() == SyncState.active;
    final last = on ? await _account.lastSyncedAt() : null;
    if (!ref.mounted) return;
    // start() can overlap with itself; stop anything a concurrent call set up.
    _stopTimers();
    if (!on) {
      state = const SyncStatus(SyncPhase.off);
      return;
    }
    state = SyncStatus(SyncPhase.idle, lastSyncedAt: last);
    final db = ref.read(databaseProvider);
    _outboxSub = db.select(db.outbox).watch().skip(1).listen((rows) {
      if (rows.isNotEmpty) schedule();
    });
    _periodic = Timer.periodic(period, (_) => syncNow());
    unawaited(syncNow());
  }

  void _stopTimers() {
    _periodic?.cancel();
    _periodic = null;
    _outboxSub?.cancel();
    _outboxSub = null;
  }

  void schedule() {
    _debounce?.cancel();
    _debounce = Timer(debounce, syncNow);
  }

  Future<void> syncNow() async {
    final backend = ref.read(syncBackendProvider);
    if (backend == null || state.phase == SyncPhase.off) return;
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    final previous = state.lastSyncedAt;
    state = SyncStatus(SyncPhase.syncing, lastSyncedAt: previous);
    try {
      do {
        _again = false;
        if (!await backend.signedIn) throw const SignedOutException();
        await (await _account.engine(backend.transport)).sync();
      } while (_again);
      final last = await _account.lastSyncedAt();
      _set(SyncStatus(SyncPhase.idle, lastSyncedAt: last));
    } on DeviceRevokedException {
      await _account.leave();
      _set(const SyncStatus(SyncPhase.off,
          message: 'This device was removed from sync by another device. Your data on it is unchanged.'));
    } on SignedOutException {
      _set(SyncStatus(SyncPhase.error,
          lastSyncedAt: previous, message: 'Signed out. Sign in again to keep syncing.'));
    } catch (e) {
      // Usually offline: changes stay queued and go out next time.
      _set(SyncStatus(SyncPhase.error,
          lastSyncedAt: previous, message: "Couldn't reach the sync server. Changes are saved and will sync later."));
      debugPrint('Sync failed: ${e.runtimeType}');
    } finally {
      _running = false;
    }
  }

  void _set(SyncStatus s) {
    if (ref.mounted) state = s;
  }
}

final syncControllerProvider = NotifierProvider<SyncController, SyncStatus>(SyncController.new);
