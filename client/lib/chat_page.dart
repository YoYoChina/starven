import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:record/record.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';
import 'api.dart';
import 'state.dart';
import 'theme.dart';
import 'glass.dart';
import 'scale.dart';
import 'media_upload.dart';
import 'emoji_panel.dart';
import 'file_stream.dart';
import 'call_page.dart';

class ChatPage extends StatefulWidget {
  final AppState state;
  final String convId;
  final String title;
  final String type; // direct | group
  const ChatPage({
    super.key,
    required this.state,
    required this.convId,
    required this.title,
    this.type = 'group',
  });

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final List<Map<String, dynamic>> _msgs = [];
  final _ctrl = TextEditingController();
  final _scroll = ScrollController();
  StreamSubscription<Map<String, dynamic>>? _sub;
  Timer? _tick;

  late final MediaUploader _uploader;
  late final LiveFileTransfer _transfer;
  late final IncomingFiles _incoming;
  final AudioRecorder _recorder = AudioRecorder();
  final AudioPlayer _player = AudioPlayer();

  bool _offline = false;
  bool _loaded = false;
  bool _emoji = false;
  bool _recording = false;
  bool _uploading = false;
  String? _error;
  int? _replyTo;
  Map<String, dynamic>? _replyPreview;
  List<Map<String, dynamic>> _icebreakers = [];
  bool _showIce = false;
  double _sendProgress = 0;
  String _sendState = '';

