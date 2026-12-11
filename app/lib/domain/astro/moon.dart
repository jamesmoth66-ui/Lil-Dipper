import 'dart:math' as math;

/// On-device lunar calculations, implemented from the published formulas in
/// Jean Meeus, "Astronomical Algorithms" (2nd ed.): chapter 25 (Sun, low
/// accuracy), chapter 47 (Moon position, main periodic terms) and the
/// standard illuminated-fraction relation. Accuracy of the Moon's ecliptic
/// longitude is better than about 0.01°, which is far more than enough to
/// name the phase and the tropical zodiac sign (a sign spans 30°).
///
/// Pure Dart, no network, no third-party ephemeris.
class Astro {
  Astro._();

  /// TT − UTC. ~69 s in 2025–2027; drifting by well under a second a year.
  /// Errors of a minute here move the Moon by only ~0.0005°.
  static const deltaTSeconds = 69.2;

  static double julianDay(DateTime utc) {
    final u = utc.toUtc();
    return u.millisecondsSinceEpoch / 86400000.0 + 2440587.5;
  }

  /// Julian centuries of Terrestrial Time since J2000.0.
  static double centuries(DateTime utc) =>
      (julianDay(utc) + deltaTSeconds / 86400.0 - 2451545.0) / 36525.0;

  static double _norm(double deg) {
    final r = deg % 360.0;
    return r < 0 ? r + 360.0 : r;
  }

  static double _sin(double deg) => math.sin(deg * math.pi / 180.0);

  /// Nutation in longitude (degrees), dominant terms (Meeus ch. 22, ±0.5").
  static double _nutationLongitude(double t) {
    final omega = 125.04452 - 1934.136261 * t;
    final lSun = 280.4665 + 36000.7698 * t;
    final lMoon = 218.3165 + 481267.8813 * t;
    final arcsec =
        -17.20 * _sin(omega) -
        1.32 * _sin(2 * lSun) -
        0.23 * _sin(2 * lMoon) +
        0.21 * _sin(2 * omega);
    return arcsec / 3600.0;
  }

  /// Apparent geocentric ecliptic longitude of the Sun, degrees [0, 360).
  static double sunLongitude(DateTime utc) => sunLongitudeAt(centuries(utc));

  static double sunLongitudeAt(double t) {
    final l0 = 280.46646 + 36000.76983 * t + 0.0003032 * t * t;
    final m = 357.52911 + 35999.05029 * t - 0.0001537 * t * t;
    final c =
        (1.914602 - 0.004817 * t - 0.000014 * t * t) * _sin(m) +
        (0.019993 - 0.000101 * t) * _sin(2 * m) +
        0.000289 * _sin(3 * m);
    final omega = 125.04 - 1934.136 * t;
    return _norm(l0 + c - 0.00569 - 0.00478 * _sin(omega));
  }

  /// Apparent geocentric ecliptic longitude of the Moon, degrees [0, 360).
  static double moonLongitude(DateTime utc) => moonLongitudeAt(centuries(utc));

  static double moonLongitudeAt(double t) =>
      _norm(moonGeometricLongitudeAt(t) + _nutationLongitude(t));

  /// Moon's longitude before nutation (Meeus eq. 47 with table 47.A).
  static double moonGeometricLongitudeAt(double t) {
    final t2 = t * t, t3 = t2 * t, t4 = t3 * t;
    final lp =
        218.3164477 +
        481267.88123421 * t -
        0.0015786 * t2 +
        t3 / 538841 -
        t4 / 65194000;
    final d =
        297.8501921 +
        445267.1114034 * t -
        0.0018819 * t2 +
        t3 / 545868 -
        t4 / 113065000;
    final m = 357.5291092 + 35999.0502909 * t - 0.0001536 * t2 + t3 / 24490000;
    final mp =
        134.9633964 +
        477198.8675055 * t +
        0.0087414 * t2 +
        t3 / 69699 -
        t4 / 14712000;
    final f =
        93.2720950 +
        483202.0175233 * t -
        0.0036539 * t2 -
        t3 / 3526000 +
        t4 / 863310000;
    final e = 1 - 0.002516 * t - 0.0000074 * t2;
    final a1 = 119.75 + 131.849 * t;
    final a2 = 53.09 + 479264.290 * t;

    var sum = 0.0;
    for (final row in _longitudeTerms) {
      final arg = row[0] * d + row[1] * m + row[2] * mp + row[3] * f;
      var coeff = row[4].toDouble();
      final mAbs = row[1].abs();
      if (mAbs == 1) coeff *= e;
      if (mAbs == 2) coeff *= e * e;
      sum += coeff * _sin(arg);
    }
    sum += 3958 * _sin(a1) + 1962 * _sin(lp - f) + 318 * _sin(a2);
    return _norm(lp + sum / 1e6);
  }

