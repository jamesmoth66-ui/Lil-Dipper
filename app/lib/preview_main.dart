// Design-preview entry point (not the shipping app):
//   flutter run -t lib/preview_main.dart --dart-define=LD_PHASE=luteal
import 'package:material_ui/material_ui.dart';

import 'domain/cycle_phase.dart';
import 'ui/design/preview_home.dart';
import 'ui/design/tokens.dart';

void main() {
  const name = String.fromEnvironment('LD_PHASE', defaultValue: 'ovulation');
  final phase = CyclePhase.values.firstWhere((p) => p.name == name, orElse: () => CyclePhase.ovulation);
  runApp(MaterialApp(
    title: 'Lil Dipper preview',
    debugShowCheckedModeBanner: false,
    theme: ldTheme(Brightness.light),
    darkTheme: ldTheme(Brightness.dark),
    home: PreviewHome(initialPhase: phase),
  ));
}
