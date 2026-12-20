import 'package:flutter/foundation.dart' show kIsWeb;
import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../core/local_date.dart';
import '../core/pin_hash.dart';
import '../data/backup.dart';
import '../data/flo_importer.dart';
import '../data/providers.dart';
import '../data/repositories.dart';
import '../domain/csv_export.dart';
import '../domain/flo_import.dart';
import '../domain/pill.dart';
import '../services/file_share.dart';
import '../services/web_push.dart';
import '../sync/sync_providers.dart';
import 'lock.dart';
import 'sync_screen.dart';
import 'theme.dart';

const _goalLabels = {
  Goal.track: 'Track my cycle',
  Goal.conceive: 'Get pregnant',
  Goal.avoid: 'Avoid pregnancy',
};

const _appearanceLabels = {
  Appearance.system: 'Match my phone',
  Appearance.light: 'Light',
  Appearance.dark: 'Dark',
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
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(kIsWeb ? webReminderHelp() : 'Notifications are off for Lil Dipper. Turn them on in Android settings.'),
          ));
        } else if (kIsWeb) {
          final backend = ref.read(syncBackendProvider);
          final signedIn = backend != null && await backend.signedIn;
          if ((!signedIn || ref.read(webPushProvider) == null) && context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('Reminders on the web need sync. Sign in under Sync across devices.'),
            ));
          }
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

        header('Pill'),
        SwitchListTile(
          title: const Text('Track my pill'),
          subtitle: const Text('Shows your pack on Today. Pill reminders skip pill-free days and days you have logged.'),
          value: s.pillPack != null,
          onChanged: (on) async {
            if (!on) {
              // Logged pills stay in the log; only the pack setup goes.
              // Blanked rather than removed, so the change syncs.
              await repo().setAll({'pill_pack_start': '', 'pill_active_days': '', 'pill_free_days': ''});
              return;
            }
            final layout = await _pickPillLayout(context, null);
            if (layout == null || !context.mounted) return;
            final start = await _pickPackStart(context, LocalDate.today());
            if (start == null) return;
            await repo().setAll({
              'pill_pack_start': '$start',
              'pill_active_days': '${layout.active}',
              'pill_free_days': '${layout.free}',
            });
          },
        ),
        if (s.pillPack case final pack?) ...[
          ListTile(
            contentPadding: const EdgeInsets.only(left: 32, right: 16),
            title: const Text('Pack'),
            subtitle: Text(pillLayoutLabel(pack.active, pack.free)),
            onTap: () async {
              final layout = await _pickPillLayout(context, (active: pack.active, free: pack.free));
              if (layout == null) return;
              // Keep today's place in the pack where it can be kept.
              await repo().setAll({
                'pill_pack_start': '${pack.dayOf(LocalDate.today())?.packStart ?? pack.start}',
                'pill_active_days': '${layout.active}',
                'pill_free_days': '${layout.free}',
              });
            },
          ),
          ListTile(
            contentPadding: const EdgeInsets.only(left: 32, right: 16),
            title: const Text('This pack started'),
            trailing: Text(formatShort(pack.dayOf(LocalDate.today())?.packStart ?? pack.start)),
            onTap: () async {
              final start = await _pickPackStart(context, pack.dayOf(LocalDate.today())?.packStart ?? pack.start);
              if (start != null) await repo().setAll({'pill_pack_start': '$start'});
            },
          ),
          const ListTile(
            dense: true,
            contentPadding: EdgeInsets.only(left: 32, right: 16),
            leading: Icon(Icons.info_outline),
            title: Text('If your pack has placebo pills you take every day, choose "A pill every day". '
                'While you track a pill, fertile-window and ovulation estimates are hidden. '
                'If you\'ve missed a pill, check your pill\'s leaflet or ask a pharmacist.'),
          ),
        ],

        header('Reminders'),
        if (kIsWeb)
          const ListTile(
            dense: true,
            leading: Icon(Icons.info_outline),
            title: Text('On iPhone, reminders need Lil Dipper opened from your Home Screen '
                'and sync switched on. The server only learns the times, never why.'),
          ),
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
          subtitle: Text(s.pillPack == null
              ? 'Every day at ${s.remindPillTime}'
              : kIsWeb
                  // iPhone shows every push, so a skipped day still shows the logging nudge.
                  ? 'Pill days at ${s.remindPillTime}. On days already logged or pill-free, '
                      'you get the logging nudge instead'
                  : 'Pill days at ${s.remindPillTime}, unless already logged'),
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

        header('Display'),
        ListTile(
          title: const Text('Appearance'),
          subtitle: Text(_appearanceLabels[s.appearance]!),
          onTap: () async {
            final a = await showDialog<Appearance>(
              context: context,
              builder: (context) => SimpleDialog(
                title: const Text('Appearance'),
                children: [
                  for (final e in _appearanceLabels.entries)
                    ListTile(
                      title: Text(e.value),
                      leading: Icon(e.key == s.appearance ? Icons.check : null),
                      onTap: () => Navigator.pop(context, e.key),
                    ),
                ],
              ),
            );
            if (a != null) await repo().setAll({'device_appearance': a.name});
          },
        ),
        header('Privacy'),
        SwitchListTile(
          title: const Text('App lock'),
          subtitle: Text(kIsWeb
              ? 'Ask for a PIN when opening the app.'
              : 'Ask for a PIN when opening the app. Also hides the app in recent apps.'),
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
          if (!kIsWeb) _BiometricTile(settings: s),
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
          leading: const Icon(Icons.sync_outlined),
          title: const Text('Sync across devices'),
          subtitle: const Text('End-to-end encrypted'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SyncScreen())),
        ),
        ListTile(
          leading: const Icon(Icons.upload_file_outlined),
          title: const Text('Export backup'),
          subtitle: const Text('Save an encrypted copy, protected by a passphrase'),
          onTap: () => _export(context, ref),
        ),
        ListTile(
          leading: const Icon(Icons.table_chart_outlined),
          title: const Text('Export spreadsheet (CSV)'),
          subtitle: const Text('Your log as a table for Numbers, Excel or Google Sheets'),
          onTap: () => _exportCsv(context, ref),
        ),
        ListTile(
          leading: const Icon(Icons.download_outlined),
          title: const Text('Import backup'),
          subtitle: const Text('Merge a backup file into this app'),
          onTap: () => _import(context, ref),
        ),
        ListTile(
          leading: const Icon(Icons.move_to_inbox_outlined),
          title: const Text('Import from Flo'),
          subtitle: const Text('Your periods and logs from a Flo data export'),
          onTap: () => _importFlo(context, ref),
        ),

        header('About'),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 4, 16, 32),
          child: Text(
            'Lil Dipper keeps everything on this device, encrypted. Sync is optional and end-to-end encrypted. There is no tracking. '
            'Predictions are estimates, not medical advice, and not a method of contraception.',
          ),
        ),
      ],
    );
  }

  Future<void> _export(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final passphrase = await showDialog<String>(
      context: context,
      builder: (_) => const PassphraseDialog(confirm: true),
    );
    if (passphrase == null || !context.mounted) return;
    try {
      final contents = await _busy(context, 'Encrypting…',
          ref.read(backupServiceProvider).exportEncrypted(passphrase));
      final fileName = 'lil-dipper-${LocalDate.today()}.${BackupService.fileExtension}';
      final bytes = Uint8List.fromList(utf8.encode(contents));
      if (kIsWeb) {
        // Web: the share sheet (Save to Files on iPhone) needs a fresh tap,
        // and the encryption above took too long to count as one.
        if (!context.mounted) return;
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Backup ready'),
            content: const Text('Save it somewhere safe, such as Files or iCloud Drive. '
                'It is encrypted with your passphrase.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
              FilledButton(
                onPressed: () async {
                  final nav = Navigator.of(context);
                  try {
                    if (!await shareFile(bytes, fileName, 'application/octet-stream')) {
                      await FilePicker.saveFile(
                          fileName: fileName, bytes: bytes, mimeType: 'application/octet-stream');
                    }
                  } catch (e) {
                    messenger.showSnackBar(SnackBar(content: Text('Saving failed: $e')));
                  } finally {
                    nav.pop();
                  }
                },
                child: const Text('Save backup'),
              ),
            ],
          ),
        );
        return;
      }
      final uri = await FilePicker.saveFile(
        fileName: fileName,
        bytes: bytes,
        mimeType: 'application/octet-stream',
      );
      if (uri != null) messenger.showSnackBar(const SnackBar(content: Text('Encrypted backup saved')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Export failed: $e')));
    }
  }

  Future<void> _exportCsv(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final periods = await ref.read(periodRepositoryProvider).all();
      final log = await ref.read(entryRepositoryProvider).everything();
      final settings = ref.read(settingsProvider).value;
      final out = buildLogCsv(
        periods: periods,
        values: log.values,
        notes: log.notes,
        fahrenheit: settings?.fahrenheit ?? false,
        tags: settings?.tagLabels ?? const {},
      );
      if (out.days == 0) {
        messenger.showSnackBar(const SnackBar(content: Text('Nothing logged yet')));
        return;
      }
      // The byte order mark makes Excel read accented letters correctly.
      final bytes = Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(out.csv)]);
      final fileName = 'lil-dipper-log-${LocalDate.today()}.csv';
      const mime = 'text/csv';
      if (!context.mounted) return;
      final save = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Export spreadsheet'),
          content: Text('${out.days} ${out.days == 1 ? 'day' : 'days'} of your log, notes included. '
              'This file is not encrypted: anyone who can open it can read it.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                if (!kIsWeb) return Navigator.pop(context, true);
                // Web: the share sheet needs this tap (Save to Files on iPhone).
                final nav = Navigator.of(context);
                try {
                  if (!await shareFile(bytes, fileName, mime)) {
                    await FilePicker.saveFile(fileName: fileName, bytes: bytes, mimeType: mime);
                  }
                } catch (e) {
                  messenger.showSnackBar(SnackBar(content: Text('Saving failed: $e')));
                } finally {
                  nav.pop(false);
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      );
      if (save != true) return;
      final uri = await FilePicker.saveFile(fileName: fileName, bytes: bytes, mimeType: mime);
      if (uri != null) messenger.showSnackBar(const SnackBar(content: Text('Spreadsheet saved')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Export failed: $e')));
    }
  }

  /// Shows a non-dismissible progress dialog while [work] runs.
  static Future<T> _busy<T>(BuildContext context, String label, Future<T> work) async {
    final nav = Navigator.of(context, rootNavigator: true);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 20),
            Expanded(child: Text(label)),
          ]),
        ),
      ),
    );
    try {
      return await work;
    } finally {
      nav.pop();
    }
  }

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Import a backup?'),
        content: const Text(
          'The backup is merged with what is already here: for each day, the most '
          'recent change wins. Settings are taken from the backup. Your app lock stays as it is.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Choose file')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      final files = await FilePicker.pickFiles(dialogTitle: 'Choose a Lil Dipper backup');
      if (files.isEmpty) return;
      final contents = utf8.decode(await files.first.readAsBytes());
      String? passphrase;
      if (BackupService.isEncrypted(contents)) {
        if (!context.mounted) return;
        passphrase = await showDialog<String>(
          context: context,
          builder: (_) => const PassphraseDialog(confirm: false),
        );
        if (passphrase == null) return;
      }
      if (!context.mounted) return;
      final summary = await _busy(context, 'Opening backup…',
          ref.read(backupServiceProvider).import(contents, passphrase: passphrase));
      messenger.showSnackBar(SnackBar(
        content: Text('Backup merged: ${summary.changed} changes applied'),
      ));
    } on FormatException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Import failed: $e')));
    }
  }
  Future<void> _importFlo(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final go = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Import from Flo'),
        content: const SingleChildScrollView(
          child: Text(
            'First get your data from Flo: in the Flo app, ask for a copy of your data '
            '(Profile or Menu, then your data or privacy settings, or ask Flo support). '
            'Choose the JSON format. Flo emails you the file.\n\n'
            'Then choose that file here. It is read on this device only. Your periods, '
            'symptoms, moods and notes are added to what is already here; nothing you '
            'logged in Lil Dipper is replaced.',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Choose file')),
        ],
      ),
    );
    if (go != true || !context.mounted) return;
    try {
      final files = await FilePicker.pickFiles(dialogTitle: 'Choose your Flo export (JSON)');
      if (files.isEmpty) return;
      final flo = FloExport.parse(utf8.decode(await files.first.readAsBytes(), allowMalformed: true));
      if (!context.mounted) return;
      final range = floRangeLabel(flo);
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Add this to Lil Dipper?'),
          content: Text([
            '${flo.periods.length} periods${range.isEmpty ? '' : ' ($range)'}',
            '${flo.loggedDays} days with symptoms, moods or notes',
            if (flo.skipped > 0) '${flo.skipped} items couldn\'t be read and will be left out',
          ].join('\n')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Import')),
          ],
        ),
      );
      if (ok != true || !context.mounted) return;
      final importer = FloImporter(
        ref.read(databaseProvider),
        ref.read(periodRepositoryProvider),
        ref.read(entryRepositoryProvider),
      );
      final added = await _busy(context, 'Importing…', importer.apply(flo));
      messenger.showSnackBar(SnackBar(
        content: Text(added == 0 ? 'Nothing new to add: it was already here' : 'Imported from Flo: $added items added'),
      ));
    } on FormatException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Import failed: $e')));
    }
  }
}

