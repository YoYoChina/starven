import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'api.dart';

/// 头像上传：复用文件直传通道（/files/ticket -> PUT -> /files/complete），
/// 拿到 file_id 后 POST /me/avatar 绑定到当前用户。
/// 约定：头像图片 conv_id 传空；服务端 handleMeAvatar 校验 owner。
class AvatarUploader {
  static const int _maxBytes = 5 << 20; // 5MB

  /// 上传成功返回头像直链（sender_avatar/avatar_url），失败抛异常。
  static Future<String> uploadAndBind(Api api, String filePath) async {
    final file = File(filePath);
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) throw const ApiException(0, '图片是空的');
    if (bytes.length > _maxBytes) throw const ApiException(0, '头像不能超过 5MB');

    final digest = sha256.convert(bytes).toString();
    final name = filePath.split(Platform.pathSeparator).last.isEmpty
        ? 'avatar.jpg'
        : filePath.split(Platform.pathSeparator).last;
    final mime = _guessMime(name);

    final ticket = await api.post('/files/ticket', {
      'sha256': digest,
      'size': bytes.length,
      'mime': mime,
      'conv_id': '',
      'filename': name,
    }) as Map<String, dynamic>;

    final fileId = ticket['file_id']?.toString() ?? '';
    if (fileId.isEmpty) throw const ApiException(0, '头像上传失败：没有拿到文件标识');

    if (ticket['instant'] != true) {
      final putUrl = ticket['upload_url']?.toString() ?? '';
      if (putUrl.isEmpty) throw const ApiException(0, '头像上传失败：没有上传地址');
      final res = await http
          .put(
            Uri.parse(putUrl),
            headers: {'Content-Type': mime},
            body: bytes,
          )
          .timeout(const Duration(seconds: 30));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw ApiException(res.statusCode, '头像上传失败 (${res.statusCode})');
      }
      await api.post('/files/complete', {
        'file_id': fileId,
        'object_key': ticket['object_key'],
        'sha256': digest,
        'size': bytes.length,
        'mime': mime,
        'conv_id': '',
      });
    }

    final bound = await api.post('/me/avatar', {'file_id': fileId}) as Map<String, dynamic>;
    return bound['avatar_url']?.toString() ?? '';
  }

  static String _guessMime(String name) {
    final lower = name.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.gif')) return 'image/gif';
    return 'image/jpeg';
  }
}
