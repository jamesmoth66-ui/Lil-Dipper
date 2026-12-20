import 'dart:async';

import 'package:cryptography/cryptography.dart' show SecretBoxAuthenticationError;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../sync/account.dart';
import '../sync/supabase_transport.dart';
import '../sync/sync_crypto.dart';
import '../sync/sync_providers.dart';
import '../sync/transport.dart';

/// Settings → Sync across devices.
class SyncScreen extends ConsumerStatefulWidget {
  const SyncScreen({super.key});

  @override
  ConsumerState<SyncScreen> createState() => _SyncScreenState();
}

enum _Step { loading, unavailable, signIn, choose, showRecovery, pending, enterRecovery, active }

class _SyncScreenState extends ConsumerState<SyncScreen> {
  _Step _step = _Step.loading;
  bool _busy = false;
  String? _recoveryCode;
  String? _pairingCode;
  Timer? _poll;

  SyncBackend? get _backend => ref.read(syncBackendProvider);
  AccountService get _account => ref.read(accountServiceProvider);

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final backend = _backend;
    if (backend == null) return setState(() => _step = _Step.unavailable);
    final s = await _account.state();
    if (!mounted) return;
    if (s == SyncState.active) return setState(() => _step = _Step.active);
    if (!await backend.signedIn) return mounted ? setState(() => _step = _Step.signIn) : null;
    if (s == SyncState.pending) {
      _pairingCode ??= await _account.requestJoin(backend.transport, label: AccountService.deviceLabel(platformName()));
      _startPolling();
      return mounted ? setState(() => _step = _Step.pending) : null;
    }
    if (mounted) setState(() => _step = _Step.choose);
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } on SecretBoxAuthenticationError {
      _say("That recovery code doesn't match this account.");
    } on AccountExistsException {
      _say('An account already exists for this email. Add this device to it instead.');
    } on NoAccountException {
      _say('No sync account exists yet. Set it up on your first device.');
    } on InviteCodeException {
      _say("That invite code isn't right. New accounts need the code you were given.");
    } on SyncHttpException catch (e) {
      _say(e.message);
    } on SignedOutException {
      _say('Please sign in again.');
      setState(() => _step = _Step.signIn);
    } catch (e) {
      _say("Couldn't reach the sync server. Check your connection and try again.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _say(String text) {
    if (!mounted) return;
    // A new message replaces the last one instead of queueing behind it.
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  void _startPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 3), (_) async {
      try {
        if (await _account.tryCompleteJoin(_backend!.transport)) {
          _poll?.cancel();
          await ref.read(syncControllerProvider.notifier).start();
          if (mounted) setState(() => _step = _Step.active);
        }
      } catch (_) {
        // Offline: keep waiting.
      }
    });
  }

  String get _label => AccountService.deviceLabel(platformName());

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Sync across devices')),
      body: AbsorbPointer(
        absorbing: _busy,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Always occupies the first slot, so showing it doesn't shift the
            // step below and throw away its state (typed email, "code sent").
            SizedBox(height: 4, child: _busy ? const LinearProgressIndicator() : null),
            ...switch (_step) {
              _Step.loading => [const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()))],
              _Step.unavailable => _unavailable(),
              _Step.signIn => [_SignIn(onSignedIn: _refresh, run: _run)],
              _Step.choose => _choose(),
              _Step.showRecovery => [_RecoveryCodeView(code: _recoveryCode!, onDone: _finishSetUp)],
              _Step.pending => _pending(),
              _Step.enterRecovery => [_EnterRecovery(run: _run, onJoined: _finishSetUp)],
              _Step.active => [const _ActiveSync()],
            },
          ],
        ),
      ),
    );
  }

  List<Widget> _unavailable() => const [
        _Explainer(
          icon: Icons.cloud_off_outlined,
          title: 'Sync is not set up in this version',
          body: 'Your data stays on this device. Sync needs a server that has not been set up yet. '
              'When it is, you will be able to turn sync on here. Everything is encrypted on '
              'your device before it is sent.',
        ),
      ];

  List<Widget> _choose() => [
        const _Explainer(
          icon: Icons.devices_outlined,
          title: 'Use Lil Dipper on more than one device',
          body: 'Everything is encrypted on this device before it is sent, with keys only your '
              'devices hold. The server cannot read your data.',
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          icon: const Icon(Icons.add_circle_outline),
          label: const Text('This is my first device'),
          onPressed: () => _run(() async {
            _recoveryCode = await _account.createAccount(_backend!.transport, label: _label);
            setState(() => _step = _Step.showRecovery);
          }),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          icon: const Icon(Icons.phonelink_outlined),
          label: const Text('Add this device to my account'),
          onPressed: () => _run(() async {
            _pairingCode = await _account.requestJoin(_backend!.transport, label: _label);
            _startPolling();
            setState(() => _step = _Step.pending);
          }),
        ),
        TextButton(
          onPressed: () => setState(() => _step = _Step.enterRecovery),
          child: const Text('I have a recovery code'),
        ),
      ];

  List<Widget> _pending() => [
        const _Explainer(
          icon: Icons.phonelink_lock_outlined,
          title: 'Approve on your other device',
          body: 'On a device that already syncs, open Settings → Sync across devices. Approve '
              'this device only if it shows the same code:',
        ),
        const SizedBox(height: 16),
        Center(
          child: Semantics(
            label: 'Pairing code ${_pairingCode?.split('').join(' ')}',
            child: Text(_pairingCode ?? '', style: _codeStyle(context, 40)),
          ),
        ),
        const SizedBox(height: 16),
        const Center(child: Text('Waiting for approval…')),
        const SizedBox(height: 16),
        TextButton(
          onPressed: () => _run(() async {
            _poll?.cancel();
            await _account.leave();
            setState(() => _step = _Step.choose);
          }),
          child: const Text('Cancel'),
        ),
      ];

  Future<void> _finishSetUp() async {
    await ref.read(syncControllerProvider.notifier).start();
    if (mounted) setState(() => _step = _Step.active);
  }
}

