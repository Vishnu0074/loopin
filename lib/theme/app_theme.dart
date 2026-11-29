import 'package:flutter/material.dart';
import 'app_palette.dart';
import 'theme_controller.dart';

extension LoopinThemeContext on BuildContext {
  /// Returns the active [AppPalette] and subscribes this context to theme changes.
  AppPalette get palette {
    Theme.of(this);
    return themeController.palette;
  }
}

/// Legacy constants retained for older widgets. Delegates to the active
/// [themeController.palette] so theme changes apply everywhere.
class AppColors {
  static Color get background => themeController.palette.background;
  static Color get surface => themeController.palette.surface;
  static Color get surfaceElevated => themeController.palette.surfaceElevated;
  static Color get accent => themeController.palette.accent;
  static Color get text => themeController.palette.text;
  static Color get muted => themeController.palette.muted;
  static Color get divider => themeController.palette.divider;
}

class AppFonts {
  static const displayFamily = 'Tangerine';
  static const displayFallback = <String>['cursive', 'serif'];

  static TextStyle display({double? fontSize, FontWeight? fontWeight, Color? color, double? height, double? letterSpacing}) =>
      TextStyle(fontFamily: displayFamily, fontFamilyFallback: displayFallback, fontSize: fontSize, fontWeight: fontWeight, color: color, height: height, letterSpacing: letterSpacing);

  static TextStyle mono({double? fontSize, FontWeight? fontWeight, Color? color, double? height, double? letterSpacing}) =>
      display(fontSize: fontSize, fontWeight: fontWeight, color: color, height: height, letterSpacing: letterSpacing);
}

class AppTheme {
  static ThemeData dark() => build(AppPalette.classic);

  static ThemeData build(AppPalette palette) {
    final isDark = palette.brightness == Brightness.dark;
    final scheme = ColorScheme.fromSeed(
      seedColor: palette.accent,
      brightness: palette.brightness,
      surface: palette.surface,
      error: palette.danger,
    ).copyWith(
      primary: palette.accent,
      onPrimary: isDark ? Colors.black : Colors.white,
      secondary: palette.accentSecondary,
      onSecondary: isDark ? Colors.black : Colors.white,
      surface: palette.surface,
      onSurface: palette.text,
      outline: palette.divider,
      error: palette.danger,
    );
    final baseText = isDark
        ? Typography.material2021(platform: TargetPlatform.android).white
        : Typography.material2021(platform: TargetPlatform.android).black;
    const display = TextStyle(fontFamily: AppFonts.displayFamily, fontFamilyFallback: AppFonts.displayFallback);

    return ThemeData(
      useMaterial3: true,
      brightness: palette.brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: palette.background,
      canvasColor: palette.background,
      dividerColor: palette.divider,
      textTheme: baseText.copyWith(
        bodyLarge: baseText.bodyLarge?.copyWith(color: palette.text),
        bodyMedium: baseText.bodyMedium?.copyWith(color: palette.text),
        bodySmall: baseText.bodySmall?.copyWith(color: palette.muted),
        titleMedium: baseText.titleMedium?.copyWith(color: palette.text),
        titleLarge: baseText.titleLarge?.merge(display).copyWith(color: palette.text),
        headlineLarge: baseText.headlineLarge?.merge(display).copyWith(color: palette.text),
        headlineMedium: baseText.headlineMedium?.merge(display).copyWith(color: palette.text),
        headlineSmall: baseText.headlineSmall?.merge(display).copyWith(color: palette.text),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: palette.background,
        foregroundColor: palette.text,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        titleTextStyle: TextStyle(fontFamily: AppFonts.displayFamily, fontFamilyFallback: AppFonts.displayFallback, fontSize: 34, fontWeight: FontWeight.w700, color: palette.text),
      ),
      cardTheme: CardThemeData(color: palette.surface, surfaceTintColor: Colors.transparent, elevation: 0),
      dialogTheme: DialogThemeData(backgroundColor: palette.surface, surfaceTintColor: Colors.transparent, titleTextStyle: TextStyle(color: palette.text, fontSize: 20, fontWeight: FontWeight.w700), contentTextStyle: TextStyle(color: palette.muted)),
      bottomSheetTheme: BottomSheetThemeData(backgroundColor: palette.surface, surfaceTintColor: Colors.transparent, modalBackgroundColor: palette.surface),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: palette.background,
        indicatorColor: palette.surfaceElevated,
        iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(color: states.contains(WidgetState.selected) ? palette.accent : palette.muted)),
        labelTextStyle: WidgetStatePropertyAll(TextStyle(color: palette.text, fontSize: 12, fontWeight: FontWeight.w600)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: palette.surface,
        hintStyle: TextStyle(color: palette.muted),
        labelStyle: TextStyle(color: palette.muted),
        border: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(18)), borderSide: BorderSide.none),
        enabledBorder: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(18)), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(borderRadius: const BorderRadius.all(Radius.circular(18)), borderSide: BorderSide(color: palette.accent)),
      ),
      snackBarTheme: SnackBarThemeData(backgroundColor: palette.surfaceElevated, contentTextStyle: TextStyle(color: palette.text), behavior: SnackBarBehavior.floating),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: palette.accent, linearTrackColor: palette.divider),
      sliderTheme: SliderThemeData(activeTrackColor: palette.accent, thumbColor: palette.accent, inactiveTrackColor: palette.divider),
      switchTheme: SwitchThemeData(thumbColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? palette.accent : palette.muted)),
    );
  }
}
