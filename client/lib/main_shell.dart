import 'package:flutter/material.dart';
import 'state.dart';
import 'theme.dart';
import 'glass.dart';
import 'scale.dart';
import 'feed_page.dart';
import 'conversation_list_page.dart';
import 'profile_page.dart';
import 'extras.dart';
import 'permissions.dart';

class MainShell extends StatefulWidget {
  final AppState state;
  const MainShell({super.key, required this.state});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;

  @override
  void initState() {
    super.initState();
    // 进 App 后统一弹系统授权框：麦克风 / 定位 / 通知 / 相册
    WidgetsBinding.instance.addPostFrameCallback((_) {
      AppPermissions.requestAll();
    });
  }

  // 第一版把「今日一问」占了主导航，聊天和我反而要靠边。
  // 流星改为：聊天 / 动态 / 我；今日一问收进动态页顶部运营位，不隐藏。
  final _items = const [
    (Icons.chat_bubble_outline, Icons.chat_bubble, '聊天'),
    (Icons.auto_awesome_outlined, Icons.auto_awesome, '动态'),
    (Icons.explore_outlined, Icons.explore, '发现'),
    (Icons.person_outline, Icons.person, '我'),
  ];

  @override
  Widget build(BuildContext context) {
    final k = widget.state.uiScale;
    final pages = [
      ConversationListPage(state: widget.state),
      FeedPage(state: widget.state),
      DiscoverPage(state: widget.state),
      ProfilePage(state: widget.state),
    ];
    return Scaffold(
      body: GlassBackground(
        child: StreamBuilder<Map<String, dynamic>>(
          stream: widget.state.socket.stream,
          initialData: const {'t': 'idle'},
          builder: (context, snap) {
            final offline = !widget.state.socket.online &&
                snap.data?['t'] != 'idle' &&
                snap.data?['t'] != 'online';
            return Column(
              children: [
                if (offline)
                  Container(
                    width: double.infinity,
                    padding: EdgeInsets.symmetric(
                        vertical: sc(6, k), horizontal: 16),
                    color: SColors.goldDim.withValues(alpha: 0.35),
                    child: Text(
                      '正在重新连接…（会自动恢复，不用重进）',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: sc(11, k), color: SColors.cream),
                    ),
                  ),
                Expanded(child: IndexedStack(index: _index, children: pages)),
              ],
            );
          },
        ),
      ),
      bottomNavigationBar: Padding(
        padding: EdgeInsets.fromLTRB(sc(16, k), 0, sc(16, k), sc(14, k)),
        child: GlassBox(
          radius: sc(26, k),
          blur: 24,
          padding: EdgeInsets.symmetric(
              horizontal: sc(8, k), vertical: sc(6, k)),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: List.generate(_items.length, (i) {
              final it = _items[i];
              final active = i == _index;
              return GestureDetector(
                onTap: () => setState(() => _index = i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  padding: EdgeInsets.symmetric(
                      horizontal: sc(15, k), vertical: sc(7, k)),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(sc(18, k)),
                    color: active
                        ? SColors.gold.withValues(alpha: 0.16)
                        : Colors.transparent,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        active ? it.$2 : it.$1,
                        size: sc(19, k),
                        color: active ? SColors.gold : SColors.muted,
                      ),
                      SizedBox(height: sc(3, k)),
                      Text(
                        it.$3,
                        style: TextStyle(
                          fontSize: sc(10.5, k),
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
