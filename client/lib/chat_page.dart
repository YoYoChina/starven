import 'dart:async';
import 'package:flutter/material.dart';
import 'api.dart';
import 'state.dart';
import 'theme.dart';
import 'glass.dart';
import 'brand.dart';
import 'scale.dart';

class ChatPage extends StatefulWidget {
  final AppState state;
  const ChatPage({super.key, required this.state});

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  String? _convId;
  String _title = kBrandCircle;
  final List<Map<String, dynamic>> _msgs = [];
  final _ctrl = TextEditingController();
  final _scroll = ScrollController();
  StreamSubscription<Map<String, dynamic>>? _sub;
  bool _offline = false;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _init();
    _sub = widget.state.socket.stream.listen((m) {
      if (!mounted) return;
      final t = m['t']?.toString();
      if (t == 'offline') {
        setState(() => _offline = true);
      } else if (t == 'online') {
        setState(() => _offline = false);
        // 断线期间可能漏了消息，回来重新拉一次历史，不重进 App
        if (_convId != null) _refreshHistory(_convId!);
      } else if (t == 'msg' && m['conv_id']?.toString() == _convId) {
        _appendIfMissing(m);
      }
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    await _loadConversations();
  }

  Future<void> _loadConversations() async {
    try {
      final list = await widget.state.api.get('/conversations');
      final items = list is List ? list : (list['items'] as List? ?? []);
      if (items.isEmpty) return;
      final c = items.first as Map<String, dynamic>;
      final id = c['id'].toString();
      if (!mounted) return;
      setState(() {
        _convId = id;
        _title = c['title']?.toString() ?? _title;
      });
      await _refreshHistory(id);
    } on ApiException catch (_) {
      // 会话还没建好时静默，等后端 seed
    } on NetException catch (_) {}
  }

  Future<void> _refreshHistory(String id) async {
    try {
      final history = await widget.state.api.get('/conversations/$id/messages');
      final hs = history is List ? history : (history['items'] as List? ?? []);
      if (!mounted) return;
      setState(() {
        _msgs
          ..clear()
          ..addAll(hs.cast<Map<String, dynamic>>());
        _loaded = true;
      });
      _jump();
    } on ApiException catch (_) {
    } on NetException catch (_) {}
  }

  void _appendIfMissing(Map<String, dynamic> m) {
    final seq = m['seq']?.toString();
    if (seq != null && _msgs.any((x) => x['seq']?.toString() == seq)) return;
    setState(() => _msgs.add(m));
    _jump();
  }

  void _jump() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent + 80,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _send() {
    final text = _ctrl.text.trim();
    if (text.isEmpty || _convId == null) return;
    final ok = widget.state.socket.send({
      't': 'msg',
      'conv_id': _convId,
      'content': text,
    });
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('正在重连，消息暂未发出，连上后请再发一次'),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }
    _ctrl.clear();
  }

  @override
  Widget build(BuildContext context) {
    final k = widget.state.uiScale;
    final s = widget.state;
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(sc(18, k), sc(20, k), sc(18, k), sc(6, k)),
          child: Row(
            children: [
              Icon(Icons.forum_outlined,
                  color: SColors.gold, size: sc(19, k)),
              SizedBox(width: sc(10, k)),
              Text(_title,
                  style: TextStyle(
                      fontSize: sc(19, k), fontWeight: FontWeight.w700)),
              const Spacer(),
              if (_offline)
                Text('重连中…',
                    style: TextStyle(
                        fontSize: sc(11, k), color: SColors.danger)),
            ],
          ),
        ),
        Expanded(
          child: _msgs.isEmpty
              ? Center(
                  child: Text(
                    _loaded ? '还没有消息，说点什么吧' : '正在加载会话…',
                    style: TextStyle(
                        color: SColors.muted, fontSize: sc(12.5, k)),
                  ),
                )
              : ListView.builder(
                  controller: _scroll,
                  padding:
                      EdgeInsets.fromLTRB(sc(18, k), sc(12, k), sc(18, k), sc(12, k)),
                  itemCount: _msgs.length,
                  itemBuilder: (_, i) {
                    final m = _msgs[i];
                    final mine = m['sender']?.toString() == s.userId;
                    final rawName = m['sender_name']?.toString() ?? '';
                    // 每条消息都显示昵称，自己那条标「我 ·」
                    final name = rawName.isNotEmpty
                        ? (mine ? '我 · $rawName' : rawName)
                        : (mine ? '我 · ${s.nickname ?? '我'}' : '伙伴');
                    return Align(
                      alignment: mine
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      child: Container(
                        margin: EdgeInsets.only(bottom: sc(10, k)),
                        constraints: BoxConstraints(
                            maxWidth:
                                MediaQuery.of(context).size.width * 0.76),
                        child: GlassBox(
                          radius: sc(18, k),
                          blur: 12,
                          tint: mine ? SColors.gold : null,
                          padding: EdgeInsets.symmetric(
                              horizontal: sc(14, k), vertical: sc(10, k)),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                style: TextStyle(
                                    fontSize: sc(10.5, k),
                                    color: mine
                                        ? SColors.bg
                                        : SColors.gold,
                                    fontWeight: FontWeight.w600),
                              ),
                              SizedBox(height: sc(3, k)),
                              Text(
                                m['content']?.toString() ?? '',
                                style: TextStyle(
                                    fontSize: sc(13.5, k), height: 1.4),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(sc(14, k), sc(6, k), sc(14, k), sc(8, k)),
          child: GlassBox(
            radius: sc(20, k),
            padding: EdgeInsets.symmetric(
                horizontal: sc(8, k), vertical: sc(3, k)),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _ctrl,
                    onSubmitted: (_) => _send(),
                    decoration: const InputDecoration(
                      hintText: '发条消息…',
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      fillColor: Colors.transparent,
                      contentPadding: EdgeInsets.symmetric(horizontal: 12),
                    ),
                  ),
                ),
                IconButton(
                  onPressed: _send,
                  icon: Icon(Icons.send_rounded,
                      size: sc(20, k), color: SColors.gold),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
