import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Design tokens and dark theme heavily inspired by Apple Music.
class PulseTheme {
  PulseTheme._();

  // Core Apple Music dark surfaces
  static const Color background = Color(0xFF000000);
  static const Color surface = Color(0xFF141416);
  static const Color surfaceElevated = Color(0xFF1C1C1F);
  static const Color surfaceHighlight = Color(0xFF28282C);

  // Iconic Apple Music–style vibrant rose/crimson accent
  static const Color accent = Color(0xFFFA2D48);
  static const Color accentSoft = Color(0xFFFF4F68);

  // Text colors
  static const Color textPrimary = Color(0xFFFFFFFF);
  static const Color textSecondary = Color(0xFFB3B3BA);
  static const Color textTertiary = Color(0xFF787882);

  // Glass & dividers
  static const Color glassFill = Color(0xB81E1E22);
  static const Color glassBorder = Color(0x28FFFFFF);
  static const Color hairline = Color(0x1FFFFFFF);

  // Shared radii
  static const double radiusSmall = 8;
  static const double radiusMedium = 12;
  static const double radiusLarge = 18;
  static const double radiusCapsule = 32;

  // Shared motion curves (spring-like feel)
  static const Curve springCurve = Curves.easeOutCubic;
  static const Duration fastDuration = Duration(milliseconds: 220);
  static const Duration mediumDuration = Duration(milliseconds: 360);

  static ThemeData darkTheme() {
    final base = ThemeData.dark(useMaterial3: true);
    final isIOS = Platform.isIOS || Platform.isMacOS;
    return base.copyWith(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: background,
      canvasColor: background,
      primaryColor: accent,
      colorScheme: const ColorScheme.dark(
        primary: accent,
        secondary: accentSoft,
        surface: surface,
        surfaceContainerHighest: surfaceHighlight,
        onPrimary: Colors.white,
        onSecondary: Colors.white,
        onSurface: textPrimary,
        error: Color(0xFFFF453A),
      ),
      splashFactory: isIOS ? NoSplash.splashFactory : InkSparkle.splashFactory,
      highlightColor:
          isIOS ? Colors.white.withValues(alpha: 0.06) : Colors.transparent,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.android: ZoomPageTransitionsBuilder(),
        },
      ),
      dividerColor: hairline,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: textPrimary,
          fontSize: 32,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.8,
        ),
        iconTheme: IconThemeData(color: textPrimary),
      ),
      textTheme: base.textTheme.copyWith(
        displaySmall: const TextStyle(
          color: textPrimary,
          fontSize: 34,
          fontWeight: FontWeight.w700,
          letterSpacing: -1.0,
          height: 1.12,
        ),
        headlineMedium: const TextStyle(
          color: textPrimary,
          fontSize: 26,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.6,
          height: 1.18,
        ),
        headlineSmall: const TextStyle(
          color: textPrimary,
          fontSize: 21,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
          height: 1.2,
        ),
        titleLarge: const TextStyle(
          color: textPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.3,
        ),
        titleMedium: const TextStyle(
          color: textPrimary,
          fontSize: 16,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
        ),
        bodyLarge: const TextStyle(
          color: textPrimary,
          fontSize: 15,
          fontWeight: FontWeight.w400,
          letterSpacing: -0.1,
        ),
        bodyMedium: const TextStyle(
          color: textSecondary,
          fontSize: 14,
          fontWeight: FontWeight.w400,
          letterSpacing: -0.1,
        ),
        bodySmall: const TextStyle(
          color: textTertiary,
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
        labelLarge: const TextStyle(
          color: textPrimary,
          fontSize: 14,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: surfaceElevated,
        contentTextStyle: const TextStyle(color: textPrimary, fontSize: 14),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: glassBorder),
        ),
      ),
      sliderTheme: const SliderThemeData(
        activeTrackColor: Colors.white,
        inactiveTrackColor: Color(0x45FFFFFF),
        thumbColor: Colors.white,
        overlayColor: Color(0x22FFFFFF),
        trackHeight: 3.5,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surfaceElevated,
        hintStyle: const TextStyle(color: textTertiary),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: accent, width: 1.2),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surfaceElevated,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: glassBorder),
        ),
      ),
    );
  }
}
