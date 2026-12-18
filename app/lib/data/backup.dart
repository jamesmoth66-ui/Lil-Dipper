import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart';

import '../core/gzip.dart';
import '../core/heavy.dart';
import '../core/hlc.dart';
import 'database.dart';
import 'repositories.dart' show SettingsRepository;

/// Thrown when an encrypted backup needs a passphrase that wasn't given.
class PassphraseRequired implements Exception {
  const PassphraseRequired();
}

/// Backups the user controls.
///
/// - **Format 2** (written): an encrypted `.ldbackup` file. The payload is
///   gzip-compressed JSON sealed with XChaCha20-Poly1305 under a key derived
///   from the user's passphrase with Argon2id. The header is authenticated.
/// - **Format 1** (read only): the plain JSON written by app versions 0.1.x.
///
/// Import **merges**: for each record the most recent change (by HLC) wins,
/// so importing never silently drops newer data. Settings from the backup
/// replace the device's, except device-only lock settings, which are never
/// exported.
class BackupService {
  BackupService(this._db, {this.kdfMemoryKiB = 19456, this.kdfIterations = 2});
  final AppDatabase _db;

  /// Argon2id cost. Defaults follow the OWASP minimum (19 MiB, 2 passes);
  /// stored in each file so they can be raised later.
  final int kdfMemoryKiB;
  final int kdfIterations;

  static const format = 2;
  static const appId = 'lil_dipper';
  static const fileExtension = 'ldbackup';
  static const minPassphraseLength = 8;

  // ---------------------------------------------------------------- export

