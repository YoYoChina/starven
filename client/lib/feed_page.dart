import 'package:flutter/material.dart';
import 'api.dart';
import 'state.dart';
import 'theme.dart';
import 'glass.dart';
import 'brand.dart';
import 'scale.dart';
import 'pulse_page.dart';

/// 动态（第一批）：
///  - 顶部固定 1 个运营话题位（本周主线），把散落内容聚起来
///  - 今日一问收进来，做二级页，不占主导航也不隐藏
///  - 官方种子内容池灌底，新用户点进来不空
///  - 「也想要同款」一键轻回应
class FeedPage extends StatefulWidget {
  final AppState state;
  const FeedPage({super.key, required this.state});

  @override
  State<FeedPage> createState() => _FeedPageState();
}

class _FeedPageState extends State<FeedPage> {
  List<dynamic> _items = [];
  String _topic = '';
  String _topicSub = '';
  bool _busy = true;
  String? _error;

  // 轻度共创：投票选下周主线
  List<dynamic> _pollItems = [];
  String _myVote = '';
  int _pollTotal = 0;
  final _nominateCtrl = TextEditingController();

  // 运营兜底：后端没配话题时也不至于空着
  static const _fallbackTopic = '本周主线 · 你最近在为谁留一盏灯？';
  static const _fallbackSub = '写一句就够，同频的人会看见';

  @override
  void initState() {
    super.initState();
    _load();
    _loadPoll();
  }

