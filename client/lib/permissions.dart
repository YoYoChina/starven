import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

/// 进 App 后统一向系统申请权限（弹原生授权框）。
/// 原则：该要的要全，被拒也优雅降级，不阻塞进入 App。
class AppPermissions {
  /// 冷启动、登录后调一次：麦克风、定位、通知、相册/媒体。
  static Future<void> requestAll() async {
    // 麦克风：语音通话、按住录语音
    await Permission.microphone.request();
    // 定位：位置共享（北斗优先标识）
    await Permission.locationWhenInUse.request();
    // 通知：消息到达弹系统通知（Android 13+ 才需要运行时申请）
    await Permission.notification.request();
    // 相册/媒体读：头像上传、发图、保存别人头像
    await Permission.photos.request();
    await Permission.videos.request();
    // Android 13 以下用存储权限兜底
    await Permission.storage.request();
  }

  /// 确保相册/媒体读取（选图、上传头像）
  static Future<bool> ensureMicrophoneStorage() async {
    for (final p in [Permission.photos, Permission.videos, Permission.storage]) {
      try { if ((await p.status).isGranted) return true; } catch (_) {}
    }
    var s = await Permission.photos.request();
    if (s.isGranted) return true;
    s = await Permission.storage.request();
    return s.isGranted;
  }

  /// 单独确保麦克风（进语音房/录音前再确认一次）。
  static Future<bool> ensureMicrophone() async {
    var s = await Permission.microphone.status;
    if (s.isGranted) return true;
    s = await Permission.microphone.request();
    return s.isGranted;
  }

  /// 权限被永久拒绝时引导去设置页。
  static Future<void> openSettings() async => openAppSettings();

  /// 若某项被永久拒绝，弹一个引导去设置的对话框。
  static Future<void> showDeniedHint(BuildContext ctx, String what) async {
    await showDialog<void>(
      context: ctx,
      builder: (c) => AlertDialog(
        title: const Text('需要授权'),
        content: Text('$what的权限被拒绝了，去系统设置里打开才能使用。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('以后再说')),
          TextButton(
            onPressed: () {
              Navigator.pop(c);
              openAppSettings();
            },
            child: const Text('去设置'),
          ),
        ],
      ),
    );
  }
}
