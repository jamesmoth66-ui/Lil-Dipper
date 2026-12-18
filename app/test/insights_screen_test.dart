import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/core/local_date.dart';
import 'package:lil_dipper/data/providers.dart';
import 'package:lil_dipper/data/repositories.dart';
import 'package:lil_dipper/domain/categories.dart';
import 'package:lil_dipper/domain/period_ranges.dart';
import 'package:lil_dipper/ui/insights_screen.dart';
import 'package:lil_dipper/ui/design/tokens.dart';
import 'package:material_ui/material_ui.dart';

final today = LocalDate(2026, 12, 11);

Widget _app(List<PeriodRange> periods,
        {Map<int, Map<Category, Set<String>>> logs = const {}, Stream<AppSettings>? settings}) =>
    ProviderScope(
      overrides: [
        todayProvider.overrideWithValue(today),
        periodsProvider.overrideWith((ref) => Stream.value(periods)),
        settingsProvider.overrideWith((ref) => settings ?? Stream.value(const AppSettings({}))),
        positiveLhDaysProvider.overrideWith((ref) => Stream.value(const [])),
        recentLogsProvider.overrideWith((ref) => Stream.value(logs)),
      ],
      child: MaterialApp(
        theme: ldTheme(Brightness.light),
        home: const MediaQuery(
          data: MediaQueryData(size: Size(412, 900), disableAnimations: true),
          child: Scaffold(body: InsightsScreen()),
        ),
      ),
    );

PeriodRange _p(int daysAgo) => PeriodRange(start: today.addDays(-daysAgo), end: today.addDays(-daysAgo + 4));

void main() {
  testWidgets('a cycle over 60 days is shown but left out of the average', (tester) async {
    // Cycles: 90 (long), 28, 30; current cycle day 11.
    await tester.pumpWidget(_app([_p(158), _p(68), _p(40), _p(10)]));
    await tester.pumpAndSettle();
    expect(find.text('29 days'), findsOneWidget);
    expect(find.textContaining('1 over 60 days left out'), findsOneWidget);
    expect(find.text('90 days'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel(RegExp('^Cycle from .*: 90 days')));
    await tester.pumpAndSettle();
    expect(find.textContaining('so left out of averages'), findsOneWidget);
  });

  testWidgets('no periods shows the empty state', (tester) async {
    await tester.pumpWidget(_app(const []));
    await tester.pumpAndSettle();
    expect(find.text('No periods logged yet'), findsOneWidget);
  });

  testWidgets('temperature chart appears once readings exist', (tester) async {
    final logs = {
      for (var d = 0; d < 5; d++)
        today.addDays(-d).epochDay: {Category.temperature: {(36.4 + d * 0.05).toStringAsFixed(2)}},
    };
    await tester.pumpWidget(_app([_p(40), _p(10)], logs: logs));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('TEMPERATURE'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('5 readings this cycle, 36.40 °C to 36.60 °C.'), findsOneWidget);
  });

  testWidgets('the temperature chart waits for settings, then uses the chosen unit', (tester) async {
    final logs = {
      for (var d = 0; d < 5; d++)
        today.addDays(-d).epochDay: {Category.temperature: {(36.4 + d * 0.05).toStringAsFixed(2)}},
    };
    final settings = StreamController<AppSettings>();
    addTearDown(settings.close);
    await tester.pumpWidget(_app([_p(40), _p(10)], logs: logs, settings: settings.stream));
    await tester.pumpAndSettle();
    expect(find.text('TEMPERATURE', skipOffstage: false), findsNothing);
    expect(find.textContaining('°C', skipOffstage: false), findsNothing);

    settings.add(const AppSettings({'temp_unit': 'f'}));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('TEMPERATURE'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('°F'), findsWidgets);
    expect(find.textContaining('°C'), findsNothing);
  });
}
