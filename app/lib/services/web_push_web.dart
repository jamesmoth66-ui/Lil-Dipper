import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:web/web.dart' as web;

import '../data/repositories.dart';
import '../domain/push_slots.dart';
import '../sync/supabase_transport.dart';
import 'reminder_service_web.dart' show webNotificationsSupported;

@JS('Intl.DateTimeFormat')
extension type _DateTimeFormat._(JSObject _) implements JSObject {
  external factory _DateTimeFormat();
  external _ResolvedOptions resolvedOptions();
}

extension type _ResolvedOptions._(JSObject _) implements JSObject {
  external String get timeZone;
}

/// Keeps this browser's push subscription on the server in step with the
/// reminder plan. The server stores the endpoint, the times of day and the
/// time zone; pushes carry no payload, and web/sw.js decides what to show.
class WebPush {
  WebPush(this.auth, this.vapidPublicKey, {http.Client? client})
      : _http = client ?? http.Client();

  final SupabaseAuth auth;
  final String vapidPublicKey;
  final http.Client _http;
  String? _synced;

  static bool get available => webNotificationsSupported;

  Future<web.PushSubscription?> _subscription({required bool create}) async {
    final container = web.window.navigator.serviceWorker;
    await container.register('sw.js'.toJS).toDart.timeout(const Duration(seconds: 10));
    final reg = await container.ready.toDart.timeout(const Duration(seconds: 10));
    final existing = await reg.pushManager.getSubscription().toDart;
    if (existing != null || !create) return existing;
    final key = base64Url.decode(base64Url.normalize(vapidPublicKey));
    return reg.pushManager
        .subscribe(web.PushSubscriptionOptionsInit(
          userVisibleOnly: true,
          applicationServerKey: Uint8List.fromList(key).toJS,
        ))
        .toDart;
  }

  /// Subscribes (if notifications are allowed and sync is signed in) and
  /// uploads the current slots. Errors are logged, not thrown.
  Future<void> sync(AppSettings settings) async {
    try {
      if (!available || web.Notification.permission != 'granted') return;
      if (!await auth.hasSession) return;
      final slots = pushSlots(settings);
      final sub = await _subscription(create: slots.isNotEmpty);
      if (sub == null) return;
      final tz = _DateTimeFormat().resolvedOptions().timeZone;
      final state = jsonEncode([sub.endpoint, slots, tz, auth.userId]);
      if (state == _synced) return;
      final token = await auth.accessToken();
      final r = await _http.post(
        Uri.parse('${auth.config.url}/rest/v1/push_subscriptions?on_conflict=endpoint'),
        headers: {
          'apikey': auth.config.anonKey,
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
          'Prefer': 'resolution=merge-duplicates,return=minimal',
        },
        body: jsonEncode({'endpoint': sub.endpoint, 'times': slots, 'tz': tz}),
      );
      if (r.statusCode >= 300) throw SyncHttpException(r.statusCode, r.body);
      _synced = state;
    } catch (e) {
      debugPrint('Web push registration failed: $e');
    }
  }

  /// Removes this browser's subscription (before signing out).
  Future<void> unregister() async {
    try {
      final sub = await _subscription(create: false);
      if (sub == null) return;
      final token = await auth.accessToken();
      await _http.delete(
        Uri.parse('${auth.config.url}/rest/v1/push_subscriptions'
            '?endpoint=eq.${Uri.encodeQueryComponent(sub.endpoint)}'),
        headers: {'apikey': auth.config.anonKey, 'Authorization': 'Bearer $token'},
      );
      await sub.unsubscribe().toDart;
      _synced = null;
      // Reminder texts and dates kept for the service worker go too.
      await web.window.caches.delete('ld-push').toDart;
    } catch (e) {
      debugPrint('Web push unregister failed: $e');
    }
  }
}
