import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/core/local_date.dart';
import 'package:lil_dipper/data/database.dart';
import 'package:lil_dipper/data/flo_importer.dart';
import 'package:lil_dipper/data/repositories.dart';
import 'package:lil_dipper/domain/categories.dart';
import 'package:lil_dipper/domain/flo_import.dart';

final today = LocalDate(2026, 12, 19);
LocalDate d(String s) => LocalDate.parse(s);

/// A made-up export in the shape open-source importers read.
String sample() => jsonEncode({
      'operationalData': {
        'cycles': [
          // Out of order, mixed date forms.
          {'period_start_date': '2026-11-20 00:00:00.0', 'period_end_date': '2026-11-24 00:00:00.0'},
          {
            'period_start_date': '2026-10-23T00:00:00Z',
            'period_end_date': '2026-10-27T00:00:00Z',
            'period_intensity': '{"0":"heavy","1":"2","2":"light"}',
          },
          // Duplicate start: merged, longer end kept.
          {'period_start_date': '2026-11-20', 'period_end_date': '2026-11-25'},
          // Missing end: one day. Absurd length: capped at 20 days.
          {'period_start_date': '2026-09-25'},
          {'period_start_date': '2026-08-01', 'period_end_date': '2026-09-20'},
          // Unreadable dates are skipped.
          {'period_start_date': 'soon'},
          {'period_start_date': '2031-01-01'},
        ],
        'notes': [
          {'date': '2026-11-21', 'text': '  Felt rough  '},
          {'date': '2026-11-22', 'text': ''},
        ],
        'point_events_manual_v2': [
          {'category': 'Symptom', 'subcategory': 'DrawingPain', 'date': '2026-11-20'},
          {'category': 'Symptom', 'subcategory': 'Headache', 'local_date': '2026-11-21', 'date': '2026-11-22'},
          {'category': 'Symptom', 'subcategory': 'Insomnia', 'date': '2026-11-21'},
          {'category': 'Symptom', 'subcategory': 'EverythingFine', 'date': '2026-11-26'},
          {'category': 'Mood', 'subcategory': 'Swings', 'date': '2026-11-21'},
          {'category': 'Mood', 'subcategory': 'VeryselfCritical', 'date': '2026-11-21'},
          {'category': 'Fluid', 'subcategory': 'Eggwhite', 'date': '2026-12-05'},
          {'category': 'Sex', 'subcategory': 'SexUnprotected', 'date': '2026-12-06'},
          {'category': 'Sex', 'subcategory': 'HighDrive', 'date': '2026-12-06'},
          {'category': 'OvulationTest', 'subcategory': 'Positive', 'date': '2026-12-04'},
          {'category': 'OvulationTest', 'subcategory': 'FaintLine', 'date': '2026-12-03'},
          {'category': 'Period', 'subcategory': 'Medium', 'date': '2026-11-21'},
          {'category': 'BasalTemperature', 'value': 97.7, 'date': '2026-12-07'},
          {'category': 'Pills', 'subcategory': 'Taken', 'date': 1796342400}, // epoch seconds
          {'category': 'Weight', 'value': 60, 'date': '2026-12-07'},
          {'category': 'Symptom', 'subcategory': 'Acne'}, // no date
        ],
      },
    });

