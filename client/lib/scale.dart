/// 全局显示尺寸系数。
/// 第一版默认 1.0 偏大，流星默认收到 0.92；用户可在「我 → 外观」里手动调。
/// 字体走 MaterialApp 的 textScaler，图标/按钮内边距走 sc()。
const double kDefaultUiScale = 0.92;
const double kMinUiScale = 0.80;
const double kMaxUiScale = 1.20;

double sc(double base, double scale) => base * scale;

double clampScale(double v) {
  if (v < kMinUiScale) return kMinUiScale;
  if (v > kMaxUiScale) return kMaxUiScale;
  return v;
}