/// Asks for a backup passphrase; with [confirm], asks twice and enforces the
/// minimum length.
class PassphraseDialog extends StatefulWidget {
  const PassphraseDialog({super.key, required this.confirm});
  final bool confirm;

  @override
  State<PassphraseDialog> createState() => _PassphraseDialogState();
}

class _PassphraseDialogState extends State<PassphraseDialog> {
  final _first = TextEditingController();
  final _second = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _first.dispose();
    _second.dispose();
    super.dispose();
  }

  void _submit() {
    final p = _first.text;
    if (widget.confirm) {
      if (p.length < BackupService.minPassphraseLength) {
        setState(() => _error = 'Use at least ${BackupService.minPassphraseLength} characters');
        return;
      }
      if (p != _second.text) {
        setState(() => _error = "Passphrases don't match");
        return;
      }
    }
    if (p.isEmpty) return;
    Navigator.pop(context, p);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.confirm ? 'Protect your backup' : 'Backup passphrase'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.confirm)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text(
                "The backup is encrypted with this passphrase. Without it the file can't be "
                'opened by anyone, including you, so keep it somewhere safe.',
              ),
            ),
          TextField(
            controller: _first,
            obscureText: true,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Passphrase'),
            onSubmitted: (_) => widget.confirm ? null : _submit(),
          ),
          if (widget.confirm)
            TextField(
              controller: _second,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Repeat passphrase'),
              onSubmitted: (_) => _submit(),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _submit, child: Text(widget.confirm ? 'Export' : 'Open')),
      ],
    );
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

