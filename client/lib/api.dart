import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';
import 'config.dart';

class ApiException implements Exception {
  final int status;
  final String message;
  ApiException(this.status, this.message);
  @override
  String toString() => message;
}

/// 纯网络层异常（连不上 / 超时）。和业务错误分开，
/// 避免登录页把「注册其实成功了」也显示成「连不上服务器」。
class NetException implements Exception {
  final String message;
  NetException(this.message);
  @override
  String toString() => message;
}

class Api {
  String? token;

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
      };

  Future<dynamic> _send(
    String method,
    String path, {
    Object? body,
  }) async {
    final uri = Uri.parse('$kApiBase$path');
    final payload = body == null ? null : jsonEncode(body);

    Future<http.Response> once() {
      final f = switch (method) {
        'GET' => http.get(uri, headers: _headers),
        'POST' => http.post(uri, headers: _headers, body: payload),
        'PATCH' => http.patch(uri, headers: _headers, body: payload),
        _ => throw ApiException(0, '不支持的方法'),
      };
      return f.timeout(const Duration(seconds: 12));
    }

    http.Response res;
    try {
      res = await once();
    } on TimeoutException {
      // 弱网下自动重试一次，不用重进 App
      await Future.delayed(const Duration(milliseconds: 700));
      try {
        res = await once();
      } on TimeoutException {
        throw NetException('请求超时，检查网络后再试');
      } on SocketException {
        throw NetException('现在连不上网络');
      } catch (e) {
        throw NetException('网络异常：$e');
      }
    } on SocketException {
      await Future.delayed(const Duration(milliseconds: 700));
      try {
        res = await once();
      } on SocketException {
        throw NetException('现在连不上网络');
      } catch (e) {
        throw NetException('网络异常：$e');
      }
    }

    final decoded = _decode(res.bodyBytes, res.statusCode);
    if (res.statusCode >= 200 && res.statusCode < 300) return decoded;
    final msg = decoded is Map && decoded['error'] != null
        ? decoded['error'].toString()
        : '请求失败 (${res.statusCode})';
    throw ApiException(res.statusCode, msg);
  }

  Object _decode(List<int> bytes, int status) {
    if (bytes.isEmpty) return {};
    try {
      return jsonDecode(utf8.decode(bytes));
    } catch (_) {
      // 502 网页 / 网关错误不是 JSON，明确说出来，别再伪装成「连不上服务器」
      throw ApiException(status, '服务暂时不可用（返回了非 JSON，状态码 $status）');
    }
  }

  Future<dynamic> get(String path) => _send('GET', path);
  Future<dynamic> post(String path, [Object? body]) =>
      _send('POST', path, body: body);
  Future<dynamic> patch(String path, [Object? body]) =>
      _send('PATCH', path, body: body);
}

/// 长连接：消息帧 + 同频/被回应提醒帧 + 断线指数退避自动重连。
/// 关键修复：以前 onDone/onError 只推一个 offline 就再也不连，
/// 必须杀掉 App 重进；现在前台恢复、网络回来都会自己接上。
class StarvenSocket {
  WebSocketChannel? _ch;
  final _controller = StreamController<Map<String, dynamic>>.broadcast();
  Timer? _heartbeat;
  Timer? _retry;
  String? _token;
  bool _manualClose = false;
  bool _online = false;
  int _attempt = 0;

  Stream<Map<String, dynamic>> get stream => _controller.stream;
  bool get online => _online;

  void connect(String token) {
    _manualClose = false;
    _token = token;
    _attempt = 0;
    _retry?.cancel();
    _retry = null;
    _open();
  }

  void _open() {
    if (_manualClose || _token == null) return;
    _detachChannel();
    try {
      final uri = Uri.parse('$kWsUrl?token=${Uri.encodeComponent(_token!)}');
      final ch = WebSocketChannel.connect(uri);
      _ch = ch;
      ch.stream.listen(
        (raw) {
          try {
            final m = jsonDecode(raw as String) as Map<String, dynamic>;
            if (m['t'] == 'hello' || m['t'] == 'pong') {
              _markOnline();
            }
            _controller.add(m);
          } catch (_) {
            // 忽略非 JSON 帧
          }
        },
        onError: (_) => _lost(),
        onDone: _lost,
      );
    } catch (_) {
      _lost();
    }
  }

  void _markOnline() {
    if (_online) return;
    _online = true;
    _attempt = 0;
    _controller.add({'t': 'online'});
    _heartbeat?.cancel();
    _heartbeat = Timer.periodic(const Duration(seconds: 25), (_) {
      send({'t': 'ping'});
    });
  }

  void _lost() {
    if (_manualClose) return;
    _online = false;
    _heartbeat?.cancel();
    _heartbeat = null;
    _controller.add({'t': 'offline'});
    _retry?.cancel();
    final backoff = _attempt < 5 ? (1 << _attempt) : 30;
    _attempt++;
    _retry = Timer(Duration(seconds: backoff), _open);
  }

  /// App 从后台回来 / 网络恢复时调一次，立刻补连而不是等退避。
  void reconnectIfNeeded() {
    if (_manualClose || _token == null || _online) return;
    _retry?.cancel();
    _retry = null;
    _attempt = 0;
    _open();
  }

  bool send(Map<String, dynamic> frame) {
    final ch = _ch;
    if (ch == null || !_online) return false;
    try {
      ch.sink.add(jsonEncode(frame));
      return true;
    } catch (_) {
      _lost();
      return false;
    }
  }

  void _detachChannel() {
    final ch = _ch;
    _ch = null;
    if (ch != null) {
      try {
        ch.sink.close();
      } catch (_) {}
    }
  }

  void disconnect() {
    _manualClose = true;
    _online = false;
    _retry?.cancel();
    _retry = null;
    _heartbeat?.cancel();
    _heartbeat = null;
    _detachChannel();
  }

  @visibleForTesting
  void debugForceLost() => _lost();
}
