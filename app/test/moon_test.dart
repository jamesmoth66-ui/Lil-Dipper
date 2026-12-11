import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/domain/astro/moon.dart';

/// Reference values: Meeus worked examples 47.a and 25.a, and well-known
/// eclipse instants (an eclipse happens at a new or full moon).
void main() {
  test('Meeus example 47.a: Moon longitude on 1992-04-12 0h TT', () {
    // JDE 2448724.5 → T = -0.077221081451
    const t = -0.077221081451;
    expect(Astro.moonGeometricLongitudeAt(t), closeTo(133.162655, 0.0005));
    expect(Astro.moonLongitudeAt(t), closeTo(133.167265, 0.002));
  });

  test('Meeus example 25.a: Sun apparent longitude on 1992-10-13 0h TT', () {
    const t = -0.072183436;
    expect(Astro.sunLongitudeAt(t), closeTo(199.909, 0.01));
  });

  group('phase instants (within 10 minutes)', () {
    void near(DateTime got, DateTime want) =>
        expect(got.difference(want).inMinutes.abs(), lessThanOrEqualTo(10),
            reason: 'got $got, want $want');

    test('new moon of the 2024-04-08 total solar eclipse', () {
      near(Astro.nextPhaseInstant(DateTime.utc(2024, 4, 1), 0), DateTime.utc(2024, 4, 8, 18, 21));
    });
    test('full moon of the 2025-03-14 total lunar eclipse', () {
      near(Astro.nextPhaseInstant(DateTime.utc(2025, 3, 7), 180), DateTime.utc(2025, 3, 14, 6, 55));
    });
    test('full moon of the 2025-09-07 total lunar eclipse', () {
      near(Astro.nextPhaseInstant(DateTime.utc(2025, 9, 1), 180), DateTime.utc(2025, 9, 7, 18, 9));
    });
  });

  test('Moon and Sun share a sign at a solar eclipse (Aries, 2024-04-08)', () {
    final t = DateTime.utc(2024, 4, 8, 18, 21);
    expect(ZodiacSign.fromLongitude(Astro.moonLongitude(t)), ZodiacSign.aries);
    expect(ZodiacSign.fromLongitude(Astro.sunLongitude(t)), ZodiacSign.aries);
    expect(Astro.illumination(t), lessThan(0.001));
  });

  test('full Moon opposite the Sun: Virgo Moon, Pisces Sun (2025-03-14)', () {
    final t = DateTime.utc(2025, 3, 14, 6, 55);
    expect(ZodiacSign.fromLongitude(Astro.moonLongitude(t)), ZodiacSign.virgo);
    expect(ZodiacSign.fromLongitude(Astro.sunLongitude(t)), ZodiacSign.pisces);
    expect(Astro.illumination(t), greaterThan(0.999));
  });

  test('day naming: principal phase only on its own day', () {
    // Lunar eclipse full moon 2025-09-07 18:09 UTC; using local = UTC here
    // is fine because DateTime(...) is local and tests only check order.
    final full = MoonDay.forLocalDay(DateTime.utc(2025, 9, 7, 18, 9).toLocal());
    expect(full.phase, MoonPhase.fullMoon);
    final before = MoonDay.forLocalDay(DateTime.utc(2025, 9, 7, 18, 9).toLocal().subtract(const Duration(days: 3)));
    expect(before.phase, MoonPhase.waxingGibbous);
    final after = MoonDay.forLocalDay(DateTime.utc(2025, 9, 7, 18, 9).toLocal().add(const Duration(days: 3)));
    expect(after.phase, MoonPhase.waningGibbous);
  });

  test('each day of a lunation gets exactly one of each principal phase', () {
    final counts = <MoonPhase, int>{};
    var d = DateTime(2026, 1, 1);
    for (var i = 0; i < 29; i++) {
      final p = MoonDay.forLocalDay(d).phase;
      counts[p] = (counts[p] ?? 0) + 1;
      d = DateTime(d.year, d.month, d.day + 1);
    }
    for (final p in [MoonPhase.newMoon, MoonPhase.firstQuarter, MoonPhase.fullMoon, MoonPhase.lastQuarter]) {
      expect(counts[p], inInclusiveRange(0, 1), reason: '$p');
    }
    expect(counts.values.fold<int>(0, (a, b) => a + b), 29);
  });

  group('JPL Horizons apparent ecliptic longitude (within 0.02°)', () {
    final cases = {
      DateTime.utc(2025, 1, 1): 293.9136,
      DateTime.utc(2026, 3, 19, 1, 23): 358.4467,
      DateTime.utc(2026, 7, 1, 12): 296.2158,
      DateTime.utc(2027, 1, 1): 204.6139,
    };
    cases.forEach((t, want) {
      test('$t', () {
        final got = Astro.moonLongitude(t);
        final diff = ((got - want + 540) % 360) - 180;
        expect(diff.abs(), lessThan(0.02), reason: 'got $got want $want');
      });
    });
  });

  group('USNO phase instants (within 5 minutes)', () {
    final cases = <(DateTime, double, DateTime)>[
      (DateTime.utc(2026, 3, 12), 0, DateTime.utc(2026, 3, 19, 1, 23)),
      (DateTime.utc(2026, 12, 17), 180, DateTime.utc(2026, 12, 24, 1, 28)),
      (DateTime.utc(2027, 1, 1), 0, DateTime.utc(2027, 1, 7, 20, 24)),
    ];
    for (final (from, target, want) in cases) {
      test('$want', () {
        final got = Astro.nextPhaseInstant(from, target);
        expect(got.difference(want).inMinutes.abs(), lessThanOrEqualTo(5), reason: 'got $got');
      });
    }
  });
}
