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

class AppTheme {
  static ThemeData dark() {
    final scheme = ColorScheme.fromSeed(seedColor: AppColors.accent, brightness: Brightness.dark);
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: AppColors.background,
      colorScheme: scheme.copyWith(primary: AppColors.accent, secondary: AppColors.accent, surface: AppColors.surface),
      appBarTheme: const AppBarTheme(\n        backgroundColor: AppColors.background,\n        foregroundColor: AppColors.text,\n        elevation: 0,\n        scrolledUnderElevation: 0,\n        surfaceTintColor: Colors.transparent,\n        shadowColor: Colors.transparent,\n        centerTitle: false,\n      ),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: AppColors.background,
        indicatorColor: AppColors.surfaceElevated,
        labelTextStyle: WidgetStatePropertyAll(TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surface,
        hintStyle: TextStyle(color: AppColors.muted),
        border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(18)), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(18)), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(18)), borderSide: BorderSide(color: AppColors.accent)),
      ),
    );
  }
}
