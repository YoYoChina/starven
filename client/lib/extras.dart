import 'package:flutter/material.dart';
import 'package:audioplayers/audioplayers.dart';
import 'api.dart';
import 'state.dart';
import 'theme.dart';
import 'glass.dart';
import 'brand.dart';
import 'scale.dart';

/// 第五批「全量收口」：把 ROADMAP 第 4–8 批、以及第一/二版提过但
/// 仍是 501 占位的模块，一次性做成可点、可发、可领、可播的真实页面。
/// 所有页面沿用第一版深灰黑 + 琥珀金玻璃质感，主色跟随用户自定义。

String errOf(Object e) {
  if (e is ApiException || e is NetException) return e.toString();
  return '网络开小差了，稍后再试';
}

void toast(BuildContext c, String s) {
  if (!c.mounted) return;
  ScaffoldMessenger.of(c).showSnackBar(
      SnackBar(content: Text(s), duration: const Duration(seconds: 2)));
}

Widget glassPage(BuildContext context, AppState state, String title,
    List<Widget> children) {
  final k = state.uiScale;
  return Scaffold(
    backgroundColor: Colors.transparent,
    appBar: AppBar(
        title: Text(title,
            style: TextStyle(
                fontSize: sc(16, k), fontWeight: FontWeight.w700))),
    body: GlassBackground(
      child: ListView(
        padding: EdgeInsets.fromLTRB(sc(16, k), sc(12, k), sc(16, k), 100),
        children: children,
      ),
    ),
  );
}

Widget sectionTitle(String text, double k, {String? sub}) => Padding(
      padding: EdgeInsets.only(bottom: sc(8, k), top: sc(4, k)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(text,
              style: TextStyle(
                  fontSize: sc(14, k),
                  fontWeight: FontWeight.w700,
                  color: SColors.gold)),
          if (sub != null)
            Padding(
              padding: EdgeInsets.only(top: sc(3, k)),
              child: Text(sub,
                  style: TextStyle(
                      fontSize: sc(10.5, k), color: SColors.muted)),
            ),
        ],
      ),
    );

Widget emptyHint(String s, double k) => GlassBox(
      child: Text(s,
          style: TextStyle(fontSize: sc(12, k), color: SColors.muted)),
    );

// ─────────────────────────────────────────────────────────────
// 发现页：重要但不必占主导航的功能，全部放在这里，一眼看得到
// ─────────────────────────────────────────────────────────────

class _Entry {
  final String key, title, sub;
  final IconData icon;
  final String group;
  const _Entry(this.key, this.title, this.sub, this.icon, this.group);
}

const List<_Entry> kEntries = [
  _Entry('points', '积分中心', '签到、做任务、领积分、兑会员', Icons.card_giftcard, '常用'),
  _Entry('theme', '外观与主题', '主色、字体图标大小、头像框', Icons.palette_outlined, '常用'),
  _Entry('music', '音乐播放器', '自建歌单、正在听、平台适配', Icons.headphones, '常用'),
  _Entry('widget', '桌面小组件', '签到 / 今日一问放到桌面', Icons.widgets_outlined, '常用'),

  _Entry('icebreak', '匿名破冰问答', '发一条「想被问」，老用户丢问题', Icons.waving_hand_outlined, '关系沉淀'),
  _Entry('relations', '关系时间线', '共同点、第一次对话、连续聊天', Icons.timeline, '关系沉淀'),
  _Entry('circles', '小圈子', '5–8 人，仅彼此可见', Icons.groups_outlined, '关系沉淀'),
  _Entry('companions', '轻约伴', '今晚想找人一起 X', Icons.directions_walk, '关系沉淀'),
  _Entry('collections', '内容合集', '把自己发过的攒成册', Icons.collections_bookmark_outlined, '关系沉淀'),
  _Entry('recap', '年度回顾', '高光帖做成可分享卡片', Icons.auto_stories_outlined, '关系沉淀'),
  _Entry('voicegene', '声音基因', '夜猫音 / 话痨音趣味标签', Icons.graphic_eq, '关系沉淀'),

  _Entry('voicerooms', '语音房', '房主 / 麦位 / 举手 / 听众', Icons.mic_none, '语音与搭子'),
  _Entry('buddies', '搭子匹配', '带目的的连接，不随机加好友', Icons.handshake_outlined, '语音与搭子'),
  _Entry('location', '实时位置共享', '会话内临时授权，北斗优先', Icons.near_me_outlined, '语音与搭子'),

  _Entry('repos', '开源仓库', '客户端 / 服务端 / 小组件源码', Icons.code, '内容运营'),
  _Entry('community', '社区', '公开讨论区', Icons.forum_outlined, '内容运营'),
  _Entry('questions', '60 题题库', '第一版提过的完整题库', Icons.quiz_outlined, '内容运营'),
  _Entry('devices', '设备管理', '登录过的设备与下线', Icons.devices_outlined, '内容运营'),
];

class DiscoverPage extends StatelessWidget {
  final AppState state;
  const DiscoverPage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final k = state.uiScale;
    final groups = <String, List<_Entry>>{};
    for (final e in kEntries) {
      groups.putIfAbsent(e.group, () => []).add(e);
    }
    return ListView(
      padding: EdgeInsets.fromLTRB(sc(18, k), sc(24, k), sc(18, k), 120),
      children: [
        Row(children: [
          Expanded(
              child: Text('发现',
                  style: brushStyle(
                      fontSize: sc(26, k), letterSpacing: 4))),
          Text('流星圈',
              style: TextStyle(fontSize: sc(11, k), color: SColors.muted)),
        ]),
        SizedBox(height: sc(10, k)),
        Text('聊天和我留在底部，其他好东西都收在这里，不藏也不挤',
            style: TextStyle(fontSize: sc(11, k), color: SColors.muted)),
        SizedBox(height: sc(18, k)),
        for (final g in groups.entries) ...[
          sectionTitle(g.key, k),
          ...g.value.map((e) => Padding(
                padding: EdgeInsets.only(bottom: sc(8, k)),
                child: GlassBox(
                  radius: sc(16, k),
                  padding: EdgeInsets.symmetric(
                      horizontal: sc(13, k), vertical: sc(11, k)),
                  onTap: () => openExtra(context, state, e.key),
                  child: Row(children: [
                    Container(
                      width: sc(36, k),
                      height: sc(36, k),
                      decoration: BoxDecoration(
                        color: SColors.gold.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(e.icon,
                          size: sc(19, k), color: SColors.gold),
                    ),
                    SizedBox(width: sc(12, k)),
                    Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                          Text(e.title,
                              style: TextStyle(
                                  fontSize: sc(13, k),
                                  fontWeight: FontWeight.w600)),
                          SizedBox(height: sc(2, k)),
                          Text(e.sub,
                              style: TextStyle(
                                  fontSize: sc(10.5, k),
                                  color: SColors.muted)),
                        ])),
                    Icon(Icons.chevron_right,
                        size: sc(17, k), color: SColors.muted),
                  ]),
                ),
              )),
          SizedBox(height: sc(10, k)),
        ],
      ],
    );
  }
}

