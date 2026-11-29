import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'api.dart';
import 'state.dart';
import 'theme.dart';
import 'glass.dart';
import 'brand.dart';
import 'scale.dart';
import 'pulse_page.dart';
import 'media_upload.dart';

/// 动态（第五批 · QQ 动态形式）：
///  - 顶部运营话题位 + 发布框，一眼能发
///  - 全部 / 好友 / 小圈子 三个 tab
///  - 头像、昵称、时间、正文、配图、话题标签
///  - 点赞、评论（可展开）、也想要同款、收藏
///  - 今日一问、共创投票仍在这里，不占主导航也不隐藏
class FeedPage extends StatefulWidget {
  final AppState state;
  const FeedPage({super.key, required this.state});

  @override
  State<FeedPage> createState() => _FeedPageState();
}

class _FeedPageState extends State<FeedPage> {
  List<Map<String, dynamic>> _items = [];
  String _topic = '';
  String _topicSub = '';
  String _tab = 'all';
  bool _busy = true;
  String? _error;

  List<dynamic> _pollItems = [];
  String _myVote = '';
  int _pollTotal = 0;
  final _nominateCtrl = TextEditingController();
  final _composeCtrl = TextEditingController();
  final _topicCtrl = TextEditingController();
  final Map<String, List<Map<String, dynamic>>> _comments = {};
  final Set<String> _openComments = {};
  late final MediaUploader _uploader;
  String _visibility = 'public';
  String? _pendingImageUrl;
  bool _posting = false;

  static const _fallbackTopic = '本周主线 · 你最近在为谁留一盏灯？';
  static const _fallbackSub = '写一句就够，同频的人会看见';
  static const _defaultConv = '11111111-1111-1111-1111-111111111111';
  static const _emojis = ['🌠', '🌙', '☄️', '🪐', '🎧', '📷', '🍃', '💬', '🌧️', '☕', '🫶', '✨'];

  @override
  void initState() {
    super.initState();
    _uploader = MediaUploader(widget.state.api);
    _load();
    _loadPoll();
    _ping();
  }

  Future<void> _ping() async {
    try {
      await widget.state.api.post('/points/ping', {'task': 'read_feed'});
    } catch (_) {}
  }

