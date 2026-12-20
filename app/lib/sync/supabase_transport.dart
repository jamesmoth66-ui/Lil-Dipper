import 'dart:convert';

import 'package:http/http.dart' as http;

import '../data/secret_store.dart';
import 'transport.dart';

/// Server address and public (anon) key, supplied at build time:
/// `--dart-define=SUPABASE_URL=https://xyz.supabase.co --dart-define=SUPABASE_ANON_KEY=...`
/// The anon key is public by design; row-level security protects the data.
class SupabaseConfig {
  const SupabaseConfig(this.url, this.anonKey);
  final String url;
  final String anonKey;

  static const _url = String.fromEnvironment('SUPABASE_URL');
  static const _key = String.fromEnvironment('SUPABASE_ANON_KEY');

  /// Null when this build has no sync server configured.
  static SupabaseConfig? get fromEnvironment =>
      _url.isEmpty || _key.isEmpty ? null : const SupabaseConfig(_url, _key);
}

class SyncHttpException implements Exception {
  SyncHttpException(this.status, this.message);
  final int status;
  final String message;
  @override
  String toString() => 'SyncHttpException($status: $message)';
}

class SignedOutException implements Exception {
  const SignedOutException();
}

/// The server refused a new account: no invite code, or a wrong one.
class InviteCodeException implements Exception {
  const InviteCodeException();
}

/// Email one-time-code sign-in against Supabase Auth (GoTrue REST API).
/// New accounts need the shared invite code: a trigger on the server
/// (`supabase/migrations/*_invite_code.sql`) refuses sign-ups without it.
class SupabaseAuth {
  SupabaseAuth(this.config, this.secrets, {http.Client? client, DateTime Function()? now})
      : _http = client ?? http.Client(),
        _now = now ?? DateTime.now;

  final SupabaseConfig config;
  final SecretStore secrets;
  final http.Client _http;
  final DateTime Function() _now;

  static const _refreshKey = 'sync_refresh_token';

  String? _access;
  DateTime? _expires;
  String? userId;

  Map<String, String> get _headers => {'apikey': config.anonKey, 'Content-Type': 'application/json'};

  Future<Map<String, Object?>> _post(String path, Map<String, Object?> body) async {
    final r = await _http.post(Uri.parse('${config.url}/auth/v1/$path'),
        headers: _headers, body: jsonEncode(body));
    final decoded = r.body.isEmpty ? <String, Object?>{} : (jsonDecode(r.body) as Map).cast<String, Object?>();
    if (r.statusCode >= 400) {
      throw SyncHttpException(r.statusCode, '${decoded['msg'] ?? decoded['error_description'] ?? decoded['message'] ?? 'error'}');
    }
    return decoded;
  }

  /// Emails a 6-digit code. [inviteCode] is only checked when the address
  /// has no account yet.
  Future<void> sendCode(String email, {String inviteCode = ''}) async {
    try {
      await _post('otp', {
        'email': email.trim(),
        'create_user': true,
        if (inviteCode.trim().isNotEmpty) 'data': {'invite_code': inviteCode.trim()},
      });
    } on SyncHttpException catch (e) {
      // The server's trigger refuses a missing or wrong code.
      if (e.message.contains('invite code required')) throw const InviteCodeException();
      if (e.message.contains('not authorized')) {
        throw SyncHttpException(e.status, "The sync server can't email this address yet.");
      }
      rethrow;
    }
  }

  Future<void> verifyCode(String email, String code) async =>
      _store(await _post('verify', {'type': 'email', 'email': email.trim(), 'token': code.trim()}));

  Future<void> _store(Map<String, Object?> session) async {
    _access = session['access_token'] as String;
    _expires = _now().add(Duration(seconds: (session['expires_in'] as num?)?.toInt() ?? 3600));
    userId = ((session['user'] as Map?)?['id']) as String?;
    await secrets.write(_refreshKey, session['refresh_token'] as String);
  }

  Future<bool> get hasSession async => _access != null || await secrets.read(_refreshKey) != null;

  /// A valid access token, refreshing it when it is about to expire.
  Future<String> accessToken() async {
    if (_access != null && _expires!.isAfter(_now().add(const Duration(minutes: 1)))) return _access!;
    final refresh = await secrets.read(_refreshKey);
    if (refresh == null) throw const SignedOutException();
    try {
      await _store(await _post('token?grant_type=refresh_token', {'refresh_token': refresh}));
    } on SyncHttpException catch (e) {
      if (e.status == 400 || e.status == 401) {
        await secrets.delete(_refreshKey);
        _access = null;
        throw const SignedOutException();
      }
      rethrow;
    }
    return _access!;
  }

  Future<void> signOut() async {
    final token = _access;
    _access = null;
    await secrets.delete(_refreshKey);
    if (token != null) {
      try {
        await _http.post(Uri.parse('${config.url}/auth/v1/logout'),
            headers: {..._headers, 'Authorization': 'Bearer $token'});
      } catch (_) {
        // Local sign-out is what matters.
      }
    }
  }
}