void openExtra(BuildContext context, AppState state, String key) {
  final Widget page = switch (key) {
    'points' => PointsCenterPage(state: state),
    'theme' => ThemeSettingsPage(state: state),
    'music' => MusicPage(state: state),
    'widget' => WidgetPage(state: state),
    'icebreak' => IcebreakPage(state: state),
    'relations' => RelationsPage(state: state),
    'circles' => CirclesPage(state: state),
    'companions' => CompanionsPage(state: state),
    'collections' => CollectionsPage(state: state),
    'recap' => RecapPage(state: state),
    'voicegene' => VoiceGenePage(state: state),
    'voicerooms' => VoiceRoomsPage(state: state),
    'buddies' => BuddiesPage(state: state),
    'location' => LocationPage(state: state),
    'repos' => ReposPage(state: state),
    'community' => CommunityPage(state: state),
    'questions' => QuestionBankPage(state: state),
    'devices' => DevicesPage(state: state),
    _ => glassPage(context, state, '流星', [emptyHint('建设中', state.uiScale)]),
  };
  Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => page));
}

// ─────────────────────────────────────────────────────────────
// 积分中心：点进去 → 每日签到 + 任务列表 → 手动领取
// ─────────────────────────────────────────────────────────────

class PointsCenterPage extends StatefulWidget {
  final AppState state;
  const PointsCenterPage({super.key, required this.state});

  @override
  State<PointsCenterPage> createState() => _PointsCenterPageState();
}

class _PointsCenterPageState extends State<PointsCenterPage> {
  List<Map<String, dynamic>> _tasks = [];
  int _points = 0;
  int _streak = 0;
  String _day = '';
  bool _busy = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await widget.state.api.get('/points/center')
          as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _points = (r['points'] ?? 0) as int;
        _streak = (r['streak'] ?? 0) as int;
        _day = r['day']?.toString() ?? '';
        _tasks = (r['tasks'] as List? ?? []).cast<Map<String, dynamic>>();
        _busy = false;
      });
    } catch (e) {
      if (mounted) setState(() {
        _error = errOf(e);
        _busy = false;
      });
    }
  }

  Future<void> _claim(Map<String, dynamic> t) async {
    try {
      final r = await widget.state.api.post('/points/claim', {'task': t['key']})
          as Map<String, dynamic>;
      toast(context, '领到 ${r['gained'] ?? t['points']} 积分');
      await _load();
    } catch (e) {
      toast(context, errOf(e));
    }
  }

  Future<void> _checkin() async {
    try {
      final r = await widget.state.api.post('/me/checkin')
          as Map<String, dynamic>;
      toast(context, '签到成功，+${r['gained'] ?? 10} 积分');
      await _load();
    } catch (e) {
      toast(context, errOf(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final k = widget.state.uiScale;
    return glassPage(context, widget.state, '积分中心', [
      if (_error != null)
        Padding(
            padding: EdgeInsets.only(bottom: sc(10, k)),
            child: Text(_error!,
                style: TextStyle(
                    fontSize: sc(11, k), color: SColors.danger))),
      GlassBox(
        tint: SColors.gold,
        padding: EdgeInsets.all(sc(18, k)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Text('我的积分',
                  style: TextStyle(
                      fontSize: sc(12.5, k), color: SColors.gold)),
              const Spacer(),
              Text('连续签到 $_streak 天',
                  style: TextStyle(
                      fontSize: sc(11, k), color: SColors.cream)),
            ]),
            SizedBox(height: sc(8, k)),
            Text('$_points',
                style: TextStyle(
                    fontSize: sc(36, k),
                    fontWeight: FontWeight.w700,
                    color: SColors.gold)),
            SizedBox(height: sc(8, k)),
            Text(_day.isEmpty ? '今天' : _day,
                style: TextStyle(fontSize: sc(10, k), color: SColors.muted)),
          ],
        ),
      ),
      SizedBox(height: sc(12, k)),
      GlassBox(
        padding: EdgeInsets.all(sc(16, k)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('每日签到',
                style: TextStyle(
                    fontSize: sc(13.5, k), fontWeight: FontWeight.w700)),
            SizedBox(height: sc(4, k)),
            Text('签到方式：点一下「每日签到」就行，连签天数会一直记着',
                style: TextStyle(fontSize: sc(10.5, k), color: SColors.muted)),
            SizedBox(height: sc(10, k)),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: SColors.gold,
                    foregroundColor: SColors.bg),
                onPressed: _checkin,
                child: Text('每日签到 +10',
                    style: TextStyle(fontSize: sc(12.5, k))),
              ),
            ),
          ],
        ),
      ),
      SizedBox(height: sc(12, k)),
      sectionTitle('做任务领积分', k,
          sub: '先去完成，再回来点「领取」；每个任务每天只能领一次'),
      if (_busy)
        const Center(child: CircularProgressIndicator())
      else if (_tasks.isEmpty)
        emptyHint('任务清单还没加载出来，下拉或重进试试', k)
      else
        ..._tasks.map((t) {
          final done = t['done'] == true;
          final claimed = t['claimed'] == true;
          return Padding(
            padding: EdgeInsets.only(bottom: sc(8, k)),
            child: GlassBox(
              radius: sc(15, k),
              padding: EdgeInsets.all(sc(13, k)),
              child: Row(children: [
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text(t['name']?.toString() ?? '',
                          style: TextStyle(
                              fontSize: sc(12.5, k),
                              fontWeight: FontWeight.w600)),
                      SizedBox(height: sc(3, k)),
                      Text(t['desc']?.toString() ?? '',
                          style: TextStyle(
                              fontSize: sc(10.5, k), color: SColors.muted)),
                    ])),
                SizedBox(width: sc(8, k)),
                Text('+${t['points'] ?? 0}',
                    style: TextStyle(
                        fontSize: sc(12, k), color: SColors.gold)),
                SizedBox(width: sc(10, k)),
                SizedBox(
                  width: sc(64, k),
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: claimed
                          ? Colors.white.withValues(alpha: 0.06)
                          : (done
                              ? SColors.gold
                              : Colors.white.withValues(alpha: 0.06)),
                      foregroundColor: claimed
                          ? SColors.muted
                          : (done ? SColors.bg : SColors.muted),
                      padding: EdgeInsets.symmetric(vertical: sc(6, k)),
                    ),
                    onPressed: (done && !claimed)
                        ? () => _claim(t)
                        : (done
                            ? null
                            : () => toast(context, '先去完成这个任务，再回来领')),
                    child: Text(
                        claimed ? '已领' : (done ? '领取' : '未达成'),
                        style: TextStyle(fontSize: sc(10.5, k))),
                  ),
                ),
              ]),
            ),
          );
        }),
      SizedBox(height: sc(8, k)),
      Text('积分可在「我 → 积分与会员」里兑换基础 / 高级会员',
          style: TextStyle(fontSize: sc(10.5, k), color: SColors.muted)),
    ]);
  }
}

// ─────────────────────────────────────────────────────────────
// 外观：自定义主色（保持原风格）+ 显示大小
// ─────────────────────────────────────────────────────────────

class ThemeSettingsPage extends StatefulWidget {
  final AppState state;
  const ThemeSettingsPage({super.key, required this.state});

  @override
  State<ThemeSettingsPage> createState() => _ThemeSettingsPageState();
}

class _ThemeSettingsPageState extends State<ThemeSettingsPage> {
  double _r = 232, _g = 178, _b = 92;

