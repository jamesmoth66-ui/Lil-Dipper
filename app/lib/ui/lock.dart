import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../core/pin_hash.dart';
import '../data/providers.dart';
import '../data/repositories.dart';

const _window = MethodChannel('lildipper/window');

Future<void> setWindowSecure(bool secure) async {
  try {
    await _window.invokeMethod<void>('setSecure', secure);
  } catch (_) {
    // Not on Android (e.g. tests).
  }
}

/// Shows [child] only after unlocking when app lock is on. Locks again after
/// [relockAfter] in the background.
class LockGate extends ConsumerStatefulWidget {
  const LockGate({super.key, required this.child});
  final Widget child;

  static const relockAfter = Duration(seconds: 30);

  @override
  ConsumerState<LockGate> createState() => _LockGateState();
}

class _LockGateState extends ConsumerState<LockGate> with WidgetsBindingObserver {
  bool _unlocked = false;
  DateTime? _backgroundedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ref.listenManual(settingsProvider.select((s) => s.value?.lockEnabled ?? false),
        (_, on) => setWindowSecure(on), fireImmediately: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused) {
      _backgroundedAt ??= DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final since = _backgroundedAt;
      _backgroundedAt = null;
      if (since != null && DateTime.now().difference(since) > LockGate.relockAfter) {
        setState(() => _unlocked = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider).value;
    final locked = settings?.lockEnabled ?? false;
    if (!locked || _unlocked) return widget.child;
    return LockScreen(
      settings: settings!,
      onUnlocked: () => setState(() => _unlocked = true),
    );
  }
}

class LockScreen extends StatefulWidget {
  const LockScreen({super.key, required this.settings, required this.onUnlocked});
  final AppSettings settings;
  final VoidCallback onUnlocked;

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  String _pin = '';
  String? _error;
  int _failures = 0;
  DateTime? _blockedUntil;

  @override
  void initState() {
    super.initState();
    if (widget.settings.lockBiometric) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _biometric());
    }
  }

  Future<void> _biometric() async {
    try {
      final ok = await LocalAuthentication().authenticate(
        localizedReason: 'Unlock Lil Dipper',
        biometricOnly: true,
      );
      if (ok && mounted) widget.onUnlocked();
    } catch (_) {
      // Cancelled or unavailable: the PIN still works.
    }
  }

  void _digit(String d) {
    final blocked = _blockedUntil;
    if (blocked != null && DateTime.now().isBefore(blocked)) return;
    if (_pin.length >= 8) return;
    setState(() {
      _pin += d;
      _error = null;
    });
  }

  void _submit() {
    final s = widget.settings;
    if (PinHash.verify(_pin, s.lockSalt!, s.lockPinHash!)) {
      widget.onUnlocked();
      return;
    }
    _failures++;
    setState(() {
      _pin = '';
      if (_failures >= 5) {
        _blockedUntil = DateTime.now().add(const Duration(seconds: 30));
        _error = 'Too many tries. Wait 30 seconds.';
        _failures = 0;
      } else {
        _error = 'Wrong PIN';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    Widget key(String label, {VoidCallback? onTap, Widget? child, String? semantics}) =>
        Padding(
          padding: const EdgeInsets.all(8),
          child: SizedBox(
            width: 72,
            height: 72,
            child: Semantics(
              label: semantics,
              button: true,
              child: FilledButton.tonal(
                style: FilledButton.styleFrom(shape: const CircleBorder(), padding: EdgeInsets.zero),
                onPressed: onTap,
                child: child ?? Text(label, style: text.headlineSmall),
              ),
            ),
          ),
        );

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.lock_outline, size: 40, color: scheme.primary),
                const SizedBox(height: 12),
                Text('Enter your PIN', style: text.titleLarge),
                const SizedBox(height: 16),
                Semantics(
                  label: '${_pin.length} digits entered',
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < (_pin.length < 4 ? 4 : _pin.length); i++)
                        Container(
                          margin: const EdgeInsets.all(6),
                          width: 14,
                          height: 14,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: i < _pin.length ? scheme.primary : null,
                            border: Border.all(color: scheme.primary, width: 2),
                          ),
                        ),
                    ],
                  ),
                ),
                SizedBox(
                  height: 28,
                  child: _error == null
                      ? null
                      : Text(_error!, style: text.bodyMedium?.copyWith(color: scheme.error)),
                ),
                for (final row in const [['1', '2', '3'], ['4', '5', '6'], ['7', '8', '9']])
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [for (final d in row) key(d, onTap: () => _digit(d))],
                  ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    key('',
                        semantics: 'Delete',
                        onTap: _pin.isEmpty
                            ? null
                            : () => setState(() => _pin = _pin.substring(0, _pin.length - 1)),
                        child: const Icon(Icons.backspace_outlined)),
                    key('0', onTap: () => _digit('0')),
                    key('',
                        semantics: 'Unlock',
                        onTap: _pin.length >= 4 ? _submit : null,
                        child: const Icon(Icons.arrow_forward)),
                  ],
                ),
                if (widget.settings.lockBiometric)
                  TextButton.icon(
                    onPressed: _biometric,
                    icon: const Icon(Icons.fingerprint),
                    label: const Text('Use fingerprint'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Asks for a new PIN twice. Returns the PIN, or null if cancelled.
Future<String?> askNewPin(BuildContext context) async {
  final first = await _askPin(context, 'Choose a PIN (4–8 digits)');
  if (first == null || !context.mounted) return null;
  final second = await _askPin(context, 'Enter the PIN again');
  if (second == null || !context.mounted) return null;
  if (first != second) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text("PINs didn't match. Try again.")));
    return null;
  }
  return first;
}

/// Asks for a PIN and checks it against the stored one.
Future<bool> confirmCurrentPin(BuildContext context, AppSettings s) async {
  final pin = await _askPin(context, 'Enter your current PIN');
  if (pin == null) return false;
  final ok = PinHash.verify(pin, s.lockSalt!, s.lockPinHash!);
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Wrong PIN')));
  }
  return ok;
}

Future<String?> _askPin(BuildContext context, String title) =>
    showDialog<String>(context: context, builder: (_) => _PinDialog(title: title));

/// Owns its controller so it is disposed only after the dialog is gone.
class _PinDialog extends StatefulWidget {
  const _PinDialog({required this.title});
  final String title;

  @override
  State<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<_PinDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _ok() {
    if (_controller.text.length >= 4) Navigator.pop(context, _controller.text);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: TextField(
          controller: _controller,
          autofocus: true,
          obscureText: true,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(8),
          ],
          decoration: const InputDecoration(labelText: 'PIN'),
          onSubmitted: (_) => _ok(),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: _ok, child: const Text('OK')),
        ],
      );
}
