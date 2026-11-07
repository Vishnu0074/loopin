import 'package:flutter/material.dart';

class AppColors {
  static const background = Color(0xFF0D0D0D);
  static const surface = Color(0xFF151515);
  static const surfaceElevated = Color(0xFF1C1C1C);
  static const accent = Colors.pinkAccent;
  static const text = Colors.white;
  static const muted = Colors.white60;
  static const divider = Colors.white10;
}

class AppFonts {
  static const displayFamily = 'Tangerine';
  static const displayFallback = <String>['cursive', 'serif'];

  static TextStyle display({
    double? fontSize,
    FontWeight? fontWeight,
    Color? color,
    double? height,
    double? letterSpacing,
  }) {
    return TextStyle(
      fontFamily: displayFamily,
      fontFamilyFallback: displayFallback,
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      height: height,
      letterSpacing: letterSpacing,
    );
  }

  // Alias for backward compatibility if referenced
  static TextStyle mono({
    double? fontSize,
    FontWeight? fontWeight,
    Color? color,
    double? height,
    double? letterSpacing,
  }) => display(
    fontSize: fontSize,
    fontWeight: fontWeight,
    color: color,
    height: height,
    letterSpacing: letterSpacing,
  );
}

class AppTheme {
  static ThemeData dark() {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.accent,
      brightness: Brightness.dark,
    );
    final baseTextTheme = Typography.material2021(
      platform: TargetPlatform.android,
    ).white;
    const tangerineStyle = TextStyle(
      fontFamily: AppFonts.displayFamily,
      fontFamilyFallback: AppFonts.displayFallback,
    );

    // Apply Tangerine to ALL text theme roles with scaled-up font sizes.
    // Music metadata widgets (song title / artist) explicitly pass their own
    // TextStyle without fontFamily so they remain on the system font.
    final textTheme = baseTextTheme.copyWith(
      displayLarge: baseTextTheme.displayLarge?.merge(
        tangerineStyle.copyWith(fontSize: 112),
      ),
      displayMedium: baseTextTheme.displayMedium?.merge(
        tangerineStyle.copyWith(fontSize: 90),
      ),
      displaySmall: baseTextTheme.displaySmall?.merge(
        tangerineStyle.copyWith(fontSize: 72),
      ),
      headlineLarge: baseTextTheme.headlineLarge?.merge(
        tangerineStyle.copyWith(fontSize: 64),
      ),
      headlineMedium: baseTextTheme.headlineMedium?.merge(
        tangerineStyle.copyWith(fontSize: 52),
      ),
      headlineSmall: baseTextTheme.headlineSmall?.merge(
        tangerineStyle.copyWith(fontSize: 44),
      ),
      titleLarge: baseTextTheme.titleLarge?.merge(
        tangerineStyle.copyWith(fontSize: 38),
      ),
      titleMedium: baseTextTheme.titleMedium?.merge(
        tangerineStyle.copyWith(fontSize: 30),
      ),
      titleSmall: baseTextTheme.titleSmall?.merge(
        tangerineStyle.copyWith(fontSize: 26),
      ),
      bodyLarge: baseTextTheme.bodyLarge?.merge(
        tangerineStyle.copyWith(fontSize: 24),
      ),
      bodyMedium: baseTextTheme.bodyMedium?.merge(
        tangerineStyle.copyWith(fontSize: 22),
      ),
      bodySmall: baseTextTheme.bodySmall?.merge(
        tangerineStyle.copyWith(fontSize: 18),
      ),
      labelLarge: baseTextTheme.labelLarge?.merge(
        tangerineStyle.copyWith(fontSize: 20),
      ),
      labelMedium: baseTextTheme.labelMedium?.merge(
        tangerineStyle.copyWith(fontSize: 18),
      ),
      labelSmall: baseTextTheme.labelSmall?.merge(
        tangerineStyle.copyWith(fontSize: 16),
      ),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: AppColors.background,
      colorScheme: scheme.copyWith(
        primary: AppColors.accent,
        secondary: AppColors.accent,
        surface: AppColors.surface,
      ),
      textTheme: textTheme,
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.background,
        foregroundColor: AppColors.text,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: AppFonts.displayFamily,
          fontFamilyFallback: AppFonts.displayFallback,
          fontSize: 40,
          fontWeight: FontWeight.w700,
          color: AppColors.text,
        ),
      ),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: AppColors.background,
        indicatorColor: AppColors.surfaceElevated,
        labelTextStyle: WidgetStatePropertyAll(
          TextStyle(
            fontFamily: AppFonts.displayFamily,
            fontFamilyFallback: AppFonts.displayFallback,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surface,
        hintStyle: TextStyle(
          fontFamily: AppFonts.displayFamily,
          fontFamilyFallback: AppFonts.displayFallback,
          color: AppColors.muted,
          fontSize: 20,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(18)),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(18)),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(18)),
          borderSide: BorderSide(color: AppColors.accent),
        ),
      ),
    );
  }
}