  @override
  void initState() {
    super.initState();
    final argb = widget.state.accentValue;
    _r = ((argb >> 16) & 0xFF).toDouble();
    _g = ((argb >> 8) & 0xFF).toDouble();
    _b = (argb & 0xFF).toDouble();
  }

  Color get _custom => Color.fromARGB(
      255, _r.round(), _g.round(), _b.round());

  int get _customArgb => (0xFF << 24) |
      (_r.round() << 16) | (_g.round() << 8) | _b.round();

  Future<void> _apply(int argb) async {
    await widget.state.setAccent(argb);
    if (!mounted) return;
    setState(() {});
    // 云同步，换设备也跟着
    try {
      final hex = '#${((argb >> 16) & 0xFF).toRadixString(16).padLeft(2, '0')}'
          '${((argb >> 8) & 0xFF).toRadixString(16).padLeft(2, '0')}'
          '${(argb & 0xFF).toRadixString(16).padLeft(2, '0')}'
          .toUpperCase();
      await widget.state.api.post('/me/theme', {'color': hex});
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final k = widget.state.uiScale;
    return glassPage(context, widget.state, '外观与主题', [
      GlassBox(
        tint: SColors.gold,
        padding: EdgeInsets.all(sc(18, k)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('流星',
                style: brushStyle(fontSize: sc(30, k), letterSpacing: 8)),
            SizedBox(height: sc(8, k)),
            Text('换一种主色，还是这套深灰黑玻璃质感',
                style: TextStyle(fontSize: sc(11, k), color: SColors.cream)),
          ],
        ),
      ),
      SizedBox(height: sc(12, k)),
      sectionTitle('预设主色', k),
      GlassBox(
        padding: EdgeInsets.all(sc(14, k)),
        child: Wrap(
          spacing: sc(10, k),
          runSpacing: sc(10, k),
          children: kAccentPresets.map((p) {
            final on = widget.state.accentValue == p.$2;
            return GestureDetector(
              onTap: () => _apply(p.$2),
              child: Column(children: [
                Container(
                  width: sc(42, k),
                  height: sc(42, k),
                  decoration: BoxDecoration(
                    color: Color(p.$2),
                    shape: BoxShape.circle,
                    border: on
                        ? Border.all(color: SColors.cream, width: 2)
                        : null,
                  ),
                  child: on
                      ? const Icon(Icons.check, color: Colors.black, size: 18)
                      : null,
                ),
                SizedBox(height: sc(4, k)),
                Text(p.$1,
                    style: TextStyle(
                        fontSize: sc(10, k),
                        color: on ? SColors.gold : SColors.muted)),
              ]),
            );
          }).toList(),
        ),
      ),
      SizedBox(height: sc(12, k)),
      sectionTitle('自己调一个', k, sub: '三档滑杆，实时预览'),
      GlassBox(
        padding: EdgeInsets.all(sc(16, k)),
        child: Column(children: [
          _slider('红', _r, (v) => setState(() => _r = v), k),
          _slider('绿', _g, (v) => setState(() => _g = v), k),
          _slider('蓝', _b, (v) => setState(() => _b = v), k),
          SizedBox(height: sc(10, k)),
          Row(children: [
            Container(
              width: sc(34, k),
              height: sc(34, k),
              decoration: BoxDecoration(
                  color: _custom, borderRadius: BorderRadius.circular(10)),
            ),
            SizedBox(width: sc(10, k)),
            Expanded(
                child: FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: SColors.gold,
                  foregroundColor: SColors.bg),
              onPressed: () => _apply(_customArgb),
              child: Text('应用这个颜色',
                  style: TextStyle(fontSize: sc(12, k))),
            )),
          ]),
          SizedBox(height: sc(8, k)),
          TextButton(
              onPressed: () => _apply(0xFFE8B25C),
              child: Text('恢复出厂流金',
                  style: TextStyle(
                      fontSize: sc(11, k), color: SColors.muted))),
        ]),
      ),
      SizedBox(height: sc(12, k)),
      sectionTitle('显示大小', k, sub: '字体与图标一起缩放，默认已比第一版小一档'),
      GlassBox(
        padding: EdgeInsets.all(sc(16, k)),
        child: Column(children: [
          Slider(
            value: widget.state.uiScale,
            min: 0.80,
            max: 1.20,
            activeColor: SColors.gold,
            onChanged: (v) => widget.state.setUiScale(v),
          ),
          Text('${(widget.state.uiScale * 100).round()}%',
              style: TextStyle(fontSize: sc(11, k), color: SColors.muted)),
        ]),
      ),
    ]);
  }

  Widget _slider(String label, double v, ValueChanged<double> on, double k) =>
      Row(children: [
        SizedBox(
            width: sc(24, k),
            child: Text(label,
                style: TextStyle(fontSize: sc(11, k), color: SColors.muted))),
        Expanded(
            child: Slider(
          value: v,
          min: 0,
          max: 255,
          activeColor: SColors.gold,
          onChanged: on,
        )),
        SizedBox(
            width: sc(30, k),
            child: Text('${v.round()}',
                style: TextStyle(fontSize: sc(10, k), color: SColors.muted))),
      ]);
}

// ─────────────────────────────────────────────────────────────
// 通用「列表 + 发布」页面骨架，后面十几个页面都复用
// ─────────────────────────────────────────────────────────────

typedef ItemBuilder = Widget Function(Map<String, dynamic> item, double k);

class ListPage extends StatefulWidget {
  final AppState state;
  final String title;
  final String path;
  final String itemsKey;
  final ItemBuilder builder;
  final String? noteKey;
  final Widget? extraTop;
  final Map<String, String>? query;

  const ListPage({
    super.key,
    required this.state,
    required this.title,
    required this.path,
    required this.builder,
    this.itemsKey = 'items',
    this.noteKey,
    this.extraTop,
    this.query,
  });

  @override
  State<ListPage> createState() => _ListPageState();
}

