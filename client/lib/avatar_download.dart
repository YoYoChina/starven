import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// 下载别人的头像到本地相册/文件（Android 10+ 用 App 目录 + 系统分享保存）。
class AvatarDownloader {
  static Future<String> saveFromUrl(String url, String name) async {
    if (url.trim().isEmpty) throw const HttpException('头像地址为空');
    final res = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 30));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw HttpException('下载失败 (${res.statusCode})');
    }
    final dir = await getApplicationDocumentsDirectory();
    final sub = Directory('${dir.path}/avatars')..createSync(recursive: true);
    final safe = name.replaceAll(RegExp(r'[^\w\u4e00-\u9fa5]'), '_');
    final file = File('${sub.path}/${safe}_${DateTime.now().millisecondsSinceEpoch}.jpg');
    await file.writeAsBytes(res.bodyBytes);
    try {
      await SharePlus.instance.share(ShareParams(files: [XFile(file.path)]));
    } catch (_) {
      // 分享面板打不开时文件也已落盘，不算失败
    }
    return file.path;
  }
}
