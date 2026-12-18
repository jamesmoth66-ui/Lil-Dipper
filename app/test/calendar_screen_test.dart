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
    final march = LocalDate(today.year, 3, 1);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        todayProvider.overrideWithValue(today),
        periodsProvider.overrideWith((ref) => Stream.value([PeriodRange(start: march.addDays(4), end: march.addDays(8))])),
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
    expect(find.bySemanticsLabel(RegExp('^March ${today.year}, period recorded')), findsOneWidget);
    await tester.tap(find.text('Mar'));
    await tester.pumpAndSettle();

    if (today.month != 3) {
      expect(find.text('March ${today.year}'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Today'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextButton, 'Today'), findsNothing);
    }
  });
}