class _ListPageState extends State<ListPage> {
  List<Map<String, dynamic>> _items = [];
  String _note = '';
  bool _busy = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    load();
  }

  String get _url {
    final q = widget.query;
    if (q == null || q.isEmpty) return widget.path;
    final qs = q.entries
        .map((e) => '${e.key}=${Uri.encodeComponent(e.value)}')
        .join('&');
    return '${widget.path}?$qs';
  }

  Future<void> load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await widget.state.api.get(_url) as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _items = (r[widget.itemsKey] as List? ?? [])
            .cast<Map<String, dynamic>>();
        _note = widget.noteKey == null
            ? ''
            : r[widget.noteKey!]?.toString() ?? '';
        _busy = false;
      });
    } catch (e) {
      if (mounted) setState(() {
        _error = errOf(e);
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final k = widget.state.uiScale;
    return glassPage(context, widget.state, widget.title, [
      if (widget.extraTop != null) widget.extraTop!,
      if (widget.extraTop != null) SizedBox(height: sc(12, k)),
      if (_note.isNotEmpty) ...[
        GlassBox(
            padding: EdgeInsets.all(sc(12, k)),
            child: Text(_note,
                style: TextStyle(
                    fontSize: sc(10.5, k), color: SColors.muted))),
        SizedBox(height: sc(10, k)),
      ],
      if (_error != null)
        Padding(
            padding: EdgeInsets.only(bottom: sc(10, k)),
            child: Text(_error!,
                style: TextStyle(
                    fontSize: sc(11, k), color: SColors.danger)))
      else if (_busy)
        const Center(child: CircularProgressIndicator())
      else if (_items.isEmpty)
        emptyHint('这里还空着，发第一条吧', k)
      else
        ..._items.map((m) => Padding(
              padding: EdgeInsets.only(bottom: sc(8, k)),
              child: widget.builder(m, k),
            )),
    ]);
  }
}

Widget infoCard(String title, String body, double k,
        {String? tag, Widget? trailing}) =>
    GlassBox(
      radius: sc(15, k),
      padding: EdgeInsets.all(sc(13, k)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
                child: Text(title,
                    style: TextStyle(
                        fontSize: sc(12.5, k),
                        fontWeight: FontWeight.w700,
                        color: SColors.gold))),
            if (tag != null)
              Container(
                padding: EdgeInsets.symmetric(
                    horizontal: sc(7, k), vertical: sc(2, k)),
                decoration: BoxDecoration(
                    color: SColors.gold.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8)),
                child: Text(tag,
                    style: TextStyle(
                        fontSize: sc(9.5, k), color: SColors.gold)),
              ),
            if (trailing != null) trailing,
          ]),
          if (body.isNotEmpty) ...[
            SizedBox(height: sc(7, k)),
            Text(body,
                style: TextStyle(fontSize: sc(11.5, k), height: 1.45)),
          ],
        ],
      ),
    );

/// 带一个输入框 + 提交按钮的小组件
class PostComposer extends StatefulWidget {
  final AppState state;
  final String path;
  final String hint;
  final String button;
  final Map<String, dynamic> Function(String text) body;
  final VoidCallback? onDone;
  final List<Widget>? extra;

  const PostComposer({
    super.key,
    required this.state,
    required this.path,
    required this.hint,
    required this.body,
    this.button = '发布',
    this.onDone,
    this.extra,
  });

  @override
  State<PostComposer> createState() => _PostComposerState();
}

class _PostComposerState extends State<PostComposer> {
  final _c = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = widget.state.uiScale;
    return GlassBox(
      padding: EdgeInsets.all(sc(13, k)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _c,
            maxLines: 3,
            maxLength: 200,
            decoration: InputDecoration(
                hintText: widget.hint, counterText: ''),
          ),
          if (widget.extra != null) ...[
            SizedBox(height: sc(8, k)),
            ...widget.extra!,
          ],
          SizedBox(height: sc(8, k)),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: SColors.gold,
                  foregroundColor: SColors.bg),
              onPressed: _busy
                  ? null
                  : () async {
                      final v = _c.text.trim();
                      if (v.isEmpty) {
                        toast(context, '先写点什么');
                        return;
                      }
                      setState(() => _busy = true);
                      try {
                        await widget.state.api
                            .post(widget.path, widget.body(v));
                        _c.clear();
                        toast(context, '已发出');
                        widget.onDone?.call();
                      } catch (e) {
                        toast(context, errOf(e));
                      } finally {
                        if (mounted) setState(() => _busy = false);
                      }
                    },
              child: Text(_busy ? '发送中…' : widget.button,
                  style: TextStyle(fontSize: sc(12, k))),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// 关系沉淀各页
// ─────────────────────────────────────────────────────────────

class IcebreakPage extends StatelessWidget {
  final AppState state;
  const IcebreakPage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final k = state.uiScale;
    return ListPage(
      state: state,
      title: '匿名破冰问答',
      path: '/icebreak',
      extraTop: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          sectionTitle('想被问', k,
              sub: '新人发一条自我介绍，老用户丢问题，第一句话就不尬了'),
          PostComposer(
            state: state,
            path: '/icebreak',
            hint: '刚来，说说你想被问什么…',
            button: '发一条想被问 +3',
            body: (t) => {'body': t},
          ),
        ],
      ),
      builder: (m, kk) => infoCard(
        '${m['nickname'] ?? '伙伴'} 想被问 · ${m['asks'] ?? 0} 个问题',
        m['body']?.toString() ?? '',
        kk,
        trailing: TextButton(
          onPressed: () => _ask(context, state, m),
          child: Text('丢个问题',
              style: TextStyle(fontSize: sc(10.5, kk), color: SColors.gold)),
        ),
      ),
    );
  }

  void _ask(BuildContext context, AppState state, Map<String, dynamic> m) {
    final c = TextEditingController();
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: SColors.bgSoft,
        title: Text('丢一个问题',
            style: TextStyle(color: SColors.gold, fontSize: sc(15, state.uiScale))),
        content: TextField(
          controller: c,
          decoration: const InputDecoration(hintText: '你也喜欢…？'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('算了')),
          TextButton(
              onPressed: () async {
                try {
                  await state.api.post('/icebreak', {
                    'target_id': m['id'].toString(),
                    'question': c.text.trim(),
                  });
                  if (context.mounted) Navigator.pop(context);
                  toast(context, '问题丢出去了，+2 积分');
                } catch (e) {
                  toast(context, errOf(e));
                }
              },
              child: Text('发送', style: TextStyle(color: SColors.gold))),
        ],
      ),
    );
  }
}

class CirclesPage extends StatelessWidget {
  final AppState state;
  const CirclesPage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final k = state.uiScale;
    return ListPage(
      state: state,
      title: '小圈子',
      path: '/circles',
      extraTop: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          sectionTitle('5–8 人组', k,
              sub: '人少反而容易结成关系，互关后开「仅彼此可见」的动态'),
          PostComposer(
            state: state,
            path: '/circles',
            hint: '给小圈子起个名字…',
            button: '建一个圈子',
            body: (t) => {'name': t},
          ),
        ],
      ),
      builder: (m, kk) => infoCard(
        '${m['name'] ?? ''} · ${m['member_count'] ?? 0}/8 人',
        '邀请码 ${m['invite_code'] ?? ''}',
        kk,
        tag: m['joined'] == true ? '已加入' : null,
        trailing: m['joined'] == true
            ? null
            : TextButton(
                onPressed: () async {
                  try {
                    await state.api.post('/circles/${m['id']}/join');
                    toast(context, '进圈了');
                  } catch (e) {
                    toast(context, errOf(e));
                  }
                },
                child: Text('加入',
                    style: TextStyle(
                        fontSize: sc(10.5, kk), color: SColors.gold)),
              ),
      ),
    );
  }
}

class CompanionsPage extends StatelessWidget {
  final AppState state;
  const CompanionsPage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final k = state.uiScale;
    return ListPage(
      state: state,
      title: '轻约伴',
      path: '/companions',
      extraTop: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          sectionTitle('今晚想找人一起 X', k,
              sub: '附近或同圈子的人可以接，把线上关系往线下引'),
          PostComposer(
            state: state,
            path: '/companions',
            hint: '比如：一起把拖了很久的小事收个尾',
            button: '发一个约伴 +3',
            body: (t) => {'goal': t, 'when': '今晚', 'note': ''},
          ),
        ],
      ),
      builder: (m, kk) => infoCard(
        '${m['nickname'] ?? '伙伴'} 想 ${m['goal'] ?? ''}',
        '${m['when'] ?? ''} ${m['note'] ?? ''} · ${m['joins'] ?? 0} 人想一起',
        kk,
        trailing: TextButton(
          onPressed: () async {
            try {
              await state.api.post('/companions/join', {'id': m['id']});
              toast(context, '接住了');
            } catch (e) {
              toast(context, errOf(e));
            }
          },
          child: Text('我也想',
              style: TextStyle(fontSize: sc(10.5, kk), color: SColors.gold)),
        ),
      ),
    );
  }
}

