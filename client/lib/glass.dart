import 'dart:ui';
import 'package:flutter/material.dart';
import 'theme.dart';

/// 流体玻璃容器：半透明取色模糊 + 内高光 + 缓慢漂移的光泽。
/// 低端机把 blur 调小即可降级，不影响布局。
class GlassBox extends StatefulWidget {
  final Widget child;
  final double radius;
  final double blur;
  final EdgeInsets padding;
  final Color? tint;
  final VoidCallback? onTap;

  const GlassBox({
    super.key,
    required this.child,
    this.radius = 22,
    this.blur = 18,
    this.padding = const EdgeInsets.all(18),
    this.tint,
    this.onTap,
  });

  @override
  State<GlassBox> createState() => _GlassBoxState();
}

class _GlassBoxState extends State<GlassBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 7),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) {
        final t = _c.value;
        final content = ClipRRect(
          borderRadius: BorderRadius.circular(widget.radius),
          child: BackdropFilter(
            filter: ImageFilter.blur(
                sigmaX: widget.blur, sigmaY: widget.blur),
            child: Container(
              padding: widget.padding,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(widget.radius),
                gradient: LinearGradient(
                  begin: Alignment(-1 + t * 0.6, -1),
                  end: Alignment(1, 1 - t * 0.4),
                  colors: [
                    (widget.tint ?? Colors.white).withValues(alpha: 0.10),
                    SColors.bgSoft.withValues(alpha: 0.55),
                    SColors.gold.withValues(alpha: 0.05 + t * 0.04),
                  ],
                ),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.14),
                  width: 1,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.35),
                    blurRadius: 24,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: widget.child,
            ),
          ),
        );
        if (widget.onTap == null) return content;
        return GestureDetector(onTap: widget.onTap, child: content);
      },
    );
  }
}

/// 带漂浮光斑的页面背景，玻璃材质的取色来源。
class GlassBackground extends StatelessWidget {
  final Widget child;
  const GlassBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [SColors.bg, Color(0xFF141821), SColors.bg],
              ),
            ),
          ),
        ),
        Positioned(
          top: -120,
          left: -80,
          child: _orb(280, SColors.gold.withValues(alpha: 0.16)),
        ),
        Positioned(
          bottom: -140,
          right: -100,
          child: _orb(320, const Color(0xFF5B7FA8).withValues(alpha: 0.14)),
        ),
        SafeArea(child: child),
      ],
    );
  }

  static Widget _orb(double size, Color color) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(colors: [color, Colors.transparent]),
        ),
      );
}