  /// Sun–Moon elongation in longitude, degrees [0, 360). 0 = new, 180 = full.
  static double elongation(DateTime utc) {
    final t = centuries(utc);
    return _norm(moonLongitudeAt(t) - sunLongitudeAt(t));
  }

  /// Fraction of the Moon's disc lit, 0..1.
  static double illumination(DateTime utc) =>
      (1 - math.cos(elongation(utc) * math.pi / 180.0)) / 2;

  /// Next instant after [from] when the elongation reaches [target] degrees
  /// (0 = new moon, 90 = first quarter, 180 = full, 270 = last quarter).
  /// Accurate to about a minute.
  static DateTime nextPhaseInstant(DateTime from, double target) {
    double offset(DateTime t) => _norm(elongation(t) - target);
    // Elongation grows ~12.2°/day; step 6 h until it wraps past the target.
    var a = from.toUtc();
    var prev = offset(a);
    for (var i = 0; i < 4 * 31; i++) {
      final b = a.add(const Duration(hours: 6));
      final cur = offset(b);
      if (cur < prev) {
        // Wrapped from ~360 to ~0 between a and b: bisect.
        var lo = a, hi = b;
        while (hi.difference(lo).inSeconds > 20) {
          final mid = lo.add(
            Duration(seconds: hi.difference(lo).inSeconds ~/ 2),
          );
          if (offset(mid) > 180) {
            lo = mid;
          } else {
            hi = mid;
          }
        }
        return hi;
      }
      a = b;
      prev = cur;
    }
    throw StateError('No lunar phase found within a month');
  }
}

/// The eight conventional names. A principal phase (new, first quarter,
/// full, last quarter) is used only for the calendar day containing its
/// instant; other days get the intermediate name.
enum MoonPhase {
  newMoon('New Moon'),
  waxingCrescent('Waxing Crescent'),
  firstQuarter('First Quarter'),
  waxingGibbous('Waxing Gibbous'),
  fullMoon('Full Moon'),
  waningGibbous('Waning Gibbous'),
  lastQuarter('Last Quarter'),
  waningCrescent('Waning Crescent');

  const MoonPhase(this.label);
  final String label;

  bool get isWaxing => index >= 1 && index <= 3;
}

enum ZodiacSign {
  aries('Aries'),
  taurus('Taurus'),
  gemini('Gemini'),
  cancer('Cancer'),
  leo('Leo'),
  virgo('Virgo'),
  libra('Libra'),
  scorpio('Scorpio'),
  sagittarius('Sagittarius'),
  capricorn('Capricorn'),
  aquarius('Aquarius'),
  pisces('Pisces');

  const ZodiacSign(this.label);
  final String label;

  /// Tropical sign for an ecliptic longitude in degrees.
  static ZodiacSign fromLongitude(double deg) =>
      ZodiacSign.values[((deg % 360 + 360) % 360 ~/ 30).toInt() % 12];
}

/// What the app shows about the Moon for one local calendar day.
class MoonDay {
  const MoonDay({
    required this.phase,
    required this.illumination,
    required this.elongation,
    required this.sign,
    required this.longitude,
  });

  final MoonPhase phase;

  /// Lit fraction at local noon, 0..1.
  final double illumination;

  /// Sun–Moon elongation at local noon, degrees; drives the drawn shape.
  final double elongation;

  /// Tropical sign of the Moon at local noon.
  final ZodiacSign sign;
  final double longitude;

