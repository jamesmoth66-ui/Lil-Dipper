import 'dart:ui';

/// Colours and parameters for one season of the willow. Every field can be
/// interpolated, so the scene moves smoothly around the seasonal wheel.
class WillowPalette {
  const WillowPalette({
    required this.skyTop,
    required this.skyHorizon,
    required this.hillsFar,
    required this.hillsNear,
    required this.water,
    required this.waterDeep,
    required this.trunk,
    required this.foliage,
    required this.foliageLight,
    required this.accent,
    required this.light,
    required this.density,
    required this.night,
  });

  final Color skyTop, skyHorizon, hillsFar, hillsNear, water, waterDeep;
  final Color trunk, foliage, foliageLight, accent, light;

  /// Share of leaf positions that carry a leaf, 0..1.
  final double density;

  /// 0 = full daylight, 1 = deep night. Controls moon brightness.
  final double night;

  static WillowPalette lerp(WillowPalette a, WillowPalette b, double t) {
    Color c(Color x, Color y) => Color.lerp(x, y, t)!;
    double d(double x, double y) => x + (y - x) * t;
    return WillowPalette(
      skyTop: c(a.skyTop, b.skyTop),
      skyHorizon: c(a.skyHorizon, b.skyHorizon),
      hillsFar: c(a.hillsFar, b.hillsFar),
      hillsNear: c(a.hillsNear, b.hillsNear),
      water: c(a.water, b.water),
      waterDeep: c(a.waterDeep, b.waterDeep),
      trunk: c(a.trunk, b.trunk),
      foliage: c(a.foliage, b.foliage),
      foliageLight: c(a.foliageLight, b.foliageLight),
      accent: c(a.accent, b.accent),
      light: c(a.light, b.light),
      density: d(a.density, b.density),
      night: d(a.night, b.night),
    );
  }

  /// Palette at a continuous [season] (0 menstrual … 3 luteal, wrapping).
  static WillowPalette at(double season) {
    final s = season % 4;
    final i = s.floor();
    final f = s - i;
    final eased = f * f * (3 - 2 * f);
    return lerp(seasons[i], seasons[(i + 1) % 4], eased);
  }

  /// Menstrual (winter), follicular (spring), ovulation (summer), luteal (autumn).
  static const seasons = [
    WillowPalette(
      skyTop: Color(0xFF141B33),
      skyHorizon: Color(0xFF3B4A6E),
      hillsFar: Color(0xFF29355A),
      hillsNear: Color(0xFF1E2846),
      water: Color(0xFF223052),
      waterDeep: Color(0xFF121A30),
      trunk: Color(0xFF2B2833),
      foliage: Color(0xFF7D8BA3),
      foliageLight: Color(0xFFC3CEDC),
      accent: Color(0xFFD9E1EC),
      light: Color(0xFFDDE5F2),
      density: 0.28,
      night: 1,
    ),
    WillowPalette(
      skyTop: Color(0xFFB9CCC6),
      skyHorizon: Color(0xFFF2ECDD),
      hillsFar: Color(0xFFC4D2C0),
      hillsNear: Color(0xFFA6BBA2),
      water: Color(0xFF9DB6B0),
      waterDeep: Color(0xFF6F8E89),
      trunk: Color(0xFF6A5444),
      foliage: Color(0xFF93B183),
      foliageLight: Color(0xFFD3E3BF),
      accent: Color(0xFFE6EED8),
      light: Color(0xFFFFF8E8),
      density: 0.62,
      night: 0.15,
    ),
    WillowPalette(
      skyTop: Color(0xFFE2B86A),
      skyHorizon: Color(0xFFF7E6BE),
      hillsFar: Color(0xFFA9B88A),
      hillsNear: Color(0xFF7E9A6B),
      water: Color(0xFF5E9183),
      waterDeep: Color(0xFF2F5E54),
      trunk: Color(0xFF55402F),
      foliage: Color(0xFF2C6E48),
      foliageLight: Color(0xFF79B46E),
      accent: Color(0xFFFFE7A3),
      light: Color(0xFFFFE9B0),
      density: 1,
      night: 0.25,
    ),
    WillowPalette(
      skyTop: Color(0xFF8E6E66),
      skyHorizon: Color(0xFFE5C7AA),
      hillsFar: Color(0xFFA88E7A),
      hillsNear: Color(0xFF7F6C58),
      water: Color(0xFF6F6A60),
      waterDeep: Color(0xFF423F3A),
      trunk: Color(0xFF4A372B),
      foliage: Color(0xFF9C7A3C),
      foliageLight: Color(0xFF6F7B47),
      accent: Color(0xFFC79392),
      light: Color(0xFFF3D6B4),
      density: 0.72,
      night: 0.55,
    ),
  ];
}