  @override
  void initState() {
    super.initState();
    _uploader = MediaUploader(widget.state.api);
    _transfer = LiveFileTransfer(widget.state.socket, widget.convId);
    _incoming = IncomingFiles(widget.state.socket, widget.convId);
    _refreshHistory();
    _markRead();
    _loadIcebreakers();
    _sub = widget.state.socket.stream.listen(_onFrame);
    // 分片不逐片刷新 UI，用低频 tick 更新进度条
    _tick = Timer.periodic(const Duration(milliseconds: 600), (_) {
      if (!mounted) return;
      if (_transfer.sending ||
          _incoming.items.any((x) => !x.done && !x.cancelled)) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _tick?.cancel();
    _ctrl.dispose();
    _scroll.dispose();
    _recorder.dispose();
    _player.dispose();
    super.dispose();
  }

  void _onFrame(Map<String, dynamic> m) {
    if (!mounted) return;
    final t = m['t']?.toString();
    if (t == 'offline') {
      setState(() => _offline = true);
      return;
    }
    if (t == 'online') {
      setState(() => _offline = false);
      _refreshHistory();
      return;
    }
    if (t == 'recall' && m['conv_id']?.toString() == widget.convId) {
      final seq = m['seq']?.toString();
      setState(() {
        for (final x in _msgs) {
          if (x['seq']?.toString() == seq) {
            x['recalled'] = true;
            x['payload'] = {'content': '消息已撤回'};
            x['content'] = '消息已撤回';
          }
        }
      });
      return;
    }
    if (t == 'msg' && m['conv_id']?.toString() == widget.convId) {
      _appendIfMissing(m);
      _markRead();
      return;
    }
    // 实时文件帧：交给传输层，不进消息列表、不落库
    if (t != null && t.startsWith('file_')) {
      final tid = m['transfer_id']?.toString() ?? '';
      if (t == 'file_paused' && tid.isNotEmpty) {
        _transfer.onPeerState(tid, true);
        setState(() => _sendState = '已暂停');
      } else if (t == 'file_resume' &&
          m['active'] == true &&
          tid.isNotEmpty) {
        _transfer.onPeerState(tid, false);
        setState(() => _sendState = '传输中');
      }
      _incoming.onFrame(m);
      if (t == 'file_open' || t == 'file_done' || t == 'file_cancel') {
        setState(() {});
      }
      return;
    }
  }

  Future<void> _refreshHistory() async {
    try {
      final history =
          await widget.state.api.get('/conversations/${widget.convId}/messages');
      final hs = history is List ? history : (history['items'] as List? ?? []);
      if (!mounted) return;
      setState(() {
        _msgs
          ..clear()
          ..addAll(hs.cast<Map<String, dynamic>>());
        _loaded = true;
      });
      _jump();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on NetException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _markRead() async {
    try {
      await widget.state.api.post('/conversations/${widget.convId}/read');
    } on ApiException catch (_) {}
  }

  Future<void> _loadIcebreakers() async {
    if (widget.type != 'direct') return;
    try {
      final r = await widget.state.api
          .get('/icebreakers?conv_id=${widget.convId}') as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _showIce = r['show'] == true && _msgs.isEmpty;
        _icebreakers =
            (r['cards'] as List? ?? []).cast<Map<String, dynamic>>();
      });
    } on ApiException catch (_) {}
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

  void _sendText([String? preset]) {
    final text = (preset ?? _ctrl.text).trim();
    if (text.isEmpty) return;
    final frame = <String, dynamic>{
      't': 'msg',
      'conv_id': widget.convId,
      'type': 'text',
      'content': text,
      if (_replyTo != null) 'reply_to': _replyTo,
    };
    if (!widget.state.socket.send(frame)) {
      _toast('正在重连，连上后再发一次');
      return;
    }
    _ctrl.clear();
    setState(() {
      _replyTo = null;
      _replyPreview = null;
      _emoji = false;
      _showIce = false;
    });
  }

  void _sendMedia(Map<String, dynamic> payload, String type) {
    final frame = <String, dynamic>{
      't': 'msg',
      'conv_id': widget.convId,
      'type': type,
      'payload': payload,
      if (_replyTo != null) 'reply_to': _replyTo,
    };
    if (!widget.state.socket.send(frame)) {
      _toast('正在重连，连上后再发一次');
      return;
    }
    setState(() {
      _replyTo = null;
      _replyPreview = null;
    });
  }

  void _toast(String s) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(s),
          duration: const Duration(seconds: 2)));

  // ── 图片 ────────────────────────────────────────────────
  Future<void> _pickImage(ImageSource src) async {
    try {
      final x = await ImagePicker().pickImage(
        source: src,
        maxWidth: 1600,
        imageQuality: 85,
      );
      if (x == null) return;
      final f = File(x.path);
      final size = await f.length();
      if (size > kMaxMediaBytes) {
        _toast('图片不能超过 5MB');
        return;
      }
      setState(() => _uploading = true);
      final fid = await _uploader.upload(f, widget.convId,
          mime: 'image/jpeg');
      _sendMedia({
        'file_id': fid,
        'size': size,
        'mime': 'image/jpeg',
        'name': f.uri.pathSegments.last,
        'content': '[图片]',
      }, 'image');
    } on ApiException catch (e) {
      _toast(e.message);
    } on NetException catch (e) {
      _toast(e.message);
    } catch (e) {
      _toast('选图失败：$e');
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  // ── 语音消息（按住说话）────────────────────────────────
  Future<void> _startRecord() async {
    try {
      if (!await _recorder.hasPermission()) {
        _toast('需要先允许录音权限');
        return;
      }
      final dir = await getTemporaryDirectory();
      final path =
          '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _recorder.start(
        RecordConfig(encoder: AudioEncoder.aacLc),
        path: path,
      );
      if (mounted) setState(() => _recording = true);
    } catch (e) {
      _toast('录音启动失败：$e');
    }
  }

  Future<void> _stopRecord() async {
    if (!_recording) return;
    try {
      final path = await _recorder.stop();
      if (mounted) setState(() {
        _recording = false;
        _uploading = true;
      });
      if (path == null) return;
      final f = File(path);
      final size = await f.length();
      if (size > kMaxMediaBytes) {
        _toast('语音不能超过 5MB');
        return;
      }
      final fid = await _uploader.upload(f, widget.convId,
          mime: 'audio/mp4');
      _sendMedia({
        'file_id': fid,
        'size': size,
        'mime': 'audio/mp4',
        'name': '语音消息',
        'duration': 0,
        'content': '[语音]',
      }, 'voice');
    } on ApiException catch (e) {
      _toast(e.message);
    } on NetException catch (e) {
      _toast(e.message);
    } catch (e) {
      _toast('语音发送失败：$e');
    } finally {
      if (mounted) setState(() {
        _recording = false;
        _uploading = false;
      });
    }
  }

  Future<void> _playVoice(String fileId) async {
    final u = await _uploader.downloadUrl(fileId);
    if (u == null) {
      _toast('语音链接已过期');
      return;
    }
    try {
      await _player.play(UrlSource(u));
    } catch (_) {
      _toast('播放失败');
    }
  }

  // ── 实时在线传文件 ─────────────────────────────────────
  Future<void> _pickLiveFile() async {
    final r = await FilePicker.platform.pickFiles();
    final path = r?.files.single.path;
    if (path == null) return;
    setState(() {
      _sendProgress = 0;
      _sendState = '传输中';
    });
    try {
      await _transfer.send(
        File(path),
        onProgress: (v) {
          if (mounted) setState(() => _sendProgress = v);
        },
        onState: (s) {
          if (mounted) setState(() => _sendState = s);
        },
      );
    } on NetException catch (e) {
      _toast(e.message);
      if (mounted) setState(() => _sendState = '已中断');
    } catch (e) {
      _toast('传输失败：$e');
      if (mounted) setState(() => _sendState = '已中断');
    }
  }

  // ── 语音通话 ───────────────────────────────────────────
  Future<void> _startCall() async {
    try {
      final r = await widget.state.api.post('/calls', {
        'conv_id': widget.convId,
        'kind': widget.type == 'group' ? 'group' : 'voice',
      }) as Map<String, dynamic>;
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => CallPage(
            state: widget.state,
            convId: widget.convId,
            roomId: r['room_id'].toString(),
            kind: widget.type == 'group' ? 'group' : 'voice',
          ),
        ),
      );
    } on ApiException catch (e) {
      _toast(e.message);
    } on NetException catch (e) {
      _toast(e.message);
    }
  }

