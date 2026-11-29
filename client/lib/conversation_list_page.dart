import 'dart:async';
import 'package:flutter/material.dart';
import 'api.dart';
import 'state.dart';
import 'theme.dart';
import 'glass.dart';
import 'scale.dart';
import 'chat_page.dart';

class ConversationListPage extends StatefulWidget {
  final AppState state;
  const ConversationListPage({super.key, required this.state});

  @override
  State<ConversationListPage> createState() => _ConversationListPageState();
}

class _ConversationListPageState extends State<ConversationListPage> {
  List<Map<String, dynamic>> _items = [];
  bool _busy = true;
  String? _error;
  StreamSubscription<Map<String, dynamic>>? _sub;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = widget.state.socket.stream.listen((m) {
      final t = m['t']?.toString();
      if (t == 'msg' || t == 'read' || t == 'recall' ||
          t == 'members_changed' || t == 'online') {
        _load();
      }
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await widget.state.api.get('/conversations');
      final list = r is List ? r : (r['items'] as List? ?? []);
      if (!mounted) return;
      setState(() {
        _items = list.cast<Map<String, dynamic>>();
        _busy = false;
        _error = null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() {
        _error = e.message;
        _busy = false;
      });
    } on NetException catch (e) {
      if (mounted) setState(() {
        _error = e.message;
        _busy = false;
      });
    }
  }

  Future<void> _open(Map<String, dynamic> c) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChatPage(
          state: widget.state,
          convId: c['id'].toString(),
          title: c['title']?.toString() ?? '聊天',
          type: c['type']?.toString() ?? 'group',
        ),
      ),
    );
    _load();
  }

  void _newConversationSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: SColors.bgSoft,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (_) => _NewConversationSheet(
        state: widget.state,
        onCreated: (conv) {
          Navigator.of(context).pop();
          _open(conv);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final k = widget.state.uiScale;
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: Text('聊天',
            style: TextStyle(
                fontSize: sc(19, k), fontWeight: FontWeight.w700)),
        actions: [
          IconButton(
            onPressed: _newConversationSheet,
            icon: Icon(Icons.add_comment_outlined,
                size: sc(20, k), color: SColors.gold),
          ),
          SizedBox(width: sc(6, k)),
        ],
      ),
      body: RefreshIndicator(
        color: SColors.gold,
        onRefresh: _load,
        child: _busy
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? ListView(
                    children: [
                      SizedBox(height: sc(60, k)),
                      Center(
                        child: GlassBox(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(_error!,
                                  style: TextStyle(
                                      fontSize: sc(12, k),
                                      color: SColors.danger)),
                              SizedBox(height: sc(10, k)),
                              TextButton(
                                  onPressed: _load,
                                  child: const Text('再试一次')),
                            ],
                          ),
                        ),
                      ),
                    ],
                  )
                : _items.isEmpty
                    ? ListView(
                        children: [
                          SizedBox(height: sc(80, k)),
                          Center(
                            child: Text('还没有会话，点右上角 + 找人聊聊',
                                style: TextStyle(
                                    fontSize: sc(12.5, k),
                                    color: SColors.muted)),
                          ),
                        ],
                      )
                    : ListView.separated(
                        padding: EdgeInsets.fromLTRB(
                            sc(14, k), sc(6, k), sc(14, k), 110),
                        itemCount: _items.length,
                        separatorBuilder: (_, __) =>
                            SizedBox(height: sc(8, k)),
                        itemBuilder: (_, i) {
                          final c = _items[i];
                          final unread =
                              (c['unread'] is num) ? (c['unread'] as num).toInt() : 0;
                          final isGroup = c['type']?.toString() == 'group';
                          final preview = c['preview']?.toString() ?? '';
                          final lastType = c['last_type']?.toString() ?? 'text';
                          return GlassBox(
                            radius: sc(16, k),
                            padding: EdgeInsets.symmetric(
                                horizontal: sc(14, k), vertical: sc(12, k)),
                            onTap: () => _open(c),
                            child: Row(
                              children: [
                                CircleAvatar(
                                  radius: sc(24, k),
                                  backgroundColor:
                                      SColors.gold.withValues(alpha: 0.14),
                                  child: Icon(
                                    isGroup
                                        ? Icons.groups_outlined
                                        : Icons.person_outline,
                                    color: SColors.gold,
                                    size: sc(21, k),
                                  ),
                                ),
                                SizedBox(width: sc(12, k)),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        c['title']?.toString() ?? '聊天',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            fontSize: sc(14, k),
                                            fontWeight: FontWeight.w600),
                                      ),
                                      SizedBox(height: sc(4, k)),
                                      Text(
                                        preview.isEmpty
                                            ? (isGroup ? '群聊' : '打个招呼吧')
                                            : _typePrefix(lastType) + preview,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            fontSize: sc(11, k),
                                            color: SColors.muted),
                                      ),
                                    ],
                                  ),
                                ),
                                if (unread > 0)
                                  Container(
                                    padding: EdgeInsets.symmetric(
                                        horizontal: sc(7, k),
                                        vertical: sc(3, k)),
                                    decoration: BoxDecoration(
                                      color: SColors.gold,
                                      borderRadius:
                                          BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      unread > 99 ? '99+' : '$unread',
                                      style: TextStyle(
                                          fontSize: sc(10, k),
                                          color: SColors.bg,
                                          fontWeight: FontWeight.w700),
                                    ),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
      ),
    );
  }

  String _typePrefix(String t) => switch (t) {
        'image' => '[图片] ',
        'voice' => '[语音] ',
        'file' => '[文件] ',
        _ => '',
      };
}