class CollectionsPage extends StatelessWidget {
  final AppState state;
  const CollectionsPage({super.key, required this.state});

  @override
  Widget build(BuildContext context) => ListPage(
        state: state,
        title: '内容合集',
        path: '/me/collections',
        builder: (m, k) => infoCard(
          m['nickname']?.toString() ?? '伙伴',
          m['body']?.toString() ?? '',
          k,
          tag: (m['topic']?.toString() ?? '').isNotEmpty
              ? '#${m['topic']}'
              : null,
        ),
      );
}

class RecapPage extends StatefulWidget {
  final AppState state;
  const RecapPage({super.key, required this.state});

  @override
  State<RecapPage> createState() => _RecapPageState();
}

class _RecapPageState extends State<RecapPage> {
  String _period = 'month';
  Map<String, dynamic>? _data;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _busy = true);
    try {
      final r = await widget.state.api.get('/me/recap?period=$_period')
          as Map<String, dynamic>;
      if (mounted) setState(() {
        _data = r;
        _busy = false;
      });
    } catch (_) {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final k = widget.state.uiScale;
    final d = _data ?? {};
    return glassPage(context, widget.state, '年度 / 月度回顾', [
      Row(children: [
        _chip('本月', 'month', k),
        SizedBox(width: sc(8, k)),
        _chip('今年', 'year', k),
      ]),
      SizedBox(height: sc(14, k)),
      if (_busy)
        const Center(child: CircularProgressIndicator())
      else ...[
        GlassBox(
          tint: SColors.gold,
          padding: EdgeInsets.all(sc(20, k)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${d['label'] ?? '本月'} · 我的流星',
                  style: brushStyle(fontSize: sc(22, k), letterSpacing: 3)),
              SizedBox(height: sc(16, k)),
              _stat('发过动态', d['posts'], k),
              _stat('聊过的句子', d['messages'], k),
              _stat('答过的题', d['answers'], k),
              _stat('被接住的次数', d['cheers'], k),
              SizedBox(height: sc(14, k)),
              Text('高光一条',
                  style: TextStyle(fontSize: sc(10.5, k), color: SColors.gold)),
              SizedBox(height: sc(5, k)),
              Text(d['highlight']?.toString() ?? '',
                  style: TextStyle(fontSize: sc(12.5, k), height: 1.5)),
            ],
          ),
        ),
        SizedBox(height: sc(12, k)),
        GlassBox(
          padding: EdgeInsets.all(sc(14, k)),
          child: Text(d['share_text']?.toString() ?? '',
              style: TextStyle(fontSize: sc(11.5, k))),
        ),
        SizedBox(height: sc(8, k)),
        Text('长按复制这段文案就能分享，自带传播又勾起情感',
            style: TextStyle(fontSize: sc(10.5, k), color: SColors.muted)),
      ],
    ]);
  }

  Widget _chip(String label, String v, double k) {
    final on = _period == v;
    return GestureDetector(
      onTap: () {
        setState(() => _period = v);
        _load();
      },
      child: Container(
        padding: EdgeInsets.symmetric(
            horizontal: sc(14, k), vertical: sc(7, k)),
        decoration: BoxDecoration(
            color: on
                ? SColors.gold.withValues(alpha: 0.16)
                : Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(16)),
        child: Text(label,
            style: TextStyle(
                fontSize: sc(11, k),
                color: on ? SColors.gold : SColors.muted)),
      ),
    );
  }

  Widget _stat(String label, dynamic v, double k) => Padding(
        padding: EdgeInsets.only(bottom: sc(7, k)),
        child: Row(children: [
          Expanded(
              child: Text(label,
                  style: TextStyle(fontSize: sc(12, k)))),
          Text('${v ?? 0}',
              style: TextStyle(
                  fontSize: sc(16, k),
                  fontWeight: FontWeight.w700,
                  color: SColors.gold)),
        ]),
      );
}

class VoiceGenePage extends StatelessWidget {
  final AppState state;
  const VoiceGenePage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final k = state.uiScale;
    return FutureBuilder<Map<String, dynamic>>(
      future: state.api.get('/me/voice-gene').then((v) => v as Map<String, dynamic>),
      builder: (_, snap) {
        final d = snap.data ?? {};
        final tags = (d['tags'] as List? ?? []).cast<String>();
        return glassPage(context, state, '声音基因', [
          sectionTitle('你的声音标签', k,
              sub: d['note']?.toString() ?? '趣味向，不做真实声纹识别'),
          GlassBox(
            tint: SColors.gold,
            padding: EdgeInsets.all(sc(18, k)),
            child: Wrap(
              spacing: sc(8, k),
              runSpacing: sc(8, k),
              children: tags.isEmpty
                  ? [Text('算一算中…',
                      style: TextStyle(
                          fontSize: sc(12, k), color: SColors.muted))]
                  : tags
                      .map((t) => Container(
                            padding: EdgeInsets.symmetric(
                                horizontal: sc(12, k),
                                vertical: sc(7, k)),
                            decoration: BoxDecoration(
                                color: SColors.gold.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(16)),
                            child: Text(t,
                                style: TextStyle(
                                    fontSize: sc(12, k),
                                    color: SColors.gold)),
                          ))
                      .toList(),
            ),
          ),
          SizedBox(height: sc(12, k)),
          GlassBox(
            padding: EdgeInsets.all(sc(14, k)),
            child: Column(children: [
              _stat('语音消息', d['voice_count'], k),
              _stat('深夜发言', d['night_count'], k),
              _stat('活跃天数', d['active_days'], k),
            ]),
          ),
        ]);
      },
    );
  }

  Widget _stat(String l, dynamic v, double k) => Padding(
        padding: EdgeInsets.only(bottom: sc(6, k)),
        child: Row(children: [
          Expanded(
              child: Text(l, style: TextStyle(fontSize: sc(11.5, k)))),
          Text('${v ?? 0}',
              style: TextStyle(fontSize: sc(13, k), color: SColors.gold)),
        ]),
      );
}

// ─────────────────────────────────────────────────────────────
// 语音房 / 搭子 / 位置共享
// ─────────────────────────────────────────────────────────────

