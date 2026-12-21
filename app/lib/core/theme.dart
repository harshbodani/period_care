import 'package:flutter/material.dart';

/// Soft, modern, elegant palette (rose / blush / cream with a calm sage accent).
class Pc {
  static const rose = Color(0xFFC9617D);
  static const roseDeep = Color(0xFF9E3F5B);
  static const blush = Color(0xFFFBE9EE);
  static const cream = Color(0xFFFFF8F5);
  static const sage = Color(0xFF7FA58F);
  static const plum = Color(0xFF3B2A35);
  static const mist = Color(0xFF8C7A84);
  static const lavender = Color(0xFFB9A7D6);
  static const amber = Color(0xFFE5A663);
  static const peach = Color(0xFFF4B393);

  static Color phaseColor(String phase) => switch (phase) {
        'menstrual' => rose,
        'follicular' => sage,
        'ovulation' => amber,
        'luteal' => lavender,
        _ => mist,
      };

  static String phaseLabel(String phase) => switch (phase) {
        'menstrual' => 'Menstrual',
        'follicular' => 'Follicular',
        'ovulation' => 'Ovulation window',
        'luteal' => 'Luteal',
        _ => 'Unknown',
      };

  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: rose,
      brightness: Brightness.light,
      surface: cream,
    ).copyWith(primary: rose, secondary: sage, onSurface: plum);
    return _base(scheme, cream);
  }

  static ThemeData dark() {
    final scheme = ColorScheme.fromSeed(seedColor: rose, brightness: Brightness.dark)
        .copyWith(primary: const Color(0xFFE58AA3), secondary: sage);
    return _base(scheme, const Color(0xFF1E161B));
  }

  static ThemeData _base(ColorScheme s, Color bg) => ThemeData(
        useMaterial3: true,
        colorScheme: s,
        scaffoldBackgroundColor: bg,
        fontFamily: 'Roboto',
        appBarTheme: AppBarTheme(
          backgroundColor: bg, elevation: 0, centerTitle: false, foregroundColor: s.onSurface,
          titleTextStyle: TextStyle(fontSize: 22, fontWeight: FontWeight.w600, color: s.onSurface),
        ),
        cardTheme: CardThemeData(
          elevation: 0,
          color: s.brightness == Brightness.light ? Colors.white : const Color(0xFF2A2026),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: BorderSide(color: s.outlineVariant.withOpacity(0.35)),
          ),
          margin: EdgeInsets.zero,
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(52),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: s.brightness == Brightness.light ? Colors.white : const Color(0xFF2A2026),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: s.brightness == Brightness.light ? Colors.white : const Color(0xFF2A2026),
          indicatorColor: s.primary.withOpacity(0.18),
          indicatorShape: const StadiumBorder(),
          height: 68,
          labelTextStyle: WidgetStatePropertyAll(TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: s.onSurface)),
        ),
        snackBarTheme: SnackBarThemeData(behavior: SnackBarBehavior.floating, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
        chipTheme: ChipThemeData(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
      );
}
