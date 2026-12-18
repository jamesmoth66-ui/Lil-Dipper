import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/core/local_date.dart';
import 'package:lil_dipper/data/providers.dart';
import 'package:lil_dipper/data/repositories.dart';
import 'package:lil_dipper/domain/categories.dart';
import 'package:lil_dipper/domain/cycle_phase.dart';
import 'package:lil_dipper/domain/period_ranges.dart';
import 'package:lil_dipper/domain/predictions.dart';
import 'package:lil_dipper/ui/design/tokens.dart';
import 'package:lil_dipper/ui/today_screen.dart';
import 'package:lil_dipper/ui/willow/willow_view.dart';
import 'package:material_ui/material_ui.dart';

final today = LocalDate(2026, 12, 11);

Prediction predict(List<PeriodRange> periods) => Predictions.compute(
      PredictionInputs(periods: periods, statedCycleLength: 28, statedPeriodLength: 5),
      today,
    )!;

class _Entries implements EntryRepository {
  final writes = <(LocalDate, Category, Set<String>)>[];
  @override
  Future<void> setValues(LocalDate day, Category c, Set<String> values) async => writes.add((day, c, values));
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  group('TodayCycle', () {
    test('no periods: nothing to show yet', () {
      final c = TodayCycle.of(const [], null, today);
      expect(c.cycleDay, isNull);
      expect(c.position, isNull);
    });

    test('maps cycle day to phase from the prediction', () {
      PeriodRange started(int daysAgo) =>
          PeriodRange(start: today.addDays(-daysAgo), end: today.addDays(-daysAgo + 4));
      final cases = {2: CyclePhase.menstrual, 7: CyclePhase.follicular, 13: CyclePhase.ovulation, 21: CyclePhase.luteal};
      for (final MapEntry(key: daysAgo, value: phase) in cases.entries) {
        final periods = [PeriodRange(start: today.addDays(-daysAgo - 28), end: today.addDays(-daysAgo - 24)), started(daysAgo)];
        final c = TodayCycle.of(periods, predict(periods), today);
        expect(c.cycleDay, daysAgo + 1);
        expect(c.position!.phase, phase, reason: 'cycle day ${daysAgo + 1}');
        expect(c.onPeriod, daysAgo <= 4);
      }
    });

    test('on the pill: no phase name and no fertile window, willow season kept', () {
      // Cycle day 14 of 28: the fertile window without the pill.
      final periods = [
        PeriodRange(start: today.addDays(-41), end: today.addDays(-37)),
        PeriodRange(start: today.addDays(-13), end: today.addDays(-9)),
      ];
      final off = TodayCycle.of(periods, predict(periods), today);
      expect((off.fertile, off.phaseLabel), (true, 'Ovulation'));
      final on = TodayCycle.of(periods, predict(periods).withoutFertileWindows(), today, pill: true);
      expect(on.fertile, isFalse);
      expect(on.phaseLabel, isNull);
      expect(on.position, isNotNull, reason: 'the willow still changes season');
    });

    test('a long period stays menstrual while still bleeding', () {
      final periods = [PeriodRange(start: today.addDays(-8), end: today)];
      final c = TodayCycle.of(periods, predict(periods), today);
      expect(c.onPeriod, isTrue);
      expect(c.position!.phase, CyclePhase.menstrual);
    });
  });

