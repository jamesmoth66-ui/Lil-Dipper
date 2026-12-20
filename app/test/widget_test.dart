import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/data/providers.dart';
import 'package:lil_dipper/data/repositories.dart';
import 'package:lil_dipper/domain/reminder_plan.dart';
import 'package:lil_dipper/services/reminder_service.dart';
import 'package:lil_dipper/main.dart';
import 'package:material_ui/material_ui.dart';

// Drift deadlocks under the widget-test fake clock, so these tests stub the
// stream providers. Real database behaviour is in repositories_test.dart.
Widget app({required bool onboarded, Map<String, String> settings = const {}, Brightness phone = Brightness.light}) =>
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(
          (ref) => Stream.value(AppSettings({'onboarded': '$onboarded', ...settings})),
        ),
        periodsProvider.overrideWith((ref) => Stream.value(const [])),
        positiveLhDaysProvider.overrideWith((ref) => Stream.value(const [])),
        pillTakenDaysProvider.overrideWith((ref) => Stream.value(const <int>{})),
        reminderServiceProvider.overrideWithValue(_NoReminders()),
        dayLogProvider.overrideWith((ref, day) => Stream.value(const DayLog({}, null))),
        monthEntryDaysProvider.overrideWith((ref, month) => Stream.value(const <int>{})),
        recentLogsProvider.overrideWith((ref) => Stream.value(const {})),
      ],
      // Reduced motion stops the willow's ticker so tests can settle.
      child: MediaQuery(
        data: MediaQueryData(disableAnimations: true, platformBrightness: phone),
        child: const LilDipperApp(),
      ),
    );

void main() {
  testWidgets('first run shows onboarding', (tester) async {
    await tester.pumpWidget(app(onboarded: false));
    await tester.pumpAndSettle();
    expect(find.text('Welcome to Lil Dipper'), findsOneWidget);
    expect(find.text('Get started'), findsOneWidget);
  });

  testWidgets('shell shows tabs and switches between them', (tester) async {
    await tester.pumpWidget(app(onboarded: true));
    await tester.pumpAndSettle();
    expect(find.text('Log your period to get started'), findsOneWidget);

    await tester.tap(find.text('Calendar'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Previous month'), findsOneWidget);

    await tester.tap(find.text('Insights'));
    await tester.pumpAndSettle();
    expect(find.text('No periods logged yet'), findsOneWidget);

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Goal'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('App lock'), 300);
    expect(find.text('App lock'), findsOneWidget);
  });

  testWidgets('Appearance follows the phone unless set', (tester) async {
    await tester.pumpWidget(app(onboarded: true, phone: Brightness.dark));
    await tester.pumpAndSettle();
    expect(shown(tester), Brightness.dark);

    await tester.pumpWidget(const SizedBox()); // a fresh ProviderScope for new settings
    await tester.pumpWidget(app(onboarded: true, phone: Brightness.dark, settings: {'device_appearance': 'light'}));
    await tester.pumpAndSettle();
    expect(shown(tester), Brightness.light);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app(onboarded: true, settings: {'device_appearance': 'dark'}));
    await tester.pumpAndSettle();
    expect(shown(tester), Brightness.dark);
  });

  test('Appearance is kept per device, never synced or backed up', () {
    expect(SettingsRepository.isDeviceOnly('device_appearance'), isTrue);
    expect(SettingsRepository.isDeviceOnly('goal'), isFalse);
    expect(const AppSettings({}).appearance, Appearance.system);
    expect(const AppSettings({'device_appearance': 'nonsense'}).appearance, Appearance.system);
  });
}

Brightness shown(WidgetTester tester) => Theme.of(tester.element(find.text('Today').last)).brightness;

class _NoReminders extends ReminderService {
  @override
  Future<void> apply(List<PlannedReminder> plans) async {}
}