class VoiceRoomsPage extends StatelessWidget {
  final AppState state;
  const VoiceRoomsPage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final k = state.uiScale;
    return ListPage(
      state: state,
      title: '语音房',
      path: '/voice/rooms',
      noteKey: 'media_note',
      extraTop: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          sectionTitle('像直播平台那种房间', k,
              sub: '房主 / 麦位 / 举手 / 听众 / 轻互动，先点进去坐一会儿'),
          PostComposer(
            state: state,
            path: '/voice/rooms',
            hint: '给房间起个名字…',
            button: '开一个房',
            body: (t) => {'title': t},
          ),
        ],
      ),
      builder: (m, kk) => infoCard(
        '${m['title'] ?? ''} · ${m['seats'] ?? 0} 人在麦上',
        '房主 ${m['host'] ?? ''}',
        kk,
        tag: m['joined'] == true ? '已在房间' : null,
        trailing: TextButton(
          onPressed: () async {
            try {
              await state.api.post('/voice/seat', {
                'room_id': m['id'],
                'action': 'join',
              });
              toast(context, '上麦了，+4 积分任务已打点');
            } catch (e) {
              toast(context, errOf(e));
            }
          },
          child: Text('上麦',
              style: TextStyle(fontSize: sc(10.5, kk), color: SColors.gold)),
        ),
      ),
    );
  }
}

class BuddiesPage extends StatelessWidget {
  final AppState state;
  const BuddiesPage({super.key, required this.state});

  static const _intents = [
    '一起打游戏',
    '一起健身',
    '一起吐槽工作',
    '一起看剧',
    '一起把小事收尾',
  ];

  @override
  Widget build(BuildContext context) {
    final k = state.uiScale;
    return ListPage(
      state: state,
      title: '搭子匹配',
      path: '/buddies',
      extraTop: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          sectionTitle('带目的的连接', k,
              sub: '不是随机加好友，先说清楚想一起做什么'),
          GlassBox(
            padding: EdgeInsets.all(sc(13, k)),
            child: Wrap(
              spacing: sc(7, k),
              children: _intents
                  .map((i) => GestureDetector(
                        onTap: () => _publish(context, state, i),
                        child: Container(
                          padding: EdgeInsets.symmetric(
                              horizontal: sc(10, k),
                              vertical: sc(6, k)),
                          decoration: BoxDecoration(
                              color: SColors.gold.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(14)),
                          child: Text(i,
                              style: TextStyle(
                                  fontSize: sc(10.5, k),
                                  color: SColors.gold)),
                        ),
                      ))
                  .toList(),
            ),
          ),
        ],
      ),
      builder: (m, kk) => infoCard(
        '${m['nickname'] ?? '伙伴'} 想 ${m['intent'] ?? ''}',
        '${m['note'] ?? ''} · 流星号 ${m['starven_id'] ?? ''}',
        kk,
      ),
    );
  }

  void _publish(BuildContext context, AppState state, String intent) async {
    try {
      await state.api.post('/buddies', {'intent': intent, 'note': ''});
      toast(context, '已发布：$intent');
    } catch (e) {
      toast(context, errOf(e));
    }
  }
}

class LocationPage extends StatefulWidget {
  final AppState state;
  const LocationPage({super.key, required this.state});

  @override
  State<LocationPage> createState() => _LocationPageState();
}

class _LocationPageState extends State<LocationPage> {
  static const _conv = '11111111-1111-1111-1111-111111111111';
  final _lat = TextEditingController(text: '33.347');
  final _lng = TextEditingController(text: '120.156');
  int _minutes = 15;
  bool _sharing = false;
  List<Map<String, dynamic>> _items = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await widget.state.api.get('/location?conv_id=$_conv')
          as Map<String, dynamic>;
      if (mounted) setState(() =>
          _items = (r['items'] as List? ?? []).cast<Map<String, dynamic>>());
    } catch (_) {}
  }

  Future<void> _post({bool stop = false}) async {
    try {
      await widget.state.api.post('/location', {
        'conv_id': _conv,
        'lat': double.tryParse(_lat.text) ?? 0,
        'lng': double.tryParse(_lng.text) ?? 0,
        'source': 'GNSS / 北斗优先',
        'minutes': _minutes,
        'stop': stop,
      });
      setState(() => _sharing = !stop);
      toast(context, stop ? '已停止共享' : '共享已开启，随时可以停');
      await _load();
    } catch (e) {
      toast(context, errOf(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final k = widget.state.uiScale;
    return glassPage(context, widget.state, '实时位置共享', [
      GlassBox(
          padding: EdgeInsets.all(sc(13, k)),
          child: Text(
              '位置只在会话内临时共享、可随时停止、带过期时间。Android 优先读取 GNSS 卫星信息标注北斗可用；iOS 用系统定位并如实标注来源。系统级持续定位需要原生定位通道与隐私授权，当前版本用会话内经纬度上报，不假装有后台常驻。',
              style: TextStyle(fontSize: sc(10.5, k), color: SColors.muted))),
      SizedBox(height: sc(12, k)),
      GlassBox(
        padding: EdgeInsets.all(sc(14, k)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(
                  child: TextField(
                      controller: _lat,
                      decoration: const InputDecoration(
                          hintText: '纬度',
                          contentPadding: EdgeInsets.symmetric(
                              horizontal: 10, vertical: 8)))),
              SizedBox(width: sc(8, k)),
              Expanded(
                  child: TextField(
                      controller: _lng,
                      decoration: const InputDecoration(
                          hintText: '经度',
                          contentPadding: EdgeInsets.symmetric(
                              horizontal: 10, vertical: 8)))),
            ]),
            SizedBox(height: sc(10, k)),
            Row(children: [
              Text('共享时长',
                  style: TextStyle(fontSize: sc(11, k), color: SColors.muted)),
              Expanded(
                  child: Slider(
                value: _minutes.toDouble(),
                min: 5,
                max: 120,
                divisions: 23,
                activeColor: SColors.gold,
                label: '$_minutes 分钟',
                onChanged: (v) => setState(() => _minutes = v.round()),
              )),
              Text('$_minutes 分',
                  style: TextStyle(fontSize: sc(10.5, k), color: SColors.gold)),
            ]),
            Row(children: [
              Expanded(
                  child: FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: SColors.gold,
                    foregroundColor: SColors.bg),
                onPressed: () => _post(),
                child: Text(_sharing ? '更新位置' : '开始共享',
                    style: TextStyle(fontSize: sc(12, k))),
              )),
              SizedBox(width: sc(8, k)),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                    side: BorderSide(color: SColors.danger)),
                onPressed: () => _post(stop: true),
                child: Text('停止',
                    style: TextStyle(
                        fontSize: sc(12, k), color: SColors.danger)),
              ),
            ]),
          ],
        ),
      ),
      SizedBox(height: sc(12, k)),
      sectionTitle('正在共享的人', k),
      if (_items.isEmpty)
        emptyHint('当前会话没有人共享位置', k)
      else
        ..._items.map((m) => Padding(
              padding: EdgeInsets.only(bottom: sc(8, k)),
              child: infoCard(
                '${m['nickname'] ?? '伙伴'} · ${m['source'] ?? ''}',
                '${m['lat']}, ${m['lng']} · 至 ${m['expires_at'] ?? ''}',
                k,
              ),
            )),
    ]);
  }
}

// ─────────────────────────────────────────────────────────────
// 音乐播放器：自建歌单 + 主流平台账号适配层
// ─────────────────────────────────────────────────────────────

class MusicPage extends StatefulWidget {
  final AppState state;
  const MusicPage({super.key, required this.state});

  @override
  State<MusicPage> createState() => _MusicPageState();
}

