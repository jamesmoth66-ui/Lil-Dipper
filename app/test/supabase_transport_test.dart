import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lil_dipper/data/secret_store.dart';
import 'package:lil_dipper/sync/supabase_transport.dart';
import 'package:lil_dipper/sync/transport.dart';

/// Request-shape tests against a fake HTTP server. The live Supabase project
/// doesn't exist yet (owner action), so these pin down the contract with
/// `supabase/migrations/*_sync.sql`.
void main() {
  const config = SupabaseConfig('https://example.supabase.co', 'anon-key');
  late List<http.Request> requests;
  late MemorySecretStore secrets;
  var now = DateTime(2026, 12, 11, 12);

  http.Response json(Object body, [int status = 200]) =>
      http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

  Map<String, Object> session(String access) => {
        'access_token': access,
        'refresh_token': 'refresh-$access',
        'expires_in': 3600,
        'user': {'id': 'user-uuid'},
      };

  MockClient server(http.Response Function(http.Request) handler) => MockClient((r) async {
        requests.add(r);
        return handler(r);
      });

  setUp(() {
    requests = [];
    secrets = MemorySecretStore();
    now = DateTime(2026, 12, 11, 12);
  });

  test('a new account sends the invite code; a refused one says so', () async {
    var refuse = false;
    final client = server((r) => refuse
        ? json({'code': 'P0001', 'message': 'invite code required'}, 500) // as the live server answers
        : json({}));
    final auth = SupabaseAuth(config, secrets, client: client, now: () => now);
    await auth.sendCode('new@example.com', inviteCode: ' J.Test ');
    expect(jsonDecode(requests[0].body), {
      'email': 'new@example.com',
      'create_user': true,
      'data': {'invite_code': 'J.Test'},
    });
    refuse = true;
    await expectLater(auth.sendCode('new@example.com', inviteCode: 'nope'), throwsA(isA<InviteCodeException>()));
  });

  test('email code sign-in stores only the refresh token', () async {
    final client = server((r) => r.url.path.endsWith('/verify') ? json(session('a1')) : json({}));
    final auth = SupabaseAuth(config, secrets, client: client, now: () => now);
    await auth.sendCode(' friend@example.com ');
    await auth.verifyCode('friend@example.com', '123456');

    expect(jsonDecode(requests[0].body), {'email': 'friend@example.com', 'create_user': true});
    expect(requests[0].headers['apikey'], 'anon-key');
    expect(jsonDecode(requests[1].body), {'type': 'email', 'email': 'friend@example.com', 'token': '123456'});
    expect(auth.userId, 'user-uuid');
    expect(secrets.values, {'sync_refresh_token': 'refresh-a1'});
    expect(await auth.accessToken(), 'a1');
  });

  test('access token is refreshed before expiry; a rejected refresh signs out', () async {
    var refreshOk = true;
    final client = server((r) {
      if (r.url.path.endsWith('/verify')) return json(session('a1'));
      if (r.url.path.endsWith('/token')) return refreshOk ? json(session('a2')) : json({'msg': 'invalid'}, 400);
      return json({});
    });
    final auth = SupabaseAuth(config, secrets, client: client, now: () => now);
    await auth.verifyCode('x@example.com', '1');
    now = now.add(const Duration(minutes: 59, seconds: 30));
    expect(await auth.accessToken(), 'a2');
    expect(requests.last.url.query, 'grant_type=refresh_token');
    expect(jsonDecode(requests.last.body), {'refresh_token': 'refresh-a1'});

    now = now.add(const Duration(hours: 2));
    refreshOk = false;
    await expectLater(auth.accessToken(), throwsA(isA<SignedOutException>()));
    expect(secrets.values, isEmpty);
  });

  test('records: push via RPC, pull by seq, errors mapped', () async {
    var pushStatus = 200;
    Map<String, Object> pushError = {};
    final client = server((r) {
      if (r.url.path.endsWith('/verify')) return json(session('tok'));
      if (r.url.path.endsWith('/rpc/push_records')) {
        return pushStatus == 200 ? http.Response('', 204) : json(pushError, pushStatus);
      }
      if (r.url.path.endsWith('/records')) {
        return json([
          {'id': 'r1', 'seq': 7, 'hlc': 'h', 'key_id': 1, 'nonce': base64.encode([1, 2]), 'ciphertext': base64.encode([3])},
        ]);
      }
      return json([]);
    });
    final auth = SupabaseAuth(config, secrets, client: client, now: () => now);
    await auth.verifyCode('x@example.com', '1');
    final t = SupabaseTransport(auth, client: client);

    await t.pushRecords([
      RemoteRecord(id: 'r1', hlc: 'h', keyId: 1, nonce: Uint8List.fromList([1, 2]), ciphertext: Uint8List.fromList([3])),
    ]);
    final push = requests.last;
    expect(push.headers['Authorization'], 'Bearer tok');
    expect(jsonDecode(push.body), {
      'batch': [
        {'id': 'r1', 'hlc': 'h', 'key_id': 1, 'nonce': 'AQI=', 'ciphertext': 'Aw=='},
      ],
    });

    final pulled = await t.pullRecords(5, limit: 100);
    expect(requests.last.url.queryParameters,
        {'select': 'id,seq,hlc,key_id,nonce,ciphertext', 'seq': 'gt.5', 'order': 'seq.asc', 'limit': '100'});
    expect([pulled.single.seq, pulled.single.nonce, pulled.single.ciphertext], [7, [1, 2], [3]]);

    pushStatus = 400;
    pushError = {'code': 'P0001', 'message': 'stale key', 'hint': 'stale_key:3'};
    await expectLater(
      t.pushRecords([RemoteRecord(id: 'r', hlc: 'h', keyId: 1, nonce: Uint8List(0), ciphertext: Uint8List(0))]),
      throwsA(isA<StaleKeyException>().having((e) => e.currentKeyId, 'current', 3)),
    );
    pushStatus = 403;
    pushError = {'code': '42501', 'message': 'not allowed'};
    await expectLater(
      t.pushRecords([RemoteRecord(id: 'r', hlc: 'h', keyId: 1, nonce: Uint8List(0), ciphertext: Uint8List(0))]),
      throwsA(isA<DeviceRevokedException>()),
    );
  });

  test('keys and devices', () async {
    final client = server((r) {
      if (r.url.path.endsWith('/verify')) return json(session('tok'));
      if (r.url.path.endsWith('/wrapped_keys') && r.method == 'GET') {
        return r.url.queryParameters['select'] == 'key_id'
            ? json([{'key_id': 4}])
            : json([{'blob': {'sealed': 'abc'}}]);
      }
      if (r.url.path.endsWith('/devices')) {
        return json([
          {'id': 'd1', 'public_key': 'pk', 'label': 'Android · AB12', 'created_at': '2026-12-11T10:00:00Z', 'revoked_at': null},
        ]);
      }
      return http.Response('', 204);
    });
    final auth = SupabaseAuth(config, secrets, client: client, now: () => now);
    await auth.verifyCode('x@example.com', '1');
    final t = SupabaseTransport(auth, client: client);

    await t.putKey('recovery', 4, {'sealed': 'abc'});
    expect(requests.last.headers['Prefer'], 'resolution=merge-duplicates,return=minimal');
    expect(requests.last.url.queryParameters['on_conflict'], 'user_id,recipient,key_id');
    expect(await t.getKey('recovery', 4), {'sealed': 'abc'});
    expect(requests.last.url.queryParameters['recipient'], 'eq.recovery');
    expect(await t.currentKeyId(), 4);

    await t.registerDevice(DeviceRecord(id: 'd1', publicKey: 'pk', label: 'Android · AB12', createdAt: now));
    expect(jsonDecode(requests.last.body), {'device': 'd1', 'public_key': 'pk', 'label': 'Android · AB12'});
    expect((await t.listDevices()).single.label, 'Android · AB12');
    await t.revokeDevice('d1');
    expect(requests.last.url.path, '/rest/v1/rpc/revoke_device');
  });
}