void main() {
  group('FloExport.parse', () {
    late FloExport flo;
    setUp(() => flo = FloExport.parse(sample(), today: today));

    test('periods are sorted, merged, capped and clipped', () {
      expect(flo.periods.map((p) => '${p.start}..${p.end}'), [
        '2026-08-01..2026-08-20',
        '2026-09-25..2026-09-25',
        '2026-10-23..2026-10-27',
        '2026-11-20..2026-11-25',
      ]);
    });

    test('flow comes from period_intensity and flow events', () {
      expect(flo.values[d('2026-10-23')]![Category.flow], {'heavy'});
      expect(flo.values[d('2026-10-24')]![Category.flow], {'medium'});
      expect(flo.values[d('2026-10-25')]![Category.flow], {'light'});
      expect(flo.values[d('2026-11-21')]![Category.flow], {'medium'});
    });

    test('items map to Lil Dipper options, local_date preferred', () {
      expect(flo.values[d('2026-11-20')]![Category.symptom], {'cramps'});
      expect(flo.values[d('2026-11-21')]![Category.symptom], {'headache'});
      expect(flo.values[d('2026-11-22')], isNull);
      expect(flo.values[d('2026-11-21')]![Category.mood], {'mood_swings'});
      expect(flo.values[d('2026-12-05')]![Category.discharge], {'egg_white'});
      expect(flo.values[d('2026-12-06')]![Category.sex], {'unprotected'});
      expect(flo.values[d('2026-12-04')]![Category.ovulationTest], {'positive'});
      expect(flo.values[d('2026-12-07')]![Category.temperature], {'36.50'}); // from 97.7 °F
      expect(flo.values[d('2026-12-04')]![Category.pill], {'taken'});
      expect(flo.values[d('2026-11-26')], isNull); // "everything fine" logs nothing
    });

    test('notes keep Flo text and items with no matching option', () {
      expect(flo.notes[d('2026-11-21')], 'Felt rough\nFrom Flo: insomnia, very self-critical');
      expect(flo.notes[d('2026-12-06')], 'From Flo: sex drive high');
      expect(flo.notes[d('2026-12-03')], 'From Flo: ovulation test faint line');
      expect(flo.notes.containsKey(d('2026-11-22')), isFalse);
    });

    test('unreadable items are counted', () {
      // 2 cycles with bad dates, the weight entry, the dateless symptom.
      expect(flo.skipped, 4);
    });

    test('events at the root or under pointEventsManualData are found', () {
      final root = FloExport.parse(
          jsonEncode({
            'point_events_manual_v2': [
              {'category': 'Symptom', 'subcategory': 'Bloating', 'date': '2026-12-01'}
            ]
          }),
          today: today);
      expect(root.values[d('2026-12-01')]![Category.symptom], {'bloating'});
      final nested = FloExport.parse(
          jsonEncode({
            'pointEventsManualData': {
              'point_events_manual_v2': [
                {'category': 'Mood', 'subcategory': 'Happy', 'date': '2026-12-02'}
              ]
            }
          }),
          today: today);
      expect(nested.values[d('2026-12-02')]![Category.mood], {'happy'});
    });

    test('other files are refused with a clear message', () {
      expect(() => FloExport.parse('Period started 3 Dec', today: today),
          throwsA(isA<FormatException>().having((e) => e.message, 'message', contains('JSON'))));
      expect(() => FloExport.parse('{"version": 2, "records": []}', today: today),
          throwsA(isA<FormatException>()));
      expect(() => FloExport.parse('[1, 2]', today: today), throwsA(isA<FormatException>()));
    });
  });

  group('FloImporter', () {
    late AppDatabase db;
    late PeriodRepository periods;
    late EntryRepository entries;
    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      periods = PeriodRepository(db);
      entries = EntryRepository(db);
    });
    tearDown(() => db.close());

    test('adds without replacing, and a second import changes nothing', () async {
      // Already logged in Lil Dipper.
      await periods.addRange(d('2026-11-19'), d('2026-11-21'));
      await entries.setValues(d('2026-11-21'), Category.flow, {'light'});
      await entries.setValues(d('2026-11-21'), Category.symptom, {'bloating'});
      await entries.setNote(d('2026-11-21'), 'My own note');

      final flo = FloExport.parse(sample(), today: today);
      final importer = FloImporter(db, periods, entries);
      final added = await importer.apply(flo);
      expect(added, greaterThan(0));

      final ranges = await periods.all();
      expect(ranges.map((r) => '${r.start}..${r.end}'), contains('2026-11-19..2026-11-25'));
      final all = await entries.everything();
      final day = all.values[d('2026-11-21').epochDay]!;
      expect(day[Category.flow], {'light'}, reason: 'single choice already set: kept');
      expect(day[Category.symptom], {'bloating', 'headache'});
      expect(all.notes[d('2026-11-21').epochDay],
          'My own note\n\nFelt rough\nFrom Flo: insomnia, very self-critical');
      expect(all.values[d('2026-10-23').epochDay]![Category.flow], {'heavy'});

      expect(await importer.apply(flo), 0);
    });
  });
}