  /// Moon for the local calendar day containing [local] (device time zone).
  factory MoonDay.forLocalDay(DateTime local) {
    final start = DateTime(local.year, local.month, local.day);
    final end = DateTime(local.year, local.month, local.day + 1);
    final noon = DateTime(local.year, local.month, local.day, 12);
    final e0 = Astro.elongation(start);
    final e1 = Astro.elongation(end);
    final eNoon = Astro.elongation(noon);
    final lon = Astro.moonLongitude(noon);

    MoonPhase phase;
    bool crosses(double target) {
      final a = (e0 - target + 360) % 360;
      final b = (e1 - target + 360) % 360;
      return b < a; // passed through the target during the day
    }

    if (crosses(0)) {
      phase = MoonPhase.newMoon;
    } else if (crosses(90)) {
      phase = MoonPhase.firstQuarter;
    } else if (crosses(180)) {
      phase = MoonPhase.fullMoon;
    } else if (crosses(270)) {
      phase = MoonPhase.lastQuarter;
    } else if (eNoon < 90) {
      phase = MoonPhase.waxingCrescent;
    } else if (eNoon < 180) {
      phase = MoonPhase.waxingGibbous;
    } else if (eNoon < 270) {
      phase = MoonPhase.waningGibbous;
    } else {
      phase = MoonPhase.waningCrescent;
    }
    return MoonDay(
      phase: phase,
      illumination: (1 - math.cos(eNoon * math.pi / 180)) / 2,
      elongation: eNoon,
      sign: ZodiacSign.fromLongitude(lon),
      longitude: lon,
    );
  }
}

// Meeus table 47.A: multiples of D, M, M', F and the sine coefficient of
// the longitude in units of 0.000001°.
const _longitudeTerms = <List<int>>[
  [0, 0, 1, 0, 6288774],
  [2, 0, -1, 0, 1274027],
  [2, 0, 0, 0, 658314],
  [0, 0, 2, 0, 213618],
  [0, 1, 0, 0, -185116],
  [0, 0, 0, 2, -114332],
  [2, 0, -2, 0, 58793],
  [2, -1, -1, 0, 57066],
  [2, 0, 1, 0, 53322],
  [2, -1, 0, 0, 45758],
  [0, 1, -1, 0, -40923],
  [1, 0, 0, 0, -34720],
  [0, 1, 1, 0, -30383],
  [2, 0, 0, -2, 15327],
  [0, 0, 1, 2, -12528],
  [0, 0, 1, -2, 10980],
  [4, 0, -1, 0, 10675],
  [0, 0, 3, 0, 10034],
  [4, 0, -2, 0, 8548],
  [2, 1, -1, 0, -7888],
  [2, 1, 0, 0, -6766],
  [1, 0, -1, 0, -5163],
  [1, 1, 0, 0, 4987],
  [2, -1, 1, 0, 4036],
  [2, 0, 2, 0, 3994],
  [4, 0, 0, 0, 3861],
  [2, 0, -3, 0, 3665],
  [0, 1, -2, 0, -2689],
  [2, 0, -1, 2, -2602],
  [2, -1, -2, 0, 2390],
  [1, 0, 1, 0, -2348],
  [2, -2, 0, 0, 2236],
  [0, 1, 2, 0, -2120],
  [0, 2, 0, 0, -2069],
  [2, -2, -1, 0, 2048],
  [2, 0, 1, -2, -1773],
  [2, 0, 0, 2, -1595],
  [4, -1, -1, 0, 1215],
  [0, 0, 2, 2, -1110],
  [3, 0, -1, 0, -892],
  [2, 1, 1, 0, -810],
  [4, -1, -2, 0, 759],
  [0, 2, -1, 0, -713],
  [2, 2, -1, 0, -700],
  [2, 1, -2, 0, 691],
  [2, -1, 0, -2, 596],
  [4, 0, 1, 0, 549],
  [0, 0, 4, 0, 537],
  [4, -1, 0, 0, 520],
  [1, 0, -2, 0, -487],
  [2, 1, 0, -2, -399],
  [0, 0, 2, -2, -381],
  [1, 1, 1, 0, 351],
  [3, 0, -2, 0, -340],
  [4, 0, -3, 0, 330],
  [2, -1, 2, 0, 327],
  [0, 2, 1, 0, -323],
  [1, 1, -1, 0, 299],
  [2, 0, 3, 0, 294],
];
