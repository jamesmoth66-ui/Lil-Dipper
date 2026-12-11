import 'dart:convert';

import 'package:drift/drift.dart';

import 'database.dart';

/// Plain-JSON backup the user controls. Lock settings (PIN hash etc.) are
/// never exported, and import keeps the current device's lock settings.
class BackupService {
  BackupService(this._db);
  final AppDatabase _db;

  static const format = 1;
  static const appId = 'lil_dipper';

  /// Setting keys that stay on the device.
  static bool isDeviceOnly(String key) => key.startsWith('lock_');

  Future<String> exportJson({DateTime? now}) async {
    final periods = await _db.select(_db.periods).get();
    final entries = await _db.select(_db.entries).get();
    final settings = await _db.select(_db.settings).get();
    final data = {
      'app': appId,
      'format': format,
      'exportedAt': (now ?? DateTime.now()).toUtc().toIso8601String(),
      'settings': {
        for (final s in settings)
          if (!isDeviceOnly(s.key)) s.key: s.value,
      },
      'periods': [
        for (final p in periods)
          {
            'id': p.id,
            'startDay': p.startDay,
            'endDay': p.endDay,
            'createdAt': _ts(p.createdAt),
            'updatedAt': _ts(p.updatedAt),
            'deletedAt': _ts(p.deletedAt),
          },
      ],
      'entries': [
        for (final e in entries)
          {
            'id': e.id,
            'day': e.day,
            'category': e.category,
            'value': e.value,
            'amount': e.amount,
            'extras': e.extras,
            'createdAt': _ts(e.createdAt),
            'updatedAt': _ts(e.updatedAt),
            'deletedAt': _ts(e.deletedAt),
          },
      ],
    };
    return const JsonEncoder.withIndent('  ').convert(data);
  }

  /// Replaces all data with the backup. Throws [FormatException] if the file
  /// isn't a valid backup; nothing changes in that case.
  Future<BackupSummary> importJson(String json) async {
    final Object? decoded;
    try {
      decoded = jsonDecode(json);
    } on FormatException {
      throw const FormatException('This file is not a Lil Dipper backup.');
    }
    if (decoded is! Map || decoded['app'] != appId) {
      throw const FormatException('This file is not a Lil Dipper backup.');
    }
    if (decoded['format'] is! int || (decoded['format'] as int) > format) {
      throw const FormatException('This backup was made by a newer version of the app.');
    }

    final List<PeriodsCompanion> periods;
    final List<EntriesCompanion> entries;
    final Map<String, String> settings;
    try {
      periods = [
        for (final p in (decoded['periods'] as List).cast<Map>())
          PeriodsCompanion.insert(
            id: p['id'] as String,
            startDay: p['startDay'] as int,
            endDay: p['endDay'] as int,
            createdAt: _dt(p['createdAt'])!,
            updatedAt: _dt(p['updatedAt'])!,
            deletedAt: Value(_dt(p['deletedAt'])),
          ),
      ];
      entries = [
        for (final e in (decoded['entries'] as List).cast<Map>())
          EntriesCompanion.insert(
            id: e['id'] as String,
            day: e['day'] as int,
            category: e['category'] as String,
            value: e['value'] as String,
            amount: Value((e['amount'] as num?)?.toDouble()),
            extras: Value(e['extras'] as String?),
            createdAt: _dt(e['createdAt'])!,
            updatedAt: _dt(e['updatedAt'])!,
            deletedAt: Value(_dt(e['deletedAt'])),
          ),
      ];
      settings = {
        for (final s in (decoded['settings'] as Map).entries)
          if (!isDeviceOnly(s.key as String)) s.key as String: s.value as String,
      };
    } catch (_) {
      throw const FormatException('The backup file is damaged or incomplete.');
    }

    await _db.transaction(() async {
      await _db.delete(_db.periods).go();
      await _db.delete(_db.entries).go();
      await (_db.delete(_db.settings)..where((t) => t.key.like('lock\\_%', escapeChar: '\\').not())).go();
      await _db.batch((b) {
        b.insertAll(_db.periods, periods);
        b.insertAll(_db.entries, entries);
        b.insertAll(
          _db.settings,
          [for (final s in settings.entries) SettingsCompanion.insert(key: s.key, value: s.value)],
          mode: InsertMode.insertOrReplace,
        );
      });
    });
    return BackupSummary(
      periods: periods.where((p) => p.deletedAt.value == null).length,
      entries: entries.where((e) => e.deletedAt.value == null).length,
    );
  }

  static String? _ts(DateTime? d) => d?.toUtc().toIso8601String();
  static DateTime? _dt(Object? v) => v == null ? null : DateTime.parse(v as String);
}

class BackupSummary {
  const BackupSummary({required this.periods, required this.entries});
  final int periods;
  final int entries;
}
