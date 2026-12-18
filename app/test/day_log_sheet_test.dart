import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/core/local_date.dart';
import 'package:lil_dipper/data/providers.dart';
import 'package:lil_dipper/data/repositories.dart';
import 'package:lil_dipper/domain/categories.dart';
import 'package:lil_dipper/domain/period_ranges.dart';
import 'package:lil_dipper/ui/day_log_sheet.dart';
import 'package:material_ui/material_ui.dart';

final today = LocalDate(2026, 12, 11);

class _Entries implements EntryRepository {
  final writes = <(LocalDate, Category, Set<String>)>[];
  @override
  Future<void> setValues(LocalDate day, Category c, Set<String> values) async => writes.add((day, c, values));
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Settings implements SettingsRepository {
  final writes = <Map<String, String>>[];
  @override
  Future<void> setAll(Map<String, String> values) async => writes.add(values);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Widget _sheet(_Entries entries,
        {required List<PeriodRange> periods,
        Map<int, Map<Category, Set<String>>> logs = const {},
        double scale = 1,
        AppSettings settings = const AppSettings({}),
        _Settings? settingsRepo}) =>
    ProviderScope(
      overrides: [
        todayProvider.overrideWithValue(today),
        periodsProvider.overrideWith((ref) => Stream.value(periods)),
        settingsProvider.overrideWith((ref) => Stream.value(settings)),
        settingsRepositoryProvider.overrideWithValue(settingsRepo ?? _Settings()),
        dayLogProvider.overrideWith((ref, day) => Stream.value(const DayLog({}, null))),
        recentLogsProvider.overrideWith((ref) => Stream.value(logs)),
        entryRepositoryProvider.overrideWithValue(entries),
      ],
      child: MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(size: const Size(412, 900), disableAnimations: true, textScaler: TextScaler.linear(scale)),
          child: Scaffold(body: DayLogSheet(day: today)),
        ),
      ),
    );

void main() {
  testWidgets('flow shows only spotting outside a period', (tester) async {
    await tester.pumpWidget(_sheet(_Entries(), periods: const []));
    await tester.pumpAndSettle();
    expect(find.text('Spotting'), findsOneWidget);
    expect(find.text('Heavy'), findsNothing);
    expect(find.text('Spotting can happen outside a period.'), findsOneWidget);
  });

  testWidgets('all flow levels on a period day', (tester) async {
    await tester.pumpWidget(_sheet(_Entries(), periods: [PeriodRange(start: today.addDays(-1), end: today)]));
    await tester.pumpAndSettle();
    for (final l in ['Spotting', 'Light', 'Medium', 'Heavy']) {
      expect(find.text(l), findsOneWidget);
    }
    expect(find.text('Cycle day 2', findRichText: true), findsNothing);
    expect(find.textContaining('Cycle day 2'), findsOneWidget);
  });

  testWidgets('day arrows move back but not past today', (tester) async {
    await tester.pumpWidget(_sheet(_Entries(), periods: const []));
    await tester.pumpAndSettle();
    expect(find.text('Today'), findsOneWidget);
    final next = tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.chevron_right));
    expect(next.onPressed, isNull);
    await tester.tap(find.byTooltip('Previous day'));
    await tester.pumpAndSettle();
    expect(find.text('Today'), findsNothing);
    expect(find.textContaining('December 10'), findsOneWidget);
  });

  testWidgets('less used sections open on tap; most used options come first', (tester) async {
    final entries = _Entries();
    final logs = {
      for (var d = 1; d <= 3; d++) today.addDays(-d).epochDay: {Category.symptom: {'nausea'}},
    };
    await tester.pumpWidget(_sheet(entries, periods: const [], logs: logs));
    await tester.pumpAndSettle();
    expect(find.text('Protected'), findsNothing);
    await tester.scrollUntilVisible(find.text('Sex'), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Sex'));
    await tester.pumpAndSettle();
    expect(find.text('Protected'), findsOneWidget);

    // Nausea was logged most, so it leads the symptom chips.
    final chips = tester.widgetList<FilterChip>(find.byType(FilterChip)).map((c) => (c.label as Text).data).toList();
    expect(chips.indexOf('Nausea'), lessThan(chips.indexOf('Cramps')));

    await tester.scrollUntilVisible(find.text('Nausea'), -200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Nausea'));
    final (day, cat, values) = entries.writes.single;
    expect((day, cat), (today, Category.symptom));
    expect(values, {'nausea'});
  });

  testWidgets('lays out at 2x text on a period day', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_sheet(_Entries(), periods: [PeriodRange(start: today, end: today)], scale: 2));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Heavy'), findsOneWidget);
  });

  testWidgets('temperature: typed value saves in Celsius; out of range is refused', (tester) async {
    final entries = _Entries();
    await tester.pumpWidget(_sheet(entries, periods: const []));
    await tester.pumpAndSettle();
    final scroll = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('Temperature'), 200, scrollable: scroll);
    await tester.tap(find.text('Temperature'));
    await tester.pumpAndSettle();
    final field = find.widgetWithText(TextField, 'Temperature');
    await tester.scrollUntilVisible(field, 200, scrollable: scroll);
    await tester.enterText(field, '45');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(find.text('Use a value between 34 and 42 °C'), findsOneWidget);
    expect(entries.writes, isEmpty);

    await tester.enterText(field, 'NaN');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(entries.writes, isEmpty);

    await tester.enterText(field, '36,6');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    final (_, cat, values) = entries.writes.single;
    expect(cat, Category.temperature);
    expect(values, {'36.60'});
  });

  testWidgets('make a tag: saved to settings and logged for the day', (tester) async {
    final entries = _Entries();
    final repo = _Settings();
    await tester.pumpWidget(_sheet(entries, periods: const [], settingsRepo: repo));
    await tester.pumpAndSettle();
    final scroll = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('My tags'), 200, scrollable: scroll);
    await tester.tap(find.text('My tags'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New tag'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Coffee');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final saved = jsonDecode(repo.writes.single['custom_tags']!) as List;
    expect(saved.single['label'], 'Coffee');
    final (_, cat, values) = entries.writes.single;
    expect(cat, Category.tag);
    expect(values, {saved.single['id']});
  });

  testWidgets('existing tags show as chips; duplicates are refused', (tester) async {
    final repo = _Settings();
    final settings = AppSettings({
      'custom_tags': jsonEncode([
        {'id': 't1', 'label': 'Coffee'},
      ]),
    });
    await tester.pumpWidget(_sheet(_Entries(), periods: const [], settings: settings, settingsRepo: repo));
    await tester.pumpAndSettle();
    final scroll = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('New tag'), 200, scrollable: scroll);
    expect(find.text('Coffee'), findsOneWidget);
    await tester.tap(find.text('New tag'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'coffee');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('You already have that tag'), findsOneWidget);
    expect(repo.writes, isEmpty);
  });
}
