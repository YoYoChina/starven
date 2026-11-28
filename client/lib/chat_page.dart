import 'dart:async';
import 'package:flutter/material.dart';
import 'api.dart';
import 'state.dart';
import 'theme.dart';
import 'glass.dart';

class ChatPage extends StatefulWidget {
  final AppState state;
  const ChatPage({super.key, required this.state});

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  String? _convId;
  String _title = '星湾小圈';
  final List<Map<String, dynamic>> _msgs = [];
  final _ctrl = TextEditingController();
  final _scroll = ScrollController();
  StreamSubscription<Map<String, dynamic>>? _sub;
  bool _offline = false;

  @override
  void initState() {
    super.initState();
    _init();
    _sub = widget.state.socket.stream.listen((m) {
      if (!mounted) return;
      if (m['t'] == 'offline') {
        setState(() => _offline = true);
      } else if (m['t'] == 'msg' && m['conv_id']?.toString() == _convId) {
        setState(() => _msgs.add(m));
        _jump();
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
    try {
      final list = await widget.state.api.get('/conversations');
      final items = list is List ? list : (list['items'] as List? ?? []);
      if (items.isEmpty) return;
      final c = items.first as Map<String, dynamic>;
      final id = c['id'].toString();
      final history = await widget.state.api.get('/conversations/$id/messages');
      final hs = history is List ? history : (history['items'] as List? ?? []);
      if (!mounted) return;
      setState(() {
        _convId = id;
        _title = c['title']?.toString() ?? _title;
        _msgs.addAll(hs.cast<Map<String, dynamic>>());
      });
      _jump();
    } on ApiException catch (_) {
      // 会话还没建好时静默，等后端 seed
    }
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
    widget.state.socket.send({
      't': 'msg',
      'conv_id': _convId,
      'content': text,
    });
    _ctrl.clear();
  }

  @override
  Widget build(BuildContext context) {
    final me = widget.state.userId;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 20, 18, 6),
          child: Row(
            children: [
              const Icon(Icons.forum_outlined,
                  color: SColors.gold, size: 20),
              const SizedBox(width: 10),
              Text(_title,
                  style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.w700)),
              const Spacer(),
              if (_offline)
                const Text('重连中…',
                    style: TextStyle(fontSize: 11, color: SColors.danger)),
            ],
          ),
        ),
        Expanded(
          child: _msgs.isEmpty
              ? const Center(
                  child: Text('还没有消息，说点什么吧',
                      style: TextStyle(color: SColors.muted, fontSize: 13)),
                )
              : ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
                  itemCount: _msgs.length,
                  itemBuilder: (_, i) {
                    final m = _msgs[i];
                    final mine = m['sender']?.toString() == me;
                    return Align(
                      alignment: mine
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        constraints: BoxConstraints(
                            maxWidth:
                                MediaQuery.of(context).size.width * 0.72),
                        child: GlassBox(
                          radius: 18,
                          blur: 12,
                          tint: mine ? SColors.gold : null,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 11),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (!mine)
                                Text(
                                  m['sender_name']?.toString() ?? '伙伴',
                                  style: const TextStyle(
                                      fontSize: 11, color: SColors.gold),
                                ),
                              Text(
                                m['content']?.toString() ?? '',
                                style: const TextStyle(fontSize: 14, height: 1.4),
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
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
          child: GlassBox(
            radius: 20,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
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
                  icon: const Icon(Icons.send_rounded, color: SColors.gold),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