  void _attachmentSheet() {
    final k = widget.state.uiScale;
    showModalBottomSheet(
      context: context,
      backgroundColor: SColors.bgSoft,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: EdgeInsets.all(sc(18, k)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _sheetItem(sheetCtx, k, Icons.photo_library_outlined,
                  '发图片（≤5MB）', () => _pickImage(ImageSource.gallery)),
              _sheetItem(sheetCtx, k, Icons.photo_camera_outlined, '拍一张',
                  () => _pickImage(ImageSource.camera)),
              _sheetItem(sheetCtx, k, Icons.bolt_outlined,
                  '实时传文件（不占服务器）', _pickLiveFile),
              _sheetItem(sheetCtx, k, Icons.call_outlined,
                  widget.type == 'group' ? '发起多人语音' : '语音通话',
                  _startCall),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sheetItem(BuildContext sheetCtx, double k, IconData icon,
      String label, Future<void> Function() onTap) {
    return ListTile(
      leading: Icon(icon, size: sc(20, k), color: SColors.gold),
      title: Text(label, style: TextStyle(fontSize: sc(13, k))),
      onTap: () async {
        Navigator.of(sheetCtx).pop();
        await onTap();
      },
    );
  }

  void _onLongPress(Map<String, dynamic> m) {
    final mine = m['sender']?.toString() == widget.state.userId;
    final k = widget.state.uiScale;
    showModalBottomSheet(
      context: context,
      backgroundColor: SColors.bgSoft,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.reply, size: sc(19, k)),
              title: Text('引用回复', style: TextStyle(fontSize: sc(13, k))),
              onTap: () {
                Navigator.of(context).pop();
                setState(() {
                  _replyTo = (m['seq'] is num)
                      ? (m['seq'] as num).toInt()
                      : int.tryParse(m['seq']?.toString() ?? '');
                  _replyPreview = m;
                });
              },
            ),
            if (mine)
              ListTile(
                leading: Icon(Icons.undo, size: sc(19, k),
                    color: SColors.danger),
                title: Text('撤回', style: TextStyle(fontSize: sc(13, k))),
                onTap: () async {
                  Navigator.of(context).pop();
                  try {
                    await widget.state.api.post('/messages/recall', {
                      'conv_id': widget.convId,
                      'seq': m['seq'],
                    });
                  } on ApiException catch (e) {
                    _toast(e.message);
                  }
                },
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final k = widget.state.uiScale;
    final s = widget.state;
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, size: 18),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Column(
          children: [
            Text(widget.title,
                style: TextStyle(
                    fontSize: sc(15, k), fontWeight: FontWeight.w700)),
            if (_offline)
              Text('重连中…',
                  style: TextStyle(
                      fontSize: sc(10, k), color: SColors.danger)),
          ],
        ),
        actions: [
          IconButton(
            onPressed: _startCall,
            icon: Icon(Icons.call_outlined,
                size: sc(19, k), color: SColors.gold),
          ),
          SizedBox(width: sc(6, k)),
        ],
      ),
      body: Column(
        children: [
          if (_uploading)
            LinearProgressIndicator(
                minHeight: 2, color: SColors.gold),
          Expanded(
            child: _msgs.isEmpty
                ? _emptyView(k)
                : ListView.builder(
                    controller: _scroll,
                    padding: EdgeInsets.fromLTRB(
                        sc(14, k), sc(10, k), sc(14, k), sc(10, k)),
                    itemCount: _msgs.length,
                    itemBuilder: (_, i) => _bubble(_msgs[i], k),
                  ),
          ),
          _transferBanner(k),
          _incomingBanner(k),
          if (_replyPreview != null) _replyBar(k),
          if (_showIce && _icebreakers.isNotEmpty) _iceBar(k),
          if (_error != null)
            Padding(
              padding: EdgeInsets.symmetric(horizontal: sc(16, k)),
              child: Text(_error!,
                  style: TextStyle(
                      fontSize: sc(11, k), color: SColors.danger)),
            ),
          if (_emoji)
            EmojiPanel(
              scale: k,
              onPick: (e) => _ctrl.text = _ctrl.text + e,
            ),
          _inputBar(k),
        ],
      ),
    );
  }