  Future<Map<String, Object?>> payload({DateTime? now}) async {
    final days = await _db.select(_db.periodDays).get();
    final entries = await _db.select(_db.entries).get();
    final settings = await _db.select(_db.settings).get();
    return {
      'app': appId,
      'format': format,
      'exportedAt': (now ?? DateTime.now()).toUtc().toIso8601String(),
      'settings': [
        for (final s in settings)
          if (!SettingsRepository.isDeviceOnly(s.key))
            {'key': s.key, 'value': s.value, 'hlc': s.hlc},
      ],
      'periodDays': [
        for (final d in days) {'id': d.id, 'day': d.day, 'hlc': d.hlc, 'deleted': d.deleted},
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
            'hlc': e.hlc,
          },
      ],
    };
  }

  /// The encrypted backup file's contents.
  Future<String> exportEncrypted(String passphrase, {DateTime? now}) async {
    if (passphrase.length < minPassphraseLength) {
      throw ArgumentError('Passphrase must be at least $minPassphraseLength characters');
    }
    final plain = await gzipEncode(utf8.encode(jsonEncode(await payload(now: now))));
    final header = <String, Object?>{
      'app': appId,
      'format': format,
      'kdf': {
        'alg': 'argon2id',
        'm': kdfMemoryKiB,
        't': kdfIterations,
        'p': 1,
        'salt': base64.encode(_random(16)),
      },
      'cipher': 'xchacha20-poly1305',
      'nonce': base64.encode(_random(24)),
    };
    final key = await _deriveKey(passphrase, header['kdf'] as Map);
    final box = await Xchacha20.poly1305Aead().encrypt(
      plain,
      secretKey: key,
      nonce: base64.decode(header['nonce'] as String),
      aad: _aad(header),
    );
    return const JsonEncoder.withIndent('  ').convert({
      ...header,
      'data': base64.encode([...box.cipherText, ...box.mac.bytes]),
    });
  }

  // ---------------------------------------------------------------- import

  /// Whether [contents] is an encrypted backup (so a passphrase is needed).
  static bool isEncrypted(String contents) {
    try {
      final d = jsonDecode(contents);
      return d is Map && d['app'] == appId && d['kdf'] is Map;
    } catch (_) {
      return false;
    }
  }

  /// Merges a backup into the app. Throws [FormatException] with a
  /// user-facing message if the file isn't a valid backup or the passphrase
  /// is wrong; nothing changes in that case.
  Future<BackupSummary> import(String contents, {String? passphrase}) async {
    final Object? decoded;
    try {
      decoded = jsonDecode(contents);
    } on FormatException {
      throw const FormatException('This file is not a Lil Dipper backup.');
    }
    if (decoded is! Map || decoded['app'] != appId) {
      throw const FormatException('This file is not a Lil Dipper backup.');
    }
    final fmt = decoded['format'];
    if (fmt is! int || fmt > format) {
      throw const FormatException('This backup was made by a newer version of the app.');
    }
    final Map data;
    if (decoded['kdf'] is Map) {
      if (passphrase == null) throw const PassphraseRequired();
      data = await _decrypt(decoded.cast<String, Object?>(), passphrase);
    } else {
      data = decoded;
    }
    final _Records records;
    try {
      records = fmt == 1 ? _Records.fromV1(data) : _Records.fromV2(data);
    } catch (_) {
      throw const FormatException('The backup file is damaged or incomplete.');
    }
    return _merge(records);
  }

  Future<Map> _decrypt(Map<String, Object?> file, String passphrase) async {
    try {
      final key = await _deriveKey(passphrase, file['kdf'] as Map);
      final blob = base64.decode(file['data'] as String);
      final header = {...file}..remove('data');
      final plain = await Xchacha20.poly1305Aead().decrypt(
        SecretBox(
          blob.sublist(0, blob.length - 16),
          nonce: base64.decode(file['nonce'] as String),
          mac: Mac(blob.sublist(blob.length - 16)),
        ),
        secretKey: key,
        aad: _aad(header),
      );
      return jsonDecode(utf8.decode(await gzipDecode(plain))) as Map;
    } on SecretBoxAuthenticationError {
      throw const FormatException('Wrong passphrase, or the file is damaged.');
    } on PassphraseRequired {
      rethrow;
    } catch (_) {
      throw const FormatException('The backup file is damaged or incomplete.');
    }
  }

  Future<BackupSummary> _merge(_Records r) async {
    var changed = 0;
    await _db.transaction(() async {
      for (final h in r.allHlcs) {
        _db.clock.observe(h);
      }

      for (final d in r.periodDays) {
        final local = await (_db.select(_db.periodDays)..where((t) => t.day.equals(d.day)))
            .getSingleOrNull();
        if (local != null && !(Hlc.parse(d.hlc) > Hlc.parse(local.hlc))) continue;
        final id = local?.id ?? _db.recordId('period_day|${d.day}');
        await _db.into(_db.periodDays).insertOnConflictUpdate(
            PeriodDaysCompanion.insert(id: id, day: d.day, hlc: d.hlc, deleted: Value(d.deleted)));
        await _db.enqueue(RecordKind.periodDay, id, Hlc.parse(d.hlc));
        changed++;
      }

      for (final e in r.entries) {
        final local = await (_db.select(_db.entries)
              ..where((t) =>
                  t.day.equals(e.day.value) &
                  t.category.equals(e.category.value) &
                  t.value.equals(e.value.value)))
            .getSingleOrNull();
        final incoming = Hlc.parse(e.hlc.value!);
        if (local != null && local.hlc != null && !(incoming > Hlc.parse(local.hlc!))) continue;
        final row = local == null
            ? e.copyWith(id: Value(_db.recordId('entry|${e.day.value}|${e.category.value}|${e.value.value}')))
            : e.copyWith(id: Value(local.id), createdAt: Value(local.createdAt));
        await _db.into(_db.entries).insertOnConflictUpdate(row);
        await _db.enqueue(RecordKind.entry, row.id.value, incoming);
        changed++;
      }

      for (final s in r.settings.entries) {
        if (SettingsRepository.isDeviceOnly(s.key)) continue;
        final hlc = _db.tick();
        await _db.into(_db.settings).insert(
              SettingsCompanion.insert(key: s.key, value: s.value, hlc: Value(hlc.toString())),
              mode: InsertMode.insertOrReplace,
            );
        await _db.enqueue(RecordKind.setting, s.key, hlc);
      }
    });
    return BackupSummary(
      periodDays: r.periodDays.where((d) => !d.deleted).length,
      entries: r.entries.where((e) => e.deletedAt.value == null).length,
      changed: changed,
    );
  }

  // ---------------------------------------------------------------- crypto

  Future<SecretKey> _deriveKey(String passphrase, Map kdf) {
    if (kdf['alg'] != 'argon2id') throw const FormatException('Unsupported backup encryption.');
    final m = kdf['m'] as int, t = kdf['t'] as int, p = kdf['p'] as int;
    // Refuse absurd parameters from a crafted file (memory in KiB).
    if (m < 8192 || m > 1 << 20 || t < 1 || t > 10 || p != 1) {
      throw const FormatException('Unsupported backup encryption.');
    }
    final salt = base64.decode(kdf['salt'] as String);
    // Memory-hard on purpose; run it off the UI isolate so the app stays
    // responsive.
    return runHeavy(() async {
      final key = await Argon2id(parallelism: p, memory: m, iterations: t, hashLength: 32)
          .deriveKey(secretKey: SecretKey(utf8.encode(passphrase)), nonce: salt);
      return key.extractBytes();
    }).then(SecretKey.new);
  }

  /// Authenticated header: any change to it makes decryption fail.
  static List<int> _aad(Map header) {
    final kdf = header['kdf'] as Map;
    return utf8.encode([
      header['app'], header['format'], kdf['alg'], kdf['m'], kdf['t'], kdf['p'],
      kdf['salt'], header['cipher'], header['nonce'],
    ].join('|'));
  }

  static Uint8List _random(int n) {
    final r = Random.secure();
    return Uint8List.fromList([for (var i = 0; i < n; i++) r.nextInt(256)]);
  }

  static String? _ts(DateTime? d) => d?.toUtc().toIso8601String();
}

