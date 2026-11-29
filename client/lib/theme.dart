import 'package:flutter/material.dart';

/// 与片头片尾同一套视觉：深灰黑 + 琥珀金 + 米白。
/// 第五批：主色改成可全局切换（保留深灰黑底与玻璃质感），
/// 所有旧页面里的 SColors.gold 会自动跟着变，不需要逐个改。
class SColors {
  // 注意：不能再用 const，否则用户选的颜色无法生效。
  static Color bg = const Color(0xFF0E1013);
  static Color bgSoft = const Color(0xFF171A20);
  static Color gold = const Color(0xFFE8B25C);
  static Color goldDim = const Color(0xFF8A6A34);
  static Color cream = const Color(0xFFF5EFE3);
  static Color muted = const Color(0xFF9AA0A8);
  static Color danger = const Color(0xFFE27A6B);

  /// 出厂主色，供「恢复默认」用
  static const Color defaultGold = Color(0xFFE8B25C);
  static const Color defaultGoldDim = Color(0xFF8A6A34);

  static void applyAccent(Color c) {
    gold = c;
    // 同色系压暗一档做次级色，保证金/蓝/紫/青都仍是同一套视觉语言
    final h = HSLColor.fromColor(c);
    goldDim = h
        .withLightness((h.lightness * 0.66).clamp(0.0, 1.0))
        .withSaturation((h.saturation * 0.72).clamp(0.0, 1.0))
        .toColor();
  }

  static void reset() {
    bg = const Color(0xFF0E1013);
    bgSoft = const Color(0xFF171A20);
    gold = defaultGold;
    goldDim = defaultGoldDim;
    cream = const Color(0xFFF5EFE3);
    muted = const Color(0xFF9AA0A8);
    danger = const Color(0xFFE27A6B);
  }
}

/// 预设主色：都压在深灰黑底上，不破坏第一版的对比度
const List<(String, int)> kAccentPresets = [
  ('流金', 0xFFE8B25C),
  ('月白', 0xFFD6DEE8),
  ('青岚', 0xFF63C7B2),
  ('绯樱', 0xFFE58AA0),
  ('星紫', 0xFFA98BE0),
  ('湖蓝', 0xFF6BA8E8),
  ('松绿', 0xFF8FC98A),
  ('暮橙', 0xFFE29463),
];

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
    appBarTheme: AppBarTheme(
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
        borderSide: BorderSide(color: SColors.gold, width: 1.4),
      ),
      hintStyle: TextStyle(color: SColors.muted),
      contentPadding:
          const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
    ),
  );
}
