import 'dart:convert';

import 'package:drift/drift.dart';

import '../core/hlc.dart';
import '../data/database.dart';
import '../data/repositories.dart' show SettingsRepository;
import '../domain/categories.dart';
import 'sync_crypto.dart';
import 'transport.dart';

/// Every account key this device has seen, by key id. Old keys are kept so
/// records written before a rotation can still be read.
class Keyring {
  Keyring(Iterable<AccountKeys> keys) : _byId = {for (final k in keys) k.keyId: k} {
    if (_byId.isEmpty) throw ArgumentError('empty keyring');
  }

  final Map<int, AccountKeys> _byId;

  AccountKeys get current => _byId[_byId.keys.reduce((a, b) => a > b ? a : b)]!;
  AccountKeys? operator [](int keyId) => _byId[keyId];
  void add(AccountKeys k) => _byId[k.keyId] = k;

  String encode() => jsonEncode([for (final k in _byId.values) base64.encode(k.encode())]);
  factory Keyring.decode(String s) =>
      Keyring([for (final e in jsonDecode(s) as List) AccountKeys.decode(base64.decode(e as String))]);
}

/// A record arrived encrypted under a key this device doesn't hold yet.
class MissingKeyException implements Exception {
  const MissingKeyException(this.keyId);
  final int keyId;
}

class SyncReport {
  const SyncReport({required this.pulled, required this.applied, required this.pushed});
  final int pulled;
  final int applied;
  final int pushed;
  @override
  String toString() => 'SyncReport(pulled: $pulled, applied: $applied, pushed: $pushed)';
}

/// Text placed between two versions of a note edited on two devices at once,
/// so neither is lost.
const noteConflictSeparator = '\n\n— Also written on another device —\n';

/// Pulls remote changes, merges them (newest HLC wins), and pushes the
/// outbox. Safe to run repeatedly and to interrupt at any point: the cursor
/// only advances after a page is merged, and outbox rows are only removed
/// once the server has accepted that exact version.
class SyncEngine {
  SyncEngine(this.db, this.transport, this.keyring, {this.refreshKeyring});

  final AppDatabase db;
  final SyncTransport transport;
  Keyring keyring;

  /// Fetches newer account keys after a rotation (see `AccountService`).
  final Future<Keyring> Function()? refreshKeyring;

  static const pageSize = 500;
  static const pushBatch = 200;

  Future<SyncReport> sync() async {
    var pulled = 0, applied = 0, pushed = 0;
    for (var attempt = 0;; attempt++) {
      try {
        final p = await _pull();
        pulled += p.$1;
        applied += p.$2;
        pushed += await _push();
        break;
      } on StaleKeyException {
        if (attempt >= 2 || refreshKeyring == null) rethrow;
        keyring = await refreshKeyring!();
      } on MissingKeyException {
        if (attempt >= 2 || refreshKeyring == null) rethrow;
        keyring = await refreshKeyring!();
      }
    }
    await _setMeta('sync_last_at', DateTime.now().toUtc().toIso8601String());
    return SyncReport(pulled: pulled, applied: applied, pushed: pushed);
  }

  // ------------------------------------------------------------------ pull

  Future<(int, int)> _pull() async {
    var pulled = 0, applied = 0;
    while (true) {
      final cursor = int.tryParse(await _meta('sync_cursor') ?? '') ?? 0;
      final page = await transport.pullRecords(cursor, limit: pageSize);
      if (page.isEmpty) break;
      final decoded = <(RemoteRecord, Map<String, Object?>)>[];
      for (final r in page) {
        final keys = keyring[r.keyId];
        if (keys == null) throw MissingKeyException(r.keyId);
        decoded.add((r, await decryptRecord(keys.dek, r.keyId, transport.userId, r.id, r.hlc, r.nonce, r.ciphertext)));
      }
      await db.transaction(() async {
        for (final (r, body) in decoded) {
          if (await _merge(Hlc.parse(r.hlc), body)) applied++;
        }
        await _setMeta('sync_cursor', '${page.last.seq}');
      });
      pulled += page.length;
      if (page.length < pageSize) break;
    }
    return (pulled, applied);
  }

