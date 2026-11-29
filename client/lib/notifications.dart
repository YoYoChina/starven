import 'dart:io' show Platform;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// 本地系统通知：消息到达时（App 在后台 / 不在该聊天页）弹原生通知栏。
class AppNotifications {
  static final FlutterLocalNotificationsPlugin _n =
      FlutterLocalNotificationsPlugin();
  static bool _inited = false;

  static const _channelId = 'starven_msg';
  static const _channelName = '消息通知';
  static const _channelDesc = '新消息、@ 与系统提醒';

  /// App 启动时调一次，建渠道、申请权限。
  static Future<void> init() async {
    if (_inited) return;
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const settings = InitializationSettings(android: android);
    await _n.initialize(settings,
        onDidReceiveNotificationResponse: _onTap);
    if (Platform.isAndroid) {
      await _n
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(const AndroidNotificationChannel(
        _channelId, _channelName,
        description: _channelDesc, importance: Importance.high,
      ));
      await _n
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
    }
    _inited = true;
  }

  static void _onTap(NotificationResponse r) {
    final payload = r.payload;
    if (payload != null && payload.isNotEmpty) {
      _pendingConvId = payload;
    }
  }

  /// 当前打开的聊天页会话 id（在前台该会话不重复弹通知）。
  static String? activeConvId;

  static void setActiveConv(String? id) => activeConvId = id;

  /// 点击通知要跳进去的会话 id（MainShell 消费后清空）。
  static String? _pendingConvId;
  static String? consumePendingConv() {
    final c = _pendingConvId;
    _pendingConvId = null;
    return c;
  }

  /// 弹一条消息通知。[convId] 作为点击跳转的载荷。
  static Future<void> showMessage({
    required String title,
    required String body,
    String? convId,
  }) async {
    if (!_inited) await init();
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId, _channelName,
        channelDescription: _channelDesc,
        importance: Importance.high,
        priority: Priority.high,
        icon: '@mipmap/ic_launcher',
      ),
    );
    await _n.show(
      convId?.hashCode ?? body.hashCode,
      title,
      body,
      details,
      payload: convId,
    );
  }

  /// 把消息内容摘要成通知正文。
  static String summarize(Map<String, dynamic> frame) {
    final type = frame['type']?.toString() ?? 'text';
    switch (type) {
      case 'image':
        return '[图片]';
      case 'voice':
        return '[语音]';
      case 'file':
        return '[文件]';
      case 'live_file':
        return '[大文件传输]';
      default:
        final c = frame['content']?.toString() ?? '';
        return c.length > 60 ? c.substring(0, 60) : c;
    }
  }
}
