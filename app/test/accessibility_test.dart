import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/core/local_date.dart';
import 'package:lil_dipper/data/providers.dart';
import 'package:lil_dipper/data/repositories.dart';
import 'package:lil_dipper/domain/categories.dart';
import 'package:lil_dipper/domain/period_ranges.dart';
import 'package:lil_dipper/domain/reminder_plan.dart';
import 'package:lil_dipper/main.dart';
import 'package:lil_dipper/services/reminder_service.dart';
import 'package:material_ui/material_ui.dart';

class _NoReminders extends ReminderService {
  @override
  Future<void> apply(List<PlannedReminder> plans) async {}
}

/// App with a logged period so Today shows predictions, at [scale] text size.
Widget app({required bool onboarded, double scale = 1, Brightness brightness = Brightness.light}) {
  final today = LocalDate.today();
  return ProviderScope(
    overrides: [
      settingsProvider.overrideWith(
        (ref) => Stream.value(AppSettings({
          'onboarded': '$onboarded',
          'goal': 'avoid',
          // Pill tracking on, so the pill card is checked too.
          'pill_pack_start': '${today.addDays(-4)}',
          'pill_active_days': '21',
          'pill_free_days': '7',
        })),
      ),
      pillTakenDaysProvider.overrideWith((ref) => Stream.value({for (final d in [-4, -3, -1]) today.addDays(d).epochDay})),
      periodsProvider.overrideWith((ref) => Stream.value([
            PeriodRange(id: 'a', start: today.addDays(-40), end: today.addDays(-36)),
            PeriodRange(id: 'b', start: today.addDays(-12), end: today.addDays(-8)),
          ])),
      positiveLhDaysProvider.overrideWith((ref) => Stream.value(const [])),
      dayLogProvider.overrideWith((ref, day) => Stream.value(const DayLog({}, null))),
      monthEntryDaysProvider.overrideWith((ref, month) => Stream.value(const <int>{})),
      // Cramps on the first days of both periods: Insights shows a pattern.
      recentLogsProvider.overrideWith((ref) => Stream.value({
            for (final d in [-40, -39, -12, -11])
              today.addDays(d).epochDay: {Category.symptom: {'cramps'}, Category.mood: {'calm'}},
          })),
      reminderServiceProvider.overrideWithValue(_NoReminders()),
    ],
    child: MediaQuery(
      data: MediaQueryData(
          textScaler: TextScaler.linear(scale), platformBrightness: brightness, disableAnimations: true),
      child: const LilDipperApp(),
    ),
  );
}

Future<void> checkGuidelines(WidgetTester tester) async {
  await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(tester, meetsGuideline(textContrastGuideline));
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('every tab meets tap-target, label and contrast guidelines ($brightness)',
        (tester) async {
      final handle = tester.ensureSemantics();
      await tester.binding.setSurfaceSize(const Size(412, 915));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(app(onboarded: true, brightness: brightness));
      await tester.pumpAndSettle();

      for (final tab in ['Today', 'Calendar', 'Insights', 'Settings']) {
        await tester.tap(find.text(tab).last);
        await tester.pumpAndSettle();
        await checkGuidelines(tester);
      }
      handle.dispose();
    });
  }

  testWidgets('onboarding meets guidelines', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(app(onboarded: false));
    await tester.pumpAndSettle();
    await checkGuidelines(tester);
    handle.dispose();
  });

  testWidgets('screens lay out without overflow at 2x text size', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(app(onboarded: true, scale: 2));
    await tester.pumpAndSettle();
    for (final tab in ['Calendar', 'Insights', 'Settings', 'Today']) {
      await tester.tap(find.byType(NavigationDestination).at(
          ['Today', 'Calendar', 'Insights', 'Settings'].indexOf(tab)));
      await tester.pumpAndSettle();
    }
    // Any RenderFlex overflow would have failed the test with an exception.
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(app(onboarded: false, scale: 2));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
