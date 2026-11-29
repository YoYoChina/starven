import 'package:flutter/material.dart';
import 'theme.dart';
import 'scale.dart';

/// 品牌文案统一出口。内部工程代号 starven / 包名 cn.starven 保持不变，
/// 这样老用户是「覆盖升级」而不是装成一个新 App。
const String kBrandName = '流星';
const String kBrandCircle = '流星圈';
const String kBrandTagline = '让同频的人，先遇见';
const String kBrandSlogan = '我们不止是工作，更是同频伙伴的聚集地';

/// 带笔锋的标题字。
/// 字体走楷体/宋体回退链（不引入外部字体资源、离线也能用），
/// 下方自绘一道流星轨迹线，和第一版深灰黑 + 琥珀金玻璃质感对齐。
const List<String> kBrushFontFallback = [
  'STKaiti',
  'Kaiti SC',
  'KaiTi',
  'Noto Serif CJK SC',
  'Songti SC',
  'serif',
];

TextStyle brushStyle({
  required double fontSize,
  Color? color,
  double letterSpacing = 8,
}) {
  final c = color ?? SColors.gold;
  return TextStyle(
    fontFamily: 'STKaiti',
    fontFamilyFallback: kBrushFontFallback,
    fontSize: fontSize,
    fontWeight: FontWeight.w700,
    letterSpacing: letterSpacing,
    color: color ?? SColors.gold,
    height: 1.15,
    shadows: [
      Shadow(
        color: c.withValues(alpha: 0.35),
        blurRadius: 14,
        offset: const Offset(0, 2),
      ),
    ],
  );
}

/// 品牌主标题：字 + 一道流星线。scale 用于「我 → 显示大小」。
class BrushTitle extends StatelessWidget {
  final String text;
  final double fontSize;
  final double scale;
  final bool showTrail;
  final TextAlign align;

  const BrushTitle({
    super.key,
    this.text = kBrandName,
    this.fontSize = 34,
    this.scale = kDefaultUiScale,
    this.showTrail = true,
    this.align = TextAlign.center,
  });

  @override
  Widget build(BuildContext context) {
    final size = sc(fontSize, scale);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: align == TextAlign.center
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        Text(
          text,
          textAlign: align,
          style: brushStyle(
            fontSize: size,
            letterSpacing: sc(9, scale),
          ),
        ),
        if (showTrail) ...[
          SizedBox(height: sc(6, scale)),
          SizedBox(
            width: size * 3.1,
            height: sc(12, scale),
            child: CustomPaint(
              painter: _TrailPainter(color: SColors.gold, scale: scale),
            ),
          ),
        ],
      ],
    );
  }
}

class _TrailPainter extends CustomPainter {
  final Color color;
  final double scale;
  const _TrailPainter({required this.color, required this.scale});

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = color.withValues(alpha: 0.75)
      ..strokeWidth = sc(1.4, scale)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final path = Path()
      ..moveTo(size.width * 0.04, size.height * 0.78)
      ..quadraticBezierTo(
        size.width * 0.48,
        size.height * 0.02,
        size.width * 0.97,
        size.height * 0.30,
      );
    canvas.drawPath(path, line);

    final glow = Paint()
      ..color = color
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
    canvas.drawCircle(
      Offset(size.width * 0.97, size.height * 0.30),
      sc(2.6, scale),
      glow,
    );
    canvas.drawCircle(
      Offset(size.width * 0.97, size.height * 0.30),
      sc(1.5, scale),
      Paint()..color = color,
    );
    // 尾迹上两颗细小光点，做出「线条 + 笔锋收尾」的感觉
    canvas.drawCircle(
      Offset(size.width * 0.04, size.height * 0.78),
      sc(1.0, scale),
      Paint()..color = color.withValues(alpha: 0.55),
    );
  }

  @override
  bool shouldRepaint(_TrailPainter old) =>
      old.color != color || old.scale != scale;
}