  @override
  void dispose() {
    _nominateCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadPoll() async {
    try {
      final r = await widget.state.api.get('/topics/poll')
          as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _pollItems = r['items'] as List? ?? [];
        _myVote = r['my_vote']?.toString() ?? '';
        _pollTotal = (r['total'] ?? 0) as int;
      });
    } on ApiException catch (_) {
    } on NetException catch (_) {}
  }

  Future<void> _vote(String id) async {
    try {
      final r = await widget.state.api.post('/topics/vote', {'option_id': id})
          as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _pollItems = r['items'] as List? ?? _pollItems;
        _myVote = r['my_vote']?.toString() ?? id;
        _pollTotal = (r['total'] ?? 0) as int;
      });
      _toast('已投给这个话题，+2 积分');
    } on ApiException catch (e) {
      _toast(e.message);
    } on NetException catch (e) {
      _toast(e.message);
    }
  }

  Future<void> _nominate() async {
    final v = _nominateCtrl.text.trim();
    if (v.length < 4) {
      _toast('话题写 4 个字以上');
      return;
    }
    try {
      await widget.state.api.post('/topics/nominate', {'title': v});
      _nominateCtrl.clear();
      _toast('提名成功，+3 积分');
    } on ApiException catch (e) {
      _toast(e.message);
    } on NetException catch (e) {
      _toast(e.message);
    }
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await widget.state.api.get('/feed?limit=40');
      final m = r is Map<String, dynamic> ? r : <String, dynamic>{};
      if (!mounted) return;
      final t = m['topic']?.toString() ?? '';
      final sub = m['topic_sub']?.toString() ?? '';
      setState(() {
        _topic = t.isNotEmpty ? t : _fallbackTopic;
        _topicSub = sub.isNotEmpty ? sub : _fallbackSub;
        _items = m['items'] is List ? m['items'] as List : [];
        _busy = false;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() {
        _error = e.message;
        _topic = _fallbackTopic;
        _topicSub = _fallbackSub;
        _busy = false;
      });
    } on NetException catch (e) {
      if (mounted) setState(() {
        _error = e.message;
        _topic = _fallbackTopic;
        _topicSub = _fallbackSub;
        _busy = false;
      });
    }
  }

  Future<void> _same(Map<String, dynamic> post) async {
    final id = post['id']?.toString();
    if (id == null || post['my_same'] == true) return;
    try {
      await widget.state.api.post('/feed/same', {'post_id': id});
      if (!mounted) return;
      setState(() {
        post['my_same'] = true;
        post['same_count'] = (post['same_count'] ?? 0) + 1;
      });
    } on ApiException catch (e) {
      _toast(e.message);
    } on NetException catch (e) {
      _toast(e.message);
    }
  }

  Widget _pollCard(double k) {
    if (_pollItems.isEmpty) return const SizedBox.shrink();
    return GlassBox(
      padding: EdgeInsets.all(sc(16, k)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('下周主线你来定',
                  style: TextStyle(
                      fontSize: sc(13.5, k),
                      fontWeight: FontWeight.w700,
                      color: SColors.gold)),
              const Spacer(),
              Text('$_pollTotal 人已投',
                  style: TextStyle(
                      fontSize: sc(10, k), color: SColors.muted)),
            ],
          ),
          SizedBox(height: sc(4, k)),
          Text('每周票数最高的候选会成为下周运营话题',
              style: TextStyle(
                  fontSize: sc(10, k), color: SColors.muted)),
          SizedBox(height: sc(10, k)),
          ..._pollItems.map((raw) {
            final m = raw as Map<String, dynamic>;
            final id = m['id']?.toString() ?? '';
            final votes = (m['votes'] ?? 0) as int;
            final picked = _myVote == id;
            final pct = _pollTotal == 0 ? 0.0 : votes / _pollTotal;
            return Padding(
              padding: EdgeInsets.only(bottom: sc(7, k)),
              child: GestureDetector(
                onTap: () => _vote(id),
                child: Container(
                  padding: EdgeInsets.symmetric(
                      horizontal: sc(11, k), vertical: sc(9, k)),
                  decoration: BoxDecoration(
                    color: picked
                        ? SColors.gold.withValues(alpha: 0.14)
                        : Colors.white.withValues(alpha: 0.04),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: picked
                          ? SColors.gold
                          : Colors.white.withValues(alpha: 0.10),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(m['title']?.toString() ?? '',
                                style: TextStyle(fontSize: sc(11.5, k))),
                          ),
                          Text('$votes',
                              style: TextStyle(
                                  fontSize: sc(10, k),
                                  color: SColors.gold)),
                        ],
                      ),
                      SizedBox(height: sc(5, k)),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: pct,
                          minHeight: 4,
                          backgroundColor:
                              SColors.goldDim.withValues(alpha: 0.3),
                          valueColor:
                              const AlwaysStoppedAnimation(SColors.gold),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _nominateCtrl,
                  maxLength: 40,
                  decoration: const InputDecoration(
                    hintText: '提名一个你关心的话题',
                    counterText: '',
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  ),
                ),
              ),
              SizedBox(width: sc(8, k)),
              TextButton(
                onPressed: _nominate,
                child: const Text('提名 +3',
                    style: TextStyle(color: SColors.gold)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _toast(String s) => ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s), duration: const Duration(seconds: 2)),
      );

  @override
  Widget build(BuildContext context) {
    final k = widget.state.uiScale;
    return RefreshIndicator(
      color: SColors.gold,
      onRefresh: _load,
      child: ListView(
        padding: EdgeInsets.fromLTRB(sc(18, k), sc(24, k), sc(18, k), 120),
        children: [
          Row(
            children: [
              Expanded(
                child: Text('动态',
                    style: brushStyle(fontSize: sc(26, k), letterSpacing: 4)),
              ),
              Text('流星圈',
                  style: TextStyle(
                      fontSize: sc(11, k), color: SColors.muted)),
            ],
          ),
          SizedBox(height: sc(18, k)),

          // ── 冷启动话题运营位（固定 1 个，本周主线）──
          GlassBox(
            tint: SColors.gold,
            padding: EdgeInsets.all(sc(18, k)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('本周主线',
                    style: TextStyle(
                        fontSize: sc(11, k), color: SColors.gold)),
                SizedBox(height: sc(8, k)),
                Text(_topic.isEmpty ? _fallbackTopic : _topic,
                    style: TextStyle(
                        fontSize: sc(17, k),
                        height: 1.45,
                        fontWeight: FontWeight.w700)),
                SizedBox(height: sc(6, k)),
                Text(_topicSub.isEmpty ? _fallbackSub : _topicSub,
                    style: TextStyle(
                        fontSize: sc(11, k), color: SColors.muted)),
              ],
            ),
          ),
          SizedBox(height: sc(12, k)),
          _pollCard(k),
          SizedBox(height: sc(12, k)),

          // ── 今日一问：收进功能区，但一眼看得到 ──
          GlassBox(
            padding: EdgeInsets.symmetric(
                horizontal: sc(16, k), vertical: sc(12, k)),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => Scaffold(
                  body: GlassBackground(
                    child: PulsePage(state: widget.state),
                  ),
                ),
              ),
            ),
            child: Row(
              children: [
                Icon(Icons.wb_sunny_outlined,
                    size: sc(20, k), color: SColors.gold),
                SizedBox(width: sc(12, k)),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('今日一问',
                          style: TextStyle(
                              fontSize: sc(14, k),
                              fontWeight: FontWeight.w600)),
                      Text('点一下就能答，看看谁和你同频',
                          style: TextStyle(
                              fontSize: sc(11, k), color: SColors.muted)),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right,
                    size: sc(18, k), color: SColors.muted),
              ],
            ),
          ),
          SizedBox(height: sc(20, k)),

          if (_busy)
            Padding(
              padding: EdgeInsets.all(sc(30, k)),
              child: const Center(child: CircularProgressIndicator()),
            )
          else if (_error != null)
            GlassBox(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_error!,
                      style: TextStyle(
                          fontSize: sc(12, k), color: SColors.danger)),
                  SizedBox(height: sc(10, k)),
                  TextButton(onPressed: _load, child: const Text('再试一次')),
                ],
              ),
            )
          else if (_items.isEmpty)
            GlassBox(
              child: Text('还没有动态，去今日一问开个头吧',
                  style: TextStyle(
                      fontSize: sc(13, k), color: SColors.muted)),
            )
          else
            Text('大家在聊',
                style: TextStyle(
                    fontSize: sc(14, k), color: SColors.muted)),
          if (!_busy && _error == null && _items.isNotEmpty)
            SizedBox(height: sc(10, k)),
          ..._items.map((raw) {
            final p = (raw as Map<String, dynamic>);
            final mine = p['my_same'] == true;
            return Padding(
              padding: EdgeInsets.only(bottom: sc(10, k)),
              child: GlassBox(
                radius: sc(18, k),
                padding: EdgeInsets.all(sc(15, k)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(p['nickname']?.toString() ?? '伙伴',
                            style: TextStyle(
                                fontSize: sc(12, k),
                                color: SColors.gold,
                                fontWeight: FontWeight.w600)),
                        const Spacer(),
                        if ((p['topic']?.toString() ?? '').isNotEmpty)
                          Container(
                            padding: EdgeInsets.symmetric(
                                horizontal: sc(8, k), vertical: sc(3, k)),
                            decoration: BoxDecoration(
                              color: SColors.gold.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text('#${p['topic']}',
                                style: TextStyle(
                                    fontSize: sc(10, k),
                                    color: SColors.gold)),
                          ),
                      ],
                    ),
                    SizedBox(height: sc(8, k)),
                    Text(p['body']?.toString() ?? '',
                        style: TextStyle(
                            fontSize: sc(14, k), height: 1.5)),
                    SizedBox(height: sc(10, k)),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: mine ? null : () => _same(p),
                        icon: Icon(
                          mine ? Icons.favorite : Icons.favorite_border,
                          size: sc(15, k),
                        ),
                        label: Text(
                          mine
                              ? '已接住 · ${p['same_count'] ?? 1}'
                              : '也想要同款 · ${p['same_count'] ?? 0}',
                          style: TextStyle(fontSize: sc(11, k)),
                        ),
                        style: TextButton.styleFrom(
                          foregroundColor: mine ? SColors.gold : SColors.muted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}