  /// Applies one remote record if it is newer than the local one.
  Future<bool> _merge(Hlc remote, Map<String, Object?> b) async {
    db.clock.observe(remote);
    final del = b['del'] == true;
    switch (b['t']) {
      case RecordKind.periodDay:
        final day = b['day'] as int;
        final local = await (db.select(db.periodDays)..where((t) => t.day.equals(day))).getSingleOrNull();
        if (local != null && !(remote > Hlc.parse(local.hlc))) return false;
        final id = local?.id ?? db.recordId('period_day|$day');
        await db.into(db.periodDays).insertOnConflictUpdate(
            PeriodDaysCompanion.insert(id: id, day: day, hlc: '$remote', deleted: Value(del)));
        await _dequeue(RecordKind.periodDay, id);
        return true;

      case RecordKind.entry:
        final day = b['day'] as int, category = b['category'] as String, value = b['value'] as String;
        final local = await (db.select(db.entries)
              ..where((t) => t.day.equals(day) & t.category.equals(category) & t.value.equals(value)))
            .getSingleOrNull();
        final localHlc = local?.hlc == null ? null : Hlc.parse(local!.hlc!);
        final remoteWins = localHlc == null || remote > localHlc;

        if (local != null && category == Category.note.name && await _conflictingNote(local, b)) {
          // Both sides edited the note since they last agreed: keep both.
          final newer = remoteWins ? b['extras'] as String : local.extras!;
          final older = remoteWins ? local.extras! : b['extras'] as String;
          final hlc = db.tick();
          await (db.update(db.entries)..where((t) => t.id.equals(local.id))).write(EntriesCompanion(
            extras: Value('$newer$noteConflictSeparator$older'),
            deletedAt: const Value(null),
            updatedAt: Value(DateTime.now()),
            hlc: Value('$hlc'),
          ));
          await db.enqueue(RecordKind.entry, local.id, hlc);
          return true;
        }
        if (!remoteWins) return false;

        final updatedAt = DateTime.parse(b['updatedAt'] as String);
        final row = EntriesCompanion.insert(
          id: local?.id ?? db.recordId('entry|$day|$category|$value'),
          day: day,
          category: category,
          value: value,
          amount: Value((b['amount'] as num?)?.toDouble()),
          extras: Value(b['extras'] as String?),
          createdAt: local?.createdAt ?? DateTime.parse(b['createdAt'] as String),
          updatedAt: updatedAt,
          deletedAt: Value(del ? updatedAt : null),
          hlc: Value('$remote'),
        );
        await db.into(db.entries).insertOnConflictUpdate(row);
        await _dequeue(RecordKind.entry, row.id.value);
        return true;

      case RecordKind.setting:
        final key = b['key'] as String;
        if (SettingsRepository.isDeviceOnly(key)) return false;
        final local = await (db.select(db.settings)..where((t) => t.key.equals(key))).getSingleOrNull();
        if (local?.hlc != null && !(remote > Hlc.parse(local!.hlc!))) return false;
        await db.into(db.settings).insert(
              SettingsCompanion.insert(key: key, value: b['value'] as String, hlc: Value('$remote')),
              mode: InsertMode.insertOrReplace,
            );
        await _dequeue(RecordKind.setting, key);
        return true;
    }
    return false; // Unknown type from a newer app version: ignore.
  }

  /// True when the local note has unsynced edits and the remote note is a
  /// different live text: neither version may be dropped.
  Future<bool> _conflictingNote(EntryRow local, Map<String, Object?> remote) async {
    if (local.deletedAt != null || remote['del'] == true) return false;
    final remoteText = remote['extras'] as String?;
    if (remoteText == null || local.extras == null || remoteText == local.extras) return false;
    if (local.extras!.contains(remoteText) || remoteText.contains(local.extras!)) return false;
    final pending = await (db.select(db.outbox)
          ..where((t) => t.kind.equals(RecordKind.entry) & t.recordId.equals(local.id)))
        .getSingleOrNull();
    return pending != null;
  }

  Future<void> _dequeue(String kind, String id) =>
      (db.delete(db.outbox)..where((t) => t.kind.equals(kind) & t.recordId.equals(id))).go();

  // ------------------------------------------------------------------ push

