import 'package:livekit_client/livekit_client.dart';

import 'api.dart';
import 'call_transport.dart';
import 'state.dart';

/// 第 7 批：真实音频传输。
/// 服务端 /api/rtc/token 签发 LiveKit JWT，客户端进房后启用麦克风推流，
/// 远端音频由 WebRTC 自动路由到扬声器；1v1、群聊多人、语音房同一套。
class LiveKitTransport implements CallTransport {
  LiveKitTransport(this.api);

  final Api api;
  Room? _room;
  bool _muted = false;

  @override
  String label = '正在连接语音…';

  @override
  void Function()? onChanged;

  void _say(String s) {
    label = s;
    onChanged?.call();
  }

  @override
  Future<void> start({
    required String roomId,
    required String selfId,
    required StarvenSocket socket,
  }) async {
    try {
      final r = await api.post('/rtc/token', {'room_id': roomId});
      if (r is! Map) {
        _say('语音票据返回异常');
        return;
      }
      final url = r['url']?.toString() ?? '';
      final token = r['token']?.toString() ?? '';
      if (url.isEmpty || token.isEmpty) {
        _say('语音票据不完整，请更新服务端');
        return;
      }

      final room = Room();
      await room.connect(url, token);
      await room.localParticipant?.setMicrophoneEnabled(!_muted);
      _room = room;

      void refresh() {
        _say('已连接 · ${room.remoteParticipants.length + 1} 人在房');
      }

      room.addListener(refresh);
      refresh();
    } on ApiException catch (e) {
      _say(e.status == 404
          ? '服务端未更新：缺少语音票据接口'
          : '语音连接失败：${e.message}');
    } catch (e) {
      _say('语音连接失败：$e');
    }
  }

  @override
  Future<void> setMuted(bool muted) async {
    _muted = muted;
    try {
      await _room?.localParticipant?.setMicrophoneEnabled(!muted);
    } catch (_) {}
  }

  @override
  Future<void> stop() async {
    final room = _room;
    _room = null;
    if (room == null) return;
    try {
      await room.disconnect();
    } catch (_) {}
    try {
      await room.dispose();
    } catch (_) {}
  }
}
