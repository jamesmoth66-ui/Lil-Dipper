import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../core/local_date.dart';
import '../core/pin_hash.dart';
import '../data/providers.dart';
import '../data/repositories.dart';
import 'lock.dart';
import 'theme.dart';

const _goalLabels = {
  Goal.track: 'Track my cycle',
  Goal.conceive: 'Get pregnant',
  Goal.avoid: 'Avoid pregnancy',
};

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider).value;
    if (s == null) return const Center(child: CircularProgressIndicator());
    SettingsRepository repo() => ref.read(settingsRepositoryProvider);
    final text = Theme.of(context).textTheme;

    Widget header(String label) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
          child: Text(label, style: text.titleSmall?.copyWith(color: Theme.of(context).colorScheme.primary)),
        );

    Future<void> toggleReminder(String key, bool on) async {
      if (on) {
        final granted = await ref.read(reminderServiceProvider).requestPermission();
        if (!granted && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Notifications are off for Lil Dipper. Turn them on in Android settings.'),
          ));
        }
      }
      await repo().setAll({key: '$on'});
    }

    Future<void> pickTime(String key, ReminderTime current) async {
      final t = await showTimePicker(
        context: context,
        initialTime: TimeOfDay(hour: current.hour, minute: current.minute),
      );
      if (t != null) await repo().setAll({key: ReminderTime(t.hour, t.minute).toString()});
    }

    return ListView(
      children: [
        header('Cycle'),
        ListTile(
          title: const Text('Goal'),
          subtitle: Text(_goalLabels[s.goal]!),
          onTap: () async {
            final g = await showDialog<Goal>(
              context: context,
              builder: (context) => SimpleDialog(
                title: const Text('Goal'),
                children: [
                  for (final e in _goalLabels.entries)
                    ListTile(
                      title: Text(e.value),
                      leading: Icon(e.key == s.goal ? Icons.check : null),
                      onTap: () => Navigator.pop(context, e.key),
                    ),
                ],
              ),
            );
            if (g != null) await repo().setAll({'goal': g.name});
          },
        ),
        ListTile(
          title: const Text('Usual cycle length'),
          subtitle: const Text('Used until two full cycles are logged'),
          trailing: Text(days(s.cycleLength)),
          onTap: () async {
            final v = await _pickNumber(context, 'Usual cycle length', s.cycleLength, 15, 60);
            if (v != null) await repo().setAll({'cycle_length': '$v'});
          },
        ),
        ListTile(
          title: const Text('Usual period length'),
          trailing: Text(days(s.periodLength)),
          onTap: () async {
            final v = await _pickNumber(context, 'Usual period length', s.periodLength, 1, 14);
            if (v != null) await repo().setAll({'period_length': '$v'});
          },
        ),

        header('Reminders'),
        SwitchListTile(
          title: const Text('Period coming'),
          subtitle: Text(
            '${s.remindPeriodDaysBefore == 0 ? 'On the day' : '${days(s.remindPeriodDaysBefore)} before'}'
            ' at ${s.remindPeriodTime}',
          ),
          value: s.remindPeriod,
          onChanged: (on) => toggleReminder('remind_period', on),
        ),
        if (s.remindPeriod) ...[
          ListTile(
            contentPadding: const EdgeInsets.only(left: 32, right: 16),
            title: const Text('Days before'),
            trailing: Text('${s.remindPeriodDaysBefore}'),
            onTap: () async {
              final v = await _pickNumber(context, 'Days before', s.remindPeriodDaysBefore, 0, 7,
                  unit: false);
              if (v != null) await repo().setAll({'remind_period_days': '$v'});
            },
          ),
          ListTile(
            contentPadding: const EdgeInsets.only(left: 32, right: 16),
            title: const Text('Time'),
            trailing: Text('${s.remindPeriodTime}'),
            onTap: () => pickTime('remind_period_time', s.remindPeriodTime),
          ),
        ],
        SwitchListTile(
          title: const Text('Daily pill'),
          subtitle: Text('Every day at ${s.remindPillTime}'),
          value: s.remindPill,
          onChanged: (on) => toggleReminder('remind_pill', on),
        ),
        if (s.remindPill)
          ListTile(
            contentPadding: const EdgeInsets.only(left: 32, right: 16),
            title: const Text('Time'),
            trailing: Text('${s.remindPillTime}'),
            onTap: () => pickTime('remind_pill_time', s.remindPillTime),
          ),
        SwitchListTile(
          title: const Text('Daily logging nudge'),
          subtitle: Text('Every day at ${s.remindLogTime}'),
          value: s.remindLog,
          onChanged: (on) => toggleReminder('remind_log', on),
        ),
        if (s.remindLog)
          ListTile(
            contentPadding: const EdgeInsets.only(left: 32, right: 16),
            title: const Text('Time'),
            trailing: Text('${s.remindLogTime}'),
            onTap: () => pickTime('remind_log_time', s.remindLogTime),
          ),

        header('Privacy'),
        SwitchListTile(
          title: const Text('App lock'),
          subtitle: const Text('Ask for a PIN when opening the app. Also hides the app in recent apps.'),
          value: s.lockEnabled,
          onChanged: (on) async {
            if (on) {
              final pin = await askNewPin(context);
              if (pin == null) return;
              final salt = PinHash.newSalt();
              await repo().setAll({
                'lock_salt': salt,
                'lock_pin_hash': PinHash.hash(pin, salt),
                'lock_enabled': 'true',
              });
            } else if (await confirmCurrentPin(context, s)) {
              await repo().remove(['lock_enabled', 'lock_pin_hash', 'lock_salt', 'lock_biometric']);
            }
          },
        ),
        if (s.lockEnabled) ...[
          _BiometricTile(settings: s),
          ListTile(
            title: const Text('Change PIN'),
            onTap: () async {
              if (!await confirmCurrentPin(context, s) || !context.mounted) return;
              final pin = await askNewPin(context);
              if (pin == null) return;
              final salt = PinHash.newSalt();
              await repo().setAll({'lock_salt': salt, 'lock_pin_hash': PinHash.hash(pin, salt)});
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('PIN changed')));
              }
            },
          ),
        ],

        header('Your data'),
        ListTile(
          leading: const Icon(Icons.upload_file_outlined),
          title: const Text('Export backup'),
          subtitle: const Text('Save everything to a JSON file you choose'),
          onTap: () => _export(context, ref),
        ),
        ListTile(
          leading: const Icon(Icons.download_outlined),
          title: const Text('Import backup'),
          subtitle: const Text('Replace all data with a backup file'),
          onTap: () => _import(context, ref),
        ),

        header('About'),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 4, 16, 32),
          child: Text(
            'Lil Dipper keeps everything on this phone. There is no account and no tracking. '
            'Predictions are estimates, not medical advice, and not a method of contraception.',
          ),
        ),
      ],
    );
  }

  Future<void> _export(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final json = await ref.read(backupServiceProvider).exportJson();
      final uri = await FilePicker.saveFile(
        fileName: 'lil-dipper-backup-${LocalDate.today()}.json',
        bytes: Uint8List.fromList(utf8.encode(json)),
        mimeType: 'application/json',
      );
      if (uri != null) messenger.showSnackBar(const SnackBar(content: Text('Backup saved')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Export failed: $e')));
    }
  }

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Replace all data?'),
        content: const Text(
          'Importing replaces everything currently in the app with the backup. '
          'Export a backup first if you want to keep it.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Choose file')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final files = await FilePicker.pickFiles(dialogTitle: 'Choose a Lil Dipper backup');
      if (files.isEmpty) return;
      final json = utf8.decode(await files.first.readAsBytes());
      final summary = await ref.read(backupServiceProvider).importJson(json);
      messenger.showSnackBar(SnackBar(
        content: Text('Imported ${summary.periods} periods and ${summary.entries} entries'),
      ));
    } on FormatException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Import failed: $e')));
    }
  }
}

