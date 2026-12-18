import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'data/app_db.dart' show DatabaseLockedException;
import 'data/providers.dart';
import 'sync/sync_providers.dart';
import 'ui/design/tokens.dart';
import 'ui/calendar_screen.dart';
import 'ui/history_screen.dart';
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
      home: const _Root(),
    );
  }
}

/// Shows onboarding until it has been completed, then the main shell.
class _Root extends ConsumerWidget {
  const _Root();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref.watch(settingsProvider).when(
          data: (s) => s.onboarded
              ? const LockGate(child: HomeShell())
              : const OnboardingScreen(),
          loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
          error: (e, _) => Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  e is DatabaseLockedException
                      ? "Your data is encrypted with a key this device no longer has, so it can't be "
                          'opened. Nothing has been deleted. Restore from an encrypted backup after '
                          'reinstalling, or contact support.'
                      : 'Could not open your data: $e',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ),
        );
  }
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
    (label: 'History', icon: Icons.insights_outlined, body: HistoryScreen()),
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
      body: tab.body,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          for (final t in _tabs)
            NavigationDestination(icon: Icon(t.icon), label: t.label),
        ],
      ),
    );
  }
}