class _MusicPageState extends State<MusicPage> {
  final AudioPlayer _player = AudioPlayer();
  List<Map<String, dynamic>> _tracks = [];
  List<Map<String, dynamic>> _platforms = [];
  int? _current;
  bool _playing = false;
  Duration _pos = Duration.zero;
  Duration _dur = Duration.zero;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    _load();
    _player.onPositionChanged.listen((p) {
      if (mounted) setState(() => _pos = p);
    });
    _player.onDurationChanged.listen((d) {
      if (mounted) setState(() => _dur = d);
    });
    _player.onPlayerStateChanged.listen((s) {
      if (mounted) setState(() => _playing = s == PlayerState.playing);
    });
  }

  Future<void> _load() async {
    try {
      final a = await widget.state.api.get('/music/tracks')
          as Map<String, dynamic>;
      final b = await widget.state.api.get('/music/platforms')
          as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _tracks = (a['items'] as List? ?? []).cast<Map<String, dynamic>>();
        _platforms = (b['items'] as List? ?? []).cast<Map<String, dynamic>>();
        _busy = false;
      });
    } catch (_) {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _play(int i) async {
    try {
      final url = _tracks[i]['url']?.toString() ?? '';
      if (url.isEmpty) return;
      if (_current == i && _playing) {
        await _player.pause();
        return;
      }
      setState(() => _current = i);
      await _player.play(UrlSource(url));
    } catch (e) {
      toast(context, '播放失败：${errOf(e)}');
    }
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = widget.state.uiScale;
    return glassPage(context, widget.state, '音乐', [
      if (_current != null)
        GlassBox(
          tint: SColors.gold,
          padding: EdgeInsets.all(sc(16, k)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('正在听',
                  style: TextStyle(fontSize: sc(10.5, k), color: SColors.gold)),
              SizedBox(height: sc(6, k)),
              Text(_tracks[_current!]['title']?.toString() ?? '',
                  style: TextStyle(
                      fontSize: sc(17, k), fontWeight: FontWeight.w700)),
              Text(_tracks[_current!]['artist']?.toString() ?? '',
                  style: TextStyle(fontSize: sc(11, k), color: SColors.muted)),
              SizedBox(height: sc(10, k)),
              Slider(
                value: _dur.inMilliseconds == 0
                    ? 0
                    : (_pos.inMilliseconds / _dur.inMilliseconds)
                        .clamp(0.0, 1.0),
                activeColor: SColors.gold,
                onChanged: (v) => _player.seek(Duration(
                    milliseconds: (v * _dur.inMilliseconds).round())),
              ),
              Row(children: [
                Text('${_pos.inMinutes}:${(_pos.inSeconds % 60).toString().padLeft(2, '0')}',
                    style: TextStyle(fontSize: sc(10, k), color: SColors.muted)),
                const Spacer(),
                IconButton(
                    onPressed: () => _play(_current!),
                    icon: Icon(
                        _playing ? Icons.pause_circle : Icons.play_circle,
                        size: sc(30, k),
                        color: SColors.gold)),
                const Spacer(),
                Text('${_dur.inMinutes}:${(_dur.inSeconds % 60).toString().padLeft(2, '0')}',
                    style: TextStyle(fontSize: sc(10, k), color: SColors.muted)),
              ]),
            ],
          ),
        ),
      if (_current != null) SizedBox(height: sc(12, k)),
      sectionTitle('自建歌单', k, sub: '自有音源，无需任何平台授权即可播放'),
      if (_busy)
        const Center(child: CircularProgressIndicator())
      else
        ..._tracks.asMap().entries.map((e) {
          final i = e.key;
          final m = e.value;
          return Padding(
            padding: EdgeInsets.only(bottom: sc(6, k)),
            child: GlassBox(
              radius: sc(13, k),
              padding: EdgeInsets.symmetric(
                  horizontal: sc(12, k), vertical: sc(9, k)),
              onTap: () => _play(i),
              child: Row(children: [
                Icon(
                    _current == i && _playing
                        ? Icons.graphic_eq
                        : Icons.music_note,
                    size: sc(17, k),
                    color: _current == i ? SColors.gold : SColors.muted),
                SizedBox(width: sc(10, k)),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text(m['title']?.toString() ?? '',
                          style: TextStyle(fontSize: sc(12, k))),
                      Text(m['artist']?.toString() ?? '',
                          style: TextStyle(
                              fontSize: sc(10, k), color: SColors.muted)),
                    ])),
                Text('${m['duration'] ?? 0}s',
                    style: TextStyle(
                        fontSize: sc(9.5, k), color: SColors.muted)),
              ]),
            ),
          );
        }),
      SizedBox(height: sc(12, k)),
      sectionTitle('音乐平台登录', k,
          sub: '账号适配层已就位；接真源需要各平台开放平台资质与版权许可'),
      ..._platforms.map((p) => Padding(
            padding: EdgeInsets.only(bottom: sc(7, k)),
            child: GlassBox(
              padding: EdgeInsets.symmetric(
                  horizontal: sc(12, k), vertical: sc(10, k)),
              onTap: () async {
                try {
                  final r = await widget.state.api.post('/music/bind',
                      {'platform': p['id']}) as Map<String, dynamic>;
                  toast(context, r['message']?.toString() ?? '');
                } catch (e) {
                  toast(context, errOf(e));
                }
              },
              child: Row(children: [
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text(p['name']?.toString() ?? '',
                          style: TextStyle(fontSize: sc(12, k))),
                      Text(p['note']?.toString() ?? '',
                          style: TextStyle(
                              fontSize: sc(10, k), color: SColors.muted)),
                    ])),
                Text(p['bound'] == true ? '已就绪' : '待授权',
                    style: TextStyle(
                        fontSize: sc(10, k),
                        color: p['bound'] == true
                            ? SColors.gold
                            : SColors.muted)),
              ]),
            ),
          )),
    ]);
  }
}

// ─────────────────────────────────────────────────────────────
// 第一版提过、此前是 501 占位的模块
// ─────────────────────────────────────────────────────────────

class ReposPage extends StatelessWidget {
  final AppState state;
  const ReposPage({super.key, required this.state});

  @override
  Widget build(BuildContext context) => ListPage(
        state: state,
        title: '开源仓库',
        path: '/repos',
        builder: (m, k) => infoCard(
          m['name']?.toString() ?? '',
          m['description']?.toString() ?? '',
          k,
          tag: m['language']?.toString(),
        ),
      );
}

class CommunityPage extends StatelessWidget {
  final AppState state;
  const CommunityPage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final k = state.uiScale;
    return ListPage(
      state: state,
      title: '社区',
      path: '/community',
      extraTop: PostComposer(
        state: state,
        path: '/community',
        hint: '说一句大家都能接的话…',
        button: '发到社区',
        body: (t) => {'body': t},
      ),
      builder: (m, kk) => infoCard(
        m['nickname']?.toString() ?? '伙伴',
        m['body']?.toString() ?? '',
        kk,
      ),
    );
  }
}

class QuestionBankPage extends StatelessWidget {
  final AppState state;
  const QuestionBankPage({super.key, required this.state});

  @override
  Widget build(BuildContext context) => ListPage(
        state: state,
        title: '60 题题库',
        path: '/questions/bank',
        builder: (m, k) => infoCard(
          '${m['id'] ?? ''} · ${m['title'] ?? ''}',
          'A ${m['opt_a'] ?? ''}   /   B ${m['opt_b'] ?? ''}',
          k,
          tag: m['category']?.toString(),
        ),
      );
}

