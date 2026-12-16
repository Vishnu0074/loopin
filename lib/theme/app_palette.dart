import 'package:flutter/material.dart';

enum LoopinThemeId { classic, amoled, light, neutral, mood, custom }

class AppPalette {
  const AppPalette({
    required this.id, required this.name, required this.description,
    required this.brightness, required this.background, required this.surface,
    required this.surfaceElevated, required this.accent, required this.accentSecondary,
    required this.text, required this.muted, required this.divider,
    required this.danger, required this.cardGradientStart, required this.cardGradientEnd,
  });

  final LoopinThemeId id;
  final String name;
  final String description;
  final Brightness brightness;
  final Color background, surface, surfaceElevated, accent, accentSecondary;
  final Color text, muted, divider, danger, cardGradientStart, cardGradientEnd;

  static const classic = AppPalette(
    id: LoopinThemeId.classic, name: 'Loopin', description: 'The original dark look with pink accents',
    brightness: Brightness.dark, background: Color(0xFF0D0D0D), surface: Color(0xFF151515),
    surfaceElevated: Color(0xFF1C1C1C), accent: Color(0xFFFF4081), accentSecondary: Color(0xFFFF80AB),
    text: Colors.white, muted: Color(0xFFBDBDBD), divider: Color(0x26FFFFFF),
    danger: Color(0xFFEF5350), cardGradientStart: Color(0xFF28202A), cardGradientEnd: Color(0xFF121212),
  );
  static const amoled = AppPalette(
    id: LoopinThemeId.amoled, name: 'AMOLED', description: 'True black surfaces for OLED displays',
    brightness: Brightness.dark, background: Colors.black, surface: Color(0xFF080808),
    surfaceElevated: Color(0xFF141414), accent: Color(0xFFFF4081), accentSecondary: Color(0xFFFF80AB),
    text: Colors.white, muted: Color(0xFFB0B0B0), divider: Color(0x26FFFFFF),
    danger: Color(0xFFEF5350), cardGradientStart: Color(0xFF171017), cardGradientEnd: Colors.black,
  );
  static const light = AppPalette(
    id: LoopinThemeId.light, name: 'Light', description: 'A clean, bright listening space',
    brightness: Brightness.light, background: Color(0xFFF7F6F8), surface: Colors.white,
    surfaceElevated: Color(0xFFECEAF0), accent: Color(0xFFC2185B), accentSecondary: Color(0xFF880E4F),
    text: Color(0xFF19151A), muted: Color(0xFF6F6871), divider: Color(0x1F000000),
    danger: Color(0xFFB3261E), cardGradientStart: Color(0xFFF4DCE7), cardGradientEnd: Color(0xFFF7F6F8),
  );
  static const neutral = AppPalette(
    id: LoopinThemeId.neutral, name: 'Neutral', description: 'Muted graphite tones with a soft silver accent',
    brightness: Brightness.dark, background: Color(0xFF171819), surface: Color(0xFF202224),
    surfaceElevated: Color(0xFF2B2E30), accent: Color(0xFFB8C0C8), accentSecondary: Color(0xFFE0E4E8),
    text: Color(0xFFF1F2F3), muted: Color(0xFFADB2B7), divider: Color(0x2EFFFFFF),
    danger: Color(0xFFEF6A6A), cardGradientStart: Color(0xFF34383B), cardGradientEnd: Color(0xFF171819),
  );
  static const mood = AppPalette(
    id: LoopinThemeId.mood, name: 'Lavender', description: 'Deep violet with electric lavender highlights',
    brightness: Brightness.dark, background: Color(0xFF100D19), surface: Color(0xFF1B1628),
    surfaceElevated: Color(0xFF282039), accent: Color(0xFFB69CFF), accentSecondary: Color(0xFF7C5CDB),
    text: Color(0xFFF7F2FF), muted: Color(0xFFB8AEC9), divider: Color(0x30FFFFFF),
    danger: Color(0xFFFF718B), cardGradientStart: Color(0xFF38265C), cardGradientEnd: Color(0xFF100D19),
  );

  static const Color defaultCustomAccent = Color(0xFF00D2B8);

  static const List<Color> customAccentPresets = [
    Color(0xFFFF4081),
    Color(0xFFFF6E40),
    Color(0xFFFFB300),
    Color(0xFF66BB6A),
    Color(0xFF00D2B8),
    Color(0xFF29B6F6),
    Color(0xFF448AFF),
    Color(0xFF7C4DFF),
    Color(0xFFB69CFF),
    Color(0xFFEC407A),
  ];

  static AppPalette customWithAccent(Color accent) => AppPalette(
    id: LoopinThemeId.custom,
    name: 'Custom',
    description: 'Dark theme with your custom accent colour',
    brightness: Brightness.dark,
    background: const Color(0xFF0D0D0D),
    surface: const Color(0xFF151515),
    surfaceElevated: const Color(0xFF1C1C1C),
    accent: accent,
    accentSecondary: Color.lerp(accent, Colors.white, 0.28) ?? accent,
    text: Colors.white,
    muted: const Color(0xFFBDBDBD),
    divider: const Color(0x26FFFFFF),
    danger: const Color(0xFFEF5350),
    cardGradientStart:
        Color.lerp(const Color(0xFF181818), accent, 0.22) ??
        const Color(0xFF1F1F1F),
    cardGradientEnd: const Color(0xFF121212),
  );

  static const custom = AppPalette(
    id: LoopinThemeId.custom,
    name: 'Custom',
    description: 'Dark theme with your custom accent colour',
    brightness: Brightness.dark,
    background: Color(0xFF0D0D0D),
    surface: Color(0xFF151515),
    surfaceElevated: Color(0xFF1C1C1C),
    accent: defaultCustomAccent,
    accentSecondary: Color(0xFF64FFDA),
    text: Colors.white,
    muted: Color(0xFFBDBDBD),
    divider: Color(0x26FFFFFF),
    danger: Color(0xFFEF5350),
    cardGradientStart: Color(0xFF132623),
    cardGradientEnd: Color(0xFF121212),
  );

  static const all = [classic, amoled, light, neutral, mood, custom];

  static AppPalette fromId(String? value) => all.firstWhere(
    (palette) => palette.id.name == value,
    orElse: () => classic,
  );
}