  testWidgets('Today shows the willow, cycle day and records how the day feels', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final entries = _Entries();
    final periods = [
      PeriodRange(id: 'a', start: LocalDate.today().addDays(-40), end: LocalDate.today().addDays(-36)),
      PeriodRange(id: 'b', start: LocalDate.today().addDays(-12), end: LocalDate.today().addDays(-8)),
    ];
    await tester.pumpWidget(ProviderScope(
      overrides: [
        settingsProvider.overrideWith((ref) => Stream.value(AppSettings({'onboarded': 'true'}))),
        periodsProvider.overrideWith((ref) => Stream.value(periods)),
        positiveLhDaysProvider.overrideWith((ref) => Stream.value(const [])),
        dayLogProvider.overrideWith((ref, day) => Stream.value(const DayLog({}, null))),
        entryRepositoryProvider.overrideWithValue(entries),
      ],
      child: MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: MaterialApp(theme: ldTheme(Brightness.light), home: const Scaffold(body: TodayScreen())),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(WillowView), findsOneWidget);
    expect(find.text('CYCLE DAY'), findsOneWidget);
    // The big cycle-day number (the timeline also shows a small 13 for today).
    expect(
      find.byWidgetPredicate((w) => w is Text && w.data == '13' && (w.style?.fontSize ?? 0) > 30),
      findsOneWidget,
    );
    expect(find.textContaining('phase · '), findsOneWidget);

    await tester.scrollUntilVisible(find.text('Restless'), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Restless'));
    await tester.pumpAndSettle();
    expect(entries.writes.single.$2, Category.feeling);
    expect(entries.writes.single.$3, {'breeze'});

    await tester.scrollUntilVisible(find.text('FOR THIS PHASE'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('FOR THIS PHASE'), findsOneWidget);

    await tester.drag(find.byType(Scrollable).first, const Offset(0, 2000));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel(RegExp('^Moon details')));
    await tester.pumpAndSettle();
    expect(find.text('TONIGHT'), findsOneWidget);
    expect(find.textContaining('traditional interpretation'), findsOneWidget);
  });

  testWidgets('a long gap since the last period still builds, with the late banner', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final now = LocalDate.today();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        settingsProvider.overrideWith((ref) => Stream.value(AppSettings({'onboarded': 'true'}))),
        periodsProvider.overrideWith((ref) => Stream.value([
              PeriodRange(id: 'a', start: now.addDays(-130), end: now.addDays(-126)),
              PeriodRange(id: 'b', start: now.addDays(-100), end: now.addDays(-96)),
            ])),
        positiveLhDaysProvider.overrideWith((ref) => Stream.value(const [])),
        dayLogProvider.overrideWith((ref, day) => Stream.value(const DayLog({}, null))),
        monthEntryDaysProvider.overrideWith((ref, month) => Stream.value(const <int>{})),
        entryRepositoryProvider.overrideWithValue(_Entries()),
      ],
      child: MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: MaterialApp(theme: ldTheme(Brightness.light), home: const Scaffold(body: TodayScreen())),
      ),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('late'), findsWidgets);
    expect(find.text('THIS CYCLE'), findsNothing);
  });

  testWidgets('on the pill Today hides fertile and ovulation estimates, keeps the period', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final now = LocalDate.today();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        settingsProvider.overrideWith((ref) => Stream.value(AppSettings({
              'onboarded': 'true',
              'pill_pack_start': '${now.addDays(-13)}',
              'pill_active_days': '21',
              'pill_free_days': '7',
            }))),
        // Cycle day 14: fertile window and ovulation phase without the pill.
        periodsProvider.overrideWith((ref) => Stream.value([
              PeriodRange(id: 'a', start: now.addDays(-41), end: now.addDays(-37)),
              PeriodRange(id: 'b', start: now.addDays(-13), end: now.addDays(-9)),
            ])),
        positiveLhDaysProvider.overrideWith((ref) => Stream.value(const [])),
        pillTakenDaysProvider.overrideWith((ref) => Stream.value(<int>{})),
        dayLogProvider.overrideWith((ref, day) => Stream.value(const DayLog({}, null))),
        monthEntryDaysProvider.overrideWith((ref, month) => Stream.value(const <int>{})),
        entryRepositoryProvider.overrideWithValue(_Entries()),
      ],
      child: MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: MaterialApp(theme: ldTheme(Brightness.light), home: const Scaffold(body: TodayScreen())),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('CYCLE DAY'), findsOneWidget);
    expect(find.textContaining('phase'), findsNothing);
    final scroll = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.textContaining('Next period in'), 200, scrollable: scroll);
    expect(find.textContaining('Fertile'), findsNothing);
    expect(find.textContaining('Ovulation'), findsNothing);
    expect(find.textContaining('The pill usually stops ovulation'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('FOR TODAY'), 200, scrollable: scroll);
    expect(find.text('FOR THIS PHASE'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pill card: Mark taken logs the pill, Undo removes it', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final now = LocalDate.today();
    final entries = _Entries();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        settingsProvider.overrideWith((ref) => Stream.value(AppSettings({
              'onboarded': 'true',
              'pill_pack_start': '${now.addDays(-3)}',
              'pill_active_days': '21',
              'pill_free_days': '7',
            }))),
        periodsProvider.overrideWith((ref) => Stream.value(const [])),
        positiveLhDaysProvider.overrideWith((ref) => Stream.value(const [])),
        pillTakenDaysProvider.overrideWith((ref) => Stream.value(<int>{})),
        dayLogProvider.overrideWith((ref, day) => Stream.value(const DayLog({}, null))),
        entryRepositoryProvider.overrideWithValue(entries),
      ],
      child: MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: MaterialApp(theme: ldTheme(Brightness.light), home: const Scaffold(body: TodayScreen())),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Mark taken'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Pill 4 of 21'), findsOneWidget);
    await tester.tap(find.text('Mark taken'));
    await tester.pumpAndSettle();
    expect((entries.writes.last.$1, entries.writes.last.$2), (now, Category.pill));
    expect(entries.writes.last.$3, {'taken'});
    expect(find.text('Pill logged today'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(entries.writes.last.$2, Category.pill);
    expect(entries.writes.last.$3, isEmpty);
  });

  group('insight cards', () {
    final now = LocalDate.today();
    PeriodRange p(String id, int ago, int len) =>
        PeriodRange(id: id, start: now.addDays(-ago), end: now.addDays(-ago + len - 1));
    final periods = [p('a', 86, 5), p('b', 58, 4), p('c', 28, 6), p('d', 0, 5)];
    final logs = <int, Map<Category, Set<String>>>{
      for (final ago in [86, 85, 58, 57, 28, 27]) now.addDays(-ago).epochDay: {Category.symptom: {'cramps'}},
    };

    Widget app(_Entries entries, Stream<Map<int, Map<Category, Set<String>>>> recent) => ProviderScope(
          overrides: [
            settingsProvider.overrideWith((ref) => Stream.value(AppSettings({'onboarded': 'true'}))),
            periodsProvider.overrideWith((ref) => Stream.value(periods)),
            positiveLhDaysProvider.overrideWith((ref) => Stream.value(const [])),
            recentLogsProvider.overrideWith((ref) => recent),
            dayLogProvider.overrideWith(
                (ref, day) => Stream.value(DayLog(day == now ? const {Category.symptom: {'headache'}} : const {}, null))),
            entryRepositoryProvider.overrideWithValue(entries),
          ],
          child: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: MaterialApp(theme: ldTheme(Brightness.light), home: const Scaffold(body: TodayScreen())),
          ),
        );

    testWidgets('show what was logged before and log a pattern for today, keeping other logs', (tester) async {
      await tester.binding.setSurfaceSize(const Size(412, 915));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final entries = _Entries();
      await tester.pumpWidget(app(entries, Stream.value(logs)));
      await tester.pumpAndSettle();
      final scroll = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(find.text('FROM YOUR LOGS'), 200, scrollable: scroll);
      expect(find.text('Day 1 of your period'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Log Cramps today'), 200, scrollable: scroll);
      expect(find.text('Cramps around now?'), findsOneWidget);
      expect(find.textContaining('in all 3 cycles you logged'), findsOneWidget);
      await tester.tap(find.text('Log Cramps today'));
      await tester.pumpAndSettle();
      expect((entries.writes.last.$1, entries.writes.last.$2), (now, Category.symptom));
      expect(entries.writes.last.$3, {'headache', 'cramps'});
      expect(find.text('Cramps logged'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(entries.writes.last.$3, {'headache'});
    });

    testWidgets('nothing while the logs are still loading', (tester) async {
      await tester.binding.setSurfaceSize(const Size(412, 915));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(app(_Entries(), const Stream.empty()));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(find.text('FROM YOUR LOGS'), findsNothing);
      expect(find.text('Day 1 of your period'), findsNothing);
    });
  });
}
