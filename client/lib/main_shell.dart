import 'package:flutter/material.dart';
import 'state.dart';
import 'theme.dart';
import 'glass.dart';
import 'pulse_page.dart';
import 'chat_page.dart';
import 'profile_page.dart';

class MainShell extends StatefulWidget {
  final AppState state;
  const MainShell({super.key, required this.state});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;

  final _items = const [
    (Icons.wb_sunny_outlined, Icons.wb_sunny, '今日一问'),
    (Icons.chat_bubble_outline, Icons.chat_bubble, '聊天'),
    (Icons.person_outline, Icons.person, '我'),
  ];

  @override
  Widget build(BuildContext context) {
    final pages = [
      PulsePage(state: widget.state),
      ChatPage(state: widget.state),
      ProfilePage(state: widget.state),
    ];
    return Scaffold(
      body: GlassBackground(
        child: IndexedStack(index: _index, children: pages),
      ),
      bottomNavigationBar: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: GlassBox(
          radius: 26,
          blur: 24,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: List.generate(_items.length, (i) {
              final it = _items[i];
              final active = i == _index;
              return GestureDetector(
                onTap: () => setState(() => _index = i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    color: active
                        ? SColors.gold.withValues(alpha: 0.16)
                        : Colors.transparent,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        active ? it.$2 : it.$1,
                        size: 21,
                        color: active ? SColors.gold : SColors.muted,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        it.$3,
                        style: TextStyle(
                          fontSize: 11,
                          color: active ? SColors.gold : SColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}