/// [SyncTransport] over Supabase's PostgREST API and the SQL functions in
/// `supabase/migrations/*_sync.sql`.
class SupabaseTransport implements SyncTransport {
  SupabaseTransport(this.auth, {http.Client? client}) : _http = client ?? http.Client();

  final SupabaseAuth auth;
  final http.Client _http;

  @override
  String get userId => auth.userId ?? (throw const SignedOutException());

  Future<Object?> _call(String method, String path, {Object? body, Map<String, String>? extra}) async {
    final token = await auth.accessToken();
    final req = http.Request(method, Uri.parse('${auth.config.url}/rest/v1/$path'))
      ..headers.addAll({
        'apikey': auth.config.anonKey,
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
        ...?extra,
      });
    if (body != null) req.body = jsonEncode(body);
    final r = await http.Response.fromStream(await _http.send(req));
    final decoded = r.body.isEmpty ? null : jsonDecode(r.body);
    if (r.statusCode >= 400) {
      final m = decoded is Map ? decoded : const {};
      final hint = '${m['hint'] ?? ''}';
      if (hint.startsWith('stale_key:')) throw StaleKeyException(int.parse(hint.substring(10)));
      if (hint == 'device_revoked' || m['code'] == '42501') throw const DeviceRevokedException();
      if (r.statusCode == 401) throw const SignedOutException();
      throw SyncHttpException(r.statusCode, '${m['message'] ?? r.reasonPhrase}');
    }
    return decoded;
  }

  @override
  Future<void> pushRecords(List<RemoteRecord> records) async {
    if (records.isEmpty) return;
    await _call('POST', 'rpc/push_records', body: {
      'batch': [
        for (final r in records)
          {
            'id': r.id,
            'hlc': r.hlc,
            'key_id': r.keyId,
            'nonce': base64.encode(r.nonce),
            'ciphertext': base64.encode(r.ciphertext),
          },
      ],
    });
  }

  @override
  Future<List<RemoteRecord>> pullRecords(int afterSeq, {int limit = 500}) async {
    final rows = await _call('GET',
        'records?select=id,seq,hlc,key_id,nonce,ciphertext&seq=gt.$afterSeq&order=seq.asc&limit=$limit') as List;
    return [
      for (final r in rows.cast<Map>())
        RemoteRecord(
          id: r['id'] as String,
          seq: (r['seq'] as num).toInt(),
          hlc: r['hlc'] as String,
          keyId: r['key_id'] as int,
          nonce: base64.decode(r['nonce'] as String),
          ciphertext: base64.decode(r['ciphertext'] as String),
        ),
    ];
  }

  @override
  Future<void> putKey(String recipient, int keyId, Map<String, Object?> blob) => _call(
        'POST',
        'wrapped_keys?on_conflict=user_id,recipient,key_id',
        body: {'recipient': recipient, 'key_id': keyId, 'blob': blob},
        extra: {'Prefer': 'resolution=merge-duplicates,return=minimal'},
      );

  @override
  Future<Map<String, Object?>?> getKey(String recipient, int keyId) async {
    final rows = await _call('GET',
        'wrapped_keys?select=blob&recipient=eq.${Uri.encodeQueryComponent(recipient)}&key_id=eq.$keyId') as List;
    return rows.isEmpty ? null : ((rows.first as Map)['blob'] as Map).cast<String, Object?>();
  }

  @override
  Future<int> currentKeyId() async {
    final rows = await _call('GET', 'wrapped_keys?select=key_id&recipient=eq.recovery&order=key_id.desc&limit=1')
        as List;
    return rows.isEmpty ? 0 : (rows.first as Map)['key_id'] as int;
  }

  @override
  Future<void> registerDevice(DeviceRecord d) => _call('POST', 'rpc/register_device',
      body: {'device': d.id, 'public_key': d.publicKey, 'label': d.label});

  @override
  Future<List<DeviceRecord>> listDevices() async {
    final rows = await _call('GET', 'devices?select=id,public_key,label,created_at,revoked_at&order=created_at.asc')
        as List;
    return [
      for (final r in rows.cast<Map>())
        DeviceRecord(
          id: r['id'] as String,
          publicKey: r['public_key'] as String,
          label: r['label'] as String,
          createdAt: DateTime.parse(r['created_at'] as String),
          revokedAt: r['revoked_at'] == null ? null : DateTime.parse(r['revoked_at'] as String),
        ),
    ];
  }

  @override
  Future<void> revokeDevice(String deviceId) => _call('POST', 'rpc/revoke_device', body: {'device': deviceId});

  @override
  Future<void> deleteAccountData() async {
    await _call('POST', 'rpc/delete_account', body: const <String, Object?>{});
    await auth.signOut();
  }
}