TextStyle? _codeStyle(BuildContext context, double size) => Theme.of(context).textTheme.headlineMedium?.copyWith(
      fontSize: size,
      fontFeatures: const [FontFeature.tabularFigures()],
      letterSpacing: 4,
      fontWeight: FontWeight.w300,
    );

class _Explainer extends StatelessWidget {
  const _Explainer({required this.icon, required this.title, required this.body});
  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 32, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 12),
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              Text(body),
            ],
          ),
        ),
      );
}

class _SignIn extends ConsumerStatefulWidget {
  const _SignIn({required this.onSignedIn, required this.run});
  final Future<void> Function() onSignedIn;
  final Future<void> Function(Future<void> Function()) run;

  @override
  ConsumerState<_SignIn> createState() => _SignInState();
}

class _SignInState extends ConsumerState<_SignIn> {
  final _email = TextEditingController();
  final _code = TextEditingController();
  final _invite = TextEditingController();
  bool _sent = false;

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _invite.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final backend = ref.read(syncBackendProvider)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Explainer(
          icon: Icons.mail_outline,
          title: 'Sign in with your email',
          body: 'Enter your email and, the first time, the invite code you were given. '
              'We will send you a 6-digit code. Your email is the only thing the server can read.',
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _email,
          enabled: !_sent,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          decoration: const InputDecoration(labelText: 'Email'),
        ),
        if (!_sent)
          TextField(
            controller: _invite,
            autocorrect: false,
            enableSuggestions: false,
            textCapitalization: TextCapitalization.none,
            decoration: const InputDecoration(
              labelText: 'Invite code',
              helperText: 'Only needed the first time',
            ),
          ),
        if (_sent)
          TextField(
            controller: _code,
            keyboardType: TextInputType.number,
            autofillHints: const [AutofillHints.oneTimeCode],
            maxLength: 6,
            decoration: const InputDecoration(labelText: '6-digit code'),
          ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: () => widget.run(() async {
            if (!_sent) {
              await backend.sendCode(_email.text, inviteCode: _invite.text);
              setState(() => _sent = true);
            } else {
              await backend.verifyCode(_email.text, _code.text);
              await widget.onSignedIn();
            }
          }),
          child: Text(_sent ? 'Sign in' : 'Send code'),
        ),
        if (_sent) TextButton(onPressed: () => setState(() => _sent = false), child: const Text('Use a different email')),
      ],
    );
  }
}

/// Shows the new recovery code once and checks the user saved it.
class _RecoveryCodeView extends StatefulWidget {
  const _RecoveryCodeView({required this.code, required this.onDone});
  final String code;
  final Future<void> Function() onDone;

  @override
  State<_RecoveryCodeView> createState() => _RecoveryCodeViewState();
}

class _RecoveryCodeViewState extends State<_RecoveryCodeView> {
  bool _confirming = false;
  final _check = TextEditingController();
  String? _error;

  // The user re-types two groups to show they kept the code.
  List<String> get _groups => widget.code.split('-');
  static const _asked = [1, 4];