DateTime? _dt(Object? v) => v == null ? null : DateTime.parse(v as String);

class _Records {
  _Records(this.periodDays, this.entries, this.settings);
  final List<PeriodDayRow> periodDays;
  final List<EntriesCompanion> entries;
  final Map<String, String> settings;

  Iterable<Hlc> get allHlcs => [
        for (final d in periodDays) Hlc.parse(d.hlc),
        for (final e in entries) Hlc.parse(e.hlc.value!),
      ];

  static EntriesCompanion _entry(Map e, String hlc) => EntriesCompanion.insert(
        id: e['id'] as String,
        day: e['day'] as int,
        category: e['category'] as String,
        value: e['value'] as String,
        amount: Value((e['amount'] as num?)?.toDouble()),
        extras: Value(e['extras'] as String?),
        createdAt: _dt(e['createdAt'])!,
        updatedAt: _dt(e['updatedAt'])!,
        deletedAt: Value(_dt(e['deletedAt'])),
        hlc: Value(hlc),
      );

  factory _Records.fromV2(Map d) => _Records(
        [
          for (final p in (d['periodDays'] as List).cast<Map>())
            PeriodDayRow(
              id: p['id'] as String,
              day: p['day'] as int,
              hlc: Hlc.parse(p['hlc'] as String).toString(),
              deleted: p['deleted'] as bool,
            ),
        ],
        [
          for (final e in (d['entries'] as List).cast<Map>())
            _entry(e, Hlc.parse(e['hlc'] as String).toString()),
        ],
        {for (final s in (d['settings'] as List).cast<Map>()) s['key'] as String: s['value'] as String},
      );

  /// Format 1: period ranges and wall-clock timestamps. Each active range
  /// becomes period days; versions come from `updatedAt`.
  factory _Records.fromV1(Map d) {
    String hlc(DateTime t) => Hlc.fromDateTime(t, 'v1import').toString();
    final days = <int, DateTime>{};
    for (final p in (d['periods'] as List).cast<Map>()) {
      if (p['deletedAt'] != null) continue;
      for (var day = p['startDay'] as int; day <= (p['endDay'] as int); day++) {
        days[day] = _dt(p['updatedAt'])!;
      }
    }
    return _Records(
      [
        for (final MapEntry(key: day, value: t) in days.entries)
          PeriodDayRow(id: '', day: day, hlc: hlc(t), deleted: false),
      ],
      [
        for (final e in (d['entries'] as List).cast<Map>()) _entry(e, hlc(_dt(e['updatedAt'])!)),
      ],
      {
        for (final s in (d['settings'] as Map).entries) s.key as String: s.value as String,
      },
    );
  }

}

class BackupSummary {
  const BackupSummary({required this.periodDays, required this.entries, required this.changed});

  /// Period days and logged items in the backup.
  final int periodDays;
  final int entries;

  /// Records that were added or updated on this device.
  final int changed;
}
