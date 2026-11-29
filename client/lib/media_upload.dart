import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'api.dart';

/// 图片 / 语音消息：走第一版就有的预签名直传票据。
/// 字节只从手机 PUT 到对象存储，**不经过 Go 后端**，服务端只存一行元数据。
/// 5MB 硬限制在客户端先挡一道，服务端 ws.go 里也挡一道。
const int kMaxMediaBytes = 5 << 20;

class MediaUploader {
  final Api api;
  MediaUploader(this.api);

  final Map<String, String> _urlCache = {};

  Future<String> upload(File file, String convId,
      {String mime = 'application/octet-stream'}) async {
    final bytes = await file.readAsBytes();
    if (bytes.length > kMaxMediaBytes) {
      throw ApiException(413, '图片和语音不能超过 5MB');
    }
    final sha = sha256.convert(bytes).toString();
    final name = file.uri.pathSegments.isNotEmpty
        ? file.uri.pathSegments.last
        : 'media.bin';

    final ticket = await api.post('/files/ticket', {
      'sha256': sha,
      'size': bytes.length,
      'mime': mime,
      'conv_id': convId,
      'filename': name,
    }) as Map<String, dynamic>;

    final fileId = ticket['file_id']?.toString() ?? '';
    if (fileId.isEmpty) {
      throw ApiException(500, '没拿到文件编号');
    }
    if (ticket['instant'] == true) {
      return fileId; // 秒传：同 hash 已存在，零字节上传
    }
    final url = ticket['upload_url']?.toString() ?? '';
    if (url.isEmpty) {
      throw ApiException(500, '没拿到上传地址');
    }
    final res = await http.put(
      Uri.parse(url),
      headers: {'Content-Type': mime},
      body: bytes,
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ApiException(res.statusCode, '上传失败 (${res.statusCode})');
    }
    await api.post('/files/complete', {
      'file_id': fileId,
      'object_key': ticket['object_key']?.toString() ?? '',
      'sha256': sha,
      'size': bytes.length,
      'mime': mime,
      'conv_id': convId,
    });
    return fileId;
  }

  /// 消息里只存 file_id，展示时再换 30 分钟有效的只读直链并缓存。
  Future<String?> downloadUrl(String fileId) async {
    if (fileId.isEmpty) return null;
    final hit = _urlCache[fileId];
    if (hit != null) return hit;
    try {
      final r = await api.get('/files/$fileId') as Map<String, dynamic>;
      final u = r['download_url']?.toString();
      if (u != null) _urlCache[fileId] = u;
      return u;
    } on ApiException {
      return null;
    } on NetException {
      return null;
    }
  }
}