  Widget _emptyView(double k) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.waving_hand_outlined,
                size: sc(30, k), color: SColors.goldDim),
            SizedBox(height: sc(10, k)),
            Text(_loaded ? '还没有消息，说点什么吧' : '正在加载会话…',
                style: TextStyle(
                    fontSize: sc(12.5, k), color: SColors.muted)),
          ],
        ),
      );

  Widget _bubble(Map<String, dynamic> m, double k) {
    final s = widget.state;
    final mine = m['sender']?.toString() == s.userId;
    final rawName = m['sender_name']?.toString() ?? '';
    final name = rawName.isNotEmpty
        ? (mine ? '我 · $rawName' : rawName)
        : (mine ? '我 · ${s.nickname ?? '我'}' : '伙伴');
    final recalled = m['recalled'] == true;
    final type = m['type']?.toString() ?? 'text';
    final p = (m['payload'] is Map)
        ? (m['payload'] as Map).cast<String, dynamic>()
        : <String, dynamic>{};
    final content = m['content']?.toString() ?? p['content']?.toString() ?? '';
    final replyTo = m['reply_to'];

    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: recalled ? null : () => _onLongPress(m),
        child: Container(
          margin: EdgeInsets.only(bottom: sc(9, k)),
          constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.78),
          child: GlassBox(
            radius: sc(16, k),
            blur: 12,
            tint: mine ? SColors.gold : null,
            padding: EdgeInsets.symmetric(
                horizontal: sc(13, k), vertical: sc(9, k)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name,
                    style: TextStyle(
                        fontSize: sc(10, k),
                        color: mine ? SColors.bg : SColors.gold,
                        fontWeight: FontWeight.w600)),
                SizedBox(height: sc(3, k)),
                if (replyTo != null &&
                    replyTo != 0 &&
                    replyTo.toString() != '0') ...[
                  _quoted(replyTo, k, mine),
                  SizedBox(height: sc(4, k)),
                ],
                if (recalled)
                  Text('消息已撤回',
                      style: TextStyle(
                          fontSize: sc(12, k),
                          color: mine ? SColors.bg : SColors.muted,
                          fontStyle: FontStyle.italic))
                else if (type == 'image')
                  _imageBody(p, k)
                else if (type == 'voice')
                  _voiceBody(p, k, mine)
                else
                  Text(content,
                      style: TextStyle(
                          fontSize: sc(13.5, k), height: 1.4)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _quoted(dynamic seq, double k, bool mine) {
    Map<String, dynamic>? target;
    for (final x in _msgs) {
      if (x['seq']?.toString() == seq.toString()) {
        target = x;
        break;
      }
    }
    final text = target?['content']?.toString() ?? '一条消息';
    final nick = target?['sender_name']?.toString() ?? '伙伴';
    return Container(
      padding: EdgeInsets.symmetric(
          horizontal: sc(8, k), vertical: sc(5, k)),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text('$nick：$text',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
              fontSize: sc(10.5, k),
              color: mine ? SColors.bg : SColors.muted)),
    );
  }

  Widget _imageBody(Map<String, dynamic> p, double k) {
    final fid = p['file_id']?.toString() ?? '';
    return FutureBuilder<String?>(
      future: _uploader.downloadUrl(fid),
      builder: (_, snap) {
        if (!snap.hasData || snap.data == null) {
          return Container(
            height: sc(120, k),
            width: sc(160, k),
            alignment: Alignment.center,
            child: Text('图片加载中…',
                style: TextStyle(
                    fontSize: sc(11, k), color: SColors.muted)),
          );
        }
        return ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.network(
            snap.data!,
            width: sc(180, k),
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => Text('图片已过期',
                style: TextStyle(fontSize: sc(11, k))),
          ),
        );
      },
    );
  }

  Widget _voiceBody(Map<String, dynamic> p, double k, bool mine) {
    final fid = p['file_id']?.toString() ?? '';
    final sec = (p['duration'] is num) ? (p['duration'] as num).toInt() : 0;
    return GestureDetector(
      onTap: () => _playVoice(fid),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.play_circle_fill,
              size: sc(24, k),
              color: mine ? SColors.bg : SColors.gold),
          SizedBox(width: sc(6, k)),
          Text(sec > 0 ? '$sec″ 语音' : '语音消息',
              style: TextStyle(fontSize: sc(12.5, k))),
        ],
      ),
    );
  }

  Widget _replyBar(double k) => Container(
        padding: EdgeInsets.symmetric(
            horizontal: sc(14, k), vertical: sc(6, k)),
        color: SColors.bgSoft.withValues(alpha: 0.7),
        child: Row(
          children: [
            Icon(Icons.reply, size: sc(15, k), color: SColors.gold),
            SizedBox(width: sc(8, k)),
            Expanded(
              child: Text(
                '回复 ${_replyPreview?['sender_name']?.toString() ?? '伙伴'}：${_replyPreview?['content']?.toString() ?? ''}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: sc(11, k)),
              ),
            ),
            IconButton(
              onPressed: () => setState(() {
                _replyTo = null;
                _replyPreview = null;
              }),
              icon: Icon(Icons.close, size: sc(16, k)),
            ),
          ],
        ),
      );

  Widget _iceBar(double k) => Padding(
        padding: EdgeInsets.fromLTRB(sc(14, k), sc(4, k), sc(14, k), sc(4, k)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('不知道第一句说什么？点一张就好',
                style: TextStyle(
                    fontSize: sc(10.5, k), color: SColors.muted)),
            SizedBox(height: sc(6, k)),
            Wrap(
              spacing: 8,
              children: _icebreakers.map((c) => ActionChip(
                    label: Text(c['text']?.toString() ?? '',
                        style: TextStyle(fontSize: sc(11, k))),
                    backgroundColor: SColors.gold.withValues(alpha: 0.12),
                    onPressed: () => _sendText(c['text']?.toString()),
                  )).toList(),
            ),
          ],
        ),
      );

  Widget _transferBanner(double k) {
    if (!_transfer.sending && _sendState.isEmpty) return const SizedBox.shrink();
    final tid = _transfer.transferId ?? '';
    if (!_transfer.sending) {
      return GlassBox(
        radius: sc(14, k),
        padding: EdgeInsets.symmetric(
            horizontal: sc(12, k), vertical: sc(6, k)),
        child: Row(
          children: [
            Icon(Icons.bolt, size: sc(16, k), color: SColors.gold),
            SizedBox(width: sc(8, k)),
            Expanded(
              child: Text('实时传输 · $_sendState',
                  style: TextStyle(fontSize: sc(11, k))),
            ),
            IconButton(
              onPressed: () => setState(() {
                _sendState = '';
                _sendProgress = 0;
              }),
              icon: Icon(Icons.close, size: sc(15, k)),
            ),
          ],
        ),
      );
    }
    return GlassBox(
      radius: sc(14, k),
      padding: EdgeInsets.symmetric(
          horizontal: sc(12, k), vertical: sc(8, k)),
      child: Row(
        children: [
          Icon(Icons.bolt, size: sc(17, k), color: SColors.gold),
          SizedBox(width: sc(8, k)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('实时传输 · $_sendState',
                    style: TextStyle(fontSize: sc(11, k))),
                SizedBox(height: sc(4, k)),
                LinearProgressIndicator(
                  value: _sendProgress,
                  minHeight: 4,
                  color: SColors.gold,
                  backgroundColor: SColors.goldDim.withValues(alpha: 0.3),
                ),
              ],
            ),
          ),
          if (_transfer.paused)
            TextButton(
              onPressed: () => _transfer.resume(tid),
              child: Text('继续', style: TextStyle(fontSize: sc(11, k))),
            )
          else
            TextButton(
              onPressed: () => _transfer.pause(tid),
              child: Text('暂停', style: TextStyle(fontSize: sc(11, k))),
            ),
          TextButton(
            onPressed: () => _transfer.cancel(tid),
            child: Text('取消',
                style: TextStyle(
                    fontSize: sc(11, k), color: SColors.danger)),
          ),
        ],
      ),
    );
  }

  Widget _incomingBanner(double k) {
    final items = _incoming.items;
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(
      children: items.map((it) => GlassBox(
            radius: sc(14, k),
            padding: EdgeInsets.symmetric(
                horizontal: sc(12, k), vertical: sc(8, k)),
            child: Row(
              children: [
                Icon(Icons.downloading,
                    size: sc(17, k), color: SColors.gold),
                SizedBox(width: sc(8, k)),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(it.name,
                          maxLines: 1,
                          style: TextStyle(fontSize: sc(11, k))),
                      Text(
                        it.cancelled
                            ? '已取消'
                            : it.done
                                ? (it.savedPath != null
                                    ? '已存到手机：${it.savedPath}'
                                    : '接收完成')
                                : it.paused
                                    ? '已暂停'
                                    : '接收中 ${(it.progress * 100).toInt()}%',
                        style: TextStyle(
                            fontSize: sc(10, k), color: SColors.muted),
                      ),
                    ],
                  ),
                ),
                if (!it.done && !it.cancelled)
                  TextButton(
                    onPressed: () => it.paused
                        ? _incoming.resume(it.tid)
                        : _incoming.pause(it.tid),
                    child: Text(it.paused ? '继续' : '暂停',
                        style: TextStyle(fontSize: sc(11, k))),
                  ),
                if (it.done || it.cancelled)
                  IconButton(
                    onPressed: () => _incoming.clear(it.tid),
                    icon: Icon(Icons.close, size: sc(15, k)),
                  ),
              ],
            ),
          )).toList(),
    );
  }

  Widget _inputBar(double k) => Padding(
        padding: EdgeInsets.fromLTRB(
            sc(12, k), sc(5, k), sc(12, k), sc(8, k)),
        child: GlassBox(
          radius: sc(18, k),
          padding: EdgeInsets.symmetric(
              horizontal: sc(6, k), vertical: sc(3, k)),
          child: Row(
            children: [
              IconButton(
                onPressed: _attachmentSheet,
                icon: Icon(Icons.add_circle_outline,
                    size: sc(20, k), color: SColors.gold),
              ),
              IconButton(
                onPressed: () =>
                    setState(() => _emoji = !_emoji),
                icon: Icon(Icons.emoji_emotions_outlined,
                    size: sc(20, k), color: SColors.muted),
              ),
              Expanded(
                child: GestureDetector(
                  onLongPressStart: (_) => _startRecord(),
                  onLongPressEnd: (_) => _stopRecord(),
                  child: TextField(
                    controller: _ctrl,
                    onSubmitted: (_) => _sendText(),
                    decoration: InputDecoration(
                      hintText: _recording ? '松开发送语音…' : '发条消息…',
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      fillColor: Colors.transparent,
                      contentPadding:
                          const EdgeInsets.symmetric(horizontal: 8),
                    ),
                  ),
                ),
              ),
              IconButton(
                onPressed: () => _sendText(),
                icon: Icon(Icons.send_rounded,
                    size: sc(19, k), color: SColors.gold),
              ),
            ],
          ),
        ),
      );
}