  Future<int> _push() async {
    var pushed = 0;
    while (true) {
      final batch = await (db.select(db.outbox)..limit(pushBatch)).get();
      if (batch.isEmpty) return pushed;
      final keys = keyring.current;
      final records = <RemoteRecord>[];
      final sent = <OutboxRow, String>{};
      for (final o in batch) {
        final local = await _localRecord(o.kind, o.recordId);
        if (local == null) {
          await _dequeue(o.kind, o.recordId); // row gone or device-only
          continue;
        }
        final id = await serverRecordId(keys, local.naturalKey);
        final e = await encryptRecord(keys, transport.userId, id, local.hlc, local.body);
        records.add(RemoteRecord(id: id, hlc: local.hlc, keyId: keys.keyId, nonce: e.nonce, ciphertext: e.ciphertext));
        sent[o] = local.hlc;
      }
      if (records.isNotEmpty) await transport.pushRecords(records);
      // Only clear rows that weren't changed again while pushing.
      await db.transaction(() async {
        for (final MapEntry(key: o, value: hlc) in sent.entries) {
          await (db.delete(db.outbox)
                ..where((t) => t.kind.equals(o.kind) & t.recordId.equals(o.recordId) & t.hlc.equals(hlc)))
              .go();
          // An outbox row whose hlc was older than the row's is also done.
          await (db.delete(db.outbox)
                ..where((t) =>
                    t.kind.equals(o.kind) &
                    t.recordId.equals(o.recordId) &
                    t.hlc.isSmallerThanValue(hlc)))
              .go();
        }
      });
      pushed += records.length;
      if (batch.length < pushBatch) return pushed;
    }
  }

  Future<({String naturalKey, String hlc, Map<String, Object?> body})?> _localRecord(
      String kind, String id) async {
    switch (kind) {
      case RecordKind.periodDay:
        final r = await (db.select(db.periodDays)..where((t) => t.id.equals(id))).getSingleOrNull();
        if (r == null) return null;
        return (
          naturalKey: 'period_day|${r.day}',
          hlc: r.hlc,
          body: {'t': kind, 'v': 1, 'del': r.deleted, 'day': r.day},
        );
      case RecordKind.entry:
        final r = await (db.select(db.entries)..where((t) => t.id.equals(id))).getSingleOrNull();
        if (r == null) return null;
        return (
          naturalKey: 'entry|${r.day}|${r.category}|${r.value}',
          hlc: r.hlc ?? '${db.tick()}',
          body: {
            't': kind,
            'v': 1,
            'del': r.deletedAt != null,
            'day': r.day,
            'category': r.category,
            'value': r.value,
            'amount': r.amount,
            'extras': r.extras,
            'createdAt': r.createdAt.toUtc().toIso8601String(),
            'updatedAt': r.updatedAt.toUtc().toIso8601String(),
          },
        );
      case RecordKind.setting:
        if (SettingsRepository.isDeviceOnly(id)) return null;
        final r = await (db.select(db.settings)..where((t) => t.key.equals(id))).getSingleOrNull();
        if (r == null) return null;
        return (
          naturalKey: 'setting|${r.key}',
          hlc: r.hlc ?? '${db.tick()}',
          body: {'t': kind, 'v': 1, 'key': r.key, 'value': r.value},
        );
    }
    return null;
  }

  // ------------------------------------------------------------------ meta

  Future<String?> _meta(String key) async =>
      (await (db.select(db.localMeta)..where((t) => t.key.equals(key))).getSingleOrNull())?.value;

  Future<void> _setMeta(String key, String value) => db
      .into(db.localMeta)
      .insert(LocalMetaCompanion.insert(key: key, value: value), mode: InsertMode.insertOrReplace);
}

/// Queues every local record for upload: used when a device joins an
/// account, so existing local data is merged into it rather than lost.
Future<void> enqueueAll(AppDatabase db) => db.transaction(() async {
      for (final d in await db.select(db.periodDays).get()) {
        await db.enqueue(RecordKind.periodDay, d.id, Hlc.parse(d.hlc));
      }
      for (final e in await db.select(db.entries).get()) {
        await db.enqueue(RecordKind.entry, e.id, e.hlc == null ? db.tick() : Hlc.parse(e.hlc!));
      }
      for (final s in await db.select(db.settings).get()) {
        if (SettingsRepository.isDeviceOnly(s.key)) continue;
        await db.enqueue(RecordKind.setting, s.key, s.hlc == null ? db.tick() : Hlc.parse(s.hlc!));
      }
    });
