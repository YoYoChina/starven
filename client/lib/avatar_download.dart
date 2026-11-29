import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// 下载别人的头像到本机文件（App 文档目录 /avatars）。
/// 不引 share_plus / gal，避免新版 Android 插件链在 CI 上出兼容问题。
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
    return file.path;
  }
}
