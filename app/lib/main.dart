import 'package:material_ui/material_ui.dart';

void main() {
  runApp(const LilDipperApp());
}

class LilDipperApp extends StatelessWidget {
  const LilDipperApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Lil Dipper',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF7A5AF8)),
        useMaterial3: true,
      ),
      home: const HomeShell(),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  static const _tabs = <({String label, IconData icon})>[
    (label: 'Today', icon: Icons.today_outlined),
    (label: 'Calendar', icon: Icons.calendar_month_outlined),
    (label: 'History', icon: Icons.insights_outlined),
    (label: 'Settings', icon: Icons.settings_outlined),
  ];

  @override
  Widget build(BuildContext context) {
    final tab = _tabs[_index];
    return Scaffold(
      appBar: AppBar(title: Text(tab.label)),
      body: Center(
        child: Text(
          '${tab.label}: coming soon',
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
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