class _BiometricTile extends ConsumerStatefulWidget {
  const _BiometricTile({required this.settings});
  final AppSettings settings;

  @override
  ConsumerState<_BiometricTile> createState() => _BiometricTileState();
}

class _BiometricTileState extends ConsumerState<_BiometricTile> {
  late final Future<bool> _available = () async {
    try {
      final auth = LocalAuthentication();
      return await auth.canCheckBiometrics && (await auth.getAvailableBiometrics()).isNotEmpty;
    } catch (_) {
      return false;
    }
  }();

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
        future: _available,
        builder: (context, snap) {
          final available = snap.data ?? false;
          return SwitchListTile(
            title: const Text('Unlock with fingerprint'),
            subtitle: available ? null : const Text('No fingerprint set up on this device'),
            value: widget.settings.lockBiometric && available,
            onChanged: available
                ? (on) => ref.read(settingsRepositoryProvider).setAll({'lock_biometric': '$on'})
                : null,
          );
        },
      );
}

Future<int?> _pickNumber(BuildContext context, String title, int value, int min, int max,
    {bool unit = true}) {
  var current = value;
  return showDialog<int>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(title),
        content: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              tooltip: 'Decrease',
              icon: const Icon(Icons.remove),
              onPressed: current > min ? () => setState(() => current--) : null,
            ),
            SizedBox(
              width: 88,
              child: Text(unit ? days(current) : '$current',
                  textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
            ),
            IconButton(
              tooltip: 'Increase',
              icon: const Icon(Icons.add),
              onPressed: current < max ? () => setState(() => current++) : null,
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, current), child: const Text('Save')),
        ],
      ),
    ),
  );
}
