import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/data/database.dart';
import 'package:lil_dipper/data/providers.dart';
import 'package:lil_dipper/data/secret_store.dart';
import 'package:lil_dipper/sync/account.dart';
import 'package:lil_dipper/sync/supabase_transport.dart';
import 'package:lil_dipper/sync/sync_crypto.dart';
import 'package:lil_dipper/sync/sync_providers.dart';
import 'package:lil_dipper/sync/transport.dart';
import 'package:lil_dipper/ui/sync_screen.dart';
import 'package:material_ui/material_ui.dart';

class FakeBackend implements SyncBackend {
  FakeBackend(MemoryServer server) : transport = server.connect('user-1');
  bool _signedIn = false;
  @override
  final MemoryTransport transport;

  /// When set, sendCode waits for it, like a real network call, so a test can
  /// look at the screen while the request is still in flight.
  Completer<void>? holdSendCode;
  String? lastInviteCode;
  @override
  Future<void> sendCode(String email, {String inviteCode = ''}) async {
    lastInviteCode = inviteCode;
    if (inviteCode == 'wrong') throw const InviteCodeException();
    await holdSendCode?.future;
  }
  @override
  Future<void> verifyCode(String email, String code) async {
    if (code != '123456') throw SyncHttpException(400, 'Invalid or expired code');
    _signedIn = true;
  }

  @override
  Future<bool> get signedIn async => _signedIn;
  @override
  Future<void> signOut() async => _signedIn = false;
}

void main() {
  testWidgets('without a server configured, explains that sync is unavailable', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [syncBackendProvider.overrideWithValue(null)],
      child: const MaterialApp(home: SyncScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Sync is not set up in this version'), findsOneWidget);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
  });

  testWidgets('sign in, set up the first device and confirm the recovery code', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    final secrets = MemorySecretStore();
    final backend = FakeBackend(MemoryServer());
    final account = AccountService(db, secrets, recoveryKdf: const KdfParams(memoryKiB: 8192, iterations: 1));

    Future<void> settle() => tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    Future<void> step() async {
      await settle();
      await tester.pump();
      await settle();
      await tester.pump();
    }

    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        secretStoreProvider.overrideWithValue(secrets),
        syncBackendProvider.overrideWithValue(backend),
        accountServiceProvider.overrideWithValue(account),
      ],
      child: const MaterialApp(home: SyncScreen()),
    ));
    await step();
    expect(find.text('Sign in with your email'), findsOneWidget);

    expect(find.text('Invite code'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'friend@example.com');
    await tester.enterText(find.byType(TextField).last, 'wrong');
    await tester.tap(find.text('Send code'));
    await step();
    expect(find.textContaining("invite code isn't right"), findsOneWidget);
    expect(find.text('6-digit code'), findsNothing);

    await tester.enterText(find.byType(TextField).last, 'J.Test');
    backend.holdSendCode = Completer<void>();
    await tester.tap(find.text('Send code'));
    await tester.pump(); // a frame while the request is in flight (progress bar shown)
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    backend.holdSendCode!.complete();
    await step();
    // The form must survive the busy frame: email kept, code field shown.
    expect(find.text('friend@example.com'), findsOneWidget);
    expect(find.text('6-digit code'), findsOneWidget);
    expect(find.text('Invite code'), findsNothing);
    expect(backend.lastInviteCode, 'J.Test');
    await tester.enterText(find.byType(TextField).last, '000000');
    await tester.tap(find.text('Sign in'));
    await step();
    expect(find.text('Invalid or expired code'), findsOneWidget);

    await tester.enterText(find.byType(TextField).last, '123456');
    await tester.tap(find.text('Sign in'));
    await step();
    expect(find.text('This is my first device'), findsOneWidget);

    await tester.tap(find.text('This is my first device'));
    await step();
    await step();
    expect(find.text('Save your recovery code'), findsOneWidget);
    final code = (tester.widget<SelectableText>(find.byType(SelectableText))).data!;
    expect(isValidRecoveryCode(code), isTrue);

    await tester.tap(find.text("I've saved it"));
    await step();
    await tester.enterText(find.byType(TextField), 'XXXX YYYY');
    await tester.tap(find.text('Confirm'));
    await step();
    expect(find.textContaining("doesn't match"), findsOneWidget);

    final groups = code.split('-');
    await tester.enterText(find.byType(TextField), '${groups[1].toLowerCase()} ${groups[4]}');
    await tester.tap(find.text('Confirm'));
    await step();
    await step();
    expect(await account.state(), SyncState.active);
    expect(find.text('This device'), findsOneWidget);
    expect(find.text('Delete synced data'), findsOneWidget);

    // Dispose the tree (stops the sync timers), let snack bars time out.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
    await tester.runAsync(db.close);
  });
}
