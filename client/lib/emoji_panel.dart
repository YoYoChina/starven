import 'package:flutter/material.dart';
import 'theme.dart';
import 'scale.dart';

/// 纯内置 emoji，不引第三方字体/包，离线可用。
const List<String> kEmojis = [
  '😀', '😄', '😊', '🥹', '😍', '🤔', '😴', '🥳',
  '😭', '😮‍💨', '🫠', '😎', '🤝', '🙌', '👏', '👍',
  '❤️', '✨', '🌠', '☄️', '🌙', '🪐', '🌈', '🔥',
  '🍃', '☕', '🎧', '🎬', '📷', '🎮', '🏃', '🍜',
  '🫶', '💬', '💡', '🎯', '🧩', '🛋️', '🌧️', '🫧',
];

class EmojiPanel extends StatelessWidget {
  final ValueChanged<String> onPick;
  final double scale;
  const EmojiPanel({super.key, required this.onPick, required this.scale});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: sc(190, scale),
      padding: EdgeInsets.symmetric(horizontal: sc(10, scale), vertical: sc(8, scale)),
      decoration: BoxDecoration(
        color: SColors.bgSoft.withValues(alpha: 0.92),
        border: Border(
          top: BorderSide(color: Colors.white.withValues(alpha: 0.10)),
        ),
      ),
      child: GridView.builder(
        itemCount: kEmojis.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 8,
          mainAxisSpacing: 4,
          crossAxisSpacing: 4,
        ),
        itemBuilder: (_, i) => GestureDetector(
          onTap: () => onPick(kEmojis[i]),
          child: Center(
            child: Text(kEmojis[i],
                style: TextStyle(fontSize: sc(22, scale))),
          ),
        ),
      ),
    );
  }
}
