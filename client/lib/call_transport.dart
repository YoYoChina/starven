import 'state.dart';

/// 通话媒体传输层。第 2 批只有信令，第 7 批换成真实 LiveKit 实现，
/// 房间 / 麦位 / 信令 UI 全部复用，不重复造轮子。
abstract class CallTransport {
  String label = '准备中…';

  /// 连接状态变化时刷新通话页顶部文案
  void Function()? onChanged;

  Future<void> start({
    required String roomId,
    required String selfId,
    required StarvenSocket socket,
  });

  Future<void> setMuted(bool muted);
  Future<void> stop();
}

/// 兜底：服务端还没更新 / token 接口不可用时，如实显示，不假装在通话。
class SignalingOnlyTransport implements CallTransport {
  bool _muted = false;
  @override
  String label = '信令已连接 · 媒体层待接入（请更新服务端）';
  @override
  void Function()? onChanged;

  @override
  Future<void> start({
    required String roomId,
    required String selfId,
    required StarvenSocket socket,
  }) async {}

  @override
  Future<void> setMuted(bool muted) async => _muted = muted;

  @override
  Future<void> stop() async => _muted = false;
}