/// How a pack layout reads in Settings.
String pillLayoutLabel(int active, int free) =>
    pillPresets.where((p) => p.active == active && p.free == free).firstOrNull?.label ??
    (free == 0 ? '$active pills, no break' : '$active pills, then ${days(free)} pill-free');

typedef PillLayout = ({int active, int free});

/// Pack layout: a preset, or custom pill and pill-free day counts.
Future<PillLayout?> _pickPillLayout(BuildContext context, PillLayout? current) async {
  const custom = (active: -1, free: -1);
  final picked = await showDialog<PillLayout>(
    context: context,
    builder: (context) => SimpleDialog(
      title: const Text('Your pill pack'),
      children: [
        for (final p in pillPresets)
          ListTile(
            title: Text(p.label),
            leading: Icon(current?.active == p.active && current?.free == p.free ? Icons.check : null),
            onTap: () => Navigator.pop(context, (active: p.active, free: p.free)),
          ),
        ListTile(
          title: const Text('Custom'),
          leading: const Icon(Icons.tune),
          onTap: () => Navigator.pop(context, custom),
        ),
      ],
    ),
  );
  if (picked != custom || !context.mounted) return picked;
  final active = await _pickNumber(context, 'Pills in a pack', current?.active ?? 21, 1, PillPack.maxActive,
      unit: false);
  if (active == null || !context.mounted) return null;
  final free = await _pickNumber(context, 'Pill-free days', current?.free ?? 7, 0, PillPack.maxFree);
  if (free == null) return null;
  return (active: active, free: free);
}

/// The first day of the current pack, up to 120 days back.
Future<LocalDate?> _pickPackStart(BuildContext context, LocalDate initial) async {
  final today = LocalDate.today();
  final first = today.addDays(-120);
  final picked = await showDatePicker(
    context: context,
    helpText: 'When did this pack start?',
    initialDate: (initial.isBefore(first) || initial.isAfter(today) ? today : initial).toDateTime(),
    firstDate: first.toDateTime(),
    lastDate: today.toDateTime(),
  );
  return picked == null ? null : LocalDate.fromDateTime(picked);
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

/// Why reminders can't be switched on in this browser.
String webReminderHelp() => WebPush.available
    ? 'Notifications are blocked. Allow them in iPhone Settings, Notifications, Lil Dipper.'
    : 'To get reminders on iPhone, add Lil Dipper to your Home Screen (Share, then Add to Home Screen) and open it from there.';
