// 共享头像小组件：有自定义头像直链显示图片，否则显示 emoji 形象
import 'package:flutter/material.dart';
import 'state.dart';

Widget avatarView(AppState s, String? url, double size, double k, {String? fallback}) {
  final u = (url ?? '').trim();
  final box = BoxDecoration(
    color: SColors.gold.withValues(alpha: 0.18),
    borderRadius: BorderRadius.circular(size * 0.3),
  );
  if (u.isNotEmpty) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.3),
      child: Image.network(u, width: size, height: size, fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => _emoji(fallback ?? s.avatarEmoji, size, k)),
    );
  }
  return _emoji(fallback ?? s.avatarEmoji, size, k);
}

Widget _emoji(String e, double size, double k) => Container(
      width: size, height: size, decoration: BoxDecoration(
        color: SColors.gold.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      alignment: Alignment.center,
      child: Text(e, style: TextStyle(fontSize: size * 0.5)),
    );
