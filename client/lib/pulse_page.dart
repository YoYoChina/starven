import 'dart:async';
import 'package:flutter/material.dart';
import 'api.dart';
import 'state.dart';
import 'theme.dart';
import 'glass.dart';

class PulsePage extends StatefulWidget {
  final AppState state;
  const PulsePage({super.key, required this.state});

  @override
  State<PulsePage> createState() => _PulsePageState();
}

class _PulsePageState extends State<PulsePage> {
  Map<String, dynamic>? _q;
  String? _myChoice;
  int _aCount = 0;
  int _bCount = 0;
  List<dynamic> _remarks = [];
  final _remarkCtrl = TextEditingController();
  bool _busy = true;
  String? _toast;
  StreamSubscription<Map<String, dynamic>>? _sub;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = widget.state.socket.stream.listen((m) {
      if (m['t'] == 'same' || m['t'] == 'reply') {
        if (mounted) {
          setState(() => _toast = m['text']?.toString() ?? '有人和你同频');
          Future.delayed(const Duration(seconds: 4), () {
            if (mounted) setState(() => _toast = null);
          });
        }
      }
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _remarkCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final q = await widget.state.api.get('/pulse/today') as Map<String, dynamic>;
      final answers = await widget.state.api.get('/pulse/answers?q_id=${q['id']}');
      if (!mounted) return;
      final mc = q['my_choice']?.toString();
      setState(() {
        _q = q;
        _myChoice = (mc == null || mc.isEmpty) ? null : mc;
        _aCount = (q['a_count'] ?? 0) as int;
        _bCount = (q['b_count'] ?? 0) as int;
        _remarks = answers is List ? answers : (answers['items'] ?? []);
        _busy = false;
      });
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _toast = e.message;
          _busy = false;
        });
      }
    } on NetException catch (e) {
      if (mounted) {
        setState(() {
          _toast = e.message;
          _busy = false;
        });
      }
    }
  }

  Future<void> _answer(String choice) async {
    if (_q == null) return;
    setState(() => _myChoice = choice);
    try {
      final r = await widget.state.api.post('/pulse/answer', {
        'q_id': _q!['id'],
        'choice': choice,
        if (_remarkCtrl.text.trim().isNotEmpty)
          'remark': _remarkCtrl.text.trim(),
      }) as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _aCount = (r['a_count'] ?? _aCount) as int;
        _bCount = (r['b_count'] ?? _bCount) as int;
      });
      _load();
    } on ApiException catch (e) {
      if (mounted) setState(() => _toast = e.message);
    } on NetException catch (e) {
      if (mounted) setState(() => _toast = e.message);
    }
  }

  Future<void> _cheer(String answerId) async {
    try {
      await widget.state.api.post('/pulse/cheer', {'answer_id': answerId});
      if (mounted) setState(() => _toast = '已经接住 TA 了');
    } on ApiException catch (e) {
      if (mounted) setState(() => _toast = e.message);
    } on NetException catch (e) {
      if (mounted) setState(() => _toast = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_busy) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_q == null) {
      return Center(
        child: GlassBox(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('今天还没加载出来', style: TextStyle(color: SColors.muted)),
            const SizedBox(height: 12),
            TextButton(onPressed: _load, child: const Text('再试一次')),
          ]),
        ),
      );
    }
    final total = _aCount + _bCount;
    final aPct = total == 0 ? 0.5 : _aCount / total;
    return Stack(
      children: [
        ListView(
          padding: const EdgeInsets.fromLTRB(18, 24, 18, 120),
          children: [
            Row(
              children: [
                IconButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.arrow_back_ios_new,
                      size: 18, color: SColors.gold),
                ),
                const SizedBox(width: 4),
                const Text('今日一问',
                    style: TextStyle(
                        fontSize: 23,
                        fontWeight: FontWeight.w700,
                        color: SColors.gold)),
              ],
            ),
            const SizedBox(height: 6),
            const Text('点一下就能发，点一下就能回',
                style: TextStyle(fontSize: 12, color: SColors.muted)),
            const SizedBox(height: 22),
            GlassBox(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    _q!['title']?.toString() ?? '',
                    style: const TextStyle(
                        fontSize: 19,
                        height: 1.5,
                        fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 22),
                  _option('A', _q!['opt_a']?.toString() ?? '选项 A'),
                  const SizedBox(height: 12),
                  _option('B', _q!['opt_b']?.toString() ?? '选项 B'),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _remarkCtrl,
                    maxLength: 60,
                    decoration: const InputDecoration(
                      hintText: '顺手写一句（选填，会被人接住）',
                      counterText: '',
                    ),
                  ),
                ],
              ),
            ),
            if (_myChoice != null) ...[
              const SizedBox(height: 20),
              GlassBox(
                tint: SColors.gold,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '有 ${_myChoice == 'A' ? _aCount : _bCount} 人和你同频',
                      style: const TextStyle(
                          fontSize: 16,
                          color: SColors.gold,
                          fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 14),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value: aPct,
                        minHeight: 10,
                        backgroundColor: SColors.goldDim.withValues(alpha: 0.4),
                        valueColor:
                            const AlwaysStoppedAnimation(SColors.gold),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text('A $_aCount  ·  B $_bCount',
                        style: const TextStyle(
                            fontSize: 12, color: SColors.muted)),
                  ],
                ),
              ),
            ],
            if (_remarks.isNotEmpty) ...[
              const SizedBox(height: 24),
              const Text('大家顺手写的',
                  style: TextStyle(fontSize: 15, color: SColors.muted)),
              const SizedBox(height: 10),
              ..._remarks.map((r) {
                final m = r as Map<String, dynamic>;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: GlassBox(
                    radius: 16,
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(m['nickname']?.toString() ?? '伙伴',
                                  style: const TextStyle(
                                      fontSize: 12, color: SColors.gold)),
                              const SizedBox(height: 5),
                              Text(m['remark']?.toString() ?? '',
                                  style: const TextStyle(fontSize: 14)),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: () => _cheer(m['id'].toString()),
                          child: const Text('接住',
                              style: TextStyle(color: SColors.gold)),
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ],
          ],
        ),
        if (_toast != null)
          Positioned(
            top: 16,
            left: 24,
            right: 24,
            child: GlassBox(
              radius: 18,
              tint: SColors.gold,
              padding: const EdgeInsets.symmetric(
                  horizontal: 18, vertical: 14),
              child: Text(
                _toast!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: SColors.gold, fontSize: 14),
              ),
            ),
          ),
      ],
    );
  }

  Widget _option(String key, String label) {
    final picked = _myChoice == key;
    return GlassBox(
      radius: 16,
      tint: picked ? SColors.gold : null,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      onTap: () => _answer(key),
      child: Row(
        children: [
          CircleAvatar(
            radius: 14,
            backgroundColor: picked
                ? SColors.gold
                : Colors.white.withValues(alpha: 0.10),
            child: Text(key,
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: picked ? SColors.bg : SColors.cream)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(label, style: const TextStyle(fontSize: 15)),
          ),
          if (picked)
            const Icon(Icons.check, size: 18, color: SColors.gold),
        ],
      ),
    );
  }
}
