import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/core/local_date.dart';
import 'package:lil_dipper/data/providers.dart';
import 'package:lil_dipper/data/repositories.dart';
import 'package:lil_dipper/domain/categories.dart';
import 'package:lil_dipper/domain/csv_export.dart';
import 'package:lil_dipper/domain/period_ranges.dart';
import 'package:lil_dipper/ui/settings_screen.dart';
import 'package:lil_dipper/ui/design/tokens.dart';
import 'package:material_ui/material_ui.dart';

class _Periods implements PeriodRepository {
  _Periods(this.ranges);
  final List<PeriodRange> ranges;
  @override
  Future<List<PeriodRange>> all() async => ranges;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Entries implements EntryRepository {
  @override
  Future<({Map<int, Map<Category, Set<String>>> values, Map<int, String> notes})> everything() async =>
      (values: <int, Map<Category, Set<String>>>{}, notes: <int, String>{});
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  final d1 = LocalDate(2026, 3, 1);
  int e(LocalDate d) => d.epochDay;

  List<String> lines(String csv) => csv.split('\r\n');

  test('one row per day with anything logged, oldest first, labels not keys', () {
    final out = buildLogCsv(
      periods: [PeriodRange(start: d1, end: d1.addDays(1))],
      values: {
        e(d1.addDays(5)): {
          Category.symptom: {'headache', 'cramps'},
          Category.mood: {'calm'},
          Category.temperature: {'36.55'},
          Category.pill: {'taken'},
          Category.tag: {'t1', 'gone'},
        },
        e(d1): {Category.flow: {'heavy'}},
        e(d1.addDays(9)): {Category.feeling: {}},
      },
      notes: {e(d1.addDays(1)): '  Felt fine  '},
      tags: {'t1': 'Coffee'},
    );
    final rows = lines(out.csv);
    expect(out.days, 3, reason: 'two period days and day 6; the empty day is skipped');
    expect(rows.first,
        'Date,Period,Cycle day,Flow,Symptoms,Mood,How the day feels,Discharge,Sex,Ovulation test,Temperature (°C),Pill,My tags,Note');
    expect(rows[1], '2026-03-01,Yes,1,Heavy,,,,,,,,,,');
    expect(rows[2], '2026-03-02,Yes,2,,,,,,,,,,,Felt fine');
    // Symptoms in written order; a deleted tag is dropped.
    expect(rows[3], '2026-03-06,,6,,Cramps; Headache,Relaxed,,,,,36.55,Taken,Coffee,');
    expect(rows.last, '', reason: 'file ends with a line break');
  });

  test('Fahrenheit converts the number and names the unit', () {
    final out = buildLogCsv(
      periods: const [],
      values: {e(d1): {Category.temperature: {'37.00'}}},
      notes: const {},
      fahrenheit: true,
    );
    expect(lines(out.csv)[0], contains('Temperature (°F)'));
    expect(lines(out.csv)[1], '2026-03-01,,,,,,,,,,98.6,,,');
  });

  test('nothing logged gives only the header', () {
    final out = buildLogCsv(periods: const [], values: const {}, notes: const {});
    expect(out.days, 0);
    expect(lines(out.csv).length, 2);
  });

  test('fields are quoted and formula-like text is neutralised', () {
    expect(csvField('plain'), 'plain');
    expect(csvField('a, b'), '"a, b"');
    expect(csvField('say "hi"'), '"say ""hi"""');
    expect(csvField('line\nbreak'), '"line\nbreak"');
    expect(csvField('=HYPERLINK("x")'), '"\'=HYPERLINK(""x"")"');
    expect(csvField('+1 day'), "'+1 day");
    expect(csvField('@home'), "'@home");
    expect(csvField('-1.5'), '-1.5');
    expect(csvField(''), '');
  });

  test('a note with commas and lines stays in one field', () {
    final out = buildLogCsv(
      periods: const [],
      values: const {},
      notes: {e(d1): 'Tired, then\nbetter'},
    );
    expect(out.csv, endsWith('2026-03-01,,,,,,,,,,,,,"Tired, then\nbetter"\r\n'));
  });

  Future<void> openSettings(WidgetTester tester, List<PeriodRange> periods) async {
    await tester.binding.setSurfaceSize(const Size(412, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(
      key: UniqueKey(),
      overrides: [
        settingsProvider.overrideWith((ref) => Stream.value(const AppSettings({'onboarded': 'true'}))),
        periodRepositoryProvider.overrideWithValue(_Periods(periods)),
        entryRepositoryProvider.overrideWithValue(_Entries()),
      ],
      child: MaterialApp(theme: ldTheme(Brightness.light), home: const Scaffold(body: SettingsScreen())),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Export spreadsheet (CSV)'));
    await tester.pumpAndSettle();
  }

  testWidgets('Settings: export says how many days and warns it is not encrypted', (tester) async {
    await openSettings(tester, [PeriodRange(start: d1, end: d1.addDays(3))]);
    expect(find.text('Export spreadsheet'), findsOneWidget);
    expect(find.textContaining('4 days of your log'), findsOneWidget);
    expect(find.textContaining('not encrypted'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Export spreadsheet'), findsNothing);
  });

  testWidgets('Settings: export with nothing logged says so', (tester) async {
    await openSettings(tester, const []);
    expect(find.text('Export spreadsheet'), findsNothing);
    expect(find.text('Nothing logged yet'), findsOneWidget);
  });
}
