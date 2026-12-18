import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

import '../domain/push_slots.dart' show pad2;

import '../domain/reminder_plan.dart';

/// Cache Storage entry the service worker (web/sw.js) reads when a push
/// arrives. It holds only what the notification will say and when, so the
/// server never needs to know.
const pushCacheName = 'ld-push';
const pushPlanKey = 'plan';

/// Whether this browser can show notifications at all. On iPhone that means
/// the app was opened from the Home Screen (iOS 16.4+).
bool get webNotificationsSupported =>
    globalContext.has('Notification') && globalContext.has('PushManager');

class ReminderService {
  List<PlannedReminder>? _applied;

  /// Asks for permission to notify. Must run from a tap (iOS requires it).
  Future<bool> requestPermission() async {
    if (!webNotificationsSupported) return false;
    try {
      final result = await web.Notification.requestPermission().toDart;
      return result.toDart == 'granted';
    } catch (e) {
      debugPrint('Notification permission failed: $e');
      return false;
    }
  }

  /// Stores [plans] for the service worker. Errors are logged, not thrown.
  Future<void> apply(List<PlannedReminder> plans) async {
    if (listEquals(plans, _applied)) return;
    try {
      final cache = await web.window.caches.open(pushCacheName).toDart;
      final body = jsonEncode({'plans': [for (final p in plans) planToJson(p)]});
      await cache.put(pushPlanKey.toJS, web.Response(body.toJS)).toDart;
      _applied = List.of(plans);
    } catch (e) {
      debugPrint('Storing the reminder plan failed: $e');
    }
  }
}

/// Local wall-clock time without a zone, e.g. `2026-12-14T09:00`.
Map<String, Object?> planToJson(PlannedReminder p) => {
      'id': p.id,
      'title': p.title,
      'body': p.body,
      'at': '${p.at.year.toString().padLeft(4, '0')}-${pad2(p.at.month)}-${pad2(p.at.day)}'
          'T${pad2(p.at.hour)}:${pad2(p.at.minute)}',
      'daily': p.daily,
      // Read by sw.js; older service workers ignore it and remind anyway.
      if (p.skip.isNotEmpty) 'skip': [for (final d in p.skip) '$d'],
    };

