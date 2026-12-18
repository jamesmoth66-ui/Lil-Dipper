import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'data/app_db.dart' show DatabaseLockedException, EncryptionUnavailableException;
import 'data/local_reset.dart';
import 'data/providers.dart';
import 'sync/sync_providers.dart';
import 'ui/design/motion.dart';
import 'ui/design/tokens.dart';
import 'ui/calendar_screen.dart';
import 'ui/insights_screen.dart';
import 'ui/lock.dart';
import 'ui/onboarding_screen.dart';
import 'ui/settings_screen.dart';
import 'ui/today_screen.dart';

void main() {
  runApp(const ProviderScope(child: LilDipperApp()));
}

class LilDipperApp extends StatelessWidget {
  const LilDipperApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Lil Dipper',
      debugShowCheckedModeBanner: false,
      theme: ldTheme(Brightness.light),
      darkTheme: ldTheme(Brightness.dark),
      // On wide screens (desktop web, tablets) keep the phone-shaped column
      // centred instead of stretching the willow and lists edge to edge.
      builder: (context, child) => ColoredBox(
        color: Theme.of(context).colorScheme.surface,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: child,
          ),
        ),
      ),
      home: const _Root(),
    );
  }
}

/// Shows onboarding until it has been completed, then the main shell.
class _Root extends ConsumerWidget {
  const _Root();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    // Riverpod retries a failed provider and reports "loading" meanwhile, so
    // without this a database that can't be opened (e.g. its key is gone)
    // showed an endless spinner instead of the explanation below.
    final error = settings.error;
    if (!settings.hasValue &&
        (error is DatabaseLockedException || error is EncryptionUnavailableException)) {
      return _openFailed(error!);
    }
    return settings.when(
          data: (s) => s.onboarded
              ? const LockGate(child: HomeShell())
              : const OnboardingScreen(),
          loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
          error: (e, _) => _openFailed(e),
        );
  }

  static Widget _openFailed(Object e) => Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(
                e is! DatabaseLockedException
                    ? 'Could not open your data: $e'
                    : canResetLocalData && e.keyMissing
                        ? "Your data in this browser is encrypted with a key the browser no longer "
                            "has (it may have cleared this site's storage), so it can't be opened. "
                            'If you use sync, start fresh and sign in again to get your data back.'
                        : "Your data is encrypted with a key this device no longer has, so it can't be "
                            'opened. Nothing has been deleted. Restore from an encrypted backup after '
                            'reinstalling, or contact support.',
                textAlign: TextAlign.center,
              ),
              if (e is DatabaseLockedException && e.keyMissing && canResetLocalData) ...[
                const SizedBox(height: 24),
                const _StartFreshButton(),
              ],
            ]),
          ),
        ),
      );
}

/// Web only: clears the unreadable data after a confirmation.
class _StartFreshButton extends StatelessWidget {
  const _StartFreshButton();

  @override
  Widget build(BuildContext context) => OutlinedButton(
        onPressed: () async {
          final ok = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('Start fresh in this browser?'),
              content: const Text('This deletes the locked data stored in this browser. It cannot '
                  'be opened anyway. Data on your other devices and in sync is not touched.'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
                FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Start fresh')),
              ],
            ),
          );
          if (ok == true) await resetLocalDataAndReload();
        },
        child: const Text('Start fresh'),
      );
}

class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  int _index = 0;

  static const _tabs = <({String label, IconData icon, Widget body})>[
    (label: 'Today', icon: Icons.today_outlined, body: TodayScreen()),
    (label: 'Calendar', icon: Icons.calendar_month_outlined, body: CalendarScreen()),
    (label: 'Insights', icon: Icons.insights_outlined, body: InsightsScreen()),
    (label: 'Settings', icon: Icons.settings_outlined, body: SettingsScreen()),
  ];

  @override
  void initState() {
    super.initState();
    // Keep scheduled notifications in step with settings and predictions.
    ref.listenManual(reminderPlanProvider,
        (_, plans) => ref.read(reminderServiceProvider).apply(plans),
        fireImmediately: true);
    // Web: keep the push server's wake-up times in step too.
    if (kIsWeb) {
      ref.listenManual(settingsProvider, (_, s) {
        final settings = s.value;
        if (settings != null) ref.read(webPushProvider)?.sync(settings);
      }, fireImmediately: true);
    }
    // Dates move on while the app sits in the background.
    _lifecycle = AppLifecycleListener(onResume: () {
      ref.invalidate(todayProvider);
      ref.read(syncControllerProvider.notifier).syncNow();
      final settings = ref.read(settingsProvider).value;
      if (kIsWeb && settings != null) ref.read(webPushProvider)?.sync(settings);
    });
    // Starts background sync if it is switched on (does nothing otherwise).
    ref.read(syncControllerProvider);
  }

  late final AppLifecycleListener _lifecycle;

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tab = _tabs[_index];
    return Scaffold(
      // Today draws its own header over the willow scene.
      appBar: _index == 0 ? null : AppBar(title: Text(tab.label)),
      body: AnimatedSwitcher(
        duration: LdMotion.of(context, LdMotion.medium),
        switchInCurve: LdMotion.curve,
        transitionBuilder: (child, anim) => FadeTransition(
          opacity: anim,
          child: ScaleTransition(scale: Tween(begin: 0.985, end: 1.0).animate(anim), child: child),
        ),
        child: KeyedSubtree(key: ValueKey(_index), child: tab.body),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) {
          if (i != _index) LdHaptics.select();
          setState(() => _index = i);
        },
        destinations: [
          for (final t in _tabs)
            NavigationDestination(icon: Icon(t.icon), label: t.label),
        ],
      ),
    );
  }
}
