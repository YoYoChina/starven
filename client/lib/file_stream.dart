import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'api.dart';

/// 在线实时传文件：
///  - 分片经 WebSocket 直接转发，**服务端不写磁盘、不存字节、不缓冲**
///  - 任一方暂停 → 发送端停发 + 服务端丢弃后续分片，传输立刻中断
///  - 双方都点继续才恢复；取消 / 完成后会话元数据即被清掉
///  - 接收方只在自己手机内存里拼，完成后落到本地临时目录
class LiveFileTransfer {
  final StarvenSocket socket;
  final String convId;
  LiveFileTransfer(this.socket, this.convId);

  static const int chunkSize = 48 * 1024;

  String? _tid;
  bool _paused = false;
  bool _cancelled = false;

  String? get transferId => _tid;
  bool get sending => _tid != null;
  bool get paused => _paused;

  Future<void> send(
    File file, {
    ValueChanged<double>? onProgress,
    ValueChanged<String>? onState,
  }) async {
    final bytes = await file.readAsBytes();
    final name = file.uri.pathSegments.isNotEmpty
        ? file.uri.pathSegments.last
        : 'file.bin';
    final tid =
        'tr_${DateTime.now().microsecondsSinceEpoch}_${bytes.length}';
    _tid = tid;
    _paused = false;
    _cancelled = false;

    final ok = socket.send({
      't': 'file_open',
      'transfer_id': tid,
      'conv_id': convId,
      'name': name,
      'mime': 'application/octet-stream',
      'size': bytes.length,
    });
    if (!ok) {
      _tid = null;
      throw NetException('还没连上，等自动重连后再发');
    }
    onState?.call('传输中');

    final total = (bytes.length / chunkSize).ceil();
    for (var i = 0; i < total; i++) {
      while (_paused && !_cancelled) {
        await Future.delayed(const Duration(milliseconds: 250));
      }
      if (_cancelled) {
        return;
      }
      if (!socket.online) {
        // 断线也视为中断，不假装续传
        cancel(tid);
        throw NetException('连接中断，传输已停止');
      }
      final start = i * chunkSize;
      final end = (start + chunkSize) > bytes.length
          ? bytes.length
          : start + chunkSize;
      final part = bytes.sublist(start, end);
      socket.send({
        't': 'file_chunk',
        'transfer_id': tid,
        'index': i,
        'data': base64Encode(part),
      });
      onProgress?.call((i + 1) / total);
      // 让出事件循环，避免大文件把 UI 卡住，也天然做了限速
      await Future.delayed(const Duration(milliseconds: 6));
    }
    if (!_cancelled) {
      socket.send({'t': 'file_done', 'transfer_id': tid, 'conv_id': convId});
      onState?.call('已发送');
    }
    _tid = null;
  }

  void pause(String tid) {
    if (_tid != tid) return;
    _paused = true;
    socket.send({'t': 'file_pause', 'transfer_id': tid});
  }

  void resume(String tid) {
    if (_tid != tid) return;
    _paused = false;
    socket.send({'t': 'file_resume', 'transfer_id': tid});
  }

  void cancel(String tid) {
    _cancelled = true;
    _paused = false;
    _tid = null;
    socket.send({'t': 'file_cancel', 'transfer_id': tid});
  }

  /// 收到对端发来的暂停/恢复：任一方暂停就立刻停下
  void onPeerState(String tid, bool paused) {
    if (_tid != tid) return;
    _paused = _paused || paused;
    if (!paused) _paused = false;
  }
}

class IncomingFile {
  final String tid;
  final String name;
  final int size;
  final String from;
  final Map<int, String> chunks = {};
  bool paused = false;
  bool cancelled = false;
  bool done = false;
  String? savedPath;

  IncomingFile({
    required this.tid,
    required this.name,
    required this.size,
    required this.from,
  });

  int get receivedChunks => chunks.length;
  double get progress => size == 0
      ? 0
      : (chunks.length * LiveFileTransfer.chunkSize / size).clamp(0.0, 1.0);
}

/// 把 WebSocket 里的文件帧收拢成可展示的进度，最后落盘到手机本地。
class IncomingFiles extends ChangeNotifier {
  final StarvenSocket socket;
  final String convId;
  IncomingFiles(this.socket, this.convId);

  final Map<String, IncomingFile> _items = {};
  List<IncomingFile> get items => _items.values.toList()
    ..sort((a, b) => a.tid.compareTo(b.tid));

  IncomingFile? byId(String tid) => _items[tid];

  void onFrame(Map<String, dynamic> m) {
    final t = m['t']?.toString();
    final tid = m['transfer_id']?.toString() ?? '';
    if (tid.isEmpty) return;
    switch (t) {
      case 'file_open':
        _items[tid] = IncomingFile(
          tid: tid,
          name: m['name']?.toString() ?? 'file.bin',
          size: (m['size'] is num) ? (m['size'] as num).toInt() : 0,
          from: m['from']?.toString() ?? '',
        );
        notifyListeners();
        break;
      case 'file_chunk':
        final it = _items[tid];
        if (it == null || it.paused || it.cancelled || it.done) return;
        final idx = (m['index'] is num) ? (m['index'] as num).toInt() : -1;
        final data = m['data']?.toString();
        if (idx >= 0 && data != null) {
          it.chunks[idx] = data;
          // 不每片都 notify，UI 用定时刷新看进度
        }
        break;
      case 'file_paused':
        final it = _items[tid];
        if (it != null) {
          it.paused = true;
          notifyListeners();
        }
        break;
      case 'file_resume':
        final it = _items[tid];
        if (it != null && m['active'] == true) {
          it.paused = false;
          notifyListeners();
        }
        break;
      case 'file_cancel':
        final it = _items[tid];
        if (it != null) {
          it.cancelled = true;
          notifyListeners();
        }
        break;
      case 'file_done':
        final it = _items[tid];
        if (it != null && !it.done) {
          it.done = true;
          _save(it);
        }
        break;
    }
  }

  void pause(String tid) {
    socket.send({'t': 'file_pause', 'transfer_id': tid});
  }

  void resume(String tid) {
    socket.send({'t': 'file_resume', 'transfer_id': tid});
  }

  void cancel(String tid) {
    socket.send({'t': 'file_cancel', 'transfer_id': tid});
    final it = _items[tid];
    if (it != null) {
      it.cancelled = true;
      notifyListeners();
    }
  }

  Future<void> _save(IncomingFile it) async {
    try {
      final builder = BytesBuilder(copy: false);
      final keys = it.chunks.keys.toList()..sort();
      for (final k in keys) {
        builder.add(base64Decode(it.chunks[k]!));
      }
      final bytes = builder.takeBytes();
      final dir = await getTemporaryDirectory();
      final safe = it.name.replaceAll(RegExp(r'[/\\]'), '_');
      final f = File('${dir.path}/${DateTime.now().millisecondsSinceEpoch}_$safe');
      await f.writeAsBytes(bytes, flush: true);
      it.savedPath = f.path;
    } catch (_) {
      it.savedPath = null;
    }
    notifyListeners();
  }

  void clear(String tid) {
    _items.remove(tid);
    notifyListeners();
  }
}
