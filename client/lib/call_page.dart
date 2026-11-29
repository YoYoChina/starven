import 'dart:async';
import 'package:flutter/material.dart';
import 'api.dart';
import 'state.dart';
import 'theme.dart';
import 'glass.dart';
import 'scale.dart';

/// 媒体传输层接口。第 2 批先把「房间 / 麦位 / 信令」跑通，
/// 第 5 批接 LiveKit / TRTC / 自建 WebRTC 时只需换一个实现类，
/// 房间逻辑和这页 UI 都不用动。
abstract class CallTransport {
  String get label;
  Future<void> start({
    required String roomId,
    required String selfId,
    required StarvenSocket socket,
  });
  Future<void> setMuted(bool muted);
  Future<void> stop();
}

/// 当前实现：只走信令，不采集也不发送音频。
/// 界面会如实显示「媒体层待接入」，不假装在通话。
class SignalingOnlyTransport implements CallTransport {
  bool _muted = false;
  @override
  String get label => '信令已连接 · 媒体层待接入';

  @override
  Future<void> start({
    required String roomId,
    required String selfId,
    required StarvenSocket socket,
  }) async {}

  @override
  Future<void> setMuted(bool muted) async {
    _muted = muted;
  }

  @override
  Future<void> stop() async {
    _muted = false;
  }
}

class CallPage extends StatefulWidget {
  final AppState state;
  final String convId;
  final String roomId;
  final String kind; // voice | group
  const CallPage({
    super.key,
    required this.state,
    required this.convId,
    required this.roomId,
    this.kind = 'voice',
  });

  @override
  State<CallPage> createState() => _CallPageState();
}

class _CallPageState extends State<CallPage> {
  final CallTransport _transport = SignalingOnlyTransport();
  final List<Map<String, dynamic>> _members = [];
  StreamSubscription<Map<String, dynamic>>? _sub;
  bool _muted = false;
  bool _ended = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _transport.start(
      roomId: widget.roomId,
      selfId: widget.state.userId ?? '',
      socket: widget.state.socket,
    );
    _join();
    _sub = widget.state.socket.stream.listen(_onFrame);
  }

  void _onFrame(Map<String, dynamic> m) {
    if (!mounted) return;
    final t = m['t']?.toString();
    if (m['room_id']?.toString() != widget.roomId) return;
    switch (t) {
      case 'call_joined':
        setState(() {
          if (!_members.any((x) =>
              x['user_id']?.toString() == m['user_id']?.toString())) {
            _members.add({
              'user_id': m['user_id'],
              'nickname': m['nickname'] ?? '伙伴',
              'muted': false,
            });
          }
        });
        break;
      case 'call_left':
        setState(() => _members.removeWhere(
            (x) => x['user_id']?.toString() == m['user_id']?.toString()));
        break;
      case 'call_mute':
        setState(() {
          for (final x in _members) {
            if (x['user_id']?.toString() == m['user_id']?.toString()) {
              x['muted'] = m['muted'] == true;
            }
          }
        });
        break;
      case 'call_ended':
        setState(() => _ended = true);
        break;
    }
  }

  Future<void> _join() async {
    try {
      await widget.state.api.post('/calls/${widget.roomId}/join');
      final r = await widget.state.api.get('/calls/${widget.roomId}')
          as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _members
          ..clear()
          ..addAll((r['members'] as List? ?? []).cast<Map<String, dynamic>>());
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on NetException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _toggleMute() async {
    final v = !_muted;
    setState(() => _muted = v);
    await _transport.setMuted(v);
    try {
      await widget.state.api.post('/calls/${widget.roomId}/mute', {'muted': v});
    } on ApiException catch (_) {}
    widget.state.socket.send({
      't': 'call_signal',
      'room_id': widget.roomId,
      'signal': {'kind': 'mute', 'muted': v},
    });
  }

  Future<void> _hangup() async {
    widget.state.socket.send({
      't': 'call_hangup',
      'room_id': widget.roomId,
    });
    try {
      await widget.state.api.post('/calls/${widget.roomId}/leave');
    } on ApiException catch (_) {}
    await _transport.stop();
    if (mounted) Navigator.of(context).maybePop();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _transport.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = widget.state.uiScale;
    final isGroup = widget.kind == 'group';
    return Scaffold(
      backgroundColor: SColors.bg,
      body: SafeArea(
        child: Padding(
          padding: EdgeInsets.all(sc(20, k)),
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  isGroup ? '多人语音房' : '语音通话',
                  style: TextStyle(
                      fontSize: sc(22, k),
                      fontWeight: FontWeight.w700,
                      color: SColors.gold),
                ),
              ),
              SizedBox(height: sc(6, k)),
              Text(_transport.label,
                  style: TextStyle(
                      fontSize: sc(11, k), color: SColors.muted)),
              if (_error != null)
                Padding(
                  padding: EdgeInsets.only(top: sc(8, k)),
                  child: Text(_error!,
                      style: TextStyle(
                          fontSize: sc(11, k), color: SColors.danger)),
                ),
              SizedBox(height: sc(28, k)),
              Expanded(
                child: _members.isEmpty
                    ? Center(
                        child: Text('等待伙伴进来…',
                            style: TextStyle(
                                fontSize: sc(13, k),
                                color: SColors.muted)),
                      )
                    : GridView.builder(
                        itemCount: _members.length,
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          mainAxisSpacing: 14,
                          crossAxisSpacing: 14,
                        ),
                        itemBuilder: (_, i) {
                          final m = _members[i];
                          final me = m['user_id']?.toString() ==
                              widget.state.userId;
                          final muted = me ? _muted : m['muted'] == true;
                          return GlassBox(
                            padding: EdgeInsets.all(sc(10, k)),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Stack(
                                  alignment: Alignment.bottomRight,
                                  children: [
                                    CircleAvatar(
                                      radius: sc(26, k),
                                      backgroundColor:
                                          SColors.gold.withValues(alpha: 0.16),
                                      child: Text(
                                        me
                                            ? widget.state.avatarEmoji
                                            : '🌠',
                                        style: TextStyle(
                                            fontSize: sc(24, k)),
                                      ),
                                    ),
                                    if (muted)
                                      Icon(Icons.mic_off,
                                          size: sc(14, k),
                                          color: SColors.danger),
                                  ],
                                ),
                                SizedBox(height: sc(8, k)),
                                Text(
                                  m['nickname']?.toString() ?? '伙伴',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: sc(11, k)),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
              SizedBox(height: sc(16, k)),
              if (_ended)
                Padding(
                  padding: EdgeInsets.only(bottom: sc(12, k)),
                  child: Text('对方已结束通话',
                      style: TextStyle(
                          fontSize: sc(12, k), color: SColors.muted)),
                ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _roundBtn(
                    k,
                    _muted ? Icons.mic_off : Icons.mic,
                    _muted ? '取消静音' : '静音',
                    _muted ? SColors.danger : SColors.gold,
                    _toggleMute,
                  ),
                  _roundBtn(k, Icons.call_end, '挂断', SColors.danger, _hangup),
                ],
              ),
              SizedBox(height: sc(14, k)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _roundBtn(double k, IconData icon, String label, Color color,
          Future<void> Function() onTap) =>
      GestureDetector(
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: sc(30, k),
              backgroundColor: color.withValues(alpha: 0.18),
              child: Icon(icon, color: color, size: sc(26, k)),
            ),
            SizedBox(height: sc(6, k)),
            Text(label,
                style: TextStyle(fontSize: sc(11, k), color: SColors.muted)),
          ],
        ),
      );
}