  @override
  void dispose() {
    _nominateCtrl.dispose();
    _composeCtrl.dispose();
    _topicCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadPoll() async {
    try {
      final r = await widget.state.api.get('/topics/poll') as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _pollItems = r['items'] as List? ?? [];
        _myVote = r['my_vote']?.toString() ?? '';
        _pollTotal = (r['total'] ?? 0) as int;
      });
    } catch (_) {}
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
    } catch (e) {
      _toast(_msg(e));
    }
  }

  Future<void> _nominate() async {
    final v = _nominateCtrl.text.trim();
    if (v.length < 4) return _toast('话题写 4 个字以上');
    try {
      await widget.state.api.post('/topics/nominate', {'title': v});
      _nominateCtrl.clear();
      _toast('提名成功，+3 积分');
    } catch (e) {
      _toast(_msg(e));
    }
  }

  String _msg(Object e) => e is ApiException || e is NetException
      ? e.toString()
      : '网络开小差了，稍后再试';

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await widget.state.api.get('/feed?limit=40&tab=$_tab');
      final m = r is Map<String, dynamic> ? r : <String, dynamic>{};
      if (!mounted) return;
      setState(() {
        _topic = (m['topic']?.toString() ?? '').isNotEmpty
            ? m['topic'].toString()
            : _fallbackTopic;
        _topicSub = (m['topic_sub']?.toString() ?? '').isNotEmpty
            ? m['topic_sub'].toString()
            : _fallbackSub;
        _items = (m['items'] as List? ?? []).cast<Map<String, dynamic>>();
        _busy = false;
      });
    } catch (e) {
      if (mounted) setState(() {
        _error = _msg(e);
        _topic = _fallbackTopic;
        _topicSub = _fallbackSub;
        _busy = false;
      });
    }
  }

  Future<void> _switchTab(String t) async {
    if (_tab == t) return;
    setState(() => _tab = t);
    await _load();
  }

  Future<void> _same(Map<String, dynamic> p) async {
    final id = p['id']?.toString();
    if (id == null || p['my_same'] == true) return;
    try {
      await widget.state.api.post('/feed/same', {'post_id': id});
      if (!mounted) return;
      setState(() {
        p['my_same'] = true;
        p['same_count'] = (p['same_count'] ?? 0) + 1;
      });
    } catch (e) {
      _toast(_msg(e));
    }
  }

  Future<void> _like(Map<String, dynamic> p) async {
    final id = p['id']?.toString();
    if (id == null || p['my_like'] == true) return;
    try {
      final r = await widget.state.api.post('/feed/like', {'post_id': id})
          as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        p['my_like'] = true;
        p['like_count'] = r['like_count'] ?? ((p['like_count'] ?? 0) + 1);
      });
    } catch (e) {
      _toast(_msg(e));
    }
  }

  Future<void> _save(Map<String, dynamic> p) async {
    final id = p['id']?.toString();
    if (id == null || p['saved'] == true) return;
    try {
      await widget.state.api.post('/feed/save', {'post_id': id});
      if (!mounted) return;
      setState(() => p['saved'] = true);
      _toast('已收进内容合集');
    } catch (e) {
      _toast(_msg(e));
    }
  }

  Future<void> _toggleComments(Map<String, dynamic> p) async {
    final id = p['id']?.toString() ?? '';
    if (id.isEmpty) return;
    if (_openComments.contains(id)) {
      setState(() => _openComments.remove(id));
      return;
    }
    setState(() => _openComments.add(id));
    if (_comments.containsKey(id)) return;
    try {
      final r = await widget.state.api.get('/feed/comments?post_id=$id')
          as Map<String, dynamic>;
      if (!mounted) return;
      setState(() => _comments[id] =
          (r['items'] as List? ?? []).cast<Map<String, dynamic>>());
    } catch (_) {
      if (mounted) setState(() => _comments[id] = []);
    }
  }

  Future<void> _comment(Map<String, dynamic> p, String body) async {
    final id = p['id']?.toString() ?? '';
    if (id.isEmpty || body.trim().isEmpty) return;
    try {
      await widget.state.api.post('/feed/comments', {
        'post_id': id,
        'body': body.trim(),
      });
      _comments.remove(id);
      await _toggleComments(p);
      if (mounted) setState(() {
        p['comment_count'] = (p['comment_count'] ?? 0) + 1;
        _openComments.add(id);
      });
    } catch (e) {
      _toast(_msg(e));
    }
  }

  Future<void> _pickImage() async {
    try {
      final x = await ImagePicker().pickImage(
          source: ImageSource.gallery, maxWidth: 1600, imageQuality: 82);
      if (x == null) return;
      final f = File(x.path);
      if (await f.length() > (5 << 20)) {
        _toast('图片不能超过 5MB');
        return;
      }
      final fid = await _uploader.upload(f, _defaultConv, mime: 'image/jpeg');
      final url = await _uploader.downloadUrl(fid);
      if (url != null && mounted) {
        setState(() => _pendingImageUrl = url);
        _toast('图片已附上');
      }
    } catch (e) {
      _toast(_msg(e));
    }
  }

  void _composeSheet() {
    final k = widget.state.uiScale;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: SColors.bgSoft,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(
              sc(16, k), sc(16, k), sc(16, k),
              MediaQuery.of(ctx).viewInsets.bottom + sc(16, k)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('发一条动态',
                      style: TextStyle(
                          fontSize: sc(15, k),
                          fontWeight: FontWeight.w700,
                          color: SColors.gold)),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () => Navigator.of(ctx).pop(),
                  ),
                ],
              ),
              TextField(
                controller: _composeCtrl,
                maxLines: 5,
                maxLength: 500,
                autofocus: true,
                decoration: const InputDecoration(
                    hintText: '此刻想说点什么…', counterText: ''),
              ),
              SizedBox(height: sc(8, k)),
              TextField(
                controller: _topicCtrl,
                decoration: const InputDecoration(
                    hintText: '话题（可不填，比如：夜猫）',
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 10, vertical: 8)),
              ),
              SizedBox(height: sc(8, k)),
              Wrap(
                spacing: 4,
                children: _emojis
                    .map((e) => GestureDetector(
                          onTap: () => _composeCtrl.text += e,
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Text(e, style: TextStyle(fontSize: sc(18, k))),
                          ),
                        ))
                    .toList(),
              ),
              SizedBox(height: sc(10, k)),
              Row(
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      children: [
                        _visChip('公开', 'public', setSheet, k),
                        _visChip('好友', 'friends', setSheet, k),
                        _visChip('小圈子', 'circle', setSheet, k),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: _pickImage,
                    icon: Icon(Icons.image_outlined,
                        size: sc(20, k), color: SColors.gold),
                  ),
                ],
              ),
              if (_pendingImageUrl != null)
                Padding(
                  padding: EdgeInsets.only(top: sc(6, k)),
                  child: Row(
                    children: [
                      Icon(Icons.check_circle, size: 14, color: SColors.gold),
                      SizedBox(width: sc(5, k)),
                      Text('已附一张图',
                          style: TextStyle(
                              fontSize: sc(10.5, k), color: SColors.gold)),
                      const Spacer(),
                      TextButton(
                        onPressed: () => setSheet(() => _pendingImageUrl = null),
                        child: const Text('移除'),
                      ),
                    ],
                  ),
                ),
              SizedBox(height: sc(12, k)),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                      backgroundColor: SColors.gold,
                      foregroundColor: SColors.bg),
                  onPressed: _posting ? null : () async {
                    final body = _composeCtrl.text.trim();
                    if (body.isEmpty && _pendingImageUrl == null) {
                      _toast('写点什么，或者配张图');
                      return;
                    }
                    setSheet(() => _posting = true);
                    try {
                      await widget.state.api.post('/feed/post', {
                        'body': body,
                        'topic': _topicCtrl.text.trim(),
                        'visibility': _visibility,
                        'image_url': _pendingImageUrl ?? '',
                      });
                      _composeCtrl.clear();
                      _topicCtrl.clear();
                      _pendingImageUrl = null;
                      if (ctx.mounted) Navigator.of(ctx).pop();
                      _toast('发出去了，+2 积分');
                      await _load();
                    } catch (e) {
                      _toast(_msg(e));
                    } finally {
                      if (ctx.mounted) setSheet(() => _posting = false);
                    }
                  },
                  child: Text(_posting ? '发送中…' : '发布',
                      style: TextStyle(fontSize: sc(13, k))),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _visChip(String label, String v, StateSetter setSheet, double k) {
    final on = _visibility == v;
    return GestureDetector(
      onTap: () {
        setState(() => _visibility = v);
        setSheet(() {});
      },
      child: Container(
        padding: EdgeInsets.symmetric(
            horizontal: sc(9, k), vertical: sc(5, k)),
        decoration: BoxDecoration(
          color: on
              ? SColors.gold.withValues(alpha: 0.16)
              : Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color: on ? SColors.gold : Colors.white.withValues(alpha: 0.10)),
        ),
        child: Text(label,
            style: TextStyle(
                fontSize: sc(10, k),
                color: on ? SColors.gold : SColors.muted)),
      ),
    );
  }

  void _toast(String s) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s), duration: const Duration(seconds: 2)));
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
                  style: TextStyle(fontSize: sc(10, k), color: SColors.muted)),
            ],
          ),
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
                            : Colors.white.withValues(alpha: 0.10)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Expanded(
                            child: Text(m['title']?.toString() ?? '',
                                style: TextStyle(fontSize: sc(11.5, k)))),
                        Text('$votes',
                            style: TextStyle(
                                fontSize: sc(10, k), color: SColors.gold)),
                      ]),
                      SizedBox(height: sc(5, k)),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: pct,
                          minHeight: 4,
                          backgroundColor: SColors.goldDim.withValues(alpha: 0.3),
                          valueColor: AlwaysStoppedAnimation(SColors.gold),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _nominateCtrl,
                maxLength: 40,
                decoration: const InputDecoration(
                    hintText: '提名一个你关心的话题',
                    counterText: '',
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 10, vertical: 8)),
              ),
            ),
            SizedBox(width: sc(8, k)),
            TextButton(
                onPressed: _nominate,
                child: Text('提名 +3',
                    style: TextStyle(color: SColors.gold))),
          ]),
        ],
      ),
    );
  }

  Widget _tabs(double k) => Row(
        children: [
          _tabChip('全部', 'all', k),
          SizedBox(width: sc(7, k)),
          _tabChip('好友', 'friends', k),
          SizedBox(width: sc(7, k)),
          _tabChip('小圈子', 'circle', k),
        ],
      );

  Widget _tabChip(String label, String v, double k) {
    final on = _tab == v;
    return GestureDetector(
      onTap: () => _switchTab(v),
      child: Container(
        padding: EdgeInsets.symmetric(
            horizontal: sc(13, k), vertical: sc(6, k)),
        decoration: BoxDecoration(
          color: on
              ? SColors.gold.withValues(alpha: 0.16)
              : Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(label,
            style: TextStyle(
                fontSize: sc(11, k),
                color: on ? SColors.gold : SColors.muted,
                fontWeight: on ? FontWeight.w700 : FontWeight.w400)),
      ),
    );
  }

  String _shortTime(String ts) {
    if (ts.length >= 16) return ts.substring(5, 16).replaceFirst('T', ' ');
    return ts;
  }

  Widget _postCard(Map<String, dynamic> p, double k) {
    final id = p['id']?.toString() ?? '';
    final avatar = p['avatar']?.toString() ?? '';
    final nick = p['nickname']?.toString() ?? '伙伴';
    final body = p['body']?.toString() ?? '';
    final topic = p['topic']?.toString() ?? '';
    final image = p['image_url']?.toString() ?? '';
    final open = _openComments.contains(id);
    final list = _comments[id] ?? [];
    final commentCtrl = TextEditingController();

    return GlassBox(
      radius: sc(18, k),
      padding: EdgeInsets.all(sc(15, k)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: sc(17, k),
                backgroundColor: SColors.gold.withValues(alpha: 0.16),
                child: Text(avatar.isNotEmpty ? avatar : '🌠',
                    style: TextStyle(fontSize: sc(16, k))),
              ),
              SizedBox(width: sc(10, k)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(nick,
                        style: TextStyle(
                            fontSize: sc(12.5, k),
                            fontWeight: FontWeight.w700,
                            color: SColors.gold)),
                    Text(_shortTime(p['created_at']?.toString() ?? ''),
                        style: TextStyle(
                            fontSize: sc(9.5, k), color: SColors.muted)),
                  ],
                ),
              ),
              if (topic.isNotEmpty)
                Container(
                  padding: EdgeInsets.symmetric(
                      horizontal: sc(8, k), vertical: sc(3, k)),
                  decoration: BoxDecoration(
                    color: SColors.gold.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text('#$topic',
                      style: TextStyle(
                          fontSize: sc(10, k), color: SColors.gold)),
                ),
            ],
          ),
          if (body.isNotEmpty) ...[
            SizedBox(height: sc(10, k)),
            Text(body,
                style: TextStyle(fontSize: sc(13.5, k), height: 1.5)),
          ],
          if (image.isNotEmpty) ...[
            SizedBox(height: sc(10, k)),
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.network(image,
                  width: double.infinity,
                  height: sc(190, k),
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Container(
                        height: sc(80, k),
                        color: Colors.white.withValues(alpha: 0.05),
                        alignment: Alignment.center,
                        child: Text('图片暂时加载不出来',
                            style: TextStyle(
                                fontSize: sc(10.5, k),
                                color: SColors.muted)),
                      )),
            ),
          ],
          SizedBox(height: sc(10, k)),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _action(Icons.favorite_border, '${p['like_count'] ?? 0}',
                  p['my_like'] == true, () => _like(p), k),
              _action(Icons.mode_comment_outlined,
                  '${p['comment_count'] ?? 0}', open,
                  () => _toggleComments(p), k),
              _action(Icons.auto_awesome_outlined,
                  '${p['same_count'] ?? 0}', p['my_same'] == true,
                  () => _same(p), k),
              _action(Icons.bookmark_border, p['saved'] == true ? '已收' : '收藏',
                  p['saved'] == true, () => _save(p), k),
            ],
          ),
          if (open) ...[
            SizedBox(height: sc(10, k)),
            ...list.map((c) => Padding(
                  padding: EdgeInsets.only(bottom: sc(5, k)),
                  child: RichText(
                    text: TextSpan(
                      style: TextStyle(
                          fontSize: sc(11, k), color: SColors.cream),
                      children: [
                        TextSpan(
                            text: '${c['nickname'] ?? '伙伴'}：',
                            style: TextStyle(
                                color: SColors.gold,
                                fontWeight: FontWeight.w600)),
                        TextSpan(text: c['body']?.toString() ?? ''),
                      ],
                    ),
                  ),
                )),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: commentCtrl,
                  decoration: const InputDecoration(
                      hintText: '说一句…',
                      contentPadding:
                          EdgeInsets.symmetric(horizontal: 10, vertical: 7)),
                ),
              ),
              SizedBox(width: sc(6, k)),
              TextButton(
                onPressed: () {
                  final v = commentCtrl.text;
                  commentCtrl.clear();
                  _comment(p, v);
                },
                child: Text('发送',
                    style: TextStyle(
                        fontSize: sc(11, k), color: SColors.gold)),
              ),
            ]),
          ],
        ],
      ),
    );
  }

  Widget _action(IconData icon, String label, bool active,
      VoidCallback onTap, double k) {
    return GestureDetector(
      onTap: onTap,
      child: Row(children: [
        Icon(icon,
            size: sc(15, k),
            color: active ? SColors.gold : SColors.muted),
        SizedBox(width: sc(4, k)),
        Text(label,
            style: TextStyle(
                fontSize: sc(10.5, k),
                color: active ? SColors.gold : SColors.muted)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final k = widget.state.uiScale;
    return RefreshIndicator(
      color: SColors.gold,
      onRefresh: _load,
      child: ListView(
        padding: EdgeInsets.fromLTRB(sc(18, k), sc(24, k), sc(18, k), 120),
        children: [
          Row(children: [
            Expanded(
                child: Text('动态',
                    style: brushStyle(
                        fontSize: sc(26, k), letterSpacing: 4))),
            Text('流星圈',
                style: TextStyle(fontSize: sc(11, k), color: SColors.muted)),
          ]),
          SizedBox(height: sc(16, k)),

          // 运营话题位
          GlassBox(
            tint: SColors.gold,
            padding: EdgeInsets.all(sc(16, k)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('本周主线',
                    style: TextStyle(fontSize: sc(11, k), color: SColors.gold)),
                SizedBox(height: sc(7, k)),
                Text(_topic.isEmpty ? _fallbackTopic : _topic,
                    style: TextStyle(
                        fontSize: sc(16, k),
                        height: 1.45,
                        fontWeight: FontWeight.w700)),
                SizedBox(height: sc(5, k)),
                Text(_topicSub.isEmpty ? _fallbackSub : _topicSub,
                    style: TextStyle(
                        fontSize: sc(10.5, k), color: SColors.muted)),
              ],
            ),
          ),
          SizedBox(height: sc(12, k)),

          // 发布框：学 QQ 动态，一眼能发
          GestureDetector(
            onTap: _composeSheet,
            child: GlassBox(
              padding: EdgeInsets.symmetric(
                  horizontal: sc(14, k), vertical: sc(13, k)),
              child: Row(children: [
                CircleAvatar(
                  radius: sc(15, k),
                  backgroundColor: SColors.gold.withValues(alpha: 0.16),
                  child: Text(widget.state.avatarEmoji,
                      style: TextStyle(fontSize: sc(14, k))),
                ),
                SizedBox(width: sc(10, k)),
                Expanded(
                    child: Text('此刻想说点什么…',
                        style: TextStyle(
                            fontSize: sc(12, k), color: SColors.muted))),
                Icon(Icons.image_outlined,
                    size: sc(18, k), color: SColors.gold),
                SizedBox(width: sc(10, k)),
                Icon(Icons.edit_outlined,
                    size: sc(18, k), color: SColors.gold),
              ]),
            ),
          ),
          SizedBox(height: sc(12, k)),
          _tabs(k),
          SizedBox(height: sc(12, k)),
          _pollCard(k),
          SizedBox(height: sc(12, k)),

          GlassBox(
            padding: EdgeInsets.symmetric(
                horizontal: sc(16, k), vertical: sc(12, k)),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => Scaffold(
                    body: GlassBackground(
                        child: PulsePage(state: widget.state))))),
            child: Row(children: [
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
                  ])),
              Icon(Icons.chevron_right,
                  size: sc(18, k), color: SColors.muted),
            ]),
          ),
          SizedBox(height: sc(18, k)),

          if (_busy)
            Padding(
                padding: EdgeInsets.all(sc(30, k)),
                child: const Center(child: CircularProgressIndicator()))
          else if (_error != null)
            GlassBox(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(_error!,
                  style: TextStyle(
                      fontSize: sc(12, k), color: SColors.danger)),
              SizedBox(height: sc(10, k)),
              TextButton(onPressed: _load, child: const Text('再试一次')),
            ]))
          else if (_items.isEmpty)
            GlassBox(
                child: Text('这里还空着，发第一条动态吧',
                    style: TextStyle(
                        fontSize: sc(13, k), color: SColors.muted)))
          else
            Text('大家在聊',
                style: TextStyle(fontSize: sc(14, k), color: SColors.muted)),
          if (!_busy && _error == null && _items.isNotEmpty)
            SizedBox(height: sc(10, k)),
          ..._items.map((p) => Padding(
                padding: EdgeInsets.only(bottom: sc(10, k)),
                child: _postCard(p, k),
              )),
        ],
      ),
    );
  }
}
