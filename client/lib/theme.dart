import 'package:flutter/material.dart';

/// 与片头片尾同一套视觉：深灰黑 + 琥珀金 + 米白
class SColors {
  static const bg = Color(0xFF0E1013);
  static const bgSoft = Color(0xFF171A20);
  static const gold = Color(0xFFE8B25C);
  static const goldDim = Color(0xFF8A6A34);
  static const cream = Color(0xFFF5EFE3);
  static const muted = Color(0xFF9AA0A8);
  static const danger = Color(0xFFE27A6B);
}

ThemeData buildTheme() {
  final base = ThemeData.dark(useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: SColors.bg,
    colorScheme: base.colorScheme.copyWith(
      primary: SColors.gold,
      secondary: SColors.goldDim,
      surface: SColors.bgSoft,
    ),
    textTheme: base.textTheme.apply(
      bodyColor: SColors.cream,
      displayColor: SColors.cream,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
      centerTitle: true,
      foregroundColor: SColors.cream,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white.withValues(alpha: 0.05),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: SColors.gold, width: 1.4),
      ),
      hintStyle: const TextStyle(color: SColors.muted),
      contentPadding:
          const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
    ),
  );
}
