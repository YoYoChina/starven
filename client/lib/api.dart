import 'dart:async';
import 'dart:convert';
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
    late http.Response res;
    switch (method) {
      case 'GET':
        res = await http.get(uri, headers: _headers);
      case 'POST':
        res = await http.post(uri,
            headers: _headers, body: body == null ? null : jsonEncode(body));
      case 'PATCH':
        res = await http.patch(uri,
            headers: _headers, body: body == null ? null : jsonEncode(body));
      default:
        throw ApiException(0, '不支持的方法');
    }
    final decoded = res.body.isEmpty ? {} : jsonDecode(utf8.decode(res.bodyBytes));
    if (res.statusCode >= 200 && res.statusCode < 300) return decoded;
    final msg = decoded is Map && decoded['error'] != null
        ? decoded['error'].toString()
        : '请求失败 (${res.statusCode})';
    throw ApiException(res.statusCode, msg);
  }

  Future<dynamic> get(String path) => _send('GET', path);
  Future<dynamic> post(String path, [Object? body]) =>
      _send('POST', path, body: body);
  Future<dynamic> patch(String path, [Object? body]) =>
      _send('PATCH', path, body: body);
}

/// 长连接：消息帧 + 同频/被回应提醒帧。
class StarvenSocket {
  WebSocketChannel? _ch;
  final _controller = StreamController<Map<String, dynamic>>.broadcast();
  Timer? _heartbeat;

  Stream<Map<String, dynamic>> get stream => _controller.stream;

  void connect(String token) {
    disconnect();
    final uri = Uri.parse('$kWsUrl?token=$token');
    _ch = WebSocketChannel.connect(uri);
    _ch!.stream.listen(
      (raw) {
        try {
          final m = jsonDecode(raw as String) as Map<String, dynamic>;
          _controller.add(m);
        } catch (_) {
          // 忽略非 JSON 帧
        }
      },
      onError: (_) => _controller.add({'t': 'offline'}),
      onDone: () => _controller.add({'t': 'offline'}),
    );
    _heartbeat = Timer.periodic(const Duration(seconds: 25), (_) {
      send({'t': 'ping'});
    });
  }

  void send(Map<String, dynamic> frame) {
    if (_ch != null) {
      try {
        _ch!.sink.add(jsonEncode(frame));
      } catch (_) {}
    }
  }

  void disconnect() {
    _heartbeat?.cancel();
    _heartbeat = null;
    try {
      _ch?.sink.close();
    } catch (_) {}
    _ch = null;
  }
}