class DevicesPage extends StatelessWidget {
  final AppState state;
  const DevicesPage({super.key, required this.state});

  @override
  Widget build(BuildContext context) => ListPage(
        state: state,
        title: '设备管理',
        path: '/devices',
        builder: (m, k) => infoCard(
          (m['model']?.toString() ?? '').isNotEmpty
              ? m['model'].toString()
              : '流星 App · Android',
          '最近活跃 ${m['last_active'] ?? ''} · IP ${m['last_ip'] ?? ''}',
          k,
          tag: m['revoked'] == true ? '已下线' : '在线',
        ),
      );
}

// ─────────────────────────────────────────────────────────────
// 桌面小组件
// ─────────────────────────────────────────────────────────────

class WidgetPage extends StatelessWidget {
  final AppState state;
  const WidgetPage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final k = state.uiScale;
    return FutureBuilder<Map<String, dynamic>>(
      future: state.api.get('/me/widget').then((v) => v as Map<String, dynamic>),
      builder: (_, snap) {
        final d = snap.data ?? {};
        return glassPage(context, state, '桌面小组件', [
          sectionTitle('桌面预览', k,
              sub: '长按桌面 → 小组件 → 找到「流星」添加；点一下直达 App'),
          GlassBox(
            tint: SColors.gold,
            radius: sc(20, k),
            padding: EdgeInsets.all(sc(18, k)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(d['brand']?.toString() ?? '流星',
                    style: brushStyle(fontSize: sc(24, k), letterSpacing: 5)),
                SizedBox(height: sc(12, k)),
                Text('连续签到 ${d['streak'] ?? 0} 天 · ${d['points'] ?? 0} 积分',
                    style: TextStyle(fontSize: sc(12, k))),
                SizedBox(height: sc(8, k)),
                Text(d['question']?.toString() ?? '今晚想和谁多聊一句？',
                    style: TextStyle(
                        fontSize: sc(12.5, k), fontWeight: FontWeight.w600)),
                SizedBox(height: sc(5, k)),
                Text(d['hint']?.toString() ?? '',
                    style: TextStyle(
                        fontSize: sc(10.5, k), color: SColors.muted)),
              ],
            ),
          ),
          SizedBox(height: sc(12, k)),
          GlassBox(
              padding: EdgeInsets.all(sc(13, k)),
              child: Text(d['native']?.toString() ??
                  'Android 桌面小组件由 CI 注入原生 AppWidget（纯 Kotlin，无第三方插件）',
                  style: TextStyle(
                      fontSize: sc(10.5, k), color: SColors.muted))),
          SizedBox(height: sc(12, k)),
          sectionTitle('参照抖音 / 快手的小组件思路', k),
          GlassBox(
            padding: EdgeInsets.all(sc(13, k)),
            child: Text(
                '签到连签、今日一问、积分三个高频动作放桌面，不用点开 App 就能想起来；'
                '下一步会把「一键签到」做成可点的小组件按钮，并把正在听 / 语音房状态也放上去。',
                style: TextStyle(fontSize: sc(11, k), height: 1.5)),
          ),
        ]);
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────
// 关系页：共同点 / 记忆点 / 关系时间线
// ─────────────────────────────────────────────────────────────

class RelationsPage extends StatefulWidget {
  final AppState state;
  const RelationsPage({super.key, required this.state});

  @override
  State<RelationsPage> createState() => _RelationsPageState();
}

class _RelationsPageState extends State<RelationsPage> {
  final _c = TextEditingController();
  Map<String, dynamic>? _data;
  bool _busy = false;

  Future<void> _load() async {
    final id = _c.text.trim();
    if (id.isEmpty) {
      toast(context, '填对方的流星号或用户 ID');
      return;
    }
    setState(() => _busy = true);
    try {
      final r = await widget.state.api.get('/relations/${Uri.encodeComponent(id)}')
          as Map<String, dynamic>;
      if (mounted) setState(() {
        _data = r;
        _busy = false;
      });
    } catch (e) {
      if (mounted) setState(() => _busy = false);
      toast(context, errOf(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final k = widget.state.uiScale;
    final d = _data;
    return glassPage(context, widget.state, '关系时间线', [
      sectionTitle('查一段关系', k,
          sub: '共同点、第一次对话、互动次数、连续聊天天数，轻轻展示'),
      GlassBox(
        padding: EdgeInsets.all(sc(13, k)),
        child: Row(children: [
          Expanded(
              child: TextField(
                  controller: _c,
                  decoration: const InputDecoration(
                      hintText: '对方流星号 / 用户 ID',
                      contentPadding: EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8)))),
          SizedBox(width: sc(8, k)),
          FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: SColors.gold,
                  foregroundColor: SColors.bg),
              onPressed: _busy ? null : _load,
              child: Text('查看', style: TextStyle(fontSize: sc(11.5, k)))),
        ]),
      ),
      SizedBox(height: sc(12, k)),
      if (_busy)
        const Center(child: CircularProgressIndicator())
      else if (d == null)
        emptyHint('填一个流星号，看看你们聊过什么', k)
      else ...[
        GlassBox(
          tint: SColors.gold,
          padding: EdgeInsets.all(sc(18, k)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('你和 ${d['nickname'] ?? '这位伙伴'}',
                  style: brushStyle(fontSize: sc(20, k), letterSpacing: 3)),
              SizedBox(height: sc(8, k)),
              Text('你们有 ${d['common_count'] ?? 0} 个共同点',
                  style: TextStyle(
                      fontSize: sc(14, k),
                      fontWeight: FontWeight.w700,
                      color: SColors.gold)),
              SizedBox(height: sc(5, k)),
              Text('同答一题 / 同在一个小圈子 / 同追一个话题',
                  style: TextStyle(
                      fontSize: sc(10.5, k), color: SColors.muted)),
            ],
          ),
        ),
        SizedBox(height: sc(10, k)),
        GlassBox(
          padding: EdgeInsets.all(sc(14, k)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('记忆点',
                  style: TextStyle(
                      fontSize: sc(12.5, k), fontWeight: FontWeight.w700)),
              SizedBox(height: sc(7, k)),
              Text('第一次对话：${d['first_text'] ?? ''}',
                  style: TextStyle(fontSize: sc(11.5, k))),
              if ((d['first_time'] ?? '').toString().isNotEmpty)
                Text(d['first_time'].toString(),
                    style: TextStyle(
                        fontSize: sc(10, k), color: SColors.muted)),
              SizedBox(height: sc(8, k)),
              Text('互动 ${d['interactions'] ?? 0} 次 · 近 30 天活跃 ${d['active_days'] ?? 0} 天',
                  style: TextStyle(fontSize: sc(11, k))),
            ],
          ),
        ),
        SizedBox(height: sc(10, k)),
        sectionTitle('关系时间线', k),
        ...((d['timeline'] as List? ?? []).cast<Map<String, dynamic>>())
            .map((t) => Padding(
                  padding: EdgeInsets.only(bottom: sc(6, k)),
                  child: infoCard(t['day']?.toString() ?? '',
                      '${t['count'] ?? 0} 条消息', k),
                )),
      ],
    ]);
  }
}
