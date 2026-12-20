import 'package:material_ui/material_ui.dart';

/// Lil Dipper design tokens (proposal v1). See UI_DESIGN_SYSTEM.md.
/// Components read these instead of raw hex values.
class LdColors {
  LdColors._();

  // Core earth palette: light greens and terracottas on warm cream.
  static const deepBotanical = Color(0xFF46703F); // primary green, 5:1 on cream
  static const sage = Color(0xFFA8C49A); // light green
  static const sageSoft = Color(0xFFDDE9D3);
  static const moss = Color(0xFF6F8F55);
  static const terracotta = Color(0xFFA9532F); // 4.6:1 on cream
  static const terracottaLight = Color(0xFFE6A585);
  static const terracottaSoft = Color(0xFFF4DCCB);
  static const bark = Color(0xFF5B4636);
  static const cream = Color(0xFFF6F0E4);
  static const riverSlate = Color(0xFF4F6670);
  static const amber = Color(0xFFC08A3E);
  static const lavender = Color(0xFF9A8FB5);
  static const twilight = Color(0xFF1A2340);

  // Functional colours. Period and fertile marks move away from clinical
  // red/pink to warm terracotta and sage-teal while staying distinguishable
  // for common colour-vision deficiencies (always paired with shape/text).
  static const period = Color(0xFFB4533C);
  static const periodPredicted = Color(0xFFE9C3B6);
  static const fertile = Color(0xFF3F8A7A);
  static const fertileSoft = Color(0xFFCFE3DC);
  static const ovulation = Color(0xFF2E6B5C);

  // Surfaces.
  static const surfaceLight = cream;
  static const surfaceDark = Color(0xFF1A1B16);
  static const inkLight = Color(0xFF22261F);
  static const inkDark = Color(0xFFEDE8DC);
}

class LdSpace {
  LdSpace._();
  static const xs = 4.0, sm = 8.0, md = 12.0, lg = 16.0, xl = 24.0, xxl = 32.0;
}

class LdRadius {
  LdRadius._();
  static const card = 20.0, chip = 14.0, sheet = 28.0;
}

/// Typography: an editorial serif for display moments, a clean sans for
/// everything functional, tabular figures for cycle numbers. Until the
/// proposed fonts (Fraunces + Inter, both SIL OFL) are bundled, the system
/// serif and sans stand in.
class LdType {
  LdType._();
  static const serifFamily = 'serif';

  static TextStyle display(Color c) => TextStyle(
    fontFamily: serifFamily,
    fontSize: 30,
    height: 1.15,
    color: c,
    letterSpacing: -0.3,
  );
  static TextStyle title(Color c) =>
      TextStyle(fontFamily: serifFamily, fontSize: 20, height: 1.25, color: c);
  static TextStyle label(Color c) => TextStyle(
    fontSize: 12,
    height: 1.3,
    letterSpacing: 1.1,
    fontWeight: FontWeight.w600,
    color: c,
  );
  static TextStyle body(Color c) =>
      TextStyle(fontSize: 15, height: 1.45, color: c);
  static TextStyle number(Color c) => TextStyle(
    fontSize: 44,
    height: 1,
    fontWeight: FontWeight.w300,
    color: c,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
}

ThemeData ldTheme(Brightness b) {
  final dark = b == Brightness.dark;
  final scheme = ColorScheme.fromSeed(
    seedColor: LdColors.sage,
    brightness: b,
    surface: dark ? LdColors.surfaceDark : LdColors.surfaceLight,
    primary: dark ? const Color(0xFFB4D1A6) : LdColors.deepBotanical,
    primaryContainer: dark ? const Color(0xFF34502F) : LdColors.sageSoft,
    onPrimaryContainer: dark ? const Color(0xFFDDE9D3) : const Color(0xFF1E3A1B),
    secondary: dark ? LdColors.terracottaLight : LdColors.terracotta,
    onSecondary: dark ? const Color(0xFF3D1A0B) : Colors.white,
    secondaryContainer: dark ? const Color(0xFF6B3420) : LdColors.terracottaSoft,
    onSecondaryContainer: dark ? const Color(0xFFF4DCCB) : const Color(0xFF5A2A14),
    tertiary: dark ? LdColors.terracottaLight : LdColors.terracotta,
  );
  final base = ThemeData(colorScheme: scheme, useMaterial3: true);
  final ink = scheme.onSurface;
  return base.copyWith(
    scaffoldBackgroundColor: scheme.surface,
    textTheme: base.textTheme.copyWith(
      displayMedium: base.textTheme.displayMedium?.copyWith(fontFamily: LdType.serifFamily),
      headlineMedium: base.textTheme.headlineMedium?.copyWith(fontFamily: LdType.serifFamily),
      titleLarge: base.textTheme.titleLarge?.copyWith(fontFamily: LdType.serifFamily),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      foregroundColor: ink,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: LdType.title(ink).copyWith(fontSize: 22),
    ),
    cardTheme: CardThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(LdRadius.card)),
    ),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(LdRadius.chip)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(LdRadius.sheet))),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Color.alphaBlend(scheme.primary.withValues(alpha: 0.05), scheme.surface),
      indicatorColor: scheme.secondaryContainer,
    ),
  );
}
