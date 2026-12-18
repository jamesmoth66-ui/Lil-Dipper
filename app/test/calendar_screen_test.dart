import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/core/local_date.dart';
import 'package:lil_dipper/data/providers.dart';
import 'package:lil_dipper/data/repositories.dart';
import 'package:lil_dipper/domain/period_ranges.dart';
import 'package:lil_dipper/ui/calendar_screen.dart';
import 'package:lil_dipper/ui/design/tokens.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('month picker jumps to a month and Today comes back', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    // The calendar opens on the real current month.
    final today = LocalDate.today();
    // Any month but the current one, so the jump and Today are always tested.
    final (month, name, short) = today.month == 3 ? (4, 'April', 'Apr') : (3, 'March', 'Mar');
    final first = LocalDate(today.year, month, 1);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        todayProvider.overrideWithValue(today),
        periodsProvider.overrideWith((ref) => Stream.value([PeriodRange(start: first.addDays(4), end: first.addDays(8))])),
        settingsProvider.overrideWith((ref) => Stream.value(const AppSettings({}))),
        positiveLhDaysProvider.overrideWith((ref) => Stream.value(const [])),
        dayLogProvider.overrideWith((ref, day) => Stream.value(const DayLog({}, null))),
        monthEntryDaysProvider.overrideWith((ref, month) => Stream.value(const <int>{})),
      ],
      child: MaterialApp(
        theme: ldTheme(Brightness.light),
        home: const MediaQuery(
          data: MediaQueryData(size: Size(412, 915), disableAnimations: true),
          child: Scaffold(body: CalendarScreen()),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextButton, 'Today'), findsNothing);

    await tester.tap(find.byIcon(Icons.arrow_drop_down));
    await tester.pumpAndSettle();
    expect(find.text('${today.year}'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^$name ${today.year}, period recorded')), findsOneWidget);
    await tester.tap(find.text(short));
    await tester.pumpAndSettle();

    expect(find.text('$name ${today.year}'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Today'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextButton, 'Today'), findsNothing);
  });

  testWidgets('legend drops Fertile and Ovulation while tracking a pill', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final today = LocalDate.today();
    Future<void> pump(Map<String, String> settings) async {
      await tester.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: [
          todayProvider.overrideWithValue(today),
          periodsProvider.overrideWith((ref) => Stream.value([PeriodRange(start: today.addDays(-10), end: today.addDays(-6))])),
          settingsProvider.overrideWith((ref) => Stream.value(AppSettings(settings))),
          positiveLhDaysProvider.overrideWith((ref) => Stream.value(const [])),
          dayLogProvider.overrideWith((ref, day) => Stream.value(const DayLog({}, null))),
          monthEntryDaysProvider.overrideWith((ref, month) => Stream.value(const <int>{})),
        ],
        child: MaterialApp(
          theme: ldTheme(Brightness.light),
          home: const MediaQuery(
            data: MediaQueryData(size: Size(412, 1400), disableAnimations: true),
            child: Scaffold(body: CalendarScreen()),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    await pump(const {});
    expect(find.text('Fertile'), findsOneWidget);
    expect(find.text('Ovulation'), findsOneWidget);

    await pump({'pill_pack_start': '${today.addDays(-10)}', 'pill_active_days': '21', 'pill_free_days': '7'});
    expect(find.text('Fertile'), findsNothing);
    expect(find.text('Ovulation'), findsNothing);
    expect(find.text('Predicted'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('fertile window|estimated ovulation')), findsNothing);
  });
}
