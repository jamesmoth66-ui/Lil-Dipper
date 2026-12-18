import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/core/local_date.dart';
import 'package:lil_dipper/data/repositories.dart';
import 'package:lil_dipper/domain/period_ranges.dart';
import 'package:lil_dipper/domain/pill.dart';
import 'package:lil_dipper/domain/predictions.dart';
import 'package:lil_dipper/domain/push_slots.dart';
import 'package:lil_dipper/domain/reminder_plan.dart';
import 'package:lil_dipper/ui/design/tokens.dart';
import 'package:lil_dipper/ui/pill_card.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final start = LocalDate(2026, 12, 1);
  const pack21 = (active: '21', free: '7');

  PillPack pack({int active = 21, int free = 7, LocalDate? from}) =>
      PillPack(start: from ?? start, active: active, free: free);

  group('PillPack', () {
    test('parses settings and rejects bad values', () {
      expect(PillPack.tryParse('2026-12-01', pack21.active, pack21.free)?.length, 28);
      expect(PillPack.tryParse(null, '21', '7'), isNull);
      expect(PillPack.tryParse('2026-12-01', '0', '7'), isNull);
      expect(PillPack.tryParse('2026-12-01', '21', '8'), isNull);
      expect(PillPack.tryParse('2026-12-01', '21', '-1'), isNull);
      expect(PillPack.tryParse('not a date', '21', '7'), isNull);
      expect(PillPack.tryParse('2026-12-01', '28', '0')?.free, 0);
    });

    test('day of the pack, pill-free days and wrap-around', () {
      final p = pack();
      expect(p.dayOf(start.addDays(-1)), isNull, reason: 'before the first pack');
      final first = p.dayOf(start)!;
      expect((first.number, first.active, first.packStart), (1, true, start));
      final last = p.dayOf(start.addDays(20))!;
      expect((last.number, last.active), (21, true));
      final free = p.dayOf(start.addDays(21))!;
      expect((free.number, free.active), (22, false));
      final next = p.dayOf(start.addDays(28))!;
      expect((next.number, next.active, next.packStart), (1, true, start.addDays(28)));
      // Long ago: still lands on the right day.
      final far = p.dayOf(start.addDays(28 * 40 + 5))!;
      expect((far.number, far.packStart), (6, start.addDays(28 * 40)));
      expect(p.nextPackStart(start.addDays(23)), start.addDays(28));
    });

    test('no pill-free days means every day is a pill day', () {
      final p = pack(active: 28, free: 0);
      expect(p.freeDays(start, 90), isEmpty);
      expect(p.dayOf(start.addDays(27))!.number, 28);
      expect(p.dayOf(start.addDays(28))!.number, 1);
    });

    test('earlier pills not logged: this pack only, never today, never pill-free days', () {
      final p = pack();
      final day5 = start.addDays(4);
      expect(p.notLogged(day5, {start.epochDay, start.addDays(2).epochDay}), [start.addDays(1), start.addDays(3)]);
      // On a pill-free day, every pill of the pack counts, but no free day.
      final day25 = start.addDays(24);
      final allTaken = {for (var i = 0; i < 21; i++) start.addDays(i).epochDay};
      expect(p.notLogged(day25, allTaken), isEmpty);
      expect(p.notLogged(day25, allTaken..remove(start.addDays(20).epochDay)), [start.addDays(20)]);
      // A new pack starts clean.
      expect(p.notLogged(start.addDays(28), const {}), isEmpty);
      expect(p.notLogged(start.addDays(-3), const {}), isEmpty);
    });
  });

  group('pill reminders', () {
    final now = DateTime(2026, 12, 5, 8, 0); // pill 5 of pack starting Dec 1
    final today = LocalDate.fromDateTime(now);
    final settings = AppSettings({
      'remind_pill': 'true',
      'remind_pill_time': '21:00',
      'pill_pack_start': '$start',
      'pill_active_days': '21',
      'pill_free_days': '7',
    });

    PlannedReminder pill(List<PlannedReminder> plans) => plans.singleWhere((p) => p.id == ReminderIds.pill);

    test('without a pack nothing is skipped (unchanged behaviour)', () {
      final p = pill(planReminders(const AppSettings({'remind_pill': 'true', 'remind_pill_time': '21:00'}), null, now));
      expect((p.at, p.daily), (DateTime(2026, 12, 5, 21), true));
      expect(p.skip, isEmpty);
    });

    test('pill-free days within the horizon are skipped', () {
      final p = pill(planReminders(settings, null, now));
      expect(p.daily, isTrue);
      expect(p.skip.first, start.addDays(21));
      expect(p.skip.take(7), [for (var i = 21; i < 28; i++) start.addDays(i)]);
      expect(p.skip.every((d) => !pack().dayOf(d)!.active), isTrue);
      expect(p.skip.last.daysSince(today), lessThanOrEqualTo(pillHorizonDays));
    });

    test('logged today: today is skipped, also without a pack', () {
      final p = pill(planReminders(settings, null, now, pillTaken: {today.epochDay}));
      expect(p.skip.first, today);
      final noPack = pill(planReminders(const AppSettings({'remind_pill': 'true'}), null, now,
          pillTaken: {today.epochDay}));
      expect(noPack.skip, [today]);
      // Yesterday's log doesn't matter.
      expect(pill(planReminders(settings, null, now, pillTaken: {today.epochDay - 1})).skip.first,
          isNot(today));
    });

    test('devices expand skipping reminders into one-offs, ending with a nudge to open the app', () {
      final plans = planReminders(settings, null, now, pillTaken: {today.epochDay});
      final out = expandSkips(plans, now);
      expect(out.where((p) => p.id == ReminderIds.pill), isEmpty);
      final pills = out.where((p) => p.id >= ReminderIds.pillBase).toList();
      expect(pills.every((p) => !p.daily), isTrue);
      final days = [for (final p in pills) LocalDate.fromDateTime(p.at)];
      expect(days.first, today.addDays(1), reason: 'today was logged');
      expect(days.any((d) => !pack().dayOf(d)!.active), isFalse, reason: 'no pill-free days');
      expect(pills.every((p) => p.at.hour == 21 && p.at.minute == 0), isTrue);
      expect(pills.map((p) => p.id).toSet(), hasLength(pills.length), reason: 'ids are unique');
      expect(pills.last.id, lessThan(ReminderIds.pillBase + pillHorizonDays));
      expect(pills.last.body, contains('Open Lil Dipper'));
      expect(pills.first.body, 'Time for your pill');
    });

    test('everything switched on still fits the 64 notifications iOS keeps', () {
      // Worst case: no pack, so no pill-free days, plus the daily log
      // reminder and three period reminders.
      final all = AppSettings({
        'remind_pill': 'true',
        'remind_log': 'true',
        'remind_period': 'true',
        'remind_period_days': '1',
      });
      final prediction = Predictions.compute(
        PredictionInputs(periods: [PeriodRange(start: today.addDays(-10), end: today.addDays(-6))]),
        today,
      );
      final out = expandSkips(planReminders(all, prediction, now, pillTaken: {today.epochDay}), now);
      expect(out.where((p) => p.id >= ReminderIds.periodBase && p.id < ReminderIds.pillBase), hasLength(3));
      expect(out.where((p) => p.id == ReminderIds.log), hasLength(1));
      expect(out.length, lessThanOrEqualTo(maxPendingNotifications));
    });

    test('a daily reminder with nothing to skip stays a repeating one', () {
      final plans = planReminders(const AppSettings({'remind_pill': 'true'}), null, now);
      expect(expandSkips(plans, now), plans);
    });

    test('once today has passed, the first one-off is tomorrow', () {
      final late = DateTime(2026, 12, 5, 22, 0);
      final out = expandSkips(planReminders(settings, null, late), late);
      expect(LocalDate.fromDateTime(out.first.at), today.addDays(1));
    });

    test('push slots never depend on the pack or the log (the server must not learn them)', () {
      final base = pushSlots(const AppSettings({'remind_pill': 'true', 'remind_pill_time': '21:00'}));
      expect(pushSlots(settings), base);
      expect(
        pushSlots(AppSettings({
          'remind_pill': 'true',
          'remind_pill_time': '21:00',
          'pill_pack_start': '2026-11-01',
          'pill_active_days': '24',
          'pill_free_days': '4',
        })),
        base,
      );
    });
  });

  group('PillCard', () {
    Future<List<(LocalDate, bool)>> pump(WidgetTester tester,
        {required LocalDate today, Set<int> taken = const {}, double textScale = 1}) async {
      final calls = <(LocalDate, bool)>[];
      await tester.pumpWidget(MediaQuery(
        data: MediaQueryData(disableAnimations: true, textScaler: TextScaler.linear(textScale)),
        child: MaterialApp(
          theme: ldTheme(Brightness.light),
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: PillCard(
                pack: pack(),
                today: today,
                taken: taken,
                onToggle: (d, was) => calls.add((d, was)),
              ),
            ),
          ),
        ),
      ));
      return calls;
    }

    testWidgets('shows the pill number and marks it taken', (tester) async {
      final today = start.addDays(4);
      final calls = await pump(tester, today: today, taken: {start.epochDay});
      expect(find.text('Pill 5 of 21'), findsOneWidget);
      expect(find.text('Not logged yet today'), findsOneWidget);
      expect(find.textContaining('3 earlier pills are not logged'), findsOneWidget);
      await tester.tap(find.text('Mark taken'));
      expect(calls, [(today, false)]);
    });

    testWidgets('taken today shows Taken, which unlogs', (tester) async {
      final today = start.addDays(1);
      final calls = await pump(tester, today: today, taken: {start.epochDay, today.epochDay});
      expect(find.text('Taken today'), findsOneWidget);
      expect(find.text('Tap a pill to log or unlog it.'), findsOneWidget);
      await tester.tap(find.text('Taken'));
      expect(calls, [(today, true)]);
    });

    testWidgets('past pills toggle, future pills and pill-free days are not buttons', (tester) async {
      final today = start.addDays(4);
      final calls = await pump(tester, today: today, taken: {start.epochDay});
      await tester.tap(find.bySemanticsLabel(RegExp(r'^Pill 2, .*not logged$')));
      await tester.tap(find.bySemanticsLabel(RegExp(r'^Pill 1, .*taken$')));
      expect(calls, [(start.addDays(1), false), (start, true)]);
      await tester.tap(find.bySemanticsLabel(RegExp(r'^Pill 9, .*to come$')), warnIfMissed: false);
      await tester.tap(find.bySemanticsLabel(RegExp(r'^Day 22, .*pill-free day$')), warnIfMissed: false);
      expect(calls, hasLength(2));
    });

    testWidgets('pill-free day shows when the next pack starts', (tester) async {
      await pump(tester, today: start.addDays(23));
      expect(find.text('Pill-free day 3 of 7'), findsOneWidget);
      expect(find.textContaining('Next pack starts'), findsOneWidget);
      expect(find.text('Mark taken'), findsNothing);
    });

    testWidgets('fits a small phone at 2x text', (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await pump(tester, today: start.addDays(4), textScale: 2);
      expect(tester.takeException(), isNull);
    });
  });
}