  @override
  void dispose() {
    _check.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_confirming) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Explainer(
            icon: Icons.key_outlined,
            title: 'Save your recovery code',
            body: 'If you lose all your devices, this code is the only way to get your synced data '
                'back. Nobody else has it, including us. Write it down or keep it in a password manager.',
          ),
          const SizedBox(height: 16),
          SelectableText(widget.code, textAlign: TextAlign.center, style: _codeStyle(context, 22)),
          const SizedBox(height: 8),
          TextButton.icon(
            icon: const Icon(Icons.copy),
            label: const Text('Copy'),
            onPressed: () => Clipboard.setData(ClipboardData(text: widget.code)),
          ),
          const SizedBox(height: 8),
          FilledButton(onPressed: () => setState(() => _confirming = true), child: const Text("I've saved it")),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('To check, type groups ${_asked[0] + 1} and ${_asked[1] + 1} of your code, separated by a space.'),
        TextField(
          controller: _check,
          textCapitalization: TextCapitalization.characters,
          decoration: InputDecoration(labelText: 'Groups ${_asked[0] + 1} and ${_asked[1] + 1}', errorText: _error),
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: () async {
            final parts = _check.text.trim().toUpperCase().split(RegExp(r'[\s-]+'));
            final ok = parts.length == 2 &&
                normaliseRecoveryCode(parts[0]) == _groups[_asked[0]] &&
                normaliseRecoveryCode(parts[1]) == _groups[_asked[1]];
            if (!ok) return setState(() => _error = "That doesn't match. Check the code you saved.");
            await widget.onDone();
          },
          child: const Text('Confirm'),
        ),
        TextButton(onPressed: () => setState(() => _confirming = false), child: const Text('Show the code again')),
      ],
    );
  }
}

class _EnterRecovery extends ConsumerStatefulWidget {
  const _EnterRecovery({required this.run, required this.onJoined});
  final Future<void> Function(Future<void> Function()) run;
  final Future<void> Function() onJoined;

  @override
  ConsumerState<_EnterRecovery> createState() => _EnterRecoveryState();
}

class _EnterRecoveryState extends ConsumerState<_EnterRecovery> {
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Explainer(
            icon: Icons.key_outlined,
            title: 'Enter your recovery code',
            body: 'Use this if none of your other devices are available.',
          ),
          TextField(
            controller: _code,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(labelText: 'Recovery code', hintText: 'XXXX-XXXX-…'),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => widget.run(() async {
              if (!isValidRecoveryCode(_code.text)) throw SecretBoxAuthenticationError();
              await ref.read(accountServiceProvider).joinWithRecoveryCode(
                    ref.read(syncBackendProvider)!.transport,
                    _code.text,
                    label: AccountService.deviceLabel(platformName()),
                  );
              await widget.onJoined();
            }),
            child: const Text('Restore'),
          ),
        ],
      );
}

/// Status, devices, approvals and data controls once sync is on.
class _ActiveSync extends ConsumerStatefulWidget {
  const _ActiveSync();

  @override
  ConsumerState<_ActiveSync> createState() => _ActiveSyncState();
}

class _ActiveSyncState extends ConsumerState<_ActiveSync> {
  late Future<_Devices> _devices = _load();

  SyncTransport get _t => ref.read(syncBackendProvider)!.transport;
  AccountService get _account => ref.read(accountServiceProvider);

  Future<_Devices> _load() async {
    final me = await _account.deviceId();
    final pending = await _account.pendingDevices(_t);
    final pendingIds = {for (final p in pending) p.device.id};
    final all = await _t.listDevices();
    return _Devices(me, pending, [for (final d in all) if (!d.revoked && !pendingIds.contains(d.id)) d]);
  }

  void _reload() => setState(() => _devices = _load());