class _NewConversationSheet extends StatefulWidget {
  final AppState state;
  final ValueChanged<Map<String, dynamic>> onCreated;
  const _NewConversationSheet({
    required this.state,
    required this.onCreated,
  });

  @override
  State<_NewConversationSheet> createState() =>
      _NewConversationSheetState();
}

class _NewConversationSheetState extends State<_NewConversationSheet> {
  final _q = TextEditingController();
  final _groupName = TextEditingController();
  List<Map<String, dynamic>> _results = [];
  final Set<String> _picked = {};
  bool _groupMode = false;
  bool _busy = false;
  String? _error;

  Future<void> _search(String v) async {
    if (v.trim().isEmpty) {
      setState(() => _results = []);
      return;
    }
    try {
      final r = await widget.state.api
          .get('/users/search?q=${Uri.encodeComponent(v.trim())}');
      final list = r is List ? r : (r['items'] as List? ?? []);
      if (!mounted) return;
      setState(() => _results = list.cast<Map<String, dynamic>>());
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on NetException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _create() async {
    if (_groupMode && _picked.isEmpty) {
      setState(() => _error = '先选几个人');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final body = _groupMode
          ? {
              'type': 'group',
              'title': _groupName.text.trim().isEmpty
                  ? '新群聊'
                  : _groupName.text.trim(),
              'member_ids': _picked.toList(),
            }
          : {
              'type': 'direct',
              'peer_id': _picked.first,
            };
      final r = await widget.state.api.post('/conversations', body)
          as Map<String, dynamic>;
      widget.onCreated({
        'id': r['id'],
        'title': r['title'] ?? (_groupMode ? '新群聊' : '私聊'),
        'type': _groupMode ? 'group' : 'direct',
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on NetException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final k = widget.state.uiScale;
    return Padding(
      padding: EdgeInsets.fromLTRB(
          sc(18, k), sc(18, k), sc(18, k),
          MediaQuery.of(context).viewInsets.bottom + sc(18, k)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('找人聊聊',
                  style: TextStyle(
                      fontSize: sc(16, k),
                      fontWeight: FontWeight.w700,
                      color: SColors.gold)),
              const Spacer(),
              TextButton(
                onPressed: () =>
                    setState(() => _groupMode = !_groupMode),
                child: Text(_groupMode ? '改为私聊' : '建个群',
                    style: TextStyle(
                        fontSize: sc(12, k), color: SColors.gold)),
              ),
            ],
          ),
          if (_groupMode) ...[
            SizedBox(height: sc(8, k)),
            TextField(
              controller: _groupName,
              decoration: const InputDecoration(hintText: '群名（选填）'),
            ),
          ],
          SizedBox(height: sc(10, k)),
          TextField(
            controller: _q,
            onChanged: (v) => _search(v),
            decoration: const InputDecoration(
              hintText: '搜流星号或昵称',
              prefixIcon: Icon(Icons.search, size: 19),
            ),
          ),
          SizedBox(height: sc(10, k)),
          if (_error != null)
            Text(_error!,
                style: TextStyle(
                    fontSize: sc(11, k), color: SColors.danger)),
          ConstrainedBox(
            constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height * 0.34),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: _results.length,
              itemBuilder: (_, i) {
                final u = _results[i];
                final id = u['id']?.toString() ?? '';
                final on = _picked.contains(id);
                return ListTile(
                  dense: true,
                  leading: Icon(Icons.person_outline,
                      size: sc(19, k), color: SColors.gold),
                  title: Text(u['nickname']?.toString() ?? '伙伴',
                      style: TextStyle(fontSize: sc(13, k))),
                  subtitle: Text(u['starven_id']?.toString() ?? '',
                      style: TextStyle(
                          fontSize: sc(10.5, k), color: SColors.muted)),
                  trailing: _groupMode
                      ? Checkbox(
                          value: on,
                          activeColor: SColors.gold,
                          onChanged: (_) => setState(() {
                            if (on) {
                              _picked.remove(id);
                            } else {
                              _picked.add(id);
                            }
                          }),
                        )
                      : (on
                          ? Icon(Icons.check,
                              size: sc(18, k), color: SColors.gold)
                          : null),
                  onTap: () => setState(() {
                    if (_groupMode) {
                      if (on) {
                        _picked.remove(id);
                      } else {
                        _picked.add(id);
                      }
                    } else {
                      _picked
                        ..clear()
                        ..add(id);
                    }
                  }),
                );
              },
            ),
          ),
          SizedBox(height: sc(10, k)),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: SColors.gold,
                foregroundColor: SColors.bg,
                padding: EdgeInsets.symmetric(vertical: sc(12, k))),
            onPressed: _busy || _picked.isEmpty ? null : _create,
            child: Text(
              _busy ? '创建中…' : (_groupMode ? '建群 (${_picked.length})' : '开始私聊'),
              style: TextStyle(fontSize: sc(13, k)),
            ),
          ),
        ],
      ),
    );
  }
}