  Future<bool> _confirm(String title, String body, String action, {bool destructive = false}) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            FilledButton(
              style: destructive ? FilledButton.styleFrom(backgroundColor: Theme.of(c).colorScheme.error) : null,
              onPressed: () => Navigator.pop(c, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _guard(Future<void> Function() f) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await f();
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text("Couldn't reach the sync server. Try again.")));
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(syncControllerProvider);
    final last = status.lastSyncedAt;
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: ListTile(
            leading: Icon(switch (status.phase) {
              SyncPhase.syncing => Icons.sync,
              SyncPhase.error => Icons.cloud_off_outlined,
              _ => Icons.cloud_done_outlined,
            }),
            title: Text(switch (status.phase) {
              SyncPhase.syncing => 'Syncing…',
              SyncPhase.error => 'Not synced right now',
              _ => last == null ? 'Sync is on' : 'Synced ${_ago(last)}',
            }),
            subtitle: Text(status.message ?? 'End-to-end encrypted'),
            trailing: TextButton(
              onPressed: status.phase == SyncPhase.syncing
                  ? null
                  : () => ref.read(syncControllerProvider.notifier).syncNow().then((_) => _reload()),
              child: const Text('Sync now'),
            ),
          ),
        ),
        FutureBuilder<_Devices>(
          future: _devices,
          builder: (context, snap) {
            if (snap.hasError) return const ListTile(title: Text("Couldn't load devices"));
            final d = snap.data;
            if (d == null) return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (d.pending.isNotEmpty) ...[
                  Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 4), child: Text('Waiting for approval', style: text.titleSmall)),
                  for (final p in d.pending)
                    ListTile(
                      leading: const Icon(Icons.phonelink_lock_outlined),
                      title: Text(p.device.label),
                      subtitle: const Text('Wants to join'),
                      trailing: FilledButton(
                        onPressed: () async {
                          final ok = await _confirm(
                            'Approve ${p.device.label}?',
                            'Only approve if the new device shows this code:\n\n${p.code}\n\n'
                                "If it doesn't match, or you didn't just set up a device, cancel.",
                            'Codes match, approve',
                          );
                          if (ok) await _guard(() => _account.approve(_t, p.device));
                          _reload();
                        },
                        child: const Text('Review'),
                      ),
                    ),
                ],
                Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 4), child: Text('Devices', style: text.titleSmall)),
                for (final dev in d.active)
                  ListTile(
                    leading: Icon(dev.id == d.me ? Icons.smartphone : Icons.devices_other_outlined),
                    title: Text(dev.label),
                    subtitle: Text(dev.id == d.me ? 'This device' : 'Added ${_date(dev.createdAt)}'),
                    trailing: dev.id == d.me
                        ? null
                        : IconButton(
                            tooltip: 'Remove ${dev.label}',
                            icon: const Icon(Icons.remove_circle_outline),
                            onPressed: () async {
                              final ok = await _confirm(
                                'Remove ${dev.label}?',
                                'It will stop syncing and cannot read anything written from now on. '
                                    'Data already on that device stays there. Your keys will be replaced; this takes a moment.',
                                'Remove',
                                destructive: true,
                              );
                              if (ok) await _guard(() => _account.revoke(_t, dev.id));
                              _reload();
                            },
                          ),
                  ),
              ],
            );
          },
        ),
        const Divider(height: 32),
        ListTile(
          leading: const Icon(Icons.key_outlined),
          title: const Text('New recovery code'),
          subtitle: const Text('The old code stops working'),
          onTap: () async {
            if (!await _confirm('Make a new recovery code?', 'Your current recovery code will stop working.', 'Continue')) return;
            String? code;
            await _guard(() async => code = await _account.regenerateRecoveryCode(_t));
            if (code == null || !context.mounted) return;
            await showDialog<void>(
              context: context,
              builder: (c) => AlertDialog(
                title: const Text('Your new recovery code'),
                content: SelectableText(code!, style: _codeStyle(c, 20)),
                actions: [
                  TextButton(onPressed: () => Clipboard.setData(ClipboardData(text: code!)), child: const Text('Copy')),
                  FilledButton(onPressed: () => Navigator.pop(c), child: const Text("I've saved it")),
                ],
              ),
            );
          },
        ),
        ListTile(
          leading: const Icon(Icons.sync_disabled),
          title: const Text('Turn off sync on this device'),
          subtitle: const Text('Your data stays on this device'),
          onTap: () async {
            if (!await _confirm('Turn off sync here?', 'This device stops syncing. Its data stays here, and your other devices keep syncing.', 'Turn off')) return;
            await _account.leave();
            await ref.read(syncBackendProvider)!.signOut();
            await ref.read(syncControllerProvider.notifier).start();
            if (context.mounted) Navigator.pop(context);
          },
        ),
        ListTile(
          leading: Icon(Icons.delete_forever_outlined, color: Theme.of(context).colorScheme.error),
          title: Text('Delete synced data', style: TextStyle(color: Theme.of(context).colorScheme.error)),
          subtitle: const Text('Removes everything from the server and closes your sync account. Data on your devices stays.'),
          onTap: () async {
            if (!await _confirm(
              'Delete all synced data?',
              'This permanently deletes your encrypted data, keys and devices from the server and closes your sync account. '
                  'It cannot be undone. Data already on your devices is not deleted.',
              'Delete',
              destructive: true,
            )) {
              return;
            }
            await _guard(() => _account.deleteSyncedData(_t));
            await ref.read(syncControllerProvider.notifier).start();
            if (context.mounted) Navigator.pop(context);
          },
        ),
      ],
    );
  }

  static String _date(DateTime d) => '${d.toLocal().day}/${d.toLocal().month}/${d.toLocal().year}';

  static String _ago(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'just now';
    if (d.inHours < 1) return '${d.inMinutes} min ago';
    if (d.inDays < 1) return '${d.inHours} h ago';
    return 'on ${_date(t)}';
  }
}

class _Devices {
  const _Devices(this.me, this.pending, this.active);
  final String? me;
  final List<PendingDevice> pending;
  final List<DeviceRecord> active;
}
